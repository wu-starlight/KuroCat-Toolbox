import Foundation
import AppKit
import CoreGraphics
import CoreImage

// MARK: - Colors and tools

struct RGBAColor: Equatable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var alpha: CGFloat

    static let red = RGBAColor(red: 1, green: 0.23, blue: 0.19, alpha: 1)
    static let orange = RGBAColor(red: 1, green: 0.58, blue: 0, alpha: 1)
    static let yellow = RGBAColor(red: 1, green: 0.8, blue: 0, alpha: 1)
    static let green = RGBAColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1)
    static let cyan = RGBAColor(red: 0.0, green: 0.68, blue: 0.94, alpha: 1)
    static let purple = RGBAColor(red: 0.69, green: 0.32, blue: 0.87, alpha: 1)
    static let black = RGBAColor(red: 0, green: 0, blue: 0, alpha: 1)
    static let white = RGBAColor(red: 1, green: 1, blue: 1, alpha: 1)
}

enum AnnotationTool: String, CaseIterable {
    case rectangle, ellipse, polyline, arrow, pen, highlighter, mosaic, text, eraser
}

enum MosaicMode: String {
    case pixelate, blur
}

enum MosaicRegionMode: String {
    case brush, rectangle
}

enum AnnotationKind: Equatable {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case polyline(points: [CGPoint])
    case arrow(start: CGPoint, end: CGPoint)
    case pen(points: [CGPoint])
    case highlighter(points: [CGPoint])
    case mosaic(strokes: [[CGPoint]], rect: CGRect?, mode: MosaicMode, region: MosaicRegionMode, intensity: CGFloat)
    case text(String, origin: CGPoint, size: CGSize)
}

struct AnnotationStyle: Equatable {
    var color: RGBAColor
    var lineWidth: CGFloat
    var fontSize: CGFloat
    var filled: Bool
    var mosaicMode: MosaicMode
    var mosaicRegion: MosaicRegionMode
    var mosaicIntensity: CGFloat

    static func defaults(for tool: AnnotationTool) -> AnnotationStyle {
        switch tool {
        case .rectangle, .ellipse:
            return AnnotationStyle(
                color: .red, lineWidth: 4, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        case .polyline, .arrow, .pen:
            return AnnotationStyle(
                color: .red, lineWidth: 4, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        case .highlighter:
            return AnnotationStyle(
                color: RGBAColor(red: 1, green: 0.9, blue: 0.1, alpha: 0.38),
                lineWidth: 18, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        case .mosaic:
            return AnnotationStyle(
                color: .black, lineWidth: 18, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        case .text:
            return AnnotationStyle(
                color: .red, lineWidth: 4, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        case .eraser:
            return AnnotationStyle(
                color: .white, lineWidth: 24, fontSize: 20, filled: false,
                mosaicMode: .pixelate, mosaicRegion: .brush, mosaicIntensity: 12
            )
        }
    }
}

struct EraseStroke: Equatable {
    var points: [CGPoint]
    var width: CGFloat
}

// MARK: - Annotation object

struct AnnotationObject: Identifiable, Equatable {
    let id: UUID
    var kind: AnnotationKind
    var style: AnnotationStyle
    var eraseStrokes: [EraseStroke]

    init(
        id: UUID = UUID(),
        kind: AnnotationKind,
        style: AnnotationStyle,
        eraseStrokes: [EraseStroke] = []
    ) {
        self.id = id
        self.kind = kind
        self.style = style
        self.eraseStrokes = eraseStrokes
    }

    var bounds: CGRect {
        switch kind {
        case .rectangle(let rect), .ellipse(let rect):
            return rect.standardized
        case .polyline(let points), .pen(let points), .highlighter(let points):
            return Self.union(points: points) ?? .zero
        case .arrow(let start, let end):
            let half = style.lineWidth / 2
            return CGRect(
                x: min(start.x, end.x) - half,
                y: min(start.y, end.y) - half,
                width: abs(end.x - start.x) + style.lineWidth,
                height: abs(end.y - start.y) + style.lineWidth
            )
        case .mosaic(let strokes, let rect, _, _, _):
            var union: CGRect? = rect?.standardized
            if let pointsUnion = Self.union(points: strokes.flatMap { $0 }) {
                union = union.map { $0.union(pointsUnion) } ?? pointsUnion
            }
            return union ?? .zero
        case .text(_, let origin, let size):
            return CGRect(origin: origin, size: size)
        }
    }

    mutating func translate(dx: CGFloat, dy: CGFloat) {
        func move(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        switch kind {
        case .rectangle(let rect):
            kind = .rectangle(rect.offsetBy(dx: dx, dy: dy))
        case .ellipse(let rect):
            kind = .ellipse(rect.offsetBy(dx: dx, dy: dy))
        case .polyline(let points):
            kind = .polyline(points: points.map(move))
        case .arrow(let start, let end):
            kind = .arrow(start: move(start), end: move(end))
        case .pen(let points):
            kind = .pen(points: points.map(move))
        case .highlighter(let points):
            kind = .highlighter(points: points.map(move))
        case .mosaic(let strokes, let rect, let mode, let region, let intensity):
            kind = .mosaic(
                strokes: strokes.map { $0.map(move) },
                rect: rect?.offsetBy(dx: dx, dy: dy),
                mode: mode, region: region, intensity: intensity
            )
        case .text(let text, let origin, let size):
            kind = .text(text, origin: move(origin), size: size)
        }
        eraseStrokes = eraseStrokes.map { stroke in
            var copy = stroke
            copy.points = stroke.points.map(move)
            return copy
        }
    }

    mutating func setBounds(_ rect: CGRect) {
        let old = bounds
        let new = rect.standardized
        let sx = old.width > 0 ? new.width / old.width : 1
        let sy = old.height > 0 ? new.height / old.height : 1

        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(
                x: new.minX + (p.x - old.minX) * sx,
                y: new.minY + (p.y - old.minY) * sy
            )
        }
        func mapRect(_ r: CGRect) -> CGRect {
            CGRect(
                x: new.minX + (r.minX - old.minX) * sx,
                y: new.minY + (r.minY - old.minY) * sy,
                width: r.width * sx,
                height: r.height * sy
            )
        }

        switch kind {
        case .rectangle:
            kind = .rectangle(new)
        case .ellipse:
            kind = .ellipse(new)
        case .polyline(let points):
            kind = .polyline(points: points.map(map))
        case .arrow(let start, let end):
            kind = .arrow(start: map(start), end: map(end))
        case .pen(let points):
            kind = .pen(points: points.map(map))
        case .highlighter(let points):
            kind = .highlighter(points: points.map(map))
        case .mosaic(let strokes, let r, let mode, let region, let intensity):
            kind = .mosaic(
                strokes: strokes.map { $0.map(map) },
                rect: r.map(mapRect),
                mode: mode, region: region, intensity: intensity
            )
        case .text(let text, _, _):
            kind = .text(text, origin: new.origin, size: new.size)
        }

        eraseStrokes = eraseStrokes.map { stroke in
            var copy = stroke
            copy.points = stroke.points.map(map)
            return copy
        }
    }

    mutating func setArrowEndpoints(start: CGPoint, end: CGPoint) {
        kind = .arrow(start: start, end: end)
    }

    mutating func setPolylinePoint(index: Int, to point: CGPoint) {
        guard case .polyline(var points) = kind, points.indices.contains(index) else { return }
        points[index] = point
        kind = .polyline(points: points)
    }

    mutating func setText(_ text: String) {
        guard case .text(_, let origin, let size) = kind else { return }
        kind = .text(text, origin: origin, size: size)
    }

    static func union(points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

// MARK: - Hit testing

enum AnnotationHitTesting {
    static func hitTest(objects: [AnnotationObject], point: CGPoint) -> UUID? {
        for object in objects.reversed() {
            if objectContains(object, point: point, tolerance: tolerance(for: object)) {
                return object.id
            }
        }
        return nil
    }

    static func tolerance(for object: AnnotationObject) -> CGFloat {
        max(object.style.lineWidth / 2 + 5, 8)
    }

    static func objectContains(
        _ object: AnnotationObject,
        point: CGPoint,
        tolerance: CGFloat
    ) -> Bool {
        switch object.kind {
        case .rectangle(let rect):
            let r = rect.standardized
            if object.style.filled {
                return r.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            return nearRectBorder(point, rect: r, tolerance: tolerance)
        case .ellipse(let rect):
            return ellipseHit(point, rect: rect.standardized, filled: object.style.filled, tolerance: tolerance)
        case .polyline(let points), .pen(let points), .highlighter(let points):
            return nearPolyline(point, points: points, tolerance: tolerance)
        case .arrow(let start, let end):
            return distance(from: point, toSegment: start, end) <= tolerance
        case .mosaic(let strokes, let rect, _, let region, _):
            if region == .rectangle, let rect {
                return rect.standardized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            for stroke in strokes where nearPolyline(point, points: stroke, tolerance: tolerance) {
                return true
            }
            return false
        case .text:
            return object.bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let apx = point.x - a.x
        let apy = point.y - a.y
        let lengthSquared = abx * abx + aby * aby
        if lengthSquared == 0 {
            return (apx * apx + apy * apy).squareRoot()
        }
        var t = (apx * abx + apy * aby) / lengthSquared
        t = min(1, max(0, t))
        let cx = a.x + t * abx
        let cy = a.y + t * aby
        let dx = point.x - cx
        let dy = point.y - cy
        return (dx * dx + dy * dy).squareRoot()
    }

    // MARK: Helpers

    private static func nearRectBorder(_ point: CGPoint, rect: CGRect, tolerance: CGFloat) -> Bool {
        guard rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return false }
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        for index in 0..<4 {
            if distance(from: point, toSegment: corners[index], corners[(index + 1) % 4]) <= tolerance {
                return true
            }
        }
        return false
    }

    private static func nearPolyline(_ point: CGPoint, points: [CGPoint], tolerance: CGFloat) -> Bool {
        if points.count == 1 {
            return distance(from: point, toSegment: points[0], points[0]) <= tolerance
        }
        guard points.count >= 2 else { return false }
        for index in 0..<(points.count - 1) {
            if distance(from: point, toSegment: points[index], points[index + 1]) <= tolerance {
                return true
            }
        }
        return false
    }

    private static func ellipseHit(
        _ point: CGPoint,
        rect: CGRect,
        filled: Bool,
        tolerance: CGFloat
    ) -> Bool {
        let rx = max(rect.width / 2, 0.0001)
        let ry = max(rect.height / 2, 0.0001)
        let cx = rect.midX
        let cy = rect.midY
        let nx = (point.x - cx) / (rx + tolerance)
        let ny = (point.y - cy) / (ry + tolerance)
        if filled {
            return nx * nx + ny * ny <= 1
        }
        let ox = (point.x - cx) / rx
        let oy = (point.y - cy) / ry
        let radial = (ox * ox + oy * oy).squareRoot()
        return abs(radial - 1) * min(rx, ry) <= tolerance
    }
}

// MARK: - Document (undo/redo)

struct AnnotationDocument: Equatable {
    static let undoLimit = 200

    private(set) var objects: [AnnotationObject] = []
    var selectedObjectID: UUID?

    private var undoStack: [[AnnotationObject]] = []
    private var redoStack: [[AnnotationObject]] = []
    private var interactiveSnapshot: [AnnotationObject]?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func add(_ object: AnnotationObject) {
        pushSnapshot(objects)
        objects.append(object)
    }

    mutating func remove(id: UUID) {
        guard objects.contains(where: { $0.id == id }) else { return }
        pushSnapshot(objects)
        objects.removeAll { $0.id == id }
        if selectedObjectID == id { selectedObjectID = nil }
    }

    mutating func mutate(id: UUID, _ body: (inout AnnotationObject) -> Void) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        pushSnapshot(objects)
        body(&objects[index])
    }

    mutating func beginInteractiveEdit() {
        interactiveSnapshot = objects
    }

    mutating func updateInPlace(id: UUID, _ body: (inout AnnotationObject) -> Void) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        body(&objects[index])
    }

    mutating func commitInteractiveEdit() {
        defer { interactiveSnapshot = nil }
        guard let snapshot = interactiveSnapshot, snapshot != objects else { return }
        pushSnapshot(snapshot)
    }

    mutating func select(id: UUID?) {
        selectedObjectID = id
    }

    @discardableResult
    mutating func eraseStroke(_ stroke: EraseStroke) -> [UUID] {
        guard !stroke.points.isEmpty else { return [] }
        var updated = objects
        var affected: [UUID] = []

        for index in updated.indices {
            let object = updated[index]
            let hitTolerance = stroke.width / 2 + 4
            let kept = stroke.points.filter {
                AnnotationHitTesting.objectContains(object, point: $0, tolerance: hitTolerance)
            }
            guard !kept.isEmpty else { continue }
            var trimmed = stroke
            trimmed.points = kept
            updated[index].eraseStrokes.append(trimmed)
            affected.append(object.id)
        }

        guard !affected.isEmpty else { return [] }
        pushSnapshot(objects)
        objects = updated
        return affected
    }

    @discardableResult
    mutating func eraseClick(at point: CGPoint) -> UUID? {
        guard let id = hitTest(point) else { return nil }
        pushSnapshot(objects)
        objects.removeAll { $0.id == id }
        if selectedObjectID == id { selectedObjectID = nil }
        return id
    }

    mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(objects)
        objects = previous
        clearMissingSelection()
        return true
    }

    mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(objects)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst(undoStack.count - Self.undoLimit)
        }
        objects = next
        clearMissingSelection()
        return true
    }

    func hitTest(_ point: CGPoint) -> UUID? {
        AnnotationHitTesting.hitTest(objects: objects, point: point)
    }

    func object(id: UUID) -> AnnotationObject? {
        objects.first { $0.id == id }
    }

    // MARK: Private

    private mutating func pushSnapshot(_ snapshot: [AnnotationObject]) {
        undoStack.append(snapshot)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst(undoStack.count - Self.undoLimit)
        }
        redoStack.removeAll()
    }

    private mutating func clearMissingSelection() {
        if let selected = selectedObjectID,
           !objects.contains(where: { $0.id == selected }) {
            selectedObjectID = nil
        }
    }
}

// MARK: - Export math

enum CaptureExport {
    static func pixelSize(for selection: CGRect, scale: CGFloat) -> CGSize {
        CGSize(
            width: (selection.width * scale).rounded(),
            height: (selection.height * scale).rounded()
        )
    }

    static func pixelRect(for selection: CGRect, screenFrame: CGRect, scale: CGFloat) -> CGRect {
        let local = selection.standardized.offsetBy(
            dx: -screenFrame.minX,
            dy: -screenFrame.minY
        )
        let x = (local.minX * scale).rounded()
        let y = ((screenFrame.height - local.maxY) * scale).rounded()
        let width = (local.width * scale).rounded()
        let height = (local.height * scale).rounded()
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

// MARK: - Mosaic cache

/// Pre-bakes the pixelate/blur version of the selection image once per
/// (mode, intensity) so painting stays a cheap clip + draw.
final class MosaicImageCache {
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.countLimit = 8
    }

    func image(for base: CGImage, mode: MosaicMode, intensity: CGFloat) -> CGImage? {
        let rounded = max(1, intensity.rounded())
        let key = "\(ObjectIdentifier(base))|\(base.width)x\(base.height)|\(mode.rawValue)|\(Int(rounded))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let input = CIImage(cgImage: base)
        let output: CIImage
        switch mode {
        case .pixelate:
            output = input.applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: rounded,
                kCIInputCenterKey: CIVector(x: input.extent.midX, y: input.extent.midY)
            ])
        case .blur:
            output = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: rounded])
                .cropped(to: input.extent)
        }

        guard let result = context.createCGImage(output, from: input.extent) else { return nil }
        cache.setObject(result, forKey: key)
        return result
    }

    func clear() {
        cache.removeAllObjects()
    }
}

// MARK: - Renderer

enum AnnotationRenderer {
    static func intensityRange(for mode: MosaicMode) -> ClosedRange<CGFloat> {
        switch mode {
        case .pixelate: return 6...32
        case .blur: return 4...24
        }
    }

    /// Draws committed/draft objects in the AppKit bottom-left, selection-local
    /// coordinate system (no Y flip). `mosaicImage` returns the pre-baked
    /// filtered image for the selection at the requested mode/intensity.
    static func draw(
        objects: [AnnotationObject],
        in context: CGContext,
        selectionSize: CGSize,
        mosaicImage: ((MosaicMode, CGFloat) -> CGImage?)?
    ) {
        for object in objects {
            context.saveGState()
            if object.eraseStrokes.isEmpty {
                drawObject(object, in: context, selectionSize: selectionSize, mosaicImage: mosaicImage)
            } else {
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                drawObject(object, in: context, selectionSize: selectionSize, mosaicImage: mosaicImage)
                context.setBlendMode(.clear)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                for stroke in object.eraseStrokes {
                    context.setLineWidth(stroke.width)
                    context.beginPath()
                    if let first = stroke.points.first {
                        context.move(to: first)
                        for point in stroke.points.dropFirst() {
                            context.addLine(to: point)
                        }
                        if stroke.points.count == 1 {
                            context.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
                        }
                    }
                    context.strokePath()
                }
                context.endTransparencyLayer()
            }
            context.restoreGState()
        }
    }

    static func renderComposite(
        baseImage: CGImage,
        selection: CGRect,
        screenFrame: CGRect,
        scale: CGFloat,
        objects: [AnnotationObject],
        mosaicCache: MosaicImageCache
    ) -> CGImage? {
        let pixelRect = CaptureExport.pixelRect(
            for: selection,
            screenFrame: screenFrame,
            scale: scale
        )
        let width = Int(pixelRect.width)
        let height = Int(pixelRect.height)
        guard width > 0, height > 0 else { return nil }
        guard let cropped = baseImage.cropping(to: pixelRect),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else {
            return nil
        }

        // Bottom-left origin, no Y flip: draw the crop upright, then annotations
        // in selection-local AppKit points at native Retina resolution.
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)

        let selectionSize = selection.standardized.size
        draw(
            objects: objects,
            in: context,
            selectionSize: selectionSize,
            mosaicImage: { mode, intensity in
                mosaicCache.image(for: cropped, mode: mode, intensity: intensity)
            }
        )

        return context.makeImage()
    }

    // MARK: Object drawing

    private static func drawObject(
        _ object: AnnotationObject,
        in context: CGContext,
        selectionSize: CGSize,
        mosaicImage: ((MosaicMode, CGFloat) -> CGImage?)?
    ) {
        let style = object.style
        let stroke = cgColor(style.color)
        context.setStrokeColor(stroke)
        context.setFillColor(stroke)
        context.setLineWidth(style.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch object.kind {
        case .rectangle(let rect):
            if style.filled {
                context.fill(rect)
            } else {
                context.stroke(rect)
            }

        case .ellipse(let rect):
            if style.filled {
                context.fillEllipse(in: rect)
            } else {
                context.strokeEllipse(in: rect)
            }

        case .polyline(let points), .pen(let points):
            let path = smoothedPath(points)
            context.addPath(path)
            context.strokePath()

        case .highlighter(let points):
            let path = smoothedPath(points)
            context.addPath(path)
            context.strokePath()

        case .arrow(let start, let end):
            drawArrow(from: start, to: end, style: style, in: context)

        case .mosaic(let strokes, let rect, let mode, let region, let intensity):
            guard let provider = mosaicImage,
                  let filtered = provider(mode, intensity) else { return }
            context.saveGState()
            if region == .rectangle, let rect {
                context.addRect(rect.standardized)
                context.clip()
            } else {
                let clip = CGMutablePath()
                for points in strokes {
                    clip.addPath(smoothedPath(points))
                }
                let broad = clip.copy(
                    strokingWithWidth: max(style.lineWidth, 1),
                    lineCap: .round,
                    lineJoin: .round,
                    miterLimit: 10
                )
                context.addPath(broad)
                context.clip()
            }
            context.draw(filtered, in: CGRect(origin: .zero, size: selectionSize))
            context.restoreGState()

        case .text(let text, let origin, _):
            drawText(text, origin: origin, style: style, in: context)
        }
    }

    private static func drawArrow(
        from start: CGPoint,
        to end: CGPoint,
        style: AnnotationStyle,
        in context: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0.0001 else { return }
        let ux = dx / length
        let uy = dy / length
        let headLength = max(12, style.lineWidth * 3)
        let headWidth = max(10, style.lineWidth * 3)
        let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        let px = -uy
        let py = ux

        context.setLineWidth(style.lineWidth)
        context.setLineCap(.round)
        context.move(to: start)
        context.addLine(to: base)
        context.strokePath()

        context.beginPath()
        context.move(to: end)
        context.addLine(to: CGPoint(
            x: base.x + px * headWidth / 2,
            y: base.y + py * headWidth / 2
        ))
        context.addLine(to: CGPoint(
            x: base.x - px * headWidth / 2,
            y: base.y - py * headWidth / 2
        ))
        context.closePath()
        context.fillPath()
    }

    private static func drawText(
        _ text: String,
        origin: CGPoint,
        style: AnnotationStyle,
        in context: CGContext
    ) {
        let nsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: style.fontSize),
            .foregroundColor: NSColor(
                srgbRed: style.color.red,
                green: style.color.green,
                blue: style.color.blue,
                alpha: style.color.alpha
            )
        ]
        NSAttributedString(string: text, attributes: attributes).draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Helpers

    private static func cgColor(_ color: RGBAColor) -> CGColor {
        NSColor(
            srgbRed: color.red,
            green: color.green,
            blue: color.blue,
            alpha: color.alpha
        ).cgColor
    }

    private static func smoothedPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        if points.count == 1 {
            path.addEllipse(in: CGRect(x: first.x - 0.5, y: first.y - 0.5, width: 1, height: 1))
            return path
        }
        path.move(to: first)
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
            path.addQuadCurve(to: mid, control: current)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }
}

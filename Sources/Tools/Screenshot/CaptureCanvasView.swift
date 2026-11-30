import AppKit
import CoreGraphics

// MARK: - Session state

@available(macOS 14.0, *)
final class CaptureSessionState {
    let screens: [ScreenCaptureResult]
    var model: CaptureSessionModel
    var document = AnnotationDocument()
    var activeTool: AnnotationTool?
    var style = AnnotationStyle.defaults(for: .rectangle)
    var mosaicCache = MosaicImageCache()
    var showsMagnifier = true
    var magnifierUsesRGB = false

    init(screens: [ScreenCaptureResult], model: CaptureSessionModel) {
        self.screens = screens
        self.model = model
    }
}

@available(macOS 14.0, *)
protocol CaptureCanvasDelegate: AnyObject {
    func canvasDidChange(_ canvas: CaptureCanvasView)
    func canvasDidRequestToolbar(_ canvas: CaptureCanvasView)
    func canvasDidRequestCopy(_ canvas: CaptureCanvasView)
    func canvasDidRequestSave(_ canvas: CaptureCanvasView)
    func canvasDidRequestPin(_ canvas: CaptureCanvasView)
    func canvasDidRequestCancel(_ canvas: CaptureCanvasView)
    func canvasDidCopyColor(_ canvas: CaptureCanvasView, text: String)
    func canvasDidActivateScreen(_ canvas: CaptureCanvasView, screenIndex: Int)
    func canvasDidBeginInteractiveDrag(_ canvas: CaptureCanvasView)
    func canvasDidEndInteractiveDrag(_ canvas: CaptureCanvasView)
}

// MARK: - Canvas

@available(macOS 14.0, *)
final class CaptureCanvasView: NSView {
    weak var delegate: CaptureCanvasDelegate?
    let screenIndex: Int
    let session: CaptureSessionState

    private enum DragMode: Equatable {
        case none
        case selection
        case objectMove(id: UUID)
        case objectScale(id: UUID, handleIndex: Int, startBounds: CGRect)
        case arrowEnd(id: UUID, index: Int)
        case vertex(id: UUID, index: Int)
        case draft
        case eraser
    }

    private var dragMode: DragMode = .none
    private var lastCursor: CGPoint?
    private var lastDragPoint: CGPoint = .zero
    private var mouseDownPoint: CGPoint = .zero
    private var draftStart: CGPoint = .zero
    private var draftObject: AnnotationObject?
    private var eraserPoints: [CGPoint] = []
    private var polylinePreview: CGPoint?
    private var shiftWasDown = false
    private var dragCursor: NSCursor?
    private var hidesToolbarDuringDrag = false

    private var textEditor: NSTextView?
    private var textEditingObjectID: UUID?
    private var textEditOrigin: CGPoint = .zero
    private var textEditStyle: AnnotationStyle?
    private var isEditingText: Bool { textEditor != nil }

    private var mosaicBaseSelection: CGRect = .null
    private var mosaicBaseImage: CGImage?

    init(screenIndex: Int, session: CaptureSessionState) {
        self.screenIndex = screenIndex
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    var screenResult: ScreenCaptureResult? {
        session.screens.indices.contains(screenIndex) ? session.screens[screenIndex] : nil
    }

    private var screenFrame: CGRect { screenResult?.screenFrame ?? .zero }
    private var screenScale: CGFloat { screenResult?.scale ?? 1 }

    func refresh() {
        needsDisplay = true
    }

    // MARK: Coordinate helpers

    private func globalPoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x + screenFrame.minX, y: local.y + screenFrame.minY)
    }

    private func localSelectionPoint(_ global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - session.model.selection.minX, y: global.y - session.model.selection.minY)
    }

    private func viewPoint(fromSelection local: CGPoint) -> CGPoint {
        CGPoint(
            x: local.x + session.model.selection.minX - screenFrame.minX,
            y: local.y + session.model.selection.minY - screenFrame.minY
        )
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let screen = screenResult,
              let context = NSGraphicsContext.current?.cgContext else { return }

        let bounds = self.bounds
        context.draw(screen.image, in: bounds)

        let selection = session.model.selection
        let hasSelection = !selection.isEmpty

        if !hasSelection {
            context.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
            context.fill(bounds)
            let highlighted = localRect(session.model.highlightedFrame)
            if !highlighted.isEmpty {
                context.setStrokeColor(NSColor.systemBlue.cgColor)
                context.setLineWidth(2)
                context.stroke(highlighted)
            }
        } else {
            drawDim(around: localRect(selection), in: context, bounds: bounds)
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.setLineWidth(2)
            context.stroke(localRect(selection))
            drawSizeBadge(for: selection, scale: screen.scale, in: context)

            if session.document.objects.isEmpty && session.activeTool == nil {
                drawSelectionHandles(for: selection, in: context)
            }

            drawAnnotations(in: context)
        }

        drawMagnifier(in: context)
    }

    private func localRect(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
    }

    private func drawDim(around selection: CGRect, in context: CGContext, bounds: CGRect) {
        context.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        let bottom = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width,
                            height: max(0, selection.minY - bounds.minY))
        let top = CGRect(x: bounds.minX, y: selection.maxY, width: bounds.width,
                         height: max(0, bounds.maxY - selection.maxY))
        let left = CGRect(x: bounds.minX, y: selection.minY,
                          width: max(0, selection.minX - bounds.minX), height: selection.height)
        let right = CGRect(x: selection.maxX, y: selection.minY,
                           width: max(0, bounds.maxX - selection.maxX), height: selection.height)
        context.fill(bottom)
        context.fill(top)
        context.fill(left)
        context.fill(right)
    }

    private func drawSelectionHandles(for selection: CGRect, in context: CGContext) {
        // Match `CaptureSessionModel.handle(at:)`, which hit-tests with size 10.
        let handles = CaptureSessionModel.handles(for: selection, size: 10)
        for (_, rect) in handles {
            let local = localRect(rect)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(local)
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.setLineWidth(1)
            context.stroke(local)
        }
    }

    private func drawSizeBadge(for selection: CGRect, scale: CGFloat, in context: CGContext) {
        let size = CaptureExport.pixelSize(for: selection, scale: scale)
        let text = "\(Int(size.width)) × \(Int(size.height))"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let label = NSAttributedString(string: text, attributes: attributes)
        var origin = CGPoint(
            x: selection.minX - screenFrame.minX,
            y: selection.maxY - screenFrame.minY + 6
        )
        if origin.y + 16 > bounds.maxY {
            origin.y = selection.maxY - screenFrame.minY - 18
        }
        label.draw(at: origin)
    }

    private func drawAnnotations(in context: CGContext) {
        let selection = session.model.selection
        context.saveGState()
        context.translateBy(
            x: selection.minX - screenFrame.minX,
            y: selection.minY - screenFrame.minY
        )

        var objects = session.document.objects
        if let draft = draftObject {
            objects.append(draft)
        }
        if dragMode == .eraser, eraserPoints.count >= 2 {
            let preview = EraseStroke(
                points: eraserPoints.map { localSelectionPoint($0) },
                width: session.style.lineWidth
            )
            objects = objects.map { object in
                let touches = preview.points.contains {
                    AnnotationHitTesting.objectContains(
                        object,
                        point: $0,
                        tolerance: preview.width / 2 + 4
                    )
                }
                guard touches else { return object }
                var copy = object
                copy.eraseStrokes.append(preview)
                return copy
            }
        }
        AnnotationRenderer.draw(
            objects: objects,
            in: context,
            selectionSize: selection.size,
            mosaicImage: { [weak self] mode, intensity in
                self?.mosaicImage(mode: mode, intensity: intensity)
            }
        )

        if let selectedID = session.document.selectedObjectID,
           let object = session.document.object(id: selectedID) {
            drawSelectedObject(object, in: context)
        }

        if let draft = draftObject, session.activeTool == .polyline,
           let preview = polylinePreview, !draft.bounds.isEmpty {
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.setLineWidth(1)
            context.setLineDash(phase: 0, lengths: [4, 3])
            if case .polyline(let points) = draft.kind, let last = points.last {
                context.move(to: last)
                context.addLine(to: preview)
                context.strokePath()
            }
            context.setLineDash(phase: 0, lengths: [])
        }

        context.restoreGState()
    }

    private func drawSelectedObject(_ object: AnnotationObject, in context: CGContext) {
        let bounds = object.bounds
        context.saveGState()
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(bounds)
        context.setLineDash(phase: 0, lengths: [])

        switch object.kind {
        case .rectangle, .ellipse:
            drawHandleDots(controlPoints(for: bounds), in: context)
        case .mosaic(_, let rect, _, _, _):
            if let rect {
                drawHandleDots(controlPoints(for: rect.standardized), in: context)
            }
        case .arrow(let start, let end):
            drawHandleDots([start, end], in: context)
        case .polyline(let points):
            drawHandleDots(points, in: context)
        case .pen, .highlighter, .text:
            break
        }
        context.restoreGState()
    }

    private func drawHandleDots(_ points: [CGPoint], in context: CGContext) {
        context.setFillColor(NSColor.white.cgColor)
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        for point in points {
            let rect = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
            context.fill(rect)
            context.stroke(rect)
        }
    }

    private func controlPoints(for rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.midY)
        ]
    }

    // MARK: Magnifier

    private func drawMagnifier(in context: CGContext) {
        guard session.showsMagnifier,
              session.model.phase != .annotating,
              !isEditingText,
              let screen = screenResult,
              let cursor = lastCursor else { return }

        let localCursor = CGPoint(x: cursor.x - screenFrame.minX, y: cursor.y - screenFrame.minY)
        let panel = MagnifierMath.panelFrame(
            cursor: localCursor,
            screen: CGRect(origin: .zero, size: bounds.size)
        )
        guard panel.width > 0 else { return }

        let imageHeight = CGFloat(screen.image.height)
        let px = Int((localCursor.x * screenScale).rounded())
        let py = Int(((bounds.height - localCursor.y) * screenScale).rounded())

        context.saveGState()
        context.setFillColor(NSColor(white: 0.12, alpha: 0.92).cgColor)
        context.fill(panel)

        let zoomRect = CGRect(x: panel.minX, y: panel.maxY - 120, width: 120, height: 120)
        if screen.image.width >= MagnifierMath.sampleSide,
           screen.image.height >= MagnifierMath.sampleSide {
            let half = MagnifierMath.sampleSide / 2
            let x0 = max(0, min(px - half, screen.image.width - MagnifierMath.sampleSide))
            let y0 = max(0, min(py - half, screen.image.height - MagnifierMath.sampleSide))
            if let sample = screen.image.cropping(to: CGRect(
                x: x0, y: y0,
                width: MagnifierMath.sampleSide,
                height: MagnifierMath.sampleSide
            )) {
                context.interpolationQuality = .none
                context.draw(sample, in: zoomRect)
            }
        }

        // Crosshair at the zoom center.
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: zoomRect.midX, y: zoomRect.minY))
        context.addLine(to: CGPoint(x: zoomRect.midX, y: zoomRect.maxY))
        context.move(to: CGPoint(x: zoomRect.minX, y: zoomRect.midY))
        context.addLine(to: CGPoint(x: zoomRect.maxX, y: zoomRect.midY))
        context.strokePath()

        let color = pixelColor(atX: px, y: py, image: screen.image) ?? (0, 0, 0)
        let info = CGRect(x: panel.minX, y: panel.minY, width: 120, height: 44)
        context.setFillColor(NSColor(white: 0.08, alpha: 0.95).cgColor)
        context.fill(info)

        let swatch = CGRect(x: info.minX + 6, y: info.maxY - 18, width: 12, height: 12)
        context.setFillColor(NSColor(
            srgbRed: CGFloat(color.0) / 255,
            green: CGFloat(color.1) / 255,
            blue: CGFloat(color.2) / 255,
            alpha: 1
        ).cgColor)
        context.fill(swatch)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.4).cgColor)
        context.stroke(swatch)

        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.white
        ]
        let valueText = session.magnifierUsesRGB
            ? MagnifierMath.rgbText(red: color.0, green: color.1, blue: color.2)
            : MagnifierMath.hex(red: color.0, green: color.1, blue: color.2)
        NSAttributedString(string: valueText, attributes: textAttributes)
            .draw(at: CGPoint(x: info.minX + 22, y: info.maxY - 18))

        let coordText = "(\(Int(localCursor.x)), \(Int(localCursor.y)))"
        NSAttributedString(string: coordText, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.7)
        ]).draw(at: CGPoint(x: info.minX + 6, y: info.maxY - 32))

        NSAttributedString(string: L("Shift 切换 / C 复制色值", "Shift toggles / C copies", "Shift — формат / C — копия"), attributes: [
            .font: NSFont.systemFont(ofSize: 8),
            .foregroundColor: NSColor.white.withAlphaComponent(0.5)
        ]).draw(at: CGPoint(x: info.minX + 6, y: info.minY + 5))

        _ = imageHeight
        context.restoreGState()
    }

    private func pixelColor(atX x: Int, y: Int, image: CGImage) -> (UInt8, UInt8, UInt8)? {
        let cx = max(0, min(x, image.width - 1))
        let cy = max(0, min(y, image.height - 1))
        guard let pixel = image.cropping(to: CGRect(x: cx, y: cy, width: 1, height: 1)) else {
            return nil
        }
        var data = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &data,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (data[0], data[1], data[2])
    }

    private func currentColorText() -> String? {
        guard let cursor = lastCursor,
              let screen = screenResult else { return nil }
        let localCursor = CGPoint(x: cursor.x - screenFrame.minX, y: cursor.y - screenFrame.minY)
        let px = Int((localCursor.x * screenScale).rounded())
        let py = Int(((bounds.height - localCursor.y) * screenScale).rounded())
        guard let color = pixelColor(atX: px, y: py, image: screen.image) else { return nil }
        return session.magnifierUsesRGB
            ? MagnifierMath.rgbText(red: color.0, green: color.1, blue: color.2)
            : MagnifierMath.hex(red: color.0, green: color.1, blue: color.2)
    }

    private func mosaicImage(mode: MosaicMode, intensity: CGFloat) -> CGImage? {
        let selection = session.model.selection
        if selection != mosaicBaseSelection || mosaicBaseImage == nil {
            mosaicBaseSelection = selection
            if let image = screenResult?.image {
                let rect = CaptureExport.pixelRect(
                    for: selection,
                    screenFrame: screenFrame,
                    scale: screenScale
                )
                mosaicBaseImage = image.cropping(to: rect)
            } else {
                mosaicBaseImage = nil
            }
        }
        guard let base = mosaicBaseImage else { return nil }
        return session.mosaicCache.image(for: base, mode: mode, intensity: intensity)
    }

    // MARK: Tracking and pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    /// The toolbar and the inline text editor own the cursor while the pointer
    /// is over them; the canvas must not overwrite their arrow/hand/I-beam with
    /// its own crosshair/resize cursor.
    private func isPointerOverSubview(_ event: NSEvent) -> Bool {
        let local = convert(event.locationInWindow, from: nil)
        return subviews.contains { !$0.isHidden && $0.frame.contains(local) }
    }

    /// Picks the resize/move cursor for whatever control is under `point`.
    /// Selection handles win over selected-object controls, which win over
    /// "inside the selection/object" (open hand).
    private func preferredCursor(atGlobal point: CGPoint) -> NSCursor {
        if let handle = session.model.handle(at: point) {
            return Self.cursor(for: handle)
        }
        let local = localSelectionPoint(point)
        if let id = session.document.selectedObjectID,
           let object = session.document.object(id: id),
           let cursor = objectCursor(object, local: local) {
            return cursor
        }
        if session.model.phase == .selected,
           !session.model.selection.isEmpty,
           session.model.selection.contains(point) {
            return .openHand
        }
        return .crosshair
    }

    private static let controlHandleOrder: [SelectionHandle] = [
        .topLeft, .top, .topRight, .right,
        .bottomRight, .bottom, .bottomLeft, .left
    ]

    private static let diagonalNWSE = makeDiagonalCursor("arrow.up.left.and.arrow.down.right")
    private static let diagonalNESW = makeDiagonalCursor("arrow.up.right.and.arrow.down.left")

    private static func makeDiagonalCursor(_ symbol: String) -> NSCursor {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        guard let image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(configuration) else {
            return .resizeUpDown
        }
        return NSCursor(
            image: image,
            hotSpot: NSPoint(x: image.size.width / 2, y: image.size.height / 2)
        )
    }

    private static func cursor(for handle: SelectionHandle) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch handle {
            case .topLeft: position = .topLeft
            case .top: position = .top
            case .topRight: position = .topRight
            case .right: position = .right
            case .bottomRight: position = .bottomRight
            case .bottom: position = .bottom
            case .bottomLeft: position = .bottomLeft
            case .left: position = .left
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        switch handle {
        case .topLeft, .bottomRight: return diagonalNWSE
        case .topRight, .bottomLeft: return diagonalNESW
        case .top, .bottom: return .resizeUpDown
        case .left, .right: return .resizeLeftRight
        }
    }

    private static func cursor(forControlIndex index: Int) -> NSCursor {
        guard controlHandleOrder.indices.contains(index) else { return .crosshair }
        return cursor(for: controlHandleOrder[index])
    }

    private func objectCursor(_ object: AnnotationObject, local: CGPoint) -> NSCursor? {
        switch object.kind {
        case .rectangle, .ellipse:
            let bounds = object.bounds
            if let index = controlPoints(for: bounds).firstIndex(where: { distance($0, local) <= 7 }) {
                return Self.cursor(forControlIndex: index)
            }
            if bounds.insetBy(dx: -4, dy: -4).contains(local) { return .openHand }
        case .mosaic(_, let rect, _, _, _):
            if let rect {
                let bounds = rect.standardized
                if let index = controlPoints(for: bounds).firstIndex(where: { distance($0, local) <= 7 }) {
                    return Self.cursor(forControlIndex: index)
                }
            }
            if object.bounds.insetBy(dx: -4, dy: -4).contains(local) { return .openHand }
        case .arrow(let start, let end):
            if distance(start, local) <= 7 || distance(end, local) <= 7 { return .openHand }
            if object.bounds.insetBy(dx: -4, dy: -4).contains(local) { return .openHand }
        case .polyline(let points):
            if points.contains(where: { distance($0, local) <= 7 }) { return .openHand }
            if object.bounds.insetBy(dx: -4, dy: -4).contains(local) { return .openHand }
        case .pen, .highlighter, .text:
            if object.bounds.insetBy(dx: -8, dy: -8).contains(local) { return .openHand }
        }
        return nil
    }

    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isPointerOverSubview(event) else { return }
        let point = globalPoint(event)
        lastCursor = point
        preferredCursor(atGlobal: point).set()

        if session.model.phase == .detecting {
            if window?.isKeyWindow != true {
                delegate?.canvasDidActivateScreen(self, screenIndex: screenIndex)
            }
            session.model.hover(at: point)
        }

        if dragMode == .none, isEditingText == false,
           session.document.selectedObjectID == nil,
           session.activeTool == .polyline,
           let draft = draftObject, case .polyline(let points) = draft.kind,
           let last = points.last {
            polylinePreview = constrainedPoint(from: last, to: localSelectionPoint(point), snap45: event.modifierFlags.contains(.shift))
        }

        refresh()
    }

    override func mouseDown(with event: NSEvent) {
        let point = globalPoint(event)
        lastCursor = point
        mouseDownPoint = point
        lastDragPoint = point
        dragCursor = preferredCursor(atGlobal: point)
        window?.makeFirstResponder(self)

        if isEditingText {
            commitActiveTextIfNeeded()
            return
        }

        let phase = session.model.phase
        let hitSelectionHandle = phase == .selected && session.model.handle(at: point) != nil
        if phase == .selected || phase == .annotating {
            handleAnnotatingMouseDown(at: point, event: event)
        } else {
            session.model.pointerDown(at: point)
            dragMode = .selection
            refresh()
        }

        // Stretching a selection or annotation should not have the toolbar
        // under the cursor; restore it when the drag ends.
        switch dragMode {
        case .objectScale, .arrowEnd, .vertex:
            beginToolbarHide()
        case .selection where hitSelectionHandle:
            beginToolbarHide()
        default:
            break
        }
    }

    private func beginToolbarHide() {
        guard !hidesToolbarDuringDrag else { return }
        hidesToolbarDuringDrag = true
        delegate?.canvasDidBeginInteractiveDrag(self)
    }

    private func endToolbarHideIfNeeded() {
        guard hidesToolbarDuringDrag else { return }
        hidesToolbarDuringDrag = false
        delegate?.canvasDidEndInteractiveDrag(self)
    }

    private func handleAnnotatingMouseDown(at point: CGPoint, event: NSEvent) {
        let local = localSelectionPoint(point)
        let selection = session.model.selection

        // 1. Control point of the currently selected object.
        if let selectedID = session.document.selectedObjectID,
           let object = session.document.object(id: selectedID) {
            if let handleIndex = handleIndexHit(object: object, point: local) {
                session.document.beginInteractiveEdit()
                if case .rectangle = object.kind {
                    dragMode = .objectScale(id: selectedID, handleIndex: handleIndex, startBounds: object.bounds)
                } else if case .ellipse = object.kind {
                    dragMode = .objectScale(id: selectedID, handleIndex: handleIndex, startBounds: object.bounds)
                } else if case .mosaic(_, let rect, _, _, _) = object.kind, rect != nil {
                    dragMode = .objectScale(id: selectedID, handleIndex: handleIndex, startBounds: object.bounds)
                } else if case .arrow = object.kind {
                    dragMode = .arrowEnd(id: selectedID, index: handleIndex)
                } else if case .polyline = object.kind {
                    dragMode = .vertex(id: selectedID, index: handleIndex)
                } else {
                    dragMode = .objectMove(id: selectedID)
                }
                refresh()
                return
            }
        }

        // 2. Existing object under the cursor (not while erasing).
        if session.activeTool != .eraser, let hit = session.document.hitTest(local) {
            if event.clickCount >= 2,
               let object = session.document.object(id: hit),
               case .text(let text, let origin, _) = object.kind {
                session.document.select(id: hit)
                beginTextEditing(text: text, origin: origin, style: object.style, objectID: hit)
                return
            }
            session.document.select(id: hit)
            session.document.beginInteractiveEdit()
            if let object = session.document.object(id: hit), event.clickCount >= 2 {
                if case .text(let text, let origin, _) = object.kind {
                    beginTextEditing(text: text, origin: origin, style: object.style, objectID: hit)
                    return
                }
            }
            dragMode = .objectMove(id: hit)
            delegate?.canvasDidChange(self)
            refresh()
            return
        }

        // 3. Creating a new annotation inside the selection.
        if let tool = session.activeTool, selection.contains(point) {
            switch tool {
            case .text:
                beginTextEditing(text: "", origin: local, style: session.style, objectID: nil)
            case .polyline:
                if draftObject == nil {
                    draftStart = local
                    draftObject = AnnotationObject(
                        kind: .polyline(points: [local]),
                        style: session.style
                    )
                } else if let draft = draftObject, case .polyline(var points) = draft.kind {
                    let target = event.modifierFlags.contains(.shift)
                        ? constrainedPoint(from: points.last ?? local, to: local, snap45: true)
                        : local
                    points.append(target)
                    draftObject?.kind = .polyline(points: points)
                }
                polylinePreview = local
                refresh()
            case .eraser:
                eraserPoints = [point]
                dragMode = .eraser
                refresh()
            default:
                beginDraft(tool: tool, at: local)
            }
            return
        }

        // 4. Plain selection editing (only when there are no annotations).
        if session.activeTool == nil && session.document.objects.isEmpty {
            if event.clickCount >= 2 {
                delegate?.canvasDidRequestCopy(self)
                return
            }
            session.model.pointerDown(at: point)
            dragMode = .selection
            refresh()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = globalPoint(event)
        lastCursor = point
        (dragCursor ?? preferredCursor(atGlobal: point)).set()
        let shift = event.modifierFlags.contains(.shift)
        let local = localSelectionPoint(point)

        switch dragMode {
        case .selection:
            session.model.pointerDragged(to: point)
            refresh()

        case .objectMove(let id):
            let delta = CGSize(width: point.x - lastDragPoint.x, height: point.y - lastDragPoint.y)
            session.document.updateInPlace(id: id) { $0.translate(dx: delta.width, dy: delta.height) }
            lastDragPoint = point
            refresh()

        case .objectScale(let id, let handleIndex, let startBounds):
            guard let object = session.document.object(id: id) else { return }
            let newBounds = scaledBounds(startBounds, handleIndex: handleIndex, to: local, shift: shift, isEllipse: {
                if case .ellipse = object.kind { return true }
                return false
            }())
            session.document.updateInPlace(id: id) { $0.setBounds(newBounds) }
            refresh()

        case .arrowEnd(let id, let index):
            guard let object = session.document.object(id: id),
                  case .arrow(let start, let end) = object.kind else { return }
            session.document.updateInPlace(id: id) { obj in
                if index == 0 {
                    obj.setArrowEndpoints(start: local, end: end)
                } else {
                    obj.setArrowEndpoints(start: start, end: local)
                }
            }
            refresh()

        case .vertex(let id, let index):
            session.document.updateInPlace(id: id) { $0.setPolylinePoint(index: index, to: local) }
            refresh()

        case .draft:
            updateDraft(to: local, shift: shift)
            refresh()

        case .eraser:
            eraserPoints.append(point)
            refresh()

        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = globalPoint(event)
        switch dragMode {
        case .selection:
            session.model.pointerUp(at: point)
            delegate?.canvasDidChange(self)
        case .objectMove, .objectScale, .arrowEnd, .vertex:
            session.document.commitInteractiveEdit()
            delegate?.canvasDidChange(self)
        case .draft:
            commitDraft()
        case .eraser:
            commitEraser(at: point)
        case .none:
            break
        }
        dragMode = .none
        dragCursor = nil
        lastDragPoint = point
        preferredCursor(atGlobal: point).set()
        refresh()
        endToolbarHideIfNeeded()
    }

    override func rightMouseDown(with event: NSEvent) {
        if draftObject != nil, session.activeTool == .polyline {
            commitPolyline()
            return
        }
        if session.model.phase == .selected && session.document.objects.isEmpty {
            session.model.resetToDetecting()
            delegate?.canvasDidChange(self)
            refresh()
            return
        }
        if session.model.phase == .detecting {
            delegate?.canvasDidRequestCancel(self)
            return
        }
        if session.document.selectedObjectID != nil {
            session.document.select(id: nil)
            refresh()
            return
        }
        if session.activeTool != nil {
            session.activeTool = nil
            session.model.setAnnotating(false)
            draftObject = nil
            delegate?.canvasDidChange(self)
            refresh()
            return
        }
        delegate?.canvasDidRequestCancel(self)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == 53 { // Esc
            if isEditingText {
                commitActiveTextIfNeeded()
            } else if session.document.selectedObjectID != nil {
                session.document.select(id: nil)
                refresh()
            } else {
                delegate?.canvasDidRequestCancel(self)
            }
            return
        }

        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            if draftObject != nil, session.activeTool == .polyline {
                commitPolyline()
            } else {
                delegate?.canvasDidRequestCopy(self)
            }
            return
        }

        if flags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c":
                delegate?.canvasDidRequestCopy(self)
                return
            case "s":
                delegate?.canvasDidRequestSave(self)
                return
            case "t":
                delegate?.canvasDidRequestPin(self)
                return
            case "z":
                if flags.contains(.shift) {
                    if session.document.redo() { refresh(); delegate?.canvasDidChange(self) }
                } else if session.document.undo() {
                    refresh()
                    delegate?.canvasDidChange(self)
                }
                return
            default:
                break
            }
        }

        switch event.keyCode {
        case 51, 117: // Delete / Forward Delete
            if let id = session.document.selectedObjectID {
                session.document.remove(id: id)
                delegate?.canvasDidChange(self)
                refresh()
            }
        case 123, 124, 125, 126: // arrows
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : (event.keyCode == 124 ? step : 0)
            let dy: CGFloat = event.keyCode == 125 ? -step : (event.keyCode == 126 ? step : 0)
            if session.document.objects.isEmpty && session.activeTool == nil {
                session.model.nudgeSelection(dx: dx, dy: dy)
                delegate?.canvasDidChange(self)
                refresh()
            } else if let id = session.document.selectedObjectID {
                session.document.mutate(id: id) { $0.translate(dx: dx, dy: dy) }
                delegate?.canvasDidChange(self)
                refresh()
            }
        default:
            if (event.charactersIgnoringModifiers?.lowercased() == "c"),
               session.model.phase == .detecting || session.model.phase == .dragging,
               let text = currentColorText() {
                delegate?.canvasDidCopyColor(self, text: text)
                return
            }
            super.keyDown(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        // Shift is a toggle (press to switch HEX/RGB), not a momentary hold:
        // releasing Shift must not flip the readout back.
        let shiftDown = event.modifierFlags.contains(.shift)
        if shiftDown && !shiftWasDown {
            session.magnifierUsesRGB.toggle()
            if isEditingText == false { refresh() }
        }
        shiftWasDown = shiftDown
        super.flagsChanged(with: event)
    }

    // MARK: Draft creation

    private func beginDraft(tool: AnnotationTool, at local: CGPoint) {
        draftStart = local
        let style = session.style
        let kind: AnnotationKind
        switch tool {
        case .rectangle: kind = .rectangle(CGRect(origin: local, size: .zero))
        case .ellipse: kind = .ellipse(CGRect(origin: local, size: .zero))
        case .arrow: kind = .arrow(start: local, end: local)
        case .pen: kind = .pen(points: [local])
        case .highlighter: kind = .highlighter(points: [local])
        case .mosaic:
            if style.mosaicRegion == .rectangle {
                kind = .mosaic(strokes: [], rect: CGRect(origin: local, size: .zero),
                               mode: style.mosaicMode, region: .rectangle, intensity: style.mosaicIntensity)
            } else {
                kind = .mosaic(strokes: [[local]], rect: nil,
                               mode: style.mosaicMode, region: .brush, intensity: style.mosaicIntensity)
            }
        case .polyline, .text, .eraser:
            return
        }
        draftObject = AnnotationObject(kind: kind, style: style)
        dragMode = .draft
    }

    private func updateDraft(to local: CGPoint, shift: Bool) {
        guard let draft = draftObject else { return }
        var updated = draft
        switch draft.kind {
        case .rectangle:
            updated.kind = .rectangle(rect(from: draftStart, to: local, square: shift))
        case .ellipse:
            updated.kind = .ellipse(rect(from: draftStart, to: local, square: shift))
        case .arrow(let start, _):
            let end = shift ? constrainedPoint(from: start, to: local, snap45: true) : local
            updated.kind = .arrow(start: start, end: end)
        case .pen(var points):
            points.append(local)
            updated.kind = .pen(points: points)
        case .highlighter(var points):
            let point = shift ? CGPoint(x: local.x, y: draftStart.y) : local
            points.append(point)
            updated.kind = .highlighter(points: points)
        case .mosaic(let strokes, _, let mode, let region, let intensity):
            if region == .rectangle {
                updated.kind = .mosaic(strokes: [], rect: rect(from: draftStart, to: local, square: shift),
                                       mode: mode, region: .rectangle, intensity: intensity)
            } else {
                var updatedStrokes = strokes
                if updatedStrokes.isEmpty { updatedStrokes = [[draftStart]] }
                updatedStrokes[updatedStrokes.count - 1].append(local)
                updated.kind = .mosaic(strokes: updatedStrokes, rect: nil,
                                       mode: mode, region: .brush, intensity: intensity)
            }
        case .polyline, .text:
            break
        }
        draftObject = updated
    }

    private func commitDraft() {
        guard let draft = draftObject else { return }
        draftObject = nil
        guard draftIsValid(draft) else { refresh(); return }
        session.document.add(draft)
        delegate?.canvasDidChange(self)
        refresh()
    }

    private func draftIsValid(_ object: AnnotationObject) -> Bool {
        switch object.kind {
        case .rectangle(let rect), .ellipse(let rect):
            return rect.width >= 2 && rect.height >= 2
        case .arrow(let start, let end):
            return (start.x - end.x) * (start.x - end.x) + (start.y - end.y) * (start.y - end.y) >= 4
        case .pen(let points), .highlighter(let points):
            return points.count >= 2
        case .mosaic(_, let rect, _, let region, _):
            if region == .rectangle {
                return (rect?.width ?? 0) >= 2 && (rect?.height ?? 0) >= 2
            }
            return true
        case .polyline(let points):
            return points.count >= 2
        case .text:
            return true
        }
    }

    private func commitPolyline() {
        guard let draft = draftObject else { return }
        draftObject = nil
        polylinePreview = nil
        if draftIsValid(draft) {
            session.document.add(draft)
            delegate?.canvasDidChange(self)
        }
        refresh()
    }

    private func commitEraser(at point: CGPoint) {
        defer { eraserPoints = [] }
        guard !eraserPoints.isEmpty else { return }
        if eraserPoints.count == 1 ||
            distance(eraserPoints.first!, point) <= CaptureSessionModel.clickTolerance {
            if let id = session.document.eraseClick(at: localSelectionPoint(point)) {
                _ = id
                delegate?.canvasDidChange(self)
            }
        } else {
            let stroke = EraseStroke(
                points: eraserPoints.map { localSelectionPoint($0) },
                width: session.style.lineWidth
            )
            if !session.document.eraseStroke(stroke).isEmpty {
                delegate?.canvasDidChange(self)
            }
        }
    }

    // MARK: Text editing

    private func beginTextEditing(
        text: String,
        origin: CGPoint,
        style: AnnotationStyle,
        objectID: UUID?
    ) {
        commitActiveTextIfNeeded()
        textEditingObjectID = objectID
        textEditOrigin = origin
        textEditStyle = style

        let viewOrigin = viewPoint(fromSelection: origin)
        let height = max(24, style.fontSize * 1.4)
        let editor = NSTextView(frame: CGRect(x: viewOrigin.x, y: viewOrigin.y, width: 240, height: height))
        editor.string = text
        editor.font = NSFont.systemFont(ofSize: style.fontSize)
        editor.textColor = NSColor(
            srgbRed: style.color.red,
            green: style.color.green,
            blue: style.color.blue,
            alpha: style.color.alpha
        )
        editor.drawsBackground = false
        editor.isRichText = false
        editor.isEditable = true
        editor.isVerticallyResizable = true
        editor.textContainerInset = .zero
        editor.delegate = self
        editor.wantsLayer = true
        editor.layer?.borderColor = NSColor.systemBlue.cgColor
        editor.layer?.borderWidth = 1
        addSubview(editor)
        textEditor = editor
        window?.makeFirstResponder(editor)
        refresh()
    }

    func commitActiveTextIfNeeded() {
        guard let editor = textEditor, let style = textEditStyle else { return }
        let text = editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let objectID = textEditingObjectID
        let origin = textEditOrigin

        editor.removeFromSuperview()
        textEditor = nil
        textEditingObjectID = nil
        textEditStyle = nil

        if text.isEmpty {
            if let objectID {
                session.document.remove(id: objectID)
                delegate?.canvasDidChange(self)
            }
        } else {
            let size = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: style.fontSize)])
            if let objectID {
                session.document.mutate(id: objectID) { object in
                    object.setText(text)
                    object.setBounds(CGRect(origin: origin, size: size))
                }
            } else {
                let object = AnnotationObject(
                    kind: .text(text, origin: origin, size: size),
                    style: style
                )
                session.document.add(object)
            }
            delegate?.canvasDidChange(self)
        }
        window?.makeFirstResponder(self)
        refresh()
    }

    // MARK: Drag helpers

    private func handleIndexHit(object: AnnotationObject, point: CGPoint) -> Int? {
        switch object.kind {
        case .rectangle, .ellipse:
            return controlPoints(for: object.bounds).firstIndex { distance($0, point) <= 7 }
        case .mosaic(_, let rect, _, _, _):
            guard let rect else { return nil }
            return controlPoints(for: rect.standardized).firstIndex { distance($0, point) <= 7 }
        case .arrow(let start, let end):
            if distance(start, point) <= 7 { return 0 }
            if distance(end, point) <= 7 { return 1 }
            return nil
        case .polyline(let points):
            return points.firstIndex { distance($0, point) <= 7 }
        case .pen, .highlighter, .text:
            return nil
        }
    }

    private func scaledBounds(
        _ start: CGRect,
        handleIndex: Int,
        to point: CGPoint,
        shift: Bool,
        isEllipse: Bool
    ) -> CGRect {
        var minX = start.minX
        var maxX = start.maxX
        var minY = start.minY
        var maxY = start.maxY
        switch handleIndex {
        case 0: minX = point.x; maxY = point.y
        case 1: maxY = point.y
        case 2: maxX = point.x; maxY = point.y
        case 3: maxX = point.x
        case 4: maxX = point.x; minY = point.y
        case 5: minY = point.y
        case 6: minX = point.x; minY = point.y
        case 7: minX = point.x
        default: break
        }
        var rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).standardized
        _ = isEllipse
        if shift {
            let side = max(rect.width, rect.height)
            rect = CGRect(origin: rect.origin, size: CGSize(width: side, height: side))
        }
        return rect
    }

    private func rect(from start: CGPoint, to point: CGPoint, square: Bool) -> CGRect {
        var end = point
        if square {
            let dx = point.x - start.x
            let dy = point.y - start.y
            let side = max(abs(dx), abs(dy))
            end = CGPoint(
                x: start.x + (dx < 0 ? -side : side),
                y: start.y + (dy < 0 ? -side : side)
            )
        }
        return CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func constrainedPoint(from start: CGPoint, to point: CGPoint, snap45: Bool) -> CGPoint {
        guard snap45 else { return point }
        let dx = point.x - start.x
        let dy = point.y - start.y
        let length = (dx * dx + dy * dy).squareRoot()
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

// MARK: - NSTextViewDelegate

@available(macOS 14.0, *)
extension CaptureCanvasView: NSTextViewDelegate {
    func textView(
        _ textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) &&
            NSEvent.modifierFlags.contains(.command) {
            commitActiveTextIfNeeded()
            return true
        }
        return false
    }
}

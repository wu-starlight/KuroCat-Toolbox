import AppKit
import Foundation

// MARK: - Viewport

/// Pure geometry for the split-compare canvas. Keeping the pan/zoom/divider
/// math in a value type makes it directly testable without a window.
struct SplitCompareViewport {
    static let minZoom: CGFloat = 0.1
    static let maxZoom: CGFloat = 8.0

    private var zoomStorage: CGFloat = 1
    private var dividerStorage: CGFloat = 0.5

    /// Effective scale when not in fit mode. Clamped to `0.1...8.0`.
    var zoom: CGFloat {
        get { zoomStorage }
        set { zoomStorage = min(Self.maxZoom, max(Self.minZoom, newValue)) }
    }

    /// Offset of the image in view coordinates. Positive moves the image
    /// right/up on screen.
    var panOffset: CGPoint = .zero

    /// Position of the split line inside the image rect, clamped to `0...1`.
    var dividerFraction: CGFloat {
        get { dividerStorage }
        set { dividerStorage = min(1, max(0, newValue)) }
    }

    /// Fit mode shows the whole image at the largest scale that fits the view.
    var fitMode: Bool = true

    /// Scale the image is actually drawn at. Fit mode ignores `zoom`.
    func effectiveScale(viewSize: CGSize, imageSize: CGSize) -> CGFloat {
        guard viewSize.width > 0, viewSize.height > 0,
              imageSize.width > 0, imageSize.height > 0 else {
            return zoomStorage
        }
        if fitMode {
            return min(viewSize.width / imageSize.width,
                       viewSize.height / imageSize.height)
        }
        return zoomStorage
    }

    /// The on-screen rect for the image, centred in the view plus `panOffset`.
    func imageRect(viewSize: CGSize, imageSize: CGSize) -> CGRect {
        let scale = effectiveScale(viewSize: viewSize, imageSize: imageSize)
        let size = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        let origin = CGPoint(
            x: (viewSize.width - size.width) / 2 + panOffset.x,
            y: (viewSize.height - size.height) / 2 + panOffset.y
        )
        return CGRect(origin: origin, size: size)
    }

    /// Zooms while keeping the image point under `anchor` stationary. Manual
    /// zoom always leaves fit mode.
    mutating func setZoom(
        _ value: CGFloat,
        around anchor: CGPoint,
        viewSize: CGSize,
        imageSize: CGSize
    ) {
        let oldScale = effectiveScale(viewSize: viewSize, imageSize: imageSize)
        let clamped = min(Self.maxZoom, max(Self.minZoom, value))
        guard oldScale > 0, imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else {
            zoomStorage = clamped
            fitMode = false
            return
        }

        let oldRect = imageRect(viewSize: viewSize, imageSize: imageSize)
        let anchorImageX = (anchor.x - oldRect.minX) / oldScale
        let anchorImageY = (anchor.y - oldRect.minY) / oldScale

        zoomStorage = clamped
        fitMode = false

        let newWidth = imageSize.width * clamped
        let newHeight = imageSize.height * clamped
        let centredX = (viewSize.width - newWidth) / 2
        let centredY = (viewSize.height - newHeight) / 2
        panOffset = CGPoint(
            x: anchor.x - anchorImageX * clamped - centredX,
            y: anchor.y - anchorImageY * clamped - centredY
        )
    }
}

// MARK: - Comparison summary

/// Formats the Squoosh-style bottom line, e.g.
/// `PNG 2560×1440 · 1.84 MB → JPEG · 246 KB -87%`.
enum ImageSizeDeltaFormatter {
    static func format(
        originalBytes: Int,
        outputBytes: Int,
        srcSize: (Int, Int),
        dstSize: (Int, Int),
        srcFormat: String,
        dstFormat: ImageOutputFormat
    ) -> (text: String, isSmaller: Bool?) {
        let source = "\(srcFormat.uppercased()) \(srcSize.0)×\(srcSize.1)"
            + " · \(byteText(originalBytes))"

        var destination = dstFormat.displayName
        if dstSize.0 > 0, dstSize.1 > 0,
           dstSize.0 != srcSize.0 || dstSize.1 != srcSize.1 {
            destination += " \(dstSize.0)×\(dstSize.1)"
        }
        destination += " · \(byteText(outputBytes))"

        guard originalBytes > 0 else {
            return ("\(source) → \(destination)", nil)
        }

        let delta = Double(outputBytes - originalBytes)
            / Double(originalBytes) * 100
        let rounded = Int(delta.rounded())
        let sign = rounded > 0 ? "+" : ""
        let percent = "\(sign)\(rounded)%"
        let isSmaller: Bool? = outputBytes == originalBytes
            ? nil
            : outputBytes < originalBytes
        return ("\(source) → \(destination) \(percent)", isSmaller)
    }

    /// Compact decimal size, matching Finder's units (1 MB = 1,000,000 B).
    private static func byteText(_ bytes: Int) -> String {
        let value = max(0, bytes)
        let locale = Locale(identifier: "en_US_POSIX")
        if value >= 1_000_000 {
            return String(
                format: "%.2f MB",
                locale: locale,
                Double(value) / 1_000_000
            )
        }
        if value >= 10_000 {
            return String(
                format: "%.0f KB",
                locale: locale,
                Double(value) / 1_000
            )
        }
        if value >= 1_000 {
            return String(
                format: "%.1f KB",
                locale: locale,
                Double(value) / 1_000
            )
        }
        return "\(value) B"
    }
}

// MARK: - Canvas

/// Native split-compare surface: checkerboard backdrop, clipped original /
/// processed halves, draggable divider, pan/zoom and floating overlays.
final class SplitCompareCanvasView: NSView {
    /// Half-width of the always-draggable vertical divider hit strip.
    static let dividerHitHalfWidth: CGFloat = 10

    /// Preview backdrop only; never changes exported pixels or alpha.
    enum BackgroundStyle: Int {
        case checkerboard = 0
        case white
        case black
        case darkGray

        init(popupIndex: Int) {
            self = BackgroundStyle(rawValue: popupIndex) ?? .checkerboard
        }
    }

    var onOpenFilesRequested: (() -> Void)?
    var onFilesDropped: (([URL]) -> Void)?
    var onZoomChanged: ((Int) -> Void)?

    private(set) var viewport = SplitCompareViewport()
    private(set) var backgroundStyle: BackgroundStyle = .checkerboard
    /// Applied to the left-hand original only; the right-hand preview is
    /// already rotated by the encoder.
    private(set) var originalRotationQuarterTurns = 0

    private var originalImage: CGImage?
    private var processedImage: CGImage?
    private var isEmpty = true
    private var isLoading = false
    private var isAnimated = false
    private var comparisonText: String?
    private var comparisonIsSmaller: Bool?
    private var isDropTargetActive = false

    private var isDraggingDivider = false
    private var isPanning = false
    private var lastDragPoint = CGPoint.zero

    private let spinner = NSProgressIndicator()

    private static let checkerTile: NSImage = {
        let tile = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor(white: 0.93, alpha: 1).setFill()
            NSBezierPath(rect: rect).fill()
            NSColor(white: 0.82, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 8, y: 0, width: 8, height: 8)).fill()
            NSBezierPath(rect: NSRect(x: 0, y: 8, width: 8, height: 8)).fill()
            return true
        }
        return tile
    }()

    // MARK: Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        // macOS 14+ NSView no longer clips by default; without this, a zoomed
        // and panned image paints over the inspector and top bar.
        clipsToBounds = true
        layer?.masksToBounds = true
        registerForDraggedTypes([.fileURL])

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true
        addSubview(spinner)
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: Public API

    func setImages(original: CGImage?, processed: CGImage?) {
        self.originalImage = original
        self.processedImage = processed
        if original != nil || processed != nil {
            isEmpty = false
        }
        window?.invalidateCursorRects(for: self)
        notifyZoomChanged()
        needsDisplay = true
    }

    func setBackgroundStyle(_ style: BackgroundStyle) {
        guard style != backgroundStyle else { return }
        backgroundStyle = style
        needsDisplay = true
    }

    func setOriginalRotation(_ quarterTurns: Int) {
        let normalized = ((quarterTurns % 4) + 4) % 4
        guard normalized != originalRotationQuarterTurns else { return }
        originalRotationQuarterTurns = normalized
        window?.invalidateCursorRects(for: self)
        notifyZoomChanged()
        needsDisplay = true
    }

    func setEmptyState(_ isEmpty: Bool) {
        self.isEmpty = isEmpty
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func setLoading(_ loading: Bool) {
        guard loading != isLoading else { return }
        isLoading = loading
        if loading {
            spinner.isHidden = false
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
            spinner.isHidden = true
        }
        needsLayout = true
        needsDisplay = true
    }

    func setAnimatedWarning(_ isAnimated: Bool) {
        guard isAnimated != self.isAnimated else { return }
        self.isAnimated = isAnimated
        needsDisplay = true
    }

    func setComparisonSummary(text: String, isSmaller: Bool?) {
        comparisonText = text.isEmpty ? nil : text
        comparisonIsSmaller = isSmaller
        needsLayout = true
        needsDisplay = true
    }

    func zoomToFit() {
        viewport.fitMode = true
        viewport.panOffset = .zero
        notifyZoomChanged()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func zoomToActualSize() {
        viewport.fitMode = false
        viewport.zoom = 1
        viewport.panOffset = .zero
        notifyZoomChanged()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    var currentZoomPercent: Int {
        guard originalImage != nil || processedImage != nil else { return 100 }
        let scale = viewport.effectiveScale(
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        return Int((scale * 100).rounded())
    }

    // MARK: Geometry helpers

    private var currentImageSize: CGSize {
        if let original = originalImage {
            let swapped = originalRotationQuarterTurns % 2 == 1
            return CGSize(
                width: swapped ? original.height : original.width,
                height: swapped ? original.width : original.height
            )
        }
        if let processed = processedImage {
            return CGSize(width: processed.width, height: processed.height)
        }
        return .zero
    }

    private var currentImageRect: CGRect {
        viewport.imageRect(viewSize: bounds.size, imageSize: currentImageSize)
    }

    private var dividerX: CGFloat {
        let rect = currentImageRect
        return rect.minX + rect.width * viewport.dividerFraction
    }

    private func notifyZoomChanged() {
        onZoomChanged?(currentZoomPercent)
    }

    // MARK: Layout

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
        // Fit mode's effective scale depends on the view size.
        notifyZoomChanged()
    }

    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
        let capsule = comparisonCapsuleRect()
        if capsule.isEmpty {
            spinner.frame = .zero
        } else {
            let side: CGFloat = 14
            spinner.frame = NSRect(
                x: capsule.minX + 9,
                y: capsule.midY - side / 2,
                width: side,
                height: side
            )
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // Belt-and-braces with clipsToBounds/masksToBounds: a panned image can
        // extend far past the view's bounds.
        context.clip(to: bounds)

        drawCanvasBackground()

        if isEmpty || (originalImage == nil && processedImage == nil) {
            drawEmptyState()
            drawDropHighlight()
            return
        }

        let rect = currentImageRect
        drawBackdrop(in: rect, context: context)
        drawImages(in: rect, context: context)
        drawDivider(in: rect)
        drawTopPills()
        if isAnimated {
            drawAnimatedBadge()
        }
        drawComparisonCapsule()
        drawDropHighlight()
    }

    /// The selected solid backdrop also tints the canvas around the image, so
    /// switching it gives immediate feedback even for fully opaque images.
    /// The checkerboard stays subtle outside the image and only fills the
    /// transparent image box.
    private func drawCanvasBackground() {
        switch backgroundStyle {
        case .checkerboard:
            NSColor.windowBackgroundColor.setFill()
        case .white:
            NSColor.white.setFill()
        case .black:
            NSColor.black.setFill()
        case .darkGray:
            NSColor(white: 0.22, alpha: 1).setFill()
        }
        NSBezierPath(rect: bounds).fill()
    }

    private func drawBackdrop(in rect: CGRect, context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        context.clip(to: rect)
        switch backgroundStyle {
        case .checkerboard:
            NSColor(patternImage: Self.checkerTile).setFill()
        case .white:
            NSColor.white.setFill()
        case .black:
            NSColor.black.setFill()
        case .darkGray:
            NSColor(white: 0.22, alpha: 1).setFill()
        }
        NSBezierPath(rect: rect).fill()
        context.restoreGState()
    }

    private func drawImages(in rect: CGRect, context: CGContext) {
        let scale = viewport.effectiveScale(
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        let splitX = rect.minX + rect.width * viewport.dividerFraction

        context.saveGState()
        context.interpolationQuality = scale >= 2.0 ? .none : .high

        if let original = originalImage {
            let left = CGRect(
                x: rect.minX,
                y: rect.minY,
                width: max(0, splitX - rect.minX),
                height: rect.height
            )
            context.saveGState()
            context.clip(to: left)
            drawImage(
                original,
                quarterTurns: originalRotationQuarterTurns,
                in: rect,
                context: context
            )
            context.restoreGState()
        }

        if let processed = processedImage {
            let right = CGRect(
                x: splitX,
                y: rect.minY,
                width: max(0, rect.maxX - splitX),
                height: rect.height
            )
            context.saveGState()
            context.clip(to: right)
            // The encoder already applied the rotation to the processed bytes.
            drawImage(processed, quarterTurns: 0, in: rect, context: context)
            context.restoreGState()
        } else if let original = originalImage {
            // While the first rotated preview is encoding, the fallback must
            // match the rotated left pane instead of stretching the unrotated
            // original into a swapped-aspect rect.
            let right = CGRect(
                x: splitX,
                y: rect.minY,
                width: max(0, rect.maxX - splitX),
                height: rect.height
            )
            context.saveGState()
            context.clip(to: right)
            drawImage(
                original,
                quarterTurns: originalRotationQuarterTurns,
                in: rect,
                context: context
            )
            context.restoreGState()
        }

        context.restoreGState()
    }

    /// Draws `image` rotated about the centre of `rect`. Rotation happens at
    /// draw time so 100 MP originals never need a second full-size copy.
    private func drawImage(
        _ image: CGImage,
        quarterTurns: Int,
        in rect: CGRect,
        context: CGContext
    ) {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else {
            context.draw(image, in: rect)
            return
        }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: -CGFloat.pi / 2 * CGFloat(turns))
        let sourceSize = turns % 2 == 1
            ? CGSize(width: rect.height, height: rect.width)
            : rect.size
        context.draw(
            image,
            in: CGRect(
                x: -sourceSize.width / 2,
                y: -sourceSize.height / 2,
                width: sourceSize.width,
                height: sourceSize.height
            )
        )
    }

    private func drawDivider(in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        let x = rect.minX + rect.width * viewport.dividerFraction
        let center = CGPoint(x: x, y: rect.midY)

        let shadow = NSBezierPath()
        shadow.move(to: CGPoint(x: x, y: rect.minY))
        shadow.line(to: CGPoint(x: x, y: rect.maxY))
        shadow.lineWidth = 2
        NSColor.black.withAlphaComponent(0.18).setStroke()
        shadow.stroke()

        let line = NSBezierPath()
        line.move(to: CGPoint(x: x, y: rect.minY))
        line.line(to: CGPoint(x: x, y: rect.maxY))
        line.lineWidth = 1
        NSColor.white.withAlphaComponent(0.9).setStroke()
        line.stroke()

        let diameter: CGFloat = 22
        let circle = CGRect(
            x: center.x - diameter / 2,
            y: center.y - diameter / 2,
            width: diameter,
            height: diameter
        )
        let circlePath = NSBezierPath(ovalIn: circle)
        NSColor.controlBackgroundColor.withAlphaComponent(0.96).setFill()
        circlePath.fill()
        NSColor.separatorColor.setStroke()
        circlePath.lineWidth = 1
        circlePath.stroke()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        let glyph = NSString(string: "◀▶")
        let size = glyph.size(withAttributes: attributes)
        glyph.draw(
            at: CGPoint(
                x: circle.midX - size.width / 2,
                y: circle.midY - size.height / 2
            ),
            withAttributes: attributes
        )
    }

    private func drawTopPills() {
        let attributes = pillAttributes()
        let height: CGFloat = 20
        let y = bounds.maxY - 12 - height

        let originalText = NSString(string: L("原图", "Original", "Оригинал"))
        let originalSize = originalText.size(withAttributes: attributes)
        let originalRect = CGRect(
            x: 12,
            y: y,
            width: originalSize.width + 16,
            height: height
        )
        drawPill(originalText, in: originalRect, attributes: attributes)

        let processedText = NSString(string: L("压缩预览", "Compressed", "Сжатое"))
        let processedSize = processedText.size(withAttributes: attributes)
        let processedRect = CGRect(
            x: bounds.maxX - 12 - (processedSize.width + 16),
            y: y,
            width: processedSize.width + 16,
            height: height
        )
        drawPill(processedText, in: processedRect, attributes: attributes)
    }

    private func drawAnimatedBadge() {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.systemOrange
        ]
        let text = NSString(string: L(
            "动图仅处理首帧",
            "Animated images use the first frame only",
            "Для анимации обрабатывается только первый кадр"
        ))
        let size = text.size(withAttributes: attributes)
        let rect = CGRect(
            x: bounds.midX - (size.width + 20) / 2,
            y: bounds.maxY - 12 - 20,
            width: size.width + 20,
            height: 20
        )
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSColor.systemOrange.withAlphaComponent(0.16).setFill()
        path.fill()
        NSColor.systemOrange.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 1
        path.stroke()
        text.draw(
            at: CGPoint(
                x: rect.midX - size.width / 2,
                y: rect.midY - size.height / 2
            ),
            withAttributes: attributes
        )
    }

    private func drawComparisonCapsule() {
        guard let text = comparisonDisplayText, !text.isEmpty else { return }
        let rect = comparisonCapsuleRect()
        guard !rect.isEmpty else { return }

        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.withAlphaComponent(0.95).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.6).setStroke()
        path.lineWidth = 1
        path.stroke()

        let color: NSColor
        if isLoading {
            color = .secondaryLabelColor
        } else if comparisonIsSmaller == true {
            color = .systemGreen
        } else if comparisonIsSmaller == false {
            color = .systemOrange
        } else {
            color = .labelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: color
        ]
        let string = NSString(string: text)
        let size = string.size(withAttributes: attributes)
        var x = rect.midX - size.width / 2
        if isLoading {
            x += 10
        }
        string.draw(
            at: CGPoint(x: x, y: rect.midY - size.height / 2),
            withAttributes: attributes
        )
    }

    private func drawEmptyState() {
        let iconSide: CGFloat = 46
        let iconRect = CGRect(
            x: bounds.midX - iconSide / 2,
            y: bounds.midY + 10,
            width: iconSide,
            height: iconSide
        )
        drawTemplateSymbol("photo.badge.plus", in: iconRect, color: .secondaryLabelColor)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let prompt = NSString(string: L(
            "拖入图片，或点击此处选择文件",
            "Drop images here, or click to choose files",
            "Перетащите изображения сюда или нажмите, чтобы выбрать файлы"
        ))
        let size = prompt.size(withAttributes: attributes)
        prompt.draw(
            at: CGPoint(
                x: bounds.midX - size.width / 2,
                y: bounds.midY - size.height - 8
            ),
            withAttributes: attributes
        )
    }

    private func drawDropHighlight() {
        guard isDropTargetActive else { return }
        let rect = bounds.insetBy(dx: 3, dy: 3)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        path.lineWidth = 2
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    private func drawPill(
        _ text: NSString,
        in rect: CGRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.withAlphaComponent(0.92).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 1
        path.stroke()

        let size = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(
                x: rect.midX - size.width / 2,
                y: rect.midY - size.height / 2
            ),
            withAttributes: attributes
        )
    }

    private func pillAttributes() -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]
    }

    private func drawTemplateSymbol(_ name: String, in rect: CGRect, color: NSColor) {
        guard let image = NSImage(
            systemSymbolName: name,
            accessibilityDescription: nil
        ) else {
            return
        }
        let configuration = NSImage.SymbolConfiguration(
            pointSize: rect.height,
            weight: .regular
        )
        let configured = image.withSymbolConfiguration(configuration) ?? image
        configured.isTemplate = true
        color.set()
        configured.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    private var comparisonDisplayText: String? {
        if isLoading {
            return L(
                "正在生成预览…",
                "Rendering preview…",
                "Обновление предпросмотра…"
            )
        }
        return comparisonText
    }

    private func comparisonCapsuleRect() -> CGRect {
        guard let text = comparisonDisplayText, !text.isEmpty else { return .zero }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        ]
        let size = NSString(string: text).size(withAttributes: attributes)
        let spinnerExtra: CGFloat = isLoading ? 22 : 0
        let width = size.width + 24 + spinnerExtra
        let height: CGFloat = 26
        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.minY + 12,
            width: width,
            height: height
        )
    }

    // MARK: Cursor

    override func resetCursorRects() {
        super.resetCursorRects()
        guard !isEmpty, originalImage != nil || processedImage != nil else {
            addCursorRect(bounds, cursor: .pointingHand)
            return
        }
        addCursorRect(bounds, cursor: .openHand)
        // The entire vertical divider is draggable at any height, not just the
        // centre knob, so zooming cannot move the grabbable knob out of view.
        let x = dividerX
        if x >= bounds.minX - Self.dividerHitHalfWidth,
           x <= bounds.maxX + Self.dividerHitHalfWidth {
            addCursorRect(
                CGRect(
                    x: x - Self.dividerHitHalfWidth,
                    y: bounds.minY,
                    width: Self.dividerHitHalfWidth * 2,
                    height: bounds.height
                ),
                cursor: .resizeLeftRight
            )
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)

        if isEmpty || (originalImage == nil && processedImage == nil) {
            onOpenFilesRequested?()
            return
        }

        if abs(point.x - dividerX) <= Self.dividerHitHalfWidth {
            isDraggingDivider = true
            updateDivider(at: point)
            NSCursor.resizeLeftRight.set()
        } else {
            isPanning = true
            lastDragPoint = point
            NSCursor.closedHand.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if isDraggingDivider {
            updateDivider(at: point)
        } else if isPanning {
            let dx = point.x - lastDragPoint.x
            let dy = point.y - lastDragPoint.y
            viewport.panOffset = CGPoint(
                x: viewport.panOffset.x + dx,
                y: viewport.panOffset.y + dy
            )
            lastDragPoint = point
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        isDraggingDivider = false
        isPanning = false
        window?.invalidateCursorRects(for: self)
    }

    private func updateDivider(at point: CGPoint) {
        let rect = currentImageRect
        guard rect.width > 0 else { return }
        // Only the divider fraction changes: never re-encode while dragging.
        viewport.dividerFraction = (point.x - rect.minX) / rect.width
        needsDisplay = true
    }

    // MARK: Zoom gestures

    override func scrollWheel(with event: NSEvent) {
        guard !isEmpty, originalImage != nil || processedImage != nil else {
            super.scrollWheel(with: event)
            return
        }
        let anchor = convert(event.locationInWindow, from: nil)
        let delta = event.hasPreciseScrollingDeltas
            ? event.scrollingDeltaY * 0.02
            : event.scrollingDeltaY * 0.12
        let base = viewport.effectiveScale(
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        viewport.setZoom(
            base * exp(delta),
            around: anchor,
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        notifyZoomChanged()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        guard !isEmpty, originalImage != nil || processedImage != nil else { return }
        let anchor = convert(event.locationInWindow, from: nil)
        let base = viewport.effectiveScale(
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        viewport.setZoom(
            base * (1 + event.magnification),
            around: anchor,
            viewSize: bounds.size,
            imageSize: currentImageSize
        )
        notifyZoomChanged()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    // MARK: Drag & drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard hasFileURLs(sender) else { return [] }
        isDropTargetActive = true
        needsDisplay = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasFileURLs(sender) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargetActive = false
        needsDisplay = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hasFileURLs(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargetActive = false
        needsDisplay = true
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }

    private func hasFileURLs(_ info: NSDraggingInfo) -> Bool {
        !fileURLs(from: info).isEmpty
    }

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) ?? []
        return objects
            .compactMap { ($0 as? NSURL) as URL? }
            .filter(\.isFileURL)
    }
}

import AppKit
import Foundation

/// Horizontal strip of 60×60 thumbnails with an active accent ring, hover
/// remove buttons, a trailing `+` tile and a right-aligned clear action.
///
/// A slim custom scroll indicator sits below the tiles whenever the queue
/// overflows (and disappears when everything fits), while the content edges
/// fade with small arrow buttons. This keeps a long queue obviously scrollable
/// without a thick system scrollbar or macOS's hidden overlay scrollers.
final class BatchQueueStripView: NSView {
    static let tileSide: CGFloat = 60
    static let tileSpacing: CGFloat = 8
    /// Tiles plus the slim scroll indicator and breathing room.
    static let preferredHeight: CGFloat = 96

    private static let edgeControlSide: CGFloat = 22
    private static let edgeFadeWidth: CGFloat = 30

    var onSelectItem: ((UUID) -> Void)?
    var onRemoveItem: ((UUID) -> Void)?
    var onAddMore: (() -> Void)?
    var onClearAll: (() -> Void)?

    private let scrollView = HorizontalQueueScrollView()
    private let documentView = NSView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private let addButton = NSButton()
    private let clearButton = NSButton()
    private let leftFade = QueueEdgeFadeView(edge: .left)
    private let rightFade = QueueEdgeFadeView(edge: .right)
    private let leftScrollButton = NSButton()
    private let rightScrollButton = NSButton()
    private let scrollIndicator = QueueScrollIndicatorView()

    private var tiles: [BatchQueueTileView] = []
    private var currentItems: [ImageQueueItem] = []
    private var selectedID: UUID?

    // MARK: Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setup() {
        wantsLayer = true

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        // The custom indicator below is thinner than any system scroller and
        // can hide itself when the whole queue already fits.
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .automatic
        scrollView.documentView = documentView
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipViewBoundsChanged),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        addSubview(scrollView)

        scrollIndicator.isHidden = true
        scrollIndicator.onScrollToFraction = { [weak self] fraction in
            self?.scroll(toFraction: fraction)
        }
        addSubview(scrollIndicator)

        leftFade.isHidden = true
        rightFade.isHidden = true
        addSubview(leftFade)
        addSubview(rightFade)

        configureEdgeButton(
            leftScrollButton,
            symbol: "chevron.left",
            action: #selector(scrollLeftTapped)
        )
        configureEdgeButton(
            rightScrollButton,
            symbol: "chevron.right",
            action: #selector(scrollRightTapped)
        )
        leftScrollButton.setAccessibilityLabel(
            L("向前浏览", "Scroll left", "Прокрутить влево")
        )
        rightScrollButton.setAccessibilityLabel(
            L("向后浏览", "Scroll right", "Прокрутить вправо")
        )
        addSubview(leftScrollButton)
        addSubview(rightScrollButton)

        emptyLabel.font = NSFont.systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byTruncatingTail
        emptyLabel.stringValue = L(
            "拖入图片开始处理",
            "Drop images to get started",
            "Перетащите изображения, чтобы начать"
        )
        addSubview(emptyLabel)

        addButton.title = ""
        addButton.isBordered = false
        addButton.bezelStyle = .regularSquare
        addButton.imagePosition = .imageOnly
        addButton.imageScaling = .scaleProportionallyDown
        let plusConfiguration = NSImage.SymbolConfiguration(
            pointSize: 13,
            weight: .medium
        )
        addButton.image = NSImage(
            systemSymbolName: "plus",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(plusConfiguration)
        addButton.contentTintColor = .secondaryLabelColor
        addButton.toolTip = L("添加图片", "Add images", "Добавить изображения")
        addButton.setAccessibilityLabel(addButton.toolTip)
        addButton.target = self
        addButton.action = #selector(addTapped)
        addSubview(addButton)

        clearButton.title = L("清空队列", "Clear Queue", "Очистить очередь")
        clearButton.isBordered = false
        clearButton.bezelStyle = .regularSquare
        clearButton.font = NSFont.systemFont(ofSize: 11)
        clearButton.contentTintColor = .secondaryLabelColor
        clearButton.alignment = .right
        clearButton.target = self
        clearButton.action = #selector(clearTapped)
        addSubview(clearButton)

        updateVisibility()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.preferredHeight)
    }

    // MARK: Public API

    func update(items: [ImageQueueItem], selectedID: UUID?) {
        let previousIDs = currentItems.map(\.id)
        let newIDs = items.map(\.id)

        currentItems = items
        self.selectedID = selectedID

        if previousIDs != newIDs {
            rebuildTiles()
        } else {
            for tile in tiles {
                guard let item = items.first(where: { $0.id == tile.itemID }) else {
                    continue
                }
                tile.update(item: item, isSelected: item.id == selectedID)
            }
        }

        updateVisibility()
        needsLayout = true
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        layoutContent()
    }

    private func layoutContent() {
        let inset: CGFloat = 10
        let gap: CGFloat = 8
        let clearSize = NSSize(width: 84, height: 22)
        let addSize = NSSize(width: 26, height: 26)

        clearButton.frame = NSRect(
            x: bounds.maxX - inset - clearSize.width,
            y: (bounds.height - clearSize.height) / 2,
            width: clearSize.width,
            height: clearSize.height
        )
        addButton.frame = NSRect(
            x: clearButton.frame.minX - gap - addSize.width,
            y: (bounds.height - addSize.height) / 2,
            width: addSize.width,
            height: addSize.height
        )

        let scrollLeft = inset
        let scrollRight = addButton.frame.minX - gap
        let scrollWidth = max(0, scrollRight - scrollLeft)
        let indicatorHeight: CGFloat = 10
        let indicatorGap: CGFloat = 4
        let tileAreaHeight = min(Self.tileSide, max(0, bounds.height - 8))
        let totalHeight = tileAreaHeight + indicatorGap + indicatorHeight
        let baseY = max(2, (bounds.height - totalHeight) / 2)
        let indicatorY = baseY
        let tileY = baseY + indicatorHeight + indicatorGap
        scrollView.frame = NSRect(
            x: scrollLeft,
            y: tileY,
            width: scrollWidth,
            height: tileAreaHeight
        )
        scrollIndicator.frame = NSRect(
            x: scrollLeft + 2,
            y: indicatorY,
            width: max(0, scrollWidth - 4),
            height: indicatorHeight
        )
        emptyLabel.frame = NSRect(
            x: scrollLeft,
            y: tileY,
            width: scrollWidth,
            height: tileAreaHeight
        )

        let contentWidth = tiles.isEmpty
            ? 0
            : CGFloat(tiles.count) * Self.tileSide
                + CGFloat(tiles.count - 1) * Self.tileSpacing
        let documentWidth = max(scrollWidth, contentWidth)
        documentView.frame = NSRect(
            x: 0,
            y: 0,
            width: documentWidth,
            height: tileAreaHeight
        )

        for (index, tile) in tiles.enumerated() {
            let x = CGFloat(index) * (Self.tileSide + Self.tileSpacing)
            tile.frame = NSRect(
                x: x,
                y: (tileAreaHeight - Self.tileSide) / 2,
                width: Self.tileSide,
                height: Self.tileSide
            )
        }

        layoutEdgeControls(
            tileY: tileY,
            tileHeight: tileAreaHeight
        )
        updateEdgeControls()
        refreshTileHover()
    }

    private func layoutEdgeControls(tileY: CGFloat, tileHeight: CGFloat) {
        let side = Self.edgeControlSide
        leftFade.frame = NSRect(
            x: scrollView.frame.minX,
            y: tileY,
            width: Self.edgeFadeWidth,
            height: tileHeight
        )
        rightFade.frame = NSRect(
            x: scrollView.frame.maxX - Self.edgeFadeWidth,
            y: tileY,
            width: Self.edgeFadeWidth,
            height: tileHeight
        )
        let buttonY = tileY + (tileHeight - side) / 2
        leftScrollButton.frame = NSRect(
            x: scrollView.frame.minX + 2,
            y: buttonY,
            width: side,
            height: side
        )
        rightScrollButton.frame = NSRect(
            x: scrollView.frame.maxX - side - 2,
            y: buttonY,
            width: side,
            height: side
        )
    }

    private func updateEdgeControls() {
        guard !currentItems.isEmpty else {
            hideScrollAffordances()
            return
        }

        let visibleWidth = scrollView.contentSize.width
        let contentWidth = documentView.frame.width
        let offset = scrollView.contentView.bounds.origin.x
        let maxOffset = max(0, contentWidth - visibleWidth)
        let overflows = maxOffset > 0.5
        let canScrollLeft = overflows && offset > 0.5
        let canScrollRight = overflows && offset < maxOffset - 0.5

        leftFade.isHidden = !canScrollLeft
        rightFade.isHidden = !canScrollRight
        leftScrollButton.isHidden = !canScrollLeft
        rightScrollButton.isHidden = !canScrollRight
        // No bar at all when every thumbnail already fits.
        scrollIndicator.isHidden = !overflows
        if overflows {
            scrollIndicator.visibleFraction = visibleWidth / contentWidth
            scrollIndicator.offsetFraction = offset / maxOffset
        }
    }

    private func hideScrollAffordances() {
        leftFade.isHidden = true
        rightFade.isHidden = true
        leftScrollButton.isHidden = true
        rightScrollButton.isHidden = true
        scrollIndicator.isHidden = true
    }

    /// Removing a tile rebuilds every tile view under a motionless pointer,
    /// and AppKit does not synthesize a new `mouseEntered` for the replacement.
    /// Ask the window where the cursor is and mark the tile under it hovered,
    /// so the next image's close button appears immediately.
    private func refreshTileHover() {
        guard let window, window.isKeyWindow else { return }
        let screenPoint = NSEvent.mouseLocation
        guard window.frame.contains(screenPoint) else {
            for tile in tiles { tile.setHovered(false) }
            return
        }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        for tile in tiles {
            let localPoint = tile.convert(windowPoint, from: nil)
            tile.setHovered(tile.bounds.contains(localPoint))
        }
    }

    // MARK: Content

    private func rebuildTiles() {
        for tile in tiles {
            tile.removeFromSuperview()
        }
        tiles = []

        for item in currentItems {
            let tile = BatchQueueTileView(item: item)
            tile.isSelected = item.id == selectedID
            tile.onSelect = { [weak self] id in
                self?.onSelectItem?(id)
            }
            tile.onRemove = { [weak self] id in
                self?.onRemoveItem?(id)
            }
            documentView.addSubview(tile)
            tiles.append(tile)
        }
    }

    private func updateVisibility() {
        let isEmpty = currentItems.isEmpty
        scrollView.isHidden = isEmpty
        emptyLabel.isHidden = !isEmpty
        clearButton.isHidden = isEmpty
        clearButton.isEnabled = !isEmpty
        updateEdgeControls()
    }

    // MARK: Scrolling

    private var pageStep: CGFloat {
        max(
            Self.tileSide + Self.tileSpacing,
            scrollView.contentSize.width * 0.8
        )
    }

    private func scrollHorizontally(by delta: CGFloat) {
        let clipView = scrollView.contentView
        let maxOffset = max(
            0,
            documentView.frame.width - clipView.bounds.width
        )
        let target = min(max(0, clipView.bounds.origin.x + delta), maxOffset)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.allowsImplicitAnimation = true
            clipView.animator().setBoundsOrigin(
                NSPoint(x: target, y: clipView.bounds.origin.y)
            )
        } completionHandler: { [weak self] in
            guard let self else { return }
            self.scrollView.reflectScrolledClipView(clipView)
            self.updateEdgeControls()
        }
        updateEdgeControls()
    }

    private func scroll(toFraction fraction: CGFloat) {
        let clipView = scrollView.contentView
        let maxOffset = max(
            0,
            documentView.frame.width - clipView.bounds.width
        )
        guard maxOffset > 0 else { return }
        let target = min(max(0, fraction), 1) * maxOffset
        clipView.scroll(to: NSPoint(x: target, y: clipView.bounds.origin.y))
        scrollView.reflectScrolledClipView(clipView)
        updateEdgeControls()
    }

    @objc private func clipViewBoundsChanged(_ note: Notification) {
        updateEdgeControls()
        refreshTileHover()
    }

    private func configureEdgeButton(
        _ button: NSButton,
        symbol: String,
        action: Selector
    ) {
        button.title = ""
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        )
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.windowBackgroundColor
            .withAlphaComponent(0.92).cgColor
        button.layer?.cornerRadius = Self.edgeControlSide / 2
        button.isHidden = true
    }

    // MARK: Actions

    @objc private func addTapped() {
        onAddMore?()
    }

    @objc private func clearTapped() {
        onClearAll?()
    }

    @objc private func scrollLeftTapped() {
        scrollHorizontally(by: -pageStep)
    }

    @objc private func scrollRightTapped() {
        scrollHorizontally(by: pageStep)
    }
}

// MARK: - Horizontal wheel support

/// Maps vertical wheel / two-finger scrolling onto the horizontal queue, so a
/// user who never spots the scroller can still browse with an ordinary wheel.
private final class HorizontalQueueScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let deltaY = event.scrollingDeltaY
        if abs(event.scrollingDeltaX) < abs(deltaY), deltaY != 0,
           let documentView {
            let clipView = contentView
            let maxOffset = max(
                0,
                documentView.frame.width - clipView.bounds.width
            )
            if maxOffset > 0 {
                let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
                let target = min(
                    max(0, clipView.bounds.origin.x - deltaY * multiplier),
                    maxOffset
                )
                clipView.scroll(
                    to: NSPoint(x: target, y: clipView.bounds.origin.y)
                )
                reflectScrolledClipView(clipView)
                return
            }
        }
        super.scrollWheel(with: event)
    }
}

// MARK: - Scroll indicator

/// Slim custom indicator: a 3 pt track with a 4 pt knob, hidden entirely when
/// the queue fits. Click or drag anywhere on it to jump/scrub the strip.
private final class QueueScrollIndicatorView: NSView {
    var onScrollToFraction: ((CGFloat) -> Void)?
    var visibleFraction: CGFloat = 1 {
        didSet { needsDisplay = true }
    }
    var offsetFraction: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    private var grabOffset: CGFloat?
    private let trackHeight: CGFloat = 3
    private let knobHeight: CGFloat = 4

    private var knobWidth: CGFloat {
        max(24, bounds.width * min(max(visibleFraction, 0), 1))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 0 else { return }

        let track = NSRect(
            x: 0,
            y: (bounds.height - trackHeight) / 2,
            width: bounds.width,
            height: trackHeight
        )
        NSColor.quaternaryLabelColor.withAlphaComponent(0.30).setFill()
        NSBezierPath(
            roundedRect: track,
            xRadius: trackHeight / 2,
            yRadius: trackHeight / 2
        ).fill()

        guard visibleFraction < 0.999 else { return }
        let width = knobWidth
        let travel = max(0, bounds.width - width)
        let knobX = min(max(0, offsetFraction), 1) * travel
        let knob = NSRect(
            x: knobX,
            y: (bounds.height - knobHeight) / 2,
            width: width,
            height: knobHeight
        )
        NSColor.secondaryLabelColor.withAlphaComponent(0.55).setFill()
        NSBezierPath(
            roundedRect: knob,
            xRadius: knobHeight / 2,
            yRadius: knobHeight / 2
        ).fill()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let width = knobWidth
        let travel = max(0, bounds.width - width)
        let knobX = min(max(0, offsetFraction), 1) * travel
        if point.x >= knobX, point.x <= knobX + width {
            grabOffset = point.x - knobX
        } else {
            grabOffset = width / 2
            updateFraction(at: point.x)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        updateFraction(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseUp(with event: NSEvent) {
        grabOffset = nil
    }

    private func updateFraction(at x: CGFloat) {
        let width = knobWidth
        let travel = max(1, bounds.width - width)
        let originX = x - (grabOffset ?? width / 2)
        onScrollToFraction?(min(max(0, originX / travel), 1))
    }
}

// MARK: - Edge fade

/// Non-interactive gradient that fades tiles into the window background.
private final class QueueEdgeFadeView: NSView {
    enum Edge {
        case left
        case right
    }

    private let edge: Edge

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let background = NSColor.windowBackgroundColor
        let clear = background.withAlphaComponent(0)
        let gradient = NSGradient(
            starting: edge == .left ? background : clear,
            ending: edge == .left ? clear : background
        )
        gradient?.draw(in: bounds, angle: 0)
    }
}

// MARK: - Tile

private final class BatchQueueTileView: NSView {
    let itemID: UUID

    var isSelected = false {
        didSet { needsDisplay = true }
    }
    var onSelect: ((UUID) -> Void)?
    var onRemove: ((UUID) -> Void)?

    private var thumbnail: NSImage?
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(item: ImageQueueItem) {
        itemID = item.id
        thumbnail = item.thumbnail
        super.init(frame: .zero)
        toolTip = item.displayName
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.displayName)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(item: ImageQueueItem, isSelected: Bool) {
        thumbnail = item.thumbnail
        toolTip = item.displayName
        setAccessibilityLabel(item.displayName)
        self.isSelected = isSelected
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isHovered, removeButtonRect.contains(point) {
            onRemove?(itemID)
        } else {
            onSelect?(itemID)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let tileRect = bounds.insetBy(dx: 1, dy: 1)
        let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: 8, yRadius: 8)

        NSColor.quaternaryLabelColor.withAlphaComponent(0.18).setFill()
        tilePath.fill()

        NSGraphicsContext.saveGraphicsState()
        tilePath.addClip()
        if let thumbnail {
            let fill = aspectFillRect(imageSize: thumbnail.size, in: tileRect)
            thumbnail.draw(in: fill, from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            drawSymbol(
                "photo",
                in: tileRect.insetBy(dx: 18, dy: 18),
                color: .secondaryLabelColor
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        let ringWidth: CGFloat = isSelected ? 2 : 1
        let ringRect = bounds.insetBy(
            dx: ringWidth / 2 + 0.5,
            dy: ringWidth / 2 + 0.5
        )
        let ringPath = NSBezierPath(
            roundedRect: ringRect,
            xRadius: 8,
            yRadius: 8
        )
        ringPath.lineWidth = ringWidth
        (isSelected
            ? NSColor.controlAccentColor
            : NSColor.separatorColor.withAlphaComponent(0.45)).setStroke()
        ringPath.stroke()

        if isHovered {
            drawRemoveBadge()
        }
    }

    private var removeButtonRect: CGRect {
        let side: CGFloat = 18
        return CGRect(
            x: bounds.maxX - side - 2,
            y: bounds.maxY - side - 2,
            width: side,
            height: side
        )
    }

    private func drawRemoveBadge() {
        let rect = removeButtonRect
        NSColor.black.withAlphaComponent(0.68).setFill()
        NSBezierPath(ovalIn: rect).fill()

        let cross = rect.insetBy(dx: 5.5, dy: 5.5)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: cross.minX, y: cross.minY))
        path.line(to: CGPoint(x: cross.maxX, y: cross.maxY))
        path.move(to: CGPoint(x: cross.minX, y: cross.maxY))
        path.line(to: CGPoint(x: cross.maxX, y: cross.minY))
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        NSColor.white.setStroke()
        path.stroke()
    }

    private func aspectFillRect(imageSize: CGSize, in rect: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              rect.width > 0, rect.height > 0 else {
            return rect
        }
        let scale = max(
            rect.width / imageSize.width,
            rect.height / imageSize.height
        )
        let size = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        return CGRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func drawSymbol(_ name: String, in rect: CGRect, color: NSColor) {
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
}

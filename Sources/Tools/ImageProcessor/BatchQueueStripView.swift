import AppKit
import Foundation

/// Horizontal strip of 60×60 thumbnails with an active accent ring, hover
/// remove buttons, a trailing `+` tile and a right-aligned clear action.
final class BatchQueueStripView: NSView {
    static let tileSide: CGFloat = 60
    static let tileSpacing: CGFloat = 8
    static let preferredHeight: CGFloat = 84

    var onSelectItem: ((UUID) -> Void)?
    var onRemoveItem: ((UUID) -> Void)?
    var onAddMore: (() -> Void)?
    var onClearAll: (() -> Void)?

    private let scrollView = NSScrollView()
    private let documentView = NSView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private let addButton = NSButton()
    private let clearButton = NSButton()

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

    private func setup() {
        wantsLayer = true

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .automatic
        scrollView.documentView = documentView
        addSubview(scrollView)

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
        let tileAreaHeight = min(Self.tileSide, max(0, bounds.height - 8))
        scrollView.frame = NSRect(
            x: scrollLeft,
            y: (bounds.height - tileAreaHeight) / 2,
            width: scrollWidth,
            height: tileAreaHeight
        )
        emptyLabel.frame = scrollView.frame

        let contentWidth = tiles.isEmpty
            ? 0
            : CGFloat(tiles.count) * Self.tileSide
                + CGFloat(tiles.count - 1) * Self.tileSpacing
        let documentHeight = scrollView.contentSize.height > 0
            ? scrollView.contentSize.height
            : tileAreaHeight
        let documentWidth = max(scrollWidth, contentWidth)
        documentView.frame = NSRect(
            x: 0,
            y: 0,
            width: documentWidth,
            height: documentHeight
        )

        for (index, tile) in tiles.enumerated() {
            let x = CGFloat(index) * (Self.tileSide + Self.tileSpacing)
            tile.frame = NSRect(
                x: x,
                y: (documentHeight - Self.tileSide) / 2,
                width: Self.tileSide,
                height: Self.tileSide
            )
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
    }

    // MARK: Actions

    @objc private func addTapped() {
        onAddMore?()
    }

    @objc private func clearTapped() {
        onClearAll?()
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
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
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

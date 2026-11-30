import AppKit
import UniformTypeIdentifiers

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// KuroCat keeps the image tokens, per-store file layout, resize handles and
// context menu, and deliberately drops Noty's crop toolbar.

// MARK: - Tokens

struct StickyImageToken: Equatable {
    let id: String
    let width: CGFloat?
    let range: NSRange
}

/// Connects plain-text tokens to files on disk. Tokens are the only source of
/// truth; everything the editor draws is derived from them.
enum StickyImageTokenParser {
    static let scheme = "noty-img"

    private static let regex = try! NSRegularExpression(
        pattern: "!\\[image(?:\\|([0-9]+(?:\\.[0-9]+)?))?\\]\\(noty-img://([A-Za-z0-9-]+)\\)"
    )

    private static let idAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-"
    )

    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.unicodeScalars.allSatisfy { idAllowed.contains($0) }
    }

    static func tokens(in text: String) -> [StickyImageToken] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.matches(in: text, range: full).map { match in
            var width: CGFloat?
            let widthRange = match.range(at: 1)
            if widthRange.location != NSNotFound {
                width = CGFloat(Double(ns.substring(with: widthRange)) ?? 0)
            }
            return StickyImageToken(
                id: ns.substring(with: match.range(at: 2)),
                width: width,
                range: match.range
            )
        }
    }

    static func token(id: String, width: CGFloat?) -> String {
        guard let width, width > 0 else {
            return "![image](\(scheme)://\(id))"
        }
        let value: String
        if width.rounded() == width {
            value = String(Int(width))
        } else {
            value = String(format: "%.1f", Double(width))
        }
        return "![image|\(value)](\(scheme)://\(id))"
    }

    static func strippingTokens(from text: String) -> String {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.stringByReplacingMatches(in: text, range: full, withTemplate: "")
    }
}

// MARK: - Insertion and caret helpers

enum StickyImageEditing {
    /// Image tokens are line tokens. Add a newline only where the caret is
    /// mid-line, so the picture never overlaps text that was already there.
    static func paddedInsertion(
        tokens: String,
        in text: NSString,
        replacing range: NSRange
    ) -> String {
        let prefix: String
        if range.location > 0, text.character(at: range.location - 1) != 10 {
            prefix = "\n"
        } else {
            prefix = ""
        }
        let suffix: String
        let end = NSMaxRange(range)
        if end < text.length, text.character(at: end) != 10 {
            suffix = "\n"
        } else {
            suffix = ""
        }
        return prefix + tokens + suffix
    }

    /// A caret parked after an image token belongs to it whether or not the
    /// token was followed by a newline (newline is not inserted at EOF).
    static func isParked(caret: Int, tokenRange: NSRange, text: NSString) -> Bool {
        let end = NSMaxRange(tokenRange)
        if end < text.length, text.character(at: end) == 10 {
            return caret == end + 1
        }
        return caret == end
    }
}

// MARK: - Per-storage image store

/// Images live as plain files under `<storageDir>/images/`, one `<UUID>.<ext>`
/// per image. The directory is created only when an image is actually saved.
final class StickyImageStore {
    /// Screenshots and camera dumps are scaled down before encoding.
    static let maxSide: CGFloat = 2048

    private static var cache: [String: StickyImageStore] = [:]

    static func shared(for storageDir: URL) -> StickyImageStore {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let store = StickyImageStore(storageDir: storageDir)
        cache[key] = store
        return store
    }

    let storageDir: URL
    private let memory = NSCache<NSString, NSImage>()

    private init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
    }

    var imagesDirectory: URL {
        storageDir.appendingPathComponent("images", isDirectory: true)
    }

    private static func isValidExtension(_ ext: String) -> Bool {
        !ext.isEmpty && ext.count <= 10 && ext.allSatisfy { $0.isLetter || $0.isNumber }
    }

    private func fileURL(id: String, ext: String = "png") -> URL {
        imagesDirectory.appendingPathComponent("\(id).\(ext)")
    }

    /// Finds an image file regardless of extension. Never creates the folder.
    func fileURLIfExists(id: String) -> URL? {
        guard StickyImageTokenParser.isValidID(id) else { return nil }
        let plain = fileURL(id: id)
        if FileManager.default.fileExists(atPath: plain.path) { return plain }
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: imagesDirectory.path
        ) else { return nil }
        let prefix = id + "."
        guard let name = names.first(where: {
            $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains(".")
        }) else { return nil }
        return imagesDirectory.appendingPathComponent(name)
    }

    // MARK: Saving

    func save(image: NSImage) -> String? {
        var source = image
        let size = image.size
        let longest = max(size.width, size.height)
        if longest > Self.maxSide, longest > 0 {
            let scale = Self.maxSide / longest
            let scaled = NSSize(
                width: floor(size.width * scale),
                height: floor(size.height * scale)
            )
            let down = NSImage(size: scaled)
            down.lockFocus()
            image.draw(
                in: NSRect(origin: .zero, size: scaled),
                from: NSRect(origin: .zero, size: size),
                operation: .sourceOver,
                fraction: 1
            )
            down.unlockFocus()
            source = down
        }
        guard let tiff = source.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return save(data: png, ext: "png")
    }

    func save(data: Data, ext: String) -> String? {
        let ext = ext.lowercased()
        guard !data.isEmpty, Self.isValidExtension(ext) else { return nil }
        let id = UUID().uuidString
        do {
            try FileManager.default.createDirectory(
                at: imagesDirectory,
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL(id: id, ext: ext), options: [.atomic])
            return id
        } catch {
            return nil
        }
    }

    // MARK: Loading

    func image(id: String) -> NSImage? {
        guard StickyImageTokenParser.isValidID(id) else { return nil }
        let key = id as NSString
        if let hit = memory.object(forKey: key) { return hit }
        guard let url = fileURLIfExists(id: id),
              let image = NSImage(contentsOf: url) else { return nil }
        memory.setObject(image, forKey: key)
        return image
    }

    // MARK: Cleanup

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "tif", "tiff", "gif", "heic", "heif", "webp", "bmp"
    ]

    /// True only for a regular file this store could have written: a UUID base
    /// name plus an image extension. `storageDir` is user-configurable, so a
    /// pre-existing `images/` folder may contain unrelated photos, notes or
    /// subdirectories; the orphan sweep must never touch those.
    private func isOwnedImageFile(_ name: String) -> Bool {
        let ns = name as NSString
        guard Self.imageExtensions.contains(ns.pathExtension.lowercased()),
              UUID(uuidString: ns.deletingPathExtension) != nil else { return false }
        let path = imagesDirectory.appendingPathComponent(name).path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular else { return false }
        return true
    }

    func removeOrphans(keeping ids: Set<String>) {
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: imagesDirectory.path
        ) else { return }
        for name in names {
            guard isOwnedImageFile(name) else { continue }
            let id = (name as NSString).deletingPathExtension
            guard !ids.contains(id) else { continue }
            memory.removeObject(forKey: id as NSString)
            try? FileManager.default.removeItem(
                at: imagesDirectory.appendingPathComponent(name)
            )
        }
    }
}

// MARK: - Pasteboard / drag intake

enum StickyImagePasteboard {
    static func isImageFile(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return type.conforms(to: .image)
        }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    static func saveFile(at url: URL, into store: StickyImageStore) -> String? {
        guard isImageFile(url), let data = try? Data(contentsOf: url) else { return nil }
        let ext = url.pathExtension.lowercased()
        return store.save(data: data, ext: ext.isEmpty ? "png" : ext)
    }

    /// File URLs win over raw image data; re-encoding a dropped file would lose
    /// its original bytes for no reason.
    static func imageIDs(from pasteboard: NSPasteboard, into store: StickyImageStore) -> [String] {
        let urls = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        let fileIDs = urls.compactMap { saveFile(at: $0, into: store) }
        if !fileIDs.isEmpty { return fileIDs }
        if let image = NSImage(pasteboard: pasteboard),
           let id = store.save(image: image) {
            return [id]
        }
        return []
    }

    /// Type check only — runs on every `draggingEntered`, so it must not read bytes.
    static func canProvideImage(_ pasteboard: NSPasteboard) -> Bool {
        let urls = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        if urls.contains(where: isImageFile) { return true }
        return pasteboard.canReadObject(forClasses: [NSImage.self], options: nil)
    }
}

// MARK: - Display metrics

enum NoteImageMetrics {
    static let verticalPadding: CGFloat = 3
    static let minWidth: CGFloat = 40
    static let defaultMaxWidth: CGFloat = 320

    static func displaySize(
        id: String,
        tokenWidth: CGFloat?,
        containerWidth: CGFloat,
        store: StickyImageStore
    ) -> (width: CGFloat, height: CGFloat, hasFile: Bool) {
        let image = store.image(id: id)
        let natural = image?.size ?? .zero
        let usable = natural.width > 0 && natural.height > 0
        let cap = max(minWidth, containerWidth)
        let width: CGFloat
        if let tokenWidth, tokenWidth > 0 {
            width = min(max(minWidth, tokenWidth), cap)
        } else if usable {
            width = min(natural.width, cap, defaultMaxWidth)
        } else {
            width = min(160, cap)
        }
        let height = usable ? width * natural.height / natural.width : width * 0.6
        return (width, height, usable)
    }
}

// MARK: - Line-fragment inflation

/// A hidden image token collapses to zero glyphs. Inflate its line fragment to
/// the image's display height and give the used rect the image's width so the
/// caret parks at the picture's edge.
final class ImageLineLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    var heights: [(range: NSRange, height: CGFloat, width: CGFloat)] = []
    var onLayoutComplete: () -> Void = {}

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard !heights.isEmpty else { return false }
        let charRange = layoutManager.characterRange(
            forGlyphRange: glyphRange,
            actualGlyphRange: nil
        )
        for entry in heights where NSIntersectionRange(entry.range, charRange).length > 0 {
            var changed = false
            let needed = entry.height + NoteImageMetrics.verticalPadding * 2
            if lineFragmentUsedRect.pointee.height < needed {
                lineFragmentUsedRect.pointee.size.height = needed
                if lineFragmentRect.pointee.height < needed {
                    lineFragmentRect.pointee.size.height = needed
                }
                changed = true
            }
            if lineFragmentUsedRect.pointee.width < entry.width {
                lineFragmentUsedRect.pointee.size.width = entry.width
                changed = true
            }
            return changed
        }
        return false
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        didCompleteLayoutFor textContainer: NSTextContainer?,
        atEnd layoutFinishedFlag: Bool
    ) {
        onLayoutComplete()
    }
}

// MARK: - Grips and resize handles

fileprivate class StickyImageGripView: NSView {
    static let side: CGFloat = 12

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5)
        NSColor.white.setFill()
        path.fill()
        path.lineWidth = 1.5
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

fileprivate final class StickyImageResizeHandle: StickyImageGripView {
    var onDrag: (_ point: NSPoint, _ finished: Bool) -> Void = { _, _ in }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.insetBy(dx: -4, dy: -4).contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window, let anchor = superview?.superview else { return }
        onDrag(anchor.convert(event.locationInWindow, from: nil), false)
        while true {
            guard let next = window.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp]
            ) else { break }
            let point = anchor.convert(next.locationInWindow, from: nil)
            onDrag(point, next.type == .leftMouseUp)
            if next.type == .leftMouseUp { break }
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds.insetBy(dx: -2, dy: -2), cursor: .resizeLeftRight)
    }
}

// MARK: - Overlay view

/// One image's chrome: the picture, selection ring, resize grips, live size
/// badge and a localized context menu. Crop UI is intentionally absent.
final class StickyNoteImageOverlayView: NSView {
    let imageID: String
    let hasFile: Bool

    var onSelect: (StickyNoteImageOverlayView) -> Void = { _ in }
    var onDrag: (NSPoint, Bool) -> Void = { _, _ in }
    var onCopy: () -> Void = {}
    var onOpenPreview: () -> Void = {}
    var onDelete: () -> Void = {}
    var onSetWidthFraction: (CGFloat) -> Void = { _ in }

    private enum GripPos: CaseIterable {
        case tl, tm, tr, ml, mr, bl, bm, br

        var resizable: Bool { self == .tr || self == .mr || self == .br }

        func center(in bounds: NSRect) -> NSPoint {
            let x: CGFloat
            switch self {
            case .tl, .ml, .bl: x = bounds.minX
            case .tm, .bm: x = bounds.midX
            case .tr, .mr, .br: x = bounds.maxX
            }
            let y: CGFloat
            switch self {
            case .tl, .tm, .tr: y = bounds.minY
            case .ml, .mr: y = bounds.midY
            case .bl, .bm, .br: y = bounds.maxY
            }
            return NSPoint(x: x, y: y)
        }
    }

    private let imageView = NSImageView()
    private let placeholderIcon = NSImageView()
    private var grips: [GripPos: NSView] = [:]
    private var trackingAreaRef: NSTrackingArea?
    private var isHovering = false
    private(set) var isSelected = false

    private let sizeBadge: NSTextField = {
        let field = NSTextField(labelWithString: "")
        field.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        field.textColor = .white
        field.alignment = .center
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.masksToBounds = true
        field.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        field.isBezeled = false
        field.isEditable = false
        field.isSelectable = false
        field.isHidden = true
        return field
    }()

    init(imageID: String, image: NSImage?) {
        self.imageID = imageID
        self.hasFile = image != nil
        super.init(frame: .zero)
        wantsLayer = true

        imageView.image = image
        imageView.imageScaling = .scaleAxesIndependently
        addSubview(imageView)

        placeholderIcon.image = NSImage(
            systemSymbolName: "photo.badge.exclamationmark",
            accessibilityDescription: L("图片缺失", "Missing image", "Изображение отсутствует")
        )
        placeholderIcon.contentTintColor = .secondaryLabelColor
        placeholderIcon.isHidden = image != nil
        addSubview(placeholderIcon)

        for pos in GripPos.allCases {
            let grip: NSView
            if pos.resizable {
                let drag = StickyImageResizeHandle()
                drag.onDrag = { [weak self] point, finished in
                    self?.onDrag(point, finished)
                }
                grip = drag
            } else {
                grip = StickyImageGripView()
            }
            grip.isHidden = true
            grips[pos] = grip
            addSubview(grip)
        }
        addSubview(sizeBadge)
    }

    required init?(coder: NSCoder) {
        fatalError("image overlays are created in code, not from nibs")
    }

    override var isFlipped: Bool { true }

    func setSelected(_ selected: Bool) {
        guard selected != isSelected else { return }
        isSelected = selected
        needsDisplay = true
        for (_, grip) in grips { grip.isHidden = !selected }
        if !selected { sizeBadge.isHidden = true }
    }

    func showSize(width: CGFloat, height: CGFloat) {
        sizeBadge.stringValue = "\(Int(width.rounded())) × \(Int(height.rounded()))"
        sizeBadge.isHidden = false
        needsLayout = true
    }

    func hideSize() { sizeBadge.isHidden = true }

    override func layout() {
        super.layout()
        imageView.frame = bounds
        let iconSize: CGFloat = 22
        placeholderIcon.frame = NSRect(
            x: (bounds.width - iconSize) / 2,
            y: (bounds.height - iconSize) / 2,
            width: iconSize,
            height: iconSize
        )
        let side = StickyImageGripView.side
        for (pos, grip) in grips {
            let center = pos.center(in: bounds)
            grip.frame = NSRect(
                x: center.x - side / 2,
                y: center.y - side / 2,
                width: side,
                height: side
            )
        }
        sizeBadge.sizeToFit()
        let badgeWidth = sizeBadge.frame.width + 12
        sizeBadge.frame = NSRect(
            x: (bounds.width - badgeWidth) / 2,
            y: 8,
            width: badgeWidth,
            height: 15
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if isSelected {
            for grip in grips.values where !grip.isHidden && grip is StickyImageResizeHandle {
                if grip.frame.insetBy(dx: -4, dy: -4).contains(local) {
                    return grip
                }
            }
        }
        return bounds.contains(local) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onSelect(self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onSelect(self)
        let menu = NSMenu()

        let widthMenu = NSMenu()
        let widths: [(String, CGFloat)] = [
            (L("满宽", "Full Width", "Во всю ширину"), 1.0),
            ("75%", 0.75),
            ("50%", 0.5)
        ]
        for (title, fraction) in widths {
            let item = NSMenuItem(
                title: title,
                action: #selector(handleWidth(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = fraction
            widthMenu.addItem(item)
        }
        let widthItem = NSMenuItem(
            title: L("宽度比例", "Width", "Ширина"),
            action: nil,
            keyEquivalent: ""
        )
        widthItem.submenu = widthMenu
        menu.addItem(widthItem)

        menu.addItem(.separator())

        let copyItem = NSMenuItem(
            title: L("复制图片", "Copy Image", "Копировать изображение"),
            action: #selector(handleCopy),
            keyEquivalent: "c"
        )
        copyItem.target = self
        menu.addItem(copyItem)

        let previewItem = NSMenuItem(
            title: L("在预览中打开", "Open in Preview", "Открыть в Просмотре"),
            action: #selector(handlePreview),
            keyEquivalent: ""
        )
        previewItem.target = self
        previewItem.isEnabled = hasFile
        menu.addItem(previewItem)

        menu.addItem(.separator())

        let deleteItem = NSMenuItem(
            title: L("删除图片", "Delete Image", "Удалить изображение"),
            action: #selector(handleDelete),
            keyEquivalent: ""
        )
        deleteItem.target = self
        menu.addItem(deleteItem)

        return menu
    }

    @objc private func handleCopy() { onCopy() }
    @objc private func handlePreview() { onOpenPreview() }
    @objc private func handleDelete() { onDelete() }
    @objc private func handleWidth(_ item: NSMenuItem) {
        if let fraction = item.representedObject as? CGFloat {
            onSetWidthFraction(fraction)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if !hasFile {
            let rect = bounds.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            NSColor.secondaryLabelColor.withAlphaComponent(0.12).setFill()
            path.fill()
            let dashed = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            dashed.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.secondaryLabelColor.withAlphaComponent(0.6).setStroke()
            dashed.stroke()
        }
        if isSelected {
            let halo = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
            halo.lineWidth = 3
            NSColor.white.withAlphaComponent(0.6).setStroke()
            halo.stroke()
        }
        if isSelected || isHovering {
            let line = NSBezierPath(rect: bounds.insetBy(dx: 0.75, dy: 0.75))
            line.lineWidth = 1.5
            NSColor.controlAccentColor.setStroke()
            line.stroke()
        }
    }
}

// MARK: - Overlay manager

/// Keeps one overlay per hidden image token, anchored to the token's collapsed
/// glyph line. The plaintext token stays the source of truth.
@available(macOS 15.0, *)
final class NoteImageOverlayManager: NSObject {
    private struct Slot {
        let id: String
        let tokenRange: NSRange
        var width: CGFloat
        var height: CGFloat
        let hasFile: Bool
    }

    private weak var textView: TaskTextView?
    private let store: StickyImageStore
    private let layoutDelegate = ImageLineLayoutDelegate()
    private var overlays: [String: StickyNoteImageOverlayView] = [:]
    private var slots: [String: Slot] = [:]
    private var observers: [NSObjectProtocol] = []
    private var isRepositioning = false
    private var resizingKey: String?
    private var isHandlingAction = false
    private var parkedCaret: Int?

    init(imageStore: StickyImageStore) {
        self.store = imageStore
        super.init()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    var selectedImageID: String? {
        guard let tv = textView, let storage = tv.textStorage else { return nil }
        let text = storage.string as NSString
        guard let range = parkedTokenRange(in: text) else { return nil }
        return slots.first { $0.value.tokenRange == range }?.value.id
    }

    func attach(to textView: TaskTextView, scrollView: NSScrollView) {
        self.textView = textView
        textView.layoutManager?.delegate = layoutDelegate
        layoutDelegate.onLayoutComplete = { [weak self] in self?.reposition() }

        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in self?.reposition() })
        observers.append(center.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in self?.refresh() })
        observers.append(center.addObserver(
            forName: NSTextView.didChangeSelectionNotification,
            object: textView,
            queue: .main
        ) { [weak self] _ in self?.selectionDidChange() })
    }

    private func selectionDidChange() {
        guard let tv = textView else { return }
        if isHandlingAction { return }
        if let parked = parkedCaret,
           tv.selectedRange() == NSRange(location: parked, length: 0) { return }
        parkedCaret = nil
        for (_, overlay) in overlays { overlay.setSelected(false) }
    }

    /// Called by the editor coordinator after each style pass.
    func refresh() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let oldRanges = layoutDelegate.heights.map(\.range)
        layoutDelegate.heights = currentTokens(in: storage).map {
            let size = displaySize(for: $0.token)
            return ($0.token.range, size.height, size.width)
        }
        let changed = oldRanges + layoutDelegate.heights.map(\.range)
        for range in changed where range.location != NSNotFound {
            tv.layoutManager?.invalidateLayout(
                forCharacterRange: range,
                actualCharacterRange: nil
            )
        }
        reposition()
    }

    // MARK: Resize

    private func handleDrag(_ key: String, point: NSPoint, finished: Bool) {
        guard let tv = textView, let overlay = overlays[key],
              var slot = slots[key], let storage = tv.textStorage else { return }
        resizingKey = finished ? nil : key
        let cap = tv.textContainer?.size.width ?? slot.width
        let width = min(
            max(NoteImageMetrics.minWidth, point.x - overlay.frame.minX),
            max(NoteImageMetrics.minWidth, cap)
        )
        guard abs(width - slot.width) > 0.25, slot.height > 0 else {
            if finished {
                resizingKey = nil
                overlay.hideSize()
            }
            return
        }
        let height = width * slot.height / slot.width
        slot.width = width
        slot.height = height
        slots[key] = slot
        overlay.frame.size = NSSize(width: width, height: height)

        if !finished {
            overlay.showSize(width: width, height: height)
            layoutDelegate.heights = layoutDelegate.heights.map {
                $0.range == slot.tokenRange
                    ? (range: $0.range, height: height, width: width) : $0
            }
            tv.layoutManager?.invalidateLayout(
                forCharacterRange: slot.tokenRange,
                actualCharacterRange: nil
            )
            return
        }
        resizingKey = nil
        overlay.hideSize()
        commitWidth(width, for: slot, in: tv, storage: storage)
    }

    private func commitWidth(
        _ width: CGFloat,
        for slot: Slot,
        in tv: TaskTextView,
        storage: NSTextStorage
    ) {
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = closestToken(to: slot, in: tokens) else { return }
        let replacement = StickyImageTokenParser.token(id: token.id, width: width.rounded())
        guard (replacement as NSString) != (storage.string as NSString).substring(with: token.range) as NSString,
              tv.shouldChangeText(in: token.range, replacementString: replacement) else { return }
        let selection = tv.selectedRange()
        storage.replaceCharacters(in: token.range, with: replacement)
        tv.didChangeText()
        let delta = (replacement as NSString).length - token.range.length
        if delta != 0, selection.location > NSMaxRange(token.range) {
            tv.setSelectedRange(NSRange(
                location: selection.location + delta,
                length: selection.length
            ))
        }
    }

    // MARK: Actions

    func copyImage(id: String) {
        guard let image = store.image(id: id) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    func openInPreview(id: String) {
        guard let url = store.fileURLIfExists(id: id) else { return }
        NSWorkspace.shared.open(url)
    }

    func deleteImage(id: String) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = tokens.first(where: { $0.id == id }) else { return }
        isHandlingAction = true
        defer { isHandlingAction = false }
        var range = token.range
        // Remove one trailing newline so deleting an image-only line leaves no
        // stray blank line.
        let ns = storage.string as NSString
        if NSMaxRange(range) < ns.length, ns.character(at: NSMaxRange(range)) == 10 {
            range.length += 1
        }
        guard tv.shouldChangeText(in: range, replacementString: "") else { return }
        storage.replaceCharacters(in: range, with: "")
        tv.didChangeText()
        parkedCaret = nil
        refresh()
    }

    /// Delete the token immediately before the caret, if any. Used by Backspace.
    @discardableResult
    func deleteTokenBeforeCaret() -> Bool {
        guard let tv = textView, let storage = tv.textStorage else { return false }
        let caret = tv.selectedRange().location
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = tokens.last(where: { NSMaxRange($0.range) == caret }) else { return false }
        isHandlingAction = true
        defer { isHandlingAction = false }
        guard tv.shouldChangeText(in: token.range, replacementString: "") else { return false }
        storage.replaceCharacters(in: token.range, with: "")
        tv.didChangeText()
        parkedCaret = nil
        refresh()
        return true
    }

    /// Delete the token immediately after the caret, if any. Used by forward delete.
    @discardableResult
    func deleteTokenAfterCaret() -> Bool {
        guard let tv = textView, let storage = tv.textStorage else { return false }
        let caret = tv.selectedRange().location
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = tokens.first(where: { $0.range.location == caret }) else { return false }
        isHandlingAction = true
        defer { isHandlingAction = false }
        var range = token.range
        let ns = storage.string as NSString
        if NSMaxRange(range) < ns.length, ns.character(at: NSMaxRange(range)) == 10 {
            range.length += 1
        }
        guard tv.shouldChangeText(in: range, replacementString: "") else { return false }
        storage.replaceCharacters(in: range, with: "")
        tv.didChangeText()
        parkedCaret = nil
        refresh()
        return true
    }

    /// Move the selection frame to the previous/next image. Returns false when
    /// no other image exists.
    @discardableResult
    func selectAdjacentImage(forward: Bool) -> Bool {
        guard let tv = textView, let storage = tv.textStorage else { return false }
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard !tokens.isEmpty else { return false }
        let currentRange = parkedTokenRange(in: storage.string as NSString)
        let ordered = tokens.sorted { $0.range.location < $1.range.location }

        let target: StickyImageToken?
        if let currentRange {
            if forward {
                target = ordered.first { $0.range.location > currentRange.location }
            } else {
                target = ordered.last { $0.range.location < currentRange.location }
            }
        } else {
            let caret = tv.selectedRange().location
            if forward {
                target = ordered.first { $0.range.location >= caret }
            } else {
                target = ordered.last { NSMaxRange($0.range) <= caret }
            }
        }
        guard let target else { return false }
        selectToken(target, in: tv, storage: storage)
        return true
    }

    // MARK: Anchoring

    private func currentTokens(in storage: NSTextStorage)
        -> [(token: StickyImageToken, hidden: Bool)] {
        let length = storage.length
        return StickyImageTokenParser.tokens(in: storage.string).map { token in
            let hidden = token.range.location < length
                && storage.attribute(.notyHidden, at: token.range.location,
                                     effectiveRange: nil) != nil
            return (token, hidden)
        }.filter(\.hidden)
    }

    private func displaySize(for token: StickyImageToken)
        -> (width: CGFloat, height: CGFloat, hasFile: Bool) {
        let container = textView?.textContainer?.size.width ?? NoteImageMetrics.defaultMaxWidth
        return NoteImageMetrics.displaySize(
            id: token.id,
            tokenWidth: token.width,
            containerWidth: container,
            store: store
        )
    }

    private func reposition() {
        guard !isRepositioning else { return }
        isRepositioning = true
        defer { isRepositioning = false }

        guard let tv = textView, let storage = tv.textStorage,
              let lm = tv.layoutManager, let tc = tv.textContainer else {
            removeAll()
            return
        }

        var wanted: [String: (slot: Slot, frame: NSRect)] = [:]
        let origin = tv.textContainerOrigin
        for entry in currentTokens(in: storage) {
            let size = displaySize(for: entry.token)
            lm.ensureLayout(for: tc)
            let glyphs = lm.glyphRange(
                forCharacterRange: entry.token.range,
                actualCharacterRange: nil
            )
            guard glyphs.length > 0, glyphs.location != NSNotFound else { continue }
            let used = lm.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            guard used.height > 0 else { continue }
            let frame = NSRect(
                x: used.minX + origin.x,
                y: used.minY + origin.y + NoteImageMetrics.verticalPadding,
                width: size.width,
                height: size.height
            )
            let key = "\(entry.token.range.location):\(entry.token.id)"
            wanted[key] = (
                Slot(
                    id: entry.token.id,
                    tokenRange: entry.token.range,
                    width: size.width,
                    height: size.height,
                    hasFile: size.hasFile
                ),
                frame
            )
        }

        for (key, overlay) in overlays where wanted[key] == nil {
            if overlay.isSelected { parkedCaret = nil }
            overlay.removeFromSuperview()
            overlays.removeValue(forKey: key)
            slots.removeValue(forKey: key)
        }
        for (key, info) in wanted {
            slots[key] = info.slot
            if let overlay = overlays[key] {
                if key != resizingKey { overlay.frame = info.frame }
            } else {
                let overlay = StickyNoteImageOverlayView(
                    imageID: info.slot.id,
                    image: info.slot.hasFile ? store.image(id: info.slot.id) : nil
                )
                overlay.frame = info.frame
                overlay.onSelect = { [weak self] picked in self?.select(picked) }
                overlay.onDrag = { [weak self] point, finished in
                    self?.handleDrag(key, point: point, finished: finished)
                }
                overlay.onCopy = { [weak self] in self?.copyImage(id: info.slot.id) }
                overlay.onOpenPreview = { [weak self] in self?.openInPreview(id: info.slot.id) }
                overlay.onDelete = { [weak self] in self?.deleteImage(id: info.slot.id) }
                overlay.onSetWidthFraction = { [weak self] fraction in
                    self?.setWidthFraction(key: key, fraction: fraction)
                }
                tv.addSubview(overlay)
                overlays[key] = overlay
            }
        }
    }

    private func setWidthFraction(key: String, fraction: CGFloat) {
        isHandlingAction = true
        defer { isHandlingAction = false }
        guard let slot = slots[key], let tv = textView, let storage = tv.textStorage else { return }
        let containerWidth = tv.textContainer?.size.width ?? NoteImageMetrics.defaultMaxWidth
        let targetWidth = max(
            NoteImageMetrics.minWidth,
            (containerWidth * fraction).rounded()
        )
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = closestToken(to: slot, in: tokens) else { return }
        let replacement = StickyImageTokenParser.token(id: token.id, width: targetWidth)
        guard tv.shouldChangeText(in: token.range, replacementString: replacement) else { return }
        storage.replaceCharacters(in: token.range, with: replacement)
        tv.didChangeText()
        refresh()
    }

    private func closestToken(
        to slot: Slot,
        in tokens: [StickyImageToken]
    ) -> StickyImageToken? {
        tokens.filter { $0.id == slot.id }.min {
            abs($0.range.location - slot.tokenRange.location)
                < abs($1.range.location - slot.tokenRange.location)
        }
    }

    private func select(_ picked: StickyNoteImageOverlayView) {
        for (_, overlay) in overlays {
            overlay.setSelected(overlay === picked)
        }
        guard let key = overlays.first(where: { $0.value === picked })?.key,
              let slot = slots[key],
              let tv = textView, let storage = tv.textStorage else { return }
        let tokens = StickyImageTokenParser.tokens(in: storage.string)
        guard let token = closestToken(to: slot, in: tokens) else { return }
        var caret = NSMaxRange(token.range)
        if caret < storage.length, (storage.string as NSString).character(at: caret) == 10 {
            caret += 1
        }
        parkedCaret = caret
        tv.setSelectedRange(NSRange(location: caret, length: 0))
        tv.window?.makeFirstResponder(tv)
    }

    private func selectToken(
        _ token: StickyImageToken,
        in tv: TaskTextView,
        storage: NSTextStorage
    ) {
        guard let key = slots.first(where: { $0.value.tokenRange == token.range })?.key,
              let overlay = overlays[key] else { return }
        for (_, other) in overlays { other.setSelected(other === overlay) }
        var caret = NSMaxRange(token.range)
        if caret < storage.length, (storage.string as NSString).character(at: caret) == 10 {
            caret += 1
        }
        parkedCaret = caret
        tv.setSelectedRange(NSRange(location: caret, length: 0))
        tv.window?.makeFirstResponder(tv)
    }

    private func parkedTokenRange(in text: NSString) -> NSRange? {
        guard let parked = parkedCaret else { return nil }
        return slots.first {
            StickyImageEditing.isParked(
                caret: parked,
                tokenRange: $0.value.tokenRange,
                text: text
            )
        }?.value.tokenRange
    }

    private func removeAll() {
        for (_, overlay) in overlays { overlay.removeFromSuperview() }
        overlays.removeAll()
        slots.removeAll()
        layoutDelegate.heights = []
        parkedCaret = nil
    }
}

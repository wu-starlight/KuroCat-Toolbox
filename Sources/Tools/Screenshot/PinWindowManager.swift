import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Image encoding

enum ImageExport {
    static func data(_ image: CGImage, format: ScreenshotImageFormat) -> Data? {
        let mutable = NSMutableData()
        let type = (format == .png ? UTType.png : UTType.jpeg).identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(
            mutable as CFMutableData,
            type,
            1,
            nil
        ) else {
            return nil
        }
        var properties: [CFString: Any] = [:]
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = 0.9
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }

    static func timestampName(format: ScreenshotImageFormat) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "KuroCat_\(formatter.string(from: Date())).\(format.fileExtension)"
    }
}

// MARK: - Pin content view

private final class PinContentView: NSView {
    weak var panel: PinPanel?
    var image: CGImage?
    private var hovered = false

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let image {
            context.interpolationQuality = .high
            context.draw(image, in: bounds)
        }
        let border = NSColor.white.withAlphaComponent(hovered ? 0.9 : 0.45)
        context.setStrokeColor(border.cgColor)
        context.setLineWidth(1)
        context.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            panel?.closeSelf()
            return
        }
        window?.makeKey()
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        window?.setFrameOrigin(NSPoint(
            x: dragStartOrigin.x + (current.x - dragStartMouse.x),
            y: dragStartOrigin.y + (current.y - dragStartMouse.y)
        ))
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeKey()
        panel?.showContextMenu(at: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let panel else { return }
        if event.modifierFlags.contains(.option) {
            let delta: CGFloat = event.scrollingDeltaY > 0 ? 0.1 : -0.1
            panel.adjustOpacity(by: delta)
        } else {
            let ticks = Int((event.scrollingDeltaY / 10).rounded())
            guard ticks != 0 else { return }
            panel.adjustScale(ticks: ticks, at: NSEvent.mouseLocation)
        }
    }

    override func magnify(with event: NSEvent) {
        let ticks = Int((event.magnification * 10).rounded())
        guard ticks != 0 else { return }
        panel?.adjustScale(ticks: ticks, at: NSEvent.mouseLocation)
    }
}

// MARK: - Pin panel

final class PinPanel: NSPanel {
    private(set) var image: CGImage?
    let baseSize: CGSize
    private let defaultSaveDirectory: URL
    private let defaultFormat: ScreenshotImageFormat
    private var currentScale: CGFloat = 1

    weak var manager: PinWindowManager?
    var onClose: (() -> Void)?
    var onToast: ((String) -> Void)?

    private let content: PinContentView
    private var capsule: NSTextField?
    private var capsuleHideWork: DispatchWorkItem?
    private var didClose = false

    init(
        image: CGImage,
        frame: CGRect,
        defaultSaveDirectory: URL,
        defaultFormat: ScreenshotImageFormat
    ) {
        self.image = image
        self.baseSize = frame.size
        self.defaultSaveDirectory = defaultSaveDirectory
        self.defaultFormat = defaultFormat
        self.content = PinContentView(frame: CGRect(origin: .zero, size: frame.size))
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        becomesKeyOnlyIfNeeded = true
        content.autoresizingMask = [.width, .height]
        content.image = image
        content.panel = self
        contentView = content
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closeSelf()
            return
        }
        super.keyDown(with: event)
    }

    func releaseImage() {
        content.image = nil
        image = nil
    }

    func closeSelf() {
        guard !didClose else { return }
        didClose = true
        capsuleHideWork?.cancel()
        onClose?()
    }

    // MARK: Scale and opacity

    func adjustScale(ticks: Int, at cursor: CGPoint) {
        let newScale = PinWindowMath.scaleStep(currentScale, ticks: ticks)
        guard abs(newScale - currentScale) > 0.0001 else { return }
        let oldFrame = frame
        let relX = (cursor.x - oldFrame.minX) / max(oldFrame.width, 1)
        let relY = (cursor.y - oldFrame.minY) / max(oldFrame.height, 1)
        let newSize = PinWindowMath.scaledSize(base: baseSize, scale: newScale)
        let origin = CGPoint(
            x: cursor.x - relX * newSize.width,
            y: cursor.y - relY * newSize.height
        )
        currentScale = newScale
        setFrame(CGRect(origin: origin, size: newSize), display: true)
        showCapsule("\(Int((newScale * 100).rounded()))%")
    }

    func adjustOpacity(by delta: CGFloat) {
        alphaValue = PinWindowMath.clampOpacity(alphaValue + delta)
        showCapsule("\(Int((alphaValue * 100).rounded()))%")
    }

    @objc private func resetScale() {
        currentScale = 1
        alphaValue = 1
        setFrame(CGRect(origin: frame.origin, size: baseSize), display: true)
        showCapsule("100%")
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else { return }
        alphaValue = PinWindowMath.clampOpacity(CGFloat(value))
        showCapsule("\(Int((alphaValue * 100).rounded()))%")
    }

    // MARK: Capsule

    private func showCapsule(_ text: String) {
        capsuleHideWork?.cancel()
        let label: NSTextField
        if let existing = capsule {
            label = existing
        } else {
            label = NSTextField(labelWithString: "")
            label.textColor = .white
            label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            label.alignment = .center
            label.drawsBackground = true
            label.backgroundColor = NSColor.black.withAlphaComponent(0.7)
            label.isBordered = false
            label.isEditable = false
            label.wantsLayer = true
            label.layer?.cornerRadius = 8
            label.layer?.masksToBounds = true
            content.addSubview(label)
            capsule = label
        }
        label.stringValue = text
        label.isHidden = false
        label.alphaValue = 1
        label.sizeToFit()
        let size = CGSize(width: max(48, label.frame.width + 20), height: max(24, label.frame.height + 6))
        label.frame = CGRect(
            x: content.bounds.maxX - size.width - 12,
            y: content.bounds.maxY - size.height - 12,
            width: size.width,
            height: size.height
        )

        let work = DispatchWorkItem { [weak label] in
            guard let label else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                label.animator().alphaValue = 0
            }, completionHandler: {
                label.isHidden = true
            })
        }
        capsuleHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    // MARK: Context menu

    func showContextMenu(at event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(menuItem(L("复制图片", "Copy Image", "Копировать изображение"), #selector(copyImage)))
        menu.addItem(menuItem(L("另存为…", "Save As…", "Сохранить как…"), #selector(saveAs)))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("重置为 100%", "Reset to 100%", "Сбросить до 100%"), #selector(resetScale)))

        let opacityItem = NSMenuItem(title: L("透明度", "Opacity", "Непрозрачность"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for value in [1.0, 0.75, 0.5, 0.25] {
            let item = NSMenuItem(title: "\(Int(value * 100))%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            submenu.addItem(item)
        }
        opacityItem.submenu = submenu
        menu.addItem(opacityItem)

        menu.addItem(.separator())
        menu.addItem(menuItem(L("关闭此贴图", "Close This Pin", "Закрыть это изображение"), #selector(closeSelfFromMenu)))
        if (manager?.count ?? 0) >= 2 {
            menu.addItem(menuItem(L("关闭全部贴图", "Close All Pins", "Закрыть все изображения"), #selector(closeAllPins)))
        }

        let point = content.convert(event.locationInWindow, from: nil)
        menu.popUp(positioning: nil, at: point, in: content)
    }

    private func menuItem(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func copyImage() {
        guard let image else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let png = ImageExport.data(image, format: .png) {
            pasteboard.setData(png, forType: .png)
        }
        pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
        onToast?(L("已复制到剪贴板", "Copied to clipboard", "Скопировано в буфер"))
    }

    @objc private func saveAs() {
        guard let image else { return }
        let panel = NSSavePanel()
        panel.directoryURL = defaultSaveDirectory
        panel.nameFieldStringValue = ImageExport.timestampName(format: defaultFormat)
        panel.beginSheetModal(for: self) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            guard let data = ImageExport.data(image, format: self.defaultFormat) else {
                self.onToast?(L("保存失败", "Save failed", "Не удалось сохранить"))
                return
            }
            do {
                try data.write(to: url)
                self.onToast?(L("已保存截图", "Screenshot saved", "Снимок сохранён"))
            } catch {
                self.onToast?(L("保存失败", "Save failed", "Не удалось сохранить"))
            }
        }
    }

    @objc private func closeSelfFromMenu() {
        closeSelf()
    }

    @objc private func closeAllPins() {
        manager?.closeAll()
    }
}

// MARK: - Manager

final class PinWindowManager {
    static let shared = PinWindowManager()
    static let maximumPins = 32

    var onToast: ((String) -> Void)?
    private var panels: [PinPanel] = []
    private(set) var pinnedWindowNumbers: Set<CGWindowID> = []

    var count: Int { panels.count }

    func pin(
        image: CGImage,
        at frame: CGRect,
        defaultSaveDirectory: URL,
        defaultFormat: ScreenshotImageFormat
    ) {
        guard panels.count < Self.maximumPins else {
            onToast?(L(
                "最多同时固定 32 张贴图",
                "At most 32 pins at once",
                "Не более 32 закреплённых изображений"
            ))
            return
        }

        let panel = PinPanel(
            image: image,
            frame: frame,
            defaultSaveDirectory: defaultSaveDirectory,
            defaultFormat: defaultFormat
        )
        panel.manager = self
        panel.onToast = { [weak self] text in self?.onToast?(text) }
        panel.onClose = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.remove(panel)
        }
        panels.append(panel)
        panel.orderFrontRegardless()
        pinnedWindowNumbers.insert(CGWindowID(panel.windowNumber))
    }

    func closeAll() {
        for panel in panels {
            panel.releaseImage()
            panel.orderOut(nil)
        }
        panels.removeAll()
        pinnedWindowNumbers.removeAll()
    }

    private func remove(_ panel: PinPanel) {
        guard let index = panels.firstIndex(where: { $0 === panel }) else { return }
        panels.remove(at: index)
        pinnedWindowNumbers.remove(CGWindowID(panel.windowNumber))
        panel.releaseImage()
        panel.orderOut(nil)
    }
}

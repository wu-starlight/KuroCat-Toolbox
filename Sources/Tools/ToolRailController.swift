import AppKit

private final class ToolRailPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSView(frame: .zero)
    }
}

private final class ToolRailButton: NSButton {
    let toolID: String
    var onRightClick: (() -> Void)?
    private var hoverArea: NSTrackingArea?

    init(toolID: String, tooltip: String, image: NSImage?) {
        self.toolID = toolID
        super.init(frame: .zero)
        title = ""
        self.image = image
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        isBordered = false
        bezelStyle = .regularSquare
        self.toolTip = tooltip
        setAccessibilityLabel(tooltip)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }
}

final class ToolRailController {
    private weak var overlayWindow: OverlayWindow?
    private let registry: ToolRegistry
    private let panel = ToolRailPanel()

    private var buttons: [ToolRailButton] = []
    private var builtRevision = -1
    private var stateMachine = ToolRailStateMachine()
    private var lastFrame: CGRect = .zero

    var isEnabled = true {
        didSet {
            if !isEnabled { hideNow() }
        }
    }
    var isPetVisibleProvider: (() -> Bool)?
    var isDraggingProvider: (() -> Bool)?
    var isUIActiveProvider: (() -> Bool)?
    var onOpenSettings: (() -> Void)?
    var onPreferencesChanged: (() -> Void)?

    private var visibleTools: [any KuroTool] {
        registry.activeTools.filter { !ToolPreferences.shared.isHidden($0.id) }
    }

    init(overlayWindow: OverlayWindow, registry: ToolRegistry) {
        self.overlayWindow = overlayWindow
        self.registry = registry
    }

    func reloadTools() {
        builtRevision = -1
        if visibleTools.isEmpty {
            hideNow()
        }
    }

    func hideNow() {
        stateMachine.reset()
        panel.ignoresMouseEvents = true
        if panel.isVisible {
            panel.alphaValue = 0
            panel.orderOut(nil)
        }
    }

    func update(cursor: CGPoint, now: TimeInterval) {
        guard isEnabled,
              let overlayWindow,
              !visibleTools.isEmpty,
              isPetVisibleProvider?() ?? true,
              !(isDraggingProvider?() ?? false),
              !(isUIActiveProvider?() ?? false),
              CatSettings.shared.obsCaptureMode == 0 else {
            hideNow()
            return
        }

        let catFrame = overlayWindow.frame
        let visibleFrame = overlayWindow.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? .zero
        guard !visibleFrame.isEmpty else {
            hideNow()
            return
        }

        let tools = Array(visibleTools.prefix(ToolRailLayout.maximumTools))
        rebuildIfNeeded(tools: tools)

        let titleStyle = ToolPreferences.shared.titleStyle
        let railFrame = ToolRailLayout.frame(
            toolCount: tools.count,
            catWindowFrame: catFrame,
            visibleFrame: visibleFrame,
            titleStyle: titleStyle
        )
        guard !railFrame.isEmpty else {
            hideNow()
            return
        }

        if panel.frame != railFrame {
            panel.setFrame(railFrame, display: false)
            layoutButtons()
        }

        let baseLevel: NSWindow.Level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
        let level = ToolMenuPresenter.isTracking
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) - 1)
            : baseLevel
        if panel.level != level {
            panel.level = level
        }

        if ToolMenuPresenter.isTracking {
            applyVisibility(stateMachine.isVisible)
            return
        }

        if CatSettings.shared.fullClickThrough, !NSEvent.modifierFlags.contains(.option) {
            hideNow()
            return
        }

        let insideCat = catFrame.insetBy(dx: -8, dy: -8).contains(cursor)
        let onRail = panel.isVisible && panel.frame.contains(cursor)

        let shouldShow = stateMachine.update(
            pointerInside: insideCat,
            pointerOnRail: onRail,
            now: now
        )
        applyVisibility(shouldShow)
    }

    private func rebuildIfNeeded(tools: [any KuroTool]) {
        guard builtRevision != registry.revision else { return }
        builtRevision = registry.revision

        for button in buttons {
            button.removeFromSuperview()
        }
        buttons = tools.map { tool in
            let style = ToolPreferences.shared.titleStyle
            let iconSide = ToolPreferences.shared.iconSize
            let image = NSImage(
                systemSymbolName: ToolIconKey.sfSymbol(for: tool.iconKey),
                accessibilityDescription: tool.title
            )
            image?.size = NSSize(width: iconSide >= 24 ? 22 : 16, height: iconSide >= 24 ? 22 : 16)
            image?.isTemplate = true
            let button = ToolRailButton(toolID: tool.id, tooltip: tool.title, image: image)
            switch style {
            case .icon:
                button.title = ""
                button.imagePosition = .imageOnly
            case .text:
                button.image = nil
                button.title = tool.title
                button.imagePosition = .noImage
            case .iconAndText:
                button.title = tool.title
                button.imagePosition = .imageLeading
            }
            button.font = .systemFont(ofSize: 11)
            button.lineBreakMode = .byTruncatingTail
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.onRightClick = { [weak self, weak button] in
                guard let self, let button else { return }
                self.showContextMenu(for: button)
            }
            panel.contentView?.addSubview(button)
            return button
        }
        layoutButtons()
    }

    private func layoutButtons() {
        let height = ToolRailLayout.height(toolCount: buttons.count)
        let buttonWidth = ToolRailLayout.buttonWidth(for: ToolPreferences.shared.titleStyle)
        for (index, button) in buttons.enumerated() {
            let y = height
                - ToolRailLayout.padding
                - CGFloat(index + 1) * ToolRailLayout.buttonSize.height
                - CGFloat(index) * ToolRailLayout.spacing
            button.frame = CGRect(
                x: ToolRailLayout.padding,
                y: y,
                width: buttonWidth,
                height: ToolRailLayout.buttonSize.height
            )
        }
    }

    private func showContextMenu(for button: ToolRailButton) {
        guard let tool = registry.tools.first(where: { $0.id == button.toolID }) else { return }
        let menu = NSMenu()

        let open = NSMenuItem(
            title: L("打开配置文件夹", "Open Config Folder", "Открыть папку настроек"),
            action: #selector(contextOpenFolder(_:)),
            keyEquivalent: ""
        )
        open.target = self
        open.representedObject = tool.id
        menu.addItem(open)

        let settings = NSMenuItem(
            title: L("设置…", "Settings…", "Настройки…"),
            action: #selector(contextOpenSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let hide = NSMenuItem(
            title: L("隐藏", "Hide", "Скрыть"),
            action: #selector(contextHideTool(_:)),
            keyEquivalent: ""
        )
        hide.target = self
        hide.representedObject = tool.id
        menu.addItem(hide)

        ToolMenuPresenter.present(menu, from: .screen(NSEvent.mouseLocation))
    }

    @objc private func contextOpenFolder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let tool = registry.tools.first(where: { $0.id == id }) as? FileMenuTool else { return }
        NSWorkspace.shared.open(tool.settingsFolderURL)
    }

    @objc private func contextOpenSettings() {
        onOpenSettings?()
    }

    @objc private func contextHideTool(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        ToolPreferences.shared.setHidden(true, for: id)
        reloadTools()
        onPreferencesChanged?()
    }

    private func applyVisibility(_ visible: Bool) {
        if visible {
            panel.ignoresMouseEvents = false
            if !panel.isVisible {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
            }
            if panel.alphaValue < 1 {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    panel.animator().alphaValue = 1
                }
            }
        } else {
            panel.ignoresMouseEvents = true
            guard panel.isVisible else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, !self.stateMachine.isVisible else { return }
                self.panel.orderOut(nil)
            })
        }
    }

    @objc private func buttonClicked(_ sender: ToolRailButton) {
        guard let tool = registry.tools.first(where: { $0.id == sender.toolID }) else { return }
        tool.activate(from: .view(sender))
    }
}

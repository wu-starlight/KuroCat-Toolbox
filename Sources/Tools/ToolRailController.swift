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

    init(overlayWindow: OverlayWindow, registry: ToolRegistry) {
        self.overlayWindow = overlayWindow
        self.registry = registry
    }

    func reloadTools() {
        builtRevision = -1
        if registry.activeTools.isEmpty {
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
              !registry.activeTools.isEmpty,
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

        let tools = Array(registry.activeTools.prefix(ToolRailLayout.maximumTools))
        rebuildIfNeeded(tools: tools)

        let railFrame = ToolRailLayout.frame(
            toolCount: tools.count,
            catWindowFrame: catFrame,
            visibleFrame: visibleFrame
        )
        guard !railFrame.isEmpty else {
            hideNow()
            return
        }

        if panel.frame != railFrame {
            panel.setFrame(railFrame, display: false)
            layoutButtons()
        }

        let level: NSWindow.Level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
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
            let image = NSImage(
                systemSymbolName: ToolIconKey.sfSymbol(for: tool.iconKey),
                accessibilityDescription: tool.title
            )
            image?.size = NSSize(width: 16, height: 16)
            image?.isTemplate = true
            let button = ToolRailButton(toolID: tool.id, tooltip: tool.title, image: image)
            button.target = self
            button.action = #selector(buttonClicked(_:))
            panel.contentView?.addSubview(button)
            return button
        }
        layoutButtons()
    }

    private func layoutButtons() {
        let height = ToolRailLayout.height(toolCount: buttons.count)
        for (index, button) in buttons.enumerated() {
            let y = height
                - ToolRailLayout.padding
                - CGFloat(index + 1) * ToolRailLayout.buttonSize.height
                - CGFloat(index) * ToolRailLayout.spacing
            button.frame = CGRect(
                x: ToolRailLayout.padding,
                y: y,
                width: ToolRailLayout.buttonSize.width,
                height: ToolRailLayout.buttonSize.height
            )
        }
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

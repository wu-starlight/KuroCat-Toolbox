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

private enum ToolRailButtonPalette {
    static let cream = NSColor(srgbRed: 1.00, green: 0.94, blue: 0.88, alpha: 1)

    // Same black as the classic black cat (`CatRenderer.catBlack`).
    static let baseFill = NSColor(calibratedRed: 0.085, green: 0.085, blue: 0.095, alpha: 1)
    static let baseBorder = NSColor(srgbRed: 1.00, green: 0.80, blue: 0.66, alpha: 0.18)
    static let hoverFill = NSColor(calibratedRed: 0.125, green: 0.125, blue: 0.14, alpha: 1)
    static let hoverBorder = NSColor(srgbRed: 1.00, green: 0.82, blue: 0.68, alpha: 0.32)
    static let pressFill = NSColor(calibratedRed: 0.045, green: 0.045, blue: 0.055, alpha: 1)
    static let paw = NSColor(srgbRed: 1.00, green: 0.85, blue: 0.72, alpha: 0.85)
}

private final class ToolRailButton: NSButton {
    let toolID: String
    var onRightClick: (() -> Void)?
    var onDragActiveChanged: ((Bool) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?
    private var acceptsFileDrops = false
    private var isDragActive = false
    private let pawView = NSImageView()

    init(toolID: String, tooltip: String, image: NSImage?) {
        self.toolID = toolID
        super.init(frame: .zero)
        title = ""
        self.image = image
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        isBordered = false
        bezelStyle = .regularSquare
        setAccessibilityLabel(tooltip)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        contentTintColor = ToolRailButtonPalette.cream

        pawView.image = NSImage(
            systemSymbolName: "pawprint.fill",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        )
        pawView.imageScaling = .scaleProportionallyDown
        pawView.contentTintColor = ToolRailButtonPalette.paw
        pawView.alphaValue = 0
        pawView.setAccessibilityElement(false)
        addSubview(pawView)

        applyAppearance(hovered: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Registers the button as a Finder file-drop destination when the tool
    /// accepts dropped files.
    func configureFileDrops(accepts: Bool) {
        guard accepts != acceptsFileDrops else { return }
        acceptsFileDrops = accepts
        if accepts {
            registerForDraggedTypes([.fileURL])
        } else {
            unregisterDraggedTypes()
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsFileDrops, hasFileURLs(sender) else { return [] }
        setDragActive(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsFileDrops, isDragActive, hasFileURLs(sender) else { return [] }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setDragActive(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        // AppKit's cleanup hook for a cancelled drag (Escape) or a completed
        // one; `draggingExited` only fires when the pointer leaves the bounds.
        setDragActive(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptsFileDrops && hasFileURLs(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedFileURLs(sender)
        setDragActive(false)
        guard acceptsFileDrops, !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }

    private func hasFileURLs(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
    }

    private func droppedFileURLs(_ sender: NSDraggingInfo) -> [URL] {
        let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) ?? []
        return objects.compactMap { ($0 as? NSURL) as URL? }.filter(\.isFileURL)
    }

    private func setDragActive(_ active: Bool) {
        guard isDragActive != active else { return }
        isDragActive = active
        applyAppearance(hovered: isMouseInside)
        onDragActiveChanged?(active)
    }

    /// Applies the black-cat plate. The rail floats over the desktop with no
    /// panel behind it, so the fill is opaque instead of relying on a dark
    /// material underneath; the warm border and cream glyphs keep it legible.
    private func applyAppearance(hovered: Bool) {
        guard let layer else { return }
        if isDragActive {
            layer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.26).cgColor
            layer.borderWidth = 2
            layer.borderColor = NSColor.controlAccentColor.cgColor
            setPawVisible(false)
            return
        }

        layer.borderWidth = 1
        layer.backgroundColor = (hovered
            ? ToolRailButtonPalette.hoverFill
            : ToolRailButtonPalette.baseFill).cgColor
        layer.borderColor = (hovered
            ? ToolRailButtonPalette.hoverBorder
            : ToolRailButtonPalette.baseBorder).cgColor
        setPawVisible(hovered)
    }

    private func setPawVisible(_ visible: Bool) {
        let target: CGFloat = visible ? 1 : 0
        guard pawView.alphaValue != target else { return }
        pawView.animator().alphaValue = target
    }

    override func layout() {
        super.layout()
        pawView.frame = NSRect(
            x: bounds.maxX - 13,
            y: 2,
            width: 10,
            height: 10
        )
    }

    override func mouseDown(with event: NSEvent) {
        if !isDragActive {
            layer?.backgroundColor = ToolRailButtonPalette.pressFill.cgColor
        }
        super.mouseDown(with: event)
        applyAppearance(hovered: isMouseInside)
    }

    /// Clears the drag highlight from a single teardown path (hide / rebuild)
    /// instead of waiting for an exit or drop callback.
    func cancelDragHighlight() {
        setDragActive(false)
    }

    private var isMouseInside: Bool {
        guard let window else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private(set) var isPointerInside = false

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
        isPointerInside = true
        applyAppearance(hovered: true)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isPointerInside = false
        applyAppearance(hovered: false)
        onHoverChanged?(false)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }
}

private final class ToolRailTipLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private final class ToolRailTipPanel: NSPanel {
    private let plate = NSView()
    private let label = ToolRailTipLabel(labelWithString: "")

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSView(frame: .zero)

        plate.wantsLayer = true
        plate.layer?.backgroundColor = NSColor(
            calibratedRed: 0.075,
            green: 0.075,
            blue: 0.09,
            alpha: 0.95
        ).cgColor
        plate.layer?.cornerRadius = 7
        plate.layer?.cornerCurve = .continuous
        plate.layer?.borderWidth = 1
        plate.layer?.borderColor = ToolRailButtonPalette.hoverBorder.cgColor
        contentView?.addSubview(plate)

        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = ToolRailButtonPalette.cream
        label.alignment = .center
        label.isBordered = false
        label.isEditable = false
        label.drawsBackground = false
        contentView?.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func size(for text: String, maxWidth: CGFloat) -> CGSize {
        label.stringValue = text
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        return ToolRailTipLayout.tipSize(
            forTextWidth: min(label.frame.width, maxWidth),
            textHeight: label.frame.height
        )
    }

    func present(text: String, at frame: CGRect, level: NSWindow.Level, maxWidth: CGFloat) {
        let tipSize = size(for: text, maxWidth: maxWidth)
        setFrame(frame, display: true)
        self.level = level
        plate.frame = CGRect(origin: .zero, size: tipSize)
        let labelWidth = min(label.frame.width, maxWidth)
        let labelHeight = label.frame.height
        label.frame = CGRect(
            x: (tipSize.width - labelWidth) / 2,
            y: (tipSize.height - labelHeight) / 2,
            width: labelWidth,
            height: labelHeight
        )
        orderFrontRegardless()
    }
}

private final class ToolContextActionTarget: NSObject {
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    @objc func run() {
        action()
    }
}

final class ToolRailController {
    private weak var overlayWindow: OverlayWindow?
    private let registry: ToolRegistry
    private let panel = ToolRailPanel()
    private let tipPanel = ToolRailTipPanel()
    private var railIsLeftOfCat = false
    private var pendingTipWork: DispatchWorkItem?

    /// Tooltips only appear after the pointer rests on a button. Showing and
    /// ordering a tip window on every enter/exit while the pointer sweeps the
    /// rail stormed the main thread and visibly stalled the pet animation.
    private static let tipHoverDelay: TimeInterval = 0.25

    private var buttons: [ToolRailButton] = []
    private var contextMenuTargets: [ToolContextActionTarget] = []
    private var builtRevision = -1
    private var stateMachine = ToolRailStateMachine()
    private var lastFrame: CGRect = .zero
    private var isDragHovering = false
    private var railIsShown = false
    private var isDismissingRail = false
    private var presentationGeneration = 0
    private var pendingHideWork: DispatchWorkItem?
    private var resignActiveObserver: NSObjectProtocol?

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var isEnabled = true {
        didSet {
            if !isEnabled { hideNow() }
        }
    }
    var isPetVisibleProvider: (() -> Bool)?
    var isDraggingProvider: (() -> Bool)?
    var isUIActiveProvider: (() -> Bool)?
    var onOpenSettings: ((String?) -> Void)?
    var onPreferencesChanged: (() -> Void)?

    private var visibleTools: [any KuroTool] {
        registry.activeTools.filter { !ToolPreferences.shared.isHidden($0.id) }
    }

    init(overlayWindow: OverlayWindow, registry: ToolRegistry) {
        self.overlayWindow = overlayWindow
        self.registry = registry
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hideTip()
        }
    }

    deinit {
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
    }

    func reloadTools() {
        builtRevision = -1
        if visibleTools.isEmpty {
            hideNow()
        }
    }

    func hideNow() {
        presentationGeneration += 1
        pendingHideWork?.cancel()
        pendingHideWork = nil
        railIsShown = false
        isDismissingRail = false
        stateMachine.reset()
        isDragHovering = false
        for button in buttons {
            button.cancelDragHighlight()
        }
        resetButtonPresentation(presented: false)
        hideTip()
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
            hideTip()
        }
        railIsLeftOfCat = railFrame.midX < catFrame.midX

        let baseLevel: NSWindow.Level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
        let isPresenting = ToolMenuPresenter.isTracking
            || ToolOverlayCoordinator.shared.isPresenting
        let level = isPresenting
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) - 1)
            : baseLevel
        if panel.level != level {
            panel.level = level
        }

        if ToolMenuPresenter.isTracking {
            hideTip()
            setRailVisible(stateMachine.isVisible)
            return
        }

        // A tool-owned panel (the Sticky Notes deck) keeps the rail available so
        // a second click on the same button can toggle the deck closed. The rail
        // sits one level below the deck and never overlaps its anchor button.
        if ToolOverlayCoordinator.shared.isPresenting {
            hideTip()
            setRailVisible(stateMachine.isVisible)
            return
        }

        if CatSettings.shared.fullClickThrough, !NSEvent.modifierFlags.contains(.option) {
            hideNow()
            return
        }

        let insideCat = catFrame.insetBy(dx: -8, dy: -8).contains(cursor)
        // A file hovering a drop-accepting button counts as being on the rail so
        // the rail cannot auto-hide out from under the drop.
        let onRail = isDragHovering || (panel.isVisible && panel.frame.contains(cursor))

        let shouldShow = stateMachine.update(
            pointerInside: insideCat,
            pointerOnRail: onRail,
            now: now
        )
        setRailVisible(shouldShow)
    }

    private func rebuildIfNeeded(tools: [any KuroTool]) {
        guard builtRevision != registry.revision else { return }
        builtRevision = registry.revision
        isDragHovering = false

        for button in buttons {
            button.cancelDragHighlight()
            button.removeFromSuperview()
        }
        buttons = tools.map { tool in
            let iconSide = ToolPreferences.shared.iconSize
            let displaySide: CGFloat = iconSide >= 24 ? 30 : 24
            let image = ToolIconKey.image(for: tool.iconKey, side: displaySide)
            image?.isTemplate = true
            let button = ToolRailButton(toolID: tool.id, tooltip: tool.title, image: image)
            button.title = ""
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.onRightClick = { [weak self, weak button] in
                guard let self, let button else { return }
                self.hideTip()
                self.showContextMenu(for: button)
            }
            button.onHoverChanged = { [weak self, weak button] hovering in
                guard let self, let button else { return }
                if hovering {
                    self.scheduleTip(for: button)
                } else {
                    self.cancelPendingTip()
                    self.hideTip()
                }
            }
            if tool.acceptsFileDrops {
                button.configureFileDrops(accepts: true)
                button.onDragActiveChanged = { [weak self] active in
                    self?.isDragHovering = active
                }
                button.onFilesDropped = { [weak self, weak button] urls in
                    guard let self, let button,
                          let droppedTool = self.registry.tools.first(where: {
                              $0.id == button.toolID
                          }) else { return }
                    droppedTool.handleDroppedFiles(urls, from: .view(button))
                }
            }
            panel.contentView?.addSubview(button)
            return button
        }
        layoutButtons()
        hideTip()
        resetButtonPresentation(presented: railIsShown)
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

    private func showContextMenu(for button: ToolRailButton) {
        guard let tool = registry.tools.first(where: { $0.id == button.toolID }) else { return }
        let menu = NSMenu()
        contextMenuTargets.removeAll()

        if #available(macOS 15.0, *), tool is StickyNotesTool {
            let quick = NSMenuItem(
                title: L("极速速记…", "Quick Capture…", "Быстрая заметка…"),
                action: #selector(contextQuickCapture(_:)),
                keyEquivalent: ""
            )
            quick.target = self
            quick.representedObject = tool.id
            menu.addItem(quick)

            let library = NSMenuItem(
                title: L("全部便签与归档…", "All Notes & Archive…", "Все заметки и архив…"),
                action: #selector(contextOpenLibrary(_:)),
                keyEquivalent: ""
            )
            library.target = self
            library.representedObject = tool.id
            menu.addItem(library)

            menu.addItem(.separator())
        }

        if let folder = tool.settingsFolderURL {
            let open = NSMenuItem(
                title: tool.openFolderMenuTitle,
                action: #selector(contextOpenFolder(_:)),
                keyEquivalent: ""
            )
            open.target = self
            open.representedObject = folder
            menu.addItem(open)
        }

        let settings = NSMenuItem(
            title: L("设置…", "Settings…", "Настройки…"),
            action: #selector(contextOpenSettings(_:)),
            keyEquivalent: ","
        )
        settings.target = self
        settings.representedObject = tool.id
        menu.addItem(settings)

        let extraItems = tool.contextMenuItems()
        if !extraItems.isEmpty {
            menu.addItem(.separator())
            for item in extraItems {
                let target = ToolContextActionTarget(action: item.action)
                contextMenuTargets.append(target)
                let menuItem = NSMenuItem(
                    title: item.title,
                    action: #selector(ToolContextActionTarget.run),
                    keyEquivalent: ""
                )
                menuItem.target = target
                menu.addItem(menuItem)
            }
        }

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

    @objc private func contextQuickCapture(_ sender: NSMenuItem) {
        guard #available(macOS 15.0, *),
              let id = sender.representedObject as? String,
              let tool = registry.tools.first(where: { $0.id == id }) as? StickyNotesTool
        else { return }
        tool.toggleQuickCapture()
    }

    @objc private func contextOpenLibrary(_ sender: NSMenuItem) {
        guard #available(macOS 15.0, *),
              let id = sender.representedObject as? String,
              let tool = registry.tools.first(where: { $0.id == id }) as? StickyNotesTool
        else { return }
        tool.openLibrary(mode: .all)
    }

    @objc private func contextOpenFolder(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(folder)
    }
    @objc private func contextOpenSettings(_ sender: NSMenuItem) {
        onOpenSettings?(sender.representedObject as? String)
    }

    @objc private func contextHideTool(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if #available(macOS 15.0, *),
           let noteTool = registry.tools.first(where: { $0.id == id }) as? StickyNotesTool {
            noteTool.flushAndCloseAll()
        }
        if #available(macOS 14.0, *),
           let clipboardTool = registry.tools.first(where: { $0.id == id }) as? ClipboardTool {
            clipboardTool.flushAndClose()
        }
        if let tool = registry.tools.first(where: { $0.id == id }) {
            tool.closeOwnedWindows()
        }
        ToolPreferences.shared.setHidden(true, for: id)
        reloadTools()
        onPreferencesChanged?()
    }

    private func setRailVisible(_ visible: Bool) {
        guard visible != railIsShown else { return }
        pendingHideWork?.cancel()
        pendingHideWork = nil
        presentationGeneration += 1
        let generation = presentationGeneration
        let wasDismissing = isDismissingRail
        railIsShown = visible

        if visible {
            isDismissingRail = false
            panel.ignoresMouseEvents = false
            if !panel.isVisible {
                panel.alphaValue = 1
                panel.orderFrontRegardless()
            }
            panel.alphaValue = 1
            animateButtonsIn(generation: generation, reset: !wasDismissing)
        } else {
            isDismissingRail = true
            panel.ignoresMouseEvents = true
            hideTip()
            animateButtonsOut(generation: generation)
        }
    }

    private func buttonTransform(offsetY: CGFloat, scale: CGFloat) -> CATransform3D {
        CATransform3DScale(CATransform3DMakeTranslation(0, offsetY, 0), scale, scale, 1)
    }

    private func animateButtonsIn(generation: Int, reset: Bool) {
        guard !buttons.isEmpty else { return }
        guard !reduceMotion else {
            resetButtonPresentation(presented: true)
            return
        }
        for (index, button) in buttons.enumerated() {
            button.layer?.removeAllAnimations()
            if reset {
                button.alphaValue = 0
                button.layer?.transform = buttonTransform(
                    offsetY: ToolRailAnimation.entranceOffset,
                    scale: ToolRailAnimation.entranceScale
                )
            }
            let reviving = !reset
            let delay = ToolRailAnimation.entranceDelay(forIndex: index, reviving: reviving)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak button] in
                guard let self, let button, self.presentationGeneration == generation else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = ToolRailAnimation.duration(reviving: reviving)
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.90, 0.32, 1.00)
                    context.allowsImplicitAnimation = true
                    button.animator().alphaValue = 1
                    button.layer?.transform = CATransform3DIdentity
                }
            }
        }
    }

    private func animateButtonsOut(generation: Int) {
        guard !buttons.isEmpty else {
            finishDismissal()
            return
        }
        guard !reduceMotion else {
            resetButtonPresentation(presented: false)
            finishDismissal()
            return
        }
        let count = buttons.count
        for (index, button) in buttons.enumerated() {
            button.layer?.removeAllAnimations()
            let delay = ToolRailAnimation.exitDelay(forIndex: index, count: count)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak button] in
                guard let self, let button, self.presentationGeneration == generation else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = ToolRailAnimation.exitDuration
                    context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    context.allowsImplicitAnimation = true
                    button.animator().alphaValue = 0
                    button.layer?.transform = self.buttonTransform(
                        offsetY: ToolRailAnimation.exitOffset,
                        scale: ToolRailAnimation.exitScale
                    )
                }
            }
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentationGeneration == generation, !self.railIsShown else { return }
            self.finishDismissal()
        }
        pendingHideWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + ToolRailAnimation.totalExitDuration(count: count),
            execute: work
        )
    }

    private func finishDismissal() {
        isDismissingRail = false
        hideTip()
        panel.orderOut(nil)
        panel.alphaValue = 1
        resetButtonPresentation(presented: false)
    }

    private func resetButtonPresentation(presented: Bool) {
        for button in buttons {
            button.layer?.removeAllAnimations()
            button.alphaValue = presented ? 1 : 0
            button.layer?.transform = presented
                ? CATransform3DIdentity
                : buttonTransform(
                    offsetY: ToolRailAnimation.entranceOffset,
                    scale: ToolRailAnimation.entranceScale
                )
        }
    }

    private func scheduleTip(for button: ToolRailButton) {
        cancelPendingTip()
        let work = DispatchWorkItem { [weak self, weak button] in
            guard let self, let button, button.isPointerInside, self.railIsShown else { return }
            self.pendingTipWork = nil
            self.showTip(for: button)
        }
        pendingTipWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.tipHoverDelay,
            execute: work
        )
    }

    private func cancelPendingTip() {
        pendingTipWork?.cancel()
        pendingTipWork = nil
    }

    private func showTip(for button: ToolRailButton) {
        guard railIsShown, panel.isVisible,
              let tool = registry.tools.first(where: { $0.id == button.toolID }) else { return }
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? .zero
        guard !visibleFrame.isEmpty else { return }
        let text = tool.title
        let maxWidth = ToolRailTipLayout.maxTextWidth(visibleFrame: visibleFrame)
        let size = tipPanel.size(for: text, maxWidth: maxWidth)
        let buttonFrame = panel.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = ToolRailTipLayout.frame(
            buttonFrame: buttonFrame,
            railFrame: panel.frame,
            tipSize: size,
            visibleFrame: visibleFrame,
            preferLeft: railIsLeftOfCat
        )
        tipPanel.present(
            text: text,
            at: frame,
            level: NSWindow.Level(rawValue: panel.level.rawValue + 1),
            maxWidth: maxWidth
        )
    }

    private func hideTip() {
        cancelPendingTip()
        tipPanel.orderOut(nil)
    }

    @objc private func buttonClicked(_ sender: ToolRailButton) {
        hideTip()
        guard let tool = registry.tools.first(where: { $0.id == sender.toolID }) else { return }
        tool.activate(from: .view(sender))
    }
}

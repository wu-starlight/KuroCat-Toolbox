import AppKit
import SwiftUI
import Combine

// Portions adapted from Maccy (https://github.com/p0deje/Maccy),
// Copyright (c) 2025 Alex Rodionov, MIT License. See THIRD_PARTY_NOTICES.md.
//
// Trimmed for KuroCat: the popup anchors beside the rail button or cursor, is
// a non-activating panel that never calls `NSApp.activate()`, and shares one
// monitor/store per canonical storage directory.

@available(macOS 14.0, *)
final class ClipboardFloatingPanel: NSPanel, NSWindowDelegate {
    private let onCloseRequested: () -> Void
    var minimumSizeProvider: (() -> NSSize)?
    var onResizeBegan: (() -> Void)?
    var onResizeEnded: ((NSSize) -> Void)?
    private var resizeTracker = ClipboardResizeTracker()

    init(contentRect: CGRect, onClose: @escaping () -> Void) {
        self.onCloseRequested = onClose
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .resizable, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        animationBehavior = .none
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.auxiliary, .stationary, .moveToActiveSpace, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        titlebarSeparatorStyle = .none
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        delegate = self
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let minimum = minimumSizeProvider?() else { return frameSize }
        return NSSize(
            width: max(minimum.width, frameSize.width),
            height: max(minimum.height, frameSize.height)
        )
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        if resizeTracker.willStartLiveResize() {
            onResizeBegan?()
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        if resizeTracker.didEndLiveResize() {
            onResizeEnded?(frame.size)
        }
    }

    /// Animates the panel without letting AppKit's live-resize delegate
    /// callbacks persist the animation target as the user's window size.
    func animateFrame(to target: CGRect, duration: TimeInterval) {
        resizeTracker.beginProgrammaticAnimation()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            self?.resizeTracker.endProgrammaticAnimation()
        }
    }

    override func resignKey() {
        super.resignKey()
        onCloseRequested()
    }
}

@available(macOS 14.0, *)
final class ClipboardRuntimeCoordinator {
    static let shared = ClipboardRuntimeCoordinator()

    struct Registration: Equatable {
        var toolID: String
        var order: Int
        var storageDir: URL
        var policy: ClipboardMonitorPolicy
        var isActive: Bool
    }

    private(set) var pausedStorageDirs: Set<URL> = []
    private var policies: [URL: ClipboardMonitorPolicy] = [:]
    private var stores: [URL: ClipboardStore] = [:]
    private var knownDirectories: Set<URL> = []
    private var lastRegistrations: [Registration] = []

    private init() {}

    /// Pure reconciliation used by tests and `sync`: per canonical storage
    /// directory, the lowest-`order` (then `toolID`) active tool owns the
    /// policy. A paused directory or one with no active tool yields `nil`
    /// (monitor stopped).
    static func reconcile(
        registrations: [Registration],
        pausedStorageDirs: Set<URL>
    ) -> [URL: ClipboardMonitorPolicy?] {
        let pausedPaths = Set(pausedStorageDirs.map { $0.standardizedFileURL.path })
        var grouped: [URL: [Registration]] = [:]
        for registration in registrations {
            let directory = registration.storageDir.standardizedFileURL
            grouped[directory, default: []].append(registration)
        }

        var result: [URL: ClipboardMonitorPolicy?] = [:]
        for (directory, registrations) in grouped {
            let active = registrations
                .filter(\.isActive)
                .sorted {
                    if $0.order != $1.order { return $0.order < $1.order }
                    return $0.toolID < $1.toolID
                }
            if active.isEmpty || pausedPaths.contains(directory.path) {
                result.updateValue(nil, forKey: directory)
            } else {
                result.updateValue(active[0].policy, forKey: directory)
            }
        }
        return result
    }

    func sync(tools: [ClipboardTool], toolsEnabled: Bool) {
        let registrations = tools.map { tool in
            Registration(
                toolID: tool.id,
                order: tool.order,
                storageDir: tool.options.storageDir.standardizedFileURL,
                policy: ClipboardMonitorPolicy(
                    maxItems: tool.effectiveMaxItems,
                    ignoredApps: tool.options.ignoredApps,
                    ignoreRegexps: tool.options.ignoreRegexps
                ),
                isActive: toolsEnabled
                    && tool.isEnabled
                    && !ToolPreferences.shared.isHidden(tool.id)
            )
        }

        lastRegistrations = registrations
        apply(Self.reconcile(
            registrations: registrations,
            pausedStorageDirs: pausedStorageDirs
        ))
    }

    private func apply(_ reconciled: [URL: ClipboardMonitorPolicy?]) {
        for (directory, policyOptional) in reconciled {
            let monitor = ClipboardMonitor.shared(for: directory)
            stores[directory] = ClipboardStore.shared(for: directory)
            if let policy = policyOptional {
                policies[directory] = policy
                monitor.policy = policy
                monitor.start()
            } else {
                policies.removeValue(forKey: directory)
                monitor.stop()
            }
            knownDirectories.insert(directory)
        }

        for directory in knownDirectories where reconciled[directory] == nil {
            ClipboardMonitor.shared(for: directory).stop()
            policies.removeValue(forKey: directory)
        }
        knownDirectories = Set(reconciled.keys)
    }

    func isPaused(storageDir: URL) -> Bool {
        pausedStorageDirs.contains(storageDir.standardizedFileURL)
    }

    func setPaused(_ paused: Bool, storageDir: URL) {
        let directory = storageDir.standardizedFileURL
        if paused {
            pausedStorageDirs.insert(directory)
        } else {
            pausedStorageDirs.remove(directory)
        }
        // Recompute from the last registrations so resuming still works after
        // a tools reload cleared the paused directory's policy.
        apply(Self.reconcile(
            registrations: lastRegistrations,
            pausedStorageDirs: pausedStorageDirs
        ))
    }

    func stopAllAndFlush() {
        for directory in knownDirectories {
            ClipboardMonitor.shared(for: directory).stop()
        }
        for store in stores.values {
            store.flush()
        }
        pausedStorageDirs.removeAll()
    }
}

@available(macOS 14.0, *)
final class ClipboardTool: NSObject, KuroTool, KuroToolType {
    static let typeID = "clipboard"

    let id: String
    let title: String
    let iconKey: String
    let order: Int
    let isEnabled: Bool
    let options: ClipboardOptions

    var onToast: ((String) -> Void)?
    var onOpenSettings: ((String) -> Void)?
    var onPauseStateChanged: (() -> Void)?

    private var panel: ClipboardFloatingPanel?
    private var model: ClipboardPopupViewModel?
    private var monitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()
    private var anchorScreenRect: CGRect?
    private var isClosing = false
    private var environmentHidden = false
    private var storeToastToken: UUID?

    var settingsFolderURL: URL? { options.storageDir }
    var openFolderMenuTitle: String {
        L("打开剪贴板文件夹", "Open Clipboard Folder", "Открыть папку буфера обмена")
    }
    var isOverlayOpen: Bool { panel != nil }

    var effectivePasteByDefault: Bool {
        ToolPreferences.shared.pasteByDefault(for: id, fallback: options.pasteByDefault)
    }

    var effectiveMaxItems: Int {
        min(500, max(20, ToolPreferences.shared.clipboardMaxItems(
            for: id,
            fallback: options.maxItems
        )))
    }

    var effectiveSearchMode: ClipboardSearchMode {
        let stored = ToolPreferences.shared.clipboardSearchMode(
            for: id,
            fallback: options.searchMode.rawValue
        )
        guard let mode = ClipboardSearchMode(rawValue: stored) else {
            return options.searchMode
        }
        return mode
    }

    var effectiveSortBy: ClipboardSortMode {
        let stored = ToolPreferences.shared.clipboardSortBy(
            for: id,
            fallback: options.sortBy.rawValue
        )
        return ClipboardSortMode(rawValue: stored) ?? options.sortBy
    }

    var effectivePinTo: ClipboardPinPosition {
        let stored = ToolPreferences.shared.clipboardPinTo(
            for: id,
            fallback: options.pinTo.rawValue
        )
        return ClipboardPinPosition(rawValue: stored) ?? options.pinTo
    }

    var effectiveSuppressClearAlert: Bool {
        ToolPreferences.shared.clipboardSuppressClearAlert(for: id, fallback: false)
    }

    func refreshClearAlertSuppression() {
        model?.suppressClearAlert = effectiveSuppressClearAlert
    }

    var isPaused: Bool {
        ClipboardRuntimeCoordinator.shared.isPaused(storageDir: options.storageDir)
    }

    private var store: ClipboardStore {
        ClipboardStore.shared(for: options.storageDir)
    }

    private var monitor: ClipboardMonitor {
        ClipboardMonitor.shared(for: options.storageDir)
    }

    init(config: ToolConfig) throws {
        options = try ClipboardOptions.parse(config)
        id = config.id
        title = config.title
        iconKey = config.iconKey
        order = config.order
        isEnabled = config.enabled
        super.init()
        storeToastToken = store.addToastHandler { [weak self] message in
            self?.onToast?(message)
        }
    }

    static func make(config: ToolConfig) throws -> any KuroTool {
        try ClipboardTool(config: config)
    }

    deinit {
        if let storeToastToken {
            store.removeToastHandler(storeToastToken)
        }
        removeMonitors()
        if panel != nil {
            panel?.orderOut(nil)
            ToolOverlayCoordinator.shared.endPresentation()
        }
    }

    // MARK: Activation

    func activate(from anchor: ToolAnchor) {
        if panel != nil {
            closePanel()
        } else {
            openPanel(from: anchor)
        }
    }

    private func openPanel(from anchor: ToolAnchor) {
        store.loadIfNeeded()

        let model = ClipboardPopupViewModel(
            store: store,
            options: options,
            pasteByDefault: effectivePasteByDefault,
            sortBy: effectiveSortBy,
            pinTo: effectivePinTo,
            suppressClearAlert: effectiveSuppressClearAlert
        )
        model.slideout.resetAutoOpenSuppression()
        model.onSuppressClearAlertChanged = { [weak self] value in
            guard let self else { return }
            ToolPreferences.shared.setClipboardSuppressClearAlert(value, for: self.id)
        }
        model.searchMode = effectiveSearchMode
        model.isPaused = isPaused
        model.slideout.width = ToolPreferences.shared.clipboardPreviewWidth
        model.onSelect = { [weak self] item, flags in
            self?.performSelection(item, flags: flags)
        }
        model.onRequestClose = { [weak self] in self?.closePanel() }
        model.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.onOpenSettings?(self.id)
        }
        model.onTogglePause = { [weak self] in self?.togglePaused() }

        let anchorRect = anchorScreenRect(anchor)
        let cursor: CGPoint? = {
            if case .screen(let point) = anchor { return point }
            return nil
        }()
        let screen = targetScreen(anchorRect: anchorRect, cursor: cursor)
        guard let visibleFrame = screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {
            return
        }

        let size = panelSize()
        let frame = ClipboardPanelLayout.frame(
            size: size,
            anchorRect: anchorRect,
            cursorPoint: cursor,
            visibleFrame: visibleFrame
        )

        let panel = ClipboardFloatingPanel(contentRect: frame) { [weak self] in
            self?.closePanel()
        }
        panel.contentView = NSHostingView(rootView: ClipboardContentView(
            model: model,
            onActivate: { [weak self] item in
                self?.performSelection(item, flags: NSEvent.modifierFlags)
            },
            onOpenSettings: { [weak self] in
                guard let self else { return }
                self.onOpenSettings?(self.id)
            },
            onTogglePause: { [weak self] in self?.togglePaused() }
        ))
        panel.setFrame(frame, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.minimumSizeProvider = { [weak self] in
            guard let self else {
                return NSSize(
                    width: ClipboardPanelLayout.minimumContentWidth,
                    height: ClipboardPanelLayout.minimumHeight
                )
            }
            return ClipboardPanelLayout.minimumWindowSize(
                previewOpen: self.model?.slideout.isOpen ?? false,
                previewWidth: ToolPreferences.shared.clipboardPreviewWidth
            )
        }
        panel.onResizeBegan = { [weak self] in
            self?.model?.slideout.cancelAutoOpen()
        }
        panel.onResizeEnded = { [weak self] size in
            guard let self else { return }
            let previewOpen = self.model?.slideout.isOpen ?? false
            let stored = ClipboardPanelLayout.storedWindowSize(
                from: size,
                previewOpen: previewOpen,
                previewWidth: ToolPreferences.shared.clipboardPreviewWidth
            )
            ToolPreferences.shared.setClipboardWindowSize(stored)
        }

        monitor.onToast = { [weak self] message in self?.onToast?(message) }
        self.model = model
        self.panel = panel
        self.anchorScreenRect = anchorRect

        // Keep the open popup in sync while copies keep arriving in the
        // background (the monitor writes to the same store).
        cancellables.removeAll()
        store.objectWillChange
            .sink { [weak model] _ in
                DispatchQueue.main.async { model?.refresh() }
            }
            .store(in: &cancellables)

        model.slideout.$isOpen
            .dropFirst()
            .sink { [weak self] open in
                if open { self?.model?.slideout.cancelAutoOpen() }
                self?.applySlideout(open: open)
            }
            .store(in: &cancellables)

        model.$selectedID
            .removeDuplicates()
            .sink { [weak model] id in
                guard let model, id != nil else { return }
                model.slideout.scheduleAutoOpen(delay: 1.0)
            }
            .store(in: &cancellables)

        model.$searchVersion
            .dropFirst()
            .sink { [weak self] _ in
                guard let self, let model = self.model else { return }
                self.adjustHeightForSearch(
                    visibleCount: model.visibleItemCount,
                    query: model.searchQuery
                )
            }
            .store(in: &cancellables)

        if model.selectedID != nil {
            model.slideout.scheduleAutoOpen(delay: 1.0)
        }

        ToolOverlayCoordinator.shared.beginPresentation()
        panel.orderFrontRegardless()
        panel.makeKey()
        installMonitors()
    }

    private func panelSize() -> CGSize {
        let stored = ToolPreferences.shared.clipboardWindowSize
        let rows = CGFloat(min(max(store.items.count, 1), 10))
        let height = min(stored.height, max(220, 118 + rows * 26))
        return CGSize(width: stored.width, height: height)
    }

    private func adjustHeightForSearch(visibleCount: Int, query: String) {
        guard let panel, !panel.inLiveResize else { return }
        let stored = ToolPreferences.shared.clipboardWindowSize
        let target: CGFloat
        if query.isEmpty {
            let rows = CGFloat(min(max(store.items.count, 1), 10))
            target = min(
                stored.height,
                max(
                    ClipboardPanelLayout.minimumHeight,
                    ClipboardPanelLayout.chromeHeight + rows * ClipboardPanelLayout.rowHeight
                )
            )
        } else {
            target = ClipboardPanelLayout.searchHeight(
                rowCount: visibleCount,
                storedHeight: stored.height
            )
        }
        guard abs(panel.frame.height - target) > 0.5 else { return }
        let newFrame = ClipboardPanelLayout.frameKeepingTop(panel.frame, newHeight: target)
        panel.animateFrame(to: newFrame, duration: 0.12)
    }

    /// Grows the whole panel by the preview width instead of shrinking the
    /// list; a left-side preview also moves the window leftwards.
    private func applySlideout(open: Bool) {
        guard let panel, let model else { return }
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? panel.frame
        let previewWidth = ToolPreferences.shared.clipboardPreviewWidth

        let baseFrame: CGRect
        if open {
            baseFrame = panel.frame
        } else {
            var restored = panel.frame
            restored.size.width = max(280, restored.width - model.slideout.width)
            if model.slideout.placement == .left {
                restored.origin.x += model.slideout.width
            }
            baseFrame = restored
        }

        model.slideout.width = previewWidth
        let placement = ClipboardSlideoutController.computePlacement(
            panelFrame: baseFrame,
            slideoutWidth: previewWidth,
            visibleFrame: visibleFrame
        )
        model.slideout.placement = placement

        let target = open
            ? ClipboardPanelLayout.slideoutFrame(
                baseFrame: baseFrame,
                previewWidth: previewWidth,
                placement: placement,
                visibleFrame: visibleFrame
            )
            : baseFrame

        panel.animateFrame(to: target, duration: 0.18)
    }

    // MARK: Selection

    private func performSelection(
        _ viewModel: ClipboardItemViewModel,
        flags: NSEvent.ModifierFlags
    ) {
        guard let item = store.items.first(where: { $0.id == viewModel.id }) else { return }
        let action = ClipboardItemAction.resolve(
            modifiers: flags,
            pasteByDefault: effectivePasteByDefault
        )
        guard action != .unknown else { return }

        let removeFormatting = action == .pasteWithoutFormatting || action == .copyWithoutFormatting
        closePanel()
        monitor.writeToPasteboard(item, store: store, removeFormatting: removeFormatting)

        if action == .paste || action == .pasteWithoutFormatting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                _ = self?.monitor.performAutoPasteIfTrusted()
            }
        }
    }

    // MARK: Environment / lifecycle

    func setEnvironmentHidden(_ hidden: Bool) {
        environmentHidden = hidden
        if hidden {
            closePanel()
        }
    }

    func flushAndClose() {
        closePanel()
        store.flush()
    }

    func clearUnpinnedHistory() {
        store.clearUnpinned()
        model?.refresh()
    }

    func togglePaused() {
        let paused = !isPaused
        ClipboardRuntimeCoordinator.shared.setPaused(paused, storageDir: options.storageDir)
        model?.isPaused = paused
        onPauseStateChanged?()
    }

    // MARK: Closing

    private func closePanel() {
        guard let panel else { return }
        guard !isClosing else { return }
        isClosing = true
        removeMonitors()
        cancellables.removeAll()

        model?.slideout.cancelAutoOpen()
        panel.delegate = nil
        panel.orderOut(nil)
        self.panel = nil
        self.model = nil
        anchorScreenRect = nil
        store.clearDecodedImageCaches()
        store.flush()
        ToolOverlayCoordinator.shared.endPresentation()
        isClosing = false
    }

    // MARK: Monitors

    private func installMonitors() {
        removeMonitors()

        let keyDown = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let model = self.model else { return event }
            // Never steal keys while a CJK IME candidate window is composing.
            if let client = NSApp.keyWindow?.firstResponder as? NSTextInputClient,
               client.hasMarkedText() {
                return event
            }
            let chord = ClipboardKeyChord.match(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags
            )
            let handled = model.handleKeyChord(chord, modifiers: event.modifierFlags)
            return ClipboardKeyInterception.consume(chord: chord, handled: handled) ? nil : event
        }
        if let keyDown { monitors.append(keyDown) }

        let flagsChanged = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.model?.modifierFlags = event.modifierFlags
                .intersection(.deviceIndependentFlagsMask)
            return event
        }
        if let flagsChanged { monitors.append(flagsChanged) }

        // Clicks inside our app outside the panel also dismiss it. The anchor
        // button is exempt so a second click can toggle the panel closed.
        let localClick = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, !self.isClosing, let panel = self.panel else { return event }
            if event.window === panel { return event }
            let point = NSEvent.mouseLocation
            if panel.frame.contains(point) { return event }
            if let anchor = self.anchorScreenRect, anchor.contains(point) { return event }
            self.closePanel()
            return event
        }
        if let localClick { monitors.append(localClick) }

        let globalClick = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.isClosing, self.panel?.isVisible == true else { return }
                let point = NSEvent.mouseLocation
                if let panel = self.panel, panel.frame.contains(point) { return }
                self.closePanel()
            }
        }
        if let globalClick { monitors.append(globalClick) }
    }

    private func removeMonitors() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
    }

    // MARK: Geometry

    private func anchorScreenRect(_ anchor: ToolAnchor) -> CGRect? {
        guard case .view(let view) = anchor, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    private func targetScreen(anchorRect: CGRect?, cursor: CGPoint?) -> NSScreen? {
        let point: CGPoint
        if let anchorRect {
            point = CGPoint(x: anchorRect.midX, y: anchorRect.midY)
        } else if let cursor {
            point = cursor
        } else {
            point = NSEvent.mouseLocation
        }
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }
}

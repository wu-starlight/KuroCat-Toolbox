import AppKit
import SwiftUI
import Combine

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.

/// The on-demand Sticky Notes tool. Nothing is on screen at rest: the deck is
/// summoned beside the rail button or the cursor and dismissed by outside
/// click, Esc, or a second activation. Pinned cards last only for this run.
@available(macOS 15.0, *)
final class StickyNotesTool: NSObject, KuroTool, KuroToolType {
    static let typeID = "stickyNotes"

    let id: String
    let title: String
    let iconKey: String
    let order: Int
    let isEnabled: Bool
    let options: StickyNotesOptions

    var onToast: ((String) -> Void)?

    private var store: StickyNotesStore?
    private var deckPanel: StickyNotesDeckPanel?
    private var deckModel: StickyNotesDeckModel?
    private var previewController = StickyPreviewPanelController()
    private var pendingShrinkWork: DispatchWorkItem?
    private var shrinkState = StickyDeckShrinkState()
    private var dismissAnimationWork: DispatchWorkItem?
    private var dismissFinishWork: DispatchWorkItem?
    private var previousApp: NSRunningApplication?
    private var anchorScreenRect: CGRect?
    private var monitors: [Any] = []
    private var resignObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var isClosing = false
    private var environmentHidden = false
    private var isPresentingModalPanel = false

    private var undoToast: StickyUndoToastController?
    private lazy var quickCapture = StickyQuickCaptureController.shared(for: options.storageDir)
    private lazy var libraryWindow = StickyNotesLibraryWindow.shared(for: options.storageDir)

    lazy var pinnedManager = PinnedNoteManager.shared(for: options.storageDir)

    var settingsFolderURL: URL? { options.storageDir }
    var openFolderMenuTitle: String {
        L("打开便签文件夹", "Open Notes Folder", "Открыть папку заметок")
    }
    var isOverlayOpen: Bool { deckPanel != nil }
    var pinnedCount: Int { pinnedManager.pinnedCount }
    var isLibraryVisible: Bool { libraryWindow.isVisible }
    var isQuickCaptureVisible: Bool { quickCapture.isVisible }

    init(config: ToolConfig) throws {
        let parsed = try StickyNotesOptions.parse(config)
        let preferences = ToolPreferences.shared
        let storedColor = preferences.defaultNoteColor(
            for: config.id,
            fallback: parsed.defaultColorKey
        )
        options = StickyNotesOptions(
            storageDir: parsed.storageDir,
            defaultColorKey: StickyNoteColor.index(forKey: storedColor) == nil
                ? parsed.defaultColorKey
                : storedColor.lowercased(),
            defaultColorIndex: StickyNoteColor.index(forKey: storedColor)
                ?? parsed.defaultColorIndex,
            maxVisibleTabs: parsed.maxVisibleTabs
        )
        id = config.id
        title = config.title
        iconKey = config.iconKey
        order = config.order
        isEnabled = config.enabled
        super.init()
    }

    static func make(config: ToolConfig) throws -> any KuroTool {
        try StickyNotesTool(config: config)
    }

    deinit {
        removeMonitors()
        pendingShrinkWork?.cancel()
        dismissAnimationWork?.cancel()
        dismissFinishWork?.cancel()
        previewController.hide()
        if deckPanel != nil {
            deckPanel?.orderOut(nil)
            ToolOverlayCoordinator.shared.endPresentation()
        }
    }

    // MARK: Activation

    func activate(from anchor: ToolAnchor) {
        if deckPanel != nil {
            closeDeck(restoreFocus: true)
        } else {
            openDeck(from: anchor)
        }
    }

    private func openDeck(from anchor: ToolAnchor) {
        let store = ensureStore()
        let openAction: StickyDeckOpenAction
        var freshNoteID: String?
        if store.activeNotes.isEmpty {
            let fresh = store.create(defaultColorIndex: options.defaultColorIndex)
            store.selectedNoteID = fresh.id
            freshNoteID = fresh.id
            openAction = StickyDeckExpansionPolicy.openAction(activeCount: 0)
        } else {
            if let selected = store.selectedNoteID,
               store.activeNotes.contains(where: { $0.id == selected }) {
                // keep selection
            } else {
                store.selectedNoteID = store.activeNotes.first?.id
            }
            openAction = StickyDeckExpansionPolicy.openAction(
                activeCount: store.activeNotes.count
            )
        }
        var initialExpandedID = StickyDeckExpansionPolicy.initialExpandedID(
            action: openAction,
            freshNoteID: freshNoteID
        )
        if initialExpandedID == nil,
           StickyDeckExpansionPolicy.shouldExpandOnlyBlankNote(store.activeNotes) {
            initialExpandedID = store.activeNotes.first?.id
        }

        let slice = StickyNoteDeckPagination.accordionSlice(
            notes: store.activeNotes,
            expandedID: initialExpandedID,
            maxVisibleTabs: options.maxVisibleTabs
        )
        let expandedIndex = initialExpandedID.flatMap { id in
            slice.visibleNotes.firstIndex(where: { $0.id == id })
        }
        let size = StickyNotesDeckLayout.panelSize(
            visibleCount: slice.visibleNotes.count,
            expandedIndex: expandedIndex
        )
        let anchorRect = anchorScreenRect(anchor)
        let cursor: CGPoint? = {
            if case .screen(let point) = anchor { return point }
            return nil
        }()
        let screen = targetScreen(anchorRect: anchorRect, cursor: cursor)
        guard let visibleFrame = screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {
            return
        }
        let frame = StickyNotesDeckLayout.frame(
            size: size,
            anchorRect: anchorRect,
            cursorPoint: cursor,
            visibleFrame: visibleFrame
        )

        let model = StickyNotesDeckModel(
            maxVisibleTabs: options.maxVisibleTabs,
            initialExpandedID: initialExpandedID
        )
        let panel = StickyNotesDeckPanel(contentRect: frame)
        panel.contentView = NSHostingView(rootView: StickyNotesDeckView(
            store: store,
            model: model,
            onPinToggle: { [weak self] noteID in self?.togglePin(noteID: noteID) },
            onNewNote: { [weak self] in self?.newDeckNote() },
            onDeleteNote: { [weak self] noteID in self?.deleteNote(noteID: noteID) },
            onClose: { [weak self] in self?.closeDeck(restoreFocus: true) },
            onArchive: { [weak self] noteID in self?.archiveNote(noteID: noteID) },
            onOpenLibrary: { [weak self] in self?.openLibrary(mode: .all) },
            defaultColorIndex: options.defaultColorIndex,
            onModalPanelVisibilityChanged: { [weak self] visible in
                self?.setModalPanelVisible(visible)
            },
            onSelectRow: { [weak self] noteID in self?.selectRow(noteID) },
            onCollapse: { [weak self] in self?.collapseExpandedRow() },
            onHoverRow: { [weak self] payload in self?.handleHoverRow(payload) }
        ))
        panel.setFrame(frame, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()

        previousApp = frontmostOtherApp()
        anchorScreenRect = anchorRect
        activateApplication()
        ToolOverlayCoordinator.shared.beginPresentation()
        deckPanel = panel
        deckModel = model
        panel.makeKeyAndOrderFront(nil)
        installMonitors()
        observeStore(store)
    }

    // MARK: Deck actions

    private func newDeckNote() {
        let store = ensureStore()
        let fresh = store.create(defaultColorIndex: options.defaultColorIndex)
        store.selectedNoteID = fresh.id
        selectRow(fresh.id)
    }

    private func selectRow(_ noteID: String) {
        guard let store, let model = deckModel else { return }
        previewController.hide()
        cancelPendingShrink()
        store.selectedNoteID = noteID

        // Expand the window before SwiftUI animates so the card is never
        // clipped and the top edge stays fixed.
        resizePanelImmediately(expandedID: noteID)

        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            model.expandedNoteID = noteID
        }
    }

    private func collapseExpandedRow() {
        guard let model = deckModel else { return }
        previewController.hide()
        model.isFinding = false
        cancelPendingShrink()

        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            model.expandedNoteID = nil
        }

        // Shrink only after the collapse animation. Re-opening another row
        // cancels this work so the panel never clips a 360pt card.
        shrinkState.schedule()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shrinkState.complete() else { return }
            guard let model = self.deckModel, model.expandedNoteID == nil else { return }
            self.resizePanelImmediately(expandedID: nil)
        }
        pendingShrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
    }

    private func cancelPendingShrink() {
        pendingShrinkWork?.cancel()
        pendingShrinkWork = nil
        shrinkState.cancel()
    }

    private func resizePanelImmediately(expandedID: String?) {
        guard let panel = deckPanel, let store, let model = deckModel else { return }
        let slice = StickyNoteDeckPagination.accordionSlice(
            notes: store.activeNotes,
            expandedID: expandedID,
            maxVisibleTabs: model.maxVisibleTabs
        )
        let expandedIndex = expandedID.flatMap { id in
            slice.visibleNotes.firstIndex(where: { $0.id == id })
        }
        let size = StickyNotesDeckLayout.panelSize(
            visibleCount: slice.visibleNotes.count,
            expandedIndex: expandedIndex
        )
        guard panel.frame.size != size else { return }
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? panel.frame
        panel.setFrame(
            StickyNotesDeckLayout.anchoredResizeFrame(
                currentFrame: panel.frame,
                newSize: size,
                visibleFrame: visibleFrame
            ),
            display: true
        )
    }

    private func deleteNote(noteID: String) {
        let store = ensureStore()
        let wasExpanded = deckModel?.expandedNoteID == noteID
        previewController.hide()
        pinnedManager.dismiss(noteID)
        store.softDelete(
            id: noteID,
            ensureNonEmptyDeck: true,
            defaultColorIndex: options.defaultColorIndex
        )
        let placeholderID = store.pendingUndo?.placeholderID
        if wasExpanded || placeholderID != nil {
            let nextID = StickyDeckExpansionPolicy.expandedIDAfterRemoval(
                removedExpandedID: noteID,
                nextActiveNotes: store.activeNotes,
                placeholderID: placeholderID
            )
            applyExpandedID(nextID)
        }
        resizeDeckIfNeeded()
    }

    private func archiveNote(noteID: String) {
        let store = ensureStore()
        let wasExpanded = deckModel?.expandedNoteID == noteID
        previewController.hide()
        pinnedManager.dismiss(noteID)
        store.setArchived(true, id: noteID)
        var placeholderID: String?
        if store.activeNotes.isEmpty {
            let fresh = store.create(defaultColorIndex: options.defaultColorIndex)
            store.selectedNoteID = fresh.id
            placeholderID = fresh.id
        }
        if wasExpanded {
            let nextID = StickyDeckExpansionPolicy.expandedIDAfterRemoval(
                removedExpandedID: noteID,
                nextActiveNotes: store.activeNotes,
                placeholderID: placeholderID
            )
            applyExpandedID(nextID)
        }
        resizeDeckIfNeeded()
    }

    private func applyExpandedID(_ noteID: String?) {
        guard let model = deckModel else { return }
        let decision = StickyDeckExpansionPolicy.resizeDecision(
            from: model.expandedNoteID,
            to: noteID
        )
        if decision.shouldScheduleShrink {
            collapseExpandedRow()
        } else if decision.shouldResizeImmediately, let noteID {
            selectRow(noteID)
        } else if !decision.shouldResizeImmediately {
            model.expandedNoteID = noteID
        }
    }

    private func handleHoverRow(
        _ payload: (note: StickyNote, rowIndex: Int, visibleCount: Int, expandedIndex: Int?)?
    ) {
        guard let payload, let panel = deckPanel else {
            previewController.hide()
            return
        }
        let rowScreenFrame = StickyNotesDeckLayout.rowScreenFrame(
            rowIndex: payload.rowIndex,
            visibleCount: payload.visibleCount,
            expandedIndex: payload.expandedIndex,
            panelFrame: panel.frame
        )
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? panel.frame
        previewController.show(
            note: payload.note,
            rowScreenFrame: rowScreenFrame,
            visibleFrame: visibleFrame,
            relativeTo: panel
        )
    }

    // MARK: Quick Capture / Library

    func toggleQuickCapture() {
        guard !environmentHidden else { return }
        let store = ensureStore()
        quickCapture.toggle(
            store: store,
            defaultColorIndex: options.defaultColorIndex
        ) { [weak self] in
            self?.closeDeck(restoreFocus: false, animated: false)
        }
    }

    func openLibrary(mode: StickyLibraryMode = .all) {
        let store = ensureStore()
        closeDeck(restoreFocus: false, animated: false)
        libraryWindow.show(
            mode: mode,
            store: store,
            defaultColorIndex: options.defaultColorIndex
        )
    }

    private func setModalPanelVisible(_ visible: Bool) {
        guard isPresentingModalPanel != visible else { return }
        isPresentingModalPanel = visible
        if visible {
            previewController.hide()
            removeMonitors()
            deckPanel?.level = .normal
        } else if let panel = deckPanel {
            panel.level = .popUpMenu
            installMonitors()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func togglePin(noteID: String) {
        let store = ensureStore()
        if pinnedManager.hasPanel(noteID) {
            pinnedManager.dismiss(noteID)
            return
        }
        guard pinnedManager.pinnedCount < PinnedNoteManager.maximumPanels else {
            onToast?(L(
                "最多同时钉住 8 张便签",
                "At most 8 notes can be pinned at once",
                "Одновременно можно закрепить не более 8 заметок"
            ))
            return
        }
        guard let note = store.note(id: noteID), !note.archived else { return }

        let size = CGSize(
            width: note.pinnedWidth ?? 340,
            height: note.pinnedHeight ?? 300
        )
        let preferred: CGPoint? = {
            guard let x = note.pinnedX, let y = note.pinnedY else { return nil }
            return CGPoint(x: x, y: y)
        }()
        let deckFrame = deckPanel?.frame ?? CGRect(
            x: (NSScreen.main?.visibleFrame.midX ?? 0) - size.width / 2,
            y: (NSScreen.main?.visibleFrame.midY ?? 0) - size.height / 2,
            width: size.width,
            height: size.height
        )
        let visibleFrame = deckPanel?.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = StickyNotesDeckLayout.pinnedOrigin(
            preferred: preferred,
            size: size,
            fallbackDeckFrame: deckFrame,
            existingFrames: pinnedManager.visibleFrames,
            visibleFrame: visibleFrame
        )

        // Peel the card off: the deck must be gone before the .floating panel
        // appears, or the panel would be born underneath the .popUpMenu deck.
        closeDeck(restoreFocus: false, keepingNoteID: noteID, animated: false)
        presentPinned(noteID: noteID, store: store, origin: origin, size: size)
    }

    private func presentPinned(
        noteID: String,
        store: StickyNotesStore,
        origin: CGPoint,
        size: CGSize
    ) {
        pinnedManager.defaultColorIndex = options.defaultColorIndex
        pinnedManager.present(noteID: noteID, store: store, origin: origin, size: size)
        // Pinning from a deck opened during OBS/fullscreen must not surface a
        // panel into a capture or a hidden desktop.
        if environmentHidden { pinnedManager.hideAll() }
    }

    // MARK: Environment

    /// OBS capture, fullscreen auto-hide, screen sleep or tools disabled.
    func setEnvironmentHidden(_ hidden: Bool) {
        environmentHidden = hidden
        undoToast?.setEnvironmentHidden(hidden)
        quickCapture.setEnvironmentHidden(hidden)
        if hidden {
            closeDeck(restoreFocus: false, animated: false)
            pinnedManager.hideAll()
        } else {
            pinnedManager.showAll()
        }
    }

    func unpinAll() {
        pinnedManager.unpinAll()
    }

    func flushAndCloseAll() {
        closeDeck(restoreFocus: false, animated: false)
        quickCapture.dismiss()
        store?.commitPendingDelete()
        pinnedManager.flushStore()
        pinnedManager.unpinAll()
        store?.flushAll()
    }

    // MARK: Closing

    private func closeDeck(
        restoreFocus: Bool,
        keepingNoteID: String? = nil,
        animated: Bool = true
    ) {
        previewController.hide()
        cancelPendingShrink()
        guard deckPanel != nil else {
            if restoreFocus { previousApp = nil }
            return
        }
        if isClosing {
            if !animated {
                finishClosing(restoreFocus: restoreFocus, keepingNoteID: keepingNoteID)
            }
            return
        }
        isClosing = true
        removeMonitors()
        cancellables.removeAll()
        deckModel?.showOverflow = false
        deckModel?.isFinding = false
        // The fading window must not swallow clicks while it animates out.
        deckPanel?.ignoresMouseEvents = true

        guard animated,
              let model = deckModel,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishClosing(restoreFocus: restoreFocus, keepingNoteID: keepingNoteID)
            return
        }

        let visibleCount = StickyNoteDeckPagination.accordionSlice(
            notes: store?.activeNotes ?? [],
            expandedID: model.expandedNoteID,
            maxVisibleTabs: model.maxVisibleTabs
        ).visibleNotes.count
        let wasExpanded = model.expandedNoteID != nil

        // An open card shrinks back into its row first; the reverse cascade
        // starts only after that collapse settles.
        if wasExpanded {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.9)) {
                model.expandedNoteID = nil
            }
        }

        let startExit = DispatchWorkItem { [weak self] in
            guard let self, let model = self.deckModel else { return }
            model.isDismissing = true
            let finish = DispatchWorkItem { [weak self] in
                self?.finishClosing(
                    restoreFocus: restoreFocus,
                    keepingNoteID: keepingNoteID
                )
            }
            self.dismissFinishWork = finish
            let cascade = StickyDeckDismissal.finishDelay(
                wasExpanded: false,
                visibleCount: visibleCount
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + cascade, execute: finish)
        }
        dismissAnimationWork = startExit
        let startDelay = StickyDeckDismissal.startDelay(wasExpanded: wasExpanded)
        DispatchQueue.main.asyncAfter(deadline: .now() + startDelay, execute: startExit)
    }

    private func finishClosing(restoreFocus: Bool, keepingNoteID: String?) {
        dismissAnimationWork?.cancel()
        dismissAnimationWork = nil
        dismissFinishWork?.cancel()
        dismissFinishWork = nil
        guard let panel = deckPanel else {
            isClosing = false
            if restoreFocus { previousApp = nil }
            return
        }

        let store = self.store
        deckModel?.isFinding = false
        store?.flushAll()
        if let selected = store?.selectedNoteID, selected != keepingNoteID {
            store?.cleanupUnusedBlankNote(id: selected)
        }

        panel.orderOut(nil)
        deckPanel = nil
        deckModel = nil
        anchorScreenRect = nil
        ToolOverlayCoordinator.shared.endPresentation()
        isClosing = false

        if restoreFocus, !pinnedManager.hasKeyPanel {
            restoreFrontmost(previousApp)
        }
        previousApp = nil
    }

    // MARK: Store

    private func ensureStore() -> StickyNotesStore {
        if let store {
            store.loadIfNeeded()
            return store
        }
        let created = StickyNotesStore.shared(for: options.storageDir)
        created.onToast = { [weak self] message in self?.onToast?(message) }
        created.loadIfNeeded()
        let toast = StickyUndoToastController.shared(for: options.storageDir)
        toast.attach(to: created)
        undoToast = toast
        store = created
        return created
    }

    private func observeStore(_ store: StickyNotesStore) {
        cancellables.removeAll()
        store.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeDeckIfNeeded() }
            }
            .store(in: &cancellables)
    }

    private func resizeDeckIfNeeded() {
        guard let panel = deckPanel, let store, let model = deckModel else { return }
        if isClosing { return }
        // Undo/delete/archive can remove the expanded note. Keep the deck
        // anchored to a live note instead of leaving a dangling id behind.
        if let current = model.expandedNoteID {
            let reconciled = StickyDeckExpansionPolicy.reconciledExpandedID(
                current: current,
                activeNotes: store.activeNotes,
                selectedID: store.selectedNoteID
            )
            if reconciled != current {
                if let reconciled {
                    selectRow(reconciled)
                } else {
                    collapseExpandedRow()
                }
                return
            }
        }
        // A collapse transition owns the frame for its 0.34s shrink delay.
        if shrinkState.shouldDeferResize(expandedID: model.expandedNoteID) { return }
        let slice = StickyNoteDeckPagination.accordionSlice(
            notes: store.activeNotes,
            expandedID: model.expandedNoteID,
            maxVisibleTabs: model.maxVisibleTabs
        )
        let expandedIndex = model.expandedNoteID.flatMap { id in
            slice.visibleNotes.firstIndex(where: { $0.id == id })
        }
        let size = StickyNotesDeckLayout.panelSize(
            visibleCount: slice.visibleNotes.count,
            expandedIndex: expandedIndex
        )
        guard panel.frame.size != size else { return }
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? panel.frame
        panel.setFrame(
            StickyNotesDeckLayout.anchoredResizeFrame(
                currentFrame: panel.frame,
                newSize: size,
                visibleFrame: visibleFrame
            ),
            display: true
        )
    }

    // MARK: Monitors

    private func installMonitors() {
        removeMonitors()

        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Scope keys strictly to the deck: the library, Quick Capture and
            // pinned panels own their own Esc handling.
            guard let self, let eventWindow = event.window,
                  eventWindow === self.deckPanel else { return event }
            if event.keyCode == 53 {
                if let textView = eventWindow.firstResponder as? NSTextView,
                   textView.hasMarkedText() {
                    return event
                }
                if self.deckModel?.isFinding == true {
                    self.deckModel?.isFinding = false
                    return nil
                }
                self.closeDeck(restoreFocus: true)
                return nil
            }
            // ⌘N from the collapsed list creates and expands a fresh note.
            // An expanded card's text view owns its own ⌘N shortcut.
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command,
               event.charactersIgnoringModifiers?.lowercased() == "n",
               self.deckModel?.expandedNoteID == nil {
                self.newDeckNote()
                return nil
            }
            return event
        }
        if let keys { monitors.append(keys) }

        // Clicks inside our own app also count as "outside the deck" (cat
        // body, another tool button, settings). The anchor button itself is
        // exempt so its own action can toggle the deck closed.
        let localClick = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, !self.isClosing, let deck = self.deckPanel else { return event }
            if event.window === deck { return event }
            if deck.childWindows?.contains(where: { $0 === event.window }) == true {
                return event
            }
            if self.isPresentingModalPanel { return event }
            if self.undoToast?.contains(window: event.window) == true { return event }
            let point = NSEvent.mouseLocation
            if deck.frame.contains(point) { return event }
            if let anchor = self.anchorScreenRect, anchor.contains(point) { return event }
            if let toastFrame = self.undoToast?.visibleFrame, toastFrame.contains(point) {
                return event
            }
            if self.pinnedManager.visibleFrames.contains(where: { $0.contains(point) }) {
                return event
            }
            self.closeDeck(restoreFocus: false)
            return event
        }
        if let localClick { monitors.append(localClick) }

        let outside = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self,
                      !self.isClosing,
                      self.deckPanel?.isVisible == true else { return }
                if self.isPresentingModalPanel { return }
                let point = NSEvent.mouseLocation
                if let toastFrame = self.undoToast?.visibleFrame, toastFrame.contains(point) {
                    return
                }
                if self.pinnedManager.visibleFrames.contains(where: { $0.contains(point) }) {
                    return
                }
                // Closing by clicking outside returns focus to the app that was
                // frontmost when the deck opened, as the product spec requires.
                self.closeDeck(restoreFocus: true)
            }
        }
        if let outside { monitors.append(outside) }

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.deckPanel?.isVisible == true, !self.isClosing else { return }
            self.closeDeck(restoreFocus: false)
        }
    }

    private func removeMonitors() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
    }

    // MARK: Geometry / app focus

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

    private func frontmostOtherApp() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
        return app
    }

    private func activateApplication() {
        NSApp.activate()
    }

    private func restoreFrontmost(_ app: NSRunningApplication?) {
        guard let app, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        app.activate()
    }
}

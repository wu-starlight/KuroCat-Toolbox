import AppKit
import SwiftUI
import Combine

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// UndoToast, QuickCapture and LibraryWindow were reworked for KuroCat's
// accessory app: no Dock activation, no SQLite/iCloud, and all strings localized.

// MARK: - Quick Capture logic

@available(macOS 15.0, *)
enum StickyQuickCaptureLogic {
    /// Append to an active note, or create a new one. Blank text is discarded;
    /// an archived or missing target falls back to a fresh active note.
    @discardableResult
    static func apply(
        text: String,
        intoTargetID: String?,
        store: StickyNotesStore,
        defaultColorIndex: Int
    ) -> StickyNote? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let targetID = intoTargetID,
           let note = store.note(id: targetID),
           !note.archived {
            let body = note.body.isEmpty ? trimmed : note.body + "\n" + trimmed
            store.updateBody(id: targetID, body: body)
            return store.note(id: targetID)
        }

        let before = store.notes.count
        let created = store.create(defaultColorIndex: defaultColorIndex)
        guard store.notes.count > before else { return nil }
        store.updateBody(id: created.id, body: trimmed)
        return store.note(id: created.id)
    }
}

// MARK: - Overlay levels

enum StickyOverlayLevels {
    /// Keeps a pinned card above a library window it was just created from.
    static func pinnedAbove(_ level: NSWindow.Level) -> NSWindow.Level {
        NSWindow.Level(rawValue: level.rawValue + 1)
    }
}

@available(macOS 15.0, *)
private func stickyOverlayLevel() -> NSWindow.Level {
    // Above the sticky deck (.popUpMenu = 101) and the fullscreen cat (102).
    NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2)
}

// MARK: - Undo toast

@available(macOS 15.0, *)
final class StickyUndoToastController {
    private static var cache: [String: StickyUndoToastController] = [:]

    static func shared(for storageDir: URL) -> StickyUndoToastController {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let controller = StickyUndoToastController(storageDir: storageDir)
        cache[key] = controller
        return controller
    }

    let storageDir: URL
    private weak var store: StickyNotesStore?
    private var sink: AnyCancellable?
    private var panel: NSPanel?
    private var environmentHidden = false

    private init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
    }

    func attach(to store: StickyNotesStore) {
        self.store = store
        guard sink == nil else {
            if let pending = store.pendingUndo, !environmentHidden { show(pending) }
            return
        }
        sink = store.$pendingUndo
            .receive(on: RunLoop.main)
            .sink { [weak self] pending in
                guard let self else { return }
                if let pending, !self.environmentHidden {
                    self.show(pending)
                } else {
                    self.hide()
                }
            }
        if let pending = store.pendingUndo, !environmentHidden { show(pending) }
    }

    var visibleFrame: CGRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    func contains(window: NSWindow?) -> Bool {
        guard let window, let panel else { return false }
        return window === panel
    }

    func setEnvironmentHidden(_ hidden: Bool) {
        environmentHidden = hidden
        if hidden { hide() }
    }

    private func show(_ pending: StickyNotesStore.PendingDelete) {
        hide()
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 268, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = stickyOverlayLevel()
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle
        ]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: StickyUndoToastView(
            pending: pending,
            onUndo: { [weak self] in self?.store?.undoDelete() }
        ))

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.midX - 134, y: visible.minY + 34))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

@available(macOS 15.0, *)
private struct StickyUndoToastView: View {
    let pending: StickyNotesStore.PendingDelete
    let onUndo: () -> Void

    @State private var remaining: Double = 10
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: max(0, remaining / 10))
                    .stroke(
                        pending.note.palette.dash,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 1) {
                Text(L("便签已删除", "Note deleted", "Заметка удалена"))
                    .font(.system(size: 12, weight: .medium))
                Text(pending.note.displayTitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(L("撤销", "Undo", "Отменить"), action: onUndo)
                .buttonStyle(.borderless)
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 14)
        .frame(width: 268, height: 44)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
        )
        .onReceive(tick) { _ in
            remaining = max(0, pending.deadline.timeIntervalSinceNow)
        }
    }
}

// MARK: - Quick capture

@available(macOS 15.0, *)
final class StickyQuickCaptureController: NSObject, NSWindowDelegate {
    private static var cache: [String: StickyQuickCaptureController] = [:]

    static func shared(for storageDir: URL) -> StickyQuickCaptureController {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let controller = StickyQuickCaptureController(storageDir: storageDir)
        cache[key] = controller
        return controller
    }

    let storageDir: URL
    private var panel: NSPanel?
    private var shownAt = Date.distantPast
    private var environmentHidden = false

    private init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
        super.init()
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle(
        store: StickyNotesStore,
        defaultColorIndex: Int,
        onBeforeShow: @escaping () -> Void
    ) {
        guard !environmentHidden else { return }
        // Carbon repeats a held combo; anything inside the repeat window is
        // the same press, not a toggle.
        guard Date().timeIntervalSince(shownAt) > 0.35 else { return }
        shownAt = Date()
        if panel != nil {
            dismiss()
        } else {
            onBeforeShow()
            show(store: store, defaultColorIndex: defaultColorIndex)
        }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }

    func setEnvironmentHidden(_ hidden: Bool) {
        environmentHidden = hidden
        if hidden { dismiss() }
    }

    private func show(store: StickyNotesStore, defaultColorIndex: Int) {
        let panel = StickyCapturePanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 150),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = stickyOverlayLevel()
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: StickyCaptureView(
            store: store,
            defaultColorIndex: defaultColorIndex,
            onSave: { [weak self] text, target in
                StickyQuickCaptureLogic.apply(
                    text: text,
                    intoTargetID: target,
                    store: store,
                    defaultColorIndex: defaultColorIndex
                )
                self?.dismiss()
            },
            onCancel: { [weak self] in self?.dismiss() }
        ))

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - 230,
                y: visible.minY + visible.height * 0.58
            ))
        }
        self.panel = panel
        shownAt = Date()
        // Deliberately no NSApp.activate(): a non-activating panel can take key
        // input while the app in front stays active, avoiding focus-ring flashes.
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if Date().timeIntervalSince(shownAt) < 0.35 {
            panel?.makeKeyAndOrderFront(nil)
        } else {
            dismiss()
        }
    }
}

private final class StickyCapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@available(macOS 15.0, *)
private struct StickyCaptureView: View {
    @ObservedObject var store: StickyNotesStore
    @ObservedObject private var prefs = StickyNotesDisplayPrefs.shared
    let defaultColorIndex: Int
    let onSave: (String, String?) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @State private var targetID: String?
    @FocusState private var focused: Bool

    private var targets: [StickyNote] { Array(store.activeNotes.prefix(8)) }

    private var palette: StickyNoteColor {
        if let targetID, let note = store.note(id: targetID), !note.archived {
            return note.palette
        }
        return StickyNoteColor.at(defaultColorIndex)
    }

    private func hasMarkedText() -> Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Circle().fill(palette.dash).frame(width: 8, height: 8)
                Text(targetID.flatMap { store.note(id: $0)?.displayTitle }
                     ?? L("极速速记", "Quick Capture", "Быстрая заметка"))
                    .font(StickyNotesInk.bodyFont(11, fontName: prefs.fontName).weight(.semibold))
                    .foregroundStyle(palette.ink.opacity(0.55))
                    .lineLimit(1)
                Spacer(minLength: 10)
                HStack(spacing: 6) {
                    dot(nil)
                    ForEach(targets) { note in dot(note.id) }
                }
            }

            TextEditor(text: $text)
                .font(StickyNotesInk.bodyFont(prefs.fontSize, fontName: prefs.fontName))
                .foregroundStyle(palette.ink)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(height: 72)
                .onKeyPress(.return, phases: .down) { press in
                    guard !press.modifiers.contains(.shift) else { return .ignored }
                    // Never steal Return while a CJK IME is composing.
                    guard !hasMarkedText() else { return .ignored }
                    onSave(text, targetID)
                    return .handled
                }
                .onKeyPress(.escape) {
                    guard !hasMarkedText() else { return .ignored }
                    onCancel()
                    return .handled
                }
                .onKeyPress(phases: .down) { press in
                    guard press.modifiers.contains(.command),
                          let digit = press.characters.first?.wholeNumberValue,
                          (1...targets.count + 1).contains(digit) else { return .ignored }
                    targetID = digit == 1 ? nil : targets[digit - 2].id
                    return .handled
                }

            Text(L("输入后按 ↩ 保存，⇧↩ 换行，⌘1 新建，⌘2–9 追加到便签",
                   "Press ↩ to save, ⇧↩ for a new line, ⌘1 new, ⌘2–9 append",
                   "↩ — сохранить, ⇧↩ — новая строка, ⌘1 — новая, ⌘2–9 — добавить"))
                .font(StickyNotesInk.bodyFont(10, fontName: prefs.fontName))
                .foregroundStyle(palette.ink.opacity(0.4))
        }
        .padding(14)
        .frame(width: 460, height: 150)
        .animation(.easeInOut(duration: 0.15), value: targetID)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.paper)
                .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.ink.opacity(0.14), lineWidth: 1)
        )
        .onAppear { focused = true }
    }

    private func dot(_ id: String?) -> some View {
        let selected = targetID == id
        let colour = id.flatMap { store.note(id: $0)?.palette.dash }
        return Button {
            targetID = id
        } label: {
            ZStack {
                if let colour {
                    Circle().fill(colour)
                } else {
                    Circle().strokeBorder(palette.ink.opacity(0.45), lineWidth: 1.2)
                    Image(systemName: "plus")
                        .font(.system(size: 5.5, weight: .bold))
                        .foregroundStyle(palette.ink.opacity(0.6))
                }
            }
            .frame(width: 10, height: 10)
            .overlay(
                Circle()
                    .strokeBorder(palette.ink.opacity(selected ? 0.75 : 0), lineWidth: 1.3)
                    .padding(-3)
            )
            .scaleEffect(selected ? 1.15 : 1)
            .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .help(id.flatMap { store.note(id: $0)?.displayTitle }
              ?? L("未命名便签", "Untitled Note", "Заметка без названия"))
    }
}

// MARK: - Library window

@available(macOS 15.0, *)
enum StickyLibraryMode: String, CaseIterable, Identifiable {
    case all
    case archive

    var id: Self { self }

    var title: String {
        switch self {
        case .all: return L("全部便签", "All Notes", "Все заметки")
        case .archive: return L("已归档", "Archive", "Архив")
        }
    }
}

@available(macOS 15.0, *)
final class StickyNotesLibraryWindow: NSObject, NSWindowDelegate {
    /// Injected by `AppDelegate` so the window matches the Settings window
    /// without coupling the tool tests to `CatSettings`.
    static var windowLevelProvider: (() -> NSWindow.Level)?

    private static var cache: [String: StickyNotesLibraryWindow] = [:]

    static func shared(for storageDir: URL) -> StickyNotesLibraryWindow {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let window = StickyNotesLibraryWindow(storageDir: storageDir)
        cache[key] = window
        return window
    }

    private var window: NSWindow?
    let storageDir: URL

    private init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
        super.init()
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(mode: StickyLibraryMode, store: StickyNotesStore, defaultColorIndex: Int) {
        let window: NSWindow
        if let existing = self.window {
            window = existing
        } else {
            let created = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
                styleMask: [
                    .titled, .closable, .miniaturizable, .resizable, .fullSizeContentView
                ],
                backing: .buffered,
                defer: false
            )
            created.title = L("便签", "Sticky Notes", "Заметки")
            created.titlebarAppearsTransparent = true
            created.isReleasedWhenClosed = false
            created.minSize = NSSize(width: 640, height: 400)
            created.delegate = self
            created.center()
            self.window = created
            window = created
        }
        window.level = Self.windowLevelProvider?() ?? .floating
        window.contentView = NSHostingView(rootView: StickyLibraryView(
            store: store,
            mode: mode,
            defaultColorIndex: defaultColorIndex
        ))
        // NEVER call NSApp.setActivationPolicy(.regular): no Dock icon.
        window.makeKeyAndOrderFront(nil)
    }
}

@available(macOS 15.0, *)
private struct StickyLibraryView: View {
    @ObservedObject var store: StickyNotesStore
    let defaultColorIndex: Int

    @State private var mode: StickyLibraryMode
    @State private var query = ""
    @State private var selection: String?
    @State private var isFinding = false

    init(store: StickyNotesStore, mode: StickyLibraryMode, defaultColorIndex: Int) {
        self.store = store
        self.defaultColorIndex = defaultColorIndex
        _mode = State(initialValue: mode)
    }

    private var source: [StickyNote] {
        mode == .all ? store.activeNotes : store.archivedNotes
    }

    private var filtered: [StickyNote] {
        StickyNoteSearch.filter(source, query: query)
    }

    private var selected: StickyNote? {
        guard let selection else { return nil }
        return filtered.first { $0.id == selection }
    }

    private var filteredIDs: [String] { filtered.map(\.id) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 280)
                .background(.regularMaterial)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, minHeight: 400)
        .onChange(of: mode) { _, _ in selectFirstIfNeeded() }
        .onChange(of: query) { _, _ in selectFirstIfNeeded() }
        .onChange(of: filteredIDs) { oldIDs, ids in
            if let selection, ids.contains(selection) { return }
            // Archiving or filtering the current note advances to the next row
            // rather than jumping back to the top of the list.
            let oldIndex = selection.flatMap { oldIDs.firstIndex(of: $0) }
            if let oldIndex, oldIndex < ids.count {
                self.selection = ids[oldIndex]
            } else {
                self.selection = ids.last
            }
        }
        .onAppear { selectFirstIfNeeded() }
    }

    private func selectFirstIfNeeded() {
        if let selection, filteredIDs.contains(selection) { return }
        selection = filtered.first?.id
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                ForEach(StickyLibraryMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 34)
            .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(L("搜索便签", "Search Notes", "Поиск заметок"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: mode == .all ? "note.text" : "archivebox")
                        .font(.system(size: 22))
                        .foregroundStyle(.quaternary)
                    Text(query.isEmpty
                         ? (mode == .all
                            ? L("没有便签", "No Notes", "Нет заметок")
                            : L("归档是空的", "Archive is Empty", "Архив пуст"))
                         : L("没有匹配项", "No Matches", "Нет совпадений"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filtered, selection: $selection) { note in
                    row(note).tag(note.id)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }

            Divider()
            HStack(spacing: 12) {
                Button {
                    let created = store.create(defaultColorIndex: defaultColorIndex)
                    guard store.note(id: created.id) != nil else { return }
                    mode = .all
                    query = ""
                    selection = created.id
                } label: {
                    Label(L("新建便签", "New Note", "Новая заметка"), systemImage: "plus")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()
                Text("\(filtered.count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
        }
    }

    private func row(_ note: StickyNote) -> some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(note.palette.dash)
                .frame(width: 3.5, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.displayTitle)
                    .font(StickyNotesInk.bodyFont(12.5, fontName: StickyNotesDisplayPrefs.shared.fontName)
                        .weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(relativeTime(note.modified))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    if let progress = note.taskProgress {
                        Text("\(progress.done)/\(progress.total)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(
                                progress.done == progress.total
                                    ? Color.green : Color.secondary
                            )
                    }
                    if !note.preview.isEmpty {
                        Text(note.preview)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .contextMenu {
            if note.archived {
                Button(L("恢复", "Restore", "Восстановить")) {
                    store.setArchived(false, id: note.id)
                }
            } else {
                Button(L("归档", "Archive", "Архивировать")) {
                    store.setArchived(true, id: note.id)
                }
            }
            Divider()
            Button(L("删除", "Delete", "Удалить")) {
                if note.archived {
                    store.deletePermanently(id: note.id)
                } else {
                    store.softDelete(id: note.id)
                }
            }
        }
    }

    private func relativeTime(_ modified: TimeInterval) -> String {
        let elapsed = max(0, Date().timeIntervalSince1970 - modified)
        if elapsed < 60 { return L("刚刚", "just now", "только что") }
        let minutes = Int(elapsed / 60)
        if minutes < 60 {
            return L("\(minutes) 分钟前", "\(minutes) min ago", "\(minutes) мин назад")
        }
        let hours = minutes / 60
        if hours < 24 {
            return L("\(hours) 小时前", "\(hours) h ago", "\(hours) ч назад")
        }
        let days = hours / 24
        return L("\(days) 天前", "\(days) d ago", "\(days) дн назад")
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let note = selected {
            VStack(spacing: 0) {
                if note.archived {
                    archiveBar(note)
                }
                StickyNoteCardView(
                    noteID: note.id,
                    store: store,
                    isFinding: $isFinding,
                    autofocus: false,
                    showsSpine: false,
                    showsHeader: true,
                    showsShadow: false,
                    showsCloseButton: false,
                    isReadOnlyArchive: note.archived,
                    actions: actions(for: note)
                )
                // Archived notes are a preview; the bar above owns restore/delete.
                .allowsHitTesting(!note.archived)
            }
            .id(note.id)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 26))
                    .foregroundStyle(.quaternary)
                Text(L("选择一张便签", "Select a Note", "Выберите заметку"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private func archiveBar(_ note: StickyNote) -> some View {
        HStack(spacing: 10) {
            Text(L("已归档", "Archived", "В архиве"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Button(L("恢复", "Restore", "Восстановить")) {
                store.setArchived(false, id: note.id)
            }
            .controlSize(.small)
            Button(L("永久删除", "Delete Permanently", "Удалить навсегда")) {
                store.deletePermanently(id: note.id)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(note.palette.dash.opacity(0.12))
    }

    private func actions(for note: StickyNote) -> StickyNoteCardActions {
        StickyNoteCardActions(
            onPinToggle: { togglePin(note) },
            onArchive: { store.setArchived(true, id: note.id) },
            onNewNote: { _ = store.create(defaultColorIndex: defaultColorIndex) },
            onDeleteNote: { store.softDelete(id: note.id) },
            onOpenLibrary: {},
            onClose: {},
            onModalPanelVisibilityChanged: { visible in
                // NSOpenPanel (`.modalPanel`) must not open underneath the
                // library window. Lower it for the modal session and restore.
                guard let window = NSApp.keyWindow else { return }
                let base = StickyNotesLibraryWindow.windowLevelProvider?() ?? .floating
                window.level = visible ? .normal : base
            }
        )
    }

    private func togglePin(_ note: StickyNote) {
        let manager = PinnedNoteManager.shared(for: store.storageDir)
        if manager.hasPanel(note.id) {
            manager.dismiss(note.id)
            return
        }
        guard manager.pinnedCount < PinnedNoteManager.maximumPanels else { return }
        let size = CGSize(width: note.pinnedWidth ?? 340, height: note.pinnedHeight ?? 300)
        let visible = NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let fallback = CGRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let origin = StickyNotesDeckLayout.pinnedOrigin(
            preferred: nil,
            size: size,
            fallbackDeckFrame: fallback,
            existingFrames: manager.visibleFrames,
            visibleFrame: visible
        )
        manager.defaultColorIndex = defaultColorIndex
        let libraryLevel = StickyNotesLibraryWindow.windowLevelProvider?() ?? .floating
        manager.present(
            noteID: note.id,
            store: store,
            origin: origin,
            size: size,
            level: StickyOverlayLevels.pinnedAbove(libraryLevel)
        )
    }
}

import SwiftUI
import AppKit
import Combine

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// DeckViews.swift / FloatingNote.swift were re-arranged for KuroCat's
// on-demand deck: no edge pill, no idle tucking, and session-only pinning.

// MARK: - Geometry

enum StickyNotesDeckLayout {
    static let cardWidth: CGFloat = 360
    static let cardHeight: CGFloat = 300
    static let shingleHeight: CGFloat = 28
    static let screenInset: CGFloat = 8
    static let cascadeStep: CGFloat = 24

    static func panelSize(shingleCount: Int, hasOverflow: Bool) -> CGSize {
        let count = max(0, shingleCount)
        let height = cardHeight
            + CGFloat(count) * shingleHeight
            + (hasOverflow ? shingleHeight : 0)
        return CGSize(width: cardWidth, height: height)
    }

    static func frame(
        size: CGSize,
        anchorRect: CGRect?,
        cursorPoint: CGPoint?,
        visibleFrame: CGRect
    ) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: screenInset, dy: screenInset)
        guard bounds.width > 0, bounds.height > 0 else {
            return CGRect(origin: visibleFrame.origin, size: size)
        }

        var origin: CGPoint
        if let anchorRect {
            let gap: CGFloat = screenInset
            if anchorRect.maxX + gap + size.width <= bounds.maxX {
                origin = CGPoint(x: anchorRect.maxX + gap, y: anchorRect.midY - size.height / 2)
            } else if anchorRect.minX - gap - size.width >= bounds.minX {
                origin = CGPoint(x: anchorRect.minX - gap - size.width, y: anchorRect.midY - size.height / 2)
            } else {
                origin = CGPoint(x: anchorRect.midX - size.width / 2, y: anchorRect.midY - size.height / 2)
            }
        } else if let cursorPoint {
            origin = CGPoint(
                x: cursorPoint.x + 12,
                y: cursorPoint.y - size.height - 12
            )
        } else {
            origin = CGPoint(
                x: bounds.midX - size.width / 2,
                y: bounds.midY - size.height / 2
            )
        }

        origin = clampedOrigin(origin, size: size, in: bounds)
        return CGRect(origin: origin, size: size)
    }

    static func pinnedOrigin(
        preferred: CGPoint?,
        size: CGSize,
        fallbackDeckFrame: CGRect,
        existingFrames: [CGRect],
        visibleFrame: CGRect
    ) -> CGPoint {
        let bounds = visibleFrame.insetBy(dx: screenInset, dy: screenInset)
        var candidate: CGPoint
        if let preferred,
           visibleFrame.contains(CGRect(origin: preferred, size: size)) {
            candidate = preferred
        } else {
            candidate = fallbackDeckFrame.origin
        }
        candidate = clampedOrigin(candidate, size: size, in: bounds)

        var attempts = 0
        while existingFrames.contains(where: {
            abs($0.minX - candidate.x) < 0.5 && abs($0.minY - candidate.y) < 0.5
        }), attempts < 8 {
            candidate = clampedOrigin(
                CGPoint(x: candidate.x + cascadeStep, y: candidate.y - cascadeStep),
                size: size,
                in: bounds
            )
            attempts += 1
        }
        return candidate
    }

    static func clampedOrigin(_ origin: CGPoint, size: CGSize, in bounds: CGRect) -> CGPoint {
        let x: CGFloat
        if size.width >= bounds.width {
            x = bounds.minX
        } else {
            x = min(max(origin.x, bounds.minX), bounds.maxX - size.width)
        }
        let y: CGFloat
        if size.height >= bounds.height {
            y = bounds.minY
        } else {
            y = min(max(origin.y, bounds.minY), bounds.maxY - size.height)
        }
        return CGPoint(x: x, y: y)
    }
}

// MARK: - Deck model

@available(macOS 15.0, *)
final class StickyNotesDeckModel: ObservableObject {
    @Published var isFinding = false
    @Published var showOverflow = false
    let maxVisibleTabs: Int

    init(maxVisibleTabs: Int) {
        self.maxVisibleTabs = maxVisibleTabs
    }
}

// MARK: - Deck

@available(macOS 15.0, *)
struct StickyNotesDeckView: View {
    @ObservedObject var store: StickyNotesStore
    @ObservedObject var model: StickyNotesDeckModel
    let onPinToggle: (String) -> Void
    let onNewNote: () -> Void
    let onDeleteNote: (String) -> Void
    let onClose: () -> Void

    private var page: (active: StickyNote?, shingleTabs: [StickyNote], overflowCount: Int) {
        StickyNoteDeckPagination.slice(
            notes: store.notes,
            selectedID: store.selectedNoteID,
            maxVisibleTabs: model.maxVisibleTabs
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(page.shingleTabs.enumerated()), id: \.element.id) { index, note in
                StickyShingleTab(
                    note: note,
                    depth: index,
                    isPinned: store.pinnedIDs.contains(note.id)
                ) {
                    store.selectedNoteID = note.id
                }
                .frame(height: StickyNotesDeckLayout.shingleHeight)
            }

            if page.overflowCount > 0 {
                overflowStrip
                    .frame(height: StickyNotesDeckLayout.shingleHeight)
            }

            if let active = page.active {
                StickyNoteCardView(
                    noteID: active.id,
                    store: store,
                    isFinding: $model.isFinding,
                    autofocus: true,
                    onPinToggle: { onPinToggle(active.id) },
                    onNewNote: onNewNote,
                    onDeleteNote: { onDeleteNote(active.id) },
                    onClose: onClose
                )
                .frame(width: StickyNotesDeckLayout.cardWidth,
                       height: StickyNotesDeckLayout.cardHeight)
            }
        }
        .frame(width: StickyNotesDeckLayout.cardWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.clear)
    }

    private var overflowStrip: some View {
        Button {
            model.showOverflow.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .semibold))
                Text("+\(page.overflowCount)")
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(width: StickyNotesDeckLayout.cardWidth - 24,
                   height: StickyNotesDeckLayout.shingleHeight - 2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.regularMaterial)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $model.showOverflow, arrowEdge: .top) {
            overflowPicker
        }
        .help(L("显示其余便签", "Show Remaining Notes", "Показать остальные заметки"))
    }

    private var overflowPicker: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 0) {
                ForEach(store.sortedNotes) { note in
                    Button {
                        store.selectedNoteID = note.id
                        model.showOverflow = false
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(note.palette.dash)
                                .frame(width: 7, height: 7)
                            Text(note.displayTitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(note.palette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let progress = note.taskProgress {
                                Text("\(progress.done)/\(progress.total)")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(note.palette.ink.opacity(0.6))
                            }
                            if store.pinnedIDs.contains(note.id) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(note.palette.ink.opacity(0.65))
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 260)
        .frame(maxHeight: 8 * 26)
    }
}

@available(macOS 15.0, *)
private struct StickyShingleTab: View {
    let note: StickyNote
    let depth: Int
    let isPinned: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(note.palette.dash)
                    .frame(width: 7, height: 7)
                Text(note.displayTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(note.palette.ink.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let progress = note.taskProgress {
                    Text("\(progress.done)/\(progress.total)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(note.palette.ink.opacity(0.6))
                }
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(note.palette.ink.opacity(0.65))
                }
            }
            .padding(.horizontal, 12)
            .frame(width: StickyNotesDeckLayout.cardWidth - CGFloat(depth) * 10,
                   height: StickyNotesDeckLayout.shingleHeight - 2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(note.palette.paper)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.10), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .overlay(alignment: .topLeading) {
            if hovering {
                StickyNotePreviewCard(note: note) { action() }
                    .offset(x: 8, y: StickyNotesDeckLayout.shingleHeight + 2)
                    .zIndex(10)
            }
        }
        .help(note.displayTitle)
    }
}

@available(macOS 15.0, *)
struct StickyNotePreviewCard: View {
    let note: StickyNote
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(note.palette.dash).frame(width: 7, height: 7)
                    Text(note.displayTitle)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(note.palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let progress = note.taskProgress {
                        Text("\(progress.done)/\(progress.total)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(note.palette.ink.opacity(0.65))
                    }
                }
                let lines = note.body.split(whereSeparator: \.isNewline).map(String.init)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let previewLines = Array((note.hasCustomTitle ? lines : Array(lines.dropFirst())).prefix(4))
                if previewLines.isEmpty {
                    Text(L("空白便签", "Empty Note", "Пустая заметка"))
                        .font(.system(size: 10).italic())
                        .foregroundStyle(note.palette.ink.opacity(0.45))
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(previewLines.enumerated()), id: \.offset) { _, line in
                            if StickyTasks.isTask(line) {
                                let done = StickyTasks.marker(of: line) == StickyTasks.done
                                HStack(spacing: 4) {
                                    Image(systemName: done ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(note.palette.ink.opacity(done ? 0.45 : 0.75))
                                    Text(StickyTasks.stripped(line))
                                        .font(.system(size: 10))
                                        .strikethrough(done, color: note.palette.ink.opacity(0.45))
                                        .foregroundStyle(note.palette.ink.opacity(done ? 0.45 : 0.85))
                                        .lineLimit(1)
                                }
                            } else {
                                Text(line)
                                    .font(.system(size: 10))
                                    .foregroundStyle(note.palette.ink.opacity(0.8))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: 220, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(note.palette.paper)
                    .shadow(color: .black.opacity(0.28), radius: 9, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.12), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Panels

@available(macOS 15.0, *)
final class StickyNotesDeckPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
}

@available(macOS 15.0, *)
final class PinnedNotePanel: NSPanel {
    var noteID: String = ""
    override var canBecomeKey: Bool { true }

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        minSize = NSSize(width: 280, height: 220)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
}

@available(macOS 15.0, *)
struct PinnedNoteView: View {
    let noteID: String
    @ObservedObject var store: StickyNotesStore
    let onUnpin: () -> Void
    let onNewNote: () -> Void
    let onDelete: () -> Void
    let onClose: () -> Void

    @State private var isFinding = false

    private var note: StickyNote? { store.note(id: noteID) }

    var body: some View {
        if let note {
            VStack(spacing: 0) {
                dragBar(note)
                StickyNoteCardView(
                    noteID: noteID,
                    store: store,
                    isFinding: $isFinding,
                    autofocus: true,
                    showsSpine: false,
                    showsHeader: false,
                    showsShadow: false,
                    onPinToggle: onUnpin,
                    onNewNote: onNewNote,
                    onDeleteNote: onDelete,
                    onClose: onClose
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(note.palette.paper)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.14), lineWidth: 1)
            )
        }
    }

    private func dragBar(_ note: StickyNote) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(note.palette.ink.opacity(0.32))
            Text(note.displayTitle)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(note.palette.ink.opacity(0.88))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(action: onUnpin) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(note.palette.ink.opacity(0.7))
            .help(L("取消钉住", "Unpin", "Открепить"))

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(note.palette.ink.opacity(0.5))
            .help(L("关闭", "Close", "Закрыть"))
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }
}

// MARK: - Pinned manager

@available(macOS 15.0, *)
final class PinnedNoteManager: NSObject, NSWindowDelegate {
    static let maximumPanels = 8

    private static var cache: [String: PinnedNoteManager] = [:]

    static func shared(for storageDir: URL) -> PinnedNoteManager {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let manager = PinnedNoteManager()
        cache[key] = manager
        return manager
    }

    private var panels: [String: PinnedNotePanel] = [:]
    private var store: StickyNotesStore?
    private(set) var isHidden = false
    var defaultColorIndex = 0

    var pinnedCount: Int { panels.count }

    var visibleFrames: [CGRect] {
        panels.values.filter(\.isVisible).map(\.frame)
    }

    var hasKeyPanel: Bool {
        panels.values.contains { $0.isKeyWindow }
    }

    func hasPanel(_ noteID: String) -> Bool {
        panels[noteID] != nil
    }

    func present(
        noteID: String,
        store: StickyNotesStore,
        origin: CGPoint,
        size: CGSize
    ) {
        self.store = store
        if let existing = panels[noteID] {
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        guard panels.count < Self.maximumPanels else { return }

        let frame = CGRect(origin: origin, size: size)
        let panel = PinnedNotePanel(contentRect: frame)
        panel.noteID = noteID
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PinnedNoteView(
            noteID: noteID,
            store: store,
            onUnpin: { [weak self] in self?.dismiss(noteID) },
            onNewNote: { [weak self] in self?.createPinnedNote(store: store) },
            onDelete: { [weak self] in
                store.delete(id: noteID)
                self?.dismiss(noteID)
            },
            onClose: { [weak self] in self?.dismiss(noteID) }
        ))
        panel.contentView?.layoutSubtreeIfNeeded()
        panels[noteID] = panel
        store.setPinned(true, id: noteID, frame: frame)
        isHidden = false
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
    }

    /// New-note button on a pinned card: create another note and pin it in the
    /// free cascade slot. Lives here so panels survive `ToolRegistry.reload()`
    /// without holding closures that point at an old tool instance.
    func createPinnedNote(store: StickyNotesStore) {
        guard panels.count < Self.maximumPanels else { return }
        let note = store.create(defaultColorIndex: defaultColorIndex)
        let size = CGSize(
            width: note.pinnedWidth ?? 340,
            height: note.pinnedHeight ?? 300
        )
        let screen = panels.values.compactMap(\.screen).first ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let fallback = CGRect(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let origin = StickyNotesDeckLayout.pinnedOrigin(
            preferred: nil,
            size: size,
            fallbackDeckFrame: fallback,
            existingFrames: visibleFrames,
            visibleFrame: visibleFrame
        )
        present(noteID: note.id, store: store, origin: origin, size: size)
    }

    func dismiss(_ noteID: String) {
        guard let panel = panels.removeValue(forKey: noteID) else { return }
        store?.setPinned(false, id: noteID)
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func unpinAll() {
        for noteID in Array(panels.keys) { dismiss(noteID) }
        isHidden = false
    }

    /// Persists edits made in a pinned card even when the current tool instance
    /// was created by a registry reload and never touched the deck itself.
    func flushStore() {
        store?.flushAll()
    }

    func hideAll() {
        guard !isHidden else { return }
        isHidden = true
        for panel in panels.values { panel.orderOut(nil) }
    }

    func showAll() {
        guard isHidden else { return }
        isHidden = false
        for panel in panels.values { panel.orderFrontRegardless() }
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        persistFrame(for: notification.object as? PinnedNotePanel)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        persistFrame(for: notification.object as? PinnedNotePanel)
    }

    private func persistFrame(for panel: PinnedNotePanel?) {
        guard let panel else { return }
        store?.updatePinnedFrame(id: panel.noteID, frame: panel.frame)
    }
}

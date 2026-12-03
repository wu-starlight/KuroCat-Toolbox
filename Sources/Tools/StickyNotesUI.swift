import SwiftUI
import AppKit
import Combine

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// DeckViews.swift / FloatingNote.swift were re-arranged for KuroCat's
// on-demand deck: no edge pill, no idle tucking, and session-only pinning.

// MARK: - Pinned Esc policy

enum PinnedEscapeAction: Equatable {
    case closeFind
    case dismiss
}

enum PinnedEscapePolicy {
    static func action(isFinding: Bool) -> PinnedEscapeAction {
        isFinding ? .closeFind : .dismiss
    }
}

// MARK: - Button three-state feedback

/// Restrained idle / hover / pressed feedback for note controls. The hand
/// cursor is intentionally gone; opacity is the only state change.
enum StickyNoteButtonHighlight {
    static let hoverOpacity: Double = 0.08
    static let pressedOpacity: Double = 0.14

    static func opacity(isEnabled: Bool, isHovered: Bool, isPressed: Bool) -> Double {
        guard isEnabled else { return 0 }
        if isPressed { return pressedOpacity }
        return isHovered ? hoverOpacity : 0
    }
}

// MARK: - Button tips

private enum StickyNoteTipPalette {
    static let fill = NSColor(calibratedRed: 0.075, green: 0.075, blue: 0.09, alpha: 0.95)
    static let border = NSColor(srgbRed: 1.00, green: 0.82, blue: 0.68, alpha: 0.32)
    static let text = NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.90, alpha: 1)
}

private final class StickyNoteTipLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class StickyNoteTipPanel: NSPanel {
    private let plate = NSView()
    private let label = StickyNoteTipLabel(labelWithString: "")
    private static let maxTextWidth: CGFloat = 240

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
        // Clear the deck (101), library (102), pinned (103), and undo toast (103).
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 4)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSView(frame: .zero)

        plate.wantsLayer = true
        plate.layer?.backgroundColor = StickyNoteTipPalette.fill.cgColor
        plate.layer?.cornerRadius = 7
        plate.layer?.cornerCurve = .continuous
        plate.layer?.borderWidth = 1
        plate.layer?.borderColor = StickyNoteTipPalette.border.cgColor
        contentView?.addSubview(plate)

        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = StickyNoteTipPalette.text
        label.alignment = .center
        label.isBordered = false
        label.isEditable = false
        label.drawsBackground = false
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        contentView?.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(text: String, near mouse: NSPoint) {
        label.stringValue = text
        label.sizeToFit()
        let textWidth = min(label.frame.width, Self.maxTextWidth)
        let size = CGSize(width: textWidth + 16, height: 22)
        label.frame = CGRect(x: 8, y: 4, width: textWidth, height: 14)

        var origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y + 18)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            if origin.y + size.height > visible.maxY {
                origin.y = mouse.y - size.height - 18
            }
            origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)
            origin.y = min(max(origin.y, visible.minY + 4), visible.maxY - size.height - 4)
        }

        setFrame(CGRect(origin: origin, size: size), display: true)
        plate.frame = CGRect(origin: .zero, size: size)
        orderFrontRegardless()
    }

    func hideTip() {
        orderOut(nil)
    }
}

final class StickyNoteTipController {
    static let shared = StickyNoteTipController()

    private let panel = StickyNoteTipPanel()
    private var currentOwner: UUID?
    private var showWork: DispatchWorkItem?

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hideAll()
        }
    }

    func scheduleShow(_ text: String, owner: UUID) {
        if currentOwner != owner {
            showWork?.cancel()
            panel.hideTip()
        }
        currentOwner = owner
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentOwner == owner else { return }
            self.panel.present(text: text, near: NSEvent.mouseLocation)
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func hide(owner: UUID) {
        guard currentOwner == owner else { return }
        showWork?.cancel()
        showWork = nil
        currentOwner = nil
        panel.hideTip()
    }

    func hideAll() {
        showWork?.cancel()
        showWork = nil
        currentOwner = nil
        panel.hideTip()
    }
}

struct StickyNoteHoverButtonStyle: ButtonStyle {
    enum HighlightShape {
        case roundedRect(cornerRadius: CGFloat)
        case circle
    }

    var shape: HighlightShape = .roundedRect(cornerRadius: 7)
    var tint: Color = .primary
    var tip: String? = nil

    func makeBody(configuration: Configuration) -> some View {
        StickyNoteHoverButtonBody(
            configuration: configuration,
            shape: shape,
            tint: tint,
            tip: tip
        )
    }
}

private struct StickyNoteHoverButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let shape: StickyNoteHoverButtonStyle.HighlightShape
    let tint: Color
    let tip: String?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var tipOwner = UUID()

    var body: some View {
        let opacity = StickyNoteButtonHighlight.opacity(
            isEnabled: isEnabled,
            isHovered: isHovered,
            isPressed: configuration.isPressed
        )
        configuration.label
            .background(highlight(opacity: opacity))
            .onHover { hovering in
                isHovered = hovering
                guard let tip, isEnabled else {
                    if tip != nil {
                        StickyNoteTipController.shared.hide(owner: tipOwner)
                    }
                    return
                }
                if hovering {
                    StickyNoteTipController.shared.scheduleShow(tip, owner: tipOwner)
                } else {
                    StickyNoteTipController.shared.hide(owner: tipOwner)
                }
            }
            .onChange(of: configuration.isPressed) { pressed in
                if pressed, tip != nil {
                    StickyNoteTipController.shared.hide(owner: tipOwner)
                }
            }
            .onDisappear {
                if tip != nil {
                    StickyNoteTipController.shared.hide(owner: tipOwner)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: opacity)
    }

    @ViewBuilder
    private func highlight(opacity: Double) -> some View {
        if opacity > 0 {
            switch shape {
            case .roundedRect(let cornerRadius):
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(opacity))
            case .circle:
                Circle().fill(tint.opacity(opacity))
            }
        }
    }
}

@available(macOS 15.0, *)
final class PinnedNoteModel: ObservableObject {
    @Published var isFinding = false
}

// MARK: - Search

enum StickyNoteSearch {
    /// Case-insensitive match over the display title and the body with image
    /// tokens stripped, so image UUIDs never leak into search results.
    static func filter(_ notes: [StickyNote], query: String) -> [StickyNote] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return notes }
        return notes.filter { note in
            note.displayTitle.lowercased().contains(needle)
                || StickyNote.strippingImageTokens(note.body).lowercased().contains(needle)
        }
    }
}

// MARK: - Geometry

enum StickyNotesDeckLayout {
    static let narrowWidth: CGFloat = 212
    static let cardWidth: CGFloat = 460
    static let cardHeight: CGFloat = 380
    static let defaultPinnedSize = CGSize(width: cardWidth, height: cardHeight)
    static let rowHeight: CGFloat = 32
    static let rowSpacing: CGFloat = 5
    static let footerHeight: CGFloat = 30
    static let expandedExtraSpacing: CGFloat = 4
    static let shadowInset = NSEdgeInsets(top: 10, left: 12, bottom: 16, right: 12)
    static let previewWidth: CGFloat = 224
    static let previewGap: CGFloat = 10
    /// The expanded card draws its shadow outside the clipped card shape, at a
    /// size that fits inside `shadowInset` so the transparent panel never cuts
    /// it off.
    static let cardShadowRadius: CGFloat = 8
    static let cardShadowY: CGFloat = 2
    static let screenInset: CGFloat = 8
    static let cascadeStep: CGFloat = 24

    /// Height an expanded row reserves above itself when it is not the first
    /// row. The card itself always adds `expandedExtraSpacing` below.
    private static func expandedTopSpacing(expandedIndex: Int?) -> CGFloat {
        guard let expandedIndex, expandedIndex > 0 else { return 0 }
        return expandedExtraSpacing
    }

    static func panelSize(visibleCount: Int, expandedIndex: Int?) -> CGSize {
        let count = max(0, visibleCount)
        let width = (expandedIndex != nil ? cardWidth : narrowWidth)
            + shadowInset.left + shadowInset.right

        var contentHeight: CGFloat = 0
        for index in 0..<count {
            contentHeight += index == expandedIndex ? cardHeight : rowHeight
        }
        if count > 1 {
            contentHeight += rowSpacing * CGFloat(count - 1)
        }
        if expandedIndex != nil {
            contentHeight += expandedTopSpacing(expandedIndex: expandedIndex)
            contentHeight += expandedExtraSpacing
        }
        contentHeight += rowSpacing
        contentHeight += footerHeight
        return CGSize(
            width: width,
            height: contentHeight + shadowInset.top + shadowInset.bottom
        )
    }

    /// Screen-space frame of a collapsed row inside the deck panel. AppKit's
    /// origin is bottom-left, so the top row sits just below `panelFrame.maxY`.
    static func rowScreenFrame(
        rowIndex: Int,
        visibleCount: Int,
        expandedIndex: Int?,
        panelFrame: CGRect
    ) -> CGRect {
        let count = max(0, visibleCount)
        let index = min(max(0, rowIndex), max(0, count - 1))

        var topFromTop = shadowInset.top
        for earlier in 0..<max(0, index) {
            if earlier == expandedIndex {
                topFromTop += cardHeight
                    + expandedTopSpacing(expandedIndex: earlier)
                    + expandedExtraSpacing
            } else {
                topFromTop += rowHeight
            }
            topFromTop += rowSpacing
        }
        if index == expandedIndex {
            topFromTop += expandedTopSpacing(expandedIndex: index)
        }

        let maxY = panelFrame.maxY - topFromTop
        return CGRect(
            x: panelFrame.minX + shadowInset.left,
            y: maxY - rowHeight,
            width: narrowWidth,
            height: rowHeight
        )
    }

    /// Resize the panel during an accordion transition. The top-left corner
    /// stays put so rows above the expanded card never jump; only a bottom-edge
    /// collision clamps the whole frame inside `visibleFrame`.
    static func anchoredResizeFrame(
        currentFrame: CGRect,
        newSize: CGSize,
        visibleFrame: CGRect
    ) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: screenInset, dy: screenInset)
        let origin = CGPoint(
            x: currentFrame.minX,
            y: currentFrame.maxY - newSize.height
        )
        return CGRect(
            origin: clampedOrigin(origin, size: newSize, in: bounds),
            size: newSize
        )
    }

    /// Place the hover preview beside a collapsed row. It prefers the right,
    /// flips to the left near the right edge, and always clamps inside the
    /// inset visible frame.
    static func previewFrame(
        rowScreenFrame: CGRect,
        previewSize: CGSize,
        visibleFrame: CGRect
    ) -> (frame: CGRect, onLeft: Bool) {
        let bounds = visibleFrame.insetBy(dx: screenInset, dy: screenInset)
        let preferredX = rowScreenFrame.maxX + previewGap
        let onLeft = preferredX + previewSize.width > bounds.maxX
        let proposedX = onLeft
            ? rowScreenFrame.minX - previewGap - previewSize.width
            : preferredX
        let origin = clampedOrigin(
            CGPoint(
                x: proposedX,
                y: rowScreenFrame.maxY - previewSize.height
            ),
            size: previewSize,
            in: bounds
        )
        return (CGRect(origin: origin, size: previewSize), onLeft)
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
            let rightOriginX = anchorRect.maxX + gap - shadowInset.left
            let leftOriginX = anchorRect.minX - gap - size.width + shadowInset.right
            if rightOriginX + size.width <= bounds.maxX {
                origin = CGPoint(x: rightOriginX, y: anchorRect.midY - size.height / 2)
            } else if leftOriginX >= bounds.minX {
                origin = CGPoint(x: leftOriginX, y: anchorRect.midY - size.height / 2)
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
    @Published var expandedNoteID: String?
    @Published var isFinding = false
    @Published var showOverflow = false
    /// Drives the reverse cascade while the deck closes.
    @Published var isDismissing = false
    let maxVisibleTabs: Int
    let initialExpandedID: String?

    init(maxVisibleTabs: Int, initialExpandedID: String? = nil) {
        self.maxVisibleTabs = maxVisibleTabs
        self.initialExpandedID = initialExpandedID
        self.expandedNoteID = initialExpandedID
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
    var onArchive: (String) -> Void = { _ in }
    var onOpenLibrary: () -> Void = {}
    var onModalPanelVisibilityChanged: (Bool) -> Void = { _ in }
    var onSelectRow: (String) -> Void = { _ in }
    var onCollapse: () -> Void = {}
    var onHoverRow: ((note: StickyNote, rowIndex: Int, visibleCount: Int, expandedIndex: Int?)?) -> Void = { _ in }

    @State private var appeared = false
    @State private var draggingNoteID: String?
    @State private var hoveredNoteID: String?
    @State private var hoverWork: DispatchWorkItem?
    @State private var overflowQuery = ""

    private var slice: (visibleNotes: [StickyNote], overflowCount: Int) {
        StickyNoteDeckPagination.accordionSlice(
            notes: store.activeNotes,
            expandedID: model.expandedNoteID,
            maxVisibleTabs: model.maxVisibleTabs
        )
    }

    private var expandedIndex: Int? {
        guard let id = model.expandedNoteID else { return nil }
        return slice.visibleNotes.firstIndex(where: { $0.id == id })
    }

    private var contentWidth: CGFloat {
        expandedIndex != nil
            ? StickyNotesDeckLayout.cardWidth
            : StickyNotesDeckLayout.narrowWidth
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func entranceAnimation(index: Int) -> Animation? {
        reduceMotion
            ? nil
            : .spring(response: 0.34, dampingFraction: 0.84)
                .delay(Double(index) * 0.045)
    }

    private func dismissAnimation(position: Int, count: Int) -> Animation? {
        guard !reduceMotion else { return nil }
        return .easeIn(duration: StickyDeckDismissal.exitDuration)
            .delay(StickyDeckDismissal.exitDelay(position: position, count: count))
    }

    var body: some View {
        let visible = slice.visibleNotes
        VStack(alignment: .leading, spacing: StickyNotesDeckLayout.rowSpacing) {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, note in
                rowView(note: note, index: index, visibleCount: visible.count)
                    .opacity(model.isDismissing ? 0 : (appeared ? 1 : 0))
                    .offset(y: model.isDismissing ? -8 : (appeared ? 0 : -10))
                    .scaleEffect(
                        model.isDismissing ? 0.97 : (appeared ? 1 : 0.97),
                        anchor: .topLeading
                    )
                    .animation(entranceAnimation(index: index), value: appeared)
                    .animation(
                        dismissAnimation(position: index, count: visible.count),
                        value: model.isDismissing
                    )
            }

            footer(overflowCount: slice.overflowCount)
                .opacity(model.isDismissing ? 0 : (appeared ? 1 : 0))
                .offset(y: model.isDismissing ? -8 : (appeared ? 0 : -10))
                .scaleEffect(
                    model.isDismissing ? 0.97 : (appeared ? 1 : 0.97),
                    anchor: .topLeading
                )
                .animation(entranceAnimation(index: visible.count), value: appeared)
                .animation(
                    dismissAnimation(position: visible.count, count: visible.count),
                    value: model.isDismissing
                )
        }
        .frame(width: contentWidth, alignment: .leading)
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86),
            value: expandedIndex
        )
        .allowsHitTesting(!model.isDismissing)
        .padding(EdgeInsets(
            top: StickyNotesDeckLayout.shadowInset.top,
            leading: StickyNotesDeckLayout.shadowInset.left,
            bottom: StickyNotesDeckLayout.shadowInset.bottom,
            trailing: StickyNotesDeckLayout.shadowInset.right
        ))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.clear)
        .onAppear {
            if reduceMotion || model.initialExpandedID != nil {
                appeared = true
            } else {
                DispatchQueue.main.async { appeared = true }
            }
        }
        .onDisappear { cancelHover() }
    }

    @ViewBuilder
    private func rowView(note: StickyNote, index: Int, visibleCount: Int) -> some View {
        if note.id == model.expandedNoteID {
            StickyNoteCardView(
                noteID: note.id,
                store: store,
                isFinding: $model.isFinding,
                autofocus: true,
                showsShadow: false,
                actions: StickyNoteCardActions(
                    onPinToggle: { onPinToggle(note.id) },
                    onArchive: { onArchive(note.id) },
                    onNewNote: onNewNote,
                    onDeleteNote: { onDeleteNote(note.id) },
                    onOpenLibrary: onOpenLibrary,
                    onClose: onClose,
                    onModalPanelVisibilityChanged: onModalPanelVisibilityChanged,
                    onCollapse: onCollapse
                )
            )
            .frame(width: StickyNotesDeckLayout.cardWidth,
                   height: StickyNotesDeckLayout.cardHeight)
            // The card clips its own background, so the shadow is applied to
            // the already-clipped card at this level, inside `shadowInset`.
            .shadow(
                color: .black.opacity(0.24),
                radius: StickyNotesDeckLayout.cardShadowRadius,
                y: StickyNotesDeckLayout.cardShadowY
            )
            .padding(.top, index > 0 ? StickyNotesDeckLayout.expandedExtraSpacing : 0)
            .padding(.bottom, StickyNotesDeckLayout.expandedExtraSpacing)
            .transition(
                .asymmetric(
                    insertion: .opacity.combined(
                        with: .scale(scale: 0.96, anchor: .topLeading)
                    ),
                    removal: .opacity.combined(
                        with: .scale(scale: 0.94, anchor: .topLeading)
                    )
                )
            )
        } else {
            StickyAccordionRow(
                note: note,
                isPinned: store.pinnedIDs.contains(note.id),
                isDragging: draggingNoteID == note.id,
                onSelect: {
                    cancelHover()
                    onSelectRow(note.id)
                },
                onHover: { hovering in
                    handleHover(
                        note: note,
                        index: index,
                        visibleCount: visibleCount,
                        hovering: hovering
                    )
                },
                onDragState: { dragging in
                    draggingNoteID = dragging ? note.id : nil
                    if dragging { cancelHover() }
                },
                onReorder: { delta in reorder(noteID: note.id, delta: delta) },
                onPinToggle: { onPinToggle(note.id) },
                onArchive: { onArchive(note.id) },
                onColor: { store.setColor(id: note.id, color: $0) },
                onDelete: { onDeleteNote(note.id) }
            )
        }
    }

    private func footer(overflowCount: Int) -> some View {
        let newHelp = L("新建便签", "New Note", "Новая заметка")
        let overflowHelp = L("显示其余便签", "Show Remaining Notes", "Показать остальные заметки")
        let allHelp = L("全部便签与归档…", "All Notes & Archive…", "Все заметки и архив…")
        return HStack(spacing: 8) {
            Button {
                cancelHover()
                onNewNote()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text(L("新建", "New", "Новая"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(StickyNoteHoverButtonStyle(
                shape: .roundedRect(cornerRadius: 7),
                tip: newHelp
            ))
            .accessibilityLabel(newHelp)

            Spacer(minLength: 0)

            if overflowCount > 0 {
                Button {
                    cancelHover()
                    model.showOverflow.toggle()
                } label: {
                    Text("+\(overflowCount)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(StickyNoteHoverButtonStyle(
                    shape: .roundedRect(cornerRadius: 7),
                    tip: overflowHelp
                ))
                .popover(isPresented: $model.showOverflow, arrowEdge: .top) {
                    overflowPicker
                }
                .accessibilityLabel(overflowHelp)
            }

            Button {
                cancelHover()
                onOpenLibrary()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 10, weight: .semibold))
                    if overflowCount == 0 {
                        Text(L("全部", "All", "Все"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(StickyNoteHoverButtonStyle(
                shape: .roundedRect(cornerRadius: 7),
                tip: allHelp
            ))
            .accessibilityLabel(allHelp)
        }
        .padding(.horizontal, 6)
        .frame(width: StickyNotesDeckLayout.narrowWidth,
               height: StickyNotesDeckLayout.footerHeight)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var overflowPicker: some View {
        let results = StickyNoteSearch.filter(store.activeNotes, query: overflowQuery)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                TextField(L("搜索便签", "Search Notes", "Поиск заметок"), text: $overflowQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    ForEach(results) { note in
                        Button {
                            cancelHover()
                            model.showOverflow = false
                            onSelectRow(note.id)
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
                        .buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 6), tint: note.palette.ink))
                    }
                }
            }
            .frame(maxHeight: 8 * 26)

            Divider()
            Button {
                cancelHover()
                model.showOverflow = false
                onOpenLibrary()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.stack")
                    Text(L("全部便签与归档…", "All Notes & Archive…", "Все заметки и архив…"))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10.5))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 6)))
        }
        .frame(width: 260)
        .onAppear { overflowQuery = "" }
    }

    private func handleHover(
        note: StickyNote,
        index: Int,
        visibleCount: Int,
        hovering: Bool
    ) {
        guard hovering, draggingNoteID == nil, !model.showOverflow else {
            if hoveredNoteID == note.id { cancelHover() }
            return
        }
        hoveredNoteID = note.id
        hoverWork?.cancel()
        let payload = (
            note: note,
            rowIndex: index,
            visibleCount: visibleCount,
            expandedIndex: expandedIndex
        )
        let work = DispatchWorkItem { onHoverRow(payload) }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func cancelHover() {
        hoverWork?.cancel()
        hoverWork = nil
        guard hoveredNoteID != nil else { return }
        hoveredNoteID = nil
        onHoverRow(nil)
    }

    private func reorder(noteID: String, delta: Int) {
        guard delta != 0 else { return }
        let tabs = slice.visibleNotes
        guard let current = tabs.firstIndex(where: { $0.id == noteID }) else { return }
        let target = min(max(0, current + delta), tabs.count - 1)
        guard target != current else { return }
        store.reorderActive(fromID: noteID, toID: tabs[target].id)
    }
}

@available(macOS 15.0, *)
private struct StickyAccordionRow: View {
    let note: StickyNote
    let isPinned: Bool
    let isDragging: Bool
    let onSelect: () -> Void
    let onHover: (Bool) -> Void
    let onDragState: (Bool) -> Void
    let onReorder: (Int) -> Void
    let onPinToggle: () -> Void
    let onArchive: () -> Void
    let onColor: (Int) -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var dragOffset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isPressing = false

    var body: some View {
        content
            .offset(x: isHovered && !isDragging ? 2 : 0)
            .offset(y: dragOffset)
            .scaleEffect(isDragging ? 1.02 : 1)
            .shadow(color: isDragging ? .black.opacity(0.3) : .clear, radius: 8, y: 3)
            .contentShape(Rectangle())
            .onTapGesture { onSelect() }
            .onHover { hovering in
                isHovered = hovering
                onHover(hovering)
            }
            .gesture(
                DragGesture(minimumDistance: 5)
                    .onChanged { value in
                        onDragState(true)
                        dragOffset = value.translation.height
                    }
                    .onEnded { value in
                        dragOffset = 0
                        onDragState(false)
                        let steps = Int(
                            (value.translation.height
                                / StickyNotesDeckLayout.rowHeight).rounded()
                        )
                        if steps != 0 { onReorder(steps) }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressing) { _, state, _ in state = true }
            )
            .contextMenu {
                Button(isPinned
                       ? L("取消钉住", "Unpin", "Открепить")
                       : L("钉在屏幕上", "Pin on Screen", "Закрепить на экране")) {
                    onPinToggle()
                }
                if !note.archived {
                    Button(L("归档", "Archive", "Архивировать")) { onArchive() }
                }
                Menu(L("颜色", "Color", "Цвет")) {
                    ForEach(Array(StickyNoteColor.all.enumerated()), id: \.offset) { index, color in
                        Button(color.localizedName) { onColor(index) }
                    }
                }
                Divider()
                Button(L("删除（可撤销）", "Delete (Undoable)", "Удалить (с отменой)")) {
                    onDelete()
                }
            }
            .help(note.displayTitle)
    }

    private var content: some View {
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
        .padding(.horizontal, 10)
        .frame(width: StickyNotesDeckLayout.narrowWidth,
               height: StickyNotesDeckLayout.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(note.palette.paper)
                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(note.palette.ink.opacity(0.10), lineWidth: 0.75)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(note.palette.ink.opacity(highlightOpacity))
                .allowsHitTesting(false)
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: highlightOpacity)
    }

    private var highlightOpacity: Double {
        StickyNoteButtonHighlight.opacity(
            isEnabled: true,
            isHovered: isHovered,
            isPressed: isPressing && !isDragging
        )
    }
}

@available(macOS 15.0, *)
struct StickyNotePreviewCard: View {
    let note: StickyNote

    var body: some View {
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
            let lines = StickyNote.strippingImageTokens(note.body)
                .split(whereSeparator: \.isNewline).map(String.init)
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
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(note.palette.ink.opacity(0.12), lineWidth: 1)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - Hover preview panel

/// Independent click-through panel for the collapsed-row hover preview. It
/// lives beside the deck so the narrow list never has to reserve transparent
/// width (which would steal clicks from windows underneath).
@available(macOS 15.0, *)
final class StickyPreviewPanelController {
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible == true }

    func show(
        note: StickyNote,
        rowScreenFrame: CGRect,
        visibleFrame: CGRect,
        relativeTo parentWindow: NSWindow?
    ) {
        let width = StickyNotesDeckLayout.previewWidth
        let host = NSHostingView(rootView: StickyNotePreviewCard(note: note))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 120)
        host.layoutSubtreeIfNeeded()
        let measured = host.fittingSize.height
        let height = min(160, max(72, measured))
        let size = CGSize(width: width, height: height)
        let placement = StickyNotesDeckLayout.previewFrame(
            rowScreenFrame: rowScreenFrame,
            previewSize: size,
            visibleFrame: visibleFrame
        )

        let panel = ensurePanel()
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.setFrame(placement.frame, display: true)

        if let parentWindow {
            panel.order(.above, relativeTo: parentWindow.windowNumber)
        } else {
            panel.orderFrontRegardless()
        }

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.setFrame(placement.frame, display: true)
        } else {
            let start = placement.frame.offsetBy(dx: placement.onLeft ? 6 : -6, dy: 0)
            panel.alphaValue = 0
            panel.setFrame(start, display: true)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(placement.frame, display: true)
            }
        }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: StickyNotesDeckLayout.previewWidth,
                height: 120
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The transparent panel's window shadow draws a hard rim around the
        // tight preview frame; the card must stay flat rather than show a
        // rectangular black edge.
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        self.panel = panel
        return panel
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
        // SwiftUI renders per-card shadows inside `shadowInset`; a window
        // shadow would be clipped while the accordion resizes.
        hasShadow = false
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
    static let shadowInset = StickyNotesDeckLayout.shadowInset
    static let minCardSize = NSSize(width: 280, height: 220)
    static let minWindowSize = NSSize(
        width: minCardSize.width + shadowInset.left + shadowInset.right,
        height: minCardSize.height + shadowInset.top + shadowInset.bottom
    )

    /// The panel owns a transparent margin for the self-drawn card shadow, so
    /// window frames and card frames differ by `shadowInset`.
    static func windowFrame(forCardFrame card: CGRect) -> CGRect {
        CGRect(
            x: card.minX - shadowInset.left,
            y: card.minY - shadowInset.bottom,
            width: card.width + shadowInset.left + shadowInset.right,
            height: card.height + shadowInset.top + shadowInset.bottom
        )
    }

    static func cardFrame(forWindowFrame window: CGRect) -> CGRect {
        CGRect(
            x: window.minX + shadowInset.left,
            y: window.minY + shadowInset.bottom,
            width: window.width - shadowInset.left - shadowInset.right,
            height: window.height - shadowInset.top - shadowInset.bottom
        )
    }

    var noteID: String = ""
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        if let onEscape {
            onEscape()
            return
        }
        super.cancelOperation(sender)
    }

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        minSize = Self.minWindowSize
        isOpaque = false
        backgroundColor = .clear
        // The transparent borderless panel's window shadow draws a hard rim
        // around the rounded card, the same way it did for the hover preview.
        // The card draws its own soft shadow inside `shadowInset` instead.
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
}

// MARK: - Pinned resize

enum PinnedResizeEdge {
    case top, bottom, left, right
    case topLeft, topRight, bottomLeft, bottomRight

    var movesLeft: Bool { self == .left || self == .topLeft || self == .bottomLeft }
    var movesRight: Bool { self == .right || self == .topRight || self == .bottomRight }
    var movesBottom: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }
    var movesTop: Bool { self == .top || self == .topLeft || self == .topRight }

    /// The corner bands are only `edgeThickness` tall so they stay clear of
    /// the footer controls; the horizontal corner grab area is `cornerWidth`.
    static func edge(
        at point: CGPoint,
        in card: CGRect,
        edgeThickness: CGFloat = 6,
        cornerWidth: CGFloat = 12
    ) -> PinnedResizeEdge? {
        guard card.contains(point) else { return nil }
        let nearLeft = point.x <= card.minX + edgeThickness
        let nearRight = point.x >= card.maxX - edgeThickness
        let nearTop = point.y <= card.minY + edgeThickness
        let nearBottom = point.y >= card.maxY - edgeThickness
        let cornerLeft = point.x <= card.minX + cornerWidth
        let cornerRight = point.x >= card.maxX - cornerWidth
        if cornerLeft && nearTop { return .topLeft }
        if cornerRight && nearTop { return .topRight }
        if cornerLeft && nearBottom { return .bottomLeft }
        if cornerRight && nearBottom { return .bottomRight }
        if nearLeft { return .left }
        if nearRight { return .right }
        if nearTop { return .top }
        if nearBottom { return .bottom }
        return nil
    }

    func resizedFrame(
        _ frame: CGRect,
        delta: CGSize,
        minSize: CGSize
    ) -> CGRect {
        var minX = frame.minX
        var maxX = frame.maxX
        var minY = frame.minY
        var maxY = frame.maxY

        if movesLeft { minX += delta.width }
        if movesRight { maxX += delta.width }
        if movesBottom { minY += delta.height }
        if movesTop { maxY += delta.height }

        if maxX - minX < minSize.width {
            if movesLeft { minX = maxX - minSize.width }
            else { maxX = minX + minSize.width }
        }
        if maxY - minY < minSize.height {
            if movesBottom { minY = maxY - minSize.height }
            else { maxY = minY + minSize.height }
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

@available(macOS 15.0, *)
final class PinnedResizeHandleView: NSView {
    weak var panel: PinnedNotePanel?
    var onResizeEnd: (() -> Void)?

    private var activeEdge: PinnedResizeEdge?
    private var initialFrame: CGRect = .zero
    private var initialMouse: NSPoint = .zero
    private let edgeThickness: CGFloat = 6
    private let cornerWidth: CGFloat = 12

    override var isFlipped: Bool { true }

    private var cardRect: CGRect {
        let inset = PinnedNotePanel.shadowInset
        return CGRect(
            x: bounds.minX + inset.left,
            y: bounds.minY + inset.top,
            width: bounds.width - inset.left - inset.right,
            height: bounds.height - inset.top - inset.bottom
        )
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        return edge(at: local) != nil ? self : nil
    }

    override func resetCursorRects() {
        let card = cardRect
        let t = edgeThickness
        let c = cornerWidth
        addCursorRect(
            CGRect(x: card.minX, y: card.minY, width: c, height: t),
            cursor: cursor(for: .topLeft)
        )
        addCursorRect(
            CGRect(x: card.maxX - c, y: card.minY, width: c, height: t),
            cursor: cursor(for: .topRight)
        )
        addCursorRect(
            CGRect(x: card.minX, y: card.maxY - t, width: c, height: t),
            cursor: cursor(for: .bottomLeft)
        )
        addCursorRect(
            CGRect(x: card.maxX - c, y: card.maxY - t, width: c, height: t),
            cursor: cursor(for: .bottomRight)
        )
        addCursorRect(
            CGRect(x: card.minX + c, y: card.minY, width: card.width - 2 * c, height: t),
            cursor: cursor(for: .top)
        )
        addCursorRect(
            CGRect(x: card.minX + c, y: card.maxY - t, width: card.width - 2 * c, height: t),
            cursor: cursor(for: .bottom)
        )
        addCursorRect(
            CGRect(x: card.minX, y: card.minY + t, width: t, height: card.height - 2 * t),
            cursor: cursor(for: .left)
        )
        addCursorRect(
            CGRect(x: card.maxX - t, y: card.minY + t, width: t, height: card.height - 2 * t),
            cursor: cursor(for: .right)
        )
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel,
              let edge = edge(at: convert(event.locationInWindow, from: nil)) else { return }
        activeEdge = edge
        initialFrame = panel.frame
        initialMouse = NSEvent.mouseLocation
        panel.makeKey()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel, let activeEdge else { return }
        let current = NSEvent.mouseLocation
        let delta = CGSize(
            width: current.x - initialMouse.x,
            height: current.y - initialMouse.y
        )
        panel.setFrame(
            activeEdge.resizedFrame(initialFrame, delta: delta, minSize: panel.minSize),
            display: true
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard activeEdge != nil else { return }
        activeEdge = nil
        onResizeEnd?()
    }

    private func edge(at point: NSPoint) -> PinnedResizeEdge? {
        PinnedResizeEdge.edge(
            at: point,
            in: cardRect,
            edgeThickness: edgeThickness,
            cornerWidth: cornerWidth
        )
    }

    private func cursor(for edge: PinnedResizeEdge) -> NSCursor {
        let position: NSCursor.FrameResizePosition
        switch edge {
        case .top: position = .top
        case .bottom: position = .bottom
        case .left: position = .left
        case .right: position = .right
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        case .bottomLeft: position = .bottomLeft
        case .bottomRight: position = .bottomRight
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }
}

@available(macOS 15.0, *)
struct PinnedNoteView: View {
    let noteID: String
    @ObservedObject var store: StickyNotesStore
    @ObservedObject var model: PinnedNoteModel
    let onUnpin: () -> Void
    let onNewNote: () -> Void
    let onDelete: () -> Void
    let onClose: () -> Void
    var onArchive: () -> Void = {}
    var onOpenLibrary: () -> Void = {}
    var onModalPanelVisibilityChanged: (Bool) -> Void = { _ in }

    private var note: StickyNote? {
        if let live = store.note(id: noteID) { return live }
        // Keep showing the note during its 10-second undo window.
        if let pending = store.pendingUndo, pending.note.id == noteID {
            return pending.note
        }
        return nil
    }

    var body: some View {
        if let note {
            StickyNoteCardView(
                noteID: noteID,
                store: store,
                isFinding: $model.isFinding,
                autofocus: true,
                showsSpine: false,
                showsHeader: true,
                showsShadow: false,
                isDraggableHeader: true,
                showsCloseButton: true,
                actions: StickyNoteCardActions(
                    onPinToggle: onUnpin,
                    onArchive: onArchive,
                    onNewNote: onNewNote,
                    onDeleteNote: onDelete,
                    onOpenLibrary: onOpenLibrary,
                    onClose: onClose,
                    onModalPanelVisibilityChanged: onModalPanelVisibilityChanged
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(note.palette.paper)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.14), lineWidth: 1)
            )
            .shadow(
                color: .black.opacity(0.24),
                radius: StickyNotesDeckLayout.cardShadowRadius,
                y: StickyNotesDeckLayout.cardShadowY
            )
            .padding(EdgeInsets(
                top: PinnedNotePanel.shadowInset.top,
                leading: PinnedNotePanel.shadowInset.left,
                bottom: PinnedNotePanel.shadowInset.bottom,
                trailing: PinnedNotePanel.shadowInset.right
            ))
        }
    }
}

// MARK: - Pinned manager

@available(macOS 15.0, *)
final class PinnedNoteManager: NSObject, NSWindowDelegate {
    static let maximumPanels = 8

    /// A panel survives a pending undo deletion (so the note can come back in
    /// place) but must disappear once the note is archived or permanently gone.
    static func shouldDismiss(
        panelID: String,
        note: StickyNote?,
        pendingUndoID: String?
    ) -> Bool {
        guard let note else { return pendingUndoID != panelID }
        return note.archived
    }

    private static var cache: [String: PinnedNoteManager] = [:]

    static func shared(for storageDir: URL) -> PinnedNoteManager {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let manager = PinnedNoteManager()
        cache[key] = manager
        return manager
    }

    private var panels: [String: PinnedNotePanel] = [:]
    private var models: [String: PinnedNoteModel] = [:]
    private var store: StickyNotesStore?
    private var observation: AnyCancellable?
    private(set) var isHidden = false

    var pinnedCount: Int { panels.count }

    var visibleFrames: [CGRect] {
        panels.values.filter(\.isVisible).map {
            PinnedNotePanel.cardFrame(forWindowFrame: $0.frame)
        }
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
        size: CGSize,
        level: NSWindow.Level = .floating
    ) {
        self.store = store
        observe(store)
        if let existing = panels[noteID] {
            existing.level = level
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        guard panels.count < Self.maximumPanels else { return }

        let frame = CGRect(origin: origin, size: size)
        let model = PinnedNoteModel()
        models[noteID] = model
        let panel = PinnedNotePanel(
            contentRect: PinnedNotePanel.windowFrame(forCardFrame: frame)
        )
        panel.noteID = noteID
        panel.level = level
        panel.delegate = self
        panel.onEscape = { [weak self, weak model] in
            guard let self, let model else { return }
            switch PinnedEscapePolicy.action(isFinding: model.isFinding) {
            case .closeFind:
                model.isFinding = false
            case .dismiss:
                self.dismiss(noteID)
            }
        }
        let container = NSView(frame: NSRect(origin: .zero, size: panel.frame.size))
        container.autoresizingMask = [.width, .height]

        let hosting = NSHostingView(rootView: PinnedNoteView(
            noteID: noteID,
            store: store,
            model: model,
            onUnpin: { [weak self] in self?.dismiss(noteID) },
            onNewNote: { [weak self] in self?.createPinnedNote(store: store) },
            onDelete: { [weak self] in
                store.softDelete(id: noteID)
                self?.dismiss(noteID)
            },
            onClose: { [weak self] in self?.dismiss(noteID) },
            onArchive: { [weak self] in
                store.setArchived(true, id: noteID)
                self?.dismiss(noteID)
            },
            onOpenLibrary: {
                // Open directly from the manager so the button keeps working
                // across ToolRegistry.reload() without a tool-owned closure.
                StickyNotesLibraryWindow.shared(for: store.storageDir).show(
                    mode: .all,
                    store: store
                )
            },
            onModalPanelVisibilityChanged: { [weak panel] visible in
                panel?.level = visible ? .normal : level
            }
        ))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        let handles = PinnedResizeHandleView(frame: container.bounds)
        handles.autoresizingMask = [.width, .height]
        handles.panel = panel
        handles.onResizeEnd = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.persistFrame(for: panel)
        }
        container.addSubview(handles)

        panel.contentView = container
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
        let note = store.create()
        let size = CGSize(
            width: note.pinnedWidth ?? StickyNotesDeckLayout.defaultPinnedSize.width,
            height: note.pinnedHeight ?? StickyNotesDeckLayout.defaultPinnedSize.height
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

    /// Panels outlive `ToolRegistry.reload()`, so they observe the store rather
    /// than relying on whichever tool instance opened them.
    private func observe(_ store: StickyNotesStore) {
        guard observation == nil else { return }
        observation = store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                DispatchQueue.main.async { self.reconcile(with: store) }
            }
    }

    private func reconcile(with store: StickyNotesStore) {
        let pendingID = store.pendingUndo?.note.id
        for id in Array(panels.keys) {
            if Self.shouldDismiss(
                panelID: id,
                note: store.note(id: id),
                pendingUndoID: pendingID
            ) {
                dismiss(id)
            }
        }
    }

    func dismiss(_ noteID: String) {
        models.removeValue(forKey: noteID)
        guard let panel = panels.removeValue(forKey: noteID) else { return }
        store?.setPinned(false, id: noteID)
        StickyNoteTipController.shared.hideAll()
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
        StickyNoteTipController.shared.hideAll()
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
        store?.updatePinnedFrame(
            id: panel.noteID,
            frame: PinnedNotePanel.cardFrame(forWindowFrame: panel.frame)
        )
    }
}

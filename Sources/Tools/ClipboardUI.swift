import SwiftUI
import AppKit

// Portions adapted from Maccy (https://github.com/p0deje/Maccy),
// Copyright (c) 2025 Alex Rodionov, MIT License. See THIRD_PARTY_NOTICES.md.
//
// Trimmed for KuroCat: NSGlassEffectView, PasteStack, ItemEditor, About/Quit
// footer rows and multi-select drag reordering removed; `NSVisualEffectView`
// is used for every macOS version and all strings go through `L(_:_:_:)`.

@available(macOS 14.0, *)
enum ClipboardPanelLayout {
    static let minimumContentWidth: CGFloat = 280
    static let minimumHeight: CGFloat = 220
    static let chromeHeight: CGFloat = 118
    static let rowHeight: CGFloat = 26

    static func minimumWindowSize(previewOpen: Bool, previewWidth: CGFloat) -> NSSize {
        NSSize(
            width: minimumContentWidth + (previewOpen ? previewWidth : 0),
            height: minimumHeight
        )
    }

    static func storedWindowSize(
        from panelSize: CGSize,
        previewOpen: Bool,
        previewWidth: CGFloat
    ) -> CGSize {
        CGSize(
            width: max(minimumContentWidth, panelSize.width - (previewOpen ? previewWidth : 0)),
            height: max(minimumHeight, panelSize.height)
        )
    }

    static func searchHeight(rowCount: Int, storedHeight: CGFloat) -> CGFloat {
        let content = chromeHeight + CGFloat(max(0, rowCount)) * rowHeight
        return min(max(minimumHeight, storedHeight), max(minimumHeight, content))
    }

    static func frameKeepingTop(_ frame: CGRect, newHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: frame.maxY - newHeight, width: frame.width, height: newHeight)
    }

    /// Places the panel beside the rail button, or near the cursor, always
    /// clamped inside the screen's visible frame.
    static func frame(
        size: CGSize,
        anchorRect: CGRect?,
        cursorPoint: CGPoint?,
        visibleFrame: CGRect
    ) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        var origin: CGPoint

        if let anchorRect {
            let rightX = anchorRect.maxX + 10
            let leftX = anchorRect.minX - size.width - 10
            origin = CGPoint(
                x: rightX + size.width <= bounds.maxX ? rightX : leftX,
                y: anchorRect.midY - size.height / 2
            )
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

        origin.x = min(max(origin.x, bounds.minX), max(bounds.minX, bounds.maxX - size.width))
        origin.y = min(max(origin.y, bounds.minY), max(bounds.minY, bounds.maxY - size.height))
        return CGRect(origin: origin, size: size)
    }

    /// Expands the whole panel by the preview width instead of squeezing the
    /// history list. A left-side preview grows the window leftwards.
    static func slideoutFrame(
        baseFrame: CGRect,
        previewWidth: CGFloat,
        placement: ClipboardSlideoutPlacement,
        visibleFrame: CGRect
    ) -> CGRect {
        var frame = baseFrame
        frame.size.width += previewWidth
        if placement == .left {
            frame.origin.x -= previewWidth
        }
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        frame.origin.x = min(
            max(frame.origin.x, bounds.minX),
            max(bounds.minX, bounds.maxX - frame.width)
        )
        return frame
    }
}

@available(macOS 14.0, *)
struct ClipboardResizeTracker {
    private(set) var programmaticDepth = 0
    private(set) var isProgrammaticResize = false

    mutating func beginProgrammaticAnimation() {
        programmaticDepth += 1
    }

    mutating func endProgrammaticAnimation() {
        programmaticDepth = max(0, programmaticDepth - 1)
    }

    /// Returns whether the delegate should notify the tool that a resize began.
    mutating func willStartLiveResize() -> Bool {
        isProgrammaticResize = programmaticDepth > 0
        return !isProgrammaticResize
    }

    /// Returns whether the end of a resize should persist the new size.
    mutating func didEndLiveResize() -> Bool {
        let shouldPersist = !isProgrammaticResize
        isProgrammaticResize = false
        return shouldPersist
    }
}

@available(macOS 14.0, *)
enum ClipboardSlideoutIcon {
    static func systemName(isOpen: Bool, placement: ClipboardSlideoutPlacement) -> String {
        placement == .left ? "sidebar.left" : "sidebar.right"
    }
}

@available(macOS 14.0, *)
struct ClipboardVisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = .popover
        view.blendingMode = .behindWindow
    }
}

@available(macOS 14.0, *)
struct ClipboardContentView: View {
    @ObservedObject var model: ClipboardPopupViewModel
    let onActivate: (ClipboardItemViewModel) -> Void
    let onOpenSettings: () -> Void
    let onTogglePause: () -> Void

    @FocusState private var searchFocused: Bool
    @State private var didFocus = false

    private let cornerRadius: CGFloat = 12

    var body: some View {
        ZStack {
            ClipboardVisualEffectView()

            VStack(spacing: 0) {
                if model.isPaused {
                    pausedBanner
                }

                header
                Divider().opacity(0.35)

                HStack(spacing: 0) {
                    if model.slideout.isOpen, model.slideout.placement == .left {
                        slideoutPreview
                        Divider().opacity(0.35)
                        historyList
                    } else {
                        historyList
                        if model.slideout.isOpen {
                            Divider().opacity(0.35)
                            slideoutPreview
                        }
                    }
                }

                if let message = model.clearConfirmationMessage {
                    confirmationBar(message)
                }

                Divider().opacity(0.35)
                footer
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        )
        .onAppear {
            guard !didFocus else { return }
            didFocus = true
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var pausedBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "pause.circle.fill")
            Text(L("已暂停记录", "Recording paused", "Запись приостановлена"))
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Button(L("点击恢复", "Resume", "Продолжить")) {
                onTogglePause()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Color.yellow.opacity(0.28))
    }

    private var header: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .opacity(0.65)
                TextField(
                    L("搜索剪贴板历史…", "Search clipboard history…", "Поиск по истории…"),
                    text: $model.searchQuery
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .disableAutocorrection(true)

                if !model.searchQuery.isEmpty {
                    Button {
                        model.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .opacity(0.7)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )

            Button {
                model.slideout.manualToggle()
            } label: {
                Image(systemName: ClipboardSlideoutIcon.systemName(
                    isOpen: model.slideout.isOpen,
                    placement: model.slideout.placement
                ))
                    .font(.system(size: 12))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 5)
    }

    @ViewBuilder
    private var slideoutPreview: some View {
        ClipboardSlideoutPreviewView(model: model)
            .frame(width: model.slideout.width)
    }

    private var historyList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    if model.pinTo == .top {
                        pinnedSection
                        if !model.pinnedItems.isEmpty, !model.unpinnedItems.isEmpty {
                            sectionDivider
                        }
                        unpinnedSection
                    } else {
                        unpinnedSection
                        if !model.pinnedItems.isEmpty, !model.unpinnedItems.isEmpty {
                            sectionDivider
                        }
                        pinnedSection
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .onChange(of: model.selectionScrollTarget) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
                model.clearScrollTarget()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var pinnedSection: some View {
        ForEach(model.pinnedItems) { item in
            row(item)
        }
    }

    @ViewBuilder
    private var unpinnedSection: some View {
        ForEach(model.unpinnedItems) { item in
            row(item)
        }
    }

    private var sectionDivider: some View {
        Divider()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
    }

    private func row(_ item: ClipboardItemViewModel) -> some View {
        ClipboardHistoryRowView(
            model: item,
            isSelected: model.selectedID == item.id,
            pasteByDefault: model.pasteByDefault,
            modifierFlags: model.modifierFlags,
            onHover: { point in
                model.hoverSelect(id: item.id, screenPoint: point)
            },
            onActivate: { onActivate(item) }
        )
        .id(item.id)
    }

    private func confirmationBar(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text(message)
                .font(.system(size: 11))
                .lineLimit(2)
            Toggle(isOn: $model.suppressClearAlertNextTime) {
                Text(L("不再提示", "Don't ask again", "Не спрашивать снова"))
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            Spacer()
            Button(L("取消", "Cancel", "Отмена")) {
                model.cancelPendingClear()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            Button(L("清空", "Clear", "Очистить")) {
                model.confirmPendingClear()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.red)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color.red.opacity(0.08))
    }

    private var footer: some View {
        let clearAll = model.modifierFlags.contains(.shift)
        return HStack(spacing: 12) {
            Button(clearAll
                ? L("清空全部", "Clear All", "Очистить всё")
                : L("清空未置顶", "Clear Unpinned", "Очистить незакреплённое")
            ) {
                _ = model.handleKeyChord(clearAll ? .clearAll : .clearUnpinned, modifiers: [])
            }
            .buttonStyle(.plain)

            Button(model.isPaused
                ? L("恢复记录", "Resume", "Продолжить")
                : L("暂停记录", "Pause", "Пауза")
            ) {
                onTogglePause()
            }
            .buttonStyle(.plain)

            Spacer()

            Button(L("设置…", "Settings…", "Настройки…")) {
                onOpenSettings()
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 32)
    }
}

@available(macOS 14.0, *)
private struct ClipboardHistoryRowView: View {
    @ObservedObject var model: ClipboardItemViewModel
    let isSelected: Bool
    let pasteByDefault: Bool
    let modifierFlags: NSEvent.ModifierFlags
    let onHover: (CGPoint) -> Void
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 6) {
                if let icon = model.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 15, height: 15)
                }

                if let thumbnail = model.thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 42, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                } else if let swatch = model.hexSwatch {
                    Image(nsImage: swatch)
                        .resizable()
                        .frame(width: 12, height: 12)
                        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5)
                        )
                }

                Text(model.attributedTitle ?? AttributedString(model.title))
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                if let shortcut = model.shortcutLabel, !shortcut.isEmpty {
                    HStack(spacing: 2) {
                        if model.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8))
                        }
                        Text(ClipboardShortcutBadge.symbols(
                            key: shortcut,
                            modifiers: modifierFlags,
                            pasteByDefault: pasteByDefault
                        ))
                        .font(.system(size: 9.5, weight: .medium))
                    }
                    .opacity(isSelected ? 0.9 : 0.55)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(
            isSelected
                ? Color.accentColor.opacity(0.82)
                : Color.clear,
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .onAppear { model.ensureThumbnail() }
        .onContinuousHover { phase in
            if case .active = phase {
                onHover(NSEvent.mouseLocation)
            }
        }
    }
}

@available(macOS 14.0, *)
enum ClipboardPreview {
    static let largeTextThreshold = 1_000

    static func usesLargeText(_ text: String) -> Bool {
        text.utf8.count >= largeTextThreshold
    }
}

@available(macOS 14.0, *)
struct ClipboardLargeTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 11.5)
        textView.textColor = .labelColor
        textView.textContainerInset = .zero
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.string = text

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
    }
}

@available(macOS 14.0, *)
struct ClipboardSlideoutPreviewView: View {
    @ObservedObject var model: ClipboardPopupViewModel

    private var selected: ClipboardItemViewModel? { model.selectedViewModel }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selected {
                if selected.hasImage, let image = selected.previewImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else if ClipboardPreview.usesLargeText(selected.previewText) {
                    ClipboardLargeTextView(text: selected.previewText)
                } else {
                    ScrollView {
                        Text(selected.previewText)
                            .font(.system(size: 11.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }

                Spacer(minLength: 0)
                Divider()
                metadata(selected)
            } else {
                Spacer()
                Text(L("选择一条记录以预览", "Select an item to preview", "Выберите запись для просмотра"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func metadata(_ item: ClipboardItemViewModel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let application = item.applicationName {
                HStack(spacing: 4) {
                    Text(L("来源", "Application", "Источник"))
                    if let icon = item.appIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 11, height: 11)
                    }
                    Text(application)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if let size = item.imagePixelSize {
                metadataRow(
                    L("尺寸", "Dimensions", "Размер"),
                    "\(Int(size.width))×\(Int(size.height))"
                )
            }
            if let bytes = item.formattedByteSize {
                metadataRow(L("大小", "Size", "Объём"), bytes)
            }
            metadataRow(L("首次", "First copy", "Первое копирование"), formatted(item.item.firstCopiedAt))
            metadataRow(L("末次", "Last copy", "Последнее копирование"), formatted(item.item.lastCopiedAt))
            metadataRow(
                L("复制次数", "Copies", "Копий"),
                String(item.item.numberOfCopies)
            )
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
            Text(value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func formatted(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

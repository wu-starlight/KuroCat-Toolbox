import AppKit
import Combine

// Portions adapted from Maccy (https://github.com/p0deje/Maccy),
// Copyright (c) 2025 Alex Rodionov, MIT License. See THIRD_PARTY_NOTICES.md.
//
// Trimmed for KuroCat: `@Observable` replaced with `ObservableObject` +
// `@Published`, Sauce/KeyboardShortcuts replaced with direct key-code matching,
// and PasteStack / multi-selection / manual reordering removed.

@available(macOS 14.0, *)
enum ClipboardItemAction: Equatable {
    case unknown
    case copy
    case paste
    case copyWithoutFormatting
    case pasteWithoutFormatting

    /// Scheme 3 action matrix from the approved design (§5.6).
    static func resolve(
        modifiers: NSEvent.ModifierFlags,
        pasteByDefault: Bool
    ) -> ClipboardItemAction {
        let flags = modifiers
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])

        if pasteByDefault {
            if flags.isEmpty || flags == .command { return .paste }
            if flags == .option { return .copy }
            if flags == [.command, .shift] { return .pasteWithoutFormatting }
            if flags == [.option, .shift] { return .copyWithoutFormatting }
            return .unknown
        }

        if flags.isEmpty || flags == .command { return .copy }
        if flags == .option { return .paste }
        if flags == [.option, .shift] { return .pasteWithoutFormatting }
        return .unknown
    }
}

@available(macOS 14.0, *)
enum ClipboardKeyChord: Equatable {
    case moveNext
    case movePrevious
    case moveFirst
    case moveLast
    case select
    case pinOrUnpin
    case deleteItem
    case clearUnpinned
    case clearAll
    case togglePreview
    case togglePause
    case openSettings
    case clearSearch
    case deleteSearchCharacter
    case deleteLastWordFromSearch
    case close
    case quickSelect(String)
    case unknown

    static func match(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags
    ) -> ClipboardKeyChord {
        let flags = modifiers
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let character = charactersIgnoringModifiers?.lowercased()

        if keyCode == 53 { return .close }
        if keyCode == 36 || keyCode == 76 { return .select }

        if keyCode == 51 {
            if flags == [.option, .command, .shift] { return .clearAll }
            if flags == [.option, .command] { return .clearUnpinned }
            if flags == .option { return .deleteItem }
        }

        if keyCode == 32 && flags == .control { return .clearSearch }
        if keyCode == 4 && flags == .control { return .deleteSearchCharacter }
        if keyCode == 13 && flags == .control { return .deleteLastWordFromSearch }
        if keyCode == 49 && (flags == .control || flags == .option) { return .togglePreview }

        if keyCode == 125 && flags.isEmpty { return .moveNext }
        if flags == .control && (keyCode == 45 || keyCode == 38) { return .moveNext }
        if keyCode == 126 && flags.isEmpty { return .movePrevious }
        if flags == .control && (keyCode == 35 || keyCode == 40) { return .movePrevious }

        if keyCode == 116 || keyCode == 115 { return .moveFirst }
        if keyCode == 121 || keyCode == 119 { return .moveLast }
        if keyCode == 126 && (flags.contains(.command) || flags.contains(.option)) { return .moveFirst }
        if keyCode == 125 && (flags.contains(.command) || flags.contains(.option)) { return .moveLast }

        // Check ⌥⌘P before ⌥P so pause wins over pin.
        if keyCode == 35 && flags == [.option, .command] { return .togglePause }
        if keyCode == 35 && flags == .option { return .pinOrUnpin }
        if keyCode == 43 && flags == .command { return .openSettings }

        if ClipboardQuickKey.isQuickSelectModifierSet(flags) {
            if let base = ClipboardQuickKey.baseCharacter(forKeyCode: keyCode) {
                return .quickSelect(base)
            }
            if let character, character.count == 1,
               ClipboardHistoryItem.supportedPins.contains(character) {
                return .quickSelect(character)
            }
        }

        return .unknown
    }
}

@available(macOS 14.0, *)
enum ClipboardQuickSelect {
    static func shouldConsume(
        itemFound: Bool,
        modifiers: NSEvent.ModifierFlags,
        pasteByDefault: Bool
    ) -> Bool {
        guard itemFound else { return false }
        return ClipboardItemAction.resolve(
            modifiers: modifiers,
            pasteByDefault: pasteByDefault
        ) != .unknown
    }
}

@available(macOS 14.0, *)
enum ClipboardKeyInterception {
    /// A chord is only swallowed when it is both recognized and handled. This
    /// lets ⌘V / ⌘A / ⌘C / ⌘Z reach the search field when no pin matches.
    static func consume(chord: ClipboardKeyChord, handled: Bool) -> Bool {
        guard chord != .unknown else { return false }
        return handled
    }
}

@available(macOS 14.0, *)
enum ClipboardHoverSelection {
    static func shouldTakeSelection(isKeyboardNavigating: Bool, pointerMoved: Bool) -> Bool {
        pointerMoved || !isKeyboardNavigating
    }
}

@available(macOS 14.0, *)
enum ClipboardMoveDirection {
    case next
    case previous
    case first
    case last
}

@available(macOS 14.0, *)
enum ClipboardSlideoutPlacement: Equatable {
    case left
    case right
}

@available(macOS 14.0, *)
final class ClipboardSlideoutController: ObservableObject {
    @Published var isOpen = false
    @Published var placement: ClipboardSlideoutPlacement = .right
    @Published var width: CGFloat = 300
    @Published private(set) var autoOpenSuppressed = false

    private var autoOpenWorkItem: DispatchWorkItem?

    var shouldAutoOpen: Bool { !isOpen && !autoOpenSuppressed }

    func toggle() {
        manualToggle()
    }

    func manualToggle() {
        if isOpen {
            autoOpenSuppressed = true
        } else {
            autoOpenSuppressed = false
        }
        isOpen ? close() : open()
    }

    func resetAutoOpenSuppression() {
        autoOpenSuppressed = false
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
    }

    func close() {
        cancelAutoOpen()
        isOpen = false
    }

    func scheduleAutoOpen(delay: TimeInterval) {
        cancelAutoOpen()
        guard shouldAutoOpen else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shouldAutoOpen else { return }
            self.isOpen = true
        }
        autoOpenWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func cancelAutoOpen() {
        autoOpenWorkItem?.cancel()
        autoOpenWorkItem = nil
    }

    static func computePlacement(
        panelFrame: CGRect,
        slideoutWidth: CGFloat,
        visibleFrame: CGRect
    ) -> ClipboardSlideoutPlacement {
        panelFrame.maxX + slideoutWidth <= visibleFrame.maxX ? .right : .left
    }
}

@available(macOS 14.0, *)
final class ClipboardApplicationIconCache {
    static let shared = ClipboardApplicationIconCache()

    private var cache: [String: NSImage] = [:]
    private var nameCache: [String: String] = [:]

    func icon(for bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier else { return nil }
        if let cached = cache[bundleIdentifier] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleIdentifier] = icon
        return icon
    }

    func name(for bundleIdentifier: String?) -> String? {
        guard let bundleIdentifier else { return nil }
        if let cached = nameCache[bundleIdentifier] { return cached }
        let resolved = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: bundleIdentifier)
            .map { FileManager.default.displayName(atPath: $0.path) }
            ?? bundleIdentifier
        nameCache[bundleIdentifier] = resolved
        return resolved
    }
}

@available(macOS 14.0, *)
final class ClipboardItemViewModel: Identifiable, ObservableObject {
    let item: ClipboardHistoryItem
    private let dataLoader: (ClipboardContentRecord) -> Data?

    @Published private(set) var thumbnail: NSImage?
    var attributedTitle: AttributedString?
    var shortcuts: [String] = []

    init(item: ClipboardHistoryItem, dataLoader: @escaping (ClipboardContentRecord) -> Data?) {
        self.item = item
        self.dataLoader = dataLoader
    }

    var id: String { item.id }
    var title: String { item.title }
    var hasImage: Bool { item.hasImage }
    var hasPlainText: Bool { item.hasPlainText }
    var hasRichText: Bool { item.hasRichText }
    var shortcutLabel: String? { shortcuts.first }
    var isPinned: Bool { item.pin != nil }

    var appIcon: NSImage? {
        ClipboardApplicationIconCache.shared.icon(for: item.application)
    }

    var applicationName: String? {
        ClipboardApplicationIconCache.shared.name(for: item.application)
    }

    var hexSwatch: NSImage? {
        ClipboardColorImage.swatch(for: item.title)
    }

    var formattedByteSize: String? {
        guard let data = item.imageData(dataLoader: dataLoader) else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }

    var previewText: String {
        item.previewableText(dataLoader: dataLoader)
    }

    var previewImage: NSImage? {
        item.decodedImage(dataLoader: dataLoader)
    }

    var imagePixelSize: CGSize? {
        guard let image = item.decodedImage(dataLoader: dataLoader) else { return nil }
        if let rep = image.representations.first {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    func ensureThumbnail() {
        guard thumbnail == nil, item.hasImage else { return }
        guard let image = item.decodedImage(dataLoader: dataLoader) else { return }
        thumbnail = image.kuroResized(to: NSSize(width: 340, height: 40))
    }

    func highlight(query: String, ranges: [Range<String.Index>]) {
        guard !query.isEmpty, !title.isEmpty else {
            attributedTitle = nil
            return
        }
        var attributed = AttributedString(title)
        for range in ranges {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else {
                continue
            }
            attributed[lower..<upper].backgroundColor = .findHighlightColor
            attributed[lower..<upper].foregroundColor = .black
        }
        attributedTitle = attributed
    }
}

@available(macOS 14.0, *)
final class ClipboardPopupViewModel: ObservableObject {
    @Published var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            if searchQuery.isEmpty {
                cancelPendingSearch()
                refresh()
                searchVersion += 1
            } else {
                scheduleSearchRefresh()
            }
        }
    }
    @Published var selectedID: String?
    @Published var selectionScrollTarget: String?
    @Published var isKeyboardNavigating = false
    @Published private(set) var visibleItemCount = 0
    @Published private(set) var searchVersion = 0
    private var lastHoverPoint: CGPoint?
    @Published private(set) var pinnedItems: [ClipboardItemViewModel] = []
    @Published private(set) var unpinnedItems: [ClipboardItemViewModel] = []
    @Published var modifierFlags: NSEvent.ModifierFlags = []
    @Published var isPaused = false
    @Published var pendingClearAll: Bool?

    let slideout = ClipboardSlideoutController()
    var searchMode: ClipboardSearchMode
    var sortBy: ClipboardSortMode
    var pinTo: ClipboardPinPosition
    let pasteByDefault: Bool
    var suppressClearAlert: Bool {
        didSet {
            guard suppressClearAlert != oldValue else { return }
            onSuppressClearAlertChanged?(suppressClearAlert)
        }
    }
    var suppressClearAlertNextTime = false

    var onSelect: ((ClipboardItemViewModel, NSEvent.ModifierFlags) -> Void)?
    var onRequestClose: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onSuppressClearAlertChanged: ((Bool) -> Void)?

    private let store: ClipboardStore
    private var allModels: [ClipboardItemViewModel] = []
    private var cancellables = Set<AnyCancellable>()
    static let searchDebounceInterval: TimeInterval = 0.15
    private var searchWorkItem: DispatchWorkItem?

    init(
        store: ClipboardStore,
        options: ClipboardOptions,
        pasteByDefault: Bool = false,
        sortBy: ClipboardSortMode? = nil,
        pinTo: ClipboardPinPosition? = nil,
        suppressClearAlert: Bool = false
    ) {
        self.store = store
        self.pasteByDefault = pasteByDefault
        self.searchMode = options.searchMode
        self.sortBy = sortBy ?? options.sortBy
        self.pinTo = pinTo ?? options.pinTo
        self.suppressClearAlert = suppressClearAlert
        store.loadIfNeeded()
        // The slideout is a nested ObservableObject; forward its changes so the
        // parent SwiftUI view re-renders when preview opens or closes.
        slideout.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        refresh()
    }

    var orderedItemIDs: [String] {
        let ordered = pinTo == .top
            ? pinnedItems + unpinnedItems
            : unpinnedItems + pinnedItems
        return ordered.map(\.id)
    }

    var selectedViewModel: ClipboardItemViewModel? {
        guard let selectedID else { return nil }
        return allModels.first { $0.id == selectedID }
    }

    var clearConfirmationMessage: String? {
        guard let pendingClearAll else { return nil }
        return pendingClearAll
            ? L("清空全部剪贴板历史？", "Clear all clipboard history?", "Очистить всю историю буфера?")
            : L("清空未置顶的剪贴板历史？", "Clear unpinned clipboard history?", "Очистить незакреплённую историю?")
    }

    func refresh() {
        store.loadIfNeeded()
        let ordered = ClipboardSorter.sort(
            store.items,
            pinOrder: store.pinOrder,
            by: sortBy,
            pinTo: pinTo
        )

        var matchedIDs: Set<String>?
        var rangesByID: [String: [Range<String.Index>]] = [:]
        if !searchQuery.isEmpty {
            let matches = ClipboardSearch.search(
                query: searchQuery,
                mode: searchMode,
                items: ordered.map { (id: $0.id, title: $0.title) }
            )
            matchedIDs = Set(matches.map(\.itemID))
            for match in matches {
                rangesByID[match.itemID] = match.ranges
            }
        }

        let visible = matchedIDs.map { ids in ordered.filter { ids.contains($0.id) } } ?? ordered
        let existingModels = Dictionary(uniqueKeysWithValues: allModels.map { ($0.id, $0) })
        var models: [ClipboardItemViewModel] = []
        var pinned: [ClipboardItemViewModel] = []
        var unpinned: [ClipboardItemViewModel] = []
        var shortcutIndex = 1

        for item in visible {
            // Reuse the view model so its decoded thumbnail and highlight state
            // survive query changes and live history updates.
            let model = existingModels[item.id]
                ?? ClipboardItemViewModel(item: item, dataLoader: store.data(for:))
            if item.pin != nil {
                model.shortcuts = [item.pin ?? ""]
                pinned.append(model)
            } else {
                model.shortcuts = shortcutIndex <= 9 ? [String(shortcutIndex)] : []
                shortcutIndex += 1
                unpinned.append(model)
            }
            model.highlight(query: searchQuery, ranges: rangesByID[item.id] ?? [])
            models.append(model)
        }

        allModels = models
        pinnedItems = pinned
        unpinnedItems = unpinned
        visibleItemCount = visible.count

        if let selectedID, visible.contains(where: { $0.id == selectedID }) {
            // Keep the current selection.
        } else {
            selectedID = visible.first?.id
        }
    }

    func flushPendingSearch() {
        cancelPendingSearch()
        refresh()
        searchVersion += 1
    }

    private func scheduleSearchRefresh() {
        cancelPendingSearch()
        let work = DispatchWorkItem { [weak self] in
            self?.refresh()
            self?.searchVersion += 1
        }
        searchWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.searchDebounceInterval,
            execute: work
        )
    }

    private func cancelPendingSearch() {
        searchWorkItem?.cancel()
        searchWorkItem = nil
    }

    func moveSelection(_ direction: ClipboardMoveDirection) {
        let ids = orderedItemIDs
        guard !ids.isEmpty else {
            selectedID = nil
            selectionScrollTarget = nil
            return
        }
        let target: String
        if let selectedID, let index = ids.firstIndex(of: selectedID) {
            switch direction {
            case .next:
                target = ids[(index + 1) % ids.count]
            case .previous:
                target = ids[(index - 1 + ids.count) % ids.count]
            case .first:
                target = ids.first!
            case .last:
                target = ids.last!
            }
        } else {
            target = ids.first!
        }
        self.selectedID = target
        isKeyboardNavigating = true
        selectionScrollTarget = target
    }

    func clearScrollTarget() {
        selectionScrollTarget = nil
    }

    func hoverSelect(id: String, screenPoint: CGPoint) {
        let moved = lastHoverPoint.map { $0 != screenPoint } ?? true
        lastHoverPoint = screenPoint
        guard ClipboardHoverSelection.shouldTakeSelection(
            isKeyboardNavigating: isKeyboardNavigating,
            pointerMoved: moved
        ) else { return }
        isKeyboardNavigating = false
        selectedID = id
    }

    func item(forQuickKey key: String) -> ClipboardItemViewModel? {
        let lowered = key.lowercased()
        if let pinned = pinnedItems.first(where: { $0.item.pin?.lowercased() == lowered }) {
            return pinned
        }
        guard let number = Int(lowered), (1...9).contains(number),
              unpinnedItems.indices.contains(number - 1) else {
            return nil
        }
        return unpinnedItems[number - 1]
    }

    @discardableResult
    func handleKeyChord(
        _ chord: ClipboardKeyChord,
        modifiers: NSEvent.ModifierFlags
    ) -> Bool {
        switch chord {
        case .moveNext:
            moveSelection(.next)
            return true
        case .movePrevious:
            moveSelection(.previous)
            return true
        case .moveFirst:
            moveSelection(.first)
            return true
        case .moveLast:
            moveSelection(.last)
            return true
        case .select:
            guard let selected = selectedViewModel else { return false }
            onSelect?(selected, modifiers)
            return true
        case .quickSelect(let key):
            guard let item = item(forQuickKey: key) else { return false }
            guard ClipboardQuickSelect.shouldConsume(
                itemFound: true,
                modifiers: modifiers,
                pasteByDefault: pasteByDefault
            ) else { return false }
            selectedID = item.id
            onSelect?(item, modifiers)
            return true
        case .pinOrUnpin:
            guard let selectedID else { return false }
            _ = store.togglePin(id: selectedID)
            refresh()
            return true
        case .deleteItem:
            guard let selectedID else { return false }
            store.delete(id: selectedID)
            refresh()
            return true
        case .clearUnpinned:
            if suppressClearAlert {
                store.clearUnpinned()
                refresh()
            } else {
                pendingClearAll = false
            }
            return true
        case .clearAll:
            if suppressClearAlert {
                store.clearAll()
                refresh()
            } else {
                pendingClearAll = true
            }
            return true
        case .togglePreview:
            slideout.toggle()
            return true
        case .togglePause:
            onTogglePause?()
            return true
        case .openSettings:
            onOpenSettings?()
            return true
        case .clearSearch:
            searchQuery = ""
            return true
        case .deleteSearchCharacter:
            searchQuery = String(searchQuery.dropLast())
            return true
        case .deleteLastWordFromSearch:
            let newQuery = searchQuery
                .split(separator: " ")
                .dropLast()
                .joined(separator: " ")
            searchQuery = newQuery.isEmpty ? "" : "\(newQuery) "
            return true
        case .close:
            // First Esc clears a non-empty query; a second Esc closes.
            if !searchQuery.isEmpty {
                searchQuery = ""
                return true
            }
            onRequestClose?()
            return true
        case .unknown:
            return false
        }
    }

    func confirmPendingClear() {
        guard let pendingClearAll else { return }
        if pendingClearAll {
            store.clearAll()
        } else {
            store.clearUnpinned()
        }
        if suppressClearAlertNextTime {
            suppressClearAlert = true
        }
        suppressClearAlertNextTime = false
        self.pendingClearAll = nil
        refresh()
    }

    func cancelPendingClear() {
        pendingClearAll = nil
    }
}

@available(macOS 14.0, *)
private extension NSImage {
    func kuroResized(to target: NSSize) -> NSImage {
        let aspect = size.width / max(size.height, 1)
        var newSize = target
        if size.height > 0 {
            newSize.height = min(target.height, max(1, target.width / max(aspect, 0.01)))
            newSize.width = newSize.height * aspect
        }
        let image = NSImage(size: newSize)
        image.lockFocus()
        draw(
            in: NSRect(origin: .zero, size: newSize),
            from: NSRect(origin: .zero, size: size),
            operation: .copy,
            fraction: 1
        )
        image.unlockFocus()
        return image
    }
}

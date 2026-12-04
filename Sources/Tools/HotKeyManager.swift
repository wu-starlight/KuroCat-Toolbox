import Foundation
import Carbon

// Portions adapted from SuperMenu (https://github.com/wu-starlight/SuperMenu)
// Copyright (c) 2026 wu-starlight, MIT License. See THIRD_PARTY_NOTICES.md.

struct KeyCombo: Equatable, Codable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    var display: String {
        KeyComboValidator.display(keyCode: keyCode, modifiers: carbonModifiers)
    }
}

enum KeyComboIssue: Equatable {
    case needsTwoModifiers
    case needsNonShiftModifier
    case reserved
}

enum HotKeyRegistrationIssue: Equatable {
    case invalid(KeyComboIssue)
    case occupied
}

enum KeyComboValidator {
    static let defaultCombo = KeyCombo(
        keyCode: 6,
        carbonModifiers: UInt32(controlKey | shiftKey)
    )

    static let defaultStickyNotesCombo = KeyCombo(
        keyCode: 7,
        carbonModifiers: UInt32(controlKey | shiftKey)
    )

    /// Quick Capture is a separate global binding so both the deck and the
    /// capture box can be summoned independently.
    static let defaultQuickCaptureCombo = KeyCombo(
        keyCode: 49,
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static let defaultClipboardCombo = KeyCombo(
        keyCode: 9,
        carbonModifiers: UInt32(controlKey | shiftKey)
    )

    static let defaultScreenshotCombo = KeyCombo(
        keyCode: 0,
        carbonModifiers: UInt32(controlKey | shiftKey)
    )

    static let defaultImageProcessorCombo = KeyCombo(
        keyCode: 8,
        carbonModifiers: UInt32(controlKey | shiftKey)
    )

    private static let reserved: [(keyCode: UInt32, modifiers: UInt32)] = [
        (12, UInt32(cmdKey | shiftKey)),       // ⌘⇧Q
        (12, UInt32(controlKey | cmdKey)),     // ⌃⌘Q
        (53, UInt32(cmdKey | optionKey)),      // ⌘⌥Esc
        (20, UInt32(cmdKey | shiftKey)),       // ⌘⇧3
        (21, UInt32(cmdKey | shiftKey)),       // ⌘⇧4
        (23, UInt32(cmdKey | shiftKey)),       // ⌘⇧5
        (49, UInt32(controlKey | cmdKey))      // ⌃⌘Space
    ]

    static func validate(keyCode: UInt32, modifiers: UInt32) -> KeyComboIssue? {
        let modifierKeys = [cmdKey, optionKey, controlKey, shiftKey]
        let count = modifierKeys.filter { modifiers & UInt32($0) != 0 }.count
        guard count >= 2 else { return .needsTwoModifiers }

        let nonShift = UInt32(cmdKey | optionKey | controlKey)
        guard modifiers & nonShift != 0 else { return .needsNonShiftModifier }

        if reserved.contains(where: { $0.keyCode == keyCode && $0.modifiers == modifiers }) {
            return .reserved
        }
        return nil
    }

    static func display(keyCode: UInt32, modifiers: UInt32) -> String {
        displayModifiers(modifiers) + keyName(for: keyCode)
    }

    static func displayModifiers(_ modifiers: UInt32) -> String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text
    }

    private static func keyName(for keyCode: UInt32) -> String {
        keyNames[Int(keyCode)] ?? "Key\(keyCode)"
    }

    private static let keyNames: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
        43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`",
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 115: "Home", 116: "PgUp",
        118: "F4", 119: "End", 120: "F2", 121: "PgDn", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
}

/// Namespaced hot-key ids for the two independent sticky-notes actions.
enum StickyNotesHotKeys {
    private static let quickCaptureSuffix = "#quickCapture"

    static func quickCaptureBindingID(for toolID: String) -> String {
        toolID + quickCaptureSuffix
    }

    static func toolID(fromQuickCaptureBindingID id: String) -> String? {
        guard id.hasSuffix(quickCaptureSuffix) else { return nil }
        let toolID = String(id.dropLast(quickCaptureSuffix.count))
        return toolID.isEmpty ? nil : toolID
    }
}

struct HotKeyBinding: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let savedAt: TimeInterval

    var combo: KeyCombo {
        KeyCombo(keyCode: keyCode, carbonModifiers: modifiers)
    }
}

final class HotKeyStore {
    static let shared = HotKeyStore()

    private let defaults: UserDefaults
    private let bindingsKey = "KuroCat.ToolHotkeys"
    private let seededKey = "KuroCat.ToolHotkeysSeeded"
    private let stickyNotesSeededKey = "KuroCat.ToolHotkeysStickyNotesSeeded"
    private let quickCaptureSeededKey = "KuroCat.ToolHotkeysQuickCaptureSeeded"
    private let clipboardSeededKey = "KuroCat.ToolHotkeysClipboardSeeded"
    private let screenshotSeededKey = "KuroCat.ScreenshotHotkeySeeded"
    private let imageProcessorSeededKey = "KuroCat.ImageProcessorHotkeySeeded"
    private let maximumBindings = 128

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func allBindings() -> [String: HotKeyBinding] {
        guard let data = defaults.data(forKey: bindingsKey),
              let decoded = try? JSONDecoder().decode([String: HotKeyBinding].self, from: data) else {
            return [:]
        }
        return decoded
    }

    func binding(for id: String) -> HotKeyBinding? {
        allBindings()[id]
    }

    func setBinding(_ binding: HotKeyBinding?, for id: String) {
        write(binding, for: id)
        defaults.set(true, forKey: seededKey)
    }

    private func write(_ binding: HotKeyBinding?, for id: String) {
        var all = allBindings()
        if let binding {
            all[id] = binding
        } else {
            all.removeValue(forKey: id)
        }

        if all.count > maximumBindings {
            let sorted = all.sorted { $0.value.savedAt < $1.value.savedAt }
            for entry in sorted.prefix(all.count - maximumBindings) {
                all.removeValue(forKey: entry.key)
            }
        }

        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: bindingsKey)
        }
    }

    func owningID(of combo: KeyCombo, among ids: Set<String>) -> String? {
        allBindings().first {
            ids.contains($0.key)
                && $0.value.keyCode == combo.keyCode
                && $0.value.modifiers == combo.carbonModifiers
        }?.key
    }

    var hasSeededDefault: Bool {
        get { defaults.bool(forKey: seededKey) }
        set { defaults.set(newValue, forKey: seededKey) }
    }

    func seedDefaultIfNeeded(firstFileMenuID: String?) {
        guard !hasSeededDefault, let id = firstFileMenuID else { return }
        if binding(for: id) == nil {
            let combo = KeyComboValidator.defaultCombo
            setBinding(
                HotKeyBinding(
                    keyCode: combo.keyCode,
                    modifiers: combo.carbonModifiers,
                    savedAt: Date().timeIntervalSince1970
                ),
                for: id
            )
        }
        hasSeededDefault = true
    }

    var hasSeededStickyNotesDefault: Bool {
        get { defaults.bool(forKey: stickyNotesSeededKey) }
        set { defaults.set(newValue, forKey: stickyNotesSeededKey) }
    }

    /// Seeds `⌃⇧X` for the first Sticky Notes tool once. Existing bindings and
    /// a combo already owned by another tool are left untouched; clearing the
    /// shortcut later never re-seeds it.
    func seedDefaultStickyNotesIfNeeded(firstStickyNotesID: String?) {
        guard !hasSeededStickyNotesDefault, let id = firstStickyNotesID else { return }
        hasSeededStickyNotesDefault = true
        guard binding(for: id) == nil else { return }

        let combo = KeyComboValidator.defaultStickyNotesCombo
        let allIDs = Set(allBindings().keys)
        guard owningID(of: combo, among: allIDs) == nil else { return }

        write(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: id
        )
    }

    var hasSeededQuickCaptureDefault: Bool {
        get { defaults.bool(forKey: quickCaptureSeededKey) }
        set { defaults.set(newValue, forKey: quickCaptureSeededKey) }
    }

    /// Seeds `⇧⌘Space` for the first Sticky Notes tool once. An existing
    /// binding, or a combo already owned by another tool, is left untouched;
    /// clearing the shortcut later never re-seeds it.
    func seedDefaultQuickCaptureIfNeeded(firstStickyNotesID: String?) {
        guard !hasSeededQuickCaptureDefault, let toolID = firstStickyNotesID else { return }
        hasSeededQuickCaptureDefault = true
        let id = StickyNotesHotKeys.quickCaptureBindingID(for: toolID)
        guard binding(for: id) == nil else { return }

        let combo = KeyComboValidator.defaultQuickCaptureCombo
        let allIDs = Set(allBindings().keys)
        guard owningID(of: combo, among: allIDs) == nil else { return }

        write(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: id
        )
    }

    var hasSeededClipboardDefault: Bool {
        get { defaults.bool(forKey: clipboardSeededKey) }
        set { defaults.set(newValue, forKey: clipboardSeededKey) }
    }

    /// Seeds `⌃⇧V` for the first Clipboard tool once. Existing bindings and a
    /// combo already owned by another tool are left untouched; clearing the
    /// shortcut later never re-seeds it.
    func seedDefaultClipboardIfNeeded(firstClipboardID: String?) {
        guard !hasSeededClipboardDefault, let id = firstClipboardID else { return }
        hasSeededClipboardDefault = true
        guard binding(for: id) == nil else { return }

        let combo = KeyComboValidator.defaultClipboardCombo
        let allIDs = Set(allBindings().keys)
        guard owningID(of: combo, among: allIDs) == nil else { return }

        write(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: id
        )
    }

    var hasSeededScreenshotDefault: Bool {
        get { defaults.bool(forKey: screenshotSeededKey) }
        set { defaults.set(newValue, forKey: screenshotSeededKey) }
    }

    func seedDefaultScreenshotIfNeeded(firstScreenshotID: String?) {
        guard !hasSeededScreenshotDefault, let id = firstScreenshotID else { return }
        hasSeededScreenshotDefault = true
        guard binding(for: id) == nil else { return }

        let combo = KeyComboValidator.defaultScreenshotCombo
        let allIDs = Set(allBindings().keys)
        guard owningID(of: combo, among: allIDs) == nil else { return }

        write(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: id
        )
    }

    var hasSeededImageProcessorDefault: Bool {
        get { defaults.bool(forKey: imageProcessorSeededKey) }
        set { defaults.set(newValue, forKey: imageProcessorSeededKey) }
    }

    /// Seeds `⌃⇧C` for the first Image Processor tool once. Existing bindings
    /// and a combo already owned by another tool are left untouched; clearing
    /// the shortcut later never re-seeds it.
    func seedDefaultImageProcessorIfNeeded(firstImageProcessorID: String?) {
        guard !hasSeededImageProcessorDefault, let id = firstImageProcessorID else { return }
        hasSeededImageProcessorDefault = true
        guard binding(for: id) == nil else { return }

        let combo = KeyComboValidator.defaultImageProcessorCombo
        let allIDs = Set(allBindings().keys)
        guard owningID(of: combo, among: allIDs) == nil else { return }

        write(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: id
        )
    }
}

final class HotKeyManager {
    static let shared = HotKeyManager()

    var onTrigger: ((String) -> Void)?
    private(set) var lastIssues: [String: HotKeyRegistrationIssue] = [:]

    private struct Registration {
        let ref: EventHotKeyRef
        let combo: KeyCombo
        let hotKeyID: UInt32
    }

    private var registrations: [String: Registration] = [:]
    private var idByHotKeyID: [UInt32: String] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    private var isSuspended = false
    private var suspendedBindings: [String: KeyCombo] = [:]

    init() {}

    @discardableResult
    func apply(_ bindings: [String: KeyCombo]) -> [String: HotKeyRegistrationIssue] {
        if isSuspended {
            suspendedBindings = bindings
            lastIssues = [:]
            return [:]
        }

        var issues: [String: HotKeyRegistrationIssue] = [:]
        for (id, combo) in bindings {
            if let issue = KeyComboValidator.validate(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers
            ) {
                issues[id] = .invalid(issue)
                continue
            }
            if let existing = registrations[id], existing.combo == combo {
                continue
            }
            if !register(id: id, combo: combo) {
                issues[id] = .occupied
            }
        }

        let removedIDs = registrations.keys.filter { bindings[$0] == nil }
        for id in removedIDs {
            unregister(id: id)
        }

        lastIssues = issues
        return issues
    }

    func unregisterAll() {
        for id in Array(registrations.keys) {
            unregister(id: id)
        }
        suspendedBindings = [:]
        lastIssues = [:]
    }

    func suspend() {
        guard !isSuspended else { return }
        suspendedBindings = registrations.mapValues(\.combo)
        isSuspended = true
        for id in Array(registrations.keys) {
            unregister(id: id)
        }
    }

    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        let pending = suspendedBindings
        suspendedBindings = [:]
        apply(pending)
    }

    private func register(id: String, combo: KeyCombo) -> Bool {
        installHandlerIfNeeded()

        let hotKeyID = nextHotKeyID
        nextHotKeyID &+= 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            EventHotKeyID(signature: OSType(0x4B524354), id: hotKeyID), // 'KRCT'
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref else { return false }

        if let old = registrations[id] {
            UnregisterEventHotKey(old.ref)
            idByHotKeyID.removeValue(forKey: old.hotKeyID)
        }

        registrations[id] = Registration(ref: ref, combo: combo, hotKeyID: hotKeyID)
        idByHotKeyID[hotKeyID] = id
        return true
    }

    private func unregister(id: String) {
        guard let registration = registrations.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(registration.ref)
        idByHotKeyID.removeValue(forKey: registration.hotKeyID)
    }

    private func trigger(hotKeyID: UInt32) {
        guard let id = idByHotKeyID[hotKeyID] else { return }
        onTrigger?(id)
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr {
                    let id = hotKeyID.id
                    DispatchQueue.main.async {
                        HotKeyManager.shared.trigger(hotKeyID: id)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandler
        )
    }
}

import Foundation
import AppKit
import SwiftUI
import Combine

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// Trimmed for KuroCat: SQLite, AES-GCM, iCloud, images and edge docking removed;
// persistence is an atomic, human-readable notes.json.

// MARK: - Palette

/// Noty's eight paper colours, kept byte-for-byte so notes look the same as in
/// the reference app.
struct StickyNoteColor: Equatable {
    let key: String
    let paperHex: UInt32
    let dashHex: UInt32
    let inkHex: UInt32

    static let all: [StickyNoteColor] = [
        StickyNoteColor(key: "lemon", paperHex: 0xFCE795, dashHex: 0xE0AD08, inkHex: 0x3A3008),
        StickyNoteColor(key: "peach", paperHex: 0xFBCFA6, dashHex: 0xE2762A, inkHex: 0x422413),
        StickyNoteColor(key: "rose", paperHex: 0xFAC4D1, dashHex: 0xDC4570, inkHex: 0x40161F),
        StickyNoteColor(key: "lilac", paperHex: 0xD9C7FA, dashHex: 0x7C4DEE, inkHex: 0x2A1B44),
        StickyNoteColor(key: "sky", paperHex: 0xBEDDFA, dashHex: 0x2280D6, inkHex: 0x13293A),
        StickyNoteColor(key: "mint", paperHex: 0xB4E8D0, dashHex: 0x0E9B6E, inkHex: 0x0F2E23),
        StickyNoteColor(key: "sand", paperHex: 0xE3D3B4, dashHex: 0xA37B3C, inkHex: 0x372C18),
        StickyNoteColor(key: "slate", paperHex: 0xCBD6E2, dashHex: 0x4E6579, inkHex: 0x1A242E)
    ]

    static func at(_ index: Int) -> StickyNoteColor {
        guard !all.isEmpty else { return StickyNoteColor(key: "lemon", paperHex: 0xFCE795, dashHex: 0xE0AD08, inkHex: 0x3A3008) }
        let wrapped = ((index % all.count) + all.count) % all.count
        return all[wrapped]
    }

    static func index(forKey key: String) -> Int? {
        let wanted = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.firstIndex { $0.key == wanted }
    }

    static func color(forKey key: String, fallback: String = "lemon") -> StickyNoteColor {
        let resolved = index(forKey: key) == nil ? fallback : key
        return at(index(forKey: resolved) ?? 0)
    }

    var paper: Color { Self.color(paperHex) }
    var dash: Color { Self.color(dashHex) }
    var ink: Color { Self.color(inkHex) }

    var paperNSColor: NSColor { Self.nsColor(paperHex) }
    var dashNSColor: NSColor { Self.nsColor(dashHex) }
    var inkNSColor: NSColor { Self.nsColor(inkHex) }

    var localizedName: String {
        switch key {
        case "lemon": return L("柠檬", "Lemon", "Лимон")
        case "peach": return L("蜜桃", "Peach", "Персик")
        case "rose": return L("玫瑰", "Rose", "Роза")
        case "lilac": return L("丁香", "Lilac", "Сирень")
        case "sky": return L("天空", "Sky", "Небо")
        case "mint": return L("薄荷", "Mint", "Мята")
        case "sand": return L("沙色", "Sand", "Песок")
        default: return L("石板", "Slate", "Сланец")
        }
    }

    private static func color(_ value: UInt32) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255,
              opacity: 1)
    }

    private static func nsColor(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1)
    }
}

// MARK: - Text direction

enum StickyNoteTextDirection: String, Codable, CaseIterable, Identifiable {
    case automatic
    case leftToRight
    case rightToLeft

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: return L("自动", "Automatic", "Авто")
        case .leftToRight: return L("从左到右", "Left to Right", "Слева направо")
        case .rightToLeft: return L("从右到左", "Right to Left", "Справа налево")
        }
    }

    var symbol: String? {
        switch self {
        case .automatic: return nil
        case .leftToRight: return "text.alignleft"
        case .rightToLeft: return "text.alignright"
        }
    }

    var writingDirection: NSWritingDirection {
        switch self {
        case .automatic: return .natural
        case .leftToRight: return .leftToRight
        case .rightToLeft: return .rightToLeft
        }
    }

    var alignment: NSTextAlignment {
        switch self {
        case .automatic: return .natural
        case .leftToRight: return .left
        case .rightToLeft: return .right
        }
    }

    var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = writingDirection
        style.alignment = alignment
        return style
    }

    /// Resolve Automatic from the first strong character of each paragraph.
    func paragraphStyle(for paragraph: String) -> NSParagraphStyle {
        guard self == .automatic else { return paragraphStyle }
        let direction = Self.firstStrongDirection(in: paragraph) ?? .leftToRight
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = direction
        style.alignment = direction == .rightToLeft ? .right : .left
        return style
    }

    static func firstStrongDirection(in text: String) -> NSWritingDirection? {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x200E: return .leftToRight
            case 0x061C, 0x200F: return .rightToLeft
            default: break
            }
            guard scalar.properties.isAlphabetic else { continue }
            return isRightToLeftLetter(scalar.value) ? .rightToLeft : .leftToRight
        }
        return nil
    }

    private static func isRightToLeftLetter(_ value: UInt32) -> Bool {
        switch value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF,
             0x10800...0x10FFF, 0x1E800...0x1EEFF:
            return true
        default:
            return false
        }
    }
}

// MARK: - Tasks

/// Checkbox tasks are stored inline as ☐ / ☑ line prefixes, so a note remains
/// plain text and maps cleanly to Markdown task syntax.
enum StickyTasks {
    static let open: Character = "\u{2610}"
    static let done: Character = "\u{2611}"
    static let openPrefix = "\u{2610} "
    static let donePrefix = "\u{2611} "

    static func marker(of line: some StringProtocol) -> Character? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let first = trimmed.first, first == open || first == done else { return nil }
        return first
    }

    static func isTask(_ line: some StringProtocol) -> Bool {
        marker(of: line) != nil
    }

    static func stripped(_ line: some StringProtocol) -> String {
        guard isTask(line) else { return String(line) }
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        return String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    static func fromMarkdown(_ text: String) -> String {
        text.replacingOccurrences(
            of: "(?m)^([\\t ]*)[-*][\\t ]+\\[ \\][\\t ]+",
            with: "$1" + openPrefix,
            options: .regularExpression
        ).replacingOccurrences(
            of: "(?m)^([\\t ]*)[-*][\\t ]+\\[[xX]\\][\\t ]+",
            with: "$1" + donePrefix,
            options: .regularExpression
        )
    }

    static func toMarkdown(_ text: String) -> String {
        text.replacingOccurrences(of: "(?m)^([\\t ]*)☐ ", with: "$1- [ ] ",
                                  options: .regularExpression)
            .replacingOccurrences(of: "(?m)^([\\t ]*)☑ ", with: "$1- [x] ",
                                  options: .regularExpression)
    }

    /// Toggle the checkbox on a single line, whether written as ☐/☑ or as
    /// Markdown `- [ ]` / `- [x]`. Non-task lines are returned unchanged.
    static func toggleMarkdownOrTaskPrefix(_ line: String) -> String {
        let ns = line as NSString
        guard let match = markdownTask.firstMatch(
            in: line,
            range: NSRange(location: 0, length: ns.length)
        ) else {
            if let marker = marker(of: line) {
                let flipped = marker == open ? done : open
                let range = ns.range(of: String(marker))
                guard range.location != NSNotFound else { return line }
                return ns.replacingCharacters(in: range, with: String(flipped))
            }
            return line
        }
        let checkedRange = match.range(at: 1)
        let checked = ns.substring(with: checkedRange)
        let isDone = checked.lowercased() == "x"
        let flipped = isDone ? " " : "x"
        return ns.replacingCharacters(in: checkedRange, with: flipped)
    }

    private static let markdownTask = try! NSRegularExpression(
        pattern: "^[ \\t]*[-*][ \\t]+\\[([ xX]?)\\](?=[ \\t])"
    )
}

// MARK: - Ink

/// One face offered for note bodies. `bodyName` is a PostScript name; `""`
/// means the system font.
struct StickyNoteFace: Equatable, Identifiable {
    let name: String
    let bodyName: String
    let tabName: String
    let bump: CGFloat

    var id: String { bodyName }

    var localizedName: String {
        bodyName.isEmpty ? L("系统", "System", "Системный") : name
    }
}

/// Noty's nine curated note faces, filtered to those actually installed so the
/// menu never offers something that would silently fall back.
enum StickyNotesInk {
    static let allFaces: [StickyNoteFace] = [
        StickyNoteFace(name: "System", bodyName: "", tabName: "", bump: 0),
        StickyNoteFace(name: "Noteworthy", bodyName: "Noteworthy-Light",
                       tabName: "Noteworthy-Bold", bump: 1.5),
        StickyNoteFace(name: "Bradley Hand", bodyName: "BradleyHandITCTT-Bold",
                       tabName: "BradleyHandITCTT-Bold", bump: 1.5),
        StickyNoteFace(name: "Marker Felt", bodyName: "MarkerFelt-Thin",
                       tabName: "MarkerFelt-Wide", bump: 1),
        StickyNoteFace(name: "Chalkboard", bodyName: "ChalkboardSE-Light",
                       tabName: "ChalkboardSE-Bold", bump: 0),
        StickyNoteFace(name: "Avenir Next", bodyName: "AvenirNext-Regular",
                       tabName: "AvenirNext-DemiBold", bump: 0),
        StickyNoteFace(name: "New York", bodyName: "NewYork-Regular",
                       tabName: "NewYork-Semibold", bump: 0),
        StickyNoteFace(name: "Georgia", bodyName: "Georgia",
                       tabName: "Georgia-Bold", bump: 0),
        StickyNoteFace(name: "Menlo", bodyName: "Menlo-Regular",
                       tabName: "Menlo-Bold", bump: -1)
    ]

    static let faces: [StickyNoteFace] =
        allFaces.filter { $0.bodyName.isEmpty || NSFont(name: $0.bodyName, size: 12) != nil }

    static func face(for fontName: String) -> StickyNoteFace {
        guard !fontName.isEmpty else { return faces[0] }
        return faces.first { $0.bodyName == fontName } ?? faces[0]
    }

    static func body(_ size: CGFloat, fontName: String = "") -> NSFont {
        let face = face(for: fontName)
        let adjusted = max(1, size + face.bump)
        guard !face.bodyName.isEmpty else { return .systemFont(ofSize: adjusted) }
        return NSFont(name: face.bodyName, size: adjusted) ?? .systemFont(ofSize: adjusted)
    }

    static func bodyFont(_ size: CGFloat, fontName: String = "") -> Font {
        let face = face(for: fontName)
        let adjusted = max(1, size + face.bump)
        guard !face.bodyName.isEmpty else { return .system(size: adjusted) }
        return .custom(face.bodyName, size: adjusted)
    }
}

// MARK: - Display preferences

/// Shared, observable note display settings. The editor observes this object,
/// so changing a face or size updates open decks immediately without reloading
/// the whole tool registry.
@available(macOS 15.0, *)
final class StickyNotesDisplayPrefs: ObservableObject {
    static let shared = StickyNotesDisplayPrefs()

    private let defaults: UserDefaults

    @Published var fontName: String {
        didSet { defaults.set(fontName, forKey: Self.fontNameKey) }
    }

    @Published var fontSize: CGFloat {
        didSet {
            let clamped = min(Self.maximumFontSize, max(Self.minimumFontSize, fontSize))
            if clamped != fontSize {
                fontSize = clamped
                return
            }
            defaults.set(Double(clamped), forKey: Self.fontSizeKey)
        }
    }

    @Published var markdownEnabled: Bool {
        didSet { defaults.set(markdownEnabled, forKey: Self.markdownEnabledKey) }
    }

    static let minimumFontSize: CGFloat = 10
    static let maximumFontSize: CGFloat = 24
    static let fontStep: CGFloat = 1.5
    static let fontNameKey = "KuroCat.NoteFontName"
    static let fontSizeKey = "KuroCat.NoteFontSize"
    static let markdownEnabledKey = "KuroCat.NoteMarkdownEnabled"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fontName = defaults.string(forKey: Self.fontNameKey) ?? ""
        let stored = (defaults.object(forKey: Self.fontSizeKey) as? NSNumber)?.doubleValue ?? 13.5
        fontSize = CGFloat(min(Self.maximumFontSize, max(Self.minimumFontSize, stored)))
        markdownEnabled = defaults.object(forKey: Self.markdownEnabledKey) as? Bool ?? true
    }

    func stepFontSize(by delta: CGFloat) {
        fontSize = min(Self.maximumFontSize,
                       max(Self.minimumFontSize, fontSize + delta))
    }
}

// MARK: - Image tokens (plain-text view)

/// Minimal token reader used by the model layer. `StickyNotesImages.swift`
/// owns the full parser and store; this keeps title/preview/cleanup helpers
/// independent of the AppKit image engine.
enum StickyNoteImageTokens {
    static let scheme = "noty-img"

    private static let regex = try! NSRegularExpression(
        pattern: "!\\[image(?:\\|[0-9]+(?:\\.[0-9]+)?)?\\]\\(noty-img://([A-Za-z0-9-]+)\\)"
    )

    static func ids(in text: String) -> [String] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.matches(in: text, range: full).map { ns.substring(with: $0.range(at: 1)) }
    }

    static func stripping(from text: String) -> String {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.stringByReplacingMatches(in: text, range: full, withTemplate: "")
    }
}

// MARK: - Model

struct StickyNote: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var title: String = ""
    var body: String = ""
    var color: Int = 0
    var order: Double = 0
    var textDirection: StickyNoteTextDirection = .automatic
    /// Archived notes are kept on disk but never appear in the deck.
    var archived: Bool = false
    /// Last dragged floating-panel frame, remembered only as a hint for the
    /// next session's pin. Never an active pinned state.
    var pinnedX: Double?
    var pinnedY: Double?
    var pinnedWidth: Double?
    var pinnedHeight: Double?
    var created: TimeInterval = Date().timeIntervalSince1970
    var modified: TimeInterval = Date().timeIntervalSince1970

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, title, body, color, order, textDirection, archived
        case pinnedX, pinnedY, pinnedWidth, pinnedHeight
        case created, modified
    }

    /// Hand-written decode so v1 `notes.json` files (which predate `archived`)
    /// keep working without being treated as corrupt.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        color = try container.decode(Int.self, forKey: .color)
        order = try container.decode(Double.self, forKey: .order)
        textDirection = try container.decodeIfPresent(
            StickyNoteTextDirection.self,
            forKey: .textDirection
        ) ?? .automatic
        archived = try container.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        pinnedX = try container.decodeIfPresent(Double.self, forKey: .pinnedX)
        pinnedY = try container.decodeIfPresent(Double.self, forKey: .pinnedY)
        pinnedWidth = try container.decodeIfPresent(Double.self, forKey: .pinnedWidth)
        pinnedHeight = try container.decodeIfPresent(Double.self, forKey: .pinnedHeight)
        created = try container.decodeIfPresent(TimeInterval.self, forKey: .created)
            ?? Date().timeIntervalSince1970
        modified = try container.decodeIfPresent(TimeInterval.self, forKey: .modified)
            ?? created
    }

    var palette: StickyNoteColor { StickyNoteColor.at(color) }

    var hasCustomTitle: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func strippingImageTokens(_ text: String) -> String {
        StickyNoteImageTokens.stripping(from: text)
    }

    static func derivedTitle(from body: String) -> String {
        for raw in strippingImageTokens(body).split(whereSeparator: \.isNewline) {
            var clean = String(raw).trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "^#{1,6}\\s*", with: "", options: .regularExpression)
            clean = StickyTasks.stripped(clean)
            if clean.isEmpty { continue }
            return clean.count > 60 ? String(clean.prefix(60)) + "…" : clean
        }
        return ""
    }

    var untitled: String {
        L("未命名便签", "Untitled Note", "Заметка без названия")
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let derived = Self.derivedTitle(from: body)
        return derived.isEmpty ? untitled : derived
    }

    var taskProgress: (done: Int, total: Int)? {
        var done = 0
        var total = 0
        for line in body.split(whereSeparator: \.isNewline) {
            switch StickyTasks.marker(of: line) {
            case StickyTasks.done: done += 1; total += 1
            case StickyTasks.open: total += 1
            default: break
            }
        }
        return total > 0 ? (done, total) : nil
    }

    var preview: String {
        let lines = Self.strippingImageTokens(body)
            .split(whereSeparator: \.isNewline).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let rest = (hasCustomTitle ? lines : Array(lines.dropFirst()))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return rest.count > 120 ? String(rest.prefix(120)) + "…" : rest
    }
}

// MARK: - Options

struct StickyNotesOptions: Equatable {
    static let defaultMaxVisibleTabs = 5

    let storageDir: URL
    let defaultColorKey: String
    let defaultColorIndex: Int
    let maxVisibleTabs: Int

    static func parse(_ config: ToolConfig) throws -> StickyNotesOptions {
        let rawDir = config.options["storageDir"] as? String
        let storageDir: URL
        if let rawDir, !rawDir.isEmpty {
            let expanded = (rawDir as NSString).expandingTildeInPath
            guard expanded.hasPrefix("/") else {
                throw ToolConfigError.invalid(L(
                    "config.storageDir 必须是绝对路径",
                    "config.storageDir must be an absolute path",
                    "config.storageDir должен быть абсолютным путём"
                ))
            }
            storageDir = URL(fileURLWithPath: expanded).standardizedFileURL
        } else {
            storageDir = ToolConfigLoader.notesDirectory().standardizedFileURL
        }
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)

        let rawColor = (config.options["defaultColor"] as? String) ?? "lemon"
        let colorKey = StickyNoteColor.index(forKey: rawColor) == nil
            ? "lemon"
            : rawColor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let rawTabs = (config.options["maxVisibleTabs"] as? NSNumber)?.intValue
            ?? defaultMaxVisibleTabs
        let maxVisibleTabs = min(8, max(3, rawTabs))

        return StickyNotesOptions(
            storageDir: storageDir,
            defaultColorKey: colorKey,
            defaultColorIndex: StickyNoteColor.index(forKey: colorKey) ?? 0,
            maxVisibleTabs: maxVisibleTabs
        )
    }
}

// MARK: - Deck pagination

enum StickyNoteDeckPagination {
    private static func sorted(_ notes: [StickyNote]) -> [StickyNote] {
        notes.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.modified > $1.modified
        }
    }

    /// Order-preserving accordion slice. The expanded note keeps its natural
    /// position; when it sits beyond `maxVisibleTabs` (picked from `+N`) it is
    /// appended to the last visible slot so it stays on screen without
    /// duplicating a row or exceeding the tab budget.
    static func accordionSlice(
        notes: [StickyNote],
        expandedID: String?,
        maxVisibleTabs: Int
    ) -> (visibleNotes: [StickyNote], overflowCount: Int) {
        let ordered = sorted(notes)
        let limit = max(0, maxVisibleTabs)
        guard !ordered.isEmpty, limit > 0 else {
            return ([], max(0, ordered.count))
        }
        let visible: [StickyNote]
        if let expandedID,
           let expanded = ordered.first(where: { $0.id == expandedID }),
           !ordered.prefix(limit).contains(where: { $0.id == expandedID }) {
            visible = Array(ordered.prefix(limit - 1)) + [expanded]
        } else {
            visible = Array(ordered.prefix(limit))
        }
        return (visible, max(0, ordered.count - visible.count))
    }
}

// MARK: - Accordion expansion policy

enum StickyDeckOpenAction: Equatable {
    case createAndExpand
    case showCollapsedList
}

/// How an expansion change should be applied to the deck panel frame.
struct StickyDeckResizeDecision: Equatable {
    var shouldResizeImmediately: Bool
    var shouldScheduleShrink: Bool
}

/// Pure decisions shared by the tool coordinator and unit tests. Expanding
/// resizes before SwiftUI animates; collapsing animates first and shrinks the
/// panel only after the transition, unless another row is opened meanwhile.
enum StickyDeckExpansionPolicy {
    static func openAction(activeCount: Int) -> StickyDeckOpenAction {
        activeCount == 0 ? .createAndExpand : .showCollapsedList
    }

    static func initialExpandedID(
        action: StickyDeckOpenAction,
        freshNoteID: String?
    ) -> String? {
        switch action {
        case .createAndExpand: return freshNoteID
        case .showCollapsedList: return nil
        }
    }

    static func expandedIDAfterRemoval(
        removedExpandedID: String?,
        nextActiveNotes: [StickyNote],
        placeholderID: String?
    ) -> String? {
        if let placeholderID,
           nextActiveNotes.contains(where: { $0.id == placeholderID }) {
            return placeholderID
        }
        return nil
    }

    /// After undo/delete/archive, keep the deck anchored to a live note when
    /// the previously expanded id disappeared. Only the store selection may
    /// take over (undo restores it); otherwise collapse to the pure list.
    static func reconciledExpandedID(
        current: String?,
        activeNotes: [StickyNote],
        selectedID: String?
    ) -> String? {
        guard let current else { return nil }
        if activeNotes.contains(where: { $0.id == current }) { return current }
        if let selectedID,
           activeNotes.contains(where: { $0.id == selectedID }) {
            return selectedID
        }
        return nil
    }

    /// Reopening a deck whose only note is an untouched blank should expand it
    /// (ready to type) instead of showing a lone unexpanded "Untitled" row.
    static func shouldExpandOnlyBlankNote(_ notes: [StickyNote]) -> Bool {
        guard notes.count == 1, let note = notes.first else { return false }
        return note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func resizeDecision(
        from current: String?,
        to next: String?
    ) -> StickyDeckResizeDecision {
        if current == next {
            return StickyDeckResizeDecision(
                shouldResizeImmediately: false,
                shouldScheduleShrink: false
            )
        }
        if next == nil {
            return StickyDeckResizeDecision(
                shouldResizeImmediately: false,
                shouldScheduleShrink: true
            )
        }
        return StickyDeckResizeDecision(
            shouldResizeImmediately: true,
            shouldScheduleShrink: false
        )
    }
}

// MARK: - Shrink gate

/// Tracks the delayed shrink after a collapse animation. `complete()` must
/// clear the flag; otherwise the collapsed deck would defer resizes forever.
struct StickyDeckShrinkState {
    private(set) var isPending = false

    mutating func schedule() {
        isPending = true
    }

    mutating func cancel() {
        isPending = false
    }

    /// Returns true only for the run that actually owned the pending shrink.
    mutating func complete() -> Bool {
        guard isPending else { return false }
        isPending = false
        return true
    }

    func shouldDeferResize(expandedID: String?) -> Bool {
        expandedID == nil && isPending
    }
}

// MARK: - Dismissal timing

/// Reverse cascade used when the deck closes: the footer leaves first and the
/// top row last. An expanded card collapses before the cascade begins.
enum StickyDeckDismissal {
    static let collapseDelay: TimeInterval = 0.26
    static let exitDuration: TimeInterval = 0.18
    static let exitStep: TimeInterval = 0.03

    static func startDelay(wasExpanded: Bool) -> TimeInterval {
        wasExpanded ? collapseDelay : 0
    }

    /// Position 0 is the top row, `count` is the footer.
    static func exitDelay(position: Int, count: Int) -> TimeInterval {
        let total = max(0, count) + 1
        let clamped = min(max(0, position), max(0, total - 1))
        return Double(total - 1 - clamped) * exitStep
    }

    static func finishDelay(wasExpanded: Bool, visibleCount: Int) -> TimeInterval {
        let cascade = Double(max(0, visibleCount)) * exitStep
        return startDelay(wasExpanded: wasExpanded) + exitDuration + cascade
    }
}

// MARK: - Store

/// Lazy, debounced, atomic persistence for the deck. The app does no sticky
/// notes disk IO until the first time the tool is opened.
@available(macOS 15.0, *)
final class StickyNotesStore: ObservableObject {
    static let maximumNotes = 200
    static let maximumBodyBytes = 64 * 1024

    private struct Payload: Codable {
        var version: Int = 1
        var selectedNoteId: String?
        var notes: [StickyNote] = []
    }

    private static var cache: [String: StickyNotesStore] = [:]

    static func shared(for storageDir: URL) -> StickyNotesStore {
        let key = storageDir.standardizedFileURL.path
        if let existing = cache[key] { return existing }
        let store = StickyNotesStore(storageDir: storageDir)
        cache[key] = store
        return store
    }

    struct PendingDelete: Equatable {
        let note: StickyNote
        /// Blank note created to keep an emptied deck alive; removed on undo.
        let placeholderID: String?
        let deadline: Date
    }

    let storageDir: URL
    private(set) var hasLoaded = false
    /// True when `notes.json` decoded cleanly (or did not exist yet). Orphan
    /// image cleanup must never run after a corrupt-file fallback.
    private(set) var didLoadCleanly = false

    @Published private(set) var notes: [StickyNote] = []
    @Published var selectedNoteID: String?
    /// Session-only pin state. Never decoded from notes.json.
    @Published private(set) var pinnedIDs: Set<String> = []
    /// A deletion inside its undo window. The note is not in `notes` yet.
    @Published private(set) var pendingUndo: PendingDelete?
    /// Drives the deck header's "Saving… / Saved" indicator.
    @Published private(set) var isSaving = false

    var onToast: ((String) -> Void)?

    /// Per-`storageDir` image engine. Created on first use, never eagerly.
    lazy var imageStore = StickyImageStore.shared(for: storageDir)

    private var saveWork: DispatchWorkItem?
    private var undoWork: DispatchWorkItem?

    var fileURL: URL {
        storageDir.appendingPathComponent("notes.json")
    }

    init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
    }

    // MARK: Loading

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            didLoadCleanly = true
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            notes = payload.notes
            selectedNoteID = payload.selectedNoteId.flatMap { id in
                notes.contains(where: { $0.id == id }) ? id : nil
            } ?? activeNotes.first?.id
            didLoadCleanly = true
            sweepOrphansIfSafe()
        } catch {
            didLoadCleanly = false
            backUpCorruptFile()
            notes = []
            selectedNoteID = nil
            onToast?(L(
                "便签数据损坏，已备份并新建空白库",
                "Notes data was corrupt. A backup was kept and a clean library was opened",
                "Данные заметок повреждены. Резервная копия сохранена, открыта чистая библиотека"
            ))
        }
    }

    private func backUpCorruptFile() {
        let stamp = Int(Date().timeIntervalSince1970)
        var target = storageDir.appendingPathComponent("notes.corrupt-\(stamp).json")
        var counter = 1
        while FileManager.default.fileExists(atPath: target.path) {
            target = storageDir.appendingPathComponent("notes.corrupt-\(stamp)-\(counter).json")
            counter += 1
        }
        try? FileManager.default.copyItem(at: fileURL, to: target)
    }

    // MARK: Queries

    func note(id: String) -> StickyNote? {
        notes.first { $0.id == id }
    }

    /// Notes shown in the deck, in order. Archived notes never appear here.
    var activeNotes: [StickyNote] {
        ordered(notes.filter { !$0.archived })
    }

    /// Notes shown in the library's archive tab, newest edit first.
    var archivedNotes: [StickyNote] {
        notes.filter(\.archived).sorted { $0.modified > $1.modified }
    }

    private func ordered(_ list: [StickyNote]) -> [StickyNote] {
        list.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.modified > $1.modified
        }
    }

    /// Every image id referenced by live notes, including a pending undo.
    func referencedImageIDs() -> Set<String> {
        var ids = Set<String>()
        for note in notes {
            ids.formUnion(StickyNoteImageTokens.ids(in: note.body))
        }
        if let pendingUndo {
            ids.formUnion(StickyNoteImageTokens.ids(in: pendingUndo.note.body))
        }
        return ids
    }

    // MARK: Mutations

    @discardableResult
    func create(defaultColorIndex: Int = 0) -> StickyNote {
        loadIfNeeded()
        var fresh = StickyNote()
        fresh.color = ((defaultColorIndex % StickyNoteColor.all.count) + StickyNoteColor.all.count)
            % StickyNoteColor.all.count
        fresh.order = (activeNotes.map(\.order).min() ?? 0) - 1
        guard notes.count < Self.maximumNotes else { return fresh }
        notes.append(fresh)
        selectedNoteID = fresh.id
        scheduleSave()
        return fresh
    }

    func updateTitle(id: String, title: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].title != title else { return }
        notes[index].title = title
        notes[index].modified = Date().timeIntervalSince1970
        scheduleSave()
    }

    func updateBody(id: String, body: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let capped: String
        if body.utf8.count > Self.maximumBodyBytes {
            // Cap by UTF-8 bytes, then back off to the nearest Character so a
            // CJK/emoji note cannot exceed the documented 64 KB by multiples.
            var bytes = Array(body.utf8.prefix(Self.maximumBodyBytes))
            var decoded: String?
            while !bytes.isEmpty {
                if let text = String(bytes: bytes, encoding: .utf8) {
                    decoded = text
                    break
                }
                bytes.removeLast()
            }
            capped = decoded ?? String(body.prefix(Self.maximumBodyBytes))
        } else {
            capped = body
        }
        guard notes[index].body != capped else { return }
        notes[index].body = capped
        notes[index].modified = Date().timeIntervalSince1970
        scheduleSave()
    }

    func setColor(id: String, color: Int) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
              StickyNoteColor.all.indices.contains(color) else { return }
        guard notes[index].color != color else { return }
        notes[index].color = color
        notes[index].modified = Date().timeIntervalSince1970
        scheduleSave()
    }

    func setTextDirection(id: String, direction: StickyNoteTextDirection) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
              notes[index].textDirection != direction else { return }
        notes[index].textDirection = direction
        notes[index].modified = Date().timeIntervalSince1970
        scheduleSave()
    }

    /// Drop a still-blank note created just for the empty deck, but only when
    /// another active note would remain. Archived notes do not count.
    func cleanupUnusedBlankNote(id: String) {
        guard activeNotes.count > 1,
              let index = notes.firstIndex(where: { $0.id == id }),
              !notes[index].archived else { return }
        let note = notes[index]
        let blank = note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard blank else { return }
        notes.remove(at: index)
        pinnedIDs.remove(id)
        if selectedNoteID == id { selectedNoteID = activeNotes.first?.id }
        scheduleSave()
    }

    // MARK: Archive / reorder

    func setArchived(_ archived: Bool, id: String) {
        loadIfNeeded()
        guard let index = notes.firstIndex(where: { $0.id == id }),
              notes[index].archived != archived else { return }
        notes[index].archived = archived
        notes[index].modified = Date().timeIntervalSince1970
        if archived {
            pinnedIDs.remove(id)
            if selectedNoteID == id { selectedNoteID = activeNotes.first?.id }
        } else if selectedNoteID == nil {
            selectedNoteID = id
        }
        scheduleSave()
    }

    /// Move an active note to another active note's slot, then rewrite the
    /// whole active order to strict `0..<n`.
    func reorderActive(fromID: String, toID: String) {
        loadIfNeeded()
        var list = activeNotes
        guard let from = list.firstIndex(where: { $0.id == fromID }),
              let to = list.firstIndex(where: { $0.id == toID }),
              from != to else { return }
        let item = list.remove(at: from)
        list.insert(item, at: min(to, list.count))
        for (order, note) in list.enumerated() {
            guard let index = notes.firstIndex(where: { $0.id == note.id }) else { continue }
            notes[index].order = Double(order)
        }
        scheduleSave()
    }

    // MARK: Soft delete with undo

    /// Remove a note and start its undo window. When the deck would become
    /// empty, a blank placeholder keeps it alive; `undoDelete()` deletes it.
    func softDelete(
        id: String,
        undoWindow: TimeInterval = 10,
        ensureNonEmptyDeck: Bool = false,
        defaultColorIndex: Int = 0
    ) {
        loadIfNeeded()
        commitPendingDelete()
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes.remove(at: index)
        pinnedIDs.remove(id)
        if selectedNoteID == id { selectedNoteID = activeNotes.first?.id }

        var placeholderID: String?
        if ensureNonEmptyDeck, activeNotes.isEmpty {
            let placeholder = makeBlankNote(defaultColorIndex: defaultColorIndex)
            placeholderID = placeholder.id
        }

        pendingUndo = PendingDelete(
            note: removed,
            placeholderID: placeholderID,
            deadline: Date().addingTimeInterval(max(0, undoWindow))
        )
        scheduleUndoCommit(after: undoWindow)
        scheduleSave()
    }

    @discardableResult
    func undoDelete() -> StickyNote? {
        guard let pending = pendingUndo else { return nil }
        undoWork?.cancel()
        undoWork = nil
        pendingUndo = nil

        if let placeholderID = pending.placeholderID,
           let index = notes.firstIndex(where: { $0.id == placeholderID }) {
            let placeholder = notes[index]
            let blank = placeholder.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && placeholder.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if blank {
                notes.remove(at: index)
                pinnedIDs.remove(placeholderID)
            }
        }
        if !notes.contains(where: { $0.id == pending.note.id }) {
            notes.append(pending.note)
        }
        selectedNoteID = pending.note.id
        scheduleSave()
        return note(id: pending.note.id)
    }

    /// Permanently finalize a soft delete (timer expired or another delete).
    func commitPendingDelete() {
        guard pendingUndo != nil else { return }
        undoWork?.cancel()
        undoWork = nil
        pendingUndo = nil
        sweepOrphansIfSafe()
        scheduleSave()
    }

    /// Permanent deletion from the archive view — no undo toast.
    func deletePermanently(id: String) {
        loadIfNeeded()
        if pendingUndo?.note.id == id { commitPendingDelete() }
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes.remove(at: index)
        pinnedIDs.remove(id)
        if selectedNoteID == id {
            selectedNoteID = activeNotes.first?.id ?? archivedNotes.first?.id
        }
        sweepOrphansIfSafe()
        scheduleSave()
    }

    private func makeBlankNote(defaultColorIndex: Int) -> StickyNote {
        var fresh = StickyNote()
        let count = StickyNoteColor.all.count
        fresh.color = ((defaultColorIndex % count) + count) % count
        fresh.order = (activeNotes.map(\.order).min() ?? 0) - 1
        guard notes.count < Self.maximumNotes else { return fresh }
        notes.append(fresh)
        selectedNoteID = fresh.id
        return fresh
    }

    private func scheduleUndoCommit(after window: TimeInterval) {
        undoWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingUndo != nil else { return }
            self.commitPendingDelete()
        }
        undoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, window), execute: work)
    }

    private func sweepOrphansIfSafe() {
        guard didLoadCleanly else { return }
        imageStore.removeOrphans(keeping: referencedImageIDs())
    }

    func setPinned(_ pinned: Bool, id: String, frame: CGRect? = nil) {
        guard notes.contains(where: { $0.id == id }) else { return }
        if pinned {
            pinnedIDs.insert(id)
        } else {
            pinnedIDs.remove(id)
        }
        if let frame { storeFrame(frame, id: id) }
    }

    func updatePinnedFrame(id: String, frame: CGRect) {
        guard notes.contains(where: { $0.id == id }) else { return }
        storeFrame(frame, id: id)
    }

    private func storeFrame(_ frame: CGRect, id: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].pinnedX = Double(frame.origin.x)
        notes[index].pinnedY = Double(frame.origin.y)
        notes[index].pinnedWidth = Double(frame.width)
        notes[index].pinnedHeight = Double(frame.height)
        scheduleSave()
    }

    func unpinAll() {
        pinnedIDs.removeAll()
    }

    // MARK: Saving

    private func scheduleSave() {
        saveWork?.cancel()
        if !isSaving {
            DispatchQueue.main.async { [weak self] in self?.isSaving = true }
        }
        let work = DispatchWorkItem { [weak self] in self?.flushAll() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func flushAll() {
        guard hasLoaded else { return }
        saveWork?.cancel()
        saveWork = nil
        let payload = Payload(
            version: 1,
            selectedNoteId: selectedNoteID,
            notes: notes
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        DispatchQueue.main.async { [weak self] in self?.isSaving = false }
    }
}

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

/// The editor uses the system face so KuroCat needs no bundled fonts; keeping
/// the resolver in one place means the editor and card headers agree.
enum StickyNotesInk {
    static func body(_ size: CGFloat) -> NSFont {
        .systemFont(ofSize: size)
    }

    static func bodyFont(_ size: CGFloat) -> Font {
        .system(size: size)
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
    /// Last dragged floating-panel frame, remembered only as a hint for the
    /// next session's pin. Never an active pinned state.
    var pinnedX: Double?
    var pinnedY: Double?
    var pinnedWidth: Double?
    var pinnedHeight: Double?
    var created: TimeInterval = Date().timeIntervalSince1970
    var modified: TimeInterval = Date().timeIntervalSince1970

    var palette: StickyNoteColor { StickyNoteColor.at(color) }

    var hasCustomTitle: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func derivedTitle(from body: String) -> String {
        for raw in body.split(whereSeparator: \.isNewline) {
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
        let lines = body.split(whereSeparator: \.isNewline).map(String.init)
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
    /// Active + at most `maxVisibleTabs - 1` shingles, with the overflow count
    /// feeding the `+N` strip. The active note is always included even when it
    /// sits deep in the list.
    static func slice(
        notes: [StickyNote],
        selectedID: String?,
        maxVisibleTabs: Int
    ) -> (active: StickyNote?, shingleTabs: [StickyNote], overflowCount: Int) {
        let sorted = notes.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.modified > $1.modified
        }
        guard !sorted.isEmpty else { return (nil, [], 0) }
        let active = selectedID.flatMap { id in sorted.first { $0.id == id } } ?? sorted.first
        let others = sorted.filter { $0.id != active?.id }
        let shingleLimit = max(0, maxVisibleTabs - 1)
        let overflow = max(0, sorted.count - maxVisibleTabs)
        return (active, Array(others.prefix(shingleLimit)), overflow)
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

    let storageDir: URL
    private(set) var hasLoaded = false

    @Published private(set) var notes: [StickyNote] = []
    @Published var selectedNoteID: String?
    /// Session-only pin state. Never decoded from notes.json.
    @Published private(set) var pinnedIDs: Set<String> = []

    var onToast: ((String) -> Void)?

    private var saveWork: DispatchWorkItem?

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
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            notes = payload.notes
            selectedNoteID = payload.selectedNoteId.flatMap { id in
                notes.contains(where: { $0.id == id }) ? id : nil
            } ?? notes.first?.id
        } catch {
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

    var sortedNotes: [StickyNote] {
        notes.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.modified > $1.modified
        }
    }

    var activeNote: StickyNote? {
        selectedNoteID.flatMap(note(id:)) ?? sortedNotes.first
    }

    // MARK: Mutations

    @discardableResult
    func create(defaultColorIndex: Int = 0) -> StickyNote {
        loadIfNeeded()
        var fresh = StickyNote()
        fresh.color = ((defaultColorIndex % StickyNoteColor.all.count) + StickyNoteColor.all.count)
            % StickyNoteColor.all.count
        fresh.order = (notes.map(\.order).min() ?? 0) - 1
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

    func delete(id: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes.remove(at: index)
        pinnedIDs.remove(id)
        if selectedNoteID == id { selectedNoteID = sortedNotes.first?.id }
        scheduleSave()
    }

    /// Drop a still-blank note created just for the empty deck, but only when
    /// the library would not become empty.
    func cleanupUnusedBlankNote(id: String) {
        guard notes.count > 1,
              let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let note = notes[index]
        let blank = note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard blank else { return }
        notes.remove(at: index)
        pinnedIDs.remove(id)
        if selectedNoteID == id { selectedNoteID = sortedNotes.first?.id }
        scheduleSave()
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
    }
}

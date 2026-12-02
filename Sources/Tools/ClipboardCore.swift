import Foundation
import AppKit
import CryptoKit
import Vision

// Portions adapted from Maccy (https://github.com/p0deje/Maccy),
// Copyright (c) 2025 Alex Rodionov, MIT License. See THIRD_PARTY_NOTICES.md.
//
// Trimmed for KuroCat: SwiftData replaced with atomic `history.json` + SHA-256
// `blobs/`, Fuse replaced with a zero-dependency weighted subsequence matcher,
// SwiftHEXColors replaced with a native parser, and `@Model`/`@Observable`
// removed so the file compiles with a bare `swiftc` invocation.

@available(macOS 14.0, *)
enum ClipboardSearchMode: String, CaseIterable, Equatable {
    case exact
    case fuzzy
    case regexp
    case mixed

    var localizedName: String {
        switch self {
        case .exact:
            return L("精确", "Exact", "Точный")
        case .fuzzy:
            return L("模糊", "Fuzzy", "Нечёткий")
        case .regexp:
            return L("正则", "Regex", "Регулярный")
        case .mixed:
            return L("混合", "Mixed", "Смешанный")
        }
    }
}

@available(macOS 14.0, *)
enum ClipboardSortMode: String, CaseIterable, Equatable {
    case lastCopiedAt
    case firstCopiedAt
    case numberOfCopies
}

@available(macOS 14.0, *)
enum ClipboardPinPosition: String, CaseIterable, Equatable {
    case top
    case bottom
}

@available(macOS 14.0, *)
struct ClipboardOptions: Equatable {
    let storageDir: URL
    let maxItems: Int
    let pasteByDefault: Bool
    let searchMode: ClipboardSearchMode
    let sortBy: ClipboardSortMode
    let pinTo: ClipboardPinPosition
    let ignoredApps: [String]
    let ignoreRegexps: [String]

    static func parse(_ config: ToolConfig) throws -> ClipboardOptions {
        let rawStorage = config.options["storageDir"] as? String
            ?? ToolConfigLoader.clipboardDirectory().path
        let expanded = (rawStorage as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw ToolConfigError.invalid(L(
                "config.storageDir 必须是绝对路径",
                "config.storageDir must be an absolute path",
                "config.storageDir должен быть абсолютным путём"
            ))
        }
        let storageDir = URL(fileURLWithPath: expanded).standardizedFileURL

        let rawMax = (config.options["maxItems"] as? NSNumber)?.intValue ?? 200
        let maxItems = min(500, max(20, rawMax))
        let pasteByDefault = config.options["pasteByDefault"] as? Bool ?? false
        let searchMode = (config.options["searchMode"] as? String)
            .flatMap(ClipboardSearchMode.init(rawValue:)) ?? .mixed
        let sortBy = (config.options["sortBy"] as? String)
            .flatMap(ClipboardSortMode.init(rawValue:)) ?? .lastCopiedAt
        let pinTo = (config.options["pinTo"] as? String)
            .flatMap(ClipboardPinPosition.init(rawValue:)) ?? .top
        let ignoredApps = (config.options["ignoredApps"] as? [String]) ?? []
        let ignoreRegexps = (config.options["ignoreRegexps"] as? [String]) ?? []

        return ClipboardOptions(
            storageDir: storageDir,
            maxItems: maxItems,
            pasteByDefault: pasteByDefault,
            searchMode: searchMode,
            sortBy: sortBy,
            pinTo: pinTo,
            ignoredApps: ignoredApps,
            ignoreRegexps: ignoreRegexps
        )
    }
}

@available(macOS 14.0, *)
struct ClipboardCapturedContent: Equatable {
    let type: String
    let data: Data
}

@available(macOS 14.0, *)
enum ClipboardImageNormalization {
    static let maximumItemBytes = 20 * 1024 * 1024
    static let tiffTranscodeThresholdBytes = 2 * 1024 * 1024

    private static let compressedImageTypes: Set<String> = [
        "public.png", "public.jpeg", "public.heic"
    ]
    private static let textTypes: Set<String> = [
        "public.utf8-plain-text", "public.plain-text", "public.file-url"
    ]

    /// Drops the redundant uncompressed TIFF that Retina screenshots place
    /// next to a compressed PNG, transcodes large TIFF-only copies, and keeps
    /// the persisted item under the 20 MB cap.
    static func normalize(
        _ contents: [ClipboardCapturedContent],
        tiffToPNG: (Data) -> Data? = defaultTiffToPNG
    ) -> [ClipboardCapturedContent] {
        var result = contents

        if result.contains(where: { compressedImageTypes.contains($0.type) }) {
            result.removeAll { $0.type == "public.tiff" }
        }

        if let index = result.firstIndex(where: { $0.type == "public.tiff" }),
           result[index].data.count > tiffTranscodeThresholdBytes,
           let png = tiffToPNG(result[index].data) {
            result[index] = ClipboardCapturedContent(type: "public.png", data: png)
        }

        func totalBytes() -> Int {
            result.reduce(0) { $0 + $1.data.count }
        }

        while totalBytes() > maximumItemBytes {
            guard let largest = result.enumerated().max(by: { $0.element.data.count < $1.element.data.count }),
                  largest.element.data.count > 0 else { break }
            result.remove(at: largest.offset)
        }

        return result
    }

    static func defaultTiffToPNG(_ data: Data) -> Data? {
        guard let representation = NSBitmapImageRep(data: data) else { return nil }
        return representation.representation(using: .png, properties: [:])
    }
}

@available(macOS 14.0, *)
struct ClipboardContentRecord: Codable, Equatable {
    let type: String
    let text: String?
    let blob: String?
    let byteCount: Int

    init(type: String, text: String? = nil, blob: String? = nil, byteCount: Int = 0) {
        self.type = type
        self.text = text
        self.blob = blob
        self.byteCount = byteCount
    }

    /// `byteCount` is advisory metadata: v1 files written by another platform
    /// (or by hand, as documented in the spec) may omit it. A missing value
    /// must not reset the whole history.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        blob = try container.decodeIfPresent(String.self, forKey: .blob)
        byteCount = try container.decodeIfPresent(Int.self, forKey: .byteCount) ?? 0
    }
}

@available(macOS 14.0, *)
final class ClipboardHistoryItem: Identifiable {
    let id: String
    var title: String
    var application: String?
    var firstCopiedAt: Date
    var lastCopiedAt: Date
    var numberOfCopies: Int
    var pin: String?
    var contents: [ClipboardContentRecord]

    private var cachedDecodedImage: NSImage?

    init(
        id: String = UUID().uuidString,
        title: String = "",
        application: String? = nil,
        firstCopiedAt: Date = Date(),
        lastCopiedAt: Date = Date(),
        numberOfCopies: Int = 1,
        pin: String? = nil,
        contents: [ClipboardContentRecord] = []
    ) {
        self.id = id
        self.title = title
        self.application = application
        self.firstCopiedAt = firstCopiedAt
        self.lastCopiedAt = lastCopiedAt
        self.numberOfCopies = numberOfCopies
        self.pin = pin
        self.contents = contents
    }

    /// Maccy's pin alphabet with the delete (`⌥⌫`), pin (`⌥P`) and preview
    /// (`⌃Space`) keys removed so pinned letters never collide with chords.
    static let supportedPins: Set<String> = [
        "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l",
        "m", "n", "o", "r", "s", "t", "u", "x", "y",
        "[", "]", ";", "'", ".", "/", "-", "=", "\\"
    ]

    static func sortedPins(_ pins: some Sequence<String>) -> [String] {
        pins.sorted { lhs, rhs in
            let lhsIsLetter = lhs.first?.isLetter ?? false
            let rhsIsLetter = rhs.first?.isLetter ?? false
            return lhsIsLetter == rhsIsLetter ? lhs < rhs : lhsIsLetter
        }
    }

    private static let transientTypes: Set<String> = [
        "x.nspasteboard.ModifiedType",
        "cc.kurocat.clipboard.self",
        "com.apple.linkpresentation.metadata",
        "com.apple.WebKit.custom-pasteboard-data",
        "org.nspasteboard.source",
        "org.chromium.web-custom-data",
        "org.chromium.source-url",
        "org.chromium.internal.source-rfh-token",
        "com.apple.notes.richtext"
    ]

    private static let imageTypes: Set<String> = [
        "public.png", "public.tiff", "public.jpeg", "public.heic"
    ]

    private static let universalTextTypes: Set<String> = [
        "public.html", "public.tiff", "public.png", "public.jpeg",
        "public.rtf", "public.utf8-plain-text", "public.plain-text",
        "public.heic"
    ]

    var isUniversalClipboard: Bool {
        contents.contains {
            $0.type == ClipboardPasteboardFilter.universalClipboardType.rawValue
        }
    }

    var universalClipboardImageURL: URL? {
        guard isUniversalClipboard else { return nil }
        let inlineLoader: (ClipboardContentRecord) -> Data? = { record in
            record.text.map { Data($0.utf8) }
        }
        return fileURLs(dataLoader: inlineLoader).first {
            $0.pathExtension.lowercased() == "jpeg"
        }
    }

    var universalClipboardText: Bool {
        guard isUniversalClipboard else { return false }
        return contents.contains { Self.universalTextTypes.contains($0.type) }
    }

    func supersedes(_ other: ClipboardHistoryItem, dataLoader: (ClipboardContentRecord) -> Data?) -> Bool {
        other.contents
            .filter { !Self.transientTypes.contains($0.type) }
            .allSatisfy { content in
                contents.contains { mine in
                    Self.recordsMatch(mine, content, dataLoader: dataLoader)
                }
            }
    }

    /// Blob names are SHA-256 digests and inline text is already in memory, so
    /// duplicate detection never needs to re-read image blobs from disk.
    private static func recordsMatch(
        _ lhs: ClipboardContentRecord,
        _ rhs: ClipboardContentRecord,
        dataLoader: (ClipboardContentRecord) -> Data?
    ) -> Bool {
        guard lhs.type == rhs.type else { return false }
        if let lhsBlob = lhs.blob, let rhsBlob = rhs.blob {
            return lhsBlob == rhsBlob
        }
        if let lhsText = lhs.text, let rhsText = rhs.text {
            return lhsText == rhsText
        }
        guard let rhsData = dataLoader(rhs),
              let lhsData = dataLoader(lhs) else { return false }
        return lhsData == rhsData
    }

    func data(for record: ClipboardContentRecord, dataLoader: (ClipboardContentRecord) -> Data?) -> Data? {
        dataLoader(record)
    }

    func text(dataLoader: (ClipboardContentRecord) -> Data?) -> String? {
        guard let record = contents.first(where: { $0.type == "public.utf8-plain-text" || $0.type == "public.plain-text" }) else {
            return nil
        }
        if let text = record.text { return text }
        guard let data = dataLoader(record) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    var hasPlainText: Bool { text(dataLoader: { _ in nil }) != nil || contents.contains { $0.text != nil } }

    var hasRichText: Bool {
        contents.contains { $0.type == "public.rtf" || $0.type == "public.html" }
    }

    var hasImage: Bool {
        contents.contains { Self.imageTypes.contains($0.type) }
            || universalClipboardImageURL != nil
    }

    func fileURLs(dataLoader: (ClipboardContentRecord) -> Data?) -> [URL] {
        guard !universalClipboardText else { return [] }
        return contents
            .filter { $0.type == "public.file-url" }
            .compactMap { record in
                guard let data = dataLoader(record) else { return nil }
                return URL(dataRepresentation: data, relativeTo: nil, isAbsolute: true)
            }
    }

    func previewableText(dataLoader: (ClipboardContentRecord) -> Data?) -> String {
        let urls = fileURLs(dataLoader: dataLoader)
        if !urls.isEmpty {
            return urls.compactMap { $0.absoluteString.removingPercentEncoding }.joined(separator: "\n")
        }
        if let text = text(dataLoader: dataLoader), !text.isEmpty {
            return text
        }
        for type in ["public.rtf", "public.html"] {
            if let record = contents.first(where: { $0.type == type }),
               let data = dataLoader(record) {
                let attributed = type == "public.rtf"
                    ? NSAttributedString(rtf: data, documentAttributes: nil)
                    : NSAttributedString(html: data, documentAttributes: nil)
                if let string = attributed?.string, !string.isEmpty {
                    return string
                }
            }
        }
        return title
    }

    func imageData(dataLoader: (ClipboardContentRecord) -> Data?) -> Data? {
        if let record = contents.first(where: { Self.imageTypes.contains($0.type) }) {
            return dataLoader(record)
        }
        guard let url = universalClipboardImageURL else { return nil }
        return try? Data(contentsOf: url)
    }

    func decodedImage(dataLoader: (ClipboardContentRecord) -> Data?) -> NSImage? {
        if let cachedDecodedImage { return cachedDecodedImage }
        guard let data = imageData(dataLoader: dataLoader) else { return nil }
        cachedDecodedImage = NSImage(data: data)
        return cachedDecodedImage
    }

    func clearDecodedImageCache() {
        cachedDecodedImage?.recache()
        cachedDecodedImage = nil
    }

    static func generateTitle(
        from contents: [ClipboardContentRecord],
        dataLoader: (ClipboardContentRecord) -> Data?
    ) -> String {
        let item = ClipboardHistoryItem(contents: contents)
        guard item.imageData(dataLoader: dataLoader) == nil else {
            // OCR fills this in asynchronously; an empty title means "pending".
            return ""
        }
        var title = item.previewableText(dataLoader: dataLoader).shortened(to: 1_000)
        title = title.removingScalarsUnsafeForTitleLayout()
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        title = title
            .replacingOccurrences(of: "\n", with: "⏎")
            .replacingOccurrences(of: "\t", with: "⇥")
        return title
    }

    private static let textRecognitionQueue = DispatchQueue(
        label: "cc.kurocat.clipboard.textRecognition",
        qos: .utility
    )

    static func recognizeImageText(data: Data) async -> String? {
        guard data.count <= 10 * 1024 * 1024 else { return nil }
        return await withCheckedContinuation { continuation in
            textRecognitionQueue.async {
                let requestHandler = VNImageRequestHandler(data: data)
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                do {
                    try requestHandler.perform([request])
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let text = request.results?
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
                continuation.resume(returning: (text?.isEmpty ?? true) ? nil : text)
            }
        }
    }
}

@available(macOS 14.0, *)
enum ClipboardQuickKey {
    /// ANSI key codes for the unshifted character. Shift changes
    /// `charactersIgnoringModifiers` (`1` becomes `!`), so digits and symbol
    /// pins are resolved by key code instead of by character.
    static func baseCharacter(forKeyCode keyCode: UInt16) -> String? {
        switch keyCode {
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 33: return "["
        case 30: return "]"
        case 41: return ";"
        case 39: return "'"
        case 47: return "."
        case 44: return "/"
        case 27: return "-"
        case 24: return "="
        case 42: return "\\"
        default: return nil
        }
    }

    static func isQuickSelectModifierSet(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags == .command
            || flags == .option
            || flags == [.option, .shift]
            || flags == [.command, .shift]
    }
}

@available(macOS 14.0, *)
enum ClipboardShortcutBadge {
    static func symbols(
        key: String,
        modifiers: NSEvent.ModifierFlags,
        pasteByDefault: Bool
    ) -> String {
        let flags = modifiers
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let effective: NSEvent.ModifierFlags
        if flags.isEmpty {
            effective = .command
        } else if ClipboardItemAction.resolve(
            modifiers: flags,
            pasteByDefault: pasteByDefault
        ) == .unknown {
            effective = .command
        } else {
            effective = flags
        }

        var prefix = ""
        if effective.contains(.control) { prefix += "⌃" }
        if effective.contains(.option) { prefix += "⌥" }
        if effective.contains(.command) { prefix += "⌘" }
        if effective.contains(.shift) { prefix += "⇧" }
        return prefix + key
    }
}

@available(macOS 14.0, *)
enum ClipboardColorImage {
    static func swatch(for hexText: String) -> NSImage? {
        guard let color = parseColor(hexText) else { return nil }
        let image = NSImage(size: NSSize(width: 12, height: 12))
        image.lockFocus()
        color.drawSwatch(in: NSRect(x: 0, y: 0, width: 12, height: 12))
        image.unlockFocus()
        return image
    }

    static func parseColor(_ text: String) -> NSColor? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.lowercased().hasPrefix("0x") { value.removeFirst(2) }
        guard value.unicodeScalars.allSatisfy({ scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 70)
                || (scalar.value >= 97 && scalar.value <= 102)
        }) else {
            return nil
        }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        guard value.count == 6 || value.count == 8,
              let number = UInt64(value, radix: 16) else {
            return nil
        }
        let hasAlpha = value.count == 8
        let alpha = hasAlpha ? CGFloat(number & 0xFF) / 255 : 1
        let red = CGFloat((number >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        let green = CGFloat((number >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        let blue = CGFloat((number >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

@available(macOS 14.0, *)
enum ClipboardSearch {
    struct Match: Equatable {
        let itemID: String
        let score: Double
        let ranges: [Range<String.Index>]
    }

    static func search(
        query: String,
        mode: ClipboardSearchMode,
        items: [(id: String, title: String)]
    ) -> [Match] {
        guard !query.isEmpty else {
            return items.map { Match(itemID: $0.id, score: 0, ranges: []) }
        }

        switch mode {
        case .exact:
            return exactSearch(query: query, items: items)
        case .regexp:
            return regexpSearch(query: query, items: items)
        case .fuzzy:
            return fuzzySearch(query: query, items: items)
        case .mixed:
            let exact = exactSearch(query: query, items: items)
            if !exact.isEmpty { return exact }
            let regexp = regexpSearch(query: query, items: items)
            if !regexp.isEmpty { return regexp }
            return fuzzySearch(query: query, items: items)
        }
    }

    static func exactSearch(query: String, items: [(id: String, title: String)]) -> [Match] {
        items.compactMap { item in
            guard let range = item.title.range(of: query, options: [.caseInsensitive]) else {
                return nil
            }
            return Match(itemID: item.id, score: 0, ranges: [range])
        }
    }

    static func regexpSearch(query: String, items: [(id: String, title: String)]) -> [Match] {
        guard let regex = try? NSRegularExpression(pattern: query, options: [.caseInsensitive]) else {
            return []
        }
        return items.compactMap { item in
            let nsRange = NSRange(item.title.startIndex..., in: item.title)
            let matches = regex.matches(in: item.title, range: nsRange)
            guard !matches.isEmpty else { return nil }
            let ranges = matches.compactMap { Range($0.range, in: item.title) }
            guard !ranges.isEmpty else { return nil }
            return Match(itemID: item.id, score: 0, ranges: ranges)
        }
    }

    static func fuzzySearch(query: String, items: [(id: String, title: String)]) -> [Match] {
        items
            .compactMap { item -> Match? in
                guard let result = fuzzyMatch(query: query, in: item.title) else { return nil }
                return Match(itemID: item.id, score: result.score, ranges: result.ranges)
            }
            .sorted { $0.score < $1.score }
    }

    /// Weighted subsequence matcher: consecutive characters and word starts
    /// score better (lower). Works per `Character`, so CJK titles match as-is.
    static func fuzzyMatch(
        query: String,
        in title: String
    ) -> (score: Double, ranges: [Range<String.Index>])? {
        guard !query.isEmpty else { return (0, []) }
        let queryChars = Array(query)
        let titleChars = Array(title)
        guard titleChars.count <= 5_000 else { return nil }

        var score = 0.0
        var queryIndex = 0
        var previousMatch = -2
        var ranges: [Range<String.Index>] = []

        for (index, character) in titleChars.enumerated() {
            guard queryIndex < queryChars.count else { break }
            let wanted = String(queryChars[queryIndex]).lowercased()
            guard String(character).lowercased() == wanted else { continue }

            if index == previousMatch + 1 {
                score -= 1.5
            } else {
                score -= 0.4
            }
            if index == 0 || !(titleChars[index - 1].isLetter || titleChars[index - 1].isNumber) {
                score -= 1.2
            }

            let start = title.index(title.startIndex, offsetBy: index)
            let end = title.index(after: start)
            if let last = ranges.last, last.upperBound == start {
                ranges[ranges.count - 1] = last.lowerBound..<end
            } else {
                ranges.append(start..<end)
            }

            previousMatch = index
            queryIndex += 1
        }

        guard queryIndex == queryChars.count else { return nil }
        score += Double(titleChars.count) * 0.01
        return (score, ranges)
    }
}

@available(macOS 14.0, *)
enum ClipboardSorter {
    static func sort(
        _ items: [ClipboardHistoryItem],
        pinOrder: [String],
        by: ClipboardSortMode,
        pinTo: ClipboardPinPosition
    ) -> [ClipboardHistoryItem] {
        let pinned = items.filter { $0.pin != nil }
        let unpinned = items
            .filter { $0.pin == nil }
            .sorted { lhs, rhs in
                switch by {
                case .firstCopiedAt:
                    return lhs.firstCopiedAt > rhs.firstCopiedAt
                case .numberOfCopies:
                    return lhs.numberOfCopies > rhs.numberOfCopies
                case .lastCopiedAt:
                    return lhs.lastCopiedAt > rhs.lastCopiedAt
                }
            }

        let byID = Dictionary(uniqueKeysWithValues: pinned.map { ($0.id, $0) })
        var orderedPinned = pinOrder.compactMap { byID[$0] }
        let orderedIDs = Set(pinOrder)
        orderedPinned += pinned
            .filter { !orderedIDs.contains($0.id) }
            .sorted { $0.lastCopiedAt > $1.lastCopiedAt }

        switch pinTo {
        case .top:
            return orderedPinned + unpinned
        case .bottom:
            return unpinned + orderedPinned
        }
    }
}

@available(macOS 14.0, *)
final class ClipboardStore: ObservableObject {
    static let inlineTextByteLimit = 64 * 1024

    @Published private(set) var items: [ClipboardHistoryItem] = []
    @Published private(set) var pinOrder: [String] = []
    private var toastHandlers: [UUID: (String) -> Void] = [:]

    @discardableResult
    func addToastHandler(_ handler: @escaping (String) -> Void) -> UUID {
        let id = UUID()
        toastHandlers[id] = handler
        return id
    }

    func removeToastHandler(_ id: UUID) {
        toastHandlers.removeValue(forKey: id)
    }

    private func emitToast(_ message: String) {
        for handler in toastHandlers.values {
            handler(message)
        }
    }

    private let storageDir: URL
    private var hasLoaded = false
    private var saveWorkItem: DispatchWorkItem?

    private static var registry: [String: ClipboardStore] = [:]
    private static let registryLock = NSLock()

    private struct StoredItem: Codable {
        var id: String
        var title: String
        var application: String?
        var firstCopiedAt: Double
        var lastCopiedAt: Double
        var numberOfCopies: Int
        var pin: String?
        var contents: [ClipboardContentRecord]
    }

    private struct Document: Codable {
        var version: Int
        var pinOrder: [String]
        var items: [StoredItem]
    }

    private init(storageDir: URL) {
        self.storageDir = storageDir.standardizedFileURL
    }

    static func shared(for storageDir: URL) -> ClipboardStore {
        let key = storageDir.standardizedFileURL.path
        registryLock.lock()
        defer { registryLock.unlock() }
        if let existing = registry[key] { return existing }
        let created = ClipboardStore(storageDir: storageDir)
        registry[key] = created
        return created
    }

    private var historyURL: URL { storageDir.appendingPathComponent("history.json") }
    private var blobsDirectory: URL { storageDir.appendingPathComponent("blobs", isDirectory: true) }

    var storageDirectory: URL { storageDir }

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: storageDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: blobsDirectory, withIntermediateDirectories: true)

        guard fileManager.fileExists(atPath: historyURL.path) else { return }
        do {
            let data = try Data(contentsOf: historyURL)
            let document = try JSONDecoder().decode(Document.self, from: data)
            items = document.items.map { stored in
                ClipboardHistoryItem(
                    id: stored.id,
                    title: stored.title,
                    application: stored.application,
                    firstCopiedAt: Date(timeIntervalSince1970: stored.firstCopiedAt),
                    lastCopiedAt: Date(timeIntervalSince1970: stored.lastCopiedAt),
                    numberOfCopies: stored.numberOfCopies,
                    pin: stored.pin,
                    contents: stored.contents
                )
            }
            pinOrder = document.pinOrder
            collectOrphanBlobs()
        } catch {
            backupCorruptHistory()
            items = []
            pinOrder = []
            emitToast(L(
                "剪贴板历史已损坏，已备份并重新开始",
                "Clipboard history was corrupt; backed it up and started fresh",
                "История буфера обмена повреждена: создана резервная копия"
            ))
        }
    }

    func data(for record: ClipboardContentRecord) -> Data? {
        if let text = record.text { return Data(text.utf8) }
        guard let blob = record.blob else { return nil }
        return try? Data(contentsOf: blobsDirectory.appendingPathComponent(blob))
    }

    @discardableResult
    func add(
        captured: [ClipboardCapturedContent],
        application: String?,
        maxItems: Int,
        runOCR: Bool = true
    ) -> ClipboardHistoryItem? {
        loadIfNeeded()
        guard !captured.isEmpty else { return nil }

        var records: [ClipboardContentRecord] = []
        var pendingBlobs: [String: Data] = [:]

        for content in captured {
            if isInlineTextType(content.type), content.data.count <= Self.inlineTextByteLimit,
               let text = String(data: content.data, encoding: .utf8) {
                records.append(ClipboardContentRecord(
                    type: content.type,
                    text: text,
                    byteCount: content.data.count
                ))
            } else {
                let blob = blobName(for: content)
                records.append(ClipboardContentRecord(
                    type: content.type,
                    blob: blob,
                    byteCount: content.data.count
                ))
                pendingBlobs[blob] = content.data
            }
        }

        let loader: (ClipboardContentRecord) -> Data? = { record in
            if let text = record.text { return Data(text.utf8) }
            if let blob = record.blob, let pending = pendingBlobs[blob] { return pending }
            return self.data(for: record)
        }

        let candidate = ClipboardHistoryItem(
            title: ClipboardHistoryItem.generateTitle(from: records, dataLoader: loader),
            application: application,
            contents: records
        )

        if let existing = items.first(where: { $0.supersedes(candidate, dataLoader: loader) }) {
            existing.lastCopiedAt = Date()
            existing.numberOfCopies += 1
            if existing.title.isEmpty {
                existing.title = candidate.title
            }
            scheduleSave()
            return existing
        }

        for (name, data) in pendingBlobs {
            let url = blobsDirectory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) {
                try? data.write(to: url, options: .atomic)
            }
        }

        items.append(candidate)
        enforceLimit(maxItems)
        scheduleSave()
        collectOrphanBlobs()

        if runOCR, candidate.title.isEmpty,
           let imageData = candidate.imageData(dataLoader: data(for:)) {
            let itemID = candidate.id
            Task.detached(priority: .utility) {
                guard let text = await ClipboardHistoryItem.recognizeImageText(data: imageData) else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self,
                          let item = self.items.first(where: { $0.id == itemID }),
                          item.title.isEmpty else { return }
                    item.title = text.shortened(to: 1_000)
                    self.scheduleSave()
                }
            }
        }

        return candidate
    }

    private func isInlineTextType(_ type: String) -> Bool {
        type == "public.utf8-plain-text"
            || type == "public.plain-text"
            || type == "public.file-url"
    }

    private func blobName(for content: ClipboardCapturedContent) -> String {
        let digest = SHA256.hash(data: content.data)
            .map { String(format: "%02x", $0) }
            .joined()
        return digest + blobExtension(for: content.type)
    }

    private func blobExtension(for type: String) -> String {
        switch type {
        case "public.png": return ".png"
        case "public.tiff": return ".tiff"
        case "public.jpeg": return ".jpg"
        case "public.heic": return ".heic"
        case "public.rtf": return ".rtf"
        case "public.html": return ".html"
        default: return ".bin"
        }
    }

    private func enforceLimit(_ maxItems: Int) {
        let limit = min(500, max(20, maxItems))
        var unpinned = items.filter { $0.pin == nil }
        guard unpinned.count > limit else { return }
        unpinned.sort { $0.lastCopiedAt < $1.lastCopiedAt }
        let removeCount = unpinned.count - limit
        let removed = Set(unpinned.prefix(removeCount).map(\.id))
        items.removeAll { removed.contains($0.id) }
    }

    func togglePin(id: String) -> String? {
        loadIfNeeded()
        guard let item = items.first(where: { $0.id == id }) else { return nil }

        if item.pin != nil {
            item.pin = nil
            pinOrder.removeAll { $0 == id }
            scheduleSave()
            return nil
        }

        let assigned = Set(items.compactMap(\.pin))
        let available = ClipboardHistoryItem.sortedPins(
            ClipboardHistoryItem.supportedPins.subtracting(assigned)
        )
        guard let pin = available.first else { return nil }
        item.pin = pin
        pinOrder.removeAll { $0 == id }
        pinOrder.append(id)
        scheduleSave()
        return pin
    }

    func delete(id: String) {
        loadIfNeeded()
        items.removeAll { $0.id == id }
        pinOrder.removeAll { $0 == id }
        scheduleSave()
        collectOrphanBlobs()
    }

    func clearUnpinned() {
        loadIfNeeded()
        let removed = Set(items.filter { $0.pin == nil }.map(\.id))
        items.removeAll { removed.contains($0.id) }
        pinOrder.removeAll { removed.contains($0) }
        scheduleSave()
        collectOrphanBlobs()
    }

    func clearAll() {
        loadIfNeeded()
        items.forEach { $0.clearDecodedImageCache() }
        items = []
        pinOrder = []
        scheduleSave()
        collectOrphanBlobs()
    }

    func recordReuse(id: String) {
        loadIfNeeded()
        guard let item = items.first(where: { $0.id == id }) else { return }
        item.lastCopiedAt = Date()
        item.numberOfCopies += 1
        scheduleSave()
    }

    func clearDecodedImageCaches() {
        items.forEach { $0.clearDecodedImageCache() }
    }

    func flush() {
        // A store that was never loaded this session has no authoritative
        // in-memory state; writing it would erase the on-disk history and GC
        // every blob. Quit / hide / disable paths can hit this.
        guard hasLoaded else { return }
        saveWorkItem?.cancel()
        saveWorkItem = nil
        writeHistory()
        collectOrphanBlobs()
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.writeHistory()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func writeHistory() {
        guard hasLoaded else { return }
        let document = Document(
            version: 1,
            pinOrder: pinOrder,
            items: items.map { item in
                StoredItem(
                    id: item.id,
                    title: item.title,
                    application: item.application,
                    firstCopiedAt: item.firstCopiedAt.timeIntervalSince1970,
                    lastCopiedAt: item.lastCopiedAt.timeIntervalSince1970,
                    numberOfCopies: item.numberOfCopies,
                    pin: item.pin,
                    contents: item.contents
                )
            }
        )
        guard let data = try? JSONEncoder().encode(document) else { return }
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        try? data.write(to: historyURL, options: .atomic)
    }

    private func collectOrphanBlobs() {
        guard hasLoaded else { return }
        let referenced = Set(items.flatMap { $0.contents.compactMap(\.blob) })
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: blobsDirectory,
            includingPropertiesForKeys: nil
        ) else { return }
        for file in files where !referenced.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func backupCorruptHistory() {
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = storageDir.appendingPathComponent("history.corrupt-\(stamp).json")
        try? FileManager.default.moveItem(at: historyURL, to: backup)
    }
}

@available(macOS 14.0, *)
private extension String {
    func shortened(to maxLength: Int) -> String {
        guard let end = index(startIndex, offsetBy: maxLength, limitedBy: endIndex),
              end != endIndex else {
            return self
        }
        return String(self[startIndex..<end])
    }

    func removingScalarsUnsafeForTitleLayout() -> String {
        let unsafe: Set<Unicode.Scalar> = ["\u{FFFC}"]
        guard unicodeScalars.contains(where: { unsafe.contains($0) }) else { return self }
        var view = String.UnicodeScalarView()
        for scalar in unicodeScalars where !unsafe.contains(scalar) {
            view.append(scalar)
        }
        return String(view)
    }
}

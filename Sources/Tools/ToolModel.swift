import Foundation
import CoreFoundation
import AppKit
import Carbon
import ImageIO

// MARK: - Tool configuration

struct ToolConfig {
    let id: String
    let type: String
    let title: String
    let iconKey: String
    let order: Int
    let enabled: Bool
    let options: [String: Any]
    let sourceURL: URL
}

struct ToolLoadIssue: Equatable {
    let filename: String
    let message: String
}

enum ToolConfigError: Error, LocalizedError, Equatable {
    case unreadable
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return L("无法读取文件", "Cannot read file", "Не удалось прочитать файл")
        case .invalid(let message):
            return message
        }
    }
}

enum ToolConfigLoader {
    static let maximumFiles = 32
    static let maximumFileBytes = 64 * 1024
    static let stickyNotesSeededKey = "KuroCat.DefaultStickyNotesSeeded"
    static let clipboardSeededKey = "KuroCat.DefaultClipboardSeeded"
    static let imageProcessorSeededKey = "KuroCat.Tools.SeededImageProcessorV1"

    private static func supportDirectory() -> URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    static func toolsDirectory() -> URL {
        supportDirectory().appendingPathComponent("KuroCat/tools", isDirectory: true)
    }

    static func notesDirectory() -> URL {
        supportDirectory().appendingPathComponent("KuroCat/notes", isDirectory: true)
    }

    static func clipboardDirectory() -> URL {
        supportDirectory().appendingPathComponent("KuroCat/clipboard", isDirectory: true)
    }

    static func quickAccessDirectory() -> URL {
        toolsDirectory()
            .deletingLastPathComponent()
            .appendingPathComponent("QuickAccess", isDirectory: true)
    }

    /// Creates the default Quick Access folder and a `quick-access.json` tool
    /// when the user has no tool configs yet.
    static func ensureDefaultConfigIfNeeded() {
        let fileManager = FileManager.default
        let tools = toolsDirectory()
        let quickAccess = quickAccessDirectory()
        try? fileManager.createDirectory(at: tools, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: quickAccess, withIntermediateDirectories: true)

        let existing = (try? fileManager.contentsOfDirectory(
            at: tools,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension.lowercased() == "json" } ?? []
        guard existing.isEmpty else { return }

        let config: [String: Any] = [
            "schemaVersion": 1,
            "id": "quick-access",
            "type": "fileMenu",
            "title": L("快速访问", "Quick Access", "Быстрый доступ"),
            "icon": "supermenu",
            "order": 0,
            "config": [
                "root": quickAccess.path,
                "showHidden": false,
                "sort": "foldersFirst"
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        try? data.write(to: tools.appendingPathComponent("quick-access.json"))
    }

    /// Creates the default Sticky Notes tool config once, including for users
    /// upgrading from a build that predates the tool. The `UserDefaults` flag
    /// makes the seed one-time: deleting or hiding the tool never brings it
    /// back on the next launch.
    static func ensureDefaultStickyNotesIfNeeded(
        toolsDirectory: URL = ToolConfigLoader.toolsDirectory(),
        notesDirectory: URL = ToolConfigLoader.notesDirectory(),
        defaults: UserDefaults = .standard
    ) {
        guard !defaults.bool(forKey: stickyNotesSeededKey) else { return }

        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: toolsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: notesDirectory, withIntermediateDirectories: true)

        let existing = (try? fileManager.contentsOfDirectory(
            at: toolsDirectory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension.lowercased() == "json" } ?? []
        let alreadyConfigured = existing.contains { url in
            if url.lastPathComponent == "sticky-notes.json" { return true }
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return false }
            return root["type"] as? String == "stickyNotes"
        }
        guard !alreadyConfigured else {
            defaults.set(true, forKey: stickyNotesSeededKey)
            return
        }

        let config: [String: Any] = [
            "schemaVersion": 1,
            "id": "sticky-notes",
            "type": "stickyNotes",
            "title": L("便签", "Sticky Notes", "Заметки"),
            "icon": "noty",
            "order": 10,
            "enabled": true,
            "config": [
                "storageDir": notesDirectory.path,
                "maxVisibleTabs": 5
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        // Only consume the one-time flag once the file really landed, so a
        // permissions/disk failure is retried on the next launch.
        do {
            try data.write(to: toolsDirectory.appendingPathComponent("sticky-notes.json"))
            defaults.set(true, forKey: stickyNotesSeededKey)
        } catch {
            return
        }
    }

    /// Creates the default Clipboard tool config once (macOS 14+). The one-time
    /// flag means deleting or hiding the tool never brings it back.
    static func ensureDefaultClipboardIfNeeded(
        toolsDirectory: URL = ToolConfigLoader.toolsDirectory(),
        clipboardDirectory: URL = ToolConfigLoader.clipboardDirectory(),
        defaults: UserDefaults = .standard
    ) {
        guard !defaults.bool(forKey: clipboardSeededKey) else { return }

        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: toolsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: clipboardDirectory, withIntermediateDirectories: true)

        let existing = (try? fileManager.contentsOfDirectory(
            at: toolsDirectory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension.lowercased() == "json" } ?? []
        let alreadyConfigured = existing.contains { url in
            if url.lastPathComponent == "clipboard.json" { return true }
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return false }
            return root["type"] as? String == "clipboard"
        }
        guard !alreadyConfigured else {
            defaults.set(true, forKey: clipboardSeededKey)
            return
        }

        let config: [String: Any] = [
            "schemaVersion": 1,
            "id": "clipboard",
            "type": "clipboard",
            "title": L("剪贴板", "Clipboard", "Буфер обмена"),
            "icon": "maccy",
            "order": 20,
            "enabled": true,
            "config": [
                "storageDir": clipboardDirectory.path,
                "maxItems": 200,
                "pasteByDefault": false,
                "searchMode": "mixed",
                "sortBy": "lastCopiedAt",
                "pinTo": "top",
                "ignoredApps": [],
                "ignoreRegexps": []
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        do {
            try data.write(to: toolsDirectory.appendingPathComponent("clipboard.json"))
            defaults.set(true, forKey: clipboardSeededKey)
        } catch {
            return
        }
    }

    static let screenshotSeededKey = "KuroCat.DefaultScreenshotSeeded"

    /// Seeds `screenshot.json` once on macOS 14+, right next to an existing
    /// `quick-access.json`. macOS 11–13 never seeds this file. Deleting the
    /// file afterwards must not resurrect it.
    static func ensureDefaultScreenshotConfigIfNeeded(
        toolsDirectory: URL = toolsDirectory(),
        defaults: UserDefaults = .standard,
        isSupported: Bool = ScreenshotAvailability.isSupportedHere
    ) {
        guard isSupported else { return }
        guard !defaults.bool(forKey: screenshotSeededKey) else { return }

        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: toolsDirectory, withIntermediateDirectories: true)
        let existing = (try? fileManager.contentsOfDirectory(
            at: toolsDirectory,
            includingPropertiesForKeys: nil
        )) ?? []

        let alreadyConfigured = existing.contains { url in
            guard url.pathExtension.lowercased() == "json" else { return false }
            if url.lastPathComponent == "screenshot.json" { return true }
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data),
                  let object = root as? [String: Any],
                  let type = object["type"] as? String else { return false }
            return type == "screenshot"
        }
        guard !alreadyConfigured else {
            defaults.set(true, forKey: screenshotSeededKey)
            return
        }

        let config: [String: Any] = [
            "schemaVersion": 1,
            "id": "screenshot",
            "type": "screenshot",
            "title": L("截图", "Screenshot", "Снимок экрана"),
            "icon": "screenshot",
            "order": 1,
            "config": [
                "saveDirectory": "~/Desktop",
                "imageFormat": "png",
                "includeKuroCat": false
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        do {
            try data.write(to: toolsDirectory.appendingPathComponent("screenshot.json"))
            defaults.set(true, forKey: screenshotSeededKey)
        } catch {
            return
        }
    }

    /// Creates the default Image Processor tool config once. Existing installs
    /// upgrade in place: the seed runs even when a `quick-access.json` already
    /// exists, and the one-time flag stops a deleted or hidden tool from coming
    /// back on the next launch. Callers gate this to Apple Silicon.
    static func ensureDefaultImageProcessorIfNeeded(
        toolsDirectory: URL = ToolConfigLoader.toolsDirectory(),
        defaults: UserDefaults = .standard
    ) {
        guard !defaults.bool(forKey: imageProcessorSeededKey) else { return }

        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: toolsDirectory, withIntermediateDirectories: true)

        let existing = (try? fileManager.contentsOfDirectory(
            at: toolsDirectory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension.lowercased() == "json" } ?? []
        let alreadyConfigured = existing.contains { url in
            if url.lastPathComponent == "image-processor.json" { return true }
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return false }
            return root["type"] as? String == "imageProcessor"
        }
        guard !alreadyConfigured else {
            defaults.set(true, forKey: imageProcessorSeededKey)
            return
        }

        let config: [String: Any] = [
            "schemaVersion": 1,
            "id": "image-processor",
            "type": "imageProcessor",
            "title": L("图片处理", "Image Processor", "Обработка изображений"),
            "icon": "image",
            "order": 20,
            "enabled": true,
            "config": [
                "defaultMode": "compress",
                "defaultFormat": "jpeg",
                "defaultQuality": 80,
                "outputSuffix": "_compressed"
            ]
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        // Only consume the one-time flag once the file really landed, so a
        // permissions/disk failure is retried on the next launch.
        do {
            try data.write(to: toolsDirectory.appendingPathComponent("image-processor.json"))
            defaults.set(true, forKey: imageProcessorSeededKey)
        } catch {
            return
        }
    }

    static func load(directory: URL) -> (configs: [ToolConfig], issues: [ToolLoadIssue]) {
        var configs: [ToolConfig] = []
        var issues: [ToolLoadIssue] = []
        var seenIDs = Set<String>()

        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return ([], [])
        }

        let jsonURLs = urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        for (index, url) in jsonURLs.enumerated() {
            let filename = url.lastPathComponent
            if index >= maximumFiles {
                issues.append(ToolLoadIssue(
                    filename: filename,
                    message: L(
                        "最多只能加载 \(maximumFiles) 个工具配置",
                        "At most \(maximumFiles) tool configs can be loaded",
                        "Можно загрузить не более \(maximumFiles) конфигураций инструментов"
                    )
                ))
                continue
            }

            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize,
               size > maximumFileBytes {
                issues.append(ToolLoadIssue(
                    filename: filename,
                    message: L(
                        "文件超过 \(maximumFileBytes / 1024) KB 上限",
                        "File exceeds the \(maximumFileBytes / 1024) KB limit",
                        "Файл превышает лимит \(maximumFileBytes / 1024) КБ"
                    )
                ))
                continue
            }

            do {
                let data = try Data(contentsOf: url)
                let config = try parse(data: data, filename: filename, sourceURL: url)
                if seenIDs.contains(config.id) {
                    issues.append(ToolLoadIssue(
                        filename: filename,
                        message: L(
                            "id「\(config.id)」与其他工具重复",
                            "id \"\(config.id)\" duplicates another tool",
                            "id «\(config.id)» повторяется у другого инструмента"
                        )
                    ))
                    continue
                }
                seenIDs.insert(config.id)
                configs.append(config)
            } catch let error as ToolConfigError {
                let message: String
                switch error {
                case .unreadable:
                    message = L("无法读取文件", "Cannot read file", "Не удалось прочитать файл")
                case .invalid(let reason):
                    message = reason
                }
                issues.append(ToolLoadIssue(filename: filename, message: message))
            } catch {
                issues.append(ToolLoadIssue(filename: filename, message: error.localizedDescription))
            }
        }

        return (configs, issues)
    }

    static func parse(data: Data, filename: String, sourceURL: URL) throws -> ToolConfig {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ToolConfigError.invalid(L(
                "JSON 语法错误：\(error.localizedDescription)",
                "JSON syntax error: \(error.localizedDescription)",
                "Ошибка синтаксиса JSON: \(error.localizedDescription)"
            ))
        }
        guard let root = object as? [String: Any] else {
            throw ToolConfigError.invalid(L(
                "根节点必须是 JSON 对象",
                "The root must be a JSON object",
                "Корень должен быть JSON-объектом"
            ))
        }

        guard let rawVersion = root["schemaVersion"] else {
            throw ToolConfigError.invalid(L(
                "缺少 schemaVersion，这不是 KuroCat 工具配置",
                "schemaVersion is missing; this is not a KuroCat tool config",
                "Нет schemaVersion — это не конфигурация инструмента KuroCat"
            ))
        }
        guard let version = integerValue(rawVersion) else {
            throw ToolConfigError.invalid(L(
                "schemaVersion 必须是整数",
                "schemaVersion must be an integer",
                "schemaVersion должно быть целым числом"
            ))
        }
        if version > 1 {
            throw ToolConfigError.invalid(L(
                "这个工具配置使用了更新的格式（schemaVersion \(version)），请先更新 KuroCat",
                "This tool config uses a newer format (schemaVersion \(version)). Please update KuroCat first",
                "Конфигурация использует более новый формат (schemaVersion \(version)). Сначала обновите KuroCat"
            ))
        }
        if version < 1 {
            throw ToolConfigError.invalid(L(
                "schemaVersion 无效",
                "schemaVersion is invalid",
                "Недопустимое значение schemaVersion"
            ))
        }

        guard let rawType = root["type"] else {
            throw ToolConfigError.invalid(L("缺少 type", "type is missing", "Нет type"))
        }
        guard let type = rawType as? String, !type.isEmpty else {
            throw ToolConfigError.invalid(L(
                "type 必须是非空字符串",
                "type must be a non-empty string",
                "type должно быть непустой строкой"
            ))
        }

        let derivedID = URL(fileURLWithPath: filename)
            .deletingPathExtension()
            .lastPathComponent
        let id: String
        if let rawID = root["id"] {
            guard let explicit = rawID as? String else {
                throw ToolConfigError.invalid(L("id 必须是字符串", "id must be a string", "id должно быть строкой"))
            }
            guard isValidExplicitID(explicit) else {
                throw ToolConfigError.invalid(L(
                    "id 只能包含字母、数字、下划线和连字符，且不超过 32 个字符",
                    "id may only contain letters, digits, underscores and hyphens, and must be at most 32 characters",
                    "id может содержать только буквы, цифры, подчёркивания и дефисы, не более 32 символов"
                ))
            }
            id = explicit
        } else {
            guard !derivedID.isEmpty else {
                throw ToolConfigError.invalid(L(
                    "无法从文件名推导 id",
                    "Cannot derive an id from the file name",
                    "Не удалось получить id из имени файла"
                ))
            }
            id = derivedID
        }

        let title: String
        if let rawTitle = root["title"] {
            guard let value = rawTitle as? String else {
                throw ToolConfigError.invalid(L("title 必须是字符串", "title must be a string", "title должно быть строкой"))
            }
            guard !value.isEmpty, value.count <= 40 else {
                throw ToolConfigError.invalid(L(
                    "title 必须是 1–40 个字符",
                    "title must be 1–40 characters",
                    "title должно содержать 1–40 символов"
                ))
            }
            title = value
        } else {
            title = id
        }

        let iconKey: String
        if let rawIcon = root["icon"] {
            guard let value = rawIcon as? String else {
                throw ToolConfigError.invalid(L("icon 必须是字符串", "icon must be a string", "icon должно быть строкой"))
            }
            iconKey = value
        } else {
            iconKey = ToolIconKey.fallback
        }

        let order = integerValue(root["order"] ?? 0) ?? 0
        let enabled: Bool
        if let rawEnabled = root["enabled"] {
            guard let value = rawEnabled as? Bool else {
                throw ToolConfigError.invalid(L(
                    "enabled 必须是布尔值",
                    "enabled must be a boolean",
                    "enabled должно быть логическим значением"
                ))
            }
            enabled = value
        } else {
            enabled = true
        }

        let options: [String: Any]
        if let rawOptions = root["config"] {
            guard let value = rawOptions as? [String: Any] else {
                throw ToolConfigError.invalid(L("config 必须是对象", "config must be an object", "config должно быть объектом"))
            }
            options = value
        } else {
            options = [:]
        }

        return ToolConfig(
            id: id,
            type: type,
            title: title,
            iconKey: iconKey,
            order: order,
            enabled: enabled,
            options: options,
            sourceURL: sourceURL
        )
    }

    private static func integerValue(_ value: Any) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        let double = number.doubleValue
        guard double == double.rounded() else { return nil }
        return number.intValue
    }

    private static func isValidExplicitID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 32 else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            scalar.value == 45 || scalar.value == 95
                || (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
        }
    }
}

enum ToolIconKey {
    static let fallback = "grid"
    static let known = [
        "folder", "doc", "star", "clock", "link", "grid",
        "terminal", "image", "music", "code", "download", "home",
        "supermenu", "noty", "note", "maccy", "clipboard", "screenshot"
    ]

    private static let symbols: [String: String] = [
        "folder": "folder",
        "doc": "doc.text",
        "star": "star",
        "clock": "clock",
        "link": "link",
        "grid": "square.grid.2x2",
        "terminal": "terminal",
        "image": "photo",
        "music": "music.note",
        "code": "curlybraces",
        "download": "arrow.down.circle",
        "home": "house",
        "noty": "note.text",
        "note": "note.text",
        "maccy": "doc.on.clipboard",
        "clipboard": "doc.on.clipboard",
        "screenshot": "scissors"
    ]

    static func sfSymbol(for key: String) -> String {
        symbols[key] ?? symbols[fallback]!
    }

    /// Bundled template PDFs for keys that ship their own artwork.
    static func image(for key: String, side: CGFloat) -> NSImage? {
        let bundledTemplate: String?
        switch key {
        case "supermenu": bundledTemplate = "MenuBarIconTemplate"
        case "noty": bundledTemplate = "NotyIconTemplate"
        case "maccy": bundledTemplate = "MaccyIconTemplate"
        case "image": bundledTemplate = "ImageProcessorIconTemplate"
        default: bundledTemplate = nil
        }
        if let bundledTemplate,
           let url = Bundle.main.url(forResource: bundledTemplate, withExtension: "pdf"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = true
            image.size = NSSize(width: side, height: side)
            return image
        }
        if key == "screenshot",
           let url = Bundle.main.url(forResource: "crop_image_icon", withExtension: "pdf"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = true
            image.size = NSSize(width: side, height: side)
            return image
        }
        guard let image = NSImage(
            systemSymbolName: sfSymbol(for: key),
            accessibilityDescription: nil
        ) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: side, height: side)
        return image
    }
}

// MARK: - Image processor configuration

/// Top-level workflow of the image tool. Compress keeps each source format;
/// Convert forces one target format for the whole queue.
enum ImageProcessorMode: String, CaseIterable {
    case compress
    case convert
}

enum ImageOutputFormat: String, CaseIterable {
    case jpeg
    case png
    case webp
    case heic
    case tiff
    case bmp
    case gif
    case avif

    /// Formats the engine can encode on this system. JPEG / PNG / WebP / TIFF /
    /// BMP / GIF are always offered; HEIC / AVIF depend on the running macOS.
    static func availableFormats() -> [ImageOutputFormat] {
        let identifiers = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        return allCases.filter { format in
            switch format {
            case .jpeg, .png, .webp, .tiff, .bmp, .gif:
                return true
            case .heic:
                return identifiers.contains("public.heic")
                    || identifiers.contains("public.heif")
            case .avif:
                return identifiers.contains("public.avif")
            }
        }
    }

    /// Convert-mode menu order, grouped by common use. The controller inserts a
    /// separator after AVIF when both halves are present.
    static func conversionMenuOrder() -> [ImageOutputFormat] {
        let available = Set(availableFormats())
        return [.jpeg, .png, .webp, .heic, .avif, .gif, .tiff, .bmp]
            .filter { available.contains($0) }
    }

    /// Name shown in menus and summaries; deliberately no engine names.
    var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .webp: return "WebP"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        case .bmp: return "BMP"
        case .gif: return "GIF"
        case .avif: return "AVIF"
        }
    }
}

struct ImageProcessorOptions: Equatable {
    let defaultMode: ImageProcessorMode
    let defaultFormat: ImageOutputFormat
    let defaultQuality: Int
    let outputSuffix: String

    static let fallbackMode: ImageProcessorMode = .compress
    static let fallbackFormat: ImageOutputFormat = .jpeg
    static let defaultQuality = 80
    static let defaultOutputSuffix = "_compressed"

    static func parse(_ config: ToolConfig) throws -> ImageProcessorOptions {
        let mode = (config.options["defaultMode"] as? String)
            .flatMap { ImageProcessorMode(rawValue: $0.lowercased()) } ?? fallbackMode

        let format: ImageOutputFormat
        if let raw = config.options["defaultFormat"] as? String,
           let parsed = ImageOutputFormat(rawValue: raw.lowercased()),
           ImageOutputFormat.availableFormats().contains(parsed) {
            format = parsed
        } else {
            format = fallbackFormat
        }

        let quality: Int
        if let rawQuality = config.options["defaultQuality"],
           let number = rawQuality as? NSNumber,
           CFGetTypeID(number) != CFBooleanGetTypeID() {
            let value = number.doubleValue
            quality = value == value.rounded()
                ? min(100, max(1, number.intValue))
                : defaultQuality
        } else {
            quality = defaultQuality
        }

        let suffix = (config.options["outputSuffix"] as? String)
            .map(sanitizeSuffix) ?? defaultOutputSuffix

        return ImageProcessorOptions(
            defaultMode: mode,
            defaultFormat: format,
            defaultQuality: quality,
            outputSuffix: suffix
        )
    }

    /// Mirrors the Rust `sanitize_suffix`: drop path separators and `..`, then
    /// clamp to 32 Unicode scalars. An empty suffix is valid.
    static func sanitizeSuffix(_ raw: String) -> String {
        let withoutSeparators = raw.filter { $0 != "/" && $0 != "\\" }
        let withoutTraversal = withoutSeparators.replacingOccurrences(of: "..", with: "")
        guard withoutTraversal.unicodeScalars.count > 32 else { return withoutTraversal }
        let scalars = withoutTraversal.unicodeScalars.prefix(32).map(\.value)
        return String(decoding: scalars, as: UTF32.self)
    }
}

// MARK: - Tools

enum ToolAnchor {
    case view(NSView)
    case screen(CGPoint)
}

struct ToolContextMenuItem {
    let title: String
    let action: () -> Void
}

protocol KuroTool: AnyObject {
    var id: String { get }
    var title: String { get }
    var iconKey: String { get }
    var order: Int { get }
    var isEnabled: Bool { get }
    /// Folder the right-click menu can reveal, when the tool has one.
    var settingsFolderURL: URL? { get }
    /// Localized right-click title for revealing `settingsFolderURL`.
    var openFolderMenuTitle: String { get }
    /// True while a tool-owned overlay panel is on screen.
    var isOverlayOpen: Bool { get }
    /// True when the rail button accepts Finder file drops.
    var acceptsFileDrops: Bool { get }
    /// Extra tool-specific context menu entries shown above "Hide".
    func contextMenuItems() -> [ToolContextMenuItem]
    func activate(from anchor: ToolAnchor)
    func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor)
    /// Closes any windows/panels the tool owns before it is hidden.
    func closeOwnedWindows()
}

extension KuroTool {
    var settingsFolderURL: URL? { nil }
    var openFolderMenuTitle: String {
        L("打开文件夹", "Open Folder", "Открыть папку")
    }
    var isOverlayOpen: Bool { false }
    var acceptsFileDrops: Bool { false }
    func contextMenuItems() -> [ToolContextMenuItem] { [] }
    func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor) {}
    func closeOwnedWindows() {}
}

protocol KuroToolType {
    static var typeID: String { get }
    static func make(config: ToolConfig) throws -> any KuroTool
}

final class ToolRegistry {
    static let shared = ToolRegistry()

    private(set) var tools: [any KuroTool] = []
    private(set) var issues: [ToolLoadIssue] = []
    private(set) var revision = 0
    var onChange: (() -> Void)?

    private let directory: URL
    private var types: [String: any KuroToolType.Type] = [:]
    private var ignoredTypes = Set<String>()

    init() {
        directory = ToolConfigLoader.toolsDirectory()
    }

    init(directory: URL) {
        self.directory = directory
    }

    var toolsDirectory: URL { directory }

    var activeTools: [any KuroTool] {
        tools.filter(\.isEnabled)
    }

    func register(_ type: any KuroToolType.Type) {
        types[type.typeID] = type
        ignoredTypes.remove(type.typeID)
    }

    /// Types that are known but unavailable on this OS. Their configs are
    /// skipped silently instead of surfacing as "unknown tool type" errors.
    func ignoreUnsupportedType(_ typeID: String) {
        guard types[typeID] == nil else { return }
        ignoredTypes.insert(typeID)
    }

    func reload() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let result = ToolConfigLoader.load(directory: directory)
        var loaded: [any KuroTool] = []
        var allIssues = result.issues

        for config in result.configs {
            if ignoredTypes.contains(config.type) { continue }
            guard let type = types[config.type] else {
                allIssues.append(ToolLoadIssue(
                    filename: config.sourceURL.lastPathComponent,
                    message: L(
                        "未知工具类型：\(config.type)",
                        "Unknown tool type: \(config.type)",
                        "Неизвестный тип инструмента: \(config.type)"
                    )
                ))
                continue
            }
            do {
                loaded.append(try type.make(config: config))
            } catch {
                allIssues.append(ToolLoadIssue(
                    filename: config.sourceURL.lastPathComponent,
                    message: L(
                        "工具初始化失败：\(error.localizedDescription)",
                        "Tool failed to initialize: \(error.localizedDescription)",
                        "Не удалось инициализировать инструмент: \(error.localizedDescription)"
                    )
                ))
            }
        }

        loaded.sort {
            if $0.order != $1.order { return $0.order < $1.order }
            let byTitle = $0.title.localizedStandardCompare($1.title)
            if byTitle != .orderedSame { return byTitle == .orderedAscending }
            return $0.id < $1.id
        }

        tools = loaded
        issues = allIssues
        revision += 1
        onChange?()
    }
}

/// Reference-counts tool-owned overlays (menus, sticky-note decks) so the cat
/// window is lowered exactly once while any overlay is open and restored once
/// the last one closes. Callers must balance begin/end on the main thread.
final class ToolOverlayCoordinator {
    static let shared = ToolOverlayCoordinator()
    static let didBegin = Notification.Name("KuroCat.ToolOverlayDidBegin")
    static let didClose = Notification.Name("KuroCat.ToolOverlayDidClose")

    private(set) var count = 0

    var isPresenting: Bool { count > 0 }

    func beginPresentation() {
        count += 1
        guard count == 1 else { return }
        NotificationCenter.default.post(name: Self.didBegin, object: self)
    }

    func endPresentation() {
        guard count > 0 else { return }
        count -= 1
        guard count == 0 else { return }
        NotificationCenter.default.post(name: Self.didClose, object: self)
    }
}

/// Keeps the cat window below any tool-owned overlay (file menu or sticky deck)
/// even when another code path re-applies the normal window level.
enum ToolOverlayLeveling {
    static func overlayLevel(normalLevel: Int, isPresenting: Bool, menuLevel: Int) -> Int {
        guard isPresenting else { return normalLevel }
        return min(normalLevel, menuLevel - 1)
    }
}

// MARK: - File menu configuration

enum ToolSortMode: String {
    case foldersFirst
    case foldersLast
    case name
}

final class ToolPreferences {
    static let shared = ToolPreferences()

    private let defaults: UserDefaults
    private let overridesKey = "KuroCat.ToolOverrides"
    private let hiddenKey = "KuroCat.ToolHidden"
    private let iconSizeKey = "KuroCat.ToolIconSize"
    private let copyPathKey = "KuroCat.ToolCopyPathModifiers"
    private let terminalKey = "KuroCat.ToolTerminalModifiers"
    private let noteFontNameKey = "KuroCat.NoteFontName"
    private let noteFontSizeKey = "KuroCat.NoteFontSize"
    private let noteMarkdownEnabledKey = "KuroCat.NoteMarkdownEnabled"
    private let clipboardWindowWidthKey = "KuroCat.ClipboardWindowWidth"
    private let clipboardWindowHeightKey = "KuroCat.ClipboardWindowHeight"
    private let clipboardPreviewWidthKey = "KuroCat.ClipboardPreviewWidth"
    private let imageWindowPinnedKey = "KuroCat.ImageWindowPinned"

    private struct Overrides: Codable {
        var showHidden: [String: Bool] = [:]
        var sort: [String: String] = [:]
        var pasteByDefault: [String: Bool] = [:]
        var clipboardMaxItems: [String: Int] = [:]
        var clipboardSearchMode: [String: String] = [:]
        var clipboardSortBy: [String: String] = [:]
        var clipboardPinTo: [String: String] = [:]
        var clipboardSuppressClearAlert: [String: Bool] = [:]
        var screenshotSaveDirectory: [String: String] = [:]
        var screenshotImageFormat: [String: String] = [:]
        var screenshotIncludeKuroCat: [String: Bool] = [:]
        var imageDefaultFormat: [String: String] = [:]
        var imageDefaultQuality: [String: Int] = [:]
        var imageOutputSuffix: [String: String] = [:]
        var imageDefaultMode: [String: String] = [:]

        enum CodingKeys: String, CodingKey {
            case showHidden, sort
            case pasteByDefault, clipboardMaxItems, clipboardSearchMode
            case clipboardSortBy, clipboardPinTo, clipboardSuppressClearAlert
            case screenshotSaveDirectory, screenshotImageFormat, screenshotIncludeKuroCat
            case imageDefaultFormat, imageDefaultQuality, imageOutputSuffix
            case imageDefaultMode
        }

        init() {}

        /// Hand-written so configs written before each new override existed
        /// keep their existing fields instead of failing decoding and silently
        /// resetting. A malformed value only drops that override.

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            showHidden = (try? container.decode([String: Bool].self, forKey: .showHidden)) ?? [:]
            sort = (try? container.decode([String: String].self, forKey: .sort)) ?? [:]
            pasteByDefault = (try? container.decode([String: Bool].self, forKey: .pasteByDefault)) ?? [:]
            clipboardMaxItems = (try? container.decode([String: Int].self, forKey: .clipboardMaxItems)) ?? [:]
            clipboardSearchMode = (try? container.decode([String: String].self, forKey: .clipboardSearchMode)) ?? [:]
            clipboardSortBy = (try? container.decode([String: String].self, forKey: .clipboardSortBy)) ?? [:]
            clipboardPinTo = (try? container.decode([String: String].self, forKey: .clipboardPinTo)) ?? [:]
            clipboardSuppressClearAlert = (try? container.decode(
                [String: Bool].self, forKey: .clipboardSuppressClearAlert
            )) ?? [:]
            screenshotSaveDirectory = (try? container.decode(
                [String: String].self, forKey: .screenshotSaveDirectory
            )) ?? [:]
            screenshotImageFormat = (try? container.decode(
                [String: String].self, forKey: .screenshotImageFormat
            )) ?? [:]
            screenshotIncludeKuroCat = (try? container.decode(
                [String: Bool].self, forKey: .screenshotIncludeKuroCat
            )) ?? [:]
            imageDefaultFormat = (try? container.decode(
                [String: String].self, forKey: .imageDefaultFormat
            )) ?? [:]
            imageDefaultQuality = (try? container.decode(
                [String: Int].self, forKey: .imageDefaultQuality
            )) ?? [:]
            imageOutputSuffix = (try? container.decode(
                [String: String].self, forKey: .imageOutputSuffix
            )) ?? [:]
            imageDefaultMode = (try? container.decode(
                [String: String].self, forKey: .imageDefaultMode
            )) ?? [:]
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func loadOverrides() -> Overrides {
        guard let data = defaults.data(forKey: overridesKey),
              let decoded = try? JSONDecoder().decode(Overrides.self, from: data) else {
            return Overrides()
        }
        return decoded
    }

    private func save(_ overrides: Overrides) {
        if let data = try? JSONEncoder().encode(overrides) {
            defaults.set(data, forKey: overridesKey)
        }
    }

    private func hiddenIDs() -> Set<String> {
        Set(defaults.stringArray(forKey: hiddenKey) ?? [])
    }

    func isHidden(_ id: String) -> Bool {
        hiddenIDs().contains(id)
    }

    func setHidden(_ hidden: Bool, for id: String) {
        var ids = hiddenIDs()
        if hidden { ids.insert(id) } else { ids.remove(id) }
        defaults.set(Array(ids), forKey: hiddenKey)
    }

    func showHidden(for id: String, fallback: Bool) -> Bool {
        loadOverrides().showHidden[id] ?? fallback
    }

    func setShowHidden(_ value: Bool, for id: String) {
        var overrides = loadOverrides()
        overrides.showHidden[id] = value
        save(overrides)
    }

    func sort(for id: String, fallback: ToolSortMode) -> ToolSortMode {
        loadOverrides().sort[id].flatMap(ToolSortMode.init(rawValue:)) ?? fallback
    }

    func setSort(_ value: ToolSortMode, for id: String) {
        var overrides = loadOverrides()
        overrides.sort[id] = value.rawValue
        save(overrides)
    }

    // MARK: Clipboard overrides

    func pasteByDefault(for id: String, fallback: Bool) -> Bool {
        loadOverrides().pasteByDefault[id] ?? fallback
    }

    func setPasteByDefault(_ value: Bool, for id: String) {
        var overrides = loadOverrides()
        overrides.pasteByDefault[id] = value
        save(overrides)
    }

    func clipboardMaxItems(for id: String, fallback: Int) -> Int {
        loadOverrides().clipboardMaxItems[id] ?? fallback
    }

    func setClipboardMaxItems(_ value: Int, for id: String) {
        var overrides = loadOverrides()
        overrides.clipboardMaxItems[id] = min(500, max(20, value))
        save(overrides)
    }

    func clipboardSearchMode(for id: String, fallback: String) -> String {
        loadOverrides().clipboardSearchMode[id] ?? fallback
    }

    func setClipboardSearchMode(_ value: String, for id: String) {
        var overrides = loadOverrides()
        overrides.clipboardSearchMode[id] = value
        save(overrides)
    }

    func clipboardSortBy(for id: String, fallback: String) -> String {
        guard let value = loadOverrides().clipboardSortBy[id],
              ["lastCopiedAt", "firstCopiedAt", "numberOfCopies"].contains(value) else {
            return fallback
        }
        return value
    }

    func setClipboardSortBy(_ value: String, for id: String) {
        var overrides = loadOverrides()
        overrides.clipboardSortBy[id] = value
        save(overrides)
    }

    func clipboardPinTo(for id: String, fallback: String) -> String {
        guard let value = loadOverrides().clipboardPinTo[id],
              ["top", "bottom"].contains(value) else {
            return fallback
        }
        return value
    }

    func setClipboardPinTo(_ value: String, for id: String) {
        var overrides = loadOverrides()
        overrides.clipboardPinTo[id] = value
        save(overrides)
    }

    func clipboardSuppressClearAlert(for id: String, fallback: Bool) -> Bool {
        loadOverrides().clipboardSuppressClearAlert[id] ?? fallback
    }

    func setClipboardSuppressClearAlert(_ value: Bool, for id: String) {
        var overrides = loadOverrides()
        overrides.clipboardSuppressClearAlert[id] = value
        save(overrides)
    }

    var clipboardWindowSize: CGSize {
        let width = defaults.object(forKey: clipboardWindowWidthKey) as? Double ?? 360
        let height = defaults.object(forKey: clipboardWindowHeightKey) as? Double ?? 440
        return CGSize(
            width: min(720, max(280, width)),
            height: min(800, max(220, height))
        )
    }

    func setClipboardWindowSize(_ size: CGSize) {
        defaults.set(Double(min(720, max(280, size.width))), forKey: clipboardWindowWidthKey)
        defaults.set(Double(min(800, max(220, size.height))), forKey: clipboardWindowHeightKey)
    }

    var clipboardPreviewWidth: CGFloat {
        let width = defaults.object(forKey: clipboardPreviewWidthKey) as? Double ?? 300
        return min(520, max(220, width))
    }

    func setClipboardPreviewWidth(_ width: CGFloat) {
        defaults.set(Double(min(520, max(220, width))), forKey: clipboardPreviewWidthKey)
    }

    func screenshotSaveDirectory(for id: String, fallback: URL) -> URL {
        guard let stored = loadOverrides().screenshotSaveDirectory[id], !stored.isEmpty else {
            return fallback
        }
        let expanded = (stored as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard expanded.hasPrefix("/"),
              FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return fallback
        }
        return URL(fileURLWithPath: expanded)
    }

    func setScreenshotSaveDirectory(_ url: URL, for id: String) {
        var overrides = loadOverrides()
        overrides.screenshotSaveDirectory[id] = url.path
        save(overrides)
    }

    func screenshotImageFormat(
        for id: String,
        fallback: ScreenshotImageFormat
    ) -> ScreenshotImageFormat {
        loadOverrides().screenshotImageFormat[id]
            .flatMap(ScreenshotImageFormat.init(rawValue:)) ?? fallback
    }

    func setScreenshotImageFormat(_ format: ScreenshotImageFormat, for id: String) {
        var overrides = loadOverrides()
        overrides.screenshotImageFormat[id] = format.rawValue
        save(overrides)
    }

    func screenshotIncludeKuroCat(for id: String, fallback: Bool) -> Bool {
        loadOverrides().screenshotIncludeKuroCat[id] ?? fallback
    }

    func setScreenshotIncludeKuroCat(_ value: Bool, for id: String) {
        var overrides = loadOverrides()
        overrides.screenshotIncludeKuroCat[id] = value
        save(overrides)
    }

    // MARK: Image processor overrides

    func imageDefaultMode(
        for id: String,
        fallback: ImageProcessorMode
    ) -> ImageProcessorMode {
        guard let raw = loadOverrides().imageDefaultMode[id] else { return fallback }
        return ImageProcessorMode(rawValue: raw) ?? fallback
    }

    func setImageDefaultMode(_ value: ImageProcessorMode, for id: String) {
        var overrides = loadOverrides()
        overrides.imageDefaultMode[id] = value.rawValue
        save(overrides)
    }

    func imageDefaultFormat(
        for id: String,
        fallback: ImageOutputFormat
    ) -> ImageOutputFormat {
        guard let raw = loadOverrides().imageDefaultFormat[id],
              let parsed = ImageOutputFormat(rawValue: raw.lowercased()),
              ImageOutputFormat.availableFormats().contains(parsed) else {
            return fallback
        }
        return parsed
    }

    func setImageDefaultFormat(_ value: ImageOutputFormat, for id: String) {
        var overrides = loadOverrides()
        overrides.imageDefaultFormat[id] = value.rawValue
        save(overrides)
    }

    func imageDefaultQuality(for id: String, fallback: Int) -> Int {
        guard let value = loadOverrides().imageDefaultQuality[id] else { return fallback }
        return min(100, max(1, value))
    }

    func setImageDefaultQuality(_ value: Int, for id: String) {
        var overrides = loadOverrides()
        overrides.imageDefaultQuality[id] = min(100, max(1, value))
        save(overrides)
    }

    func imageOutputSuffix(for id: String, fallback: String) -> String {
        guard let raw = loadOverrides().imageOutputSuffix[id] else { return fallback }
        return ImageProcessorOptions.sanitizeSuffix(raw)
    }

    func setImageOutputSuffix(_ value: String, for id: String) {
        var overrides = loadOverrides()
        overrides.imageOutputSuffix[id] = ImageProcessorOptions.sanitizeSuffix(value)
        save(overrides)
    }

    var imageWindowPinned: Bool {
        get { defaults.object(forKey: imageWindowPinnedKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: imageWindowPinnedKey) }
    }

    func setImageWindowPinned(_ value: Bool) {
        imageWindowPinned = value
    }

    var iconSize: CGFloat {
        (defaults.object(forKey: iconSizeKey) as? Int ?? 16) == 32 ? 32 : 16
    }

    func setIconSize(_ size: CGFloat) {
        defaults.set(size >= 24 ? 32 : 16, forKey: iconSizeKey)
    }

    var copyPathModifiers: UInt32 {
        UInt32(defaults.object(forKey: copyPathKey) as? Int ?? Int(cmdKey))
    }

    func setCopyPathModifiers(_ value: UInt32) {
        defaults.set(Int(value), forKey: copyPathKey)
    }

    var terminalModifiers: UInt32 {
        UInt32(defaults.object(forKey: terminalKey) as? Int ?? Int(optionKey))
    }

    func setTerminalModifiers(_ value: UInt32) {
        defaults.set(Int(value), forKey: terminalKey)
    }

    // MARK: Note display preferences

    /// PostScript name of the note body face; `""` means the system font.
    var noteFontName: String {
        get { defaults.string(forKey: noteFontNameKey) ?? "" }
        set { defaults.set(newValue, forKey: noteFontNameKey) }
    }

    /// Body point size, clamped to the range the editor was designed around.
    var noteFontSize: CGFloat {
        get {
            let stored = (defaults.object(forKey: noteFontSizeKey) as? NSNumber)?.doubleValue ?? 13.5
            return CGFloat(min(24, max(10, stored)))
        }
        set {
            defaults.set(Double(min(24, max(10, newValue))), forKey: noteFontSizeKey)
        }
    }

    var noteMarkdownEnabled: Bool {
        get { defaults.object(forKey: noteMarkdownEnabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: noteMarkdownEnabledKey) }
    }
}

struct FileMenuOptions: Equatable {
    let root: URL
    let showHidden: Bool
    let sort: ToolSortMode
    let maxItems: Int

    static func parse(_ config: ToolConfig) throws -> FileMenuOptions {
        guard let rawRoot = config.options["root"] as? String, !rawRoot.isEmpty else {
            throw ToolConfigError.invalid(L(
                "缺少 config.root",
                "config.root is missing",
                "Нет config.root"
            ))
        }
        let expanded = (rawRoot as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw ToolConfigError.invalid(L(
                "config.root 必须是绝对路径",
                "config.root must be an absolute path",
                "config.root должен быть абсолютным путём"
            ))
        }
        let root = URL(fileURLWithPath: expanded)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ToolConfigError.invalid(L(
                "config.root 不是存在的目录：\(rawRoot)",
                "config.root is not an existing directory: \(rawRoot)",
                "config.root не является существующей папкой: \(rawRoot)"
            ))
        }

        let showHidden = config.options["showHidden"] as? Bool ?? false
        let sort = (config.options["sort"] as? String)
            .flatMap(ToolSortMode.init(rawValue:)) ?? .foldersFirst
        let rawMax = (config.options["maxItems"] as? NSNumber)?.intValue ?? 200
        let maxItems = min(500, max(20, rawMax))

        return FileMenuOptions(root: root, showHidden: showHidden, sort: sort, maxItems: maxItems)
    }
}

// MARK: - Directory listing

enum ToolFileKind: Equatable {
    case folder
    case file
    case broken
}

struct ToolFileEntry: Equatable {
    let url: URL
    let resolvedURL: URL
    let title: String
    let kind: ToolFileKind
}

struct ToolDirectoryListing: Equatable {
    let entries: [ToolFileEntry]
    let overflow: Int
    let unreadable: Bool
}

enum ToolFileList {
    static let hiddenExtensions: Set<String> = ["app", "webloc", "txt"]

    static func listing(
        in directory: URL,
        showHidden: Bool,
        maxItems: Int,
        sortMode: ToolSortMode = .foldersFirst
    ) -> ToolDirectoryListing {
        var options: FileManager.DirectoryEnumerationOptions = []
        if !showHidden { options.insert(.skipsHiddenFiles) }

        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .isDirectoryKey, .isPackageKey, .isAliasFileKey,
                .isSymbolicLinkKey, .isHiddenKey
            ],
            options: options
        ) else {
            return ToolDirectoryListing(entries: [], overflow: 0, unreadable: true)
        }

        let allEntries = sorted(
            urls
                .filter { $0.lastPathComponent != ".DS_Store" }
                .map(classify),
            mode: sortMode
        )
        let overflow = max(0, allEntries.count - maxItems)
        let entries = overflow > 0 ? Array(allEntries.prefix(maxItems)) : allEntries
        return ToolDirectoryListing(entries: entries, overflow: overflow, unreadable: false)
    }

    static func sorted(_ entries: [ToolFileEntry], mode: ToolSortMode) -> [ToolFileEntry] {
        func nameOrder(_ lhs: ToolFileEntry, _ rhs: ToolFileEntry) -> Bool {
            lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        switch mode {
        case .name:
            return entries.sorted(by: nameOrder)
        case .foldersFirst:
            return entries.sorted {
                if ($0.kind == .folder) != ($1.kind == .folder) {
                    return $0.kind == .folder
                }
                return nameOrder($0, $1)
            }
        case .foldersLast:
            return entries.sorted {
                if ($0.kind == .folder) != ($1.kind == .folder) {
                    return $1.kind == .folder
                }
                return nameOrder($0, $1)
            }
        }
    }

    static func classify(_ url: URL) -> ToolFileEntry {
        let values = try? url.resourceValues(forKeys: [
            .isAliasFileKey, .isSymbolicLinkKey, .isDirectoryKey, .isPackageKey
        ])
        let isAlias = values?.isAliasFile ?? false
        let isSymlink = values?.isSymbolicLink ?? false

        var resolved = url
        var isBroken = false
        if isAlias {
            do {
                resolved = try URL(resolvingAliasFileAt: url, options: [.withoutUI])
                    .resolvingSymlinksInPath()
                isBroken = !FileManager.default.fileExists(atPath: resolved.path)
            } catch {
                isBroken = true
            }
        } else if isSymlink {
            resolved = url.resolvingSymlinksInPath()
            isBroken = !FileManager.default.fileExists(atPath: resolved.path)
        } else {
            isBroken = !FileManager.default.fileExists(atPath: url.path)
        }

        var kind: ToolFileKind = .file
        if !isBroken,
           let resolvedValues = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) {
            let isDirectory = resolvedValues.isDirectory ?? false
            let isPackage = resolvedValues.isPackage ?? false
            let packageExtension = url.pathExtension.lowercased() == "app"
            if isDirectory && !isPackage && !packageExtension {
                kind = .folder
            }
        }

        return ToolFileEntry(
            url: url,
            resolvedURL: resolved,
            title: title(for: url),
            kind: isBroken ? .broken : kind
        )
    }

    static func title(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if hiddenExtensions.contains(ext) {
            return url.deletingPathExtension().lastPathComponent
        }
        return url.lastPathComponent
    }
}

// MARK: - Modifier clicks

enum FileMenuClickAction: Equatable {
    case open
    case copyPath
    case terminal
}

enum FileMenuModifiers {
    static let copyPath = UInt32(cmdKey)
    static let terminal = UInt32(optionKey)

    static func action(
        for carbonModifiers: UInt32,
        copyPathModifiers: UInt32 = copyPath,
        terminalModifiers: UInt32 = terminal
    ) -> FileMenuClickAction {
        if carbonModifiers == copyPathModifiers { return .copyPath }
        if carbonModifiers == terminalModifiers { return .terminal }
        return .open
    }
}

// MARK: - Terminal

enum TerminalApp: Int {
    case terminal = 0
    case iTerm
    case custom
}

struct TerminalSettings: Equatable {
    var app: TerminalApp
    var customPath: String?
}

enum TerminalResolution {
    static func applicationURL(
        for settings: TerminalSettings,
        fileExists: (String) -> Bool,
        bundleURL: (String) -> URL?
    ) -> URL? {
        switch settings.app {
        case .terminal:
            return URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        case .iTerm:
            return bundleURL("com.googlecode.iterm2")
        case .custom:
            guard let path = settings.customPath, !path.isEmpty, fileExists(path) else { return nil }
            return URL(fileURLWithPath: path)
        }
    }
}

// MARK: - Rail geometry and hover state

struct ToolRailLayout {
    static let buttonSize = CGSize(width: 44, height: 44)
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 5
    /// Slight overlap into the cat window's transparent side margin so the
    /// buttons read as attached to the cat rather than floating far away.
    static let gap: CGFloat = -48
    static let edgeInset: CGFloat = 4
    static let maximumTools = 8

    static func height(toolCount: Int) -> CGFloat {
        let count = min(max(0, toolCount), maximumTools)
        guard count > 0 else { return 0 }
        return padding * 2
            + CGFloat(count) * buttonSize.height
            + CGFloat(count - 1) * spacing
    }

    static func frame(
        toolCount: Int,
        catWindowFrame: CGRect,
        visibleFrame: CGRect
    ) -> CGRect {
        guard toolCount > 0 else { return .zero }
        let width = padding * 2 + buttonSize.width
        let height = height(toolCount: toolCount)

        let rightSpace = visibleFrame.maxX - catWindowFrame.maxX
        let leftSpace = catWindowFrame.minX - visibleFrame.minX
        let x: CGFloat
        if rightSpace >= width + gap {
            x = catWindowFrame.maxX + gap
        } else if leftSpace >= width + gap {
            x = catWindowFrame.minX - gap - width
        } else if rightSpace >= leftSpace {
            x = catWindowFrame.maxX + gap
        } else {
            x = catWindowFrame.minX - gap - width
        }

        var y = catWindowFrame.midY - height / 2
        let minY = visibleFrame.minY + edgeInset
        let maxY = visibleFrame.maxY - height - edgeInset
        if maxY >= minY {
            y = min(max(y, minY), maxY)
        } else {
            y = minY
        }

        return CGRect(x: x, y: y, width: width, height: height)
    }
}

struct ToolRailAnimation {
    static let entranceDuration: TimeInterval = 0.30
    static let entranceStagger: TimeInterval = 0.03
    static let entranceOffset: CGFloat = 10
    static let entranceScale: CGFloat = 0.97
    static let reviveDuration: TimeInterval = 0.14

    static let exitDuration: TimeInterval = 0.16
    static let exitStagger: TimeInterval = 0.025
    static let exitOffset: CGFloat = 8
    static let exitScale: CGFloat = 0.97

    static func entranceDelay(forIndex index: Int, reviving: Bool = false) -> TimeInterval {
        guard !reviving else { return 0 }
        return Double(max(0, index)) * entranceStagger
    }

    static func duration(reviving: Bool) -> TimeInterval {
        reviving ? reviveDuration : entranceDuration
    }

    static func exitDelay(forIndex index: Int, count: Int) -> TimeInterval {
        let total = max(0, count)
        guard total > 0 else { return 0 }
        let clamped = min(max(0, index), total - 1)
        return Double(total - 1 - clamped) * exitStagger
    }

    static func totalEntranceDuration(count: Int) -> TimeInterval {
        guard count > 0 else { return 0 }
        return Double(count - 1) * entranceStagger + entranceDuration
    }

    static func totalExitDuration(count: Int) -> TimeInterval {
        guard count > 0 else { return 0 }
        return Double(count - 1) * exitStagger + exitDuration
    }
}

struct ToolRailTipLayout {
    static let gap: CGFloat = 6
    static let edgeInset: CGFloat = 4
    static let padding = CGSize(width: 8, height: 5)
    static let minimumSize = CGSize(width: 30, height: 22)

    static func tipSize(forTextWidth textWidth: CGFloat, textHeight: CGFloat) -> CGSize {
        CGSize(
            width: max(minimumSize.width, textWidth + padding.width * 2),
            height: max(minimumSize.height, textHeight + padding.height * 2)
        )
    }

    static func maxTextWidth(visibleFrame: CGRect) -> CGFloat {
        let maxTipWidth = max(minimumSize.width, visibleFrame.width - edgeInset * 2)
        return max(0, maxTipWidth - padding.width * 2)
    }

    static func frame(
        buttonFrame: CGRect,
        railFrame: CGRect,
        tipSize: CGSize,
        visibleFrame: CGRect,
        preferLeft: Bool
    ) -> CGRect {
        let verticalCenter = buttonFrame.midY - tipSize.height / 2
        let preferredX = preferLeft
            ? railFrame.minX - gap - tipSize.width
            : railFrame.maxX + gap
        let alternateX = preferLeft
            ? railFrame.maxX + gap
            : railFrame.minX - gap - tipSize.width
        let minAllowedX = visibleFrame.minX + edgeInset
        let maxAllowedX = visibleFrame.maxX - edgeInset - tipSize.width

        let x: CGFloat
        if preferredX >= minAllowedX, preferredX <= maxAllowedX {
            x = preferredX
        } else if alternateX >= minAllowedX, alternateX <= maxAllowedX {
            x = alternateX
        } else {
            x = min(max(preferredX, minAllowedX), max(minAllowedX, maxAllowedX))
        }

        let minAllowedY = visibleFrame.minY + edgeInset
        let maxAllowedY = visibleFrame.maxY - edgeInset - tipSize.height
        let y = maxAllowedY >= minAllowedY
            ? min(max(verticalCenter, minAllowedY), maxAllowedY)
            : minAllowedY

        return CGRect(x: x, y: y, width: tipSize.width, height: tipSize.height)
    }
}

struct ToolRailStateMachine {
    static let showDelay: TimeInterval = 0.20
    static let hideDelay: TimeInterval = 0.40

    private(set) var isVisible = false
    private var showSince: TimeInterval?
    private var hideSince: TimeInterval?

    mutating func update(pointerInside: Bool, pointerOnRail: Bool, now: TimeInterval) -> Bool {
        if pointerOnRail {
            showSince = nil
            hideSince = nil
            return isVisible
        }

        if pointerInside {
            hideSince = nil
            if isVisible { return true }
            if showSince == nil { showSince = now }
            if now - (showSince ?? now) >= Self.showDelay - 1e-9 {
                isVisible = true
                showSince = nil
            }
            return isVisible
        }

        showSince = nil
        guard isVisible else { return false }
        if hideSince == nil { hideSince = now }
        if now - (hideSince ?? now) >= Self.hideDelay - 1e-9 {
            isVisible = false
            hideSince = nil
        }
        return isVisible
    }

    mutating func reset() {
        isVisible = false
        showSince = nil
        hideSince = nil
    }
}

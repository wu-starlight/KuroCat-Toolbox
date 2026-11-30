import Foundation
import CoreFoundation
import AppKit
import Carbon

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

enum ToolConfigError: Error, Equatable {
    case unreadable
    case invalid(String)
}

enum ToolConfigLoader {
    static let maximumFiles = 32
    static let maximumFileBytes = 64 * 1024

    static func toolsDirectory() -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("KuroCat/tools", isDirectory: true)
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
                    message: "最多只能加载 \(maximumFiles) 个工具配置"
                ))
                continue
            }

            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize,
               size > maximumFileBytes {
                issues.append(ToolLoadIssue(
                    filename: filename,
                    message: "文件超过 \(maximumFileBytes / 1024) KB 上限"
                ))
                continue
            }

            do {
                let data = try Data(contentsOf: url)
                let config = try parse(data: data, filename: filename, sourceURL: url)
                if seenIDs.contains(config.id) {
                    issues.append(ToolLoadIssue(
                        filename: filename,
                        message: "id「\(config.id)」与其他工具重复"
                    ))
                    continue
                }
                seenIDs.insert(config.id)
                configs.append(config)
            } catch let error as ToolConfigError {
                let message: String
                switch error {
                case .unreadable:
                    message = "无法读取文件"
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
            throw ToolConfigError.invalid("JSON 语法错误：\(error.localizedDescription)")
        }
        guard let root = object as? [String: Any] else {
            throw ToolConfigError.invalid("根节点必须是 JSON 对象")
        }

        guard let rawVersion = root["schemaVersion"] else {
            throw ToolConfigError.invalid("缺少 schemaVersion，这不是 KuroCat 工具配置")
        }
        guard let version = integerValue(rawVersion) else {
            throw ToolConfigError.invalid("schemaVersion 必须是整数")
        }
        if version > 1 {
            throw ToolConfigError.invalid("这个工具配置使用了更新的格式（schemaVersion \(version)），请先更新 KuroCat")
        }
        if version < 1 {
            throw ToolConfigError.invalid("schemaVersion 无效")
        }

        guard let rawType = root["type"] else {
            throw ToolConfigError.invalid("缺少 type")
        }
        guard let type = rawType as? String, !type.isEmpty else {
            throw ToolConfigError.invalid("type 必须是非空字符串")
        }

        let derivedID = URL(fileURLWithPath: filename)
            .deletingPathExtension()
            .lastPathComponent
        let id: String
        if let rawID = root["id"] {
            guard let explicit = rawID as? String else {
                throw ToolConfigError.invalid("id 必须是字符串")
            }
            guard isValidExplicitID(explicit) else {
                throw ToolConfigError.invalid("id 只能包含字母、数字、下划线和连字符，且不超过 32 个字符")
            }
            id = explicit
        } else {
            guard !derivedID.isEmpty else {
                throw ToolConfigError.invalid("无法从文件名推导 id")
            }
            id = derivedID
        }

        let title: String
        if let rawTitle = root["title"] {
            guard let value = rawTitle as? String else {
                throw ToolConfigError.invalid("title 必须是字符串")
            }
            guard !value.isEmpty, value.count <= 40 else {
                throw ToolConfigError.invalid("title 必须是 1–40 个字符")
            }
            title = value
        } else {
            title = id
        }

        let iconKey: String
        if let rawIcon = root["icon"] {
            guard let value = rawIcon as? String else {
                throw ToolConfigError.invalid("icon 必须是字符串")
            }
            iconKey = value
        } else {
            iconKey = ToolIconKey.fallback
        }

        let order = integerValue(root["order"] ?? 0) ?? 0
        let enabled: Bool
        if let rawEnabled = root["enabled"] {
            guard let value = rawEnabled as? Bool else {
                throw ToolConfigError.invalid("enabled 必须是布尔值")
            }
            enabled = value
        } else {
            enabled = true
        }

        let options: [String: Any]
        if let rawOptions = root["config"] {
            guard let value = rawOptions as? [String: Any] else {
                throw ToolConfigError.invalid("config 必须是对象")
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
        "terminal", "image", "music", "code", "download", "home"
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
        "home": "house"
    ]

    static func sfSymbol(for key: String) -> String {
        symbols[key] ?? symbols[fallback]!
    }
}

// MARK: - Tools

enum ToolAnchor {
    case view(NSView)
    case screen(CGPoint)
}

protocol KuroTool: AnyObject {
    var id: String { get }
    var title: String { get }
    var iconKey: String { get }
    var order: Int { get }
    var isEnabled: Bool { get }
    func activate(from anchor: ToolAnchor)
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
    }

    func reload() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let result = ToolConfigLoader.load(directory: directory)
        var loaded: [any KuroTool] = []
        var allIssues = result.issues

        for config in result.configs {
            guard let type = types[config.type] else {
                allIssues.append(ToolLoadIssue(
                    filename: config.sourceURL.lastPathComponent,
                    message: "未知工具类型：\(config.type)"
                ))
                continue
            }
            do {
                loaded.append(try type.make(config: config))
            } catch {
                allIssues.append(ToolLoadIssue(
                    filename: config.sourceURL.lastPathComponent,
                    message: "工具初始化失败：\(error.localizedDescription)"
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

// MARK: - File menu configuration

enum ToolSortMode: String {
    case foldersFirst
    case foldersLast
    case name
}

struct FileMenuOptions: Equatable {
    let root: URL
    let showHidden: Bool
    let sort: ToolSortMode
    let maxItems: Int

    static func parse(_ config: ToolConfig) throws -> FileMenuOptions {
        guard let rawRoot = config.options["root"] as? String, !rawRoot.isEmpty else {
            throw ToolConfigError.invalid("缺少 config.root")
        }
        let expanded = (rawRoot as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw ToolConfigError.invalid("config.root 必须是绝对路径")
        }
        let root = URL(fileURLWithPath: expanded)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ToolConfigError.invalid("config.root 不是存在的目录：\(rawRoot)")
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

    static func listing(in directory: URL, showHidden: Bool, maxItems: Int) -> ToolDirectoryListing {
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

        var entries = urls
            .filter { $0.lastPathComponent != ".DS_Store" }
            .map(classify)
        let overflow = max(0, entries.count - maxItems)
        if overflow > 0 {
            entries = Array(entries.prefix(maxItems))
        }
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

    static func action(for carbonModifiers: UInt32) -> FileMenuClickAction {
        if carbonModifiers == copyPath { return .copyPath }
        if carbonModifiers == terminal { return .terminal }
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
    static let buttonSize = CGSize(width: 30, height: 30)
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 4
    static let gap: CGFloat = 8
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
        let minY = visibleFrame.minY + gap
        let maxY = visibleFrame.maxY - height - gap
        if maxY >= minY {
            y = min(max(y, minY), maxY)
        } else {
            y = minY
        }

        return CGRect(x: x, y: y, width: width, height: height)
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

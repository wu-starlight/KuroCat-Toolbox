import Foundation
import CoreFoundation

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

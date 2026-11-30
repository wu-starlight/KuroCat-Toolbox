import Foundation
import CoreGraphics

// MARK: - Platform gating

/// ScreenCaptureKit-based capture requires macOS 14. The app itself still
/// deploys to macOS 11, so every macOS 14-only code path is isolated behind
/// `@available(macOS 14.0, *)` and only registered when supported here.
enum ScreenshotAvailability {
    static let minimumMajorVersion = 14

    static func isSupported(majorVersion: Int) -> Bool {
        majorVersion >= minimumMajorVersion
    }

    static var isSupportedHere: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= minimumMajorVersion
    }
}

// MARK: - Configuration

enum ScreenshotImageFormat: String, Equatable {
    case png
    case jpeg

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

struct ScreenshotOptions: Equatable {
    let saveDirectory: URL
    let imageFormat: ScreenshotImageFormat
    let includeKuroCat: Bool

    static let defaultSaveDirectory = URL(
        fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath
    )

    static func parse(_ config: ToolConfig) throws -> ScreenshotOptions {
        let saveDirectory: URL
        if let raw = config.options["saveDirectory"] as? String, !raw.isEmpty {
            let expanded = (raw as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if expanded.hasPrefix("/"),
               FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
               isDirectory.boolValue {
                saveDirectory = URL(fileURLWithPath: expanded)
            } else {
                saveDirectory = defaultSaveDirectory
            }
        } else {
            saveDirectory = defaultSaveDirectory
        }

        let imageFormat = (config.options["imageFormat"] as? String)
            .flatMap(ScreenshotImageFormat.init(rawValue:)) ?? .png
        let includeKuroCat = config.options["includeKuroCat"] as? Bool ?? false

        return ScreenshotOptions(
            saveDirectory: saveDirectory,
            imageFormat: imageFormat,
            includeKuroCat: includeKuroCat
        )
    }
}

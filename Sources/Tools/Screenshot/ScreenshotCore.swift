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

// MARK: - Coordinates

/// Quartz (window list / display) uses a top-left origin on the main screen,
/// while AppKit uses a bottom-left origin. All in-app geometry is AppKit.
enum CaptureCoordinates {
    static func appKitRect(fromQuartz rect: CGRect, mainScreenFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.minX,
            y: mainScreenFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    static func appKitPoint(fromQuartz point: CGPoint, mainScreenFrame: CGRect) -> CGPoint {
        CGPoint(x: point.x, y: mainScreenFrame.maxY - point.y)
    }

    static func screenIndex(containing point: CGPoint, screens: [CGRect]) -> Int? {
        screens.firstIndex { $0.contains(point) }
    }
}

// MARK: - Window snapping filter

enum CaptureWindowFilter {
    /// Window snapping only targets normal application windows. System chrome
    /// such as the Dock (layer 20) and the menu bar (layer 24) can be
    /// full-screen or full-width and would otherwise swallow every hit.
    static func isSnappable(layer: Int, alpha: Double, width: CGFloat, height: CGFloat) -> Bool {
        layer == 0 && alpha > 0 && width >= 16 && height >= 16
    }
}

// MARK: - Magnifier

enum MagnifierMath {
    static let sampleSide = 15
    static let zoom: CGFloat = 8
    static let panelSize = CGSize(width: 120, height: 120)
    /// Magnified square plus the color/coordinate information strip.
    static let panelHeight: CGFloat = panelSize.height + 44

    static func pixelRect(center: CGPoint, scale: CGFloat) -> CGRect {
        let side = CGFloat(sampleSide) / max(scale, 1)
        return CGRect(
            x: center.x - side / 2,
            y: center.y - side / 2,
            width: side,
            height: side
        )
    }

    static func panelFrame(cursor: CGPoint, screen: CGRect) -> CGRect {
        let width = panelSize.width
        let height = panelHeight

        var x = cursor.x + 18
        if x + width > screen.maxX {
            x = cursor.x - 18 - width
        }
        var y = cursor.y - 18 - height
        if y < screen.minY {
            y = cursor.y + 18
        }

        x = max(screen.minX, min(x, screen.maxX - width))
        y = max(screen.minY, min(y, screen.maxY - height))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func hex(red: UInt8, green: UInt8, blue: UInt8) -> String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    static func rgbText(red: UInt8, green: UInt8, blue: UInt8) -> String {
        "RGB(\(red), \(green), \(blue))"
    }
}

// MARK: - Toolbar

enum CaptureToolbarLayout {
    enum Placement: Equatable {
        case below
        case above
        case inside
    }

    static let mainSize = CGSize(width: 470, height: 40)
    static let secondarySize = CGSize(width: 430, height: 34)
    static let gap: CGFloat = 8
    static let spacing: CGFloat = 6
    static let inset: CGFloat = 10

    static func frames(
        selection: CGRect,
        screen: CGRect,
        secondaryVisible: Bool
    ) -> (main: CGRect, secondary: CGRect?, placement: Placement) {
        let totalHeight = mainSize.height
            + (secondaryVisible ? spacing + secondarySize.height : 0)

        func clampedX(_ width: CGFloat) -> CGFloat {
            max(screen.minX, min(selection.maxX - width, screen.maxX - width))
        }

        let placement: Placement
        if selection.minY - gap - totalHeight >= screen.minY {
            placement = .below
        } else if selection.maxY + gap + totalHeight <= screen.maxY {
            placement = .above
        } else {
            placement = .inside
        }

        let main: CGRect
        let secondary: CGRect?

        switch placement {
        case .below:
            let blockTop = selection.minY - gap
            let mainY = blockTop - mainSize.height
            let secondaryY = blockTop - totalHeight
            main = CGRect(x: clampedX(mainSize.width), y: mainY, width: mainSize.width, height: mainSize.height)
            secondary = secondaryVisible
                ? CGRect(x: clampedX(secondarySize.width), y: secondaryY, width: secondarySize.width, height: secondarySize.height)
                : nil
        case .above:
            let mainY = selection.maxY + gap
            let secondaryY = mainY + mainSize.height + spacing
            main = CGRect(x: clampedX(mainSize.width), y: mainY, width: mainSize.width, height: mainSize.height)
            secondary = secondaryVisible
                ? CGRect(x: clampedX(secondarySize.width), y: secondaryY, width: secondarySize.width, height: secondarySize.height)
                : nil
        case .inside:
            let mainY = max(screen.minY, min(selection.minY + inset, screen.maxY - mainSize.height))
            let mainX = max(screen.minX, min(selection.maxX - inset - mainSize.width, screen.maxX - mainSize.width))
            let secondaryX = max(screen.minX, min(selection.maxX - inset - secondarySize.width, screen.maxX - secondarySize.width))
            let secondaryY = max(screen.minY, min(mainY + mainSize.height + spacing, screen.maxY - secondarySize.height))
            main = CGRect(x: mainX, y: mainY, width: mainSize.width, height: mainSize.height)
            secondary = secondaryVisible
                ? CGRect(x: secondaryX, y: secondaryY, width: secondarySize.width, height: secondarySize.height)
                : nil
        }

        return (main, secondary, placement)
    }
}

// MARK: - Pin math

enum PinWindowMath {
    static let minScale: CGFloat = 0.2
    static let maxScale: CGFloat = 5.0
    static let minOpacity: CGFloat = 0.2
    static let maxOpacity: CGFloat = 1.0

    static func clampScale(_ value: CGFloat) -> CGFloat {
        min(maxScale, max(minScale, value))
    }

    static func clampOpacity(_ value: CGFloat) -> CGFloat {
        min(maxOpacity, max(minOpacity, value))
    }

    static func scaledSize(base: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: base.width * scale, height: base.height * scale)
    }

    static func scaleStep(_ scale: CGFloat, ticks: Int) -> CGFloat {
        clampScale(scale * pow(1.1, CGFloat(ticks)))
    }
}

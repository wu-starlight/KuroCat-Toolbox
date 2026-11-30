import AppKit
import CoreGraphics

@available(macOS 14.0, *)
final class ScreenshotTool: NSObject, KuroTool, KuroToolType {
    static let typeID = "screenshot"

    let id: String
    let title: String
    let iconKey: String
    let order: Int
    let isEnabled: Bool
    let options: ScreenshotOptions
    var onToast: ((String) -> Void)?

    init(config: ToolConfig) throws {
        options = try ScreenshotOptions.parse(config)
        id = config.id
        title = config.title
        iconKey = config.iconKey
        order = config.order
        isEnabled = config.enabled
        super.init()
    }

    static func make(config: ToolConfig) throws -> any KuroTool {
        try ScreenshotTool(config: config)
    }

    var effectiveSaveDirectory: URL {
        ToolPreferences.shared.screenshotSaveDirectory(for: id, fallback: options.saveDirectory)
    }

    var effectiveImageFormat: ScreenshotImageFormat {
        ToolPreferences.shared.screenshotImageFormat(for: id, fallback: options.imageFormat)
    }

    var effectiveIncludeKuroCat: Bool {
        ToolPreferences.shared.screenshotIncludeKuroCat(for: id, fallback: options.includeKuroCat)
    }

    var isOverlayOpen: Bool {
        CaptureOverlayController.shared.isActive
    }

    // MARK: KuroTool

    var settingsFolderURL: URL? { effectiveSaveDirectory }

    var openFolderMenuTitle: String {
        L("打开截图保存目录", "Open Screenshot Folder", "Открыть папку снимков")
    }

    func activate(from anchor: ToolAnchor) {
        startCapture()
    }

    func contextMenuItems() -> [ToolContextMenuItem] {
        var items: [ToolContextMenuItem] = [
            ToolContextMenuItem(
                title: L("开始截图", "Start Screenshot", "Сделать снимок")
            ) { [weak self] in
                self?.startCapture()
            }
        ]

        let pinned = PinWindowManager.shared.count
        if pinned > 0 {
            items.append(ToolContextMenuItem(
                title: L(
                    "关闭全部贴图 (\(pinned))",
                    "Close All Pins (\(pinned))",
                    "Закрыть все изображения (\(pinned))"
                )
            ) {
                PinWindowManager.shared.closeAll()
            })
        }
        return items
    }

    // MARK: Capture

    func startCapture() {
        let effective = ScreenshotOptions(
            saveDirectory: effectiveSaveDirectory,
            imageFormat: effectiveImageFormat,
            includeKuroCat: effectiveIncludeKuroCat
        )
        CaptureOverlayController.shared.onToast = onToast
        CaptureOverlayController.shared.start(
            options: effective,
            excludedWindowNumbers: []
        )
    }
}

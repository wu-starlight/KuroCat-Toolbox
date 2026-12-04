import Foundation
import AppKit

// MARK: - Input expansion

/// Expands Finder drops and folder selections into a flat list of image files.
/// Directories are scanned exactly one level deep, non-image files are skipped,
/// standardized duplicates are collapsed and the result is capped.
///
/// Kept outside the architecture gate so the expansion rules stay testable on
/// every host architecture.
enum ImageInputScanner {
    static let defaultMaxFiles = 200

    /// Extensions the macOS decoder (ImageIO) can read for this tool.
    static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "tif",
        "bmp", "avif", "ico", "psd"
    ]

    static func isSupportedImage(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func expandURLs(_ urls: [URL], maxFiles: Int = defaultMaxFiles) -> [URL] {
        guard maxFiles > 0 else { return [] }

        var results: [URL] = []
        var seenPaths = Set<String>()

        func append(_ url: URL) {
            guard results.count < maxFiles else { return }
            let standardized = url.standardizedFileURL
            guard !seenPaths.contains(standardized.path) else { return }
            seenPaths.insert(standardized.path)
            results.append(standardized)
        }

        for url in urls {
            guard results.count < maxFiles else { break }
            let standardized = url.standardizedFileURL

            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(
                atPath: standardized.path,
                isDirectory: &isDirectory
            )

            if exists, isDirectory.boolValue {
                // One level only: `contentsOfDirectory` is not recursive, and
                // nested directories are skipped below.
                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: standardized,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []

                let sorted = contents.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
                        == .orderedAscending
                }
                for child in sorted {
                    guard results.count < maxFiles else { break }
                    let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
                    if values?.isDirectory == true { continue }
                    guard isSupportedImage(child) else { continue }
                    append(child)
                }
            } else if isSupportedImage(standardized) {
                append(standardized)
            }
        }

        return results
    }
}

// MARK: - Cat drop classification

/// What a Finder drag hovering over the cat should do.
enum CatFileDropKind: Equatable {
    case skin
    case image
    case none
}

/// Pure drag-over classification shared by `CatCanvasView` and the tool tests.
/// Lives outside the architecture gate so it is testable everywhere.
enum CatFileDropClassifier {
    /// Fast top-level test used on every `draggingUpdated`: supported image
    /// extension or a local directory only. Never enumerates directory
    /// contents — that work stays in `ImageInputScanner` and runs on drop.
    static func isQuickImageCandidate(_ url: URL) -> Bool {
        if ImageInputScanner.isSupportedImage(url) { return true }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(
            atPath: url.standardizedFileURL.path,
            isDirectory: &isDirectory
        ) && isDirectory.boolValue
    }

    static func hasQuickImageCandidate(_ urls: [URL]) -> Bool {
        urls.contains(where: isQuickImageCandidate)
    }

    /// Skin imports win when a drag mixes skin files and images.
    static func classify(
        hasSkinURL: Bool,
        hasImageCandidate: Bool,
        canAcceptImages: Bool
    ) -> CatFileDropKind {
        if hasSkinURL { return .skin }
        guard canAcceptImages, hasImageCandidate else { return .none }
        return .image
    }
}

// MARK: - Tool

#if arch(arm64) && KURO_HAS_IMAGE_CORE

final class ImageProcessorTool: NSObject, KuroTool, KuroToolType {
    static let typeID = "imageProcessor"

    let id: String
    let title: String
    let iconKey: String
    let order: Int
    let isEnabled: Bool

    /// Values parsed from `image-processor.json`.
    let options: ImageProcessorOptions
    let preferences: ToolPreferences

    var onToast: ((String) -> Void)?

    private var imageWindowController: ImageProcessorWindowController?

    /// Registry reloads (e.g. any Settings preference change) construct fresh
    /// tool instances. Keep the open window keyed by tool id so a new instance
    /// reuses it — and its queue — instead of tearing it down. Entries are
    /// evicted by `onClosed` and `closeOwnedWindows()`.
    private static var sharedControllers: [String: ImageProcessorWindowController] = [:]

    init(config: ToolConfig, preferences: ToolPreferences = .shared) throws {
        options = try ImageProcessorOptions.parse(config)
        self.preferences = preferences
        id = config.id
        title = config.title
        iconKey = config.iconKey
        order = config.order
        isEnabled = config.enabled
        super.init()
    }

    static func make(config: ToolConfig) throws -> any KuroTool {
        try ImageProcessorTool(config: config)
    }

    /// Config defaults with the per-tool `ToolPreferences` overrides applied.
    var effectiveDefaults: ImageProcessorOptions {
        ImageProcessorOptions(
            defaultMode: preferences.imageDefaultMode(
                for: id,
                fallback: options.defaultMode
            ),
            defaultFormat: preferences.imageDefaultFormat(
                for: id,
                fallback: options.defaultFormat
            ),
            defaultQuality: preferences.imageDefaultQuality(
                for: id,
                fallback: options.defaultQuality
            ),
            outputSuffix: preferences.imageOutputSuffix(
                for: id,
                fallback: options.outputSuffix
            )
        )
    }

    // MARK: KuroTool

    var acceptsFileDrops: Bool { true }
    var settingsFolderURL: URL? { nil }
    var isModalPanelActive: Bool {
        (imageWindowController ?? Self.sharedControllers[id])?.isModalPanelActive ?? false
    }

    func activate(from anchor: ToolAnchor) {
        let controller = ensureWindowController()
        controller.presentWindow()
    }

    func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor) {
        let controller = ensureWindowController()
        controller.presentWindow()
        controller.ingestDroppedURLs(urls)
    }

    /// Cat entry: inspect the dropped batch off the main thread and only show
    /// the window once it is ready, so a large folder never freezes the pet.
    /// `completion` runs on the main thread with the number of loaded images.
    func handleDroppedFilesWhenReady(
        _ urls: [URL],
        from anchor: ToolAnchor,
        completion: @escaping (Int) -> Void
    ) {
        let controller = ensureWindowController()
        controller.ingestDroppedURLs(urls, presentWhenReady: true, completion: completion)
    }

    func closeOwnedWindows() {
        // A fresh instance after a registry reload may not have rebound the
        // cached controller yet; close whichever one owns the open window.
        guard let controller = imageWindowController ?? Self.sharedControllers[id] else { return }
        controller.closeAndReleaseMemory()
        if Self.sharedControllers[id] === controller {
            Self.sharedControllers[id] = nil
        }
        if imageWindowController === controller {
            imageWindowController = nil
        }
    }

    // MARK: Window lifecycle

    private func ensureWindowController() -> ImageProcessorWindowController {
        if let existing = imageWindowController ?? Self.sharedControllers[id] {
            bindCallbacks(to: existing)
            imageWindowController = existing
            return existing
        }
        let controller = ImageProcessorWindowController(
            toolID: id,
            defaults: effectiveDefaults
        )
        bindCallbacks(to: controller)
        Self.sharedControllers[id] = controller
        imageWindowController = controller
        return controller
    }

    /// Rebind on every reuse so the currently live tool instance receives
    /// toasts and clears its own reference when the window closes.
    private func bindCallbacks(to controller: ImageProcessorWindowController) {
        controller.onToast = { [weak self] message in
            self?.onToast?(message)
        }
        controller.onClosed = { [weak self, weak controller] in
            // Evict after `windowWillClose` returns so the controller is not
            // deallocated while AppKit is still calling into it.
            DispatchQueue.main.async {
                guard let controller else { return }
                // The user may have reopened the window before this runs.
                if controller.window?.isVisible == true { return }
                if Self.sharedControllers[controller.toolID] === controller {
                    Self.sharedControllers[controller.toolID] = nil
                }
                if self?.imageWindowController === controller {
                    self?.imageWindowController = nil
                }
            }
        }
    }
}

#endif

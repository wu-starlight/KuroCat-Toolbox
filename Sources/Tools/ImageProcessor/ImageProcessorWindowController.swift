import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Window

/// Forwards window-wide keyboard shortcuts to the controller before AppKit's
/// normal key-equivalent traversal (so ⌘V/⌘S/⌘C work regardless of focus).
private final class ImageProcessorWindow: NSWindow {
    weak var keyHandler: ImageProcessorWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyHandler?.handleKeyEquivalent(event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// A top-left-origin document view for the inspector scroll view.
private final class ImageProcessorFlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Controller

/// Native Squoosh-style window: split-compare canvas on the left, parameter
/// inspector on the right, and the batch queue strip under the canvas.
///
/// The controller keeps only the active item's full-size original image plus
/// the decoded preview; the coordinator owns the queue and cached RGBA.
final class ImageProcessorWindowController: NSWindowController, NSWindowDelegate {
    static let initialSize = NSSize(width: 880, height: 580)
    static let minimumSize = NSSize(width: 720, height: 480)
    static let inspectorWidth: CGFloat = 256
    static let actionBarHeight: CGFloat = 112

    let toolID: String
    let defaults: ImageProcessorOptions
    var onToast: ((String) -> Void)?
    /// Called after the window really closes so owners can drop their cache.
    var onClosed: (() -> Void)?

    private(set) var isModalPanelActive = false

    private let coordinator = ImageJobCoordinator()

    // Canvas and queue.
    private let canvas = SplitCompareCanvasView()
    private let queueStrip = BatchQueueStripView()
    private var stripHeightConstraint: NSLayoutConstraint?

    // Top bar.
    private let addButton = NSButton()
    private let pasteButton = NSButton()
    private let fitButton = NSButton()
    private let actualSizeButton = NSButton()
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let pinButton = NSButton()

    // Inspector.
    private let inspectorScrollView = NSScrollView()
    private let inspectorStack = NSStackView()
    private let formatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let qualityRow = NSStackView()
    private let qualitySlider = NSSlider()
    private let qualityValueLabel = NSTextField(labelWithString: "")
    private let pngSection = NSStackView()
    private let pngLevelControl = NSSegmentedControl()
    private let reducePaletteCheckbox = NSButton()
    private let colorsPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let ditherCheckbox = NSButton()
    private let matteSection = NSStackView()
    private let matteWhiteButton = NSButton()
    private let matteBlackButton = NSButton()
    private let matteColorWell = NSColorWell()
    private let resizeCheckbox = NSButton()
    private let resizeModeControl = NSSegmentedControl()
    private let pixelsRow = NSStackView()
    private let percentRow = NSStackView()
    private let maxEdgeRow = NSStackView()
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let lockButton = NSButton()
    private let percentField = NSTextField()
    private let maxEdgeField = NSTextField()
    private let noUpscaleCheckbox = NSButton()
    private let filterPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    // Actions.
    private let copyButton = NSButton()
    private let saveButton = NSButton()
    private let batchButton = NSButton()
    private let progressRow = NSStackView()
    private let progressBar = NSProgressIndicator()
    private let progressLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton()

    private let workQueue = DispatchQueue(
        label: "com.kurocat.image.window",
        qos: .userInitiated
    )

    private var currentOriginalImage: CGImage?
    private var currentProcessedImage: CGImage?
    private var originalLoadGeneration: UInt64 = 0
    private var isBatchExporting = false
    private var batchSessionID: UUID?
    private var lastNonNoneResizeMode: ImageResizeMode = .pixels

    private enum FieldTag {
        static let width = 100
        static let height = 101
        static let percent = 102
        static let maxEdge = 103
    }

    private static let pngColorChoices = [256, 128, 64, 32, 16]

    // MARK: Lifecycle

    init(toolID: String, defaults: ImageProcessorOptions) {
        self.toolID = toolID
        self.defaults = defaults

        let window = ImageProcessorWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.keyHandler = self
        configureWindow(window)
        configureSettings()
        buildInterface(in: window)
        refreshControls()
        refreshQueueUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureWindow(_ window: NSWindow) {
        window.title = L("图片处理", "Image Processor", "Обработка изображений")
        window.minSize = Self.minimumSize
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.delegate = self
        window.center()
        applyPinLevel()
    }

    private func configureSettings() {
        coordinator.settings.format = defaults.defaultFormat
        coordinator.settings.quality = min(100, max(1, defaults.defaultQuality))
        coordinator.settings.outputSuffix = defaults.outputSuffix
        coordinator.settings.noUpscale = true
        coordinator.settings.lockAspect = true
        coordinator.settings.filter = .lanczos3
    }

    // MARK: Presentation

    func presentWindow() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.collectionBehavior = [.moveToActiveSpace]
        applyPinLevel()
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        if let screen = window.screen ?? NSScreen.main,
           !screen.visibleFrame.intersects(window.frame) {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    // MARK: Ingest

    func ingestDroppedURLs(_ urls: [URL]) {
        let files = ImageInputScanner.expandURLs(urls)
        guard !files.isEmpty else {
            toast(L(
                "没有找到可处理的图片",
                "No supported images were found",
                "Поддерживаемые изображения не найдены"
            ))
            return
        }
        ingest(sources: files.map { ImageInputSource.file($0) })
    }

    private func ingest(sources: [ImageInputSource]) {
        guard !sources.isEmpty else { return }

        var added: [ImageQueueItem] = []
        var failures = 0
        for source in sources {
            do {
                added.append(try coordinator.addSource(source, select: false))
            } catch {
                failures += 1
            }
        }

        guard !added.isEmpty else {
            toast(L(
                "无法添加这些图片",
                "These images could not be added",
                "Не удалось добавить эти изображения"
            ))
            refreshQueueUI()
            return
        }

        // Show the newest image the user just added.
        if let last = added.last {
            coordinator.select(id: last.id)
        }
        refreshQueueUI()
        loadActiveImage()

        if failures > 0 {
            toast(L(
                "已添加 \(added.count) 张，\(failures) 张无法读取",
                "Added \(added.count); \(failures) could not be read",
                "Добавлено \(added.count); \(failures) не удалось прочитать"
            ))
        }
    }

    private func clearQueue() {
        originalLoadGeneration &+= 1
        coordinator.clearAll()
        currentOriginalImage = nil
        currentProcessedImage = nil
        resetBatchUI()
        canvas.setImages(original: nil, processed: nil)
        canvas.setEmptyState(true)
        canvas.setAnimatedWarning(false)
        canvas.setComparisonSummary(text: "", isSmaller: nil)
        canvas.setLoading(false)
        refreshQueueUI()
    }

    // MARK: Closing

    func closeAndReleaseMemory() {
        originalLoadGeneration &+= 1
        if let window, window.isVisible {
            window.close()
        }
        releaseAllMemory()
    }

    func windowWillClose(_ notification: Notification) {
        releaseAllMemory()
        onClosed?()
    }

    private func releaseAllMemory() {
        originalLoadGeneration &+= 1
        coordinator.clearAll()
        currentOriginalImage = nil
        currentProcessedImage = nil
        resetBatchUI()
        canvas.setImages(original: nil, processed: nil)
        canvas.setEmptyState(true)
        canvas.setAnimatedWarning(false)
        canvas.setComparisonSummary(text: "", isSmaller: nil)
        canvas.setLoading(false)
        queueStrip.update(items: [], selectedID: nil)
        queueStrip.isHidden = true
        stripHeightConstraint?.constant = 0
        batchButton.isHidden = true
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    /// Drops the active batch session so late progress/completion callbacks
    /// from a cancelled export cannot touch a closed window.
    private func resetBatchUI() {
        batchSessionID = nil
        isBatchExporting = false
        progressRow.isHidden = true
        cancelButton.isHidden = true
        cancelButton.isEnabled = true
        progressBar.doubleValue = 0
        progressLabel.stringValue = ""
    }

    // MARK: Active image

    private var activeItem: ImageQueueItem? {
        guard let id = coordinator.selectedID else { return nil }
        return coordinator.items.first { $0.id == id }
    }

    private func loadActiveImage() {
        originalLoadGeneration &+= 1
        let generation = originalLoadGeneration
        // Discard any queued/in-flight preview for the previously selected item
        // before the new original finishes decoding.
        _ = coordinator.nextPreviewGeneration()

        guard let item = activeItem else {
            currentOriginalImage = nil
            currentProcessedImage = nil
            canvas.setImages(original: nil, processed: nil)
            canvas.setEmptyState(true)
            canvas.setAnimatedWarning(false)
            canvas.setComparisonSummary(text: "", isSmaller: nil)
            canvas.setLoading(false)
            return
        }

        let source = item.source
        let isAnimated = item.metadata.isAnimated
        currentOriginalImage = nil
        currentProcessedImage = nil
        canvas.setImages(original: nil, processed: nil)
        canvas.setEmptyState(false)
        canvas.setAnimatedWarning(isAnimated)
        canvas.setComparisonSummary(text: "", isSmaller: nil)
        canvas.setLoading(true)
        updateResizeFieldsForActiveItem()

        let id = item.id
        let coordinator = self.coordinator
        workQueue.async { [weak self] in
            // Decode through the coordinator so this payload is also what the
            // preview re-encodes; a selected image is decoded exactly once.
            let payload = try? coordinator.decodedPayload(for: id, source: source)
            let image = payload.flatMap(Self.makeCGImage(from:))
            DispatchQueue.main.async {
                guard let self, generation == self.originalLoadGeneration else { return }
                self.currentOriginalImage = image
                self.applyCanvasImages()
                if image == nil {
                    self.canvas.setLoading(false)
                    self.toast(L(
                        "无法读取这张图片",
                        "This image could not be read",
                        "Не удалось прочитать изображение"
                    ))
                    return
                }
                self.schedulePreview()
            }
        }
    }

    private func applyCanvasImages() {
        canvas.setImages(original: currentOriginalImage, processed: currentProcessedImage)
    }

    private static func makeCGImage(from payload: DecodedImagePayload) -> CGImage? {
        guard payload.width > 0, payload.height > 0,
              payload.rgba.count == payload.width * payload.height * 4,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        // Keep the decoded Data's backing storage alive for the provider's
        // lifetime instead of letting `CGDataProvider(data:)` copy it, so the
        // canvas and the coordinator cache share one RGBA buffer.
        let backing = payload.rgba as NSData
        let info = Unmanaged.passRetained(backing).toOpaque()
        guard let provider = CGDataProvider(
            dataInfo: info,
            data: backing.bytes.assumingMemoryBound(to: UInt8.self),
            size: backing.length,
            releaseData: { info, _, _ in
                if let info {
                    Unmanaged<NSData>.fromOpaque(info).release()
                }
            }
        ) else {
            Unmanaged<NSData>.fromOpaque(info).release()
            return nil
        }
        return CGImage(
            width: payload.width,
            height: payload.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: payload.width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.last.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue
            ),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    // MARK: Preview

    private func schedulePreview() {
        guard let scheduledID = coordinator.selectedID, activeItem != nil else { return }
        canvas.setLoading(true)
        coordinator.schedulePreview { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                // The user may have selected another queue item while this
                // encode was running; never paint one item's preview over
                // another item's original or metadata.
                guard self.coordinator.selectedID == scheduledID else { return }
                self.canvas.setLoading(false)
                guard let result else {
                    self.currentProcessedImage = nil
                    self.applyCanvasImages()
                    self.canvas.setComparisonSummary(text: "", isSmaller: nil)
                    return
                }
                self.currentProcessedImage = result.previewImage
                self.applyCanvasImages()
                self.updateComparisonSummary(result)
            }
        }
    }

    private func updateComparisonSummary(_ result: ProcessedImageResult) {
        guard let item = activeItem else { return }
        let formatted = ImageSizeDeltaFormatter.format(
            originalBytes: item.metadata.fileBytes,
            outputBytes: result.data.count,
            srcSize: (item.metadata.pixelWidth, item.metadata.pixelHeight),
            dstSize: (result.width, result.height),
            srcFormat: item.metadata.sourceFormatLabel,
            dstFormat: result.format
        )
        canvas.setComparisonSummary(text: formatted.text, isSmaller: formatted.isSmaller)
    }

    // MARK: Keyboard

    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command else { return false }

        // Let text editors keep their own clipboard shortcuts while typing.
        if let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor {
            if event.keyCode == 9 || event.keyCode == 8 { return false }
        }

        switch event.keyCode {
        case 9: // V
            pasteFromClipboard()
            return true
        case 1: // S
            saveActiveImage()
            return true
        case 8: // C
            copyProcessedImage()
            return true
        case 31: // O
            openFilesPanel()
            return true
        case 29: // 0
            canvas.zoomToFit()
            return true
        case 18: // 1
            canvas.zoomToActualSize()
            return true
        default:
            return false
        }
    }

    // MARK: Paste

    private func pasteFromClipboard() {
        let pasteboard = NSPasteboard.general

        let fileObjects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) ?? []
        let fileURLs = fileObjects.compactMap { ($0 as? NSURL) as URL? }.filter(\.isFileURL)
        if !fileURLs.isEmpty {
            ingestDroppedURLs(fileURLs)
            return
        }

        let pngData: Data? = {
            if let png = pasteboard.data(forType: .png) { return png }
            guard let tiff = pasteboard.data(forType: .tiff),
                  let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .png, properties: [:])
        }()
        guard let data = pngData else {
            toast(L(
                "剪贴板里没有图片",
                "The clipboard has no image",
                "В буфере обмена нет изображения"
            ))
            return
        }

        ingest(sources: [.memory(data, filename: Self.clipboardFilename())])
    }

    private static func clipboardFilename() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "clipboard-\(formatter.string(from: Date())).png"
    }

    // MARK: Open panel

    private func openFilesPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowsOtherFileTypes = false
        panel.allowedContentTypes = [.image]
        panel.prompt = L("添加", "Add", "Добавить")
        panel.message = L(
            "选择图片或文件夹（文件夹仅扫描一级目录）",
            "Choose images or a folder (folders are scanned one level deep)",
            "Выберите изображения или папку (папка сканируется на один уровень)"
        )
        isModalPanelActive = true
        let response = panel.runModal()
        isModalPanelActive = false
        guard response == .OK else { return }
        ingestDroppedURLs(panel.urls)
    }

    // MARK: Copy

    private func copyProcessedImage() {
        guard let item = activeItem else {
            toast(L("请先添加图片", "Add an image first", "Сначала добавьте изображение"))
            return
        }
        let source = item.source
        let settings = coordinator.settings
        let originalBytes = item.metadata.fileBytes

        workQueue.async { [weak self] in
            let result: Result<ProcessedImageResult, Error>
            do {
                let decoded = try ImageCodecBridge.decodeUprightRGBA(from: source)
                result = .success(try ImageCodecBridge.process(decoded, settings: settings))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let processed):
                    let image = NSImage(
                        cgImage: processed.previewImage,
                        size: NSSize(width: processed.width, height: processed.height)
                    )
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.writeObjects([image])
                    let size = Self.byteText(processed.data.count)
                    let detail = Self.reductionText(
                        originalBytes: originalBytes,
                        outputBytes: processed.data.count
                    )
                    self.toast(detail == nil
                        ? L("已复制图片 · \(size)", "Copied image · \(size)", "Изображение скопировано · \(size)")
                        : L(
                            "已复制图片 · \(size) \(detail!)",
                            "Copied image · \(size) \(detail!)",
                            "Изображение скопировано · \(size) \(detail!)"
                        ))
                case .failure(let error):
                    self.toast(error.localizedDescription)
                }
            }
        }
    }

    // MARK: Save

    private func saveActiveImage() {
        guard let item = activeItem else {
            toast(L("请先添加图片", "Add an image first", "Сначала добавьте изображение"))
            return
        }

        let settings = coordinator.settings
        let directory = Self.defaultDirectory(for: item)
        let suggested = suggestedFilename(for: item, directory: directory, settings: settings)

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        panel.nameFieldStringValue = suggested
        let extensionName = ImageCodecBridge.fileExtension(for: settings.format)
        if let type = UTType(filenameExtension: extensionName) {
            panel.allowedContentTypes = [type]
        }
        panel.prompt = L("保存", "Save", "Сохранить")

        isModalPanelActive = true
        let response = panel.runModal()
        isModalPanelActive = false
        guard response == .OK, var url = panel.url else { return }

        // Never overwrite the source file itself. Compare by resolved path and
        // file identity so a case-variant or symlink alias cannot slip through.
        if case .file(let sourceURL) = item.source,
           Self.isSameFile(url, sourceURL) {
            url = ImageCodecBridge.resolveUniqueOutputURL(
                directory: url.deletingLastPathComponent(),
                sourceName: sourceURL.lastPathComponent,
                format: settings.format,
                suffix: settings.outputSuffix,
                fileExists: { name in
                    FileManager.default.fileExists(
                        atPath: url.deletingLastPathComponent()
                            .appendingPathComponent(name).path
                    )
                }
            )
        }

        let source = item.source
        let destination = url
        workQueue.async { [weak self] in
            do {
                let decoded = try ImageCodecBridge.decodeUprightRGBA(from: source)
                let result = try ImageCodecBridge.process(decoded, settings: settings)
                try result.data.write(to: destination, options: .atomic)
                DispatchQueue.main.async {
                    self?.toast(L(
                        "已保存 \(destination.lastPathComponent)",
                        "Saved \(destination.lastPathComponent)",
                        "Сохранено: \(destination.lastPathComponent)"
                    ))
                }
            } catch {
                DispatchQueue.main.async {
                    self?.toast(error.localizedDescription)
                }
            }
        }
    }

    private static func isSameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        let canonicalLHS = lhs.resolvingSymlinksInPath().standardizedFileURL
        let canonicalRHS = rhs.resolvingSymlinksInPath().standardizedFileURL
        if canonicalLHS.path == canonicalRHS.path { return true }
        if canonicalLHS.path.compare(
            canonicalRHS.path,
            options: .caseInsensitive
        ) == .orderedSame {
            return true
        }

        // Two different paths can still be the same file (hard links, volume
        // aliases); file identity is authoritative when both sides exist.
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        let lhsValues = try? canonicalLHS.resourceValues(forKeys: keys)
        let rhsValues = try? canonicalRHS.resourceValues(forKeys: keys)
        guard let lhsID = lhsValues?.fileResourceIdentifier,
              let rhsID = rhsValues?.fileResourceIdentifier,
              let lhsObject = lhsID as? NSObject,
              let rhsObject = rhsID as? NSObject else {
            return false
        }
        return lhsObject.isEqual(rhsObject)
    }

    private static func defaultDirectory(for item: ImageQueueItem) -> URL {
        switch item.source {
        case .file(let url):
            return url.deletingLastPathComponent()
        case .memory:
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
        }
    }

    private func suggestedFilename(
        for item: ImageQueueItem,
        directory: URL,
        settings: ImageProcessSettings
    ) -> String {
        ImageCodecBridge.resolveUniqueOutputURL(
            directory: directory,
            sourceName: item.displayName,
            format: settings.format,
            suffix: settings.outputSuffix,
            fileExists: { name in
                FileManager.default.fileExists(
                    atPath: directory.appendingPathComponent(name).path
                )
            }
        ).lastPathComponent
    }

    // MARK: Batch export

    @objc private func batchExportTapped() {
        guard coordinator.items.count >= 2, !isBatchExporting else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("导出到此文件夹", "Export Here", "Экспортировать сюда")
        panel.message = L(
            "选择批量导出的目标文件夹",
            "Choose a folder for the batch export",
            "Выберите папку для пакетного экспорта"
        )
        isModalPanelActive = true
        let response = panel.runModal()
        isModalPanelActive = false
        guard response == .OK, let directory = panel.url else { return }

        startBatchExport(to: directory)
    }

    private func startBatchExport(to directory: URL) {
        isBatchExporting = true
        let session = UUID()
        batchSessionID = session
        let total = coordinator.items.count
        batchButton.isHidden = true
        progressRow.isHidden = false
        cancelButton.isHidden = false
        cancelButton.isEnabled = true
        progressBar.doubleValue = 0
        progressLabel.stringValue = "0 / \(total)"
        window?.contentView?.layoutSubtreeIfNeeded()

        coordinator.exportBatch(
            toDirectory: directory,
            progress: { [weak self] done, total in
                DispatchQueue.main.async {
                    guard let self, self.batchSessionID == session else { return }
                    self.updateBatchProgress(done: done, total: total)
                }
            },
            completion: { [weak self] summary in
                DispatchQueue.main.async {
                    guard let self, self.batchSessionID == session else { return }
                    self.finishBatchExport(summary, directory: directory)
                }
            }
        )
    }

    private func updateBatchProgress(done: Int, total: Int) {
        progressBar.doubleValue = total > 0
            ? Double(done) / Double(total) * 100
            : 0
        progressLabel.stringValue = "\(done) / \(total)"
    }

    @objc private func cancelBatchTapped() {
        coordinator.cancelBatch()
        cancelButton.isEnabled = false
        progressLabel.stringValue = L("正在取消…", "Cancelling…", "Отмена…")
    }

    private func finishBatchExport(_ summary: BatchExportSummary, directory: URL) {
        isBatchExporting = false
        batchSessionID = nil
        progressRow.isHidden = true
        cancelButton.isHidden = true
        refreshQueueUI()

        let savedText = Self.signedByteText(summary.totalSavedBytes)
        let originalText = Self.byteText(summary.totalOriginalBytes)
        let outputText = Self.byteText(summary.totalOutputBytes)

        let alert = NSAlert()
        alert.alertStyle = summary.failed > 0 ? .warning : .informational
        alert.messageText = L("导出完成", "Export Finished", "Экспорт завершён")
        var lines = [
            L(
                "成功 \(summary.succeeded) 张，失败 \(summary.failed) 张。",
                "\(summary.succeeded) succeeded, \(summary.failed) failed.",
                "Успешно: \(summary.succeeded), ошибок: \(summary.failed)."
            ),
            L(
                "总节省：\(savedText)（原图 \(originalText) → 输出 \(outputText)）",
                "Total saved: \(savedText) (original \(originalText) → output \(outputText))",
                "Всего сэкономлено: \(savedText) (исходно \(originalText) → вывод \(outputText))"
            ),
            L(
                "导出到：\(directory.path)",
                "Exported to: \(directory.path)",
                "Экспортировано в: \(directory.path)"
            )
        ]
        if summary.cancelled {
            lines.append(L("导出已取消。", "The export was cancelled.", "Экспорт отменён."))
        }
        for failure in summary.failures.prefix(4) {
            lines.append("• \(failure.displayName): \(failure.message)")
        }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: L("好", "OK", "Хорошо"))
        if !summary.outputURLs.isEmpty {
            alert.addButton(withTitle: L(
                "在 Finder 中显示",
                "Show in Finder",
                "Показать в Finder"
            ))
        }
        let response = alert.runModal()
        if response == .alertSecondButtonReturn, !summary.outputURLs.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(summary.outputURLs)
        }
    }

    private func refreshQueueUI() {
        queueStrip.update(items: coordinator.items, selectedID: coordinator.selectedID)

        let showStrip = coordinator.items.count >= 2
        queueStrip.isHidden = !showStrip
        stripHeightConstraint?.constant = showStrip
            ? BatchQueueStripView.preferredHeight
            : 0

        batchButton.isHidden = coordinator.items.count < 2 || isBatchExporting
        batchButton.title = L(
            "全部应用并导出 (\(coordinator.items.count))",
            "Apply to All & Export (\(coordinator.items.count))",
            "Применить ко всем и экспортировать (\(coordinator.items.count))"
        )
        canvas.setEmptyState(coordinator.items.isEmpty)
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    // MARK: Pin

    @objc private func pinToggled() {
        ToolPreferences.shared.setImageWindowPinned(pinButton.state == .on)
        applyPinLevel()
        updatePinButton()
    }

    private func applyPinLevel() {
        window?.level = ToolPreferences.shared.imageWindowPinned ? .floating : .normal
    }

    private func updatePinButton() {
        let pinned = ToolPreferences.shared.imageWindowPinned
        pinButton.state = pinned ? .on : .off
        pinButton.title = L("📌 置顶", "📌 Pin", "📌 Закрепить")
        pinButton.toolTip = L("保持窗口在最前面", "Keep the window on top", "Держать окно поверх других")
    }

    // MARK: Toast / formatting

    private func toast(_ message: String) {
        onToast?(message)
    }

    private static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    /// Signed size delta for the completion summary: positive means the batch
    /// saved space, negative means it grew.
    private static func signedByteText(_ bytes: Int) -> String {
        guard bytes != 0 else { return "0" }
        let magnitude = ByteCountFormatter.string(
            fromByteCount: Int64(abs(bytes)),
            countStyle: .file
        )
        return bytes > 0 ? "+\(magnitude)" : "-\(magnitude)"
    }

    private static func reductionText(originalBytes: Int, outputBytes: Int) -> String? {
        guard originalBytes > 0 else { return nil }
        let percent = Int(
            ((Double(outputBytes - originalBytes) / Double(originalBytes)) * 100).rounded()
        )
        return percent > 0 ? "+\(percent)%" : "\(percent)%"
    }

    // MARK: UI construction

    private func buildInterface(in window: NSWindow) {
        let root = NSView()
        window.contentView = root

        let topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(topBar)

        configureTopBar()

        let leading = NSStackView(views: [
            addButton, pasteButton, fitButton, actualSizeButton, zoomLabel
        ])
        leading.orientation = .horizontal
        leading.alignment = .centerY
        leading.spacing = 8
        leading.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(leading)

        pinButton.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(pinButton)

        let leftPane = NSView()
        leftPane.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(leftPane)

        canvas.translatesAutoresizingMaskIntoConstraints = false
        queueStrip.translatesAutoresizingMaskIntoConstraints = false
        leftPane.addSubview(canvas)
        leftPane.addSubview(queueStrip)

        let stripHeight = queueStrip.heightAnchor.constraint(equalToConstant: 0)
        stripHeightConstraint = stripHeight
        queueStrip.isHidden = true

        let inspector = NSView()
        inspector.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(inspector)

        buildInspector(in: inspector)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 44),

            leading.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            leading.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            pinButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            pinButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            leftPane.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            leftPane.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            leftPane.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            inspector.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            inspector.leadingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            inspector.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            inspector.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            inspector.widthAnchor.constraint(equalToConstant: Self.inspectorWidth),

            canvas.topAnchor.constraint(equalTo: leftPane.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: leftPane.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: queueStrip.topAnchor),
            queueStrip.leadingAnchor.constraint(equalTo: leftPane.leadingAnchor),
            queueStrip.trailingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            queueStrip.bottomAnchor.constraint(equalTo: leftPane.bottomAnchor),
            stripHeight
        ])

        canvas.onOpenFilesRequested = { [weak self] in
            self?.openFilesPanel()
        }
        canvas.onFilesDropped = { [weak self] urls in
            self?.ingestDroppedURLs(urls)
        }
        canvas.onZoomChanged = { [weak self] percent in
            self?.zoomLabel.stringValue = "\(percent)%"
        }

        queueStrip.onSelectItem = { [weak self] id in
            guard let self, id != self.coordinator.selectedID else { return }
            self.coordinator.select(id: id)
            self.refreshQueueUI()
            self.loadActiveImage()
        }
        queueStrip.onRemoveItem = { [weak self] id in
            guard let self else { return }
            let previous = self.coordinator.selectedID
            self.coordinator.removeItem(id: id)
            self.refreshQueueUI()
            if previous != self.coordinator.selectedID {
                self.loadActiveImage()
            }
        }
        queueStrip.onAddMore = { [weak self] in
            self?.openFilesPanel()
        }
        queueStrip.onClearAll = { [weak self] in
            self?.clearQueue()
        }
    }

    private func configureTopBar() {
        addButton.title = L("+ 添加图片", "+ Add Images", "+ Добавить")
        addButton.bezelStyle = .rounded
        addButton.controlSize = .regular
        addButton.font = .systemFont(ofSize: 12, weight: .medium)
        addButton.target = self
        addButton.action = #selector(addImagesTapped)

        pasteButton.title = L("粘贴 ⌘V", "Paste ⌘V", "Вставить ⌘V")
        pasteButton.bezelStyle = .rounded
        pasteButton.controlSize = .regular
        pasteButton.font = .systemFont(ofSize: 12, weight: .medium)
        pasteButton.target = self
        pasteButton.action = #selector(pasteTapped)

        fitButton.title = L("适应", "Fit", "Вписать")
        fitButton.bezelStyle = .rounded
        fitButton.controlSize = .regular
        fitButton.font = .systemFont(ofSize: 12)
        fitButton.target = self
        fitButton.action = #selector(fitTapped)

        actualSizeButton.title = "1:1"
        actualSizeButton.bezelStyle = .rounded
        actualSizeButton.controlSize = .regular
        actualSizeButton.font = .systemFont(ofSize: 12)
        actualSizeButton.target = self
        actualSizeButton.action = #selector(actualSizeTapped)

        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.setContentHuggingPriority(.required, for: .horizontal)

        pinButton.setButtonType(.toggle)
        pinButton.bezelStyle = .rounded
        pinButton.controlSize = .regular
        pinButton.font = .systemFont(ofSize: 12, weight: .medium)
        pinButton.target = self
        pinButton.action = #selector(pinToggled)
        updatePinButton()
    }

    private func buildInspector(in inspector: NSView) {
        inspectorScrollView.hasVerticalScroller = true
        inspectorScrollView.autohidesScrollers = true
        inspectorScrollView.drawsBackground = false
        inspectorScrollView.borderType = .noBorder
        inspectorScrollView.translatesAutoresizingMaskIntoConstraints = false
        inspector.addSubview(inspectorScrollView)

        let document = ImageProcessorFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        inspectorScrollView.documentView = document

        inspectorStack.orientation = .vertical
        inspectorStack.alignment = .leading
        inspectorStack.spacing = 10
        inspectorStack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(inspectorStack)

        let actionBar = NSView()
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        inspector.addSubview(actionBar)

        NSLayoutConstraint.activate([
            inspectorScrollView.topAnchor.constraint(equalTo: inspector.topAnchor, constant: 8),
            inspectorScrollView.leadingAnchor.constraint(equalTo: inspector.leadingAnchor, constant: 12),
            inspectorScrollView.trailingAnchor.constraint(equalTo: inspector.trailingAnchor, constant: -12),
            inspectorScrollView.bottomAnchor.constraint(equalTo: actionBar.topAnchor, constant: -6),

            actionBar.leadingAnchor.constraint(equalTo: inspector.leadingAnchor, constant: 12),
            actionBar.trailingAnchor.constraint(equalTo: inspector.trailingAnchor, constant: -12),
            actionBar.bottomAnchor.constraint(equalTo: inspector.bottomAnchor, constant: -10),
            actionBar.heightAnchor.constraint(equalToConstant: Self.actionBarHeight),

            document.leadingAnchor.constraint(equalTo: inspectorScrollView.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: inspectorScrollView.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: inspectorScrollView.contentView.widthAnchor),
            inspectorStack.topAnchor.constraint(equalTo: document.topAnchor),
            inspectorStack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            inspectorStack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            inspectorStack.bottomAnchor.constraint(equalTo: document.bottomAnchor)
        ])

        buildInspectorRows()
        buildActionBar(in: actionBar)
    }

    private func buildInspectorRows() {
        // Output format.
        fill(sectionLabel(L("输出格式", "Output Format", "Формат вывода")), in: inspectorStack)

        formatPopup.removeAllItems()
        for format in ImageOutputFormat.availableFormats() {
            formatPopup.addItem(withTitle: formatTitle(format))
        }
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        fill(formatPopup, in: inspectorStack)

        // Quality (JPEG / HEIC / AVIF).
        let qualityTitle = label(L("质量", "Quality", "Качество"))
        qualityTitle.setContentHuggingPriority(.required, for: .horizontal)
        qualityValueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        qualityValueLabel.setContentHuggingPriority(.required, for: .horizontal)
        qualitySlider.minValue = 1
        qualitySlider.maxValue = 100
        qualitySlider.isContinuous = true
        qualitySlider.target = self
        qualitySlider.action = #selector(qualityChanged)
        qualitySlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        qualityRow.orientation = .horizontal
        qualityRow.alignment = .centerY
        qualityRow.spacing = 8
        qualityRow.addArrangedSubview(qualityTitle)
        qualityRow.addArrangedSubview(qualitySlider)
        qualityRow.addArrangedSubview(qualityValueLabel)
        fill(qualityRow, in: inspectorStack)

        // PNG section.
        pngSection.orientation = .vertical
        pngSection.alignment = .leading
        pngSection.spacing = 6
        fill(pngSection, in: inspectorStack)

        fill(sectionLabel(L("优化级别", "Optimization", "Оптимизация")), in: pngSection)
        pngLevelControl.segmentCount = 3
        pngLevelControl.setLabel(L("快速", "Fast", "Быстро"), forSegment: 0)
        pngLevelControl.setLabel(L("标准", "Standard", "Стандарт"), forSegment: 1)
        pngLevelControl.setLabel(L("极限", "Extreme", "Максимум"), forSegment: 2)
        pngLevelControl.trackingMode = .selectOne
        pngLevelControl.segmentStyle = .rounded
        pngLevelControl.controlSize = .small
        pngLevelControl.target = self
        pngLevelControl.action = #selector(pngLevelChanged)
        fill(pngLevelControl, in: pngSection)

        reducePaletteCheckbox.setButtonType(.switch)
        reducePaletteCheckbox.title = L("减少调色板 (PNG-8)", "Reduce palette (PNG-8)", "Сократить палитру (PNG-8)")
        reducePaletteCheckbox.font = .systemFont(ofSize: 12)
        reducePaletteCheckbox.target = self
        reducePaletteCheckbox.action = #selector(reducePaletteChanged)
        fill(reducePaletteCheckbox, in: pngSection)

        let colorsRow = NSStackView()
        colorsRow.orientation = .horizontal
        colorsRow.alignment = .centerY
        colorsRow.spacing = 8
        let colorsTitle = label(L("颜色", "Colors", "Цвета"))
        colorsTitle.setContentHuggingPriority(.required, for: .horizontal)
        colorsRow.addArrangedSubview(colorsTitle)
        colorsPopup.removeAllItems()
        for count in Self.pngColorChoices {
            colorsPopup.addItem(withTitle: "\(count)")
        }
        colorsPopup.target = self
        colorsPopup.action = #selector(pngColorsChanged)
        colorsPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)
        colorsRow.addArrangedSubview(colorsPopup)
        fill(colorsRow, in: pngSection)

        ditherCheckbox.setButtonType(.switch)
        ditherCheckbox.title = L("抖动", "Dither", "Дизеринг")
        ditherCheckbox.font = .systemFont(ofSize: 12)
        ditherCheckbox.target = self
        ditherCheckbox.action = #selector(ditherChanged)
        fill(ditherCheckbox, in: pngSection)

        // Divider + resize section.
        fill(separatorRow(), in: inspectorStack)

        resizeCheckbox.setButtonType(.switch)
        resizeCheckbox.title = L("调整尺寸", "Resize", "Изменить размер")
        resizeCheckbox.font = .systemFont(ofSize: 12, weight: .medium)
        resizeCheckbox.target = self
        resizeCheckbox.action = #selector(resizeToggled)
        fill(resizeCheckbox, in: inspectorStack)

        resizeModeControl.segmentCount = 3
        resizeModeControl.setLabel(L("像素", "Pixels", "Пиксели"), forSegment: 0)
        resizeModeControl.setLabel(L("百分比", "Percent", "Проценты"), forSegment: 1)
        resizeModeControl.setLabel(L("最大边", "Max Edge", "Макс. сторона"), forSegment: 2)
        resizeModeControl.trackingMode = .selectOne
        resizeModeControl.segmentStyle = .rounded
        resizeModeControl.controlSize = .small
        resizeModeControl.target = self
        resizeModeControl.action = #selector(resizeModeChanged)
        fill(resizeModeControl, in: inspectorStack)

        configureResizeRows()
        fill(pixelsRow, in: inspectorStack)
        fill(percentRow, in: inspectorStack)
        fill(maxEdgeRow, in: inspectorStack)

        noUpscaleCheckbox.setButtonType(.switch)
        noUpscaleCheckbox.title = L("不放大原图", "Do not upscale", "Не увеличивать")
        noUpscaleCheckbox.font = .systemFont(ofSize: 12)
        noUpscaleCheckbox.state = .on
        noUpscaleCheckbox.target = self
        noUpscaleCheckbox.action = #selector(noUpscaleChanged)
        fill(noUpscaleCheckbox, in: inspectorStack)

        let filterRow = NSStackView()
        filterRow.orientation = .horizontal
        filterRow.alignment = .centerY
        filterRow.spacing = 8
        let filterTitle = label(L("算法", "Filter", "Алгоритм"))
        filterTitle.setContentHuggingPriority(.required, for: .horizontal)
        filterRow.addArrangedSubview(filterTitle)
        filterPopup.removeAllItems()
        filterPopup.addItems(withTitles: ["Lanczos3", "Catmull-Rom", "Bilinear", "Nearest"])
        filterPopup.target = self
        filterPopup.action = #selector(filterChanged)
        filterPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)
        filterRow.addArrangedSubview(filterPopup)
        fill(filterRow, in: inspectorStack)

        // Matte color (JPEG / BMP).
        fill(separatorRow(), in: inspectorStack)
        matteSection.orientation = .vertical
        matteSection.alignment = .leading
        matteSection.spacing = 6
        fill(matteSection, in: inspectorStack)
        fill(sectionLabel(L("透明底色", "Matte Color", "Фон")), in: matteSection)

        let matteRow = NSStackView()
        matteRow.orientation = .horizontal
        matteRow.alignment = .centerY
        matteRow.spacing = 8
        configureMatteButton(matteWhiteButton, title: L("白", "White", "Белый"), action: #selector(matteWhiteTapped))
        configureMatteButton(matteBlackButton, title: L("黑", "Black", "Чёрный"), action: #selector(matteBlackTapped))
        matteRow.addArrangedSubview(matteWhiteButton)
        matteRow.addArrangedSubview(matteBlackButton)
        matteColorWell.target = self
        matteColorWell.action = #selector(matteColorChanged)
        matteColorWell.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            matteColorWell.widthAnchor.constraint(equalToConstant: 26),
            matteColorWell.heightAnchor.constraint(equalToConstant: 22)
        ])
        matteRow.addArrangedSubview(matteColorWell)
        fill(matteRow, in: matteSection)
    }

    private func configureResizeRows() {
        pixelsRow.orientation = .horizontal
        pixelsRow.alignment = .centerY
        pixelsRow.spacing = 6
        let widthTitle = label(L("宽", "W", "Ш"))
        widthTitle.setContentHuggingPriority(.required, for: .horizontal)
        pixelsRow.addArrangedSubview(widthTitle)
        configureNumberField(widthField, tag: FieldTag.width, width: 60)
        pixelsRow.addArrangedSubview(widthField)

        lockButton.setButtonType(.toggle)
        lockButton.isBordered = false
        lockButton.imagePosition = .imageOnly
        lockButton.state = .on
        lockButton.target = self
        lockButton.action = #selector(lockToggled)
        lockButton.translatesAutoresizingMaskIntoConstraints = false
        lockButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        pixelsRow.addArrangedSubview(lockButton)

        let heightTitle = label(L("高", "H", "В"))
        heightTitle.setContentHuggingPriority(.required, for: .horizontal)
        pixelsRow.addArrangedSubview(heightTitle)
        configureNumberField(heightField, tag: FieldTag.height, width: 60)
        pixelsRow.addArrangedSubview(heightField)

        percentRow.orientation = .horizontal
        percentRow.alignment = .centerY
        percentRow.spacing = 6
        let percentTitle = label(L("百分比", "Percent", "Проц."))
        percentTitle.setContentHuggingPriority(.required, for: .horizontal)
        percentRow.addArrangedSubview(percentTitle)
        configureNumberField(percentField, tag: FieldTag.percent, width: 46)
        percentRow.addArrangedSubview(percentField)
        pixelsRow.spacing = 6
        for value in [25, 50, 75] {
            let button = presetButton("\(value)%", tag: value, action: #selector(percentPresetTapped))
            percentRow.addArrangedSubview(button)
        }

        maxEdgeRow.orientation = .horizontal
        maxEdgeRow.alignment = .centerY
        maxEdgeRow.spacing = 6
        let edgeTitle = label(L("最大边", "Max Edge", "Макс."))
        edgeTitle.setContentHuggingPriority(.required, for: .horizontal)
        maxEdgeRow.addArrangedSubview(edgeTitle)
        configureNumberField(maxEdgeField, tag: FieldTag.maxEdge, width: 50)
        maxEdgeRow.addArrangedSubview(maxEdgeField)
        for value in [1920, 1280, 1080] {
            let button = presetButton("\(value)", tag: value, action: #selector(maxEdgePresetTapped))
            maxEdgeRow.addArrangedSubview(button)
        }
    }

    private func buildActionBar(in actionBar: NSView) {
        copyButton.title = L("复制图片", "Copy Image", "Копировать")
        styleActionButton(copyButton, action: #selector(copyTapped))

        saveButton.title = L("保存…", "Save…", "Сохранить…")
        styleActionButton(saveButton, action: #selector(saveTapped))

        let copySaveRow = NSStackView(views: [copyButton, saveButton])
        copySaveRow.orientation = .horizontal
        copySaveRow.distribution = .fillEqually
        copySaveRow.alignment = .centerY
        copySaveRow.spacing = 8

        batchButton.title = L("全部应用并导出", "Apply to All & Export", "Применить ко всем")
        batchButton.bezelStyle = .rounded
        batchButton.controlSize = .regular
        batchButton.font = .systemFont(ofSize: 12, weight: .semibold)
        batchButton.target = self
        batchButton.action = #selector(batchExportTapped)
        batchButton.isHidden = true

        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 100
        progressBar.controlSize = .small
        progressBar.setContentHuggingPriority(.defaultLow, for: .horizontal)

        progressLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        progressLabel.textColor = .secondaryLabelColor
        progressLabel.setContentHuggingPriority(.required, for: .horizontal)

        cancelButton.title = L("取消", "Cancel", "Отмена")
        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.font = .systemFont(ofSize: 11)
        cancelButton.target = self
        cancelButton.action = #selector(cancelBatchTapped)
        cancelButton.setContentHuggingPriority(.required, for: .horizontal)

        progressRow.orientation = .horizontal
        progressRow.alignment = .centerY
        progressRow.spacing = 8
        progressRow.addArrangedSubview(progressBar)
        progressRow.addArrangedSubview(progressLabel)
        progressRow.addArrangedSubview(cancelButton)
        progressRow.isHidden = true

        let actionStack = NSStackView(views: [copySaveRow, batchButton, progressRow])
        actionStack.orientation = .vertical
        actionStack.alignment = .leading
        actionStack.spacing = 8
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        actionBar.addSubview(actionStack)

        NSLayoutConstraint.activate([
            actionStack.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            actionStack.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            actionStack.topAnchor.constraint(equalTo: actionBar.topAnchor),
            copySaveRow.widthAnchor.constraint(equalTo: actionStack.widthAnchor),
            batchButton.widthAnchor.constraint(equalTo: actionStack.widthAnchor),
            progressRow.widthAnchor.constraint(equalTo: actionStack.widthAnchor)
        ])
    }

    private func styleActionButton(_ button: NSButton, action: Selector) {
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.target = self
        button.action = action
    }

    private func configureNumberField(_ field: NSTextField, tag: Int, width: CGFloat) {
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.controlSize = .small
        field.delegate = self
        field.tag = tag
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func configureMatteButton(_ button: NSButton, title: String, action: Selector) {
        button.title = title
        button.setButtonType(.toggle)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11)
        button.target = self
        button.action = action
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    private func fill(_ view: NSView, in stack: NSStackView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func label(
        _ text: String,
        size: CGFloat = 12,
        weight: NSFont.Weight = .regular
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        let field = label(text, size: 11, weight: .semibold)
        field.textColor = .secondaryLabelColor
        return field
    }

    private func separatorRow() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func presetButton(_ title: String, tag: Int, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .mini
        button.font = .systemFont(ofSize: 9)
        button.tag = tag
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    // MARK: Control state

    private func refreshControls() {
        let formats = ImageOutputFormat.availableFormats()
        formatPopup.removeAllItems()
        for format in formats {
            formatPopup.addItem(withTitle: formatTitle(format))
        }
        if let index = formats.firstIndex(of: coordinator.settings.format) {
            formatPopup.selectItem(at: index)
        } else if let first = formats.first {
            coordinator.settings.format = first
            formatPopup.selectItem(at: 0)
        }

        qualitySlider.doubleValue = Double(coordinator.settings.quality)
        qualityValueLabel.stringValue = "\(coordinator.settings.quality)"

        pngLevelControl.selectedSegment = pngLevelIndex(coordinator.settings.pngLevel)
        reducePaletteCheckbox.state = coordinator.settings.pngReducePalette ? .on : .off
        if let index = Self.pngColorChoices.firstIndex(of: coordinator.settings.pngMaxColors) {
            colorsPopup.selectItem(at: index)
        } else {
            colorsPopup.selectItem(at: 0)
        }
        ditherCheckbox.state = coordinator.settings.pngDither ? .on : .off

        resizeCheckbox.state = coordinator.settings.resizeMode == .none ? .off : .on
        let displayedMode = coordinator.settings.resizeMode == .none
            ? lastNonNoneResizeMode
            : coordinator.settings.resizeMode
        resizeModeControl.selectedSegment = resizeModeIndex(displayedMode)
        noUpscaleCheckbox.state = coordinator.settings.noUpscale ? .on : .off
        filterPopup.selectItem(at: filterIndex(coordinator.settings.filter))

        updateResizeFieldsForActiveItem()
        updateResizeRows()
        updateFormatVisibility()
        updateMatteSelection()
        updatePinButton()
    }

    private func updateFormatVisibility() {
        let format = coordinator.settings.format
        qualityRow.isHidden = !(format == .jpeg || format == .heic || format == .avif)
        pngSection.isHidden = format != .png
        matteSection.isHidden = !(format == .jpeg || format == .bmp)
        let reduce = reducePaletteCheckbox.state == .on
        colorsPopup.isEnabled = reduce
        ditherCheckbox.isEnabled = reduce
    }

    private func updateResizeRows() {
        let mode = coordinator.settings.resizeMode
        let enabled = mode != .none
        resizeModeControl.isEnabled = enabled
        noUpscaleCheckbox.isEnabled = enabled
        filterPopup.isEnabled = enabled
        pixelsRow.isHidden = !(enabled && mode == .pixels)
        percentRow.isHidden = !(enabled && mode == .percent)
        maxEdgeRow.isHidden = !(enabled && mode == .maxEdge)
        updateLockImage()
    }

    private func updateResizeFieldsForActiveItem() {
        if let item = activeItem {
            let width = max(1, item.metadata.pixelWidth)
            let height = max(1, item.metadata.pixelHeight)
            if coordinator.settings.targetWidth <= 0 {
                coordinator.settings.targetWidth = width
            }
            if coordinator.settings.targetHeight <= 0 {
                coordinator.settings.targetHeight = height
            }
            if coordinator.settings.maxEdge <= 0 {
                coordinator.settings.maxEdge = max(width, height)
            }
        }
        widthField.stringValue = coordinator.settings.targetWidth > 0
            ? "\(coordinator.settings.targetWidth)"
            : ""
        heightField.stringValue = coordinator.settings.targetHeight > 0
            ? "\(coordinator.settings.targetHeight)"
            : ""
        percentField.stringValue = "\(coordinator.settings.scalePercent)"
        maxEdgeField.stringValue = coordinator.settings.maxEdge > 0
            ? "\(coordinator.settings.maxEdge)"
            : ""
        updateLockImage()
    }

    private func updateLockImage() {
        let locked = coordinator.settings.lockAspect
        lockButton.state = locked ? .on : .off
        let name = locked ? "lock.fill" : "lock.open"
        let description = locked
            ? L("锁定纵横比", "Lock aspect ratio", "Заблокировать пропорции")
            : L("解锁纵横比", "Unlock aspect ratio", "Разблокировать пропорции")
        lockButton.image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        lockButton.toolTip = description
    }

    private func updateMatteSelection() {
        let matte = coordinator.settings.matte
        matteWhiteButton.state = matte == .white ? .on : .off
        matteBlackButton.state = matte == .black ? .on : .off
        matteColorWell.color = NSColor(
            srgbRed: CGFloat(matte.r) / 255,
            green: CGFloat(matte.g) / 255,
            blue: CGFloat(matte.b) / 255,
            alpha: 1
        )
    }

    // MARK: Indices

    private func formatTitle(_ format: ImageOutputFormat) -> String {
        switch format {
        case .jpeg: return "JPEG (MozJPEG)"
        case .png: return "PNG (OxiPNG)"
        default: return format.rawValue.uppercased()
        }
    }

    private func pngLevelIndex(_ level: ImagePngLevel) -> Int {
        switch level {
        case .fast: return 0
        case .standard: return 1
        case .max: return 2
        }
    }

    private func resizeModeIndex(_ mode: ImageResizeMode) -> Int {
        switch mode {
        case .percent: return 1
        case .maxEdge: return 2
        default: return 0
        }
    }

    private func filterIndex(_ filter: ImageResizeFilter) -> Int {
        switch filter {
        case .lanczos3: return 0
        case .catmullRom: return 1
        case .bilinear: return 2
        case .nearest: return 3
        }
    }

    // MARK: Actions

    @objc private func addImagesTapped() {
        openFilesPanel()
    }

    @objc private func pasteTapped() {
        pasteFromClipboard()
    }

    @objc private func fitTapped() {
        canvas.zoomToFit()
    }

    @objc private func actualSizeTapped() {
        canvas.zoomToActualSize()
    }

    @objc private func copyTapped() {
        copyProcessedImage()
    }

    @objc private func saveTapped() {
        saveActiveImage()
    }

    @objc private func formatChanged() {
        let formats = ImageOutputFormat.availableFormats()
        let index = formatPopup.indexOfSelectedItem
        guard formats.indices.contains(index) else { return }
        coordinator.settings.format = formats[index]
        currentProcessedImage = nil
        applyCanvasImages()
        updateFormatVisibility()
        schedulePreview()
    }

    @objc private func qualityChanged() {
        let value = min(100, max(1, Int(qualitySlider.doubleValue.rounded())))
        coordinator.settings.quality = value
        qualityValueLabel.stringValue = "\(value)"
        schedulePreview()
    }

    @objc private func pngLevelChanged() {
        switch pngLevelControl.selectedSegment {
        case 0: coordinator.settings.pngLevel = .fast
        case 1: coordinator.settings.pngLevel = .standard
        case 2: coordinator.settings.pngLevel = .max
        default: return
        }
        schedulePreview()
    }

    @objc private func reducePaletteChanged() {
        coordinator.settings.pngReducePalette = reducePaletteCheckbox.state == .on
        updateFormatVisibility()
        schedulePreview()
    }

    @objc private func pngColorsChanged() {
        let index = colorsPopup.indexOfSelectedItem
        guard Self.pngColorChoices.indices.contains(index) else { return }
        coordinator.settings.pngMaxColors = Self.pngColorChoices[index]
        schedulePreview()
    }

    @objc private func ditherChanged() {
        coordinator.settings.pngDither = ditherCheckbox.state == .on
        schedulePreview()
    }

    @objc private func resizeToggled() {
        if resizeCheckbox.state == .on {
            let mode = lastNonNoneResizeMode == .none ? .pixels : lastNonNoneResizeMode
            coordinator.settings.resizeMode = mode
            updateResizeFieldsForActiveItem()
        } else {
            coordinator.settings.resizeMode = .none
        }
        updateResizeRows()
        schedulePreview()
    }

    @objc private func resizeModeChanged() {
        let mode: ImageResizeMode
        switch resizeModeControl.selectedSegment {
        case 1: mode = .percent
        case 2: mode = .maxEdge
        default: mode = .pixels
        }
        lastNonNoneResizeMode = mode
        coordinator.settings.resizeMode = mode
        resizeCheckbox.state = .on
        updateResizeFieldsForActiveItem()
        updateResizeRows()
        schedulePreview()
    }

    @objc private func lockToggled() {
        coordinator.settings.lockAspect = lockButton.state == .on
        updateLockImage()
        schedulePreview()
    }

    @objc private func noUpscaleChanged() {
        coordinator.settings.noUpscale = noUpscaleCheckbox.state == .on
        schedulePreview()
    }

    @objc private func filterChanged() {
        switch filterPopup.indexOfSelectedItem {
        case 1: coordinator.settings.filter = .catmullRom
        case 2: coordinator.settings.filter = .bilinear
        case 3: coordinator.settings.filter = .nearest
        default: coordinator.settings.filter = .lanczos3
        }
        schedulePreview()
    }

    @objc private func percentPresetTapped(_ sender: NSButton) {
        coordinator.settings.scalePercent = min(400, max(1, sender.tag))
        percentField.stringValue = "\(coordinator.settings.scalePercent)"
        schedulePreview()
    }

    @objc private func maxEdgePresetTapped(_ sender: NSButton) {
        coordinator.settings.maxEdge = max(1, sender.tag)
        maxEdgeField.stringValue = "\(coordinator.settings.maxEdge)"
        schedulePreview()
    }

    @objc private func matteWhiteTapped() {
        coordinator.settings.matte = .white
        updateMatteSelection()
        schedulePreview()
    }

    @objc private func matteBlackTapped() {
        coordinator.settings.matte = .black
        updateMatteSelection()
        schedulePreview()
    }

    @objc private func matteColorChanged() {
        let color = matteColorWell.color.usingColorSpace(.sRGB) ?? .white
        coordinator.settings.matte = ImageMatteColor(
            r: UInt8(min(255, max(0, (color.redComponent * 255).rounded()))),
            g: UInt8(min(255, max(0, (color.greenComponent * 255).rounded()))),
            b: UInt8(min(255, max(0, (color.blueComponent * 255).rounded())))
        )
        matteWhiteButton.state = .off
        matteBlackButton.state = .off
        schedulePreview()
    }

    private func syncAspectRatio(fromWidth: Bool) {
        guard coordinator.items.count == 1,
              coordinator.settings.lockAspect,
              let item = activeItem else { return }
        let sourceWidth = max(1, item.metadata.pixelWidth)
        let sourceHeight = max(1, item.metadata.pixelHeight)

        if fromWidth {
            let width = coordinator.settings.targetWidth
            guard width > 0 else { return }
            let height = max(1, Int((Double(width) * Double(sourceHeight)
                / Double(sourceWidth)).rounded()))
            coordinator.settings.targetHeight = height
            heightField.stringValue = "\(height)"
        } else {
            let height = coordinator.settings.targetHeight
            guard height > 0 else { return }
            let width = max(1, Int((Double(height) * Double(sourceWidth)
                / Double(sourceHeight)).rounded()))
            coordinator.settings.targetWidth = width
            widthField.stringValue = "\(width)"
        }
    }
}

// MARK: - Text field editing

extension ImageProcessorWindowController: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) ?? 0

        switch field.tag {
        case FieldTag.width:
            guard value > 0 else { return }
            coordinator.settings.targetWidth = min(16_384, value)
            syncAspectRatio(fromWidth: true)
        case FieldTag.height:
            guard value > 0 else { return }
            coordinator.settings.targetHeight = min(16_384, value)
            syncAspectRatio(fromWidth: false)
        case FieldTag.percent:
            guard value > 0 else { return }
            coordinator.settings.scalePercent = min(400, max(1, value))
        case FieldTag.maxEdge:
            guard value > 0 else { return }
            coordinator.settings.maxEdge = min(16_384, value)
        default:
            return
        }
        schedulePreview()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) ?? 0

        switch field.tag {
        case FieldTag.width:
            let clamped = min(16_384, max(1, value))
            coordinator.settings.targetWidth = clamped
            field.stringValue = "\(clamped)"
        case FieldTag.height:
            let clamped = min(16_384, max(1, value))
            coordinator.settings.targetHeight = clamped
            field.stringValue = "\(clamped)"
        case FieldTag.percent:
            let clamped = min(400, max(1, value))
            coordinator.settings.scalePercent = clamped
            field.stringValue = "\(clamped)"
        case FieldTag.maxEdge:
            let clamped = min(16_384, max(1, value))
            coordinator.settings.maxEdge = clamped
            field.stringValue = "\(clamped)"
        default:
            return
        }
        schedulePreview()
    }
}

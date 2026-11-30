import AppKit
import CoreGraphics

// MARK: - Overlay panel

@available(macOS 14.0, *)
private final class CaptureOverlayPanel: NSPanel {
    let screenIndex: Int

    init(frame: CGRect, screenIndex: Int) {
        self.screenIndex = screenIndex
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Controller

@available(macOS 14.0, *)
final class CaptureOverlayController: NSObject {
    static let shared = CaptureOverlayController()

    var onToast: ((String) -> Void)?
    var onActiveChanged: ((Bool) -> Void)?
    private(set) var isActive = false

    private var session: CaptureSessionState?
    private var panels: [CaptureOverlayPanel] = []
    private var toolbar: CaptureToolbarView?
    private var activeScreenIndex = 0
    private var options: ScreenshotOptions?
    private var previousApp: NSRunningApplication?
    private var screenObserver: NSObjectProtocol?
    private var captureTask: Task<Void, Never>?

    private var activePanel: CaptureOverlayPanel? {
        panels.indices.contains(activeScreenIndex) ? panels[activeScreenIndex] : nil
    }

    private var activeCanvas: CaptureCanvasView? {
        activePanel?.contentView as? CaptureCanvasView
    }

    private var activeScreenResult: ScreenCaptureResult? {
        guard let session, session.screens.indices.contains(activeScreenIndex) else { return nil }
        return session.screens[activeScreenIndex]
    }

    // MARK: Lifecycle

    func start(options: ScreenshotOptions, excludedWindowNumbers: Set<CGWindowID>) {
        guard !isActive else { return }
        self.options = options
        previousApp = NSWorkspace.shared.frontmostApplication
        isActive = true
        onActiveChanged?(true)

        guard ScreenCaptureEngine.hasPermission() else {
            _ = ScreenCaptureEngine.requestPermission()
            presentPermissionAlert()
            finish()
            return
        }

        let keeping = PinWindowManager.shared.pinnedWindowNumbers
        captureTask?.cancel()
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let results = try await ScreenCaptureEngine.capture(
                    keepingWindowNumbers: keeping,
                    includeKuroCat: options.includeKuroCat,
                    excludedWindowNumbers: excludedWindowNumbers
                )
                self.present(results)
            } catch {
                self.onToast?(L(
                    "屏幕捕获失败，请检查屏幕录制权限",
                    "Screen capture failed. Check Screen Recording permission.",
                    "Не удалось захватить экран. Проверьте разрешение на запись экрана."
                ))
                self.finish()
            }
        }
    }

    func cancel() {
        activeCanvas?.commitActiveTextIfNeeded()
        finish()
    }

    private func present(_ results: [ScreenCaptureResult]) {
        guard isActive, !results.isEmpty else {
            finish()
            return
        }

        let cursor = NSEvent.mouseLocation
        let geometries = results.map {
            CaptureScreenGeometry(frame: $0.screenFrame, scale: $0.scale, windows: $0.windows)
        }
        let model = CaptureSessionModel(screens: geometries, cursor: cursor)
        let state = CaptureSessionState(screens: results, model: model)
        session = state
        activeScreenIndex = geometries.firstIndex { $0.frame.contains(cursor) } ?? 0

        for (index, result) in results.enumerated() {
            let panel = CaptureOverlayPanel(frame: result.screenFrame, screenIndex: index)
            let canvas = CaptureCanvasView(screenIndex: index, session: state)
            canvas.delegate = self
            canvas.frame = CGRect(origin: .zero, size: result.screenFrame.size)
            canvas.autoresizingMask = [.width, .height]
            panel.contentView = canvas
            panel.orderFrontRegardless()
            panels.append(panel)
        }

        let toolbar = CaptureToolbarView(
            frame: CGRect(origin: .zero, size: CaptureToolbarLayout.mainSize)
        )
        toolbar.onAction = { [weak self] action in self?.handleToolbar(action) }
        toolbar.onStyleChanged = { [weak self] style in self?.handleStyleChanged(style) }
        toolbar.isHidden = true
        self.toolbar = toolbar
        activeCanvas?.addSubview(toolbar)

        if let panel = activePanel, let canvas = activeCanvas {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(canvas)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.set()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cancel()
        }
    }

    private func finish() {
        captureTask?.cancel()
        captureTask = nil

        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }

        toolbar?.removeFromSuperview()
        toolbar = nil

        for panel in panels {
            (panel.contentView as? CaptureCanvasView)?.commitActiveTextIfNeeded()
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panels.removeAll()

        session?.mosaicCache.clear()
        session = nil
        options = nil

        let wasActive = isActive
        isActive = false
        restoreFrontmost()
        if wasActive { onActiveChanged?(false) }
    }

    private func restoreFrontmost() {
        guard let app = previousApp,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else {
            previousApp = nil
            return
        }
        app.activate()
        previousApp = nil
    }

    private func presentPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = L("需要屏幕录制权限", "Screen Recording Permission Needed", "Нужен доступ к записи экрана")
        alert.informativeText = L(
            "请在「系统设置 → 隐私与安全性 → 屏幕录制」中勾选 KuroCat 后重试。",
            "Enable KuroCat in System Settings → Privacy & Security → Screen Recording, then try again.",
            "Включите KuroCat в «Системные настройки → Конфиденциальность → Запись экрана» и повторите."
        )
        alert.addButton(withTitle: L("打开系统设置", "Open System Settings", "Открыть настройки"))
        alert.addButton(withTitle: L("取消", "Cancel", "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            ScreenCaptureEngine.openPermissionSettings()
        }
    }

    // MARK: Toolbar

    private func updateToolbar() {
        guard let session, let toolbar else { return }
        let selection = session.model.selection
        guard !selection.isEmpty, let result = activeScreenResult else {
            toolbar.isHidden = true
            return
        }
        toolbar.isHidden = false

        let secondaryVisible = session.activeTool != nil || session.document.selectedObjectID != nil
        let selectedObject = session.document.selectedObjectID
            .flatMap { session.document.object(id: $0) }
        let displayStyle = selectedObject?.style ?? session.style
        let displayTool = displayTool(for: session)
        toolbar.update(
            activeTool: session.activeTool,
            displayToolForSecondary: displayTool,
            style: displayStyle,
            canUndo: session.document.canUndo,
            canRedo: session.document.canRedo,
            secondaryVisible: secondaryVisible
        )

        let layout = CaptureToolbarLayout.frames(
            selection: selection,
            screen: result.screenFrame,
            secondaryVisible: secondaryVisible
        )
        let origin = result.screenFrame.origin
        let screenWidth = result.screenFrame.width
        let screenHeight = result.screenFrame.height

        // Hug the actual content width while keeping the right edge aligned.
        let mainWidth = min(toolbar.mainContentWidth, screenWidth)
        let mainHeight = CaptureToolbarLayout.mainSize.height
        var mainX = layout.main.maxX - origin.x - mainWidth
        mainX = max(0, min(mainX, screenWidth - mainWidth))
        var mainY = layout.main.minY - origin.y
        mainY = max(0, min(mainY, screenHeight - mainHeight))
        let mainLocal = CGRect(x: mainX, y: mainY, width: mainWidth, height: mainHeight)

        var secondaryLocal: CGRect?
        if secondaryVisible, let secondary = layout.secondary {
            let width = min(toolbar.secondaryContentWidth, screenWidth)
            let height = CaptureToolbarLayout.secondarySize.height
            var x = secondary.maxX - origin.x - width
            x = max(0, min(x, screenWidth - width))
            var y = secondary.minY - origin.y
            y = max(0, min(y, screenHeight - height))
            secondaryLocal = CGRect(x: x, y: y, width: width, height: height)
        }
        toolbar.layout(main: mainLocal, secondary: secondaryLocal)
    }

    private func displayTool(for session: CaptureSessionState) -> AnnotationTool? {
        if let tool = session.activeTool { return tool }
        if let id = session.document.selectedObjectID,
           let object = session.document.object(id: id) {
            return Self.tool(for: object.kind)
        }
        return nil
    }

    private static func tool(for kind: AnnotationKind) -> AnnotationTool {
        switch kind {
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .polyline: return .polyline
        case .arrow: return .arrow
        case .pen: return .pen
        case .highlighter: return .highlighter
        case .mosaic: return .mosaic
        case .text: return .text
        }
    }

    private func handleToolbar(_ action: CaptureToolbarAction) {
        guard let session else { return }
        switch action {
        case .selectTool(let tool):
            session.activeTool = tool
            if let tool {
                session.style = AnnotationStyle.defaults(for: tool)
            }
            session.model.setAnnotating(tool != nil)
            if tool == nil {
                session.document.select(id: nil)
            }
            refreshAll()
            updateToolbar()
        case .undo:
            if session.document.undo() {
                refreshAll()
                updateToolbar()
            }
        case .redo:
            if session.document.redo() {
                refreshAll()
                updateToolbar()
            }
        case .save:
            performSave()
        case .pin:
            performPin()
        case .confirm:
            performCopy()
        case .cancel:
            cancel()
        }
    }

    private func handleStyleChanged(_ style: AnnotationStyle) {
        guard let session else { return }
        session.style = style
        if let id = session.document.selectedObjectID {
            session.document.mutate(id: id) { $0.style = style }
        }
        refreshAll()
        toolbar?.update(
            activeTool: session.activeTool,
            displayToolForSecondary: displayTool(for: session),
            style: style,
            canUndo: session.document.canUndo,
            canRedo: session.document.canRedo,
            secondaryVisible: session.activeTool != nil || session.document.selectedObjectID != nil
        )
    }

    private func refreshAll() {
        for panel in panels {
            (panel.contentView as? CaptureCanvasView)?.refresh()
        }
    }

    // MARK: Output

    private func compositeImage() -> CGImage? {
        guard let session, let result = activeScreenResult else { return nil }
        activeCanvas?.commitActiveTextIfNeeded()
        return AnnotationRenderer.renderComposite(
            baseImage: result.image,
            selection: session.model.selection,
            screenFrame: result.screenFrame,
            scale: result.scale,
            objects: session.document.objects,
            mosaicCache: session.mosaicCache
        )
    }

    private func performCopy() {
        guard let session, !session.model.selection.isEmpty else { return }
        guard let image = compositeImage() else {
            onToast?(L("合成截图失败", "Failed to render screenshot", "Не удалось собрать снимок"))
            finish()
            return
        }
        let selection = session.model.selection
        finish()

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let png = ImageExport.data(image, format: .png) {
            pasteboard.setData(png, forType: .png)
        }
        pasteboard.writeObjects([
            NSImage(cgImage: image, size: NSSize(width: selection.width, height: selection.height))
        ])
        onToast?(L("已复制到剪贴板", "Copied to clipboard", "Скопировано в буфер"))
    }

    private func performSave() {
        guard let session, let options, !session.model.selection.isEmpty else { return }
        guard let image = compositeImage() else {
            onToast?(L("合成截图失败", "Failed to render screenshot", "Не удалось собрать снимок"))
            finish()
            return
        }
        finish()

        let savePanel = NSSavePanel()
        savePanel.directoryURL = options.saveDirectory
        savePanel.nameFieldStringValue = ImageExport.timestampName(format: options.imageFormat)
        savePanel.canCreateDirectories = true
        savePanel.begin { [weak self] response in
            guard response == .OK, let url = savePanel.url else { return }
            guard let data = ImageExport.data(image, format: options.imageFormat) else {
                self?.onToast?(L("保存失败", "Save failed", "Не удалось сохранить"))
                return
            }
            do {
                try data.write(to: url)
                self?.onToast?(L("已保存截图", "Screenshot saved", "Снимок сохранён"))
            } catch {
                self?.onToast?(L("保存失败", "Save failed", "Не удалось сохранить"))
            }
        }
    }

    private func performPin() {
        guard let session, let options, !session.model.selection.isEmpty else { return }
        guard let image = compositeImage() else {
            onToast?(L("合成截图失败", "Failed to render screenshot", "Не удалось собрать снимок"))
            finish()
            return
        }
        let selection = session.model.selection
        PinWindowManager.shared.pin(
            image: image,
            at: selection,
            defaultSaveDirectory: options.saveDirectory,
            defaultFormat: options.imageFormat
        )
        finish()
    }
}

// MARK: - CaptureCanvasDelegate

@available(macOS 14.0, *)
extension CaptureOverlayController: CaptureCanvasDelegate {
    func canvasDidChange(_ canvas: CaptureCanvasView) {
        refreshAll()
        updateToolbar()
    }

    func canvasDidRequestToolbar(_ canvas: CaptureCanvasView) {
        updateToolbar()
    }

    func canvasDidRequestCopy(_ canvas: CaptureCanvasView) {
        performCopy()
    }

    func canvasDidRequestSave(_ canvas: CaptureCanvasView) {
        performSave()
    }

    func canvasDidRequestPin(_ canvas: CaptureCanvasView) {
        performPin()
    }

    func canvasDidRequestCancel(_ canvas: CaptureCanvasView) {
        cancel()
    }

    func canvasDidCopyColor(_ canvas: CaptureCanvasView, text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        finish()
        onToast?(L("已复制 \(text)", "Copied \(text)", "Скопировано \(text)"))
    }

    func canvasDidActivateScreen(_ canvas: CaptureCanvasView, screenIndex: Int) {
        guard panels.indices.contains(screenIndex) else { return }
        activeScreenIndex = screenIndex
        session?.model.activateScreen(screenIndex)
        let panel = panels[screenIndex]
        panel.makeKeyAndOrderFront(nil)
        if let canvas = panel.contentView as? CaptureCanvasView {
            panel.makeFirstResponder(canvas)
            if let toolbar, toolbar.superview !== canvas {
                toolbar.removeFromSuperview()
                canvas.addSubview(toolbar)
            }
        }
        refreshAll()
        updateToolbar()
    }

    func canvasDidBeginInteractiveDrag(_ canvas: CaptureCanvasView) {
        toolbar?.isHidden = true
    }

    func canvasDidEndInteractiveDrag(_ canvas: CaptureCanvasView) {
        updateToolbar()
    }
}

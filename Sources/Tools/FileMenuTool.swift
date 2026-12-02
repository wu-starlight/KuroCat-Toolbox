import AppKit
import Carbon

// Portions adapted from SuperMenu (https://github.com/wu-starlight/SuperMenu)
// Copyright (c) 2026 wu-starlight, MIT License. See THIRD_PARTY_NOTICES.md.

final class FolderMenu: NSMenu {
    let folderURL: URL
    let depth: Int
    var hasPopulated = false

    init(folderURL: URL, depth: Int = 0) {
        self.folderURL = folderURL
        self.depth = depth
        super.init(title: folderURL.lastPathComponent)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private enum ToolIconLoader {
    static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()
    static let queue = DispatchQueue(label: "KuroCat.Tools.IconLoader", qos: .userInitiated)
    static let asyncThreshold = 80

    static func icon(for url: URL, side: CGFloat) -> NSImage {
        let key = "\(url.path)|\(Int(side))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: side, height: side)
        cache.setObject(image, forKey: key)
        return image
    }
}

enum TerminalLauncher {
    static func settings(defaults: UserDefaults = .standard) -> TerminalSettings {
        let raw = defaults.object(forKey: "KuroCat.TerminalApp") as? Int ?? 0
        let app = TerminalApp(rawValue: raw) ?? .terminal
        let customPath = defaults.string(forKey: "KuroCat.CustomTerminalPath")
        return TerminalSettings(app: app, customPath: customPath)
    }

    static func open(
        directory: URL,
        defaults: UserDefaults = .standard,
        completion: ((Error?) -> Void)? = nil
    ) {
        let settings = settings(defaults: defaults)
        guard let appURL = TerminalResolution.applicationURL(
            for: settings,
            fileExists: { FileManager.default.fileExists(atPath: $0) },
            bundleURL: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        ) else {
            completion?(NSError(
                domain: "KuroCat.Tools",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Terminal unavailable"]
            ))
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [directory],
            withApplicationAt: appURL,
            configuration: configuration
        ) { _, error in
            completion?(error)
        }
    }
}

enum ToolMenuPresenter {
    static private(set) var isTracking = false
    static let didBegin = Notification.Name("KuroCat.ToolMenuDidBegin")
    static let didClose = Notification.Name("KuroCat.ToolMenuDidClose")

    static func present(_ menu: NSMenu, from anchor: ToolAnchor) {
        guard let point = screenPoint(for: anchor, menu: menu) else { return }
        let previous = NSWorkspace.shared.frontmostApplication

        NSApp.activate(ignoringOtherApps: true)
        ToolOverlayCoordinator.shared.beginPresentation()
        isTracking = true
        NotificationCenter.default.post(name: didBegin, object: nil)
        menu.popUp(positioning: nil, at: point, in: nil)
        isTracking = false
        ToolOverlayCoordinator.shared.endPresentation()
        NotificationCenter.default.post(name: didClose, object: nil)

        restoreFrontmost(previous)
    }

    private static func screenPoint(for anchor: ToolAnchor, menu: NSMenu) -> CGPoint? {
        switch anchor {
        case .screen(let point):
            return point
        case .view(let view):
            guard let window = view.window else { return nil }
            let rectInWindow = view.convert(view.bounds, to: nil)
            let rectOnScreen = window.convertToScreen(rectInWindow)
            // Open to the right of the rail button, vertically centered on it.
            // AppKit aligns the menu's top edge 5pt above the anchor point, so
            // compensate to center the visible window rather than its anchor.
            let menuTopInset: CGFloat = 5
            let top = rectOnScreen.midY + menu.size.height / 2 - menuTopInset
            return CGPoint(x: rectOnScreen.maxX + 6, y: top)
        }
    }

    private static func restoreFrontmost(_ app: NSRunningApplication?) {
        guard let app, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        if #available(macOS 14.0, *) {
            app.activate()
        } else {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }
}

final class FileMenuTool: NSObject, KuroTool, KuroToolType, NSMenuDelegate {
    static let typeID = "fileMenu"
    static let maximumDepth = 20

    static func canDescend(depth: Int) -> Bool {
        depth < maximumDepth
    }

    let id: String
    let title: String
    let iconKey: String
    let order: Int
    let isEnabled: Bool
    let options: FileMenuOptions
    var onToast: ((String) -> Void)?

    private struct ItemPayload {
        let url: URL
        let isFolder: Bool
    }

    private var suppressedSubmenus: [(item: NSMenuItem, submenu: NSMenu)] = []
    private weak var rootMenu: FolderMenu?

    init(config: ToolConfig) throws {
        let base = try FileMenuOptions.parse(config)
        let preferences = ToolPreferences.shared
        options = FileMenuOptions(
            root: base.root,
            showHidden: preferences.showHidden(for: config.id, fallback: base.showHidden),
            sort: preferences.sort(for: config.id, fallback: base.sort),
            maxItems: base.maxItems
        )
        id = config.id
        title = config.title
        iconKey = config.iconKey
        order = config.order
        isEnabled = config.enabled
        super.init()
    }

    var settingsFolderURL: URL? { options.root }
    var openFolderMenuTitle: String {
        L("打开配置文件夹", "Open Config Folder", "Открыть папку настроек")
    }
    var isOverlayOpen: Bool { ToolMenuPresenter.isTracking }

    static func make(config: ToolConfig) throws -> any KuroTool {
        try FileMenuTool(config: config)
    }

    func activate(from anchor: ToolAnchor) {
        let menu = FolderMenu(folderURL: options.root, depth: 0)
        menu.delegate = self
        rootMenu = menu
        populate(menu: menu, directory: options.root, isRoot: true, depth: 0)
        menu.hasPopulated = true
        ToolMenuPresenter.present(menu, from: anchor)
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let folderMenu = menu as? FolderMenu,
              !folderMenu.hasPopulated else { return }
        let isRoot = folderMenu === rootMenu
        populate(
            menu: folderMenu,
            directory: folderMenu.folderURL,
            isRoot: isRoot,
            depth: folderMenu.depth
        )
        folderMenu.hasPopulated = true
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        restoreSuppressedSubmenus()

        guard let item,
              let payload = item.representedObject as? ItemPayload,
              payload.isFolder,
              let submenu = item.submenu else {
            return
        }

        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let carbon = Self.carbonModifiers(from: flags)
        guard FileMenuModifiers.action(for: carbon) != .open else { return }

        suppressedSubmenus.append((item, submenu))
        item.submenu = nil
    }

    func menuDidClose(_ menu: NSMenu) {
        restoreSuppressedSubmenus()
        (menu as? FolderMenu)?.hasPopulated = false
    }

    private func restoreSuppressedSubmenus() {
        for entry in suppressedSubmenus {
            entry.item.submenu = entry.submenu
        }
        suppressedSubmenus.removeAll()
    }

    // MARK: Menu building

    private func populate(menu: NSMenu, directory: URL, isRoot: Bool, depth: Int) {
        menu.removeAllItems()

        let listing = ToolFileList.listing(
            in: directory,
            showHidden: options.showHidden,
            maxItems: options.maxItems,
            sortMode: options.sort
        )

        if listing.unreadable {
            menu.addItem(disabledItem(L("无法读取", "Cannot Read", "Нет доступа")))
            let settings = NSMenuItem(
                title: L("打开系统设置…", "Open System Settings…", "Открыть настройки системы…"),
                action: #selector(openPrivacySettings),
                keyEquivalent: ""
            )
            settings.target = self
            menu.addItem(settings)
            return
        }

        guard !listing.entries.isEmpty else {
            menu.addItem(disabledItem(L("（空文件夹）", "(Empty Folder)", "(Папка пуста)")))
            return
        }

        let entries = listing.entries
        let useAsyncIcons = entries.count > ToolIconLoader.asyncThreshold
        let side = ToolPreferences.shared.iconSize
        var pendingIcons: [(item: NSMenuItem, url: URL)] = []

        for entry in entries {
            let itemTitle: String
            if entry.kind == .broken {
                itemTitle = entry.title + L("（失效）", " (Invalid)", " (недоступно)")
            } else {
                itemTitle = entry.title
            }

            let item = NSMenuItem(
                title: itemTitle,
                action: entry.kind == .broken ? nil : #selector(itemClicked(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.isEnabled = entry.kind != .broken
            item.representedObject = ItemPayload(
                url: entry.resolvedURL,
                isFolder: entry.kind == .folder
            )

            if useAsyncIcons {
                pendingIcons.append((item, entry.resolvedURL))
            } else {
                Self.applyImage(ToolIconLoader.icon(for: entry.resolvedURL, side: side), to: item)
            }

            if entry.kind == .folder, Self.canDescend(depth: depth) {
                let submenu = FolderMenu(folderURL: entry.resolvedURL, depth: depth + 1)
                submenu.delegate = self
                item.submenu = submenu
            }

            menu.addItem(item)
        }

        if listing.overflow > 0 {
            menu.addItem(disabledItem(L(
                "还有 \(listing.overflow) 项…",
                "\(listing.overflow) more…",
                "Ещё \(listing.overflow)…"
            )))
        }

        if !pendingIcons.isEmpty {
            loadIconsAsync(pendingIcons, side: side)
        }
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func loadIconsAsync(_ requests: [(item: NSMenuItem, url: URL)], side: CGFloat) {
        ToolIconLoader.queue.async {
            let loaded = requests.map { request in
                (request.item, ToolIconLoader.icon(for: request.url, side: side))
            }
            DispatchQueue.main.async {
                for (item, image) in loaded {
                    Self.applyImage(image, to: item)
                }
            }
        }
    }

    private static let setPreferredImageVisibilitySelector = NSSelectorFromString("setPreferredImageVisibility:")

    private static func applyImage(_ image: NSImage, to item: NSMenuItem) {
        item.image = image
        // macOS 27+ hides menu item images unless preferredImageVisibility = .visible (1).
        // Use runtime dispatch so builds on older Xcode SDKs (e.g. GitHub Actions macos-latest) still compile.
        if item.responds(to: setPreferredImageVisibilitySelector) {
            item.setValue(1, forKey: "preferredImageVisibility")
        }
    }

    // MARK: Actions

    @objc private func openRootFolder() {
        NSWorkspace.shared.open(options.root)
    }

    @objc private func openPrivacySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func itemClicked(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? ItemPayload else { return }

        let flags = NSApp.currentEvent?.modifierFlags
            .intersection(.deviceIndependentFlagsMask) ?? []
        let preferences = ToolPreferences.shared
        let action = FileMenuModifiers.action(
            for: Self.carbonModifiers(from: flags),
            copyPathModifiers: preferences.copyPathModifiers,
            terminalModifiers: preferences.terminalModifiers
        )

        switch action {
        case .copyPath:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(payload.url.path, forType: .string)
            onToast?(L("已复制路径", "Path Copied", "Путь скопирован"))
        case .terminal:
            let directory = payload.isFolder
                ? payload.url
                : payload.url.deletingLastPathComponent()
            TerminalLauncher.open(directory: directory) { [weak self] error in
                guard error != nil else { return }
                DispatchQueue.main.async {
                    self?.onToast?(L("终端不可用", "No Terminal Available", "Терминал недоступен"))
                }
            }
        case .open:
            NSWorkspace.shared.open(payload.url)
        }
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }
}

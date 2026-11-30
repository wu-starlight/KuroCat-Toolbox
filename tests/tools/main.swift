import Foundation
import AppKit
import Carbon

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition {
        print("FAIL: \(message)")
        failures += 1
    }
}

func makeTempDir(_ name: String) -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("kurocat-tools-\(name)-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func jsonData(_ text: String) -> Data { Data(text.utf8) }

func parse(_ text: String, filename: String = "work.json", base: URL) throws -> ToolConfig {
    try ToolConfigLoader.parse(
        data: jsonData(text),
        filename: filename,
        sourceURL: base.appendingPathComponent(filename)
    )
}

func expectInvalid(_ text: String, filename: String = "x.json", base: URL, contains: String? = nil, _ label: String) {
    do {
        _ = try parse(text, filename: filename, base: base)
        check(false, "\(label): expected ToolConfigError.invalid")
    } catch let error as ToolConfigError {
        guard case .invalid(let message) = error else {
            check(false, "\(label): expected .invalid, got \(error)")
            return
        }
        if let contains {
            check(message.contains(contains), "\(label): message should contain '\(contains)', got '\(message)'")
        }
    } catch {
        check(false, "\(label): expected ToolConfigError, got \(error)")
    }
}

let base = makeTempDir("config")

// Minimal config, id derived from filename.
do {
    let config = try parse("""
    {"schemaVersion":1,"type":"fileMenu","title":"工作","icon":"folder","order":10,"config":{"root":"~/Work"}}
    """, filename: "work.json", base: base)
    check(config.id == "work", "derived id from filename")
    check(config.type == "fileMenu", "type parsed")
    check(config.title == "工作", "title parsed")
    check(config.iconKey == "folder", "icon parsed")
    check(config.order == 10, "order parsed")
    check(config.enabled, "enabled defaults to true")
    check(config.options["root"] as? String == "~/Work", "config options preserved")
} catch {
    check(false, "minimal config should parse: \(error)")
}

// Derived id keeps Chinese characters and spaces.
do {
    let config = try parse("""
    {"schemaVersion":1,"type":"fileMenu","config":{"root":"~"}}
    """, filename: "周报 文件.json", base: base)
    check(config.id == "周报 文件", "derived id keeps unicode and spaces")
    check(config.title == "周报 文件", "title defaults to id")
    check(config.iconKey == "grid", "icon defaults to grid")
    check(config.order == 0, "order defaults to 0")
} catch {
    check(false, "unicode filename config should parse: \(error)")
}

// Explicit ids.
do {
    let config = try parse("""
    {"schemaVersion":1,"id":"work-files","type":"fileMenu","config":{"root":"~"}}
    """, filename: "ignored.json", base: base)
    check(config.id == "work-files", "explicit id accepted")
} catch {
    check(false, "explicit ascii id should parse: \(error)")
}
expectInvalid("""
{"schemaVersion":1,"id":"工作","type":"fileMenu","config":{"root":"~"}}
""", base: base, "explicit unicode id rejected")

// Version and required fields.
expectInvalid("""
{"type":"fileMenu","config":{"root":"~"}}
""", base: base, contains: "schemaVersion", "missing schemaVersion rejected")
expectInvalid("""
{"schemaVersion":2,"type":"fileMenu","config":{"root":"~"}}
""", base: base, contains: "更新 KuroCat", "future schemaVersion rejected with update hint")
expectInvalid("""
{"schemaVersion":0,"type":"fileMenu","config":{"root":"~"}}
""", base: base, "schemaVersion 0 rejected")
expectInvalid("""
{"schemaVersion":1,"config":{"root":"~"}}
""", base: base, "missing type rejected")
expectInvalid("""
{"schemaVersion":1,"type":"fileMenu","title":"\(String(repeating: "a", count: 41))","config":{"root":"~"}}
""", base: base, "title over 40 characters rejected")

// Unknown fields are ignored.
do {
    _ = try parse("""
    {"schemaVersion":1,"type":"fileMenu","config":{"root":"~"},"futureField":{"x":1}}
    """, filename: "future.json", base: base)
} catch {
    check(false, "unknown top-level fields should be ignored: \(error)")
}

// Icon key mapping.
check(ToolIconKey.sfSymbol(for: "grid") == "square.grid.2x2", "grid icon mapping")
check(ToolIconKey.sfSymbol(for: "folder") == "folder", "folder icon mapping")
check(ToolIconKey.sfSymbol(for: "unknown-key") == "square.grid.2x2", "unknown icon falls back to grid")
check(ToolIconKey.known.contains("folder"), "known icon list contains folder")
check(ToolIconKey.known.contains("supermenu"), "known icon list contains supermenu")
check(ToolConfigLoader.quickAccessDirectory().lastPathComponent == "QuickAccess", "quick access folder name")

// Loader: duplicate ids, sorted order, file cap, size cap.
do {
    let dir = makeTempDir("load-dup")
    let duplicate = """
    {"schemaVersion":1,"id":"dup","type":"fileMenu","config":{"root":"~"}}
    """
    try duplicate.write(to: dir.appendingPathComponent("a.json"), atomically: true, encoding: .utf8)
    try duplicate.write(to: dir.appendingPathComponent("b.json"), atomically: true, encoding: .utf8)
    let result = ToolConfigLoader.load(directory: dir)
    check(result.configs.count == 1, "duplicate id keeps first config")
    check(result.issues.count == 1, "duplicate id records one issue")
} catch {
    check(false, "duplicate id setup failed: \(error)")
}

do {
    let dir = makeTempDir("load-sort")
    let template = { (id: String) in """
    {"schemaVersion":1,"id":"\(id)","type":"fileMenu","config":{"root":"~"}}
    """ }
    try template("b").write(to: dir.appendingPathComponent("b.json"), atomically: true, encoding: .utf8)
    try template("a").write(to: dir.appendingPathComponent("a.json"), atomically: true, encoding: .utf8)
    let result = ToolConfigLoader.load(directory: dir)
    check(result.configs.map(\.id) == ["a", "b"], "configs loaded in filename order")
} catch {
    check(false, "sort setup failed: \(error)")
}

do {
    let dir = makeTempDir("load-cap")
    for index in 0..<33 {
        let text = """
        {"schemaVersion":1,"id":"f\(index)","type":"fileMenu","config":{"root":"~"}}
        """
        try text.write(
            to: dir.appendingPathComponent(String(format: "f%02d.json", index)),
            atomically: true,
            encoding: .utf8
        )
    }
    let result = ToolConfigLoader.load(directory: dir)
    check(result.configs.count == 32, "file cap keeps 32 configs")
    check(result.issues.count == 1, "file cap records one issue")
} catch {
    check(false, "file cap setup failed: \(error)")
}

do {
    let dir = makeTempDir("load-size")
    let padding = String(repeating: "x", count: ToolConfigLoader.maximumFileBytes)
    let text = """
    {"schemaVersion":1,"type":"fileMenu","padding":"\(padding)","config":{"root":"~"}}
    """
    try text.write(to: dir.appendingPathComponent("big.json"), atomically: true, encoding: .utf8)
    let result = ToolConfigLoader.load(directory: dir)
    check(result.configs.isEmpty, "oversize config is skipped")
    check(result.issues.count == 1, "oversize config records one issue")
} catch {
    check(false, "size cap setup failed: \(error)")
}

// MARK: - Task 2: registry, options, file list, terminal

final class FakeTool: KuroTool {
    let id: String
    let title: String
    let iconKey = "grid"
    let order: Int
    let isEnabled: Bool

    init(config: ToolConfig) {
        id = config.id
        title = config.title
        order = config.order
        isEnabled = config.enabled
    }

    func activate(from anchor: ToolAnchor) {}
}

enum FakeToolType: KuroToolType {
    static let typeID = "fake"
    static func make(config: ToolConfig) throws -> any KuroTool { FakeTool(config: config) }
}

// Registry: known types only, ordering, disabled filtering.
do {
    let dir = makeTempDir("registry")
    let configs = [
        ("01.json", #"{"schemaVersion":1,"id":"beta","type":"fake","title":"Beta","order":2,"config":{"root":"~"}}"#),
        ("02.json", #"{"schemaVersion":1,"id":"alpha","type":"fake","title":"Alpha","order":1,"enabled":false,"config":{"root":"~"}}"#),
        ("03.json", #"{"schemaVersion":1,"id":"unknown","type":"mystery","order":0,"config":{}}"#),
        ("04.json", #"{"schemaVersion":1,"id":"gamma","type":"fake","title":"Gamma","order":1,"config":{"root":"~"}}"#)
    ]
    for (name, text) in configs {
        try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    let registry = ToolRegistry(directory: dir)
    registry.register(FakeToolType.self)
    registry.reload()
    check(registry.tools.map(\.id) == ["alpha", "gamma", "beta"], "registry sorts by order then title")
    check(registry.activeTools.map(\.id) == ["gamma", "beta"], "activeTools excludes disabled")
    check(registry.issues.count == 1, "unknown type records one issue")
    check(registry.revision == 1, "registry revision increments")
} catch {
    check(false, "registry setup failed: \(error)")
}

// FileMenuOptions parse and clamping.
let optionsBase = makeTempDir("options")
do {
    let config = try parse(#"{"schemaVersion":1,"type":"fileMenu","config":{"root":"~"}}"#, filename: "o.json", base: optionsBase)
    let options = try FileMenuOptions.parse(config)
    check(options.root.path == FileManager.default.homeDirectoryForCurrentUser.path, "root expands tilde")
    check(options.showHidden == false, "showHidden defaults false")
    check(options.sort == .foldersFirst, "sort defaults foldersFirst")
    check(options.maxItems == 200, "maxItems defaults 200")
} catch {
    check(false, "options defaults failed: \(error)")
}
do {
    let config = try parse(#"{"schemaVersion":1,"type":"fileMenu","config":{"root":"~","showHidden":true,"sort":"name","maxItems":5}}"#, filename: "o2.json", base: optionsBase)
    let options = try FileMenuOptions.parse(config)
    check(options.showHidden, "showHidden parsed")
    check(options.sort == .name, "sort parsed")
    check(options.maxItems == 20, "maxItems clamps up to 20")
} catch {
    check(false, "options values failed: \(error)")
}
do {
    let config = try parse(#"{"schemaVersion":1,"type":"fileMenu","config":{"root":"~","maxItems":900}}"#, filename: "o3.json", base: optionsBase)
    check(try FileMenuOptions.parse(config).maxItems == 500, "maxItems clamps down to 500")
} catch {
    check(false, "maxItems max clamp failed: \(error)")
}
func expectOptionsInvalid(_ json: String, _ label: String) {
    do {
        let config = try parse(json, filename: "bad.json", base: optionsBase)
        _ = try FileMenuOptions.parse(config)
        check(false, "\(label): expected invalid root")
    } catch {
        // expected
    }
}
expectOptionsInvalid(#"{"schemaVersion":1,"type":"fileMenu","config":{}}"#, "missing root")
let plainFile = optionsBase.appendingPathComponent("plain.txt")
try? "x".write(to: plainFile, atomically: true, encoding: .utf8)
expectOptionsInvalid(
    #"{"schemaVersion":1,"type":"fileMenu","config":{"root":"\#(plainFile.path)"}}"#,
    "root points at a file"
)
expectOptionsInvalid(
    #"{"schemaVersion":1,"type":"fileMenu","config":{"root":"\#(optionsBase.path)/missing"}}"#,
    "root does not exist"
)

// File listing helpers.
do {
    let dir = makeTempDir("listing")
    try "note".write(to: dir.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
    try "hidden".write(to: dir.appendingPathComponent(".hidden"), atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("folder"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("Fake.app"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
        atPath: dir.appendingPathComponent("linkdir").path,
        withDestinationPath: "folder"
    )
    try FileManager.default.createSymbolicLink(
        atPath: dir.appendingPathComponent("brokenlink").path,
        withDestinationPath: "does-not-exist"
    )

    let listing = ToolFileList.listing(in: dir, showHidden: false, maxItems: 10)
    check(listing.unreadable == false, "listing readable")
    check(listing.entries.contains(where: { $0.url.lastPathComponent == ".hidden" }) == false, "hidden file skipped")
    check(listing.entries.first(where: { $0.url.lastPathComponent == "Fake.app" })?.kind == .file, ".app bundle is a leaf file")
    check(listing.entries.first(where: { $0.url.lastPathComponent == "folder" })?.kind == .folder, "directory is folder")
    check(listing.entries.first(where: { $0.url.lastPathComponent == "linkdir" })?.kind == .folder, "symlinked directory is folder")
    check(listing.entries.first(where: { $0.url.lastPathComponent == "brokenlink" })?.kind == .broken, "broken symlink is broken")

    let capped = ToolFileList.listing(in: dir, showHidden: false, maxItems: 2)
    check(capped.entries.count == 2, "listing truncates to maxItems")
    check(capped.overflow > 0, "listing reports overflow")

    let sortedEntries = ToolFileList.listing(in: dir, showHidden: false, maxItems: 10).entries
    check(ToolFileList.sorted(sortedEntries, mode: .foldersFirst).first?.kind == .folder, "foldersFirst starts with folder")
    check(ToolFileList.sorted(sortedEntries, mode: .foldersLast).last?.kind == .folder, "foldersLast ends with folder")
    let names = ToolFileList.sorted(sortedEntries, mode: .name).map(\.title)
    check(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "name sort is ascending")

    let unreadableDir = makeTempDir("unreadable")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadableDir.path)
    let unreadable = ToolFileList.listing(in: unreadableDir, showHidden: false, maxItems: 10)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unreadableDir.path)
    check(unreadable.unreadable, "unreadable directory reports unreadable")
} catch {
    check(false, "file listing setup failed: \(error)")
}

// Modifier mapping.
check(FileMenuModifiers.action(for: UInt32(cmdKey)) == .copyPath, "command maps to copy path")
check(FileMenuModifiers.action(for: UInt32(optionKey)) == .terminal, "option maps to terminal")
check(FileMenuModifiers.action(for: 0) == .open, "no modifier maps to open")
check(FileMenuModifiers.action(for: UInt32(cmdKey | optionKey)) == .open, "combined modifier maps to open")

// Terminal resolution.
let fakeCustom = "/Applications/FakeTerminal.app"
do {
    let empty = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .custom, customPath: ""),
        fileExists: { _ in true },
        bundleURL: { _ in nil }
    )
    check(empty == nil, "empty custom terminal path is nil")

    let custom = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .custom, customPath: fakeCustom),
        fileExists: { $0 == fakeCustom },
        bundleURL: { _ in nil }
    )
    check(custom?.path == fakeCustom, "custom terminal resolves when it exists")

    let missingCustom = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .custom, customPath: fakeCustom),
        fileExists: { _ in false },
        bundleURL: { _ in nil }
    )
    check(missingCustom == nil, "missing custom terminal is nil")

    let missingITerm = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .iTerm, customPath: nil),
        fileExists: { _ in true },
        bundleURL: { _ in nil }
    )
    check(missingITerm == nil, "missing iTerm is nil")

    let iTerm = URL(fileURLWithPath: "/Applications/iTerm.app")
    let resolvedITerm = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .iTerm, customPath: nil),
        fileExists: { _ in true },
        bundleURL: { id in id == "com.googlecode.iterm2" ? iTerm : nil }
    )
    check(resolvedITerm == iTerm, "iTerm bundle resolves")

    let terminal = TerminalResolution.applicationURL(
        for: TerminalSettings(app: .terminal, customPath: nil),
        fileExists: { _ in false },
        bundleURL: { _ in nil }
    )
    check(terminal?.path == "/System/Applications/Utilities/Terminal.app", "system terminal path")
}

// MARK: - Task 3: FileMenuTool

// CatPhysics.swift is not compiled into this harness, so provide its localizer.
var testLanguage = 0
func L(_ zh: String, _ en: String, _ ru: String) -> String {
    switch testLanguage {
    case 1: return en
    case 2: return ru
    default: return zh
    }
}

do {
    let config = try parse("""
    {"schemaVersion":1,"type":"fileMenu","title":"工作","icon":"folder","order":7,"config":{"root":"~"}}
    """, filename: "file-menu.json", base: optionsBase)
    let tool = try FileMenuTool.make(config: config)
    check(tool.id == "file-menu", "FileMenuTool keeps id")
    check(tool.title == "工作", "FileMenuTool keeps title")
    check(tool.iconKey == "folder", "FileMenuTool keeps icon")
    check(tool.order == 7, "FileMenuTool keeps order")
    check(tool.isEnabled, "FileMenuTool keeps enabled")
    check(tool is FileMenuTool, "FileMenuTool.make returns FileMenuTool")
} catch {
    check(false, "FileMenuTool valid config failed: \(error)")
}

do {
    let config = try parse("""
    {"schemaVersion":1,"type":"fileMenu","config":{"root":"/definitely/missing/kurocat"}}
    """, filename: "bad-file-menu.json", base: optionsBase)
    do {
        _ = try FileMenuTool.make(config: config)
        check(false, "FileMenuTool missing root should throw")
    } catch {
        // expected
    }
} catch {
    check(false, "FileMenuTool invalid config setup failed: \(error)")
}

// MARK: - Task 4: hotkeys

check(
    KeyComboValidator.validate(keyCode: 46, modifiers: UInt32(cmdKey)) == .needsTwoModifiers,
    "single command modifier rejected"
)
check(
    KeyComboValidator.validate(keyCode: 46, modifiers: UInt32(shiftKey)) == .needsTwoModifiers,
    "shift-only combo rejected"
)
check(
    KeyComboValidator.validate(keyCode: 35, modifiers: UInt32(cmdKey | shiftKey)) == nil,
    "command+shift combo accepted"
)
check(
    KeyComboValidator.validate(keyCode: 46, modifiers: UInt32(controlKey | optionKey)) == nil,
    "control+option combo accepted"
)
check(
    KeyComboValidator.validate(keyCode: 12, modifiers: UInt32(cmdKey | shiftKey)) == .reserved,
    "command+shift+Q reserved"
)
check(
    KeyComboValidator.validate(keyCode: 12, modifiers: UInt32(controlKey | cmdKey)) == .reserved,
    "control+command+Q reserved"
)
check(
    KeyComboValidator.validate(keyCode: 53, modifiers: UInt32(cmdKey | optionKey)) == .reserved,
    "command+option+escape reserved"
)
check(
    KeyComboValidator.validate(keyCode: 20, modifiers: UInt32(cmdKey | shiftKey)) == .reserved,
    "command+shift+3 reserved"
)
check(
    KeyComboValidator.validate(keyCode: 49, modifiers: UInt32(controlKey | cmdKey)) == .reserved,
    "control+command+space reserved"
)
check(
    KeyComboValidator.display(keyCode: 46, modifiers: UInt32(controlKey | optionKey)) == "⌃⌥M",
    "default shortcut display"
)
check(
    KeyComboValidator.display(keyCode: 35, modifiers: UInt32(cmdKey | shiftKey)) == "⇧⌘P",
    "shortcut display order is control-option-shift-command"
)
check(
    KeyComboValidator.defaultCombo
        == KeyCombo(keyCode: 46, carbonModifiers: UInt32(controlKey | optionKey)),
    "default combo is control-option-M"
)

func freshDefaults(_ name: String) -> (UserDefaults, String) {
    let suite = "KuroCatToolsTests.\(name).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

let (storeDefaults, storeSuite) = freshDefaults("store")
defer { storeDefaults.removePersistentDomain(forName: storeSuite) }
let store = HotKeyStore(defaults: storeDefaults)

let combo = KeyCombo(keyCode: 0, carbonModifiers: UInt32(cmdKey | shiftKey))
store.setBinding(HotKeyBinding(keyCode: combo.keyCode, modifiers: combo.carbonModifiers, savedAt: 1), for: "alpha")
check(store.binding(for: "alpha")?.keyCode == 0, "binding persisted and read back")
check(store.owningID(of: combo, among: ["alpha", "beta"]) == "alpha", "owning id finds binding")
check(store.owningID(of: combo, among: ["beta"]) == nil, "orphan binding does not own combo")

store.setBinding(nil, for: "alpha")
check(store.binding(for: "alpha") == nil, "binding cleared")
check(store.hasSeededDefault, "clearing a binding marks default as seeded")

let (seedDefaults, seedSuite) = freshDefaults("seed")
defer { seedDefaults.removePersistentDomain(forName: seedSuite) }
let seedStore = HotKeyStore(defaults: seedDefaults)

seedStore.seedDefaultIfNeeded(firstFileMenuID: "first")
check(seedStore.binding(for: "first")?.keyCode == 46, "default binding seeded for first file menu")
check(seedStore.hasSeededDefault, "seeding marks default as seeded")

seedStore.seedDefaultIfNeeded(firstFileMenuID: "second")
check(seedStore.binding(for: "second") == nil, "default is not seeded twice")

let (pruneDefaults, pruneSuite) = freshDefaults("prune")
defer { pruneDefaults.removePersistentDomain(forName: pruneSuite) }
let pruneStore = HotKeyStore(defaults: pruneDefaults)
for index in 0..<130 {
    pruneStore.setBinding(
        HotKeyBinding(keyCode: UInt32(index), modifiers: UInt32(cmdKey | shiftKey), savedAt: Double(index)),
        for: "t\(index)"
    )
}
check(pruneStore.allBindings().count == 128, "binding store prunes to 128 entries")
check(pruneStore.binding(for: "t0") == nil, "oldest binding pruned")
check(pruneStore.binding(for: "t129") != nil, "newest binding kept")

let manager = HotKeyManager()
let issues = manager.apply([
    "bad": KeyCombo(keyCode: 46, carbonModifiers: UInt32(cmdKey))
])
check(issues["bad"] == .invalid(.needsTwoModifiers), "invalid combo reported by manager")
check(manager.lastIssues["bad"] == .invalid(.needsTwoModifiers), "manager remembers last issues")
manager.unregisterAll()

// MARK: - Task 5: rail layout and hover state machine

let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
let catOnLeft = CGRect(x: 100, y: 300, width: 360, height: 384)
let railRight = ToolRailLayout.frame(toolCount: 2, catWindowFrame: catOnLeft, visibleFrame: visibleFrame)
check(railRight.minX == catOnLeft.maxX + ToolRailLayout.gap, "rail sits at the cat's right edge")
check(railRight.width == 54, "rail width is 54")
check(railRight.height == 104, "rail height for two buttons is 104")

let catOnRight = CGRect(x: 1100, y: 300, width: 340, height: 384)
let railLeft = ToolRailLayout.frame(toolCount: 2, catWindowFrame: catOnRight, visibleFrame: visibleFrame)
check(railLeft.maxX == catOnRight.minX - ToolRailLayout.gap, "rail flips to the cat's left edge near the screen edge")
check(railLeft.minX >= visibleFrame.minX, "rail stays inside visible frame")

let catNearBottom = CGRect(x: 100, y: 0, width: 360, height: 100)
let bottomRail = ToolRailLayout.frame(toolCount: 8, catWindowFrame: catNearBottom, visibleFrame: visibleFrame)
check(bottomRail.minY >= visibleFrame.minY, "rail clamps at the bottom")

let catNearTop = CGRect(x: 100, y: 840, width: 360, height: 100)
let topRail = ToolRailLayout.frame(toolCount: 8, catWindowFrame: catNearTop, visibleFrame: visibleFrame)
check(topRail.maxY <= visibleFrame.maxY, "rail clamps at the top")

check(ToolRailLayout.frame(toolCount: 0, catWindowFrame: catOnLeft, visibleFrame: visibleFrame) == .zero, "empty rail has zero frame")

var state = ToolRailStateMachine()
check(state.update(pointerInside: true, pointerOnRail: false, now: 0) == false, "rail hidden before dwell")
check(state.update(pointerInside: true, pointerOnRail: false, now: 0.19) == false, "rail still hidden at 190ms")
check(state.update(pointerInside: true, pointerOnRail: false, now: 0.20) == true, "rail shows at 200ms")
check(state.update(pointerInside: false, pointerOnRail: false, now: 0.30) == true, "rail stays visible just after leaving")
check(state.update(pointerInside: false, pointerOnRail: false, now: 0.69) == true, "rail stays visible at 390ms")
check(state.update(pointerInside: false, pointerOnRail: false, now: 0.70) == false, "rail hides at 400ms")

var railState = ToolRailStateMachine()
_ = railState.update(pointerInside: true, pointerOnRail: false, now: 0)
_ = railState.update(pointerInside: true, pointerOnRail: false, now: 0.20)
check(railState.update(pointerInside: false, pointerOnRail: true, now: 1.0), "pointer on rail keeps it visible")
check(railState.update(pointerInside: false, pointerOnRail: false, now: 1.01), "rail remains after stepping off the rail")
check(railState.update(pointerInside: false, pointerOnRail: false, now: 1.41) == false, "rail hides 400ms after leaving the rail")

// MARK: - Final review regressions

// Localized config errors (English) must not be hardcoded Chinese.
do {
    testLanguage = 1
    defer { testLanguage = 0 }
    do {
        _ = try parse(#"{"schemaVersion":2,"type":"fileMenu","config":{"root":"~"}}"#, filename: "en.json", base: base)
        check(false, "English schemaVersion error expected")
    } catch let ToolConfigError.invalid(message) {
        check(message.lowercased().contains("update"), "schemaVersion error is localized in English")
    } catch {
        check(false, "unexpected English localization error: \(error)")
    }
}

// A bad fileMenu root keeps its specific reason in registry issues.
do {
    let dir = makeTempDir("registry-root-error")
    let text = #"{"schemaVersion":1,"type":"fileMenu","config":{"root":"/definitely/missing/kurocat-root"}}"#
    try text.write(to: dir.appendingPathComponent("broken-root.json"), atomically: true, encoding: .utf8)
    let registry = ToolRegistry(directory: dir)
    registry.register(FileMenuTool.self)
    registry.reload()
    check(registry.issues.count == 1, "bad root records one registry issue")
    check(
        registry.issues.first?.message.contains("不是存在的目录") == true,
        "registry issue keeps the specific root reason, got: \(registry.issues.first?.message ?? "nil")"
    )
} catch {
    check(false, "registry root error setup failed: \(error)")
}

// Sorting must happen before maxItems truncation.
do {
    let dir = makeTempDir("sorted-cap")
    for index in 0..<5 {
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent("folder\(index)"),
            withIntermediateDirectories: true
        )
    }
    for index in 0..<5 {
        try "x".write(
            to: dir.appendingPathComponent("file\(index).txt"),
            atomically: true,
            encoding: .utf8
        )
    }
    let listing = ToolFileList.listing(
        in: dir,
        showHidden: false,
        maxItems: 2,
        sortMode: .foldersFirst
    )
    check(listing.entries.count == 2, "sorted listing truncates to maxItems")
    check(listing.entries.allSatisfy { $0.kind == .folder }, "foldersFirst keeps folders before truncation")
    check(listing.overflow == 8, "sorted listing reports the full overflow")
} catch {
    check(false, "sorted truncation setup failed: \(error)")
}

// Folder menu depth guard.
check(FileMenuTool.canDescend(depth: 19), "folder menu may descend below max depth")
check(FileMenuTool.canDescend(depth: 20) == false, "folder menu stops at depth 20")

// MARK: - SuperMenu settings additions

let (prefDefaults, prefSuite) = freshDefaults("prefs")
defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
let prefs = ToolPreferences(defaults: prefDefaults)

check(prefs.isHidden("alpha") == false, "tool visible by default")
prefs.setHidden(true, for: "alpha")
check(prefs.isHidden("alpha"), "tool can be hidden")
prefs.setHidden(false, for: "alpha")
check(prefs.isHidden("alpha") == false, "tool can be shown again")

check(prefs.showHidden(for: "alpha", fallback: false) == false, "showHidden falls back")
prefs.setShowHidden(true, for: "alpha")
check(prefs.showHidden(for: "alpha", fallback: false), "showHidden override persists")

check(prefs.sort(for: "alpha", fallback: .foldersFirst) == .foldersFirst, "sort falls back")
prefs.setSort(.name, for: "alpha")
check(prefs.sort(for: "alpha", fallback: .foldersFirst) == .name, "sort override persists")

check(prefs.iconSize == 16, "icon size defaults to 16")
prefs.setIconSize(32)
check(prefs.iconSize == 32, "icon size override persists")

check(prefs.copyPathModifiers == UInt32(cmdKey), "copy path modifier defaults to command")
check(prefs.terminalModifiers == UInt32(optionKey), "terminal modifier defaults to option")
prefs.setCopyPathModifiers(UInt32(cmdKey | shiftKey))
check(prefs.copyPathModifiers == UInt32(cmdKey | shiftKey), "copy path modifier persists")
prefs.setTerminalModifiers(UInt32(optionKey | shiftKey))
check(prefs.terminalModifiers == UInt32(optionKey | shiftKey), "terminal modifier persists")

// MARK: - Screenshot tool (Task 1: gating, config, icon, hotkey, registry)

// Screenshot macOS 14 gating.
check(ScreenshotAvailability.isSupported(majorVersion: 14), "macOS 14 is supported")
check(!ScreenshotAvailability.isSupported(majorVersion: 13), "macOS 13 is not supported")

// ScreenshotOptions parsing & fallbacks.
do {
    let config = try parse("""
    {"schemaVersion":1,"id":"screenshot","type":"screenshot","config":{
      "saveDirectory":"~/Desktop","imageFormat":"jpeg","includeKuroCat":true}}
    """, filename: "screenshot.json", base: base)
    let options = try ScreenshotOptions.parse(config)
    check(options.saveDirectory.path == ("~/Desktop" as NSString).expandingTildeInPath, "saveDirectory expands tilde")
    check(options.imageFormat == .jpeg, "imageFormat parsed")
    check(options.includeKuroCat, "includeKuroCat parsed")
}
do {
    let config = try parse("""
    {"schemaVersion":1,"id":"screenshot","type":"screenshot","config":{
      "saveDirectory":"relative/path","imageFormat":"webp"}}
    """, filename: "screenshot.json", base: base)
    let options = try ScreenshotOptions.parse(config)
    check(options.saveDirectory == ScreenshotOptions.defaultSaveDirectory, "relative saveDirectory falls back to Desktop")
    check(options.imageFormat == .png, "invalid imageFormat falls back to png")
    check(!options.includeKuroCat, "includeKuroCat defaults to false")
}

// One-time seeding, including next to an existing quick-access.json.
do {
    let tools = makeTempDir("screenshot-seed")
    let defaults = UserDefaults(suiteName: "kurocat-screenshot-seed-\(UUID().uuidString)")!
    try Data("{}".utf8).write(to: tools.appendingPathComponent("quick-access.json"))
    ToolConfigLoader.ensureDefaultScreenshotConfigIfNeeded(toolsDirectory: tools, defaults: defaults, isSupported: true)
    let seeded = tools.appendingPathComponent("screenshot.json")
    check(FileManager.default.fileExists(atPath: seeded.path), "screenshot config is seeded next to quick-access")
    let root = (try JSONSerialization.jsonObject(with: Data(contentsOf: seeded))) as? [String: Any]
    check(root?["type"] as? String == "screenshot", "seeded type is screenshot")
    check(root?["order"] as? Int == 1, "seeded order is 1")
    try? FileManager.default.removeItem(at: seeded)
    ToolConfigLoader.ensureDefaultScreenshotConfigIfNeeded(toolsDirectory: tools, defaults: defaults, isSupported: true)
    check(!FileManager.default.fileExists(atPath: seeded.path), "deleted screenshot config is not re-seeded")

    let legacy = makeTempDir("screenshot-seed-legacy")
    let legacyDefaults = UserDefaults(suiteName: "kurocat-screenshot-legacy-\(UUID().uuidString)")!
    ToolConfigLoader.ensureDefaultScreenshotConfigIfNeeded(toolsDirectory: legacy, defaults: legacyDefaults, isSupported: false)
    check(!FileManager.default.fileExists(atPath: legacy.appendingPathComponent("screenshot.json").path),
          "macOS 13 does not seed screenshot config")
}

check(ToolIconKey.known.contains("screenshot"), "screenshot icon key is known")
check(ToolIconKey.sfSymbol(for: "screenshot") == "scissors", "screenshot maps to scissors")

// Hotkey default + one-time seed.
check(KeyComboValidator.defaultScreenshotCombo.display == "⌃⌥A", "screenshot default is ctrl-opt-A")
do {
    let defaults = UserDefaults(suiteName: "kurocat-screenshot-hotkey-\(UUID().uuidString)")!
    let store = HotKeyStore(defaults: defaults)
    store.seedDefaultScreenshotIfNeeded(firstScreenshotID: "screenshot")
    check(store.binding(for: "screenshot")?.combo == KeyComboValidator.defaultScreenshotCombo, "screenshot hotkey seeded")
    store.setBinding(nil, for: "screenshot")
    store.seedDefaultScreenshotIfNeeded(firstScreenshotID: "screenshot")
    check(store.binding(for: "screenshot") == nil, "cleared screenshot hotkey is not re-seeded")
}

// Screenshot preference overrides (isolated suite so UserDefaults.standard is never mutated).
do {
    let suite = UserDefaults(suiteName: "kurocat-screenshot-prefs-\(UUID().uuidString)")!
    let prefs = ToolPreferences(defaults: suite)
    prefs.setScreenshotImageFormat(.jpeg, for: "screenshot-test")
    prefs.setScreenshotIncludeKuroCat(true, for: "screenshot-test")
    check(prefs.screenshotImageFormat(for: "screenshot-test", fallback: .png) == .jpeg, "screenshot format override")
    check(prefs.screenshotIncludeKuroCat(for: "screenshot-test", fallback: false), "includeKuroCat override")
}

// Unsupported type is silently ignored on macOS < 14 without producing a ToolLoadIssue.
do {
    let dir = makeTempDir("screenshot-ignore")
    try Data("""
    {"schemaVersion":1,"id":"screenshot","type":"screenshot","title":"截图","icon":"screenshot"}
    """.utf8).write(to: dir.appendingPathComponent("screenshot.json"))
    let registry = ToolRegistry(directory: dir)
    registry.ignoreUnsupportedType("screenshot")
    registry.reload()
    check(registry.tools.isEmpty, "ignored screenshot type does not register")
    check(registry.issues.isEmpty, "ignored screenshot type emits no ToolLoadIssue")
}

// MARK: - Task 2: coordinates, magnifier, toolbar layout, pin math

// Quartz (top-left origin) -> AppKit (bottom-left origin).
let mainScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
check(CaptureCoordinates.appKitRect(fromQuartz: CGRect(x: 100, y: 50, width: 200, height: 100), mainScreenFrame: mainScreen)
      == CGRect(x: 100, y: 750, width: 200, height: 100), "quartz rect flips Y")
check(CaptureCoordinates.appKitPoint(fromQuartz: CGPoint(x: 0, y: 0), mainScreenFrame: mainScreen)
      == CGPoint(x: 0, y: 900), "quartz origin is top-left in AppKit")
check(CaptureCoordinates.screenIndex(containing: CGPoint(x: 1500, y: 100), screens: [mainScreen]) == nil,
      "point outside screens has no index")

// Magnifier pixel sampling and color text.
check(MagnifierMath.pixelRect(center: CGPoint(x: 100, y: 100), scale: 2).size
      == CGSize(width: 7.5, height: 7.5), "15 physical px is 7.5 points at 2x")
check(MagnifierMath.hex(red: 43, green: 124, blue: 246) == "#2B7CF6", "hex format")
check(MagnifierMath.rgbText(red: 43, green: 124, blue: 246) == "RGB(43, 124, 246)", "rgb format")
let cursor = CGPoint(x: 1430, y: 10)
let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
let mag = MagnifierMath.panelFrame(cursor: cursor, screen: screen)
check(screen.contains(mag), "magnifier panel never leaves the screen")

// Toolbar placement: below, above, inside fallbacks.
let screenRect = CGRect(x: 0, y: 0, width: 1440, height: 900)
let middle = CGRect(x: 400, y: 400, width: 300, height: 200)
let below = CaptureToolbarLayout.frames(selection: middle, screen: screenRect, secondaryVisible: true)
check(below.placement == .below, "toolbar prefers below selection")
check(below.main.maxY <= middle.minY, "below toolbar does not overlap selection")
check(screenRect.contains(below.main) && screenRect.contains(below.secondary!), "below toolbar fits screen")
let bottom = CGRect(x: 400, y: 4, width: 300, height: 200)
check(CaptureToolbarLayout.frames(selection: bottom, screen: screenRect, secondaryVisible: true).placement == .above,
      "toolbar flips above when no room below")
let full = CGRect(x: 0, y: 0, width: 1440, height: 900)
let inside = CaptureToolbarLayout.frames(selection: full, screen: screenRect, secondaryVisible: true)
check(inside.placement == .inside, "toolbar docks inside a full-screen selection")
check(screenRect.contains(inside.main) && screenRect.contains(inside.secondary!), "inside toolbar fits screen")
let rightEdge = CGRect(x: 1300, y: 400, width: 140, height: 100)
check(screenRect.contains(CaptureToolbarLayout.frames(selection: rightEdge, screen: screenRect, secondaryVisible: true).main),
      "right-aligned toolbar is clamped into screen")

// Pin math.
check(PinWindowMath.clampScale(0.01) == 0.2 && PinWindowMath.clampScale(9) == 5.0, "scale clamps to 0.2...5")
check(PinWindowMath.clampOpacity(0.01) == 0.2 && PinWindowMath.clampOpacity(2) == 1.0, "opacity clamps to 0.2...1")
check(PinWindowMath.scaledSize(base: CGSize(width: 100, height: 50), scale: 1.2)
      == CGSize(width: 120, height: 60), "scaled size keeps aspect")
check(PinWindowMath.scaleStep(1.0, ticks: 2) > 1.0 && PinWindowMath.scaleStep(5.0, ticks: 1) == 5.0,
      "scale step grows and clamps")

// MARK: - Task 3: selection state machine and window snapping

let screenA = CaptureScreenGeometry(
    frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2,
    windows: [
        CaptureWindowInfo(windowNumber: 1, ownerName: "Front", frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
        CaptureWindowInfo(windowNumber: 2, ownerName: "Back", frame: CGRect(x: 50, y: 50, width: 600, height: 500))
    ])
check(CaptureSessionModel.hitWindow(at: CGPoint(x: 200, y: 200), in: screenA)?.windowNumber == 1,
      "window hit-test follows Z-order")
check(CaptureSessionModel.hitWindow(at: CGPoint(x: 80, y: 80), in: screenA)?.windowNumber == 2,
      "window hit-test falls through to back window")
check(CaptureSessionModel.hitWindow(at: CGPoint(x: 900, y: 700), in: screenA) == nil,
      "no window outside frames")
check(CaptureSessionModel.normalize(CGRect(x: 10, y: 20, width: -5, height: -8))
      == CGRect(x: 5, y: 12, width: 5, height: 8), "negative drag normalizes")
check(CaptureSessionModel.clamped(CGRect(x: -50, y: -50, width: 200, height: 100), to: screenA.frame)
      == CGRect(x: 0, y: 0, width: 150, height: 50), "selection clamps to screen")

var model = CaptureSessionModel(screens: [screenA], cursor: CGPoint(x: 200, y: 200))
check(model.phase == .detecting, "starts detecting")
check(model.highlightedFrame == CGRect(x: 100, y: 100, width: 400, height: 300), "hover highlights front window")
model.pointerDown(at: CGPoint(x: 200, y: 200))
model.pointerUp(at: CGPoint(x: 200, y: 200))
check(model.phase == .selected, "click locks highlighted window")
check(model.selection == CGRect(x: 100, y: 100, width: 400, height: 300), "click selects whole window")

var drag = CaptureSessionModel(screens: [screenA], cursor: CGPoint(x: 10, y: 10))
drag.pointerDown(at: CGPoint(x: 10, y: 10))
drag.pointerDragged(to: CGPoint(x: 200, y: 120))
check(drag.phase == .dragging, "drag enters dragging")
drag.pointerUp(at: CGPoint(x: 200, y: 120))
check(drag.phase == .selected, "drag release selects")
check(drag.selection == CGRect(x: 10, y: 10, width: 190, height: 110), "drag selection uses origin and current point")

let handles = CaptureSessionModel.handles(for: model.selection, size: 10)
check(handles.count == 8, "selection has 8 handles")
check(drag.handle(at: CGPoint(x: 10, y: 10)) == .bottomLeft, "bottom-left handle hit")
drag.beginMove(at: CGPoint(x: 100, y: 100))
drag.moveSelection(by: CGSize(width: 1000, height: 1000))
check(drag.selection == CGRect(x: 810, y: 690, width: 190, height: 110), "move clamps inside screen while keeping size")
drag.nudgeSelection(dx: -1000, dy: 0)
check(drag.selection.minX == 0 && drag.selection.width == 190, "nudge clamps to screen while keeping size")
check(CaptureSessionModel.handles(for: .zero, size: 10).count == 8, "zero rect still yields handle slots")

var annotate = model
annotate.setAnnotating(true)
check(annotate.phase == .annotating && annotate.handle(at: CGPoint(x: 100, y: 100)) == nil,
      "annotating hides selection handles")
annotate.resetToDetecting()
check(annotate.phase == .detecting && annotate.selection.isEmpty, "reset returns to detecting")

// MARK: - Task 4: annotation objects, hit-testing, transforms, undo/redo

var box = AnnotationObject(kind: .rectangle(CGRect(x: 10, y: 10, width: 100, height: 50)),
                           style: AnnotationStyle.defaults(for: .rectangle))
check(box.bounds == CGRect(x: 10, y: 10, width: 100, height: 50), "rectangle bounds")
box.translate(dx: 20, dy: 5)
check(box.bounds == CGRect(x: 30, y: 15, width: 100, height: 50), "translate moves bounds")
box.setBounds(CGRect(x: 30, y: 15, width: 200, height: 100))
check(box.bounds == CGRect(x: 30, y: 15, width: 200, height: 100), "setBounds scales rectangle")

// Hollow rectangle hits edge, misses deep interior; filled rectangle hits deep interior.
check(AnnotationHitTesting.hitTest(objects: [box], point: CGPoint(x: 130, y: 65)) == nil,
      "hollow rectangle misses interior center")
check(AnnotationHitTesting.hitTest(objects: [box], point: CGPoint(x: 30, y: 65)) == box.id,
      "hollow rectangle hits border")
var filledStyle = AnnotationStyle.defaults(for: .rectangle)
filledStyle.filled = true
let filledBox = AnnotationObject(kind: .rectangle(CGRect(x: 30, y: 15, width: 200, height: 100)), style: filledStyle)
check(AnnotationHitTesting.hitTest(objects: [filledBox], point: CGPoint(x: 130, y: 65)) == filledBox.id,
      "filled rectangle hits interior center")

var stroke = AnnotationObject(kind: .pen(points: [CGPoint(x: 100, y: 65), CGPoint(x: 160, y: 65)]),
                              style: AnnotationStyle.defaults(for: .pen))
check(AnnotationHitTesting.hitTest(objects: [filledBox, stroke], point: CGPoint(x: 130, y: 65)) == stroke.id,
      "reverse order prefers top overlapping object")
check(AnnotationHitTesting.hitTest(objects: [stroke, filledBox], point: CGPoint(x: 130, y: 65)) == filledBox.id,
      "reverse order follows z-order when swapped")
check(AnnotationHitTesting.hitTest(objects: [filledBox, stroke], point: CGPoint(x: 400, y: 400)) == nil,
      "no hit outside objects")
check(abs(AnnotationHitTesting.distance(from: CGPoint(x: 0, y: 0), toSegment: CGPoint(x: 10, y: 0), CGPoint(x: 20, y: 0)) - 10) < 0.001,
      "point-segment distance")

var doc = AnnotationDocument()
doc.add(box)
doc.add(stroke)
check(doc.objects.count == 2 && doc.canUndo, "add pushes undo")
doc.undo()
check(doc.objects.count == 1 && doc.canRedo, "undo removes last object")
doc.redo()
check(doc.objects.count == 2, "redo restores object")
doc.select(id: box.id)
check(doc.selectedObjectID == box.id, "selection stored")

// Interactive drag pushes only ONE undo step across multiple mouseDragged updates.
doc.beginInteractiveEdit()
for _ in 0..<20 { doc.updateInPlace(id: box.id) { $0.translate(dx: 1, dy: 0) } }
doc.commitInteractiveEdit()
check(doc.object(id: box.id)!.bounds.minX == 50, "interactive drag applied")
doc.undo()
check(doc.object(id: box.id)!.bounds.minX == 30, "single undo reverts entire interactive drag")

// Local erase follows object translate.
var eraserDoc = AnnotationDocument()
let pen = AnnotationObject(kind: .pen(points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]),
                           style: AnnotationStyle.defaults(for: .pen))
eraserDoc.add(pen)
let affected = eraserDoc.eraseStroke(EraseStroke(points: [CGPoint(x: 50, y: 0)], width: 10))
check(affected == [pen.id], "erase stroke hits pen")
check(eraserDoc.object(id: pen.id)!.eraseStrokes.count == 1, "erase stroke stored")
eraserDoc.mutate(id: pen.id) { $0.translate(dx: 40, dy: 0) }
check(eraserDoc.object(id: pen.id)!.eraseStrokes.first!.points.first!.x == 90,
      "erase gap follows object translation")
eraserDoc.undo()
check(eraserDoc.object(id: pen.id)!.bounds.minX == 0, "undo restores object position")
eraserDoc.undo()
check(eraserDoc.object(id: pen.id)!.eraseStrokes.isEmpty, "undo restores erased stroke")

// Click-erase removes an object; undo restores it.
var clickDoc = AnnotationDocument()
let text = AnnotationObject(kind: .text("Hi", origin: CGPoint(x: 10, y: 10), size: CGSize(width: 40, height: 20)),
                            style: AnnotationStyle.defaults(for: .text))
clickDoc.add(text)
check(clickDoc.eraseClick(at: CGPoint(x: 20, y: 20)) == text.id, "click erase removes hit object")
check(clickDoc.objects.isEmpty, "object removed")
clickDoc.undo()
check(clickDoc.objects.count == 1, "undo restores click-erased object")

// Undo stack is capped at 200 snapshots.
var capped = AnnotationDocument()
for i in 0..<250 { capped.add(AnnotationObject(kind: .rectangle(CGRect(x: CGFloat(i), y: 0, width: 1, height: 1)),
                                              style: AnnotationStyle.defaults(for: .rectangle))) }
var undos = 0
while capped.undo() { undos += 1 }
check(undos == 200, "undo history caps at 200")

// Retina export math.
check(CaptureExport.pixelSize(for: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 2)
      == CGSize(width: 200, height: 100), "retina export doubles pixels")
check(CaptureExport.pixelRect(for: CGRect(x: 10, y: 20, width: 100, height: 50),
                              screenFrame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2)
      == CGRect(x: 20, y: 1460, width: 200, height: 100), "export pixel rect flips screen-local Y")

// MARK: - Task 6: renderer intensity ranges

check(AnnotationRenderer.intensityRange(for: .pixelate) == 6...32, "pixelate intensity range")
check(AnnotationRenderer.intensityRange(for: .blur) == 4...24, "blur intensity range")

// MARK: - Final review regressions

// Only normal application windows (layer 0) are snappable; Dock (layer 20) and
// Window Server menu bar (layer 24) must not become the selection.
check(CaptureWindowFilter.isSnappable(layer: 0, alpha: 1, width: 400, height: 300),
      "layer-0 app window is snappable")
check(!CaptureWindowFilter.isSnappable(layer: 20, alpha: 1, width: 2560, height: 1440),
      "Dock layer is not snappable")
check(!CaptureWindowFilter.isSnappable(layer: 24, alpha: 1, width: 2560, height: 30),
      "menu bar layer is not snappable")
check(!CaptureWindowFilter.isSnappable(layer: 0, alpha: 0, width: 400, height: 300),
      "transparent window is not snappable")

// Switching the active screen lets a new drag clamp to that screen (not the start screen).
do {
    let screenB = CaptureScreenGeometry(
        frame: CGRect(x: 1000, y: 0, width: 1000, height: 800),
        scale: 2,
        windows: []
    )
    var multi = CaptureSessionModel(screens: [screenA, screenB], cursor: CGPoint(x: 200, y: 200))
    multi.activateScreen(1)
    multi.pointerDown(at: CGPoint(x: 1500, y: 100))
    multi.pointerDragged(to: CGPoint(x: 1700, y: 200))
    multi.pointerUp(at: CGPoint(x: 1700, y: 200))
    check(multi.selection == CGRect(x: 1500, y: 100, width: 200, height: 100),
          "drag clamps to the activated screen")
}

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all tool tests passed")

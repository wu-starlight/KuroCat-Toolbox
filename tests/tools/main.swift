import Foundation
import AppKit
import Carbon
import ImageIO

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
        == KeyCombo(keyCode: 6, carbonModifiers: UInt32(controlKey | shiftKey)),
    "default combo is control-shift-Z"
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
check(seedStore.binding(for: "first")?.keyCode == 6, "default binding seeded for first file menu")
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

// MARK: - Tool rail staggered animation + tips

check(ToolRailAnimation.entranceDelay(forIndex: 0) == 0, "first rail button enters immediately")
check(abs(ToolRailAnimation.entranceDelay(forIndex: 3) - 0.09) < 1e-9, "rail entrance cascades by 0.03s")
check(abs(ToolRailAnimation.exitDelay(forIndex: 0, count: 4) - 0.075) < 1e-9, "top rail button exits last")
check(ToolRailAnimation.exitDelay(forIndex: 3, count: 4) == 0, "bottom rail button exits first")
check(ToolRailAnimation.exitDelay(forIndex: 99, count: 4) == 0, "exit delay clamps out-of-range index")
check(ToolRailAnimation.exitDelay(forIndex: 0, count: 0) == 0, "empty rail exit delay is zero")
check(
    abs(ToolRailAnimation.totalEntranceDuration(count: 8) - (7 * 0.03 + 0.30)) < 1e-9,
    "8-button entrance total"
)
check(
    abs(ToolRailAnimation.totalExitDuration(count: 8) - (7 * 0.025 + 0.16)) < 1e-9,
    "8-button exit total"
)
check(ToolRailAnimation.totalEntranceDuration(count: 0) == 0, "empty rail entrance total is zero")

check(
    ToolRailTipLayout.tipSize(forTextWidth: 10, textHeight: 8) == ToolRailTipLayout.minimumSize,
    "tiny tip text uses minimum size"
)
check(
    ToolRailTipLayout.tipSize(forTextWidth: 60, textHeight: 20)
        == CGSize(width: 76, height: 30),
    "tip size adds padding"
)

let tipVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
let tipButton = CGRect(x: 500, y: 400, width: 44, height: 44)
let tipRail = CGRect(x: 495, y: 300, width: 54, height: 250)
let tipSize = CGSize(width: 80, height: 24)

let rightTip = ToolRailTipLayout.frame(
    buttonFrame: tipButton,
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(rightTip.minX == tipRail.maxX + ToolRailTipLayout.gap, "tip opens on the rail's open side")
check(rightTip.midY == tipButton.midY, "tip is vertically centered on its button")
check(rightTip.size == tipSize, "tip keeps its fitted size")

let leftTip = ToolRailTipLayout.frame(
    buttonFrame: tipButton,
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: true
)
check(leftTip.maxX == tipRail.minX - ToolRailTipLayout.gap, "tip opens left when the rail is left of the cat")

let edgeRail = CGRect(x: 1380, y: 300, width: 54, height: 250)
let flippedTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 1385, y: 400, width: 44, height: 44),
    railFrame: edgeRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(flippedTip.maxX <= tipVisible.maxX - ToolRailTipLayout.edgeInset, "tip flips away from the screen edge")
check(flippedTip.minX >= tipVisible.minX + ToolRailTipLayout.edgeInset, "flipped tip stays on screen")

let topTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 500, y: 870, width: 44, height: 44),
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(topTip.maxY <= tipVisible.maxY - ToolRailTipLayout.edgeInset, "tip clamps below the top screen edge")

let bottomTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 500, y: -20, width: 44, height: 44),
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(bottomTip.minY >= tipVisible.minY + ToolRailTipLayout.edgeInset, "tip clamps above the bottom screen edge")

check(
    ToolRailAnimation.entranceDelay(forIndex: 5, reviving: true) == 0,
    "rail revive starts every button immediately"
)
check(
    ToolRailAnimation.duration(reviving: true) == ToolRailAnimation.reviveDuration,
    "rail revive uses the shorter duration"
)
check(
    ToolRailTipLayout.maxTextWidth(visibleFrame: CGRect(x: 0, y: 0, width: 100, height: 100)) == 76,
    "tip text width is capped to the screen"
)

let leftEdgeRail = CGRect(x: 6, y: 300, width: 54, height: 250)
let leftEdgeTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 11, y: 400, width: 44, height: 44),
    railFrame: leftEdgeRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: true
)
check(leftEdgeTip.minX == leftEdgeRail.maxX + ToolRailTipLayout.gap, "blocked left edge flips the tip right")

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

// MARK: - Sticky Notes Task 1: icon keys, seed, ignored type, prefs, coordinator, hotkey

check(ToolIconKey.known.contains("noty"), "known icon list contains noty")
check(ToolIconKey.known.contains("note"), "known icon list contains note")
check(ToolIconKey.sfSymbol(for: "note") == "note.text", "note icon maps to note.text")
check(ToolIconKey.sfSymbol(for: "noty") == "note.text", "noty icon falls back to note.text")

// One-time default sticky-notes config, including existing quick-access configs.
do {
    let (seedDefaults, seedSuite) = freshDefaults("sticky-config-seed")
    defer { seedDefaults.removePersistentDomain(forName: seedSuite) }
    let toolsDir = makeTempDir("sticky-tools")
    let notesDir = makeTempDir("sticky-notes-dir")
    let quick = """
    {"schemaVersion":1,"id":"quick-access","type":"fileMenu","title":"Quick","config":{"root":"~"}}
    """
    try quick.write(
        to: toolsDir.appendingPathComponent("quick-access.json"),
        atomically: true,
        encoding: .utf8
    )

    ToolConfigLoader.ensureDefaultStickyNotesIfNeeded(
        toolsDirectory: toolsDir,
        notesDirectory: notesDir,
        defaults: seedDefaults
    )
    let stickyURL = toolsDir.appendingPathComponent("sticky-notes.json")
    check(FileManager.default.fileExists(atPath: stickyURL.path), "default sticky-notes.json is created")
    do {
        let config = try ToolConfigLoader.parse(
            data: Data(contentsOf: stickyURL),
            filename: "sticky-notes.json",
            sourceURL: stickyURL
        )
        check(config.type == "stickyNotes", "default sticky config type")
        check(config.id == "sticky-notes", "default sticky config id")
        check(config.iconKey == "noty", "default sticky config icon")
        check(config.order == 10, "default sticky config order")
        check(config.options["storageDir"] as? String == notesDir.path, "default sticky storageDir")
        check(seedDefaults.bool(forKey: "KuroCat.DefaultStickyNotesSeeded"), "seed flag set")
    } catch {
        check(false, "default sticky config should parse: \(error)")
    }

    // Deleting it must not resurrect it once the one-time flag is set.
    try FileManager.default.removeItem(at: stickyURL)
    ToolConfigLoader.ensureDefaultStickyNotesIfNeeded(
        toolsDirectory: toolsDir,
        notesDirectory: notesDir,
        defaults: seedDefaults
    )
    check(
        !FileManager.default.fileExists(atPath: stickyURL.path),
        "deleted sticky config is not recreated"
    )
} catch {
    check(false, "sticky config seed setup failed: \(error)")
}

// Unsupported stickyNotes configs are silently skipped on macOS < 15.
do {
    let dir = makeTempDir("ignore-sticky-type")
    let text = """
    {"schemaVersion":1,"id":"sticky-notes","type":"stickyNotes","title":"Notes","icon":"noty","order":10,"config":{}}
    """
    try text.write(to: dir.appendingPathComponent("sticky-notes.json"), atomically: true, encoding: .utf8)
    let registry = ToolRegistry(directory: dir)
    registry.ignoreUnsupportedType("stickyNotes")
    registry.reload()
    check(registry.tools.isEmpty, "ignored sticky type produces no tools")
    check(registry.issues.isEmpty, "ignored sticky type produces no issues")
} catch {
    check(false, "ignored sticky type setup failed: \(error)")
}

// Legacy ToolPreferences JSON keeps existing overrides.
do {
    let (prefDefaults, prefSuite) = freshDefaults("legacy-overrides")
    defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
    let legacy = Data(#"{"showHidden":{"a":true},"sort":{"a":"name"}}"#.utf8)
    prefDefaults.set(legacy, forKey: "KuroCat.ToolOverrides")
    let legacyPrefs = ToolPreferences(defaults: prefDefaults)
    check(legacyPrefs.showHidden(for: "a", fallback: false), "legacy showHidden survives new key")
    check(legacyPrefs.sort(for: "a", fallback: .foldersFirst) == .name, "legacy sort survives new key")
}

// Overlay coordinator reference counting and transition notifications.
do {
    let coordinator = ToolOverlayCoordinator.shared
    var begins = 0
    var closes = 0
    let beginToken = NotificationCenter.default.addObserver(
        forName: ToolOverlayCoordinator.didBegin,
        object: nil,
        queue: nil
    ) { _ in begins += 1 }
    let closeToken = NotificationCenter.default.addObserver(
        forName: ToolOverlayCoordinator.didClose,
        object: nil,
        queue: nil
    ) { _ in closes += 1 }
    defer {
        NotificationCenter.default.removeObserver(beginToken)
        NotificationCenter.default.removeObserver(closeToken)
    }

    coordinator.beginPresentation()
    coordinator.beginPresentation()
    check(coordinator.isPresenting, "coordinator is presenting after begin")
    check(begins == 1, "didBegin posts only on 0 -> 1")
    coordinator.endPresentation()
    check(coordinator.isPresenting, "coordinator remains presenting after nested end")
    check(closes == 0, "didClose does not post while still presenting")
    coordinator.endPresentation()
    check(!coordinator.isPresenting, "coordinator stops presenting after final end")
    check(closes == 1, "didClose posts only on 1 -> 0")
}

// Overlay leveling stays below an open tool overlay.
check(
    ToolOverlayLeveling.overlayLevel(normalLevel: 101, isPresenting: true, menuLevel: 101) == 100,
    "presenting overlay caps the cat below the menu level"
)
check(
    ToolOverlayLeveling.overlayLevel(normalLevel: 3, isPresenting: true, menuLevel: 101) == 3,
    "presenting never raises an already-low cat"
)
check(
    ToolOverlayLeveling.overlayLevel(normalLevel: 101, isPresenting: false, menuLevel: 101) == 101,
    "normal level is kept when nothing is presenting"
)

// Sticky notes default shortcut seeding.
check(
    KeyComboValidator.defaultStickyNotesCombo
        == KeyCombo(keyCode: 7, carbonModifiers: UInt32(controlKey | shiftKey)),
    "default sticky combo is control-shift-X"
)
check(KeyComboValidator.defaultStickyNotesCombo.display == "⌃⇧X", "default sticky combo display")

do {
    let (hkDefaults, hkSuite) = freshDefaults("sticky-hotkey")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: "sticky-notes")?.keyCode == 7, "sticky hotkey seeded keyCode")
    check(
        hk.binding(for: "sticky-notes")?.modifiers == UInt32(controlKey | shiftKey),
        "sticky hotkey seeded modifiers"
    )
    hk.setBinding(nil, for: "sticky-notes")
    hk.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: "sticky-notes") == nil, "sticky hotkey is not re-seeded after clear")
}

do {
    let (hkDefaults, hkSuite) = freshDefaults("sticky-hotkey-occupied")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.setBinding(
        HotKeyBinding(keyCode: 7, modifiers: UInt32(controlKey | shiftKey), savedAt: 1),
        for: "other-tool"
    )
    hk.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: "sticky-notes") == nil, "sticky hotkey does not steal an occupied combo")
    check(hk.binding(for: "other-tool") != nil, "occupied combo keeps its owner")
}

do {
    let (hkDefaults, hkSuite) = freshDefaults("sticky-hotkey-existing")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.setBinding(
        HotKeyBinding(keyCode: 1, modifiers: UInt32(cmdKey | shiftKey), savedAt: 1),
        for: "sticky-notes"
    )
    hk.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: "sticky-notes")?.keyCode == 1, "sticky hotkey does not clobber an existing binding")
}

// MARK: - Sticky Notes Task 2: options, palette, model, pagination, store

func stickyConfig(_ configJSON: String = "{}") throws -> ToolConfig {
    try parse(
        #"{"schemaVersion":1,"id":"sticky-notes","type":"stickyNotes","icon":"noty","config":\#(configJSON)}"#,
        filename: "sticky-notes.json",
        base: optionsBase
    )
}

do {
    let options = try StickyNotesOptions.parse(try stickyConfig())
    check(
        options.storageDir.standardizedFileURL.path
            == ToolConfigLoader.notesDirectory().standardizedFileURL.path,
        "sticky storageDir defaults to KuroCat notes directory"
    )
    check(options.maxVisibleTabs == 5, "sticky maxVisibleTabs defaults to 5")
} catch {
    check(false, "sticky options defaults failed: \(error)")
}

do {
    let options = try StickyNotesOptions.parse(try stickyConfig(
        #"{"defaultColor":"Banana","maxVisibleTabs":1}"#
    ))
    check(options.maxVisibleTabs == 3, "maxVisibleTabs clamps up to 3")

    let high = try StickyNotesOptions.parse(try stickyConfig(#"{"maxVisibleTabs":20}"#))
    check(high.maxVisibleTabs == 8, "maxVisibleTabs clamps down to 8")

    let ignoredColor = try StickyNotesOptions.parse(try stickyConfig(#"{"defaultColor":"SKY"}"#))
    check(ignoredColor.maxVisibleTabs == 5, "legacy defaultColor key is ignored")
} catch {
    check(false, "sticky options values failed: \(error)")
}

do {
    _ = try StickyNotesOptions.parse(try stickyConfig(#"{"storageDir":"relative/notes"}"#))
    check(false, "relative sticky storageDir should throw")
} catch let ToolConfigError.invalid(message) {
    check(message.contains("storageDir"), "relative sticky storageDir reports a reason")
} catch {
    check(false, "relative sticky storageDir unexpected error: \(error)")
}

// Palette values copied from Noty.
check(StickyNoteColor.all.count == 8, "sticky palette has eight colors")
check(StickyNoteColor.at(0).key == "lemon", "first sticky color is lemon")
check(StickyNoteColor.at(0).paperHex == 0xFCE795, "lemon paper hex matches Noty")
check(StickyNoteColor.at(7).key == "slate", "last sticky color is slate")
check(StickyNoteColor.at(7).inkHex == 0x1A242E, "slate ink hex matches Noty")
check(StickyNoteColor.index(forKey: "SLATE") == 7, "color key lookup is case-insensitive")
check(StickyNoteColor.index(forKey: "banana") == nil, "unknown color key has no index")
check(StickyNoteColor.at(-1).key == "slate", "negative color index wraps")
check(StickyNoteColor.at(9).key == "peach", "overflow color index wraps")

// Model helpers.
check(
    StickyNote.derivedTitle(from: "# 周会待办\n☐ 同步三端") == "周会待办",
    "derived title strips heading marker and uses first line"
)
check(
    StickyNote.derivedTitle(from: "☐ 买菜\n其他") == "买菜",
    "derived title strips task marker"
)
check(StickyNote().displayTitle == "未命名便签", "empty note shows localized untitled title")
var progressNote = StickyNote()
progressNote.body = "☐ a\n☑ b\n☐ c"
check(progressNote.taskProgress?.done == 1, "task progress counts completed")
check(progressNote.taskProgress?.total == 3, "task progress counts total")
var plainNote = StickyNote()
plainNote.body = "no tasks"
check(plainNote.taskProgress == nil, "task progress is nil without tasks")
check(StickyTasks.toggleMarkdownOrTaskPrefix("☐ buy") == "☑ buy", "toggling an open task checks it")
check(StickyTasks.toggleMarkdownOrTaskPrefix("- [ ] todo") == "- [x] todo", "toggling a markdown open task checks it")
check(StickyTasks.toggleMarkdownOrTaskPrefix("- [x] done") == "- [ ] done", "toggling a markdown task unchecks it")

// Deck pagination.
func stickyNotes(count: Int) -> [StickyNote] {
    (0..<count).map { index in
        var note = StickyNote()
        note.id = "note-\(index)"
        note.order = Double(index)
        note.body = "note \(index)"
        return note
    }
}

do {
    let notes = stickyNotes(count: 5)
    let page = StickyNoteDeckPagination.accordionSlice(
        notes: notes,
        expandedID: nil,
        maxVisibleTabs: 5
    )
    check(
        page.visibleNotes.map(\.id) == ["note-0", "note-1", "note-2", "note-3", "note-4"],
        "accordion list keeps natural note order"
    )
    check(page.overflowCount == 0, "five notes fit without overflow")
}
do {
    let notes = stickyNotes(count: 5)
    let page = StickyNoteDeckPagination.accordionSlice(
        notes: notes,
        expandedID: "note-2",
        maxVisibleTabs: 5
    )
    check(
        page.visibleNotes.map(\.id) == ["note-0", "note-1", "note-2", "note-3", "note-4"],
        "expanded note stays at its natural index instead of moving to the end"
    )
    check(page.overflowCount == 0, "expanding a visible note does not create overflow")
}
do {
    let notes = stickyNotes(count: 8)
    let page = StickyNoteDeckPagination.accordionSlice(
        notes: notes,
        expandedID: "note-6",
        maxVisibleTabs: 5
    )
    check(page.visibleNotes.count == 5, "deep expanded note keeps the slice at max visible")
    check(page.visibleNotes.last?.id == "note-6", "deep expanded note stays visible in the slice")
    check(Set(page.visibleNotes.map(\.id)).count == 5, "deep expanded slice never duplicates a note")
    check(page.overflowCount == 3, "eight notes overflow by three")
}
do {
    let page = StickyNoteDeckPagination.accordionSlice(
        notes: [],
        expandedID: nil,
        maxVisibleTabs: 5
    )
    check(page.visibleNotes.isEmpty, "empty store has no visible rows")
    check(page.overflowCount == 0, "empty store has no overflow")
}

if #available(macOS 15.0, *) {
    // Lazy load, persistence, and session-only pinning.
    do {
        let dir = makeTempDir("sticky-store")
        let store = StickyNotesStore(storageDir: dir)
        check(store.hasLoaded == false, "sticky store does not read disk at init")
        store.loadIfNeeded()
        check(store.hasLoaded, "sticky store loads on demand")
        check(store.notes.isEmpty, "sticky store starts empty")

        let created = store.create()
        store.updateBody(id: created.id, body: "hello")
        store.setColor(id: created.id, color: 4)
        store.selectedNoteID = created.id
        store.setPinned(
            true,
            id: created.id,
            frame: CGRect(x: 10, y: 20, width: 340, height: 300)
        )
        store.flushAll()

        let reloaded = StickyNotesStore(storageDir: dir)
        reloaded.loadIfNeeded()
        check(reloaded.notes.count == 1, "sticky store reloads created note")
        check(reloaded.notes.first?.body == "hello", "sticky body persists")
        check(reloaded.notes.first?.color == 4, "sticky color persists")
        check(reloaded.selectedNoteID == created.id, "sticky selection persists")
        check(reloaded.pinnedIDs.isEmpty, "pinning is session-only and resets on reload")
        check(reloaded.notes.first?.pinnedX == 10, "pinned x coordinate is remembered")
        check(reloaded.notes.first?.pinnedWidth == 340, "pinned width is remembered")

        // The 64 KB soft cap is measured in UTF-8 bytes, not Characters.
        let bigStore = StickyNotesStore(storageDir: makeTempDir("sticky-big"))
        bigStore.loadIfNeeded()
        let big = bigStore.create()
        bigStore.updateBody(id: big.id, body: String(repeating: "便", count: 30_000))
        check(
            (bigStore.note(id: big.id)?.body.utf8.count ?? 0) <= StickyNotesStore.maximumBodyBytes,
            "multibyte bodies are capped by UTF-8 bytes"
        )
    }

    // Corrupt JSON backs up and starts clean.
    do {
        let dir = makeTempDir("sticky-corrupt")
        try Data("not-json".utf8).write(
            to: dir.appendingPathComponent("notes.json"),
            options: .atomic
        )
        let store = StickyNotesStore(storageDir: dir)
        var toast: String?
        store.onToast = { toast = $0 }
        store.loadIfNeeded()
        check(store.notes.isEmpty, "corrupt sticky store starts empty")
        check(toast != nil, "corrupt sticky store notifies the user")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        check(
            files.contains { $0.hasPrefix("notes.corrupt-") && $0.hasSuffix(".json") },
            "corrupt notes.json is backed up"
        )
    } catch {
        check(false, "sticky corrupt setup failed: \(error)")
    }

    // Blank-note cleanup.
    do {
        let dir = makeTempDir("sticky-cleanup")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        let blank = store.create()
        let kept = store.create()
        store.updateBody(id: kept.id, body: "content")
        store.cleanupUnusedBlankNote(id: blank.id)
        check(store.notes.contains(where: { $0.id == blank.id }) == false, "blank note is cleaned up")
        check(store.notes.contains(where: { $0.id == kept.id }), "non-empty note is kept")

        let onlyDir = makeTempDir("sticky-cleanup-only")
        let onlyStore = StickyNotesStore(storageDir: onlyDir)
        onlyStore.loadIfNeeded()
        let onlyBlank = onlyStore.create()
        onlyStore.cleanupUnusedBlankNote(id: onlyBlank.id)
        check(onlyStore.notes.count == 1, "the last blank note is preserved")
    }

    // New notes continue the palette from the note at the top of the list.
    do {
        let dir = makeTempDir("sticky-color-cycle")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()

        check(store.nextNoteColorIndex == 0, "empty store previews lemon")
        let first = store.create()
        check(first.color == 0, "first note starts on lemon")
        check(store.nextNoteColorIndex == 1, "next colour follows the top note")
        let second = store.create()
        check(second.color == 1, "second note takes the next colour")
        let third = store.create()
        check(third.color == 2, "third note continues the cycle")

        for _ in 0..<5 { _ = store.create() }  // 3, 4, 5, 6, 7
        let wrapped = store.create()
        check(wrapped.color == 0, "colour cycle wraps from slate to lemon")
    }

    // The top note's current colour decides the next one.
    do {
        let dir = makeTempDir("sticky-color-top")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        _ = store.create()
        let top = store.create()
        store.setColor(id: top.id, color: 5)
        check(store.create().color == 6, "manual top colour decides the next colour")

        let archivedTop = store.create()
        store.setArchived(true, id: archivedTop.id)
        check(store.create().color == 7, "archived note is skipped and the new top decides")
    }

    // Drag reorder changes which note is “previous”.
    do {
        let dir = makeTempDir("sticky-color-reorder")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        let a = store.create()
        let b = store.create()
        let c = store.create()  // list is [c, b, a]
        store.reorderActive(fromID: a.id, toID: c.id)  // list is [a, c, b]
        check(store.create().color == 1, "reordered top note decides the next colour")
        _ = b
    }

    // Out-of-range colours loaded from notes.json must not trap or produce
    // an invalid next index.
    do {
        let hugeDir = makeTempDir("sticky-color-huge")
        let hugePayload = """
        {"version":1,"notes":[{"id":"huge","title":"","body":"","color":\(Int.max),"order":-1,"textDirection":"automatic","created":1,"modified":2}]}
        """
        try Data(hugePayload.utf8).write(
            to: hugeDir.appendingPathComponent("notes.json"),
            options: .atomic
        )
        let hugeStore = StickyNotesStore(storageDir: hugeDir)
        hugeStore.loadIfNeeded()
        check(hugeStore.create().color == 0, "huge colour wraps safely")

        let negativeDir = makeTempDir("sticky-color-negative")
        let negativePayload = """
        {"version":1,"notes":[{"id":"neg","title":"","body":"","color":-5,"order":-1,"textDirection":"automatic","created":1,"modified":2}]}
        """
        try Data(negativePayload.utf8).write(
            to: negativeDir.appendingPathComponent("notes.json"),
            options: .atomic
        )
        let negativeStore = StickyNotesStore(storageDir: negativeDir)
        negativeStore.loadIfNeeded()
        check(negativeStore.create().color == 4, "negative colour wraps safely")
    } catch {
        check(false, "sticky colour bounds setup failed: \(error)")
    }
}

// MARK: - Sticky Notes Task 3: live Markdown engine

func makeStyleTextView(_ text: String) -> (NSTextView, NSTextStorage) {
    let storage = NSTextStorage(string: text)
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: NSSize(width: 420, height: 2000))
    container.widthTracksTextView = true
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    let view = NSTextView(
        frame: NSRect(x: 0, y: 0, width: 420, height: 2000),
        textContainer: container
    )
    return (view, storage)
}

func style(_ view: NSTextView, revealing line: NSRange? = nil) {
    EditorStyleEngine.apply(
        to: view,
        ranges: [NSRange(location: 0, length: view.textStorage?.length ?? 0)],
        revealing: line,
        ink: .black,
        size: 13,
        markdownEnabled: true,
        textDirection: .automatic,
        bodyFont: { .systemFont(ofSize: $0) },
        isCompletedTask: { StickyTasks.marker(of: $0) == StickyTasks.done }
    )
}

// IME composition defers styling until marked text is committed.
do {
    var accumulator = EditorEditAccumulator()
    accumulator.record(NSRange(location: 0, length: 1))
    let text = "日" as NSString
    check(accumulator.consume(in: text, hasMarkedText: true).isEmpty, "IME marked text defers styling")
    check(accumulator.hasPendingEdits, "IME marked text keeps edits pending")
    let ranges = accumulator.consume(in: text, hasMarkedText: false)
    check(!ranges.isEmpty, "committed text styles the edited line")
    check(!accumulator.hasPendingEdits, "consuming clears pending edits")
}

// Heading syntax is hidden off the caret line and revealed on it.
do {
    let (view, storage) = makeStyleTextView("# Title")
    style(view)
    check(
        storage.attribute(.notyHidden, at: 0, effectiveRange: nil) != nil,
        "inactive heading marker is hidden"
    )
    let active = EditorStyleEngine.lineRange(containing: 0, in: storage.mutableString)
    let (activeView, activeStorage) = makeStyleTextView("# Title")
    style(activeView, revealing: active)
    check(
        activeStorage.attribute(.notyHidden, at: 0, effectiveRange: nil) == nil,
        "active heading marker is revealed"
    )
}

// Inline Markdown traits.
do {
    let (view, storage) = makeStyleTextView("**bold** *italic* ~~struck~~ `code`")
    style(view)
    let ns = storage.string as NSString
    let bold = ns.range(of: "bold").location
    let italic = ns.range(of: "italic").location
    let struck = ns.range(of: "struck").location
    let code = ns.range(of: "code").location

    if let boldFont = storage.attribute(.font, at: bold, effectiveRange: nil) as? NSFont {
        check(
            NSFontManager.shared.traits(of: boldFont).contains(.boldFontMask),
            "bold text gets the bold trait"
        )
    } else {
        check(false, "bold text has a font")
    }
    check(
        storage.attribute(.obliqueness, at: italic, effectiveRange: nil) != nil,
        "italic text gets obliqueness"
    )
    check(
        storage.attribute(.strikethroughStyle, at: struck, effectiveRange: nil) != nil,
        "struck text gets a strikethrough"
    )
    check(
        storage.attribute(.backgroundColor, at: code, effectiveRange: nil) != nil,
        "inline code gets a background"
    )
}

// Completed tasks dim and strike through; open tasks do not.
do {
    let (doneView, doneStorage) = makeStyleTextView("☑ Done")
    style(doneView)
    check(
        doneStorage.attribute(.strikethroughStyle, at: 3, effectiveRange: nil) != nil,
        "completed task is struck through"
    )
    let (openView, openStorage) = makeStyleTextView("☐ Todo")
    style(openView)
    check(
        openStorage.attribute(.strikethroughStyle, at: 3, effectiveRange: nil) == nil,
        "open task is not struck through"
    )
}

// Only safe link schemes are openable.
check(EditorStyleEngine.openableURL("https://kurocat.cc") != nil, "https link is openable")
check(EditorStyleEngine.openableURL("mailto:hi@example.com") != nil, "mailto link is openable")
check(EditorStyleEngine.openableURL("javascript:alert(1)") == nil, "javascript link is rejected")
check(EditorStyleEngine.openableURL("file:///etc/passwd") == nil, "file link is rejected")

// MARK: - Sticky Notes Task 4: task input logic

check(
    StickyTaskInputLogic.convertedMarkdownPrefix("- [ ]") == "☐ ",
    "typing after - [ ] converts to an open task"
)
check(
    StickyTaskInputLogic.convertedMarkdownPrefix("- [x]") == "☑ ",
    "typing after - [x] converts to a done task"
)
check(
    StickyTaskInputLogic.convertedMarkdownPrefix("- [X]") == "☑ ",
    "typing after - [X] converts to a done task"
)
check(
    StickyTaskInputLogic.convertedMarkdownPrefix("  - [ ]") == "  ☐ ",
    "converted markdown prefix keeps indentation"
)
check(
    StickyTaskInputLogic.convertedMarkdownPrefix("plain text") == nil,
    "plain text is not converted"
)

check(
    StickyTaskInputLogic.toggledTaskLine("☐ Buy milk") == "☑ Buy milk",
    "clicking an open checkbox checks it"
)
check(
    StickyTaskInputLogic.toggledTaskLine("☑ Buy milk") == "☐ Buy milk",
    "clicking a done checkbox unchecks it"
)
check(
    StickyTaskInputLogic.newlineContinuation(for: "☐ Buy milk") == "\n☐ ",
    "Return continues a task list"
)
check(
    StickyTaskInputLogic.newlineContinuation(for: "☐ ") == "",
    "Return on an empty task exits the list"
)
check(
    StickyTaskInputLogic.newlineContinuation(for: "plain") == nil,
    "Return on plain text keeps normal behaviour"
)

@available(macOS 15.0, *)
func makeTaskTextView(_ text: String) -> (TaskTextView, NSTextStorage) {
    let storage = NSTextStorage(string: text)
    let layout = HidingLayoutManager()
    let container = NSTextContainer(size: NSSize(width: 420, height: 2000))
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    let view = TaskTextView(
        frame: NSRect(x: 0, y: 0, width: 420, height: 2000),
        textContainer: container
    )
    return (view, storage)
}

if #available(macOS 15.0, *) {
    // Tab indentation and Return continuation must not consume the line break.
    do {
        let (view, storage) = makeTaskTextView("☐ Buy milk\nnext")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertTab(nil)
        check(storage.string == "  ☐ Buy milk\nnext", "Tab indents without eating the newline")
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.insertBacktab(nil)
        check(storage.string == "☐ Buy milk\nnext", "Shift-Tab outdents without eating the newline")
    }
    do {
        let (view, storage) = makeTaskTextView("☐ Buy milk\nnext")
        view.setSelectedRange(NSRange(location: 10, length: 0))
        view.insertNewline(nil)
        check(
            storage.string == "☐ Buy milk\n☐ \nnext",
            "Return continues a task without merging the next line"
        )
    }
    do {
        let (view, storage) = makeTaskTextView("☐ \nnext")
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.insertNewline(nil)
        check(storage.string == "\nnext", "Return on an empty task clears it without merging lines")
    }
}

// MARK: - Sticky Notes accordion Task 1: deck geometry

check(StickyNotesDeckLayout.narrowWidth == 212, "accordion narrow width")
check(StickyNotesDeckLayout.cardWidth == 460, "deck card width")
check(StickyNotesDeckLayout.cardHeight == 380, "deck card height")
check(
    StickyNotesDeckLayout.defaultPinnedSize == CGSize(width: 460, height: 380),
    "pinned default matches the Noty medium size"
)
check(StickyNotesDeckLayout.rowHeight == 32, "accordion row height")
check(StickyNotesDeckLayout.rowSpacing == 5, "accordion row spacing")
check(StickyNotesDeckLayout.footerHeight == 30, "accordion footer height")
check(StickyNotesDeckLayout.expandedExtraSpacing == 4, "expanded card breathing space")
check(StickyNotesDeckLayout.previewWidth == 224, "hover preview width")
check(StickyNotesDeckLayout.previewGap == 10, "hover preview gap")
check(StickyNotesDeckLayout.cardShadowRadius == 8, "expanded card shadow radius fits the inset")
check(StickyNotesDeckLayout.cardShadowY == 2, "expanded card shadow offset fits the inset")
check(
    StickyNotesDeckLayout.shadowInset.left >= StickyNotesDeckLayout.cardShadowRadius
        && StickyNotesDeckLayout.shadowInset.right >= StickyNotesDeckLayout.cardShadowRadius
        && StickyNotesDeckLayout.shadowInset.top
            >= StickyNotesDeckLayout.cardShadowRadius - StickyNotesDeckLayout.cardShadowY
        && StickyNotesDeckLayout.shadowInset.bottom
            >= StickyNotesDeckLayout.cardShadowRadius + StickyNotesDeckLayout.cardShadowY,
    "shadow inset accommodates the whole card shadow"
)

do {
    let plain = StickyNotesDeckLayout.panelSize(visibleCount: 4, expandedIndex: nil)
    check(plain.width == 236, "collapsed deck panel width includes shadow insets")
    check(plain.height == 204, "collapsed deck panel height for four rows")
    let middle = StickyNotesDeckLayout.panelSize(visibleCount: 4, expandedIndex: 1)
    check(middle.width == 484, "expanded deck panel width includes shadow insets")
    check(middle.height == 560, "middle expansion adds card, gaps and both breathing margins")
    let top = StickyNotesDeckLayout.panelSize(visibleCount: 4, expandedIndex: 0)
    check(top.height == 556, "top expansion omits the upper breathing margin")
}

let deckVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
let deckInset = deckVisible.insetBy(dx: 8, dy: 8)

do {
    let narrow = CGSize(width: 236, height: 204)
    let anchor = CGRect(x: 300, y: 400, width: 44, height: 44)
    let frame = StickyNotesDeckLayout.frame(
        size: narrow,
        anchorRect: anchor,
        cursorPoint: nil,
        visibleFrame: deckVisible
    )
    check(
        frame.minX == anchor.maxX + 8 - StickyNotesDeckLayout.shadowInset.left,
        "narrow deck visible edge sits 8pt right of the anchor"
    )
    check(deckInset.contains(frame), "narrow deck stays inside the inset visible frame")

    let rightAnchor = CGRect(x: 1300, y: 400, width: 44, height: 44)
    let flipped = StickyNotesDeckLayout.frame(
        size: narrow,
        anchorRect: rightAnchor,
        cursorPoint: nil,
        visibleFrame: deckVisible
    )
    check(
        flipped.maxX - StickyNotesDeckLayout.shadowInset.right
            <= rightAnchor.minX - 8 + 0.5,
        "narrow deck flips left of a right-edge button"
    )
    check(deckInset.contains(flipped), "flipped narrow deck stays inside the inset frame")

    let cursorFrame = StickyNotesDeckLayout.frame(
        size: narrow,
        anchorRect: nil,
        cursorPoint: CGPoint(x: 1430, y: 10),
        visibleFrame: deckVisible
    )
    check(deckInset.contains(cursorFrame), "cursor-anchored deck clamps inside the visible frame")
}

do {
    let current = CGRect(x: 100, y: 500, width: 236, height: 204)
    let resized = StickyNotesDeckLayout.anchoredResizeFrame(
        currentFrame: current,
        newSize: CGSize(width: 484, height: 560),
        visibleFrame: deckVisible
    )
    check(resized.maxY == 704, "expanding keeps the deck top edge fixed")
    check(resized.minX == 100, "expanding keeps the deck left edge fixed")
    check(resized.origin.y == 144, "expanding grows downward from the fixed top edge")

    let nearBottom = CGRect(x: 100, y: 50, width: 236, height: 204)
    let clamped = StickyNotesDeckLayout.anchoredResizeFrame(
        currentFrame: nearBottom,
        newSize: CGSize(width: 484, height: 560),
        visibleFrame: deckVisible
    )
    check(clamped.minY >= 8, "anchored resize clamps above the bottom inset")
}

do {
    let collapsedPanel = CGRect(x: 640, y: 100, width: 236, height: 204)
    let row0 = StickyNotesDeckLayout.rowScreenFrame(
        rowIndex: 0, visibleCount: 4, expandedIndex: nil, panelFrame: collapsedPanel
    )
    check(row0.width == 212 && row0.height == 32, "collapsed row is a narrow 32pt rect")
    check(row0.minX == 652, "collapsed row is inset by the left shadow")
    check(row0.maxY == 294, "top row starts below the top shadow inset")
    let row1 = StickyNotesDeckLayout.rowScreenFrame(
        rowIndex: 1, visibleCount: 4, expandedIndex: nil, panelFrame: collapsedPanel
    )
    check(row1.maxY == 257, "collapsed rows step down by row height and spacing")

    let expandedPanel = CGRect(x: 640, y: 100, width: 484, height: 560)
    let shifted = StickyNotesDeckLayout.rowScreenFrame(
        rowIndex: 2, visibleCount: 4, expandedIndex: 1, panelFrame: expandedPanel
    )
    check(shifted.maxY == 220, "rows below an expanded middle row shift down by the card")
}

do {
    let row = CGRect(x: 200, y: 500, width: 212, height: 32)
    let preview = CGSize(width: 224, height: 120)
    let right = StickyNotesDeckLayout.previewFrame(
        rowScreenFrame: row, previewSize: preview, visibleFrame: deckVisible
    )
    check(right.onLeft == false, "preview defaults to the right of the row")
    check(right.frame.minX == 422, "right preview starts 10pt after the row")
    check(right.frame.maxY == row.maxY, "right preview is top-aligned with the row")

    let edgeRow = CGRect(x: 1180, y: 500, width: 212, height: 32)
    let flipped = StickyNotesDeckLayout.previewFrame(
        rowScreenFrame: edgeRow, previewSize: preview, visibleFrame: deckVisible
    )
    check(flipped.onLeft == true, "preview flips left near the right screen edge")
    check(flipped.frame.maxX == 1170, "flipped preview ends 10pt before the row")
    check(deckInset.contains(flipped.frame), "flipped preview stays inside the inset frame")

    let bottomRow = CGRect(x: 200, y: 20, width: 212, height: 32)
    let bottom = StickyNotesDeckLayout.previewFrame(
        rowScreenFrame: bottomRow, previewSize: preview, visibleFrame: deckVisible
    )
    check(bottom.frame.minY >= 8, "preview clamps above the bottom inset")
}

// Accordion open / removal / resize policy.
check(
    StickyDeckExpansionPolicy.openAction(activeCount: 0) == .createAndExpand,
    "opening an empty deck creates and expands a blank note"
)
check(
    StickyDeckExpansionPolicy.openAction(activeCount: 3) == .showCollapsedList,
    "opening a populated deck shows the collapsed list"
)
check(
    StickyDeckExpansionPolicy.initialExpandedID(
        action: .createAndExpand,
        freshNoteID: "fresh"
    ) == "fresh",
    "empty-store open starts with the fresh note expanded"
)
check(
    StickyDeckExpansionPolicy.initialExpandedID(
        action: .showCollapsedList,
        freshNoteID: "fresh"
    ) == nil,
    "populated-store open starts with no expanded note"
)

do {
    let remaining = stickyNotes(count: 3).filter { $0.id != "note-1" }
    check(
        StickyDeckExpansionPolicy.expandedIDAfterRemoval(
            removedExpandedID: "note-1",
            nextActiveNotes: remaining,
            placeholderID: nil
        ) == nil,
        "deleting an expanded note with others left collapses to the list"
    )
    check(
        StickyDeckExpansionPolicy.expandedIDAfterRemoval(
            removedExpandedID: "note-1",
            nextActiveNotes: remaining,
            placeholderID: nil
        ) == nil,
        "archiving an expanded note with others left collapses to the list"
    )

    var placeholder = StickyNote()
    placeholder.id = "placeholder"
    check(
        StickyDeckExpansionPolicy.expandedIDAfterRemoval(
            removedExpandedID: "note-1",
            nextActiveNotes: remaining + [placeholder],
            placeholderID: "placeholder"
        ) == "placeholder",
        "deleting the last note expands the auto-created placeholder"
    )
    check(
        StickyDeckExpansionPolicy.expandedIDAfterRemoval(
            removedExpandedID: nil,
            nextActiveNotes: remaining,
            placeholderID: "placeholder"
        ) == nil,
        "removing a collapsed note never expands anything"
    )

    let shrink = StickyDeckExpansionPolicy.resizeDecision(from: "idA", to: nil)
    check(shrink.shouldScheduleShrink, "collapsing schedules a delayed shrink")
    check(!shrink.shouldResizeImmediately, "collapsing does not shrink before the animation")

    let expand = StickyDeckExpansionPolicy.resizeDecision(from: nil, to: "idB")
    check(!expand.shouldScheduleShrink, "expanding cancels the pending shrink")
    check(expand.shouldResizeImmediately, "expanding resizes the panel immediately")

    let swap = StickyDeckExpansionPolicy.resizeDecision(from: "idA", to: "idB")
    check(!swap.shouldScheduleShrink, "switching rows never schedules a shrink")
    check(swap.shouldResizeImmediately, "switching rows resizes immediately")

    let unchanged = StickyDeckExpansionPolicy.resizeDecision(from: "idA", to: "idA")
    check(
        !unchanged.shouldScheduleShrink && !unchanged.shouldResizeImmediately,
        "re-selecting the expanded row needs no resize"
    )
}

// Reconcile the expanded id after undo, delete or archive.
do {
    let restored = stickyNotes(count: 1)
    check(
        StickyDeckExpansionPolicy.reconciledExpandedID(
            current: "gone",
            activeNotes: restored,
            selectedID: "note-0"
        ) == "note-0",
        "undoing a last-note delete re-expands the restored note"
    )
    check(
        StickyDeckExpansionPolicy.reconciledExpandedID(
            current: "note-0",
            activeNotes: restored,
            selectedID: nil
        ) == "note-0",
        "a live expanded note survives reconciliation"
    )
    check(
        StickyDeckExpansionPolicy.reconciledExpandedID(
            current: nil,
            activeNotes: restored,
            selectedID: "note-0"
        ) == nil,
        "a collapsed deck stays collapsed during reconciliation"
    )
    check(
        StickyDeckExpansionPolicy.reconciledExpandedID(
            current: "gone",
            activeNotes: restored,
            selectedID: nil
        ) == nil,
        "a removed expanded note with no valid selection collapses"
    )
    check(
        StickyDeckExpansionPolicy.reconciledExpandedID(
            current: "gone",
            activeNotes: [],
            selectedID: nil
        ) == nil,
        "reconciling with no notes returns nil"
    )
}

// A lone untouched blank note reopens expanded.
do {
    var blank = StickyNote()
    blank.id = "blank"
    check(
        StickyDeckExpansionPolicy.shouldExpandOnlyBlankNote([blank]),
        "a lone blank note reopens expanded"
    )
    var written = blank
    written.body = "hello"
    check(
        !StickyDeckExpansionPolicy.shouldExpandOnlyBlankNote([written]),
        "a lone written note reopens as a list"
    )
    check(
        !StickyDeckExpansionPolicy.shouldExpandOnlyBlankNote(stickyNotes(count: 3)),
        "multiple notes reopen as a list"
    )
    check(
        !StickyDeckExpansionPolicy.shouldExpandOnlyBlankNote([]),
        "an empty store is not a lone blank note"
    )
}

// Deleting the last note expands the placeholder even when it was collapsed.
do {
    var placeholder = StickyNote()
    placeholder.id = "placeholder"
    check(
        StickyDeckExpansionPolicy.expandedIDAfterRemoval(
            removedExpandedID: nil,
            nextActiveNotes: [placeholder],
            placeholderID: "placeholder"
        ) == "placeholder",
        "deleting the last collapsed note expands the placeholder"
    )
}

// The shrink gate must clear itself after the timer fires.
do {
    var state = StickyDeckShrinkState()
    check(
        !state.shouldDeferResize(expandedID: nil),
        "no resize is deferred before a shrink is scheduled"
    )
    state.schedule()
    check(
        state.shouldDeferResize(expandedID: nil),
        "a pending shrink defers collapsed-list resizes"
    )
    check(
        !state.shouldDeferResize(expandedID: "n1"),
        "a pending shrink never blocks an expanded deck"
    )
    check(state.complete(), "completing a pending shrink succeeds")
    check(
        !state.shouldDeferResize(expandedID: nil),
        "a completed shrink no longer defers resizes"
    )
    check(!state.complete(), "completing an idle shrink does nothing")
    state.schedule()
    state.cancel()
    check(
        !state.shouldDeferResize(expandedID: nil),
        "cancelling clears the pending shrink"
    )
}

// Reverse exit timing: bottom rows leave first; expanded cards collapse first.
do {
    func close(_ value: TimeInterval) -> Bool {
        abs(value) < 0.0001
    }
    check(
        close(StickyDeckDismissal.startDelay(wasExpanded: false)),
        "collapsed list starts the reverse exit immediately"
    )
    check(
        close(StickyDeckDismissal.startDelay(wasExpanded: true) - 0.26),
        "an expanded card waits for its collapse before exiting"
    )
    check(
        close(StickyDeckDismissal.exitDelay(position: 3, count: 3)),
        "the footer leaves first in the reverse cascade"
    )
    check(
        close(StickyDeckDismissal.exitDelay(position: 2, count: 3) - 0.03),
        "reverse exit staggers from the bottom up"
    )
    check(
        close(StickyDeckDismissal.exitDelay(position: 0, count: 3) - 0.09),
        "the top row leaves last in the reverse cascade"
    )
    check(
        close(StickyDeckDismissal.finishDelay(wasExpanded: false, visibleCount: 3) - 0.27),
        "collapsed exit finishes after the reverse cascade"
    )
    check(
        close(StickyDeckDismissal.finishDelay(wasExpanded: true, visibleCount: 3) - 0.53),
        "expanded exit includes the collapse before the cascade"
    )
}

if #available(macOS 15.0, *) {
    // Accordion deck model and card actions.
    do {
        let model = StickyNotesDeckModel(maxVisibleTabs: 5)
        check(model.expandedNoteID == nil, "deck model starts collapsed")
        check(model.isFinding == false, "deck model starts without the find bar")
        check(model.showOverflow == false, "deck model starts without the overflow picker")
        check(model.isDismissing == false, "deck model starts without a dismissal animation")

        let prefilled = StickyNotesDeckModel(maxVisibleTabs: 5, initialExpandedID: "n1")
        check(prefilled.expandedNoteID == "n1", "deck model can start with an expanded note")

        let actions = StickyNoteCardActions()
        check(actions.onCollapse == nil, "card actions have no collapse closure by default")
        var collapsed = false
        let withCollapse = StickyNoteCardActions(onCollapse: { collapsed = true })
        withCollapse.onCollapse?()
        check(collapsed, "card actions accept a collapse closure")
    }
}

do {
    let preferred = CGPoint(x: 200, y: 300)
    let fallback = CGRect(x: 100, y: 200, width: 360, height: 300)
    let size = CGSize(width: 340, height: 300)
    let reused = StickyNotesDeckLayout.pinnedOrigin(
        preferred: preferred,
        size: size,
        fallbackDeckFrame: fallback,
        existingFrames: [],
        visibleFrame: deckVisible
    )
    check(reused == preferred, "pinned panel reuses an on-screen remembered origin")

    let offscreen = StickyNotesDeckLayout.pinnedOrigin(
        preferred: CGPoint(x: 5000, y: 5000),
        size: size,
        fallbackDeckFrame: fallback,
        existingFrames: [],
        visibleFrame: deckVisible
    )
    check(offscreen == fallback.origin, "pinned panel falls back to the deck origin when remembered position is gone")

    let cascaded = StickyNotesDeckLayout.pinnedOrigin(
        preferred: preferred,
        size: size,
        fallbackDeckFrame: fallback,
        existingFrames: [CGRect(origin: preferred, size: size)],
        visibleFrame: deckVisible
    )
    check(cascaded == CGPoint(x: preferred.x + 24, y: preferred.y - 24), "pinned panels cascade by 24 pt")
}

// MARK: - Sticky Notes v2 Task 1: archive, reorder, undo delete, display prefs, quick capture

// v1 notes.json (no "archived" field) decodes cleanly without a corrupt backup.
do {
    let dir = makeTempDir("sticky-v1-compat")
    let payload = """
    {"version":1,"selectedNoteId":"legacy-1","notes":[{"id":"legacy-1","title":"","body":"old body","color":2,"order":0,"textDirection":"automatic","created":1,"modified":2}]}
    """
    try Data(payload.utf8).write(to: dir.appendingPathComponent("notes.json"), options: .atomic)
    if #available(macOS 15.0, *) {
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        check(store.notes.count == 1, "v1 notes.json decodes one note")
        check(store.notes.first?.archived == false, "missing archived field defaults to false")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        check(
            !files.contains(where: { $0.hasPrefix("notes.corrupt-") }),
            "v1 notes.json is not treated as corrupt"
        )
    }
} catch {
    check(false, "v1 compat setup failed: \(error)")
}

if #available(macOS 15.0, *) {
    // Archive removes from activeNotes, clears pin, and keeps the sole active blank note.
    do {
        let dir = makeTempDir("sticky-archive")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        let first = store.create()
        store.updateBody(id: first.id, body: "first body")
        let second = store.create()
        store.updateBody(id: second.id, body: "second body")
        store.setPinned(true, id: first.id)
        store.setArchived(true, id: first.id)
        check(store.activeNotes.contains(where: { $0.id == first.id }) == false, "archived note leaves activeNotes")
        check(store.archivedNotes.contains(where: { $0.id == first.id }), "archived note enters archivedNotes")
        check(store.pinnedIDs.contains(first.id) == false, "archived note is unpinned")

        let blank = store.create()
        store.setArchived(true, id: second.id)
        check(store.activeNotes.map(\.id) == [blank.id], "only blank note stays active")
        store.cleanupUnusedBlankNote(id: blank.id)
        check(
            store.notes.contains(where: { $0.id == blank.id }),
            "sole active blank note survives while archived notes exist"
        )
    }

    // Drag reorder rewrites order and survives a flush + reload.
    do {
        let dir = makeTempDir("sticky-reorder")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        let a = store.create()
        let b = store.create()
        let c = store.create()
        store.reorderActive(fromID: a.id, toID: c.id)
        check(store.activeNotes.map(\.id) == [a.id, c.id, b.id], "reorder moves grabbed tile to target slot")
        store.flushAll()
        let reloaded = StickyNotesStore(storageDir: dir)
        reloaded.loadIfNeeded()
        check(reloaded.activeNotes.map(\.id) == [a.id, c.id, b.id], "reorder survives reload")
    }

    // Soft delete protects image references and undo removes the auto blank placeholder.
    do {
        let dir = makeTempDir("sticky-undo")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        let note = store.create()
        store.updateBody(id: note.id, body: "![image](noty-img://ABC-123) hello")
        check(store.referencedImageIDs().contains("ABC-123"), "referenced ids include image token")

        store.softDelete(id: note.id, undoWindow: 10, ensureNonEmptyDeck: true)
        check(store.pendingUndo != nil, "soft delete sets pendingUndo")
        check(store.referencedImageIDs().contains("ABC-123"), "pending delete protects its image ids")
        check(store.notes.count == 1, "soft delete of last note creates a placeholder")
        let restored = store.undoDelete()
        check(restored?.id == note.id, "undo restores the deleted note")
        check(store.notes.count == 1, "undo removes the blank placeholder")
        check(store.notes.first?.id == note.id, "restored note is the only note")
        check(store.pendingUndo == nil, "undo clears pendingUndo")

        store.softDelete(id: note.id, undoWindow: 10, ensureNonEmptyDeck: true)
        store.commitPendingDelete()
        check(store.pendingUndo == nil, "commit clears pendingUndo")
        check(
            store.referencedImageIDs().contains("ABC-123") == false,
            "committed delete releases its image ids"
        )
    }

    // Image tokens never leak into the derived title or preview.
    check(
        StickyNote.derivedTitle(from: "![image](noty-img://ABC-123)\nHello") == "Hello",
        "derived title skips image tokens"
    )
    var imageOnly = StickyNote()
    imageOnly.body = "![image|300](noty-img://ABC-123)"
    check(imageOnly.preview.isEmpty, "preview strips sized image tokens")
}

// Quick Capture hotkey + display preferences.
check(
    KeyComboValidator.defaultQuickCaptureCombo.display == "⇧⌘Space",
    "quick capture combo is shift-command-space"
)
check(
    StickyNotesHotKeys.quickCaptureBindingID(for: "sticky-notes") == "sticky-notes#quickCapture",
    "quick capture binding id is namespaced"
)
check(
    StickyNotesHotKeys.toolID(fromQuickCaptureBindingID: "sticky-notes#quickCapture") == "sticky-notes",
    "quick capture binding id round-trips"
)

do {
    let (hkDefaults, hkSuite) = freshDefaults("quick-capture-seed")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    let id = StickyNotesHotKeys.quickCaptureBindingID(for: "sticky-notes")
    hk.seedDefaultQuickCaptureIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: id)?.keyCode == 49, "quick capture seeded keyCode")
    check(hk.binding(for: id)?.modifiers == UInt32(cmdKey | shiftKey), "quick capture seeded modifiers")
    hk.seedDefaultQuickCaptureIfNeeded(firstStickyNotesID: "sticky-notes")
    check(hk.binding(for: id)?.keyCode == 49, "quick capture is seeded only once")

    let (existingDefaults, existingSuite) = freshDefaults("quick-capture-existing")
    defer { existingDefaults.removePersistentDomain(forName: existingSuite) }
    let existingStore = HotKeyStore(defaults: existingDefaults)
    existingStore.setBinding(
        HotKeyBinding(keyCode: 1, modifiers: UInt32(optionKey | cmdKey), savedAt: 1),
        for: id
    )
    existingStore.seedDefaultQuickCaptureIfNeeded(firstStickyNotesID: "sticky-notes")
    check(
        existingStore.binding(for: id)?.keyCode == 1,
        "quick capture seeding does not clobber an existing binding"
    )
}

do {
    let (prefDefaults, prefSuite) = freshDefaults("note-display-prefs")
    defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
    let prefs = ToolPreferences(defaults: prefDefaults)
    check(prefs.noteFontSize == 13.5, "note font size defaults to 13.5")
    check(prefs.noteFontName == "", "note font name defaults to system")
    check(prefs.noteMarkdownEnabled, "note Markdown defaults on")

    prefs.noteFontSize = 5
    check(prefs.noteFontSize == 10, "note font size clamps up to 10")
    prefs.noteFontSize = 30
    check(prefs.noteFontSize == 24, "note font size clamps down to 24")
    prefs.noteFontName = "Menlo-Regular"
    prefs.noteMarkdownEnabled = false

    let reloaded = ToolPreferences(defaults: prefDefaults)
    check(reloaded.noteFontName == "Menlo-Regular", "note font name persists")
    check(reloaded.noteMarkdownEnabled == false, "note Markdown toggle persists")
    check(reloaded.noteFontSize == 24, "note font size persists")
}

check(StickyNotesInk.faces.count >= 1, "at least the system face is available")
check(StickyNotesInk.faces.first?.bodyName == "", "system face is first")
check(
    StickyNotesInk.body(13, fontName: "").pointSize == 13,
    "system font honours point size"
)

// MARK: - Sticky Notes v2 Task 2: image tokens, per-store images, token hiding

do {
    let text = "![image](noty-img://UUID-1) and ![image|320](noty-img://UUID-2)"
    let ns = text as NSString
    let tokens = StickyImageTokenParser.tokens(in: text)
    check(tokens.count == 2, "image token parser finds both tokens")
    check(tokens[0].id == "UUID-1", "plain token id")
    check(tokens[0].width == nil, "plain token has no width")
    check(
        tokens[0].range == ns.range(of: "![image](noty-img://UUID-1)"),
        "plain token range is exact UTF-16 range"
    )
    check(tokens[1].id == "UUID-2", "sized token id")
    check(tokens[1].width == 320, "sized token width")
    check(
        tokens[1].range == ns.range(of: "![image|320](noty-img://UUID-2)"),
        "sized token range is exact UTF-16 range"
    )
    check(StickyImageTokenParser.isValidID("ABC-123"), "safe image id accepted")
    check(StickyImageTokenParser.isValidID("../secret") == false, "path traversal id rejected")
    check(StickyImageTokenParser.isValidID("a/b") == false, "slash id rejected")
    check(StickyImageTokenParser.isValidID("") == false, "empty id rejected")
    check(
        StickyImageTokenParser.strippingTokens(from: text) == " and ",
        "stripping removes both image tokens"
    )
}

do {
    let dir = makeTempDir("sticky-image-store")
    let store = StickyImageStore.shared(for: dir)
    let imagesDir = dir.appendingPathComponent("images", isDirectory: true)
    check(
        !FileManager.default.fileExists(atPath: imagesDir.path),
        "images directory is not created until a save happens"
    )
    check(store.image(id: "../secret") == nil, "traversal id cannot be read")
    check(store.image(id: "a/b") == nil, "slash id cannot be read")
    check(store.image(id: "") == nil, "empty id cannot be read")

    let image = NSImage(size: NSSize(width: 4, height: 4))
    image.lockFocus()
    NSColor.red.setFill()
    NSRect(x: 0, y: 0, width: 4, height: 4).fill()
    image.unlockFocus()

    let firstID = store.save(image: image)
    check(firstID != nil, "valid image saves")
    check(FileManager.default.fileExists(atPath: imagesDir.path), "saving creates the images directory")
    check(store.image(id: firstID ?? "") != nil, "saved image reloads")

    let secondID = store.save(image: image)
    check(secondID != nil, "second image saves")
    let firstURL = store.fileURLIfExists(id: firstID ?? "")
    let secondURL = store.fileURLIfExists(id: secondID ?? "")
    check(firstURL != nil && secondURL != nil, "saved files exist")
    store.removeOrphans(keeping: [firstID ?? ""])
    check(
        firstURL.map { FileManager.default.fileExists(atPath: $0.path) } == true,
        "orphan sweep keeps referenced image"
    )
    check(
        secondURL.map { FileManager.default.fileExists(atPath: $0.path) } == false,
        "orphan sweep removes unreferenced image"
    )
}

// A corrupt notes.json must never trigger orphan cleanup.
do {
    let dir = makeTempDir("sticky-image-corrupt")
    let imageStore = StickyImageStore.shared(for: dir)
    let image = NSImage(size: NSSize(width: 2, height: 2))
    image.lockFocus()
    NSColor.blue.setFill()
    NSRect(x: 0, y: 0, width: 2, height: 2).fill()
    image.unlockFocus()
    let id = imageStore.save(image: image)!
    let file = imageStore.fileURLIfExists(id: id)!
    try Data("not-json".utf8).write(to: dir.appendingPathComponent("notes.json"), options: .atomic)
    if #available(macOS 15.0, *) {
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()
        check(store.didLoadCleanly == false, "corrupt load is flagged as unclean")
        check(
            FileManager.default.fileExists(atPath: file.path),
            "corrupt load preserves existing images"
        )
    }
} catch {
    check(false, "corrupt image setup failed: \(error)")
}

// Image tokens stay hidden even when Markdown styling is off, and are never
// turned into links when it is on.
do {
    let (view, storage) = makeStyleTextView("![image](noty-img://ABC-123)")
    EditorStyleEngine.apply(
        to: view,
        ranges: [NSRange(location: 0, length: storage.length)],
        revealing: nil,
        ink: .black,
        size: 13,
        markdownEnabled: false,
        textDirection: .automatic,
        bodyFont: { .systemFont(ofSize: $0) },
        isCompletedTask: { _ in false }
    )
    check(
        storage.attribute(.notyHidden, at: 0, effectiveRange: nil) != nil,
        "image token is hidden with Markdown off"
    )
}
do {
    let text = "![image](noty-img://ABC-123)"
    let (view, storage) = makeStyleTextView(text)
    let active = EditorStyleEngine.lineRange(containing: 0, in: storage.mutableString)
    EditorStyleEngine.apply(
        to: view,
        ranges: [NSRange(location: 0, length: storage.length)],
        revealing: active,
        ink: .black,
        size: 13,
        markdownEnabled: true,
        textDirection: .automatic,
        bodyFont: { .systemFont(ofSize: $0) },
        isCompletedTask: { _ in false }
    )
    check(
        storage.attribute(.notyHidden, at: 0, effectiveRange: nil) != nil,
        "image token stays hidden even on the active line"
    )
    let label = (text as NSString).range(of: "image").location
    check(
        storage.attribute(.underlineStyle, at: label, effectiveRange: nil) == nil,
        "image token does not get link underline"
    )
    check(
        storage.attribute(.link, at: label, effectiveRange: nil) == nil,
        "image token does not become a link"
    )
}

// MARK: - Sticky Notes v2 Task 3: save status and shortcut resolver

let statusNow: TimeInterval = 1_000_000
check(
    StickySaveStatus.text(isSaving: true, modified: statusNow - 5, now: statusNow) == "正在保存…",
    "saving status shows the saving label"
)
check(
    StickySaveStatus.text(isSaving: false, modified: statusNow - 15, now: statusNow) == "刚刚保存",
    "recent save shows the just-now label"
)
check(
    StickySaveStatus.text(isSaving: false, modified: statusNow - 180, now: statusNow).contains("3"),
    "older save shows elapsed minutes"
)

func resolveShortcut(
    _ key: String,
    keyCode: UInt16 = 0,
    _ flags: NSEvent.ModifierFlags
) -> StickyNoteShortcutAction? {
    StickyNoteShortcutAction.resolve(key: key, keyCode: keyCode, modifiers: flags)
}

let cmd: NSEvent.ModifierFlags = [.command]
check(resolveShortcut("b", cmd) == .bold, "command-B is bold")
check(resolveShortcut("i", cmd) == .italic, "command-I is italic")
check(resolveShortcut("e", cmd) == .code, "command-E is inline code")
check(resolveShortcut("l", cmd) == .link, "command-L is link")
check(resolveShortcut("t", cmd) == .toggleTask, "command-T toggles task")
check(resolveShortcut("f", cmd) == .find, "command-F is find")
check(resolveShortcut(".", cmd) == .cycleColor, "command-period cycles color")
check(resolveShortcut("p", cmd) == .togglePin, "command-P toggles pin")
check(resolveShortcut("n", cmd) == .newNote, "command-N creates a note")
check(resolveShortcut("w", cmd) == .close, "command-W closes")
check(resolveShortcut("", keyCode: 51, cmd) == .deleteNote, "command-delete deletes the note")
check(resolveShortcut("a", [.command, .shift]) == .archiveNote, "shift-command-A archives")
check(resolveShortcut("a", [.command, .option]) == .openLibrary, "option-command-A opens the library")
check(resolveShortcut("=", [.control]) == .biggerText, "control-equals enlarges text")
check(resolveShortcut("+", [.control]) == .biggerText, "control-plus enlarges text")
check(resolveShortcut("-", [.control]) == .smallerText, "control-minus shrinks text")

check(resolveShortcut("a", cmd) == nil, "plain command-A is never hijacked")
check(resolveShortcut("c", cmd) == nil, "plain command-C is never hijacked")
check(resolveShortcut("v", cmd) == nil, "plain command-V is never hijacked")
check(resolveShortcut("z", cmd) == nil, "plain command-Z is never hijacked")
check(resolveShortcut("z", [.command, .shift]) == nil, "shift-command-Z is never hijacked")

check(StickyNoteShortcutAction.bold.isEditorOnly, "bold is editor-only")
check(StickyNoteShortcutAction.deleteNote.isEditorOnly, "delete-note is editor-only")
check(StickyNoteShortcutAction.togglePin.isEditorOnly == false, "pin is card-level")
check(StickyNoteShortcutAction.archiveNote.isEditorOnly == false, "archive is card-level")
check(StickyNoteShortcutAction.openLibrary.isEditorOnly == false, "library is card-level")

// MARK: - Sticky Notes v2 Task 4: library search and preview placement

var searchChinese = StickyNote()
searchChinese.title = "购物清单"
searchChinese.body = "牛奶\n☐ Eggs"
var searchImage = StickyNote()
searchImage.title = "Image Only"
searchImage.body = "![image](noty-img://UUID-XYZ)"
var searchPlain = StickyNote()
searchPlain.body = "Second note"

let searchable = [searchChinese, searchImage, searchPlain]
check(
    StickyNoteSearch.filter(searchable, query: "购物").map(\.id) == [searchChinese.id],
    "search matches Chinese titles"
)
check(
    StickyNoteSearch.filter(searchable, query: "eggs").map(\.id) == [searchChinese.id],
    "search matches body case-insensitively"
)
check(
    StickyNoteSearch.filter(searchable, query: "noty-img").isEmpty,
    "search never matches raw image scheme"
)
check(
    StickyNoteSearch.filter(searchable, query: "UUID-XYZ").isEmpty,
    "search never matches image UUIDs"
)
check(
    StickyNoteSearch.filter(searchable, query: "   ").count == searchable.count,
    "whitespace query returns every note"
)

// MARK: - Sticky Notes v2 Task 5: Quick Capture routing logic

if #available(macOS 15.0, *) {
    do {
        let dir = makeTempDir("quick-capture-logic")
        let store = StickyNotesStore(storageDir: dir)
        store.loadIfNeeded()

        check(
            StickyQuickCaptureLogic.apply(
                text: "   ", intoTargetID: nil, store: store
            ) == nil,
            "blank quick capture creates nothing"
        )
        check(store.notes.isEmpty, "blank quick capture leaves the store empty")

        let created = StickyQuickCaptureLogic.apply(
            text: "Buy milk", intoTargetID: nil, store: store
        )
        check(created?.body == "Buy milk", "quick capture creates the note body")
        check(created?.color == 0, "quick capture starts on the first colour")
        check(created?.archived == false, "quick capture creates an active note")

        if let existing = created {
            let appended = StickyQuickCaptureLogic.apply(
                text: "Eggs", intoTargetID: existing.id, store: store
            )
            check(appended?.body == "Buy milk\nEggs", "quick capture appends on a new line")

            store.setArchived(true, id: existing.id)
            let rescued = StickyQuickCaptureLogic.apply(
                text: "Into archived", intoTargetID: existing.id, store: store
            )
            check(rescued != nil, "quick capture on an archived note still saves")
            check(rescued?.id != existing.id, "archived target gets a new note")
            check(rescued?.body == "Into archived", "archived target is not appended to")
            check(
                store.activeNotes.contains(where: { $0.id == rescued?.id }),
                "rescued capture is an active note"
            )
        } else {
            check(false, "quick capture create failed")
        }

        let before = store.notes.count
        let fallback = StickyQuickCaptureLogic.apply(
            text: "Fallback", intoTargetID: "deleted-id", store: store
        )
        check(fallback != nil, "missing target still saves the text")
        check(store.notes.count == before + 1, "missing target creates one new note")
        check(
            store.activeNotes.contains(where: { $0.id == fallback?.id }),
            "fallback capture is active"
        )
    }
}

// MARK: - Final review fixes

// Orphan cleanup must only touch regular image files the app itself named
// (UUIDs). A user folder called `images/` may contain unrelated files.
do {
    let dir = makeTempDir("sticky-image-orphan-safety")
    let store = StickyImageStore.shared(for: dir)
    let imagesDir = dir.appendingPathComponent("images", isDirectory: true)
    let image = NSImage(size: NSSize(width: 2, height: 2))
    image.lockFocus()
    NSColor.green.setFill()
    NSRect(x: 0, y: 0, width: 2, height: 2).fill()
    image.unlockFocus()

    let keptID = store.save(image: image)!
    let orphanID = store.save(image: image)!
    let foreignImage = imagesDir.appendingPathComponent("IMG-1234.jpg")
    try Data([0xFF, 0xD8]).write(to: foreignImage)
    let textFile = imagesDir.appendingPathComponent("report.txt")
    try Data("keep".utf8).write(to: textFile)
    let subdir = imagesDir.appendingPathComponent("2024-06", isDirectory: true)
    try FileManager.default.createDirectory(at: subdir, withIntermediateDirectories: true)

    store.removeOrphans(keeping: [keptID])
    check(
        FileManager.default.fileExists(atPath: foreignImage.path),
        "non-UUID image file survives orphan cleanup"
    )
    check(
        FileManager.default.fileExists(atPath: textFile.path),
        "non-image file survives orphan cleanup"
    )
    check(
        FileManager.default.fileExists(atPath: subdir.path),
        "subdirectory survives orphan cleanup"
    )
    check(store.image(id: orphanID) == nil, "UUID-named orphan is removed")
}

// Editing policy: archived/read-only cards must reject body and card mutations.
check(
    StickyNoteEditPolicy.canHandleEditorAction(isEditable: true, isFirstResponder: true),
    "editable editor with focus handles editor actions"
)
check(
    StickyNoteEditPolicy.canHandleEditorAction(isEditable: false, isFirstResponder: true) == false,
    "read-only editor rejects editor actions"
)
check(
    StickyNoteEditPolicy.canHandleEditorAction(isEditable: true, isFirstResponder: false) == false,
    "unfocused editor rejects editor actions"
)
check(
    StickyNoteEditPolicy.allowsCardMutation(isReadOnly: false),
    "active card allows mutations"
)
check(
    StickyNoteEditPolicy.allowsCardMutation(isReadOnly: true) == false,
    "read-only card rejects mutations"
)

if #available(macOS 15.0, *) {
    var activeNote = StickyNote()
    activeNote.archived = false
    var archivedNote = StickyNote()
    archivedNote.archived = true

    check(
        PinnedNoteManager.shouldDismiss(panelID: "n", note: activeNote, pendingUndoID: nil) == false,
        "active pinned note keeps its panel"
    )
    check(
        PinnedNoteManager.shouldDismiss(panelID: "n", note: archivedNote, pendingUndoID: nil),
        "archived pinned note dismisses its panel"
    )
    check(
        PinnedNoteManager.shouldDismiss(panelID: "n", note: nil, pendingUndoID: "n") == false,
        "pending-undo delete keeps the pinned panel for undo"
    )
    check(
        PinnedNoteManager.shouldDismiss(panelID: "n", note: nil, pendingUndoID: "other"),
        "committed delete dismisses the pinned panel"
    )
}

check(
    StickyOverlayLevels.pinnedAbove(.floating).rawValue > NSWindow.Level.floating.rawValue,
    "pinned panels can be raised above a floating library"
)

// MARK: - Sticky Notes v2 minors: insertion padding, caret parking, Esc policy

do {
    let token = "![image](noty-img://ABC)"
    let text = "hello world" as NSString
    let mid = NSRange(location: 5, length: 0)
    check(
        StickyImageEditing.paddedInsertion(tokens: token, in: text, replacing: mid)
            == "\n" + token + "\n",
        "mid-line image insertion is padded on both sides"
    )
    check(
        StickyImageEditing.paddedInsertion(
            tokens: token, in: text, replacing: NSRange(location: 0, length: 0)
        ) == token + "\n",
        "line-start image insertion only pads after"
    )
    check(
        StickyImageEditing.paddedInsertion(
            tokens: token, in: text, replacing: NSRange(location: text.length, length: 0)
        ) == "\n" + token,
        "EOF image insertion only pads before"
    )
    check(
        StickyImageEditing.paddedInsertion(
            tokens: token, in: "" as NSString, replacing: NSRange(location: 0, length: 0)
        ) == token,
        "empty note image insertion has no padding"
    )
    check(
        StickyImageEditing.paddedInsertion(
            tokens: token, in: text, replacing: NSRange(location: 0, length: text.length)
        ) == token,
        "replacing the whole line needs no padding"
    )
}

do {
    let token = "![image](noty-img://ABC)"
    let tokenRange = NSRange(location: 0, length: (token as NSString).length)
    let withNewline = (token + "\n") as NSString
    check(
        StickyImageEditing.isParked(
            caret: NSMaxRange(tokenRange) + 1,
            tokenRange: tokenRange,
            text: withNewline
        ),
        "caret after a trailing newline belongs to the image"
    )
    let eof = token as NSString
    check(
        StickyImageEditing.isParked(
            caret: NSMaxRange(tokenRange), tokenRange: tokenRange, text: eof
        ),
        "caret at EOF belongs to the image"
    )
    check(
        StickyImageEditing.isParked(
            caret: NSMaxRange(tokenRange) + 1, tokenRange: tokenRange, text: eof
        ) == false,
        "caret past EOF does not belong to the image"
    )
}

check(
    PinnedEscapePolicy.action(isFinding: true) == .closeFind,
    "pinned Esc closes the find bar first"
)
check(
    PinnedEscapePolicy.action(isFinding: false) == .dismiss,
    "pinned Esc dismisses when no find bar is open"
)

// MARK: - Clipboard Task 1: icon keys, config seed, prefs, hotkey

check(ToolIconKey.known.contains("maccy"), "known icon list contains maccy")
check(ToolIconKey.known.contains("clipboard"), "known icon list contains clipboard")
check(ToolIconKey.sfSymbol(for: "maccy") == "doc.on.clipboard", "maccy icon maps to clipboard symbol")
check(ToolIconKey.sfSymbol(for: "clipboard") == "doc.on.clipboard", "clipboard icon maps to clipboard symbol")

// One-time default clipboard config, including for existing quick-access/sticky users.
do {
    let (seedDefaults, seedSuite) = freshDefaults("clipboard-config-seed")
    defer { seedDefaults.removePersistentDomain(forName: seedSuite) }
    let toolsDir = makeTempDir("clipboard-tools")
    let clipboardDir = makeTempDir("clipboard-store-dir")
    let quick = #"{"schemaVersion":1,"id":"quick-access","type":"fileMenu","title":"Quick","config":{"root":"~"}}"#
    try quick.write(to: toolsDir.appendingPathComponent("quick-access.json"), atomically: true, encoding: .utf8)
    let sticky = #"{"schemaVersion":1,"id":"sticky-notes","type":"stickyNotes","icon":"noty","config":{}}"#
    try sticky.write(to: toolsDir.appendingPathComponent("sticky-notes.json"), atomically: true, encoding: .utf8)

    ToolConfigLoader.ensureDefaultClipboardIfNeeded(
        toolsDirectory: toolsDir,
        clipboardDirectory: clipboardDir,
        defaults: seedDefaults
    )
    let clipboardURL = toolsDir.appendingPathComponent("clipboard.json")
    check(FileManager.default.fileExists(atPath: clipboardURL.path), "default clipboard.json is created")
    do {
        let config = try ToolConfigLoader.parse(
            data: Data(contentsOf: clipboardURL),
            filename: "clipboard.json",
            sourceURL: clipboardURL
        )
        check(config.type == "clipboard", "default clipboard config type")
        check(config.id == "clipboard", "default clipboard config id")
        check(config.iconKey == "maccy", "default clipboard config icon")
        check(config.order == 20, "default clipboard config order")
        check(config.options["storageDir"] as? String == clipboardDir.path, "default clipboard storageDir")
        check(config.options["maxItems"] as? Int == 200, "default clipboard maxItems")
        check(config.options["pasteByDefault"] as? Bool == false, "default clipboard pasteByDefault")
        check(config.options["searchMode"] as? String == "mixed", "default clipboard searchMode")
        check(seedDefaults.bool(forKey: "KuroCat.DefaultClipboardSeeded"), "clipboard seed flag set")
    } catch {
        check(false, "default clipboard config should parse: \(error)")
    }

    try FileManager.default.removeItem(at: clipboardURL)
    ToolConfigLoader.ensureDefaultClipboardIfNeeded(
        toolsDirectory: toolsDir,
        clipboardDirectory: clipboardDir,
        defaults: seedDefaults
    )
    check(!FileManager.default.fileExists(atPath: clipboardURL.path), "deleted clipboard config is not recreated")
} catch {
    check(false, "clipboard config seed setup failed: \(error)")
}

// Unsupported clipboard configs are silently skipped on macOS < 14.
do {
    let dir = makeTempDir("ignore-clipboard-type")
    let text = #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","title":"Clipboard","icon":"maccy","order":20,"config":{}}"#
    try text.write(to: dir.appendingPathComponent("clipboard.json"), atomically: true, encoding: .utf8)
    let registry = ToolRegistry(directory: dir)
    registry.ignoreUnsupportedType("clipboard")
    registry.reload()
    check(registry.tools.isEmpty, "ignored clipboard type produces no tools")
    check(registry.issues.isEmpty, "ignored clipboard type produces no issues")
} catch {
    check(false, "ignored clipboard type setup failed: \(error)")
}

// Legacy ToolPreferences JSON survives and gains clipboard overrides.
do {
    let (prefDefaults, prefSuite) = freshDefaults("clipboard-legacy-overrides")
    defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
    let legacy = Data(#"{"showHidden":{"a":true},"sort":{"a":"name"},"defaultColor":{"b":"sky"}}"#.utf8)
    prefDefaults.set(legacy, forKey: "KuroCat.ToolOverrides")
    let legacyPrefs = ToolPreferences(defaults: prefDefaults)
    check(legacyPrefs.showHidden(for: "a", fallback: false), "legacy showHidden survives clipboard keys")
    check(legacyPrefs.sort(for: "a", fallback: .foldersFirst) == .name, "legacy sort survives clipboard keys")
    check(legacyPrefs.pasteByDefault(for: "clipboard", fallback: false) == false, "pasteByDefault falls back")
    check(legacyPrefs.clipboardMaxItems(for: "clipboard", fallback: 200) == 200, "clipboardMaxItems falls back")
    check(legacyPrefs.clipboardSearchMode(for: "clipboard", fallback: "mixed") == "mixed", "clipboardSearchMode falls back")

    legacyPrefs.setPasteByDefault(true, for: "clipboard")
    legacyPrefs.setClipboardMaxItems(500, for: "clipboard")
    legacyPrefs.setClipboardSearchMode("fuzzy", for: "clipboard")
    check(legacyPrefs.pasteByDefault(for: "clipboard", fallback: false), "pasteByDefault persists")
    check(legacyPrefs.clipboardMaxItems(for: "clipboard", fallback: 200) == 500, "clipboardMaxItems persists")
    check(legacyPrefs.clipboardSearchMode(for: "clipboard", fallback: "mixed") == "fuzzy", "clipboardSearchMode persists")
    check(legacyPrefs.showHidden(for: "a", fallback: false), "showHidden survives clipboard writes")
    check(legacyPrefs.sort(for: "a", fallback: .foldersFirst) == .name, "sort survives clipboard writes")

    let reloaded = ToolPreferences(defaults: prefDefaults)
    check(reloaded.pasteByDefault(for: "clipboard", fallback: false), "pasteByDefault survives reload")
    check(reloaded.clipboardMaxItems(for: "clipboard", fallback: 200) == 500, "clipboardMaxItems survives reload")
    check(reloaded.clipboardSearchMode(for: "clipboard", fallback: "mixed") == "fuzzy", "clipboardSearchMode survives reload")

    check(legacyPrefs.clipboardWindowSize == CGSize(width: 360, height: 440), "clipboard window size default")
    legacyPrefs.setClipboardWindowSize(CGSize(width: 50, height: 900))
    check(legacyPrefs.clipboardWindowSize == CGSize(width: 280, height: 800), "clipboard window size clamps")
    legacyPrefs.setClipboardWindowSize(CGSize(width: 400, height: 480))
    check(legacyPrefs.clipboardWindowSize == CGSize(width: 400, height: 480), "clipboard window size persists")
    check(legacyPrefs.clipboardPreviewWidth == 300, "clipboard preview width default")
    legacyPrefs.setClipboardPreviewWidth(100)
    check(legacyPrefs.clipboardPreviewWidth == 220, "clipboard preview width clamps")
    legacyPrefs.setClipboardPreviewWidth(360)
    check(legacyPrefs.clipboardPreviewWidth == 360, "clipboard preview width persists")
}

// Clipboard sort/pin/clear-alert overrides.
do {
    let (clipPrefsDefaults, clipPrefsSuite) = freshDefaults("clipboard-parity-prefs")
    defer { clipPrefsDefaults.removePersistentDomain(forName: clipPrefsSuite) }
    let clipPrefs = ToolPreferences(defaults: clipPrefsDefaults)
    check(
        clipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "lastCopiedAt",
        "sort fallback"
    )
    clipPrefs.setClipboardSortBy("numberOfCopies", for: "clip")
    check(
        clipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "numberOfCopies",
        "sort override"
    )
    clipPrefs.setClipboardPinTo("bottom", for: "clip")
    check(clipPrefs.clipboardPinTo(for: "clip", fallback: "top") == "bottom", "pin override")
    clipPrefs.setClipboardSuppressClearAlert(true, for: "clip")
    check(
        clipPrefs.clipboardSuppressClearAlert(for: "clip", fallback: false),
        "clear suppression override"
    )

    let legacy = Data(
        #"{"showHidden":{"a":true},"sort":{"a":"name"},"defaultColor":{"b":"sky"}}"#.utf8
    )
    clipPrefsDefaults.set(legacy, forKey: "KuroCat.ToolOverrides")
    let legacyClipPrefs = ToolPreferences(defaults: clipPrefsDefaults)
    check(
        legacyClipPrefs.showHidden(for: "a", fallback: false),
        "legacy overrides survive new clipboard keys"
    )
    check(
        legacyClipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "lastCopiedAt",
        "new sort key falls back"
    )
    check(
        legacyClipPrefs.clipboardPinTo(for: "clip", fallback: "top") == "top",
        "new pin key falls back"
    )
    check(
        legacyClipPrefs.clipboardSuppressClearAlert(for: "clip", fallback: false) == false,
        "new clear-alert key falls back"
    )
}

// Default clipboard shortcut and seeding.
check(
    KeyComboValidator.defaultClipboardCombo
        == KeyCombo(keyCode: 9, carbonModifiers: UInt32(controlKey | shiftKey)),
    "default clipboard combo is control-shift-V"
)
check(KeyComboValidator.defaultClipboardCombo.display == "⌃⇧V", "default clipboard combo display")

do {
    let (hkDefaults, hkSuite) = freshDefaults("clipboard-hotkey")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.seedDefaultIfNeeded(firstFileMenuID: "file-menu")
    hk.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: "sticky-notes")
    hk.seedDefaultClipboardIfNeeded(firstClipboardID: "clipboard")
    check(hk.binding(for: "clipboard")?.keyCode == 9, "clipboard hotkey seeded keyCode")
    check(hk.binding(for: "clipboard")?.modifiers == UInt32(controlKey | shiftKey), "clipboard hotkey seeded modifiers")
    check(hk.binding(for: "file-menu")?.keyCode == 6, "file menu hotkey is untouched")
    check(hk.binding(for: "sticky-notes")?.keyCode == 7, "sticky hotkey is untouched")
    hk.setBinding(nil, for: "clipboard")
    hk.seedDefaultClipboardIfNeeded(firstClipboardID: "clipboard")
    check(hk.binding(for: "clipboard") == nil, "clipboard hotkey is not re-seeded after clear")
}

do {
    let (hkDefaults, hkSuite) = freshDefaults("clipboard-hotkey-occupied")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.setBinding(
        HotKeyBinding(keyCode: 9, modifiers: UInt32(controlKey | shiftKey), savedAt: 1),
        for: "other-tool"
    )
    hk.seedDefaultClipboardIfNeeded(firstClipboardID: "clipboard")
    check(hk.binding(for: "clipboard") == nil, "clipboard hotkey does not steal an occupied combo")
    check(hk.binding(for: "other-tool") != nil, "occupied clipboard combo keeps its owner")
}

do {
    let (hkDefaults, hkSuite) = freshDefaults("clipboard-hotkey-existing")
    defer { hkDefaults.removePersistentDomain(forName: hkSuite) }
    let hk = HotKeyStore(defaults: hkDefaults)
    hk.setBinding(
        HotKeyBinding(keyCode: 1, modifiers: UInt32(cmdKey | shiftKey), savedAt: 1),
        for: "clipboard"
    )
    hk.seedDefaultClipboardIfNeeded(firstClipboardID: "clipboard")
    check(hk.binding(for: "clipboard")?.keyCode == 1, "clipboard hotkey does not clobber an existing binding")
}

// MARK: - Clipboard Task 2: options, image normalization, store, search, color

if #available(macOS 14.0, *) {
    func clipboardConfig(_ configJSON: String = "{}") throws -> ToolConfig {
        try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","icon":"maccy","config":\#(configJSON)}"#,
            filename: "clipboard.json",
            base: optionsBase
        )
    }

    do {
        let options = try ClipboardOptions.parse(try clipboardConfig())
        check(
            options.storageDir.standardizedFileURL.path
                == ToolConfigLoader.clipboardDirectory().standardizedFileURL.path,
            "clipboard storageDir defaults to KuroCat clipboard directory"
        )
        check(options.maxItems == 200, "clipboard maxItems defaults 200")
        check(options.pasteByDefault == false, "clipboard pasteByDefault defaults false")
        check(options.searchMode == .mixed, "clipboard searchMode defaults mixed")
        check(options.sortBy == .lastCopiedAt, "clipboard sortBy defaults lastCopiedAt")
        check(options.pinTo == .top, "clipboard pinTo defaults top")
    } catch {
        check(false, "clipboard options defaults failed: \(error)")
    }

    do {
        let low = try ClipboardOptions.parse(try clipboardConfig(#"{"maxItems":5}"#))
        check(low.maxItems == 20, "clipboard maxItems clamps up to 20")
        let high = try ClipboardOptions.parse(try clipboardConfig(#"{"maxItems":900}"#))
        check(high.maxItems == 500, "clipboard maxItems clamps down to 500")
        let unknown = try ClipboardOptions.parse(try clipboardConfig(
            #"{"searchMode":"weird","sortBy":"weird","pinTo":"weird","pasteByDefault":true}"#
        ))
        check(unknown.searchMode == .mixed, "unknown clipboard searchMode falls back")
        check(unknown.sortBy == .lastCopiedAt, "unknown clipboard sortBy falls back")
        check(unknown.pinTo == .top, "unknown clipboard pinTo falls back")
        check(unknown.pasteByDefault, "clipboard pasteByDefault parses true")
    } catch {
        check(false, "clipboard options values failed: \(error)")
    }

    do {
        _ = try ClipboardOptions.parse(try clipboardConfig(#"{"storageDir":"relative/clipboard"}"#))
        check(false, "relative clipboard storageDir should throw")
    } catch let ToolConfigError.invalid(message) {
        check(message.contains("storageDir"), "relative clipboard storageDir reports a reason")
    } catch {
        check(false, "relative clipboard storageDir unexpected error: \(error)")
    }

    // Image normalization: Retina TIFF + PNG dedupe, TIFF transcode, 20 MB cap.
    do {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let tiff = Data(repeating: 0x11, count: 10)
        let normalized = ClipboardImageNormalization.normalize([
            ClipboardCapturedContent(type: "public.png", data: png),
            ClipboardCapturedContent(type: "public.tiff", data: tiff)
        ], tiffToPNG: { _ in nil })
        check(normalized.count == 1, "redundant tiff is dropped when png is present")
        check(normalized.first?.type == "public.png", "png survives tiff dedupe")

        let bigTiff = Data(repeating: 0x22, count: ClipboardImageNormalization.tiffTranscodeThresholdBytes + 1)
        let transcoded = ClipboardImageNormalization.normalize([
            ClipboardCapturedContent(type: "public.tiff", data: bigTiff)
        ], tiffToPNG: { _ in png })
        check(transcoded.count == 1 && transcoded.first?.type == "public.png", "large tiff-only copy transcodes to png")

        let smallTiff = Data(repeating: 0x33, count: 16)
        let keptTiff = ClipboardImageNormalization.normalize([
            ClipboardCapturedContent(type: "public.tiff", data: smallTiff)
        ], tiffToPNG: { _ in png })
        check(keptTiff.count == 1 && keptTiff.first?.type == "public.tiff", "small tiff-only copy is kept as tiff")

        let oversized = Data(repeating: 0x44, count: ClipboardImageNormalization.maximumItemBytes + 1)
        let clipped = ClipboardImageNormalization.normalize([
            ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("hello".utf8)),
            ClipboardCapturedContent(type: "public.png", data: oversized)
        ], tiffToPNG: { _ in nil })
        check(clipped.count == 1 && clipped.first?.type == "public.utf8-plain-text", "oversized blob is dropped but text survives")

        let imageOnly = ClipboardImageNormalization.normalize([
            ClipboardCapturedContent(type: "public.png", data: oversized)
        ], tiffToPNG: { _ in nil })
        check(imageOnly.isEmpty, "oversized image-only copy is skipped")
    }

    // Store: inline text, blob dedupe, copy counting, persistence.
    do {
        let dir = makeTempDir("clipboard-store")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        check(store.items.isEmpty, "clipboard store starts empty")

        let text = ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("hello".utf8))
        let first = store.add(captured: [text], application: "com.apple.Terminal", maxItems: 200)
        check(first != nil, "text copy is stored")
        check(store.items.count == 1, "one text item stored")
        check(first?.contents.first?.text == "hello", "short text is stored inline")
        check(first?.contents.first?.blob == nil, "short text has no blob")
        check(first?.application == "com.apple.Terminal", "application bundle is stored")

        let duplicate = store.add(captured: [text], application: "com.apple.Terminal", maxItems: 200)
        check(store.items.count == 1, "duplicate text copy does not insert a second item")
        check(duplicate?.numberOfCopies == 2, "duplicate text copy increments copies")
        check(first?.lastCopiedAt ?? .distantPast >= first?.firstCopiedAt ?? .distantFuture, "duplicate updates lastCopiedAt")

        let png = ClipboardCapturedContent(type: "public.png", data: Data([1, 2, 3, 4]))
        let imageItem = store.add(captured: [png], application: nil, maxItems: 200)
        check(imageItem?.contents.first?.blob != nil, "image is stored as a blob")
        check(imageItem?.contents.first?.byteCount == 4, "blob byte count is recorded")
        let blobFiles = (try? FileManager.default.contentsOfDirectory(
            atPath: dir.appendingPathComponent("blobs").path
        )) ?? []
        check(blobFiles.contains(where: { $0.hasSuffix(".png") }), "png blob file is written")
        check(blobFiles.count == 1, "one png blob written")

        let sameImage = store.add(captured: [png], application: nil, maxItems: 200)
        check(sameImage?.id == imageItem?.id, "identical image deduplicates to the same item")
        let blobFilesAfter = (try? FileManager.default.contentsOfDirectory(
            atPath: dir.appendingPathComponent("blobs").path
        )) ?? []
        check(blobFilesAfter.count == 1, "identical image reuses its blob")

        check(ClipboardStore.shared(for: dir) === store, "shared store is reused per directory")
        store.flush()
        let persisted = (try? JSONSerialization.jsonObject(
            with: Data(contentsOf: dir.appendingPathComponent("history.json"))
        )) as? [String: Any]
        check((persisted?["items"] as? [Any])?.count == 2, "store persists both items to history.json")
        check((persisted?["version"] as? Int) == 1, "history.json uses version 1")
    }

    // Toast multicast: every registered store handler hears corruption.
    do {
        let corruptDir = makeTempDir("clipboard-toast")
        try Data("not json".utf8).write(to: corruptDir.appendingPathComponent("history.json"))
        let toastStore = ClipboardStore.shared(for: corruptDir)
        var first = 0
        var second = 0
        let firstToken = toastStore.addToastHandler { _ in first += 1 }
        _ = toastStore.addToastHandler { _ in second += 1 }
        toastStore.loadIfNeeded()
        check(first == 1 && second == 1, "every store toast handler receives corruption notice")
        toastStore.removeToastHandler(firstToken)

        let silentDir = makeTempDir("clipboard-toast-removed")
        try Data("not json".utf8).write(to: silentDir.appendingPathComponent("history.json"))
        let silentStore = ClipboardStore.shared(for: silentDir)
        var removedCount = 0
        let removedToken = silentStore.addToastHandler { _ in removedCount += 1 }
        silentStore.removeToastHandler(removedToken)
        silentStore.loadIfNeeded()
        check(removedCount == 0, "removed toast handler is not called")
    }

    // Pinning: valid letters, stable item-id pinOrder, unpin recycling.
    do {
        let dir = makeTempDir("clipboard-pins")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let a = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("a".utf8))],
            application: nil,
            maxItems: 200
        )!
        let b = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("b".utf8))],
            application: nil,
            maxItems: 200
        )!
        let pinA = store.togglePin(id: a.id)
        check(pinA != nil && ClipboardHistoryItem.supportedPins.contains(pinA!), "pin assigns a supported letter")
        check(store.pinOrder == [a.id], "pinOrder records the item id")
        let pinB = store.togglePin(id: b.id)
        check(pinB != nil && pinB != pinA, "second pin uses a different letter")
        check(store.pinOrder == [a.id, b.id], "pinOrder appends in pin order")

        check(store.togglePin(id: a.id) == nil, "unpin returns nil")
        check(store.pinOrder == [b.id], "unpin removes only that item id")
        let repinned = store.togglePin(id: a.id)
        check(repinned != nil, "repin assigns a letter again")
        check(store.pinOrder == [b.id, a.id], "repin appends without shifting other pins")
        check(store.items.first(where: { $0.id == b.id })?.pin == pinB, "other pinned item keeps its letter")
    }

    // Non-destructive maxItems reduction, eviction, and orphan blob GC.
    do {
        let dir = makeTempDir("clipboard-evict")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let pinnedPNG = ClipboardCapturedContent(type: "public.png", data: Data([9, 9, 9]))
        let pinned = store.add(
            captured: [pinnedPNG],
            application: nil,
            maxItems: 200
        )!
        _ = store.togglePin(id: pinned.id)

        for index in 0..<25 {
            _ = store.add(
                captured: [ClipboardCapturedContent(
                    type: "public.utf8-plain-text",
                    data: Data("item-\(index)".utf8)
                )],
                application: nil,
                maxItems: 200
            )
        }
        check(store.items.count == 26, "store keeps history while maxItems is high")
        _ = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("last".utf8))],
            application: nil,
            maxItems: 20
        )
        let unpinned = store.items.filter { $0.pin == nil }
        check(unpinned.count == 20, "lowering maxItems evicts oldest unpinned items on the next copy")
        check(store.items.contains(where: { $0.id == pinned.id }), "pinned item survives eviction")
        let blobs = (try? FileManager.default.contentsOfDirectory(
            atPath: dir.appendingPathComponent("blobs").path
        )) ?? []
        check(blobs.contains(where: { $0.hasSuffix(".png") }), "pinned item's blob survives eviction")
    }

    // Shared blob is only removed when the last referencing item goes away.
    do {
        let dir = makeTempDir("clipboard-blob-gc")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let sharedPNG = Data([7, 7, 7, 7])
        let first = store.add(captured: [
            ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("first".utf8)),
            ClipboardCapturedContent(type: "public.png", data: sharedPNG)
        ], application: nil, maxItems: 200)!
        let second = store.add(captured: [
            ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("second".utf8)),
            ClipboardCapturedContent(type: "public.png", data: sharedPNG)
        ], application: nil, maxItems: 200)!
        let blobPath = dir.appendingPathComponent("blobs")
        let sharedName = first.contents.first(where: { $0.type == "public.png" })!.blob!
        check(FileManager.default.fileExists(atPath: blobPath.appendingPathComponent(sharedName).path), "shared blob exists")

        store.delete(id: first.id)
        check(
            FileManager.default.fileExists(atPath: blobPath.appendingPathComponent(sharedName).path),
            "shared blob survives while another item references it"
        )
        store.delete(id: second.id)
        check(
            !FileManager.default.fileExists(atPath: blobPath.appendingPathComponent(sharedName).path),
            "orphan blob is removed with its last reference"
        )
    }

    // Corrupt history backs up and starts clean.
    do {
        let dir = makeTempDir("clipboard-corrupt")
        try Data("not-json".utf8).write(
            to: dir.appendingPathComponent("history.json"),
            options: .atomic
        )
        let store = ClipboardStore.shared(for: dir)
        var toast: String?
        _ = store.addToastHandler { toast = $0 }
        store.loadIfNeeded()
        check(store.items.isEmpty, "corrupt clipboard store starts empty")
        check(toast != nil, "corrupt clipboard store notifies the user")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        check(
            files.contains { $0.hasPrefix("history.corrupt-") && $0.hasSuffix(".json") },
            "corrupt history.json is backed up"
        )
    }

    // Search modes.
    do {
        let items = [("1", "Hello World"), ("2", "other"), ("3", "小猫猫")]
        let exact = ClipboardSearch.search(query: "hello", mode: .exact, items: items)
        check(exact.map(\.itemID) == ["1"], "exact search matches case-insensitively")
        if let range = exact.first?.ranges.first {
            check(String("Hello World"[range]).lowercased() == "hello", "exact search highlights the match")
        }

        let fuzzy = ClipboardSearch.search(query: "hlo", mode: .fuzzy, items: items)
        check(fuzzy.map(\.itemID) == ["1"], "fuzzy search matches a subsequence")
        check(fuzzy.first?.ranges.isEmpty == false, "fuzzy search reports highlight ranges")
        let cjk = ClipboardSearch.search(query: "猫猫", mode: .fuzzy, items: items)
        check(cjk.map(\.itemID) == ["3"], "fuzzy search matches CJK characters")
        let miss = ClipboardSearch.search(query: "zzz", mode: .fuzzy, items: items)
        check(miss.isEmpty, "fuzzy search rejects non-matches")

        let regex = ClipboardSearch.search(query: "^Hello", mode: .regexp, items: items)
        check(regex.map(\.itemID) == ["1"], "regexp search matches")
        let badRegex = ClipboardSearch.search(query: "(", mode: .regexp, items: items)
        check(badRegex.isEmpty, "invalid regexp returns no results")

        let mixedExact = ClipboardSearch.search(query: "hello", mode: .mixed, items: items)
        check(mixedExact.map(\.itemID) == ["1"], "mixed search prefers exact matches")
        let mixedFuzzy = ClipboardSearch.search(query: "hlo", mode: .mixed, items: items)
        check(mixedFuzzy.map(\.itemID) == ["1"], "mixed search falls back to fuzzy")
    }

    // HEX color swatch.
    let swatch = ClipboardColorImage.swatch(for: "#CAF240")
    check(swatch?.size == NSSize(width: 12, height: 12), "hex color swatch is 12x12")
    check(ClipboardColorImage.swatch(for: "not-a-color") == nil, "invalid hex color returns nil")
}

// MARK: - Clipboard Task 3: pasteboard filter, privacy, self-copy marker

if #available(macOS 14.0, *) {
    let stringType = NSPasteboard.PasteboardType.string
    let rtfType = NSPasteboard.PasteboardType.rtf
    let pngType = NSPasteboard.PasteboardType.png
    let fileURLType = NSPasteboard.PasteboardType.fileURL

    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [stringType, .concealed]),
        "concealed pasteboard is ignored even with text"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [stringType, .transient]),
        "transient pasteboard is ignored even with text"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [stringType, .autoGenerated]),
        "auto-generated pasteboard is ignored even with text"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [stringType, rtfType]) == false,
        "normal text/rtf pasteboard is not ignored"
    )

    check(
        ClipboardPasteboardFilter.isPersistable(.safariWebArchive) == false,
        "safari web archive is not persistable"
    )
    check(
        ClipboardPasteboardFilter.isPersistable(.appleWebArchive) == false,
        "apple web archive is not persistable"
    )
    check(
        ClipboardPasteboardFilter.isPersistable(NSPasteboard.PasteboardType("dyn.ah62d4rv4ge81g6pq")) == false,
        "dynamic pasteboard type is not persistable"
    )
    check(
        ClipboardPasteboardFilter.isPersistable(NSPasteboard.PasteboardType("com.microsoft.ole.source.123")) == false,
        "microsoft ole source type is not persistable"
    )
    check(ClipboardPasteboardFilter.isPersistable(stringType), "string is persistable")
    check(ClipboardPasteboardFilter.isPersistable(pngType), "png is persistable")
    check(ClipboardPasteboardFilter.isPersistable(rtfType), "rtf is persistable")
    check(ClipboardPasteboardFilter.isPersistable(fileURLType), "file url is persistable")

    let dynType = NSPasteboard.PasteboardType("dyn.ah62d4rv4ge81g6pq")
    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [stringType, .safariWebArchive, dynType]) == false,
        "valid string survives dyn/webarchive companions"
    )
    let cleanedCompanions = ClipboardPasteboardFilter.sanitizedTypes([stringType, .safariWebArchive, dynType])
    check(cleanedCompanions == [stringType], "sanitized types keep only the persistable string")
    check(
        ClipboardPasteboardFilter.shouldIgnore(types: [.safariWebArchive]),
        "webarchive-only pasteboard is ignored"
    )

    let wordTypes: Set<NSPasteboard.PasteboardType> = [
        stringType, .microsoftLinkSource, .microsoftObjectLink, .pdf
    ]
    let sanitized = ClipboardPasteboardFilter.sanitizedTypes(wordTypes)
    check(sanitized.contains(.microsoftLinkSource) == false, "microsoft link source is stripped")
    check(sanitized.contains(.microsoftObjectLink) == false, "microsoft object link is stripped")
    check(sanitized.contains(.pdf) == false, "word pdf companion is stripped")
    check(sanitized.contains(stringType), "string survives word sanitization")

    check(
        ClipboardPasteboardFilter.shouldIgnore(
            sourceAppBundle: "com.1password.1password",
            ignoredApps: ["com.1password.1password"]
        ),
        "ignored app bundle is matched"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(
            sourceAppBundle: "com.1password.1password",
            ignoredApps: ["com.1Password.1Password"]
        ) == false,
        "ignored app bundle matching is case-sensitive"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(string: "secret-token", regexps: ["secret.*"]),
        "ignored regexp matches text"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(string: "harmless", regexps: ["secret.*"]) == false,
        "ignored regexp leaves other text alone"
    )
    check(
        ClipboardPasteboardFilter.shouldIgnore(string: "harmless", regexps: ["("]) == false,
        "invalid ignore regexp is skipped safely"
    )

    let formatted: [ClipboardCapturedContent] = [
        ClipboardCapturedContent(type: stringType.rawValue, data: Data("plain".utf8)),
        ClipboardCapturedContent(type: fileURLType.rawValue, data: Data("file:///tmp/a".utf8)),
        ClipboardCapturedContent(type: rtfType.rawValue, data: Data([1, 2, 3])),
        ClipboardCapturedContent(type: NSPasteboard.PasteboardType.html.rawValue, data: Data([4, 5, 6]))
    ]
    let cleared = ClipboardPasteboardFilter.clearFormatting(formatted)
    check(cleared.map(\.type) == [stringType.rawValue, fileURLType.rawValue], "clearFormatting keeps string and file url")
    let imageOnly: [ClipboardCapturedContent] = [
        ClipboardCapturedContent(type: pngType.rawValue, data: Data([1]))
    ]
    check(
        ClipboardPasteboardFilter.clearFormatting(imageOnly).map(\.type) == [pngType.rawValue],
        "clearFormatting leaves image-only items untouched"
    )

    check(
        ClipboardPasteboardFilter.isSelfCopy(types: [stringType, .kuroCatClipboardSelf]),
        "self-copy marker is recognized"
    )
    check(
        ClipboardPasteboardFilter.isSelfCopy(types: [stringType]) == false,
        "external copy is not mistaken for a self-copy"
    )

    let policy = ClipboardMonitorPolicy(
        maxItems: 200,
        ignoredApps: ["com.example.secret"],
        ignoreRegexps: ["token"]
    )
    check(policy.maxItems == 200, "monitor policy keeps maxItems")
}

// MARK: - Clipboard Task 4: action matrix, key chords, slideout, popup state

if #available(macOS 14.0, *) {
    func clipboardStateConfig(_ configJSON: String = "{}") throws -> ToolConfig {
        try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","icon":"maccy","config":\#(configJSON)}"#,
            filename: "clipboard-state.json",
            base: optionsBase
        )
    }

    // Scheme 3 action matrix.
    check(
        ClipboardItemAction.resolve(modifiers: [], pasteByDefault: false) == .copy,
        "default copy on plain select"
    )
    check(
        ClipboardItemAction.resolve(modifiers: .command, pasteByDefault: false) == .copy,
        "default copy on command select"
    )
    check(
        ClipboardItemAction.resolve(modifiers: .option, pasteByDefault: false) == .paste,
        "option pastes when auto-paste is off"
    )
    check(
        ClipboardItemAction.resolve(modifiers: [.option, .shift], pasteByDefault: false) == .pasteWithoutFormatting,
        "option-shift pastes plain text when auto-paste is off"
    )
    check(
        ClipboardItemAction.resolve(modifiers: [], pasteByDefault: true) == .paste,
        "plain select pastes when auto-paste is on"
    )
    check(
        ClipboardItemAction.resolve(modifiers: .command, pasteByDefault: true) == .paste,
        "command select pastes when auto-paste is on"
    )
    check(
        ClipboardItemAction.resolve(modifiers: .option, pasteByDefault: true) == .copy,
        "option copies when auto-paste is on"
    )
    check(
        ClipboardItemAction.resolve(modifiers: [.command, .shift], pasteByDefault: true) == .pasteWithoutFormatting,
        "command-shift pastes plain text when auto-paste is on"
    )
    check(
        ClipboardItemAction.resolve(modifiers: .control, pasteByDefault: false) == .unknown,
        "unsupported modifier matrix returns unknown"
    )

    // Key chords.
    func chord(_ keyCode: UInt16, _ chars: String?, _ modifiers: NSEvent.ModifierFlags) -> ClipboardKeyChord {
        ClipboardKeyChord.match(
            keyCode: keyCode,
            charactersIgnoringModifiers: chars,
            modifiers: modifiers
        )
    }
    check(chord(125, nil, []) == .moveNext, "down arrow moves next")
    check(chord(45, "n", .control) == .moveNext, "control-n moves next")
    check(chord(38, "j", .control) == .moveNext, "control-j moves next")
    check(chord(126, nil, []) == .movePrevious, "up arrow moves previous")
    check(chord(35, "p", .control) == .movePrevious, "control-p moves previous")
    check(chord(40, "k", .control) == .movePrevious, "control-k moves previous")
    check(chord(36, nil, []) == .select, "return selects")
    check(chord(35, "p", .option) == .pinOrUnpin, "option-p pins")
    check(chord(51, nil, .option) == .deleteItem, "option-delete removes item")
    check(chord(51, nil, [.option, .command]) == .clearUnpinned, "option-command-delete clears unpinned")
    check(chord(51, nil, [.option, .shift, .command]) == .clearAll, "option-shift-command-delete clears all")
    check(chord(35, "p", [.option, .command]) == .togglePause, "option-command-p toggles pause")
    check(chord(43, ",", .command) == .openSettings, "command-comma opens settings")
    check(chord(53, nil, []) == .close, "escape closes")
    check(chord(18, "1", .command) == .quickSelect("1"), "command-1 quick selects")
    check(chord(25, "9", .command) == .quickSelect("9"), "command-9 quick selects")
    check(chord(11, "b", .command) == .quickSelect("b"), "command-b quick selects a pin")
    check(chord(116, nil, []) == .moveFirst, "page up moves first")
    check(chord(121, nil, []) == .moveLast, "page down moves last")
    check(chord(32, "u", .control) == .clearSearch, "control-u clears search")
    check(chord(49, " ", .control) == .togglePreview, "control-space toggles preview")
    check(chord(49, " ", .option) == .togglePreview, "option-space toggles preview")
    check(chord(18, "1", .option) == .quickSelect("1"), "option-1 quick selects")
    check(chord(18, "!", [.option, .shift]) == .quickSelect("1"), "option-shift-1 quick selects")
    check(chord(18, "!", [.command, .shift]) == .quickSelect("1"), "command-shift-1 quick selects")
    check(chord(33, "[", .command) == .quickSelect("["), "command-[ quick selects a symbol pin")
    check(chord(41, ";", .option) == .quickSelect(";"), "option-; quick selects a symbol pin")
    check(chord(11, "b", .option) == .quickSelect("b"), "option-letter quick selects a pin")
    check(chord(0, "a", .command) == .unknown, "command-a is not a quick key")
    check(
        ClipboardQuickSelect.shouldConsume(
            itemFound: true,
            modifiers: [.command, .shift],
            pasteByDefault: false
        ) == false,
        "command-shift is not consumed in copy mode"
    )
    check(
        ClipboardQuickSelect.shouldConsume(
            itemFound: true,
            modifiers: [.command, .shift],
            pasteByDefault: true
        ),
        "command-shift is consumed in paste mode"
    )
    check(
        ClipboardQuickSelect.shouldConsume(
            itemFound: false,
            modifiers: .command,
            pasteByDefault: false
        ) == false,
        "no matching item leaves the event to the editor"
    )
    check(chord(4, "h", .control) == .deleteSearchCharacter, "control-h deletes a search character")
    check(chord(13, "w", .control) == .deleteLastWordFromSearch, "control-w deletes a search word")

    let debounceDir = makeTempDir("clipboard-debounce")
    let debounceStore = ClipboardStore.shared(for: debounceDir)
    debounceStore.loadIfNeeded()
    _ = debounceStore.add(
        captured: [ClipboardCapturedContent(
            type: NSPasteboard.PasteboardType.string.rawValue,
            data: Data("alpha".utf8)
        )],
        application: nil,
        maxItems: 200,
        runOCR: false
    )
    _ = debounceStore.add(
        captured: [ClipboardCapturedContent(
            type: NSPasteboard.PasteboardType.string.rawValue,
            data: Data("beta".utf8)
        )],
        application: nil,
        maxItems: 200,
        runOCR: false
    )
    let debounceConfig = try parse(
        #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","config":{}}"#,
        filename: "clipboard-debounce.json",
        base: optionsBase
    )
    let debounceOptions = try ClipboardOptions.parse(debounceConfig)
    let debounceModel = ClipboardPopupViewModel(store: debounceStore, options: debounceOptions)
    let initialCount = debounceModel.visibleItemCount
    debounceModel.searchQuery = "alpha"
    check(debounceModel.visibleItemCount == initialCount, "search waits for debounce")
    debounceModel.flushPendingSearch()
    check(debounceModel.visibleItemCount == 1, "flushing search filters immediately")
    debounceModel.searchQuery = ""
    check(debounceModel.visibleItemCount == initialCount, "clearing search refreshes immediately")
    let versionAfterClear = debounceModel.searchVersion
    debounceModel.refresh()
    check(
        debounceModel.searchVersion == versionAfterClear,
        "store-driven refresh does not bump the search version"
    )

    let pinDir = makeTempDir("clipboard-pin-consume")
    let pinStore = ClipboardStore.shared(for: pinDir)
    pinStore.loadIfNeeded()
    _ = pinStore.add(
        captured: [ClipboardCapturedContent(
            type: NSPasteboard.PasteboardType.string.rawValue,
            data: Data("pinned".utf8)
        )],
        application: nil,
        maxItems: 200,
        runOCR: false
    )
    let pinModel = ClipboardPopupViewModel(store: pinStore, options: debounceOptions)
    check(
        pinModel.handleKeyChord(.quickSelect("c"), modifiers: .command) == false,
        "cmd-c with no c pin reaches the editor"
    )
    pinStore.items[0].pin = "c"
    pinModel.refresh()
    check(
        pinModel.handleKeyChord(.quickSelect("c"), modifiers: .command),
        "cmd-c with a c pin is consumed and selected"
    )

    let clearDir = makeTempDir("clipboard-suppress-clear")
    let clearStore = ClipboardStore.shared(for: clearDir)
    clearStore.loadIfNeeded()
    _ = clearStore.add(
        captured: [ClipboardCapturedContent(
            type: NSPasteboard.PasteboardType.string.rawValue,
            data: Data("clear-me".utf8)
        )],
        application: nil,
        maxItems: 200,
        runOCR: false
    )
    let clearModel = ClipboardPopupViewModel(
        store: clearStore,
        options: debounceOptions,
        suppressClearAlert: true
    )
    check(clearModel.handleKeyChord(.clearAll, modifiers: []), "suppressed clear is handled")
    check(clearStore.items.isEmpty, "suppressed clear executes without confirmation")
    check(clearModel.pendingClearAll == nil, "suppressed clear does not set pending confirmation")

    let nextTimeModel = ClipboardPopupViewModel(
        store: clearStore,
        options: debounceOptions
    )
    _ = clearStore.add(
        captured: [ClipboardCapturedContent(
            type: NSPasteboard.PasteboardType.string.rawValue,
            data: Data("confirm-me".utf8)
        )],
        application: nil,
        maxItems: 200,
        runOCR: false
    )
    nextTimeModel.refresh()
    var persistedSuppression: Bool?
    nextTimeModel.onSuppressClearAlertChanged = { persistedSuppression = $0 }
    _ = nextTimeModel.handleKeyChord(.clearAll, modifiers: [])
    check(nextTimeModel.pendingClearAll == true, "confirmation is pending before confirm")
    nextTimeModel.suppressClearAlertNextTime = true
    check(persistedSuppression == nil, "checking the box alone does not persist")
    nextTimeModel.confirmPendingClear()
    check(persistedSuppression == true, "confirming with the box checked persists suppression")

    check(
        ClipboardPreview.usesLargeText(String(repeating: "a", count: 999)) == false,
        "999 bytes uses lightweight text"
    )
    check(
        ClipboardPreview.usesLargeText(String(repeating: "a", count: 1000)),
        "1000 bytes uses the native text view"
    )
    check(
        ClipboardPreview.usesLargeText(String(repeating: "猫", count: 334)),
        "multibyte text is measured in UTF-8 bytes"
    )

    check(
        ClipboardApplicationIconCache.shared.name(for: nil) == nil,
        "nil bundle has no application name"
    )
    check(
        ClipboardApplicationIconCache.shared.name(for: "not.a.real.bundle.identifier")
            == "not.a.real.bundle.identifier",
        "unknown bundle falls back to its identifier"
    )

    let minSize = ClipboardPanelLayout.minimumWindowSize(previewOpen: true, previewWidth: 300)
    check(minSize.width == 580 && minSize.height == 220, "preview open raises minimum width")
    check(
        ClipboardPanelLayout.storedWindowSize(
            from: CGSize(width: 660, height: 500),
            previewOpen: true,
            previewWidth: 300
        ) == CGSize(width: 360, height: 500),
        "stored width excludes the open preview"
    )
    check(
        ClipboardPanelLayout.searchHeight(rowCount: 2, storedHeight: 440) == 220,
        "search height clamps to minimum"
    )
    check(
        ClipboardPanelLayout.searchHeight(rowCount: 20, storedHeight: 440) == 440,
        "search height is capped by stored height"
    )
    let anchor = ClipboardPanelLayout.frameKeepingTop(
        CGRect(x: 100, y: 100, width: 360, height: 440),
        newHeight: 300
    )
    check(anchor.maxY == 540 && anchor.minY == 240, "height changes keep the top edge fixed")

    var resizeTracker = ClipboardResizeTracker()
    resizeTracker.beginProgrammaticAnimation()
    check(
        resizeTracker.willStartLiveResize() == false,
        "programmatic animation does not notify resize begin"
    )
    check(
        resizeTracker.didEndLiveResize() == false,
        "programmatic animation does not persist size"
    )
    resizeTracker.endProgrammaticAnimation()
    check(resizeTracker.willStartLiveResize(), "real live resize notifies begin")
    check(resizeTracker.didEndLiveResize(), "real live resize persists size")

    // Slideout placement.
    let slideVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
    check(
        ClipboardSlideoutController.computePlacement(
            panelFrame: CGRect(x: 100, y: 100, width: 360, height: 440),
            slideoutWidth: 300,
            visibleFrame: slideVisible
        ) == .right,
        "slideout opens right when space exists"
    )
    check(
        ClipboardSlideoutController.computePlacement(
            panelFrame: CGRect(x: 1100, y: 100, width: 360, height: 440),
            slideoutWidth: 300,
            visibleFrame: slideVisible
        ) == .left,
        "slideout flips left at the right screen edge"
    )

    // Hover selection and auto preview suppression.
    check(
        ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: true, pointerMoved: false) == false,
        "stationary pointer cannot steal keyboard selection"
    )
    check(
        ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: true, pointerMoved: true),
        "moving pointer takes selection after keyboard navigation"
    )
    check(
        ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: false, pointerMoved: false),
        "normal hover selects without keyboard state"
    )

    let slide = ClipboardSlideoutController()
    slide.open()
    check(slide.autoOpenSuppressed == false, "new slideout starts unsuppressed")
    slide.manualToggle()
    check(slide.isOpen == false && slide.shouldAutoOpen == false, "manual close suppresses auto open")
    slide.resetAutoOpenSuppression()
    check(slide.shouldAutoOpen, "reset re-enables auto open")
    slide.isOpen = true
    check(slide.shouldAutoOpen == false, "already open does not auto open")
    slide.isOpen = false

    check(
        ClipboardSlideoutIcon.systemName(isOpen: false, placement: .right) == "sidebar.right",
        "closed preview icon points right"
    )
    check(
        ClipboardSlideoutIcon.systemName(isOpen: true, placement: .left) == "sidebar.left",
        "left preview icon points left"
    )
    check(
        ClipboardSlideoutIcon.systemName(isOpen: true, placement: .right) == "sidebar.right",
        "right preview icon points right"
    )

    check(
        ClipboardShortcutBadge.symbols(key: "1", modifiers: [], pasteByDefault: false) == "⌘1",
        "base badge is command"
    )
    check(
        ClipboardShortcutBadge.symbols(key: "1", modifiers: .option, pasteByDefault: false) == "⌥1",
        "option badge"
    )
    check(
        ClipboardShortcutBadge.symbols(
            key: "1", modifiers: [.option, .shift], pasteByDefault: false
        ) == "⌥⇧1",
        "option-shift badge"
    )
    check(
        ClipboardShortcutBadge.symbols(
            key: "1", modifiers: [.command, .shift], pasteByDefault: false
        ) == "⌘1",
        "illegal command-shift falls back in copy mode"
    )
    check(
        ClipboardShortcutBadge.symbols(
            key: "1", modifiers: [.command, .shift], pasteByDefault: true
        ) == "⌘⇧1",
        "command-shift badge in paste mode"
    )
    check(
        ClipboardShortcutBadge.symbols(key: "[", modifiers: .command, pasteByDefault: false) == "⌘[",
        "symbol pin badge"
    )

    // Popup navigation and Esc behavior.
    do {
        let dir = makeTempDir("clipboard-popup-state")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let first = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("first".utf8))],
            application: nil,
            maxItems: 200
        )!
        let second = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("second".utf8))],
            application: nil,
            maxItems: 200
        )!
        let third = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("third".utf8))],
            application: nil,
            maxItems: 200
        )!
        _ = first

        let options = try ClipboardOptions.parse(try clipboardStateConfig())
        let model = ClipboardPopupViewModel(store: store, options: options)
        model.refresh()
        check(model.orderedItemIDs.count == 3, "popup sees all items")
        check(model.selectedID == model.orderedItemIDs.first, "popup selects the first item")
        check(model.orderedItemIDs.first == third.id, "newest item is first by default")

        model.moveSelection(.next)
        check(model.selectedID == second.id, "next moves down")
        model.moveSelection(.next)
        check(model.selectedID == first.id, "next moves to the last item")
        model.moveSelection(.next)
        check(model.selectedID == third.id, "next wraps to the first item")
        model.moveSelection(.previous)
        check(model.selectedID == first.id, "previous wraps to the last item")
        model.moveSelection(.last)
        check(model.selectedID == first.id, "last selects the final item")
        model.moveSelection(.first)
        check(model.selectedID == third.id, "first selects the first item")

        var closeCount = 0
        model.onRequestClose = { closeCount += 1 }
        model.searchQuery = "abc"
        check(model.handleKeyChord(.close, modifiers: []), "first Esc is handled")
        check(model.searchQuery.isEmpty, "first Esc clears the search query")
        check(closeCount == 0, "first Esc does not close the panel")
        check(model.handleKeyChord(.close, modifiers: []), "second Esc is handled")
        check(closeCount == 1, "second Esc requests close")
    } catch {
        check(false, "popup state setup failed: \(error)")
    }

    // Pinned items stay grouped ahead of unpinned ones.
    do {
        let dir = makeTempDir("clipboard-popup-pins")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let unpinned = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("unpinned".utf8))],
            application: nil,
            maxItems: 200
        )!
        let pinned = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("pinned".utf8))],
            application: nil,
            maxItems: 200
        )!
        _ = store.togglePin(id: pinned.id)
        let model = ClipboardPopupViewModel(
            store: store,
            options: try ClipboardOptions.parse(try clipboardStateConfig())
        )
        model.refresh()
        check(model.orderedItemIDs == [pinned.id, unpinned.id], "pinned item leads the popup order")
        check(model.pinnedItems.first?.shortcutLabel != nil, "pinned item exposes its letter shortcut")
    }
}

// MARK: - Clipboard Task 5: panel layout, runtime reconciliation, tool wiring

if #available(macOS 14.0, *) {
    let panelVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let panelSize = CGSize(width: 360, height: 440)
    let insetPanel = panelVisible.insetBy(dx: 8, dy: 8)

    do {
        let anchor = CGRect(x: 200, y: 300, width: 44, height: 44)
        let frame = ClipboardPanelLayout.frame(
            size: panelSize,
            anchorRect: anchor,
            cursorPoint: nil,
            visibleFrame: panelVisible
        )
        check(frame.minX >= anchor.maxX, "panel opens to the right of a mid-screen button")
        check(insetPanel.contains(frame), "anchor panel stays inside the inset visible frame")
    }
    do {
        let anchor = CGRect(x: 1300, y: 300, width: 44, height: 44)
        let frame = ClipboardPanelLayout.frame(
            size: panelSize,
            anchorRect: anchor,
            cursorPoint: nil,
            visibleFrame: panelVisible
        )
        check(frame.maxX <= anchor.minX, "panel flips left at the right screen edge")
        check(insetPanel.contains(frame), "flipped panel stays inside the inset visible frame")
    }
    do {
        let frame = ClipboardPanelLayout.frame(
            size: panelSize,
            anchorRect: nil,
            cursorPoint: CGPoint(x: 1430, y: 10),
            visibleFrame: panelVisible
        )
        check(insetPanel.contains(frame), "cursor panel is clamped inside the visible frame")
    }

    // Runtime reconciliation across shared storage dirs.
    let dirA = makeTempDir("clipboard-runtime-a")
    let dirB = makeTempDir("clipboard-runtime-b")
    let policyA = ClipboardMonitorPolicy(maxItems: 100, ignoredApps: ["a"], ignoreRegexps: [])
    let policyB = ClipboardMonitorPolicy(maxItems: 200, ignoredApps: ["b"], ignoreRegexps: [])

    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "clipboard", order: 20, storageDir: dirA, policy: policyA, isActive: true)
            ],
            pausedStorageDirs: []
        )
        check(result[dirA.standardizedFileURL] == .some(policyA), "single active tool starts its monitor policy")
    }
    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "z", order: 20, storageDir: dirA, policy: policyB, isActive: true),
                .init(toolID: "a", order: 10, storageDir: dirA, policy: policyA, isActive: true)
            ],
            pausedStorageDirs: []
        )
        check(result[dirA.standardizedFileURL] == .some(policyA), "lowest order wins for a shared storage dir")
    }
    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "z", order: 10, storageDir: dirA, policy: policyB, isActive: true),
                .init(toolID: "a", order: 10, storageDir: dirA, policy: policyA, isActive: true)
            ],
            pausedStorageDirs: []
        )
        check(result[dirA.standardizedFileURL] == .some(policyA), "tool id breaks an order tie")
    }
    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "clipboard", order: 20, storageDir: dirA, policy: policyA, isActive: true)
            ],
            pausedStorageDirs: [dirA]
        )
        check(result[dirA.standardizedFileURL] == .some(nil), "paused storage dir stops the monitor")
    }
    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "clipboard", order: 20, storageDir: dirA, policy: policyA, isActive: false),
                .init(toolID: "other", order: 30, storageDir: dirB, policy: policyB, isActive: true)
            ],
            pausedStorageDirs: []
        )
        check(result[dirA.standardizedFileURL] == .some(nil), "disabled tool stops its monitor")
        check(result[dirB.standardizedFileURL] == .some(policyB), "other active storage dir keeps running")
    }
    do {
        let result = ClipboardRuntimeCoordinator.reconcile(
            registrations: [
                .init(toolID: "clipboard", order: 20, storageDir: dirA, policy: policyA, isActive: true)
            ],
            pausedStorageDirs: [dirB]
        )
        check(result[dirA.standardizedFileURL] == .some(policyA), "pausing another dir does not stop this one")
    }

    // Tool wiring and preference overrides.
    do {
        let prefs = ToolPreferences.shared
        let savedPaste = prefs.pasteByDefault(for: "clipboard", fallback: false)
        let savedMax = prefs.clipboardMaxItems(for: "clipboard", fallback: 200)
        let savedMode = prefs.clipboardSearchMode(for: "clipboard", fallback: "mixed")
        defer {
            prefs.setPasteByDefault(savedPaste, for: "clipboard")
            prefs.setClipboardMaxItems(savedMax, for: "clipboard")
            prefs.setClipboardSearchMode(savedMode, for: "clipboard")
        }

        prefs.setPasteByDefault(true, for: "clipboard")
        prefs.setClipboardMaxItems(500, for: "clipboard")
        prefs.setClipboardSearchMode("fuzzy", for: "clipboard")

        let dir = makeTempDir("clipboard-tool-config")
        let config = try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","title":"Clipboard","icon":"maccy","order":20,"config":{"storageDir":"\#(dir.path)","maxItems":100,"searchMode":"exact"}}"#,
            filename: "clipboard.json",
            base: optionsBase
        )
        let tool = try ClipboardTool.make(config: config) as! ClipboardTool
        check(tool.id == "clipboard", "ClipboardTool keeps id")
        check(tool.iconKey == "maccy", "ClipboardTool keeps icon")
        check(tool.order == 20, "ClipboardTool keeps order")
        check(tool.isEnabled, "ClipboardTool keeps enabled")
        check(tool.settingsFolderURL == dir.standardizedFileURL, "ClipboardTool exposes its storage folder")
        check(tool.effectivePasteByDefault, "ClipboardTool respects pasteByDefault override")
        check(tool.effectiveMaxItems == 500, "ClipboardTool respects maxItems override")
        check(tool.effectiveSearchMode == .fuzzy, "ClipboardTool respects searchMode override")
        check(tool.isPaused == false, "clipboard tool starts unpaused")
    } catch {
        check(false, "ClipboardTool config setup failed: \(error)")
    }
}

// MARK: - Clipboard universal clipboard

if #available(macOS 14.0, *) {
    let universalDir = makeTempDir("clipboard-universal")
    let jpegURL = universalDir.appendingPathComponent("handoff.jpeg")
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.setColor(.red, atX: 0, y: 0)
    try! bitmap.representation(using: .jpeg, properties: [:])!.write(to: jpegURL)
    let fileURLData = jpegURL.absoluteString.data(using: .utf8)!

    let universalImageItem = ClipboardHistoryItem(contents: [
        ClipboardContentRecord(
            type: ClipboardPasteboardFilter.universalClipboardType.rawValue
        ),
        ClipboardContentRecord(type: "public.file-url", text: jpegURL.absoluteString)
    ])
    check(universalImageItem.hasImage, "universal JPEG file URL counts as an image")
    check(
        universalImageItem.imageData { _ in fileURLData } != nil,
        "universal JPEG bytes are read from the file"
    )

    let universalTextItem = ClipboardHistoryItem(contents: [
        ClipboardContentRecord(
            type: ClipboardPasteboardFilter.universalClipboardType.rawValue
        ),
        ClipboardContentRecord(type: "public.utf8-plain-text", text: "handoff"),
        ClipboardContentRecord(type: "public.file-url", text: jpegURL.absoluteString)
    ])
    check(universalTextItem.universalClipboardText, "universal text is detected")
    check(
        universalTextItem.fileURLs { _ in fileURLData }.isEmpty,
        "universal text does not expose file paths"
    )
    check(
        universalTextItem.previewableText { _ in fileURLData } == "handoff",
        "universal text previews the text"
    )

    let missingUniversalItem = ClipboardHistoryItem(contents: [
        ClipboardContentRecord(
            type: ClipboardPasteboardFilter.universalClipboardType.rawValue
        ),
        ClipboardContentRecord(
            type: "public.file-url",
            text: "file:///tmp/does-not-exist-\(UUID().uuidString).jpeg"
        )
    ])
    check(missingUniversalItem.hasImage, "missing universal file still identifies as an image")
    check(
        missingUniversalItem.imageData { _ in nil } == nil,
        "missing universal file yields no image data"
    )
    check(
        missingUniversalItem.decodedImage { _ in nil } == nil,
        "missing universal file yields no decoded image"
    )
}

// MARK: - Clipboard final review fixes

if #available(macOS 14.0, *) {
    // C1: a store that was never loaded must not overwrite history or GC blobs.
    do {
        let dir = makeTempDir("clipboard-unloaded-flush")
        let blobsDir = dir.appendingPathComponent("blobs")
        try FileManager.default.createDirectory(at: blobsDir, withIntermediateDirectories: true)
        let blob = Data([1, 2, 3, 4])
        try blob.write(to: blobsDir.appendingPathComponent("abc.png"))
        let history = """
        {"version":1,"pinOrder":[],"items":[{"id":"old","title":"old","firstCopiedAt":1,"lastCopiedAt":2,"numberOfCopies":1,"contents":[{"type":"public.png","blob":"abc.png","byteCount":4}]}]}
        """
        let historyURL = dir.appendingPathComponent("history.json")
        try Data(history.utf8).write(to: historyURL)
        let before = try Data(contentsOf: historyURL)

        let store = ClipboardStore.shared(for: dir)
        store.flush()

        check(try Data(contentsOf: historyURL) == before, "flush without load preserves history.json")
        check(
            FileManager.default.fileExists(atPath: blobsDir.appendingPathComponent("abc.png").path),
            "flush without load preserves blobs"
        )
    } catch {
        check(false, "unloaded flush setup failed: \(error)")
    }

    // I1: unhandled chords must fall through to the text field.
    check(
        ClipboardKeyInterception.consume(chord: .unknown, handled: true) == false,
        "unknown chord is never swallowed"
    )
    check(
        ClipboardKeyInterception.consume(chord: .quickSelect("v"), handled: false) == false,
        "unhandled quick-select falls through to the text field"
    )
    check(
        ClipboardKeyInterception.consume(chord: .quickSelect("b"), handled: true),
        "handled quick-select is swallowed"
    )

    // I2: resuming after a reload must restart monitoring.
    do {
        let dir = makeTempDir("clipboard-resume-sync")
        let config = try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","icon":"maccy","config":{"storageDir":"\#(dir.path)"}}"#,
            filename: "clipboard-resume.json",
            base: optionsBase
        )
        let tool = try ClipboardTool.make(config: config) as! ClipboardTool
        let coordinator = ClipboardRuntimeCoordinator.shared
        let monitor = ClipboardMonitor.shared(for: dir)
        defer { coordinator.stopAllAndFlush() }

        coordinator.sync(tools: [tool], toolsEnabled: true)
        check(monitor.isRunning, "sync starts the monitor")

        coordinator.setPaused(true, storageDir: dir)
        check(monitor.isRunning == false, "pause stops the monitor")

        coordinator.sync(tools: [tool], toolsEnabled: true)
        check(monitor.isRunning == false, "a reload while paused keeps it stopped")

        coordinator.setPaused(false, storageDir: dir)
        check(monitor.isRunning, "resume restarts the monitor after a reload")
        check(coordinator.isPaused(storageDir: dir) == false, "resume clears the paused state")
    } catch {
        check(false, "resume sync setup failed: \(error)")
    }

    // I3: the slideout expands the panel instead of shrinking the list.
    do {
        let reviewVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let reviewInset = reviewVisible.insetBy(dx: 8, dy: 8)
        let base = CGRect(x: 100, y: 100, width: 360, height: 440)
        let right = ClipboardPanelLayout.slideoutFrame(
            baseFrame: base,
            previewWidth: 300,
            placement: .right,
            visibleFrame: reviewVisible
        )
        check(right.width == 660, "right slideout widens the panel")
        check(right.minX == base.minX, "right slideout keeps the list in place")

        let edge = CGRect(x: 1072, y: 100, width: 360, height: 440)
        let left = ClipboardPanelLayout.slideoutFrame(
            baseFrame: edge,
            previewWidth: 300,
            placement: .left,
            visibleFrame: reviewVisible
        )
        check(left.width == 660, "left slideout widens the panel")
        check(left.minX < edge.minX, "left slideout extends to the left")
        check(reviewInset.contains(left), "left slideout stays inside the visible frame")
    }

    // Refreshes must reuse view models so decoded thumbnails survive.
    do {
        let dir = makeTempDir("clipboard-model-reuse")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let first = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("first".utf8))],
            application: nil,
            maxItems: 200
        )!
        _ = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("second".utf8))],
            application: nil,
            maxItems: 200
        )
        let config = try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","icon":"maccy","config":{}}"#,
            filename: "clipboard-reuse.json",
            base: optionsBase
        )
        let model = ClipboardPopupViewModel(store: store, options: try ClipboardOptions.parse(config))
        model.refresh()
        let original = (model.pinnedItems + model.unpinnedItems).first { $0.id == first.id }!

        _ = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("third".utf8))],
            application: nil,
            maxItems: 200
        )
        model.refresh()
        let reused = (model.pinnedItems + model.unpinnedItems).first { $0.id == first.id }
        check(reused === original, "refresh reuses the existing view model for an item")
    } catch {
        check(false, "model reuse setup failed: \(error)")
    }

    // pinTo: bottom must place pinned items last for navigation and rendering.
    do {
        let dir = makeTempDir("clipboard-pin-bottom")
        let store = ClipboardStore.shared(for: dir)
        store.loadIfNeeded()
        let unpinned = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("bottom-unpinned".utf8))],
            application: nil,
            maxItems: 200
        )!
        let pinned = store.add(
            captured: [ClipboardCapturedContent(type: "public.utf8-plain-text", data: Data("bottom-pinned".utf8))],
            application: nil,
            maxItems: 200
        )!
        _ = store.togglePin(id: pinned.id)
        let config = try parse(
            #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","icon":"maccy","config":{"pinTo":"bottom"}}"#,
            filename: "clipboard-bottom.json",
            base: optionsBase
        )
        let model = ClipboardPopupViewModel(store: store, options: try ClipboardOptions.parse(config))
        model.refresh()
        check(model.pinTo == .bottom, "pinTo bottom is parsed")
        check(
            model.orderedItemIDs == [unpinned.id, pinned.id],
            "pinTo bottom orders unpinned items first"
        )
    } catch {
        check(false, "pinTo bottom setup failed: \(error)")
    }

    // I4: spec-shaped records without byteCount still decode.
    do {
        let json = Data(#"{"type":"public.utf8-plain-text","text":"hello"}"#.utf8)
        let record = try JSONDecoder().decode(ClipboardContentRecord.self, from: json)
        check(record.text == "hello", "record without byteCount decodes text")
        check(record.byteCount == 0, "missing byteCount defaults to zero")
    } catch {
        check(false, "record without byteCount should decode: \(error)")
    }

    // I5: duplicate detection compares blob names/text without disk reads.
    do {
        var loads = 0
        let loader: (ClipboardContentRecord) -> Data? = { _ in
            loads += 1
            return nil
        }
        let a = ClipboardHistoryItem(contents: [
            ClipboardContentRecord(type: "public.png", blob: "same.png", byteCount: 4)
        ])
        let b = ClipboardHistoryItem(contents: [
            ClipboardContentRecord(type: "public.png", blob: "same.png", byteCount: 4)
        ])
        check(a.supersedes(b, dataLoader: loader), "same blob name supersedes without reading")
        check(loads == 0, "blob supersede does not touch the disk")

        let textA = ClipboardHistoryItem(contents: [
            ClipboardContentRecord(type: "public.utf8-plain-text", text: "hello", byteCount: 5)
        ])
        let textB = ClipboardHistoryItem(contents: [
            ClipboardContentRecord(type: "public.utf8-plain-text", text: "hello", byteCount: 5)
        ])
        check(textA.supersedes(textB, dataLoader: loader), "same inline text supersedes without reading")
        check(loads == 0, "text supersede does not touch the loader")

        let different = ClipboardHistoryItem(contents: [
            ClipboardContentRecord(type: "public.png", blob: "other.png", byteCount: 4)
        ])
        check(a.supersedes(different, dataLoader: loader) == false, "different blobs do not supersede")
    }
}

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
check(KeyComboValidator.defaultScreenshotCombo.display == "⌃⇧A", "screenshot default is ctrl-shift-A")
do {
    let defaults = UserDefaults(suiteName: "kurocat-screenshot-hotkey-\(UUID().uuidString)")!
    let store = HotKeyStore(defaults: defaults)
    store.seedDefaultScreenshotIfNeeded(firstScreenshotID: "screenshot")
    check(store.binding(for: "screenshot")?.combo == KeyComboValidator.defaultScreenshotCombo, "screenshot hotkey seeded")
    store.setBinding(nil, for: "screenshot")
    store.seedDefaultScreenshotIfNeeded(firstScreenshotID: "screenshot")
    check(store.binding(for: "screenshot") == nil, "cleared screenshot hotkey is not re-seeded")
}

// Image processor hotkey default + one-time seed.
check(KeyComboValidator.defaultImageProcessorCombo.display == "⌃⇧C", "image processor default is ctrl-shift-C")
do {
    let defaults = UserDefaults(suiteName: "kurocat-image-hotkey-\(UUID().uuidString)")!
    let store = HotKeyStore(defaults: defaults)
    store.seedDefaultImageProcessorIfNeeded(firstImageProcessorID: "image-processor")
    check(
        store.binding(for: "image-processor")?.combo == KeyComboValidator.defaultImageProcessorCombo,
        "image processor hotkey seeded"
    )
    store.setBinding(nil, for: "image-processor")
    store.seedDefaultImageProcessorIfNeeded(firstImageProcessorID: "image-processor")
    check(store.binding(for: "image-processor") == nil, "cleared image processor hotkey is not re-seeded")
}
do {
    let defaults = UserDefaults(suiteName: "kurocat-image-hotkey-occupied-\(UUID().uuidString)")!
    let store = HotKeyStore(defaults: defaults)
    store.setBinding(
        HotKeyBinding(
            keyCode: KeyComboValidator.defaultImageProcessorCombo.keyCode,
            modifiers: KeyComboValidator.defaultImageProcessorCombo.carbonModifiers,
            savedAt: 1
        ),
        for: "other-tool"
    )
    store.seedDefaultImageProcessorIfNeeded(firstImageProcessorID: "image-processor")
    check(store.binding(for: "image-processor") == nil, "image processor hotkey does not steal an occupied combo")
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

// MARK: - Image Processor Task 3: options, seeding, silent skip, preferences

func imageProcessorConfig(_ configJSON: String = "{}") throws -> ToolConfig {
    try parse(
        #"{"schemaVersion":1,"id":"image-processor","type":"imageProcessor","icon":"image","config":\#(configJSON)}"#,
        filename: "image-processor.json",
        base: optionsBase
    )
}

// The baseline codecs are always offered; HEIC / AVIF follow runtime support.
do {
    let formats = ImageOutputFormat.availableFormats()
    check(formats.contains(.jpeg), "available formats include jpeg")
    check(formats.contains(.png), "available formats include png")
    check(formats.contains(.tiff), "available formats include tiff")
    check(formats.contains(.bmp), "available formats include bmp")
    check(formats.contains(.gif), "available formats include gif")
    check(Set(formats).count == formats.count, "available formats contain no duplicates")
}

// Defaults, case-insensitive formats, quality clamping, suffix sanitizing.
do {
    let defaults = try ImageProcessorOptions.parse(try imageProcessorConfig())
    check(defaults.defaultMode == .compress, "image options default mode is compress")
    check(defaults.defaultFormat == .jpeg, "image options default format is jpeg")
    check(defaults.defaultQuality == 80, "image options default quality is 80")
    check(defaults.outputSuffix == "_compressed", "image options default suffix is _compressed")
} catch {
    check(false, "image options defaults failed: \(error)")
}

do {
    let upper = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultFormat":"PNG"}"#)
    )
    check(upper.defaultFormat == .png, "image format is case-insensitive")

    if ImageOutputFormat.availableFormats().contains(.avif) {
        let avif = try ImageProcessorOptions.parse(
            try imageProcessorConfig(#"{"defaultFormat":"AVIF"}"#)
        )
        check(avif.defaultFormat == .avif, "available avif format is kept")
    } else {
        let avif = try ImageProcessorOptions.parse(
            try imageProcessorConfig(#"{"defaultFormat":"avif"}"#)
        )
        check(avif.defaultFormat == .jpeg, "unavailable avif format falls back to jpeg")
    }

    let invalid = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultFormat":"unknown"}"#)
    )
    check(invalid.defaultFormat == .jpeg, "unknown image format falls back to jpeg")

    let webp = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultFormat":"webp"}"#)
    )
    check(webp.defaultFormat == .webp, "webp is a supported target format")
} catch {
    check(false, "image format parsing failed: \(error)")
}

do {
    let low = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultQuality":0}"#)
    )
    check(low.defaultQuality == 1, "image quality clamps up to 1")

    let high = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultQuality":999}"#)
    )
    check(high.defaultQuality == 100, "image quality clamps down to 100")

    let plain = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"defaultQuality":55}"#)
    )
    check(plain.defaultQuality == 55, "image quality is kept in range")
} catch {
    check(false, "image quality parsing failed: \(error)")
}

do {
    let traversal = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"outputSuffix":"../a/b"}"#)
    )
    check(traversal.outputSuffix == "ab", "image suffix strips dot-dot and separators")

    let long = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"outputSuffix":"\#(String(repeating: "x", count: 40))"}"#)
    )
    check(long.outputSuffix.count == 32, "image suffix clamps to 32 characters")

    let empty = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"outputSuffix":""}"#)
    )
    check(empty.outputSuffix == "", "empty image suffix is allowed")

    let backslash = try ImageProcessorOptions.parse(
        try imageProcessorConfig(#"{"outputSuffix":"a\\b"}"#)
    )
    check(backslash.outputSuffix == "ab", "image suffix strips backslashes")
} catch {
    check(false, "image suffix parsing failed: \(error)")
}

// One-time seeding, including next to an existing quick-access.json.
do {
    let (seedDefaults, seedSuite) = freshDefaults("image-processor-seed")
    defer { seedDefaults.removePersistentDomain(forName: seedSuite) }
    let toolsDir = makeTempDir("image-processor-tools")
    let quick = """
    {"schemaVersion":1,"id":"quick-access","type":"fileMenu","title":"Quick","config":{"root":"~"}}
    """
    try quick.write(
        to: toolsDir.appendingPathComponent("quick-access.json"),
        atomically: true,
        encoding: .utf8
    )

    ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(
        toolsDirectory: toolsDir,
        defaults: seedDefaults
    )

    let imageURL = toolsDir.appendingPathComponent("image-processor.json")
    check(
        FileManager.default.fileExists(atPath: imageURL.path),
        "default image-processor.json is created beside quick-access.json"
    )
    do {
        let config = try ToolConfigLoader.parse(
            data: Data(contentsOf: imageURL),
            filename: "image-processor.json",
            sourceURL: imageURL
        )
        check(config.type == "imageProcessor", "default image config type")
        check(config.id == "image-processor", "default image config id")
        check(config.iconKey == "image", "default image config icon")
        check(config.order == 20, "default image config order")
        check(config.enabled, "default image config is enabled")
        check(config.options["defaultMode"] as? String == "compress", "default image config mode")
        check(config.options["defaultFormat"] as? String == "jpeg", "default image config format")
        check(config.options["defaultQuality"] as? Int == 80, "default image config quality")
        check(config.options["outputSuffix"] as? String == "_compressed", "default image config suffix")
        check(
            seedDefaults.bool(forKey: "KuroCat.Tools.SeededImageProcessorV1"),
            "image seed flag is set"
        )
    } catch {
        check(false, "default image config should parse: \(error)")
    }

    // Deleting the file must not resurrect it once the one-time flag is set.
    try FileManager.default.removeItem(at: imageURL)
    ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(
        toolsDirectory: toolsDir,
        defaults: seedDefaults
    )
    check(
        !FileManager.default.fileExists(atPath: imageURL.path),
        "deleted image config is not recreated"
    )
} catch {
    check(false, "image config seed setup failed: \(error)")
}

// An existing imageProcessor config of any filename suppresses the seed.
do {
    let (seedDefaults, seedSuite) = freshDefaults("image-processor-seed-existing")
    defer { seedDefaults.removePersistentDomain(forName: seedSuite) }
    let toolsDir = makeTempDir("image-processor-tools-existing")
    let custom = """
    {"schemaVersion":1,"id":"custom-image","type":"imageProcessor","title":"Custom","config":{}}
    """
    try custom.write(
        to: toolsDir.appendingPathComponent("custom-image.json"),
        atomically: true,
        encoding: .utf8
    )

    ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(
        toolsDirectory: toolsDir,
        defaults: seedDefaults
    )
    check(
        !FileManager.default.fileExists(
            atPath: toolsDir.appendingPathComponent("image-processor.json").path
        ),
        "existing imageProcessor config suppresses the default seed"
    )
    check(
        seedDefaults.bool(forKey: "KuroCat.Tools.SeededImageProcessorV1"),
        "existing imageProcessor config consumes the seed flag"
    )
} catch {
    check(false, "image config seed-existing setup failed: \(error)")
}

// Unsupported imageProcessor configs are silently skipped on x86_64.
do {
    let dir = makeTempDir("ignore-image-type")
    let text = """
    {"schemaVersion":1,"id":"image-processor","type":"imageProcessor","title":"Images","icon":"image","order":20,"config":{}}
    """
    try text.write(
        to: dir.appendingPathComponent("image-processor.json"),
        atomically: true,
        encoding: .utf8
    )
    let registry = ToolRegistry(directory: dir)
    registry.ignoreUnsupportedType("imageProcessor")
    registry.reload()
    check(registry.tools.isEmpty, "ignored imageProcessor type produces no tools")
    check(registry.issues.isEmpty, "ignored imageProcessor type produces no issues")
} catch {
    check(false, "ignored imageProcessor type setup failed: \(error)")
}

// ToolPreferences image overrides and the global pinned switch.
do {
    let (prefDefaults, prefSuite) = freshDefaults("image-processor-prefs")
    defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
    let prefs = ToolPreferences(defaults: prefDefaults)

    check(
        prefs.imageDefaultFormat(for: "image-processor", fallback: .jpeg) == .jpeg,
        "image default format falls back"
    )
    prefs.setImageDefaultFormat(.png, for: "image-processor")
    check(
        prefs.imageDefaultFormat(for: "image-processor", fallback: .jpeg) == .png,
        "image default format persists"
    )

    check(
        prefs.imageDefaultMode(for: "image-processor", fallback: .compress) == .compress,
        "image default mode falls back"
    )
    prefs.setImageDefaultMode(.convert, for: "image-processor")
    check(
        prefs.imageDefaultMode(for: "image-processor", fallback: .compress) == .convert,
        "image default mode persists"
    )

    check(
        prefs.imageDefaultQuality(for: "image-processor", fallback: 80) == 80,
        "image default quality falls back"
    )
    prefs.setImageDefaultQuality(150, for: "image-processor")
    check(
        prefs.imageDefaultQuality(for: "image-processor", fallback: 80) == 100,
        "image default quality clamps down before persisting"
    )
    prefs.setImageDefaultQuality(0, for: "image-processor")
    check(
        prefs.imageDefaultQuality(for: "image-processor", fallback: 80) == 1,
        "image default quality clamps up before persisting"
    )

    check(
        prefs.imageOutputSuffix(for: "image-processor", fallback: "_compressed") == "_compressed",
        "image output suffix falls back"
    )
    prefs.setImageOutputSuffix("../a/b", for: "image-processor")
    check(
        prefs.imageOutputSuffix(for: "image-processor", fallback: "_compressed") == "ab",
        "image output suffix is sanitized when persisted"
    )

    check(prefs.imageWindowPinned, "image window is pinned by default")
    prefs.setImageWindowPinned(false)
    check(prefs.imageWindowPinned == false, "image window pinned override persists")

    let reloaded = ToolPreferences(defaults: prefDefaults)
    check(
        reloaded.imageDefaultMode(for: "image-processor", fallback: .compress) == .convert,
        "image default mode survives reload"
    )
    check(
        reloaded.imageDefaultFormat(for: "image-processor", fallback: .jpeg) == .png,
        "image default format survives reload"
    )
    check(
        reloaded.imageDefaultQuality(for: "image-processor", fallback: 80) == 1,
        "image default quality survives reload"
    )
    check(
        reloaded.imageOutputSuffix(for: "image-processor", fallback: "_compressed") == "ab",
        "image output suffix survives reload"
    )
    check(reloaded.imageWindowPinned == false, "image window pinned survives reload")
}

// Legacy override JSON without the new image keys still decodes.
do {
    let (prefDefaults, prefSuite) = freshDefaults("image-processor-legacy")
    defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
    let legacy = Data(#"{"showHidden":{"a":true},"sort":{"a":"name"}}"#.utf8)
    prefDefaults.set(legacy, forKey: "KuroCat.ToolOverrides")
    let prefs = ToolPreferences(defaults: prefDefaults)
    check(prefs.showHidden(for: "a", fallback: false), "legacy overrides survive image keys")
    check(
        prefs.imageDefaultFormat(for: "image-processor", fallback: .jpeg) == .jpeg,
        "legacy overrides fall back for image format"
    )
    prefs.setImageDefaultFormat(.png, for: "image-processor")
    check(
        prefs.showHidden(for: "a", fallback: false),
        "legacy overrides survive an image preference write"
    )
}

// MARK: - Image Processor Task 4: ImageCodecBridge & ImageJobCoordinator

#if arch(arm64) && KURO_HAS_IMAGE_CORE

func makeBitmapContext(width: Int, height: Int) -> CGContext {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder32Big.rawValue
    )!
}

func makeCGImage(
    width: Int,
    height: Int,
    pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)
) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let (r, g, b, a) = pixel(x, y)
            let offset = (y * width + x) * 4
            bytes[offset] = r
            bytes[offset + 1] = g
            bytes[offset + 2] = b
            bytes[offset + 3] = a
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGBitmapInfo(
            rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )!
}

func encodeSingleImage(
    _ image: CGImage,
    type: String,
    properties: [CFString: Any]? = nil
) -> Data {
    let data = CFDataCreateMutable(nil, 0)!
    let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
    _ = CGImageDestinationFinalize(destination)
    return data as Data
}

func encodeGIF(frames: [CGImage]) -> Data {
    let data = CFDataCreateMutable(nil, 0)!
    let destination = CGImageDestinationCreateWithData(
        data,
        "com.compuserve.gif" as CFString,
        frames.count,
        nil
    )!
    let frameProperties: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: 0.1,
            kCGImagePropertyGIFUnclampedDelayTime: 0.1
        ]
    ]
    for frame in frames {
        CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
    }
    _ = CGImageDestinationFinalize(destination)
    return data as Data
}

func rgbaBytes(of image: CGImage) -> [UInt8] {
    let width = image.width
    let height = image.height
    let context = makeBitmapContext(width: width, height: height)
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let pointer = context.data!.assumingMemoryBound(to: UInt8.self)
    return Array(UnsafeBufferPointer(start: pointer, count: width * height * 4))
}

func pixel(
    _ bytes: [UInt8],
    width: Int,
    x: Int,
    y: Int
) -> (UInt8, UInt8, UInt8, UInt8) {
    let offset = (y * width + x) * 4
    guard x >= 0, y >= 0, offset >= 0, offset + 3 < bytes.count else {
        return (0, 0, 0, 0)
    }
    return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
}

func pixel(
    _ data: Data,
    width: Int,
    x: Int,
    y: Int
) -> (UInt8, UInt8, UInt8, UInt8) {
    let offset = (y * width + x) * 4
    guard x >= 0, y >= 0, offset >= 0, offset + 3 < data.count else {
        return (0, 0, 0, 0)
    }
    return (
        data[data.startIndex + offset],
        data[data.startIndex + offset + 1],
        data[data.startIndex + offset + 2],
        data[data.startIndex + offset + 3]
    )
}

func imageProperties(_ data: Data) -> [CFString: Any] {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    else { return [:] }
    return properties
}

// Review Focus #1: EXIF orientation 6 (90° CW) round-trip.
do {
    let stored = makeCGImage(width: 40, height: 20) { x, _ in
        x < 20 ? (255, 0, 0, 255) : (0, 0, 255, 255)
    }
    let sourceProperties: [CFString: Any] = [
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifUserComment: "secret-comment"
        ],
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 12.34,
            kCGImagePropertyGPSLatitudeRef: "N"
        ],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake: "TestCam",
            kCGImagePropertyTIFFModel: "KuroCam 1"
        ]
    ]
    let jpeg = encodeSingleImage(stored, type: "public.jpeg", properties: sourceProperties)
    check(jpeg.count > 0, "synthetic orientation JPEG encodes")
    let inputProperties = imageProperties(jpeg)
    let inputTIFF = inputProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    check(
        inputTIFF?[kCGImagePropertyTIFFMake] as? String == "TestCam",
        "source JPEG really carries TIFF Make metadata"
    )

    let decoded = try ImageCodecBridge.decodeUprightRGBA(
        from: .memory(jpeg, filename: "oriented.jpg")
    )
    check(decoded.width == 20 && decoded.height == 40, "EXIF orientation 6 decodes upright to 20x40")
    check(decoded.isAnimated == false, "orientation JPEG is not animated")
    check(decoded.hasAlpha == false, "orientation JPEG has no alpha")
    check(decoded.rgba.count == 20 * 40 * 4, "decoded RGBA length matches the upright size")
    check(decoded.originalBytes == jpeg.count, "decoded payload records the original byte count")
    check(decoded.sourceFormatLabel == "JPEG", "decoded payload reports the source format")

    let metadata = try ImageCodecBridge.inspectMetadata(
        from: .memory(jpeg, filename: "oriented.jpg")
    )
    check(
        metadata.pixelWidth == 20 && metadata.pixelHeight == 40,
        "inspectMetadata reports the upright 20x40 box for orientation 6"
    )

    let topRight = pixel(decoded.rgba, width: 20, x: 19, y: 0)
    check(
        topRight.0 > 200 && topRight.1 < 70 && topRight.2 < 70,
        "stored top-left red lands top-right after rotation, got \(topRight)"
    )
    let bottomRight = pixel(decoded.rgba, width: 20, x: 19, y: 39)
    check(
        bottomRight.2 > 200 && bottomRight.0 < 70,
        "stored top-right blue lands bottom-right after rotation, got \(bottomRight)"
    )

    var settings = ImageProcessSettings()
    settings.format = .jpeg
    settings.quality = 90
    settings.matte = ImageMatteColor(r: 255, g: 255, b: 255)
    let result = try ImageCodecBridge.process(decoded, settings: settings)
    check(result.format == .jpeg, "processed orientation image reports JPEG")
    check(result.width == 20 && result.height == 40, "processed orientation image keeps 20x40")
    check(
        result.previewImage.width == 20 && result.previewImage.height == 40,
        "preview image is a real 20x40 decode"
    )

    let outputProperties = imageProperties(result.data)
    check(
        (outputProperties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 20,
        "output JPEG pixel width is 20"
    )
    check(
        (outputProperties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == 40,
        "output JPEG pixel height is 40"
    )
    let orientation = (outputProperties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
    check(orientation == nil || orientation == 1, "output JPEG has no EXIF rotation")
    check(
        outputProperties[kCGImagePropertyGPSDictionary] == nil,
        "output JPEG strips the GPS dictionary"
    )
    let outputExif = outputProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    check(
        outputExif?[kCGImagePropertyExifUserComment] == nil,
        "output JPEG strips the EXIF comment"
    )
    let outputTIFF = outputProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    check(
        outputTIFF?[kCGImagePropertyTIFFMake] == nil,
        "output JPEG strips TIFF Make"
    )
} catch {
    check(false, "EXIF orientation round-trip failed: \(error)")
}

// All eight EXIF orientations must normalize into upright pixels.
do {
    // Stored quadrants: top-left red, top-right green, bottom-left blue,
    // bottom-right white. Each entry maps a source corner to display coords.
    let quadrants = makeCGImage(width: 40, height: 20) { x, y in
        if y < 10 {
            return x < 20 ? (255, 0, 0, 255) : (0, 255, 0, 255)
        }
        return x < 20 ? (0, 0, 255, 255) : (255, 255, 255, 255)
    }
    let expected: [UInt32: [(String, Int, Int)]] = [
        1: [("red", 0, 0), ("green", 39, 0), ("blue", 0, 19), ("white", 39, 19)],
        2: [("red", 39, 0), ("green", 0, 0), ("blue", 39, 19), ("white", 0, 19)],
        3: [("red", 39, 19), ("green", 0, 19), ("blue", 39, 0), ("white", 0, 0)],
        4: [("red", 0, 19), ("green", 39, 19), ("blue", 0, 0), ("white", 39, 0)],
        5: [("red", 0, 0), ("green", 0, 39), ("blue", 19, 0), ("white", 19, 39)],
        6: [("red", 19, 0), ("green", 19, 39), ("blue", 0, 0), ("white", 0, 39)],
        7: [("red", 19, 39), ("green", 19, 0), ("blue", 0, 39), ("white", 0, 0)],
        8: [("red", 0, 39), ("green", 0, 0), ("blue", 19, 39), ("white", 19, 0)]
    ]
    func matches(_ pixel: (UInt8, UInt8, UInt8, UInt8), _ color: String) -> Bool {
        switch color {
        case "red": return pixel.0 > 180 && pixel.1 < 90 && pixel.2 < 90
        case "green": return pixel.1 > 180 && pixel.0 < 90 && pixel.2 < 90
        case "blue": return pixel.2 > 180 && pixel.0 < 90 && pixel.1 < 90
        case "white": return pixel.0 > 180 && pixel.1 > 180 && pixel.2 > 180
        default: return false
        }
    }
    for orientation in UInt32(1)...UInt32(8) {
        let data = encodeSingleImage(
            quadrants,
            type: "public.jpeg",
            properties: [kCGImagePropertyOrientation: orientation]
        )
        do {
            let decoded = try ImageCodecBridge.decodeUprightRGBA(
                from: .memory(data, filename: "orientation-\(orientation).jpg")
            )
            let swapped = orientation >= 5
            check(
                decoded.width == (swapped ? 20 : 40)
                    && decoded.height == (swapped ? 40 : 20),
                "orientation \(orientation) upright dimensions"
            )
            let metadata = try ImageCodecBridge.inspectMetadata(
                from: .memory(data, filename: "orientation-\(orientation).jpg")
            )
            check(
                metadata.pixelWidth == decoded.width
                    && metadata.pixelHeight == decoded.height,
                "orientation \(orientation) metadata matches the upright decode"
            )
            for (color, x, y) in expected[orientation]! {
                let value = pixel(decoded.rgba, width: decoded.width, x: x, y: y)
                check(
                    matches(value, color),
                    "orientation \(orientation) places \(color) at (\(x),\(y)), got \(value)"
                )
            }
        } catch {
            check(false, "orientation \(orientation) decode failed: \(error)")
        }
    }
}

// Dimension math mirrors the Rust engine, with a pure-Swift fallback.
do {
    var pixels = ImageProcessSettings()
    pixels.resizeMode = .pixels
    pixels.targetWidth = 40
    pixels.targetHeight = 40
    pixels.lockAspect = true
    pixels.noUpscale = true
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 40,
            srcHeight: 80,
            settings: pixels
        ) == (20, 40),
        "pixels mode fits a portrait inside the 40x40 box"
    )
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 80,
            srcHeight: 40,
            settings: pixels
        ) == (40, 20),
        "pixels mode fits a landscape inside the 40x40 box"
    )
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 20,
            srcHeight: 16,
            settings: pixels
        ) == (20, 16),
        "noUpscale keeps a smaller image untouched"
    )

    var percent = ImageProcessSettings()
    percent.resizeMode = .percent
    percent.scalePercent = 50
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 1001,
            srcHeight: 500,
            settings: percent
        ) == (501, 250),
        "percent mode rounds like the Rust engine"
    )

    var maxEdge = ImageProcessSettings()
    maxEdge.resizeMode = .maxEdge
    maxEdge.maxEdge = 100
    maxEdge.noUpscale = true
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 1001,
            srcHeight: 500,
            settings: maxEdge
        ) == (100, 50),
        "maxEdge mode scales the longest edge"
    )

    var none = ImageProcessSettings()
    none.resizeMode = .none
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 40,
            srcHeight: 20,
            settings: none
        ) == (40, 20),
        "none mode keeps the source size"
    )
}

// Review Focus #2: Rust encode paths, white matte, PNG-8 alpha retention.
do {
    let source = makeCGImage(width: 64, height: 64) { x, y in
        if x < 32 && y < 32 { return (255, 0, 0, 0) }
        if x >= 32 && y >= 32 { return (0, 0, 255, 128) }
        // High-entropy pixels so lossless RGBA cannot compress them away and
        // the 32-color palette win is meaningful.
        let hash = UInt32(truncatingIfNeeded: (x &* 374_761_393) ^ (y &* 668_265_263))
        let mixed = (hash ^ (hash >> 13)) &* 1_274_126_177
        return (
            UInt8(mixed & 0xFF),
            UInt8((mixed >> 8) & 0xFF),
            UInt8((mixed >> 16) & 0xFF),
            255
        )
    }
    let png = encodeSingleImage(source, type: "public.png")
    check(png.count > 0, "synthetic alpha PNG encodes")

    let decoded = try ImageCodecBridge.decodeUprightRGBA(
        from: .memory(png, filename: "alpha.png")
    )
    check(decoded.width == 64 && decoded.height == 64, "alpha PNG decodes 64x64")
    check(decoded.hasAlpha, "alpha PNG reports alpha")
    check(decoded.sourceFormatLabel == "PNG", "alpha PNG reports the source format")
    check(
        pixel(decoded.rgba, width: 64, x: 0, y: 0).3 == 0,
        "decoded transparent corner keeps alpha 0"
    )
    check(
        pixel(decoded.rgba, width: 64, x: 63, y: 63).3 == 128,
        "decoded semi-transparent corner keeps alpha 128"
    )

    var jpegSettings = ImageProcessSettings()
    jpegSettings.format = .jpeg
    jpegSettings.quality = 80
    jpegSettings.matte = ImageMatteColor(r: 255, g: 255, b: 255)
    let jpegResult = try ImageCodecBridge.process(decoded, settings: jpegSettings)
    check(jpegResult.format == .jpeg, "JPEG process reports JPEG")
    check(
        jpegResult.previewImage.width == 64 && jpegResult.previewImage.height == 64,
        "JPEG preview is 64x64"
    )
    let jpegPixels = rgbaBytes(of: jpegResult.previewImage)
    let matte = pixel(jpegPixels, width: 64, x: 0, y: 0)
    check(
        matte.0 >= 200 && matte.1 >= 200 && matte.2 >= 200,
        "transparent pixels flatten onto the white matte, got \(matte)"
    )

    var losslessSettings = ImageProcessSettings()
    losslessSettings.format = .png
    losslessSettings.pngLevel = .fast
    let lossless = try ImageCodecBridge.process(decoded, settings: losslessSettings)
    check(lossless.format == .png, "lossless process reports PNG")
    check(
        lossless.previewImage.width == 64 && lossless.previewImage.height == 64,
        "lossless PNG preview is 64x64"
    )
    let losslessProperties = imageProperties(lossless.data)
    check(
        (losslessProperties[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue == true,
        "lossless PNG keeps alpha"
    )

    var paletteSettings = losslessSettings
    paletteSettings.pngReducePalette = true
    paletteSettings.pngMaxColors = 32
    paletteSettings.pngDither = true
    let palette = try ImageCodecBridge.process(decoded, settings: paletteSettings)
    check(
        palette.previewImage.width == 64 && palette.previewImage.height == 64,
        "PNG-8 preview is 64x64"
    )
    check(
        palette.data.count < lossless.data.count,
        "PNG-8 (\(palette.data.count) B) is smaller than lossless (\(lossless.data.count) B)"
    )
    let paletteProperties = imageProperties(palette.data)
    check(
        (paletteProperties[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue == true,
        "PNG-8 keeps an alpha channel"
    )
    let palettePixels = rgbaBytes(of: palette.previewImage)
    check(
        pixel(palettePixels, width: 64, x: 0, y: 0).3 == 0,
        "PNG-8 keeps the fully transparent corner"
    )
    let semiTransparent = pixel(palettePixels, width: 64, x: 63, y: 63).3
    check(
        semiTransparent > 90 && semiTransparent < 170,
        "PNG-8 keeps semi-transparent alpha, got \(semiTransparent)"
    )
} catch {
    check(false, "PNG alpha / matte test failed: \(error)")
}

// Compression-mode format preservation, fallback and batch resolution.
do {
    let pngData = encodeSingleImage(
        makeCGImage(width: 8, height: 8) { _, _ in (10, 20, 30, 128) },
        type: "public.png"
    )
    let jpegData = encodeSingleImage(
        makeCGImage(width: 8, height: 8) { _, _ in (10, 20, 30, 255) },
        type: "public.jpeg"
    )
    let pngMetadata = try ImageCodecBridge.inspectMetadata(
        from: .memory(pngData, filename: "a.png")
    )
    let jpegMetadata = try ImageCodecBridge.inspectMetadata(
        from: .memory(jpegData, filename: "a.jpg")
    )
    check(pngMetadata.sourceFormat == .png, "PNG source format is recognized")
    check(jpegMetadata.sourceFormat == .jpeg, "JPEG source format is recognized")

    check(
        ImageJobCoordinator.compressionFormat(for: pngMetadata) == .png,
        "compress mode keeps PNG"
    )
    check(
        ImageJobCoordinator.compressionFormat(for: jpegMetadata) == .jpeg,
        "compress mode keeps JPEG"
    )

    let webpMetadata = ImageItemMetadata(
        pixelWidth: 8,
        pixelHeight: 8,
        fileBytes: 100,
        sourceFormatLabel: "WEBP",
        sourceFormat: .webp,
        isAnimated: false,
        hasAlpha: true,
        thumbnail: nil
    )
    check(
        ImageJobCoordinator.compressionFormat(for: webpMetadata) == .webp,
        "compress mode keeps WebP"
    )

    let fallbackAlpha = ImageItemMetadata(
        pixelWidth: 10,
        pixelHeight: 10,
        fileBytes: 100,
        sourceFormatLabel: "BMP",
        sourceFormat: nil,
        isAnimated: false,
        hasAlpha: true,
        thumbnail: nil
    )
    let fallbackOpaque = ImageItemMetadata(
        pixelWidth: 10,
        pixelHeight: 10,
        fileBytes: 100,
        sourceFormatLabel: "TIFF",
        sourceFormat: nil,
        isAnimated: false,
        hasAlpha: false,
        thumbnail: nil
    )
    check(
        ImageJobCoordinator.compressionFormat(for: fallbackAlpha) == .png,
        "BMP with alpha falls back to PNG"
    )
    check(
        ImageJobCoordinator.compressionFormat(for: fallbackOpaque) == .jpeg,
        "TIFF without alpha falls back to JPEG"
    )

    var base = ImageProcessSettings()
    base.format = .webp
    let compressPNG = ImageJobCoordinator.effectiveSettings(
        base: base,
        mode: .compress,
        metadata: pngMetadata
    )
    let convertPNG = ImageJobCoordinator.effectiveSettings(
        base: base,
        mode: .convert,
        metadata: pngMetadata
    )
    check(compressPNG.format == .png, "compress mode overrides the target format")
    check(convertPNG.format == .webp, "convert mode uses the target format")

    check(ImageProcessSettings().pngDither, "PNG-8 dither defaults to on")
    check(ImageProcessSettings().pngReducePalette, "PNG-8 palette reduction defaults to on")
}

// WebP encoding, rotation and promised filenames.
do {
    let source = makeCGImage(width: 40, height: 20) { x, _ in
        x < 20 ? (255, 0, 0, 255) : (0, 0, 255, 128)
    }
    let png = encodeSingleImage(source, type: "public.png")
    let decoded = try ImageCodecBridge.decodeUprightRGBA(
        from: .memory(png, filename: "webp-source.png")
    )

    var lossy = ImageProcessSettings()
    lossy.format = .webp
    lossy.quality = 80
    let lossyResult = try ImageCodecBridge.process(decoded, settings: lossy)
    check(lossyResult.format == .webp, "WebP process reports WebP")
    check(
        lossyResult.previewImage.width == 40 && lossyResult.previewImage.height == 20,
        "WebP preview is 40x20"
    )
    check(lossyResult.data.count > 12, "WebP output is non-trivial")
    check(
        String(data: Data(lossyResult.data.prefix(4)), encoding: .ascii) == "RIFF",
        "WebP starts with RIFF"
    )
    check(
        String(
            data: Data(lossyResult.data.dropFirst(8).prefix(4)),
            encoding: .ascii
        ) == "WEBP",
        "WebP has the WEBP signature"
    )

    var lowQuality = lossy
    lowQuality.quality = 20
    let lowResult = try ImageCodecBridge.process(decoded, settings: lowQuality)
    check(
        lowResult.data.count < lossyResult.data.count,
        "lower WebP quality is smaller"
    )

    var lossless = lossy
    lossless.webpLossless = true
    let losslessResult = try ImageCodecBridge.process(decoded, settings: lossless)
    let losslessPixels = rgbaBytes(of: losslessResult.previewImage)
    check(
        pixel(losslessPixels, width: 40, x: 39, y: 0).3 == 128,
        "WebP lossless keeps semi-transparent alpha"
    )

    var rotated = ImageProcessSettings()
    rotated.format = .png
    rotated.rotateQuarterTurns = 1
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 40,
            srcHeight: 20,
            settings: rotated
        ) == (20, 40),
        "90° rotation swaps output dimensions"
    )
    rotated.resizeMode = .maxEdge
    rotated.maxEdge = 20
    rotated.noUpscale = false
    check(
        ImageCodecBridge.computeOutputDimensions(
            srcWidth: 40,
            srcHeight: 20,
            settings: rotated
        ) == (10, 20),
        "max-edge resize runs after 90° rotation"
    )
    rotated.resizeMode = .none
    let rotatedResult = try ImageCodecBridge.process(decoded, settings: rotated)
    check(
        rotatedResult.width == 20 && rotatedResult.height == 40,
        "rotated output is 20x40"
    )
    let rotatedPixels = rgbaBytes(of: rotatedResult.previewImage)
    let topRight = pixel(rotatedPixels, width: 20, x: 19, y: 0)
    check(
        topRight.0 > 200 && topRight.2 < 80,
        "clockwise rotation maps red to the top-right, got \(topRight)"
    )
}

// Review Focus #3: unique naming and mixed-aspect batch export.
do {
    let directory = URL(fileURLWithPath: "/tmp/kurocat-image-output", isDirectory: true)
    let resolve: (String, ImageOutputFormat, String, Set<String>) -> String = {
        sourceName, format, suffix, existing in
        ImageCodecBridge.resolveUniqueOutputURL(
            directory: directory,
            sourceName: sourceName,
            format: format,
            suffix: suffix,
            fileExists: { existing.contains($0) }
        ).lastPathComponent
    }
    check(resolve("a.png", .jpeg, "_compressed", []) == "a.jpg", "format change drops the suffix")
    check(
        resolve("a.png", .png, "_compressed", []) == "a_compressed.png",
        "same format inserts the suffix"
    )
    check(
        resolve("a.png", .png, "_compressed", ["a_compressed.png"]) == "a_compressed_1.png",
        "collision numbering starts at 1"
    )
    check(
        resolve(
            "a.png",
            .png,
            "_compressed",
            ["a_compressed.png", "a_compressed_1.png"]
        ) == "a_compressed_2.png",
        "collision numbering increments"
    )
    check(
        resolve("a.jpg", .jpeg, "_compressed", []) == "a_compressed.jpg",
        "jpg and jpeg are treated as the same extension"
    )
    check(
        resolve("a.png", .jpeg, "", []) == "a.jpg",
        "empty suffix still replaces a different extension"
    )
    check(resolve("a.png", .png, "", []) == "a.png", "empty suffix keeps the same name")
    check(resolve("a.png", .png, "../x/y", []) == "a_xy.png", "suffix is sanitized")
}

do {
    let sourceDirectory = makeTempDir("image-batch-source")
    let outputDirectory = makeTempDir("image-batch-output")

    func writePNG(width: Int, height: Int, name: String) throws -> URL {
        let image = makeCGImage(width: width, height: height) { x, y in
            (
                UInt8((x * 5 + y * 11) % 256),
                UInt8((x * 13 + y * 7) % 256),
                UInt8((x * 3 + y * 17) % 256),
                255
            )
        }
        let url = sourceDirectory.appendingPathComponent(name)
        try encodeSingleImage(image, type: "public.png").write(to: url)
        return url
    }

    let portrait = try writePNG(width: 40, height: 80, name: "portrait.png")
    let landscape = try writePNG(width: 80, height: 40, name: "landscape.png")
    let tiny = try writePNG(width: 20, height: 16, name: "tiny.png")
    let originals = try [portrait, landscape, tiny].map { try Data(contentsOf: $0) }

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(portrait), .file(landscape), .file(tiny)])
    check(coordinator.items.count == 3, "coordinator queues three items")
    check(coordinator.selectedID == coordinator.items.first?.id, "first queued item is selected")

    var settings = ImageProcessSettings()
    settings.format = .png
    settings.pngLevel = .fast
    settings.resizeMode = .pixels
    settings.targetWidth = 40
    settings.targetHeight = 40
    settings.lockAspect = true
    settings.noUpscale = true
    coordinator.settings = settings
    check(
        ImageJobCoordinator.maxBatchConcurrency == 2,
        "batch export runs at most two jobs at once"
    )

    let semaphore = DispatchSemaphore(value: 0)
    var summary: BatchExportSummary?
    coordinator.exportBatch(toDirectory: outputDirectory, completion: {
        summary = $0
        semaphore.signal()
    })
    check(
        semaphore.wait(timeout: .now() + 30) == .success,
        "batch export completes within the timeout"
    )
    check(summary?.succeeded == 3, "batch export succeeds for all three images")
    check(summary?.failed == 0, "batch export reports no failures")
    check(summary?.outputURLs.count == 3, "batch export returns three output URLs")
    check(
        summary?.totalOriginalBytes == originals.reduce(0) { $0 + $1.count },
        "batch summary records the original bytes"
    )

    let expected: [(String, Int, Int)] = [
        ("portrait_compressed.png", 20, 40),
        ("landscape_compressed.png", 40, 20),
        ("tiny_compressed.png", 20, 16)
    ]
    var outputBytes = 0
    for (name, width, height) in expected {
        let url = outputDirectory.appendingPathComponent(name)
        check(
            FileManager.default.fileExists(atPath: url.path),
            "batch output \(name) exists"
        )
        if let data = try? Data(contentsOf: url) {
            outputBytes += data.count
            let properties = imageProperties(data)
            check(
                (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == width,
                "\(name) width is \(width)"
            )
            check(
                (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == height,
                "\(name) height is \(height)"
            )
        } else {
            check(false, "batch output \(name) is readable")
        }
    }
    check(
        summary?.totalOutputBytes == outputBytes,
        "batch summary records the encoded output bytes"
    )
    check(
        summary?.totalSavedBytes ==
            (summary?.totalOriginalBytes ?? 0) - (summary?.totalOutputBytes ?? 0),
        "batch summary derives total savings from both sides"
    )
    let after = try [portrait, landscape, tiny].map { try Data(contentsOf: $0) }
    check(after == originals, "batch export leaves original files untouched")
} catch {
    check(false, "batch export test failed: \(error)")
}

// Batch exports get a unique wrapper folder so they never scatter files into
// the user's chosen directory or collide with its existing structure.
do {
    let parent = makeTempDir("export-wrapper")
    let date = Date(timeIntervalSince1970: 0)
    let first = try ImageExportDirectory.makeWrapper(in: parent, date: date)
    let second = try ImageExportDirectory.makeWrapper(in: parent, date: date)
    check(first != second, "export wrapper avoids name collisions")
    var isDirectory: ObjCBool = false
    check(
        FileManager.default.fileExists(atPath: first.path, isDirectory: &isDirectory)
            && isDirectory.boolValue,
        "export wrapper is created as a directory"
    )
    check(
        first.lastPathComponent.hasPrefix("KuroCat Export "),
        "export wrapper has a clear name"
    )
} catch {
    check(false, "export wrapper setup failed: \(error)")
}

// Rotation actions used to crash with a Swift exclusivity violation because
// two inout accesses aliased `coordinator.settings.targetWidth/Height`.
do {
    _ = NSApplication.shared
    let directory = makeTempDir("image-rotate-action")
    let sourceURL = directory.appendingPathComponent("rotate.png")
    let image = makeCGImage(width: 16, height: 12) { _, _ in (20, 40, 60, 255) }
    try encodeSingleImage(image, type: "public.png").write(to: sourceURL)

    let controller = ImageProcessorWindowController(
        toolID: "rotate-probe",
        defaults: ImageProcessorOptions(
            defaultMode: .compress,
            defaultFormat: .jpeg,
            defaultQuality: 80,
            outputSuffix: "_compressed"
        )
    )
    controller.ingestDroppedURLs([sourceURL])
    _ = controller.window?.layoutIfNeeded()
    _ = controller.perform(NSSelectorFromString("rotateRightTapped"))
    _ = controller.perform(NSSelectorFromString("rotateRightTapped"))
    _ = controller.perform(NSSelectorFromString("rotateLeftTapped"))
    _ = controller.perform(NSSelectorFromString("rotateRightTapped"))
    check(true, "rotate actions do not trip Swift exclusivity")
} catch {
    check(false, "rotate action test failed: \(error)")
}

// Single export must resolve the same per-item format as preview / batch.
do {
    let directory = makeTempDir("image-export-single-compress")
    let sourceURL = directory.appendingPathComponent("single.png")
    let image = makeCGImage(width: 16, height: 12) { _, _ in (30, 60, 90, 128) }
    try encodeSingleImage(image, type: "public.png").write(to: sourceURL)

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(sourceURL)])
    coordinator.mode = .compress
    // The convert target is deliberately different from the source format.
    coordinator.settings.format = .jpeg
    let outputURL = directory.appendingPathComponent("single-out.bin")
    _ = try coordinator.exportSingle(to: outputURL)
    let data = try Data(contentsOf: outputURL)
    check(
        data.starts(with: [0x89, 0x50, 0x4E, 0x47]),
        "exportSingle preserves the source PNG in compress mode"
    )
} catch {
    check(false, "single export compress test failed: \(error)")
}

// An EXIF-rotated source must seed the resize box with the displayed (upright)
// box. Seeding the stored 40x20 box would silently downscale the 20x40 portrait
// to 10x20 as soon as "Resize" + lock-aspect is enabled.
do {
    let sourceDirectory = makeTempDir("image-exif-batch-source")
    let outputDirectory = makeTempDir("image-exif-batch-output")
    let stored = makeCGImage(width: 40, height: 20) { x, _ in
        x < 20 ? (255, 0, 0, 255) : (0, 0, 255, 255)
    }
    let jpeg = encodeSingleImage(
        stored,
        type: "public.jpeg",
        properties: [kCGImagePropertyOrientation: 6]
    )
    let sourceURL = sourceDirectory.appendingPathComponent("portrait.jpg")
    try jpeg.write(to: sourceURL)

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(sourceURL)])
    let metadata = coordinator.items[0].metadata
    check(
        metadata.pixelWidth == 20 && metadata.pixelHeight == 40,
        "queue metadata for an EXIF-rotated image uses the upright box"
    )

    var settings = ImageProcessSettings()
    settings.format = .jpeg
    settings.quality = 90
    settings.resizeMode = .pixels
    settings.targetWidth = metadata.pixelWidth
    settings.targetHeight = metadata.pixelHeight
    settings.lockAspect = true
    settings.noUpscale = true
    coordinator.settings = settings

    let semaphore = DispatchSemaphore(value: 0)
    var summary: BatchExportSummary?
    coordinator.exportBatch(toDirectory: outputDirectory, completion: {
        summary = $0
        semaphore.signal()
    })
    check(
        semaphore.wait(timeout: .now() + 30) == .success,
        "EXIF batch export completes"
    )
    check(summary?.succeeded == 1, "EXIF batch export succeeds")
    let outputURL = summary?.outputURLs.first
    if let outputURL, let data = try? Data(contentsOf: outputURL) {
        let properties = imageProperties(data)
        check(
            (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 20,
            "EXIF batch output keeps the displayed width"
        )
        check(
            (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == 40,
            "EXIF batch output keeps the displayed height"
        )
    } else {
        check(false, "EXIF batch output is readable")
    }
} catch {
    check(false, "EXIF batch box test failed: \(error)")
}

// Names reserved earlier in the same batch must not collide under concurrency.
do {
    let firstDirectory = makeTempDir("image-batch-a")
    let secondDirectory = makeTempDir("image-batch-b")
    let outputDirectory = makeTempDir("image-batch-collide")
    let image = makeCGImage(width: 8, height: 8) { _, _ in (10, 20, 30, 255) }
    let data = encodeSingleImage(image, type: "public.png")
    let firstURL = firstDirectory.appendingPathComponent("same.png")
    let secondURL = secondDirectory.appendingPathComponent("same.png")
    try data.write(to: firstURL)
    try data.write(to: secondURL)

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(firstURL), .file(secondURL)])
    var settings = ImageProcessSettings()
    settings.format = .png
    settings.pngLevel = .fast
    coordinator.settings = settings

    let semaphore = DispatchSemaphore(value: 0)
    var summary: BatchExportSummary?
    coordinator.exportBatch(toDirectory: outputDirectory, completion: {
        summary = $0
        semaphore.signal()
    })
    check(
        semaphore.wait(timeout: .now() + 30) == .success,
        "colliding batch export completes"
    )
    check(summary?.succeeded == 2, "colliding batch exports both files")
    check(
        FileManager.default.fileExists(
            atPath: outputDirectory.appendingPathComponent("same_compressed.png").path
        ),
        "first colliding name is reserved"
    )
    check(
        FileManager.default.fileExists(
            atPath: outputDirectory.appendingPathComponent("same_compressed_1.png").path
        ),
        "second colliding name is numbered"
    )
} catch {
    check(false, "colliding batch test failed: \(error)")
}

// Review Focus #5: animated detection, header bomb guard, stale generations.
do {
    let frameA = makeCGImage(width: 8, height: 6) { _, _ in (255, 0, 0, 255) }
    let frameB = makeCGImage(width: 8, height: 6) { _, _ in (0, 0, 255, 255) }
    let gif = encodeGIF(frames: [frameA, frameB])
    check(gif.count > 0, "synthetic animated GIF encodes")
    if let source = CGImageSourceCreateWithData(gif as CFData, nil) {
        check(CGImageSourceGetCount(source) == 2, "synthetic GIF has two frames")
    } else {
        check(false, "synthetic GIF opens")
    }

    let metadata = try ImageCodecBridge.inspectMetadata(
        from: .memory(gif, filename: "anim.gif")
    )
    check(metadata.isAnimated, "animated GIF metadata reports isAnimated")
    check(
        metadata.pixelWidth == 8 && metadata.pixelHeight == 6,
        "animated GIF metadata reports the frame size"
    )
    check(metadata.thumbnail != nil, "animated GIF metadata includes a thumbnail")
    check(metadata.sourceFormatLabel == "GIF", "animated GIF metadata reports the format")
    check(metadata.fileBytes == gif.count, "animated GIF metadata records the file size")

    let decoded = try ImageCodecBridge.decodeUprightRGBA(
        from: .memory(gif, filename: "anim.gif")
    )
    check(decoded.isAnimated, "animated GIF decode reports isAnimated")
    check(decoded.width == 8 && decoded.height == 6, "animated GIF decodes frame 0 cleanly")
    check(decoded.rgba.count == 8 * 6 * 4, "animated GIF frame 0 has RGBA pixels")
} catch {
    check(false, "animated GIF test failed: \(error)")
}

do {
    do {
        try ImageCodecBridge.validateInput(width: 20000, height: 10, fileBytes: 1024)
        check(false, "20000 px width is rejected before pixel allocation")
    } catch {}
    do {
        try ImageCodecBridge.validateInput(width: 100, height: 100, fileBytes: 101 * 1024 * 1024)
        check(false, "101 MB input is rejected before pixel allocation")
    } catch {}
    do {
        try ImageCodecBridge.validateInput(width: 16384, height: 16384, fileBytes: 1024)
        check(false, "100 MP pixel bomb is rejected")
    } catch {}
    do {
        try ImageCodecBridge.validateInput(
            width: 16384,
            height: 6103,
            fileBytes: 100 * 1024 * 1024
        )
    } catch {
        check(false, "inputs inside every limit are accepted: \(error)")
    }
}

do {
    let coordinator = ImageJobCoordinator()
    check(
        ImageJobCoordinator.previewDebounceInterval == 0.15,
        "preview debounce interval is 150 ms"
    )
    let first = coordinator.nextPreviewGeneration()
    let second = coordinator.nextPreviewGeneration()
    check(second == first + 1, "preview generation is monotonic")
    check(
        coordinator.shouldApplyPreview(generation: first) == false,
        "a stale preview generation is discarded"
    )
    check(
        coordinator.shouldApplyPreview(generation: second),
        "the latest preview generation is applied"
    )
    coordinator.clearAll()
    check(
        coordinator.shouldApplyPreview(generation: second) == false,
        "clearAll invalidates pending preview generations"
    )
}

// The preview queue must run on a snapshot taken by the calling (UI) thread:
// mutating `settings` and the queue after scheduling must not affect the job.
do {
    let directory = makeTempDir("image-preview-snapshot")
    let image = makeCGImage(width: 32, height: 24) { _, _ in (40, 120, 200, 255) }
    let url = directory.appendingPathComponent("preview.png")
    try encodeSingleImage(image, type: "public.png").write(to: url)

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(url)])
    let itemID = coordinator.items[0].id

    // Convert mode so the target format comes from settings, not the source.
    coordinator.mode = .convert
    var scheduledSettings = ImageProcessSettings()
    scheduledSettings.format = .jpeg
    scheduledSettings.quality = 70
    coordinator.settings = scheduledSettings

    let semaphore = DispatchSemaphore(value: 0)
    let lock = NSLock()
    var delivered: ProcessedImageResult?
    coordinator.schedulePreview { result in
        lock.lock()
        delivered = result
        lock.unlock()
        semaphore.signal()
    }

    // Mutate both queue-owned values before the 150 ms debounce fires.
    var mutatedSettings = scheduledSettings
    mutatedSettings.format = .png
    mutatedSettings.pngLevel = .fast
    coordinator.settings = mutatedSettings
    coordinator.removeItem(id: itemID)
    check(coordinator.items.isEmpty, "queue mutation after scheduling is applied immediately")

    check(
        semaphore.wait(timeout: .now() + 30) == .success,
        "snapshotted preview still completes after the queue changed"
    )
    lock.lock()
    let result = delivered
    lock.unlock()
    check(
        result?.format == .jpeg,
        "preview uses the settings snapshotted at scheduling time"
    )
    check(
        result?.width == 32 && result?.height == 24,
        "snapshotted preview still renders the queued source"
    )
} catch {
    check(false, "preview snapshot test failed: \(error)")
}

// A cleared coordinator cancels the pending debounced preview entirely.
do {
    let coordinator = ImageJobCoordinator()
    let semaphore = DispatchSemaphore(value: 0)
    let lock = NSLock()
    var called = false
    coordinator.schedulePreview { _ in
        lock.lock()
        called = true
        lock.unlock()
        semaphore.signal()
    }
    coordinator.clearAll()
    check(
        semaphore.wait(timeout: .now() + 1) == .timedOut,
        "a cleared coordinator never delivers the pending preview"
    )
    lock.lock()
    let didCall = called
    lock.unlock()
    check(didCall == false, "a cleared coordinator does not invoke the preview callback")
}

// Only the selected item's full RGBA buffer is ever cached.
do {
    let directory = makeTempDir("image-active-cache")
    let imageA = makeCGImage(width: 40, height: 80) { _, _ in (1, 2, 3, 255) }
    let imageB = makeCGImage(width: 80, height: 40) { _, _ in (4, 5, 6, 255) }
    let urlA = directory.appendingPathComponent("a.png")
    let urlB = directory.appendingPathComponent("b.png")
    try encodeSingleImage(imageA, type: "public.png").write(to: urlA)
    try encodeSingleImage(imageB, type: "public.png").write(to: urlB)

    let coordinator = ImageJobCoordinator()
    try coordinator.addSources([.file(urlA), .file(urlB)])
    check(coordinator.items[0].displayName == "a.png", "queue item keeps the display name")
    check(coordinator.items[0].metadata.thumbnail != nil, "queue item keeps a thumbnail")
    check(
        coordinator.items[0].metadata.pixelWidth == 40
            && coordinator.items[0].metadata.pixelHeight == 80,
        "queue item keeps metadata"
    )

    let firstID = coordinator.items[0].id
    let secondID = coordinator.items[1].id
    _ = try coordinator.decodedPayload(for: firstID)
    check(
        coordinator.activeDecodedByteCount == 40 * 80 * 4,
        "active cache holds the first decoded item"
    )
    _ = try coordinator.decodedPayload(for: secondID)
    check(
        coordinator.activeDecodedByteCount == 80 * 40 * 4,
        "active cache replaces the previous item instead of accumulating"
    )
    coordinator.clearAll()
    check(coordinator.activeDecodedByteCount == 0, "clearAll releases the active RGBA buffer")
    check(coordinator.items.isEmpty, "clearAll empties the queue")
} catch {
    check(false, "active cache test failed: \(error)")
}

#endif

// MARK: - Image Processor Task 5: SplitCompareViewport & ImageSizeDeltaFormatter

do {
    // Fit mode scales a large image down to the view and centres it.
    var viewport = SplitCompareViewport()
    let viewSize = CGSize(width: 800, height: 600)
    let largeImage = CGSize(width: 1600, height: 1200)
    check(viewport.fitMode, "split viewport starts in fit mode")
    check(viewport.dividerFraction == 0.5, "split viewport starts centred")
    check(
        abs(viewport.effectiveScale(viewSize: viewSize, imageSize: largeImage) - 0.5) < 0.0001,
        "fit scale shrinks a large image to the view"
    )
    check(
        viewport.imageRect(viewSize: viewSize, imageSize: largeImage)
            == CGRect(x: 0, y: 0, width: 800, height: 600),
        "fit rect fills the view"
    )

    // 1:1 actual size centres the image in the view.
    viewport.fitMode = false
    viewport.zoom = 1
    let smallImage = CGSize(width: 400, height: 300)
    let actualRect = viewport.imageRect(viewSize: viewSize, imageSize: smallImage)
    check(
        actualRect == CGRect(x: 200, y: 150, width: 400, height: 300),
        "actual size centres a smaller image"
    )

    // Zoom and divider clamping.
    viewport.zoom = 20
    check(viewport.zoom == 8.0, "zoom clamps at 800%")
    viewport.zoom = 0.01
    check(viewport.zoom == 0.1, "zoom clamps at 10%")
    viewport.dividerFraction = 1.5
    check(viewport.dividerFraction == 1.0, "divider clamps at the right edge")
    viewport.dividerFraction = -0.5
    check(viewport.dividerFraction == 0.0, "divider clamps at the left edge")

    // Zooming around the centre keeps the centre fixed.
    var centred = SplitCompareViewport()
    centred.fitMode = false
    centred.zoom = 1
    centred.setZoom(
        2,
        around: CGPoint(x: 400, y: 300),
        viewSize: viewSize,
        imageSize: smallImage
    )
    check(!centred.fitMode, "manual zoom leaves fit mode")
    check(centred.zoom == 2, "manual zoom applies the requested scale")
    check(
        centred.imageRect(viewSize: viewSize, imageSize: smallImage)
            == CGRect(x: 0, y: 0, width: 800, height: 600),
        "zooming around the centre keeps the centre fixed"
    )

    // Zooming around a corner keeps the image point under the cursor fixed.
    var corner = SplitCompareViewport()
    corner.fitMode = false
    corner.zoom = 1
    corner.setZoom(
        2,
        around: CGPoint(x: 200, y: 150),
        viewSize: viewSize,
        imageSize: smallImage
    )
    check(
        corner.imageRect(viewSize: viewSize, imageSize: smallImage)
            == CGRect(x: 200, y: 150, width: 800, height: 600),
        "zooming around a corner keeps that corner under the cursor"
    )

    // setZoom also clamps.
    corner.setZoom(100, around: .zero, viewSize: viewSize, imageSize: smallImage)
    check(corner.zoom == 8.0, "setZoom clamps at 800%")
}

do {
    let smaller = ImageSizeDeltaFormatter.format(
        originalBytes: 1_840_000,
        outputBytes: 246_000,
        srcSize: (2560, 1440),
        dstSize: (2560, 1440),
        srcFormat: "PNG",
        dstFormat: .jpeg
    )
    check(
        smaller.text == "PNG 2560×1440 · 1.84 MB → JPEG · 246 KB -87%",
        "smaller output formats the Squoosh comparison line"
    )
    check(smaller.isSmaller == true, "smaller output reports isSmaller true")

    let larger = ImageSizeDeltaFormatter.format(
        originalBytes: 200_000,
        outputBytes: 230_000,
        srcSize: (100, 100),
        dstSize: (100, 100),
        srcFormat: "JPEG",
        dstFormat: .png
    )
    check(
        larger.text == "JPEG 100×100 · 200 KB → PNG · 230 KB +15%",
        "larger output uses a plus sign"
    )
    check(larger.isSmaller == false, "larger output reports isSmaller false")

    let equal = ImageSizeDeltaFormatter.format(
        originalBytes: 50_000,
        outputBytes: 50_000,
        srcSize: (64, 64),
        dstSize: (64, 64),
        srcFormat: "PNG",
        dstFormat: .png
    )
    check(
        equal.text == "PNG 64×64 · 50 KB → PNG · 50 KB 0%",
        "equal output formats 0%"
    )
    check(equal.isSmaller == nil, "equal output has no smaller/larger state")

    let resized = ImageSizeDeltaFormatter.format(
        originalBytes: 1_000_000,
        outputBytes: 500_000,
        srcSize: (2560, 1440),
        dstSize: (1280, 720),
        srcFormat: "PNG",
        dstFormat: .jpeg
    )
    check(
        resized.text == "PNG 2560×1440 · 1.00 MB → JPEG 1280×720 · 500 KB -50%",
        "resized output includes the destination dimensions"
    )
    check(resized.isSmaller == true, "resized output still reports isSmaller")

    let unknown = ImageSizeDeltaFormatter.format(
        originalBytes: 0,
        outputBytes: 0,
        srcSize: (10, 10),
        dstSize: (10, 10),
        srcFormat: "PNG",
        dstFormat: .jpeg
    )
    check(unknown.isSmaller == nil, "zero original bytes has no delta state")
    check(!unknown.text.contains("%"), "zero original bytes omits the percentage")
}

// MARK: - Image Processor Task 6: ImageInputScanner

do {
    let dir = makeTempDir("image-scan")
    let nested = dir.appendingPathComponent("nested", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

    let imageNames = [
        "a.png", "b.JPG", "c.jpeg", "d.heic", "e.webp",
        "f.gif", "g.tiff", "h.bmp", "i.avif"
    ]
    for name in imageNames {
        _ = FileManager.default.createFile(
            atPath: dir.appendingPathComponent(name).path,
            contents: Data([0])
        )
    }
    try "not an image".write(
        to: dir.appendingPathComponent("note.txt"),
        atomically: true,
        encoding: .utf8
    )
    _ = FileManager.default.createFile(
        atPath: nested.appendingPathComponent("nested.png").path,
        contents: Data([0])
    )

    let scanned = ImageInputScanner.expandURLs([dir])
    let scannedNames = Set(scanned.map(\.lastPathComponent))
    check(scanned.count == imageNames.count, "directory scan keeps every supported image")
    check(
        Set(scanned.map { $0.pathExtension.lowercased() })
            == Set(["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "bmp", "avif"]),
        "directory scan includes all supported extensions"
    )
    check(!scannedNames.contains("note.txt"), "directory scan skips non-image files")
    check(
        !scannedNames.contains("nested.png"),
        "directory scan does not descend into nested subdirectories"
    )

    let duplicates = ImageInputScanner.expandURLs([
        dir.appendingPathComponent("a.png"),
        dir.appendingPathComponent("a.png"),
        dir.appendingPathComponent("./a.png")
    ])
    check(duplicates.count == 1, "standardized duplicate URLs are deduplicated")
    check(duplicates.first?.lastPathComponent == "a.png", "deduplicated URL is kept")

    check(
        ImageInputScanner.expandURLs([dir.appendingPathComponent("note.txt")]).isEmpty,
        "explicit non-image file is skipped"
    )
    check(
        ImageInputScanner.expandURLs([dir], maxFiles: 3).count == 3,
        "maxFiles caps the expanded result"
    )
    check(
        ImageInputScanner.expandURLs([dir], maxFiles: 0).isEmpty,
        "maxFiles zero returns no files"
    )

    let bulk = makeTempDir("image-scan-bulk")
    for index in 0..<205 {
        _ = FileManager.default.createFile(
            atPath: bulk.appendingPathComponent("img-\(index).png").path,
            contents: Data([0])
        )
    }
    check(
        ImageInputScanner.expandURLs([bulk]).count == 200,
        "default scan caps at 200 images"
    )
} catch {
    check(false, "image input scanner setup failed: \(error)")
}

// MARK: - Cat image drop classification

do {
    let dir = makeTempDir("cat-image-drop")
    let emptyDir = dir.appendingPathComponent("empty", isDirectory: true)
    try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)

    let pngURL = dir.appendingPathComponent("photo.PNG")
    _ = FileManager.default.createFile(atPath: pngURL.path, contents: Data([0]))
    let noteURL = dir.appendingPathComponent("note.txt")
    _ = FileManager.default.createFile(atPath: noteURL.path, contents: Data([0]))

    check(ImageInputScanner.isSupportedImage(pngURL), "uppercase PNG extension is supported")
    check(
        ImageInputScanner.isSupportedImage(dir.appendingPathComponent("x.webp")),
        "webp extension is supported"
    )
    check(!ImageInputScanner.isSupportedImage(noteURL), "txt is not a supported image")

    check(
        CatFileDropClassifier.isQuickImageCandidate(pngURL),
        "supported image is a quick drop candidate"
    )
    check(
        CatFileDropClassifier.isQuickImageCandidate(emptyDir),
        "local folder is a quick drop candidate"
    )
    check(
        !CatFileDropClassifier.isQuickImageCandidate(noteURL),
        "non-image file is not a quick drop candidate"
    )

    check(
        CatFileDropClassifier.classify(
            hasSkinURL: true,
            hasImageCandidate: true,
            canAcceptImages: true
        ) == .skin,
        "skin files take priority over images"
    )
    check(
        CatFileDropClassifier.classify(
            hasSkinURL: false,
            hasImageCandidate: true,
            canAcceptImages: true
        ) == .image,
        "image candidate is accepted when the image processor is available"
    )
    check(
        CatFileDropClassifier.classify(
            hasSkinURL: false,
            hasImageCandidate: true,
            canAcceptImages: false
        ) == .none,
        "images are ignored when the image processor is unavailable"
    )

    // The quick check accepts a folder, but the real on-drop expansion must
    // reject one without any processable image instead of opening an empty window.
    check(
        ImageInputScanner.expandURLs([emptyDir]).isEmpty,
        "empty folder expands to no images"
    )
    check(
        ImageInputScanner.expandURLs([dir]).count == 1,
        "on-drop expansion keeps only the image in a mixed folder"
    )
} catch {
    check(false, "cat image drop classification setup failed: \(error)")
}

// MARK: - Dropped batch loader (off-main inspection)

do {
    _ = NSApplication.shared
    let dir = makeTempDir("image-drop-loader")
    let image = makeCGImage(width: 8, height: 8) { _, _ in (10, 20, 30, 255) }
    try encodeSingleImage(image, type: "public.png")
        .write(to: dir.appendingPathComponent("a.png"))
    try encodeSingleImage(image, type: "public.jpeg")
        .write(to: dir.appendingPathComponent("b.jpg"))
    try "not an image".write(
        to: dir.appendingPathComponent("note.txt"),
        atomically: true,
        encoding: .utf8
    )

    let loaded = ImageDroppedBatchLoader.inspect([dir])
    check(loaded.items.count == 2, "dropped batch loader inspects every supported image")
    check(loaded.failures == 0, "dropped batch loader reports no failures for valid images")
    check(
        loaded.items.allSatisfy { $0.metadata.thumbnail != nil },
        "dropped batch loader builds thumbnails"
    )
    check(
        Set(loaded.items.map(\.displayName)) == ["a.png", "b.jpg"],
        "dropped batch loader keeps file names"
    )

    let empty = makeTempDir("image-drop-loader-empty")
    let emptyResult = ImageDroppedBatchLoader.inspect([empty])
    check(emptyResult.items.isEmpty, "empty folder yields no prepared items")

    // A supported extension with corrupt bytes is a counted failure, not a crash.
    let corrupt = dir.appendingPathComponent("broken.png")
    try Data([0, 1, 2]).write(to: corrupt)
    let mixed = ImageDroppedBatchLoader.inspect([corrupt])
    check(
        mixed.items.isEmpty && mixed.failures == 1,
        "corrupt image is counted as a failure"
    )

    // Applying a prepared batch must not re-inspect on the main thread.
    let coordinator = ImageJobCoordinator()
    let added = coordinator.addPreparedItems(loaded.items)
    check(added.count == loaded.items.count, "prepared items append to the queue")
    check(coordinator.items.count == loaded.items.count, "coordinator keeps prepared items")
} catch {
    check(false, "dropped batch loader setup failed: \(error)")
}

check(
    BatchQueueStripView.preferredHeight
        >= BatchQueueStripView.tileSide + 15,
    "queue strip reserves height for the slim scroll indicator"
)

// MARK: - Image Processor Task 6: ImageProcessorTool

#if arch(arm64) && KURO_HAS_IMAGE_CORE

do {
    let toolID = "img-\(UUID().uuidString.prefix(8))"
    let configJSON = """
    {"schemaVersion":1,"id":"\(toolID)","type":"imageProcessor","title":"Images",\
    "icon":"image","order":20,"config":\
    {"defaultFormat":"png","defaultQuality":60,"outputSuffix":"_small"}}
    """
    let config = try parse(configJSON, filename: "image-processor.json", base: optionsBase)
    let made = try ImageProcessorTool.make(config: config)

    check(ImageProcessorTool.typeID == "imageProcessor", "ImageProcessorTool typeID")
    if let tool = made as? ImageProcessorTool {
        check(tool.id == toolID, "ImageProcessorTool keeps id")
        check(tool.title == "Images", "ImageProcessorTool keeps title")
        check(tool.iconKey == "image", "ImageProcessorTool keeps icon")
        check(tool.order == 20, "ImageProcessorTool keeps order")
        check(tool.isEnabled, "ImageProcessorTool keeps enabled")
        check(tool.options.defaultFormat == .png, "ImageProcessorTool parses default format")
        check(tool.options.defaultQuality == 60, "ImageProcessorTool parses default quality")
        check(tool.options.outputSuffix == "_small", "ImageProcessorTool parses output suffix")
        check(tool.acceptsFileDrops, "ImageProcessorTool accepts file drops")
        check(tool.settingsFolderURL == nil, "ImageProcessorTool has no settings folder")
        check(
            tool.effectiveDefaults == tool.options,
            "ImageProcessorTool falls back to config defaults"
        )

        let (prefDefaults, prefSuite) = freshDefaults("image-tool-prefs")
        defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
        let prefs = ToolPreferences(defaults: prefDefaults)
        prefs.setImageDefaultFormat(.gif, for: toolID)
        prefs.setImageDefaultQuality(42, for: toolID)
        prefs.setImageOutputSuffix("_pref", for: toolID)

        let overridden = try ImageProcessorTool(config: config, preferences: prefs)
        check(
            overridden.effectiveDefaults.defaultFormat == .gif,
            "ImageProcessorTool applies default format override"
        )
        check(
            overridden.effectiveDefaults.defaultQuality == 42,
            "ImageProcessorTool applies default quality override"
        )
        check(
            overridden.effectiveDefaults.outputSuffix == "_pref",
            "ImageProcessorTool applies output suffix override"
        )
    } else {
        check(false, "ImageProcessorTool.make returns ImageProcessorTool")
    }
} catch {
    check(false, "ImageProcessorTool make failed: \(error)")
}

#endif

// MARK: - Sticky note button three-state highlight

check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: false, isPressed: false) == 0,
    "idle button has no highlight"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: true, isPressed: false) == 0.08,
    "hovered button uses 0.08 highlight"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: true, isPressed: true) == 0.14,
    "pressed button wins over hover at 0.14"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: false, isHovered: true, isPressed: true) == 0,
    "disabled button never highlights"
)

// MARK: - Sticky note title box width

check(
    StickyNoteTitleBox.width(for: "", fontName: "") == StickyNoteTitleBox.minWidth,
    "empty title box clamps to minimum width"
)
check(
    StickyNoteTitleBox.width(for: "ab", fontName: "") == StickyNoteTitleBox.minWidth,
    "very short title box clamps to minimum width"
)
check(
    StickyNoteTitleBox.width(for: "Hello world", fontName: "") > StickyNoteTitleBox.minWidth
        && StickyNoteTitleBox.width(for: "Hello world", fontName: "") < StickyNoteTitleBox.maxWidth,
    "medium title box sits between bounds"
)
check(
    StickyNoteTitleBox.width(
        for: String(repeating: "长标题", count: 30),
        fontName: ""
    ) == StickyNoteTitleBox.maxWidth,
    "long title box clamps to maximum width"
)

// The title is rendered with `.weight(.semibold)`; the box must leave room
// for the bold face SwiftUI resolves for every selectable font.
for face in StickyNotesInk.faces {
    let bold = NSFontManager.shared.convert(
        StickyNotesInk.body(12.5, fontName: face.bodyName),
        toHaveTrait: .boldFontMask
    )
    let needed = ("Hello world" as NSString).size(withAttributes: [.font: bold]).width
    let box = StickyNoteTitleBox.width(for: "Hello world", fontName: face.bodyName)
    check(
        box - 14 >= needed,
        "title box leaves room for semibold face (\(face.name))"
    )
}

// MARK: - Sticky note panels

if #available(macOS 15.0, *) {
    let pinnedPanel = PinnedNotePanel(
        contentRect: NSRect(x: 0, y: 0, width: 340, height: 300)
    )
    check(
        pinnedPanel.hasShadow == false,
        "pinned note panel draws no hard window shadow"
    )

    let card = CGRect(x: 120, y: 240, width: 340, height: 300)
    let window = PinnedNotePanel.windowFrame(forCardFrame: card)
    check(
        PinnedNotePanel.cardFrame(forWindowFrame: window) == card,
        "pinned card and window frames round-trip"
    )
    check(
        window.width == card.width
            + PinnedNotePanel.shadowInset.left
            + PinnedNotePanel.shadowInset.right
            && window.height == card.height
            + PinnedNotePanel.shadowInset.top
            + PinnedNotePanel.shadowInset.bottom,
        "pinned window expands by the shadow inset"
    )
}

// Regression: the first window layout must not collapse the canvas side.
// Without a minimum width on the left pane, Auto Layout shrank the window to
// the inspector's 257 pt.
do {
    _ = NSApplication.shared
    NSApplication.shared.setActivationPolicy(.accessory)
    let controller = ImageProcessorWindowController(
        toolID: "image-processor-probe",
        defaults: ImageProcessorOptions(
            defaultMode: .compress,
            defaultFormat: .jpeg,
            defaultQuality: 80,
            outputSuffix: "_compressed"
        )
    )
    if let window = controller.window {
        window.layoutIfNeeded()
        check(
            window.frame.width >= ImageProcessorWindowController.minimumSize.width,
            "image window keeps at least its minimum width after the first layout, got \(window.frame.width)"
        )
        check(
            (window.contentView?.frame.width ?? 0)
                >= ImageProcessorWindowController.minimumSize.width,
            "image content view is not collapsed by the first layout"
        )
    } else {
        check(false, "image window controller should create a window")
    }
}

// MARK: - Pinned note resize math

do {
    let base = CGRect(x: 100, y: 200, width: 400, height: 300)
    let minSize = CGSize(width: 300, height: 200)

    check(
        PinnedResizeEdge.right.resizedFrame(base, delta: CGSize(width: 20, height: 0), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 420, height: 300),
        "right edge grows width"
    )
    check(
        PinnedResizeEdge.left.resizedFrame(base, delta: CGSize(width: 20, height: 0), minSize: minSize)
            == CGRect(x: 120, y: 200, width: 380, height: 300),
        "left edge moves origin and shrinks width"
    )
    check(
        PinnedResizeEdge.bottom.resizedFrame(base, delta: CGSize(width: 0, height: 10), minSize: minSize)
            == CGRect(x: 100, y: 210, width: 400, height: 290),
        "bottom edge moves origin and shrinks height"
    )
    check(
        PinnedResizeEdge.top.resizedFrame(base, delta: CGSize(width: 0, height: 10), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 400, height: 310),
        "top edge grows height"
    )
    check(
        PinnedResizeEdge.left.resizedFrame(base, delta: CGSize(width: 200, height: 0), minSize: minSize)
            == CGRect(x: 200, y: 200, width: 300, height: 300),
        "left edge clamps to minimum width"
    )
    check(
        PinnedResizeEdge.right.resizedFrame(base, delta: CGSize(width: -200, height: 0), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 300, height: 300),
        "right edge clamps to minimum width"
    )
    check(
        PinnedResizeEdge.bottomLeft.resizedFrame(base, delta: CGSize(width: -30, height: 20), minSize: minSize)
            == CGRect(x: 70, y: 220, width: 430, height: 280),
        "bottom-left corner adjusts both axes"
    )
    check(
        PinnedResizeEdge.top.resizedFrame(base, delta: CGSize(width: 0, height: -200), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 400, height: 200),
        "top edge clamps to minimum height"
    )
    check(
        PinnedResizeEdge.bottom.resizedFrame(base, delta: CGSize(width: 0, height: 200), minSize: minSize)
            == CGRect(x: 100, y: 300, width: 400, height: 200),
        "bottom edge clamps to minimum height"
    )

    let card = CGRect(x: 100, y: 200, width: 400, height: 300)
    check(
        PinnedResizeEdge.edge(at: CGPoint(x: 300, y: 350), in: card) == nil,
        "card center is not a resize zone"
    )
    check(PinnedResizeEdge.edge(at: CGPoint(x: 300, y: 202), in: card) == .top, "top edge hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 300, y: 498), in: card) == .bottom, "bottom edge hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 102, y: 350), in: card) == .left, "left edge hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 498, y: 350), in: card) == .right, "right edge hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 102, y: 202), in: card) == .topLeft, "top-left corner hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 498, y: 202), in: card) == .topRight, "top-right corner hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 102, y: 498), in: card) == .bottomLeft, "bottom-left corner hit")
    check(PinnedResizeEdge.edge(at: CGPoint(x: 498, y: 498), in: card) == .bottomRight, "bottom-right corner hit")
    check(
        PinnedResizeEdge.edge(at: CGPoint(x: 102, y: 493), in: card) == .left,
        "bottom corner band is only edge-thickness tall"
    )
    check(
        PinnedResizeEdge.edge(at: CGPoint(x: 120, y: 202), in: card) == .top,
        "edge band starts beyond the corner width"
    )
}

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all tool tests passed")

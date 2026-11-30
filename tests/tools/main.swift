import Foundation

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

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all tool tests passed")

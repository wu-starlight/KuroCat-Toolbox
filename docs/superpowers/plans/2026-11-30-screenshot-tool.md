# KuroCat Snipaste 风格截图工具实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 KuroCat Tools 中新增 macOS 14+ 专属的 Snipaste 风格截图工具（`type: "screenshot"`）：冻结多屏遮罩、窗口吸附、放大镜取色、9 种可二次编辑标注、双层工具栏、复制/保存/多窗口贴图。

**Architecture:** 纯逻辑放在 `ScreenshotCore.swift`（配置、OS 门控、坐标、放大镜、工具栏布局、贴图数学）、`CaptureSessionModel.swift`（选区状态机）与 `AnnotationEngine.swift`（标注对象、命中、变换、局部擦除、Undo/Redo、渲染）。AppKit/ScreenCaptureKit 层由 `ScreenCaptureEngine`、`CaptureOverlayController`、`CaptureCanvasView`、`CaptureToolbarView`、`PinWindowManager` 与 `ScreenshotTool` 组成，通过现有 `KuroTool` / `ToolRegistry` / `HotKeyManager` 接入。所有 macOS 14 专属 API 均包在 `@available(macOS 14.0, *)` 中，主程序仍以 `macos11.0` 部署目标弱链接 `ScreenCaptureKit`。

**Tech Stack:** Swift 5、AppKit、CoreGraphics、CoreImage、ScreenCaptureKit（`SCScreenshotManager`，weak link）、Carbon、`swiftc` 直编（无 SPM/第三方包）。

**Spec:** [docs/superpowers/specs/2026-11-30-screenshot-tool-design.md](../specs/2026-11-30-screenshot-tool-design.md)

## Global Constraints

- 主程序部署目标保持 `arm64-apple-macos11.0` / `x86_64-apple-macos11.0`；截图工具所有 ScreenCaptureKit 代码必须 `@available(macOS 14.0, *)`。
- `build.sh` 新增 `-framework CoreImage` 与 `-Xlinker -weak_framework -Xlinker ScreenCaptureKit`；`otool -L` 必须显示 `ScreenCaptureKit ... (weak)`。
- macOS 11–13：不注册 `ScreenshotTool`、不播种 `screenshot.json`、不注册快捷键；`ToolRegistry.ignoreUnsupportedType("screenshot")` 静默忽略用户同步来的配置，不产生 `ToolLoadIssue`。
- 仅新增「屏幕录制」权限；窗口吸附只用 `CGWindowListCopyWindowInfo`，禁止 Accessibility / `AXUIElement`。
- 默认快捷键 `⌃⌥A`（`keyCode: 0`、`controlKey | optionKey`），一次性播种键 `KuroCat.ScreenshotHotkeySeeded`；用户清除后不得复活。
- 所有新增文案必须 `L(zh, en, ru)` / `tr(zh, en, ru)` 三语。
- 标注坐标全部使用「选区左下角为原点的局部逻辑点」（AppKit 坐标系，画布预览与离屏 `CGContext` 导出统一不翻转；文字使用 `NSGraphicsContext(cgContext:flipped: false)`）；导出时按屏幕 `backingScaleFactor` 放大到原生像素。
- 贴图上限 32 张；缩放钳制 `0.20...5.00`，透明度钳制 `0.20...1.00`。
- 工具栏主栏尺寸 `470 × 40`、二级栏 `430 × 34`、两栏间距 `6pt`；工具栏优先位于选区下方右对齐（间距 `8pt`），其次上方，最后选区内部右下角（内边距 `10pt`）。
- 不修改 `shared/rig.json`、`CatRenderer` 拖拽/喷枪红线、皮肤格式、自动更新校验逻辑。
- 本功能为原创实现，不复制 GPLv3 / 无协议项目源码；若后续改编 MIT 代码，必须更新 `THIRD_PARTY_NOTICES.md` 与文件头（本计划不引入外部源码）。

## Review Focus

1. **多屏混合 Retina 的 Quartz ↔ AppKit 坐标翻转**：窗口吸附矩形、选区与导出像素必须落在光标所在屏幕，Retina 屏导出尺寸等于逻辑尺寸 × scale；原点计算错误会让选区偏移或导出糊图（Task 2/3/6/10 的测试钉住）。
2. **屏幕录制权限被拒绝**：不得出现永久黑屏遮罩或无法退出的会话；应弹本地化引导、可跳转系统设置，并立刻恢复前台应用（Task 5/10 测试与手工验收钉住）。
3. **异常退出与重入**：Esc / 右键取消 / 显示器热插拔 / 第二次触发都必须只保留一套遮罩，清理所有面板并归还焦点（Task 3/10 钉住）。
4. **标注二次编辑后的局部擦除跟随**：平移/缩放已局部擦除的对象时，擦除缺口必须随对象同步移动且可单步撤销；删空后 Undo 可恢复（Task 4 钉住）。
5. **贴图的生命周期**：达到 32 张必须提示而不是崩溃；关闭贴图立即释放图像；贴图窗口必须被截图排除规则「保留」而非吞掉（Task 5/9 钉住）。

---

### Task 1: Tools 框架扩展（门控、播种、图标、快捷键、配置覆盖、右键菜单协议）

**Files:**
- Create: `Sources/Tools/Screenshot/ScreenshotCore.swift`（本任务只放 `ScreenshotAvailability` / `ScreenshotImageFormat` / `ScreenshotOptions`）
- Modify: `Sources/Tools/ToolModel.swift:38`（新增播种键与 `ensureDefaultScreenshotConfigIfNeeded`）、`:341`（图标键 `screenshot`）、`:394`（`KuroTool` 右键菜单协议）、`:408`（`ToolRegistry.ignoreUnsupportedType`）、`:492`（`ToolPreferences` 截图覆盖）
- Modify: `Sources/Tools/HotKeyManager.swift:27`（默认组合与一次性播种）
- Modify: `Sources/Tools/ToolRailController.swift:95,236`（`onOpenSettings` 带 toolID；右键菜单拼装扩展项）
- Modify: `build.sh:103`（`SWIFT_SOURCES` 追加 `Sources/Tools/Screenshot/ScreenshotCore.swift`，后续任务每新建一个源文件即同步追加）
- Modify: `scripts/check-tools.sh`（编译 `ScreenshotCore.swift`）
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `ToolConfig`、`ToolConfigLoader`、`ToolIconKey`、`ToolPreferences`、`HotKeyStore`、`KeyComboValidator`、`KuroTool`。
- Produces:
  - `enum ScreenshotAvailability { static let minimumMajorVersion = 14; static func isSupported(majorVersion: Int) -> Bool; static var isSupportedHere: Bool }`
  - `enum ScreenshotImageFormat: String { case png, jpeg }`
  - `struct ScreenshotOptions: Equatable { let saveDirectory: URL; let imageFormat: ScreenshotImageFormat; let includeKuroCat: Bool; static let defaultSaveDirectory: URL; static func parse(_ config: ToolConfig) throws -> ScreenshotOptions }`
  - `ToolConfigLoader.screenshotSeededKey = "KuroCat.DefaultScreenshotSeeded"`；`static func ensureDefaultScreenshotConfigIfNeeded(toolsDirectory: URL = toolsDirectory(), defaults: UserDefaults = .standard, isSupported: Bool = ScreenshotAvailability.isSupportedHere)`
  - `ToolRegistry.ignoreUnsupportedType(_ typeID: String)`：在 `reload()` 遇到已声明忽略的 `config.type` 时静默跳过，不加载且不追加 `ToolLoadIssue`。
  - `ToolIconKey.known` 增加 `"screenshot"`，映射 SF Symbol `"scissors"`。
  - `KeyComboValidator.defaultScreenshotCombo`（`keyCode: 0`, `controlKey | optionKey`）；`HotKeyStore.hasSeededScreenshotDefault`；`seedDefaultScreenshotIfNeeded(firstScreenshotID: String?)`。
  - `ToolPreferences` 新增：`screenshotSaveDirectory(for:fallback:)` / `setScreenshotSaveDirectory(_:for:)`、`screenshotImageFormat(for:fallback:)` / `setScreenshotImageFormat(_:for:)`、`screenshotIncludeKuroCat(for:fallback:)` / `setScreenshotIncludeKuroCat(_:for:)`；`Overrides` 新键均容错解码。
  - `struct ToolContextMenuItem { let title: String; let action: () -> Void }`；`KuroTool` 默认 `func contextMenuItems() -> [ToolContextMenuItem] { [] }`；`ToolRailController.onOpenSettings: ((String?) -> Void)?`。

- [ ] **Step 1: 写失败测试（追加到 `tests/tools/main.swift` 的 `if failures > 0` 之前）**

```swift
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
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译失败（`ScreenshotOptions` / `ScreenshotAvailability` / `defaultScreenshotCombo` 未定义）。

- [ ] **Step 3: 实现**

`ScreenshotCore.swift`：`ScreenshotOptions.parse` 规则固定为——`saveDirectory` 支持 `~`，必须是存在的绝对目录，否则回退 `~/Desktop`；`imageFormat` 非 `png/jpeg` 回退 `.png`；`includeKuroCat` 非 `Bool` 回退 `false`。`ScreenshotOptions.defaultSaveDirectory = URL(fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath)`。

`ToolConfigLoader.ensureDefaultScreenshotConfigIfNeeded`：先 `guard isSupported`，再 `guard !defaults.bool(forKey: screenshotSeededKey)`，`defer` 置 `true`；扫描目录，若已有 `type == "screenshot"` 或 `screenshot.json` 则跳过；写入 `id: "screenshot"`, `type: "screenshot"`, `title: L("截图","Screenshot","Снимок экрана")`, `icon: "screenshot"`, `order: 1`, `config: {saveDirectory: "~/Desktop", imageFormat: "png", includeKuroCat: false}`。

`ToolPreferences.Overrides` 增加 `screenshotSaveDirectory: [String: String]`、`screenshotImageFormat: [String: String]`、`screenshotIncludeKuroCat: [String: Bool]`，沿用现有手写 `init(from:)` 的 `try?` 容错方式。路径读取时校验目录存在，否则回退。

`ToolRegistry` 增加 `private var ignoredTypes = Set<String>()` 与 `func ignoreUnsupportedType(_ typeID: String)`；`reload()` 中若 `ignoredTypes.contains(config.type)` 直接 `continue` 不报错。

`KuroTool` 扩展增加 `contextMenuItems()` 默认空数组。`ToolRailController.showContextMenu` 改为：仅当 `settingsFolderURL != nil` 显示「打开配置文件夹」（支持工具覆写标题，如 `FileMenuTool` 保持「打开配置文件夹」，`ScreenshotTool` 显示「打开截图保存目录」）；「设置…」回调传 `tool.id`；在「隐藏」前插入 `tool.contextMenuItems()`（若非空则两侧加 separator）。

`build.sh` 的 `SWIFT_SOURCES` 追加 `"$ROOT/Sources/Tools/Screenshot/ScreenshotCore.swift"`。

- [ ] **Step 4: 运行测试与构建**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`。
Run: `./build.sh`
Expected: `Built successfully`。

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/Screenshot/ScreenshotCore.swift Sources/Tools/ToolModel.swift \
  Sources/Tools/HotKeyManager.swift Sources/Tools/ToolRailController.swift \
  build.sh scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(screenshot): add macOS 14 gating, config seeding, icon and default hotkey"
```

---

### Task 2: 核心几何 —— 坐标换算、放大镜、工具栏避让、贴图数学

**Files:**
- Modify: `Sources/Tools/Screenshot/ScreenshotCore.swift`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  - `enum CaptureCoordinates { static func appKitRect(fromQuartz rect: CGRect, mainScreenFrame: CGRect) -> CGRect; static func appKitPoint(fromQuartz point: CGPoint, mainScreenFrame: CGRect) -> CGPoint; static func screenIndex(containing point: CGPoint, screens: [CGRect]) -> Int? }`
  - `struct MagnifierMath { static let sampleSide = 15; static let zoom: CGFloat = 8; static let panelSize = CGSize(width: 120, height: 120); static func pixelRect(center: CGPoint, scale: CGFloat) -> CGRect; static func panelFrame(cursor: CGPoint, screen: CGRect) -> CGRect; static func hex(red: UInt8, green: UInt8, blue: UInt8) -> String; static func rgbText(red: UInt8, green: UInt8, blue: UInt8) -> String }`
  - `struct CaptureToolbarLayout { enum Placement: Equatable { case below, above, inside }; static let mainSize: CGSize; static let secondarySize: CGSize; static let gap: CGFloat = 8; static let spacing: CGFloat = 6; static let inset: CGFloat = 10; static func frames(selection: CGRect, screen: CGRect, secondaryVisible: Bool) -> (main: CGRect, secondary: CGRect?, placement: Placement) }`
  - `enum PinWindowMath { static let minScale: CGFloat = 0.2; static let maxScale: CGFloat = 5.0; static let minOpacity: CGFloat = 0.2; static let maxOpacity: CGFloat = 1.0; static func clampScale(_ value: CGFloat) -> CGFloat; static func clampOpacity(_ value: CGFloat) -> CGFloat; static func scaledSize(base: CGSize, scale: CGFloat) -> CGSize; static func scaleStep(_ scale: CGFloat, ticks: Int) -> CGFloat }`

- [ ] **Step 1: 写失败测试**

```swift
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
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh` → 编译失败（类型未定义）。

- [ ] **Step 3: 实现**

坐标：AppKit 全局原点在主屏左下角；Quartz 原点在主屏左上角。换算 `y' = mainScreenFrame.maxY - rect.maxY`，`x` 不变（主屏左上角为 Quartz 原点）。`screenIndex` 返回第一个 `frame.contains(point)` 的下标。

放大镜：`pixelRect` 返回以光标为中心、`15 / scale` 点大小的矩形；`panelFrame` 默认放光标右下 `(18, -18)`，右/下越界时翻转到左/上，最终与 `screen` 求交钳制；面板高 `120 + 44`（放大区 + 信息条）。

工具栏：总高 = `mainSize.height + (secondaryVisible ? spacing + secondarySize.height : 0)`。`below`：block 底边在 `selection.minY - gap`，主栏在 block 顶部、二级栏在下方；`above`：block 顶边在 `selection.maxY + gap`，主栏贴近选区、二级栏在更上方；`inside`：主栏右下角内缩 `inset`，二级栏在其上方。三种情况都把 `x` 钳制到 `screen.minX...screen.maxX - width`，`y` 钳制到屏幕内。主栏右边缘对齐选区右边缘。

贴图：`scaleStep` 用 `1.1` 的 ticks 次幂，再 `clampScale`。

- [ ] **Step 4: 运行测试**

Run: `bash scripts/check-tools.sh` → `all tool tests passed`。

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/Screenshot/ScreenshotCore.swift tests/tools/main.swift
git commit -m "feat(screenshot): add coordinates, magnifier, toolbar and pin geometry"
```

---

### Task 3: 选区状态机与窗口吸附（`CaptureSessionModel.swift`）

**Files:**
- Create: `Sources/Tools/Screenshot/CaptureSessionModel.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/CaptureSessionModel.swift`）
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `CaptureCoordinates`、`CaptureToolbarLayout`。
- Produces:
  ```swift
  struct CaptureWindowInfo: Equatable { let windowNumber: Int; let ownerName: String; let frame: CGRect }
  struct CaptureScreenGeometry: Equatable { let frame: CGRect; let scale: CGFloat; let windows: [CaptureWindowInfo] }
  enum CapturePhase: Equatable { case detecting, dragging, selected, annotating }
  enum SelectionHandle: CaseIterable, Equatable { case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left }
  struct CaptureSessionModel: Equatable {
      static let clickTolerance: CGFloat = 3
      static func hitWindow(at point: CGPoint, in screen: CaptureScreenGeometry) -> CaptureWindowInfo?
      static func normalize(_ rect: CGRect) -> CGRect
      static func clamped(_ rect: CGRect, to screen: CGRect) -> CGRect
      static func handles(for rect: CGRect, size: CGFloat) -> [SelectionHandle: CGRect]
      var screens: [CaptureScreenGeometry]
      var phase: CapturePhase
      var selection: CGRect
      var activeScreenIndex: Int
      var highlightedFrame: CGRect
      init(screens: [CaptureScreenGeometry], cursor: CGPoint)
      mutating func hover(at point: CGPoint)
      mutating func pointerDown(at point: CGPoint)
      mutating func pointerDragged(to point: CGPoint)
      mutating func pointerUp(at point: CGPoint)
      mutating func handle(at point: CGPoint) -> SelectionHandle?
      mutating func beginResize(_ handle: SelectionHandle, at point: CGPoint)
      mutating func beginMove(at point: CGPoint)
      mutating func moveSelection(by delta: CGSize)
      mutating func resizeSelection(to point: CGPoint)
      mutating func nudgeSelection(dx: CGFloat, dy: CGFloat)
      mutating func setAnnotating(_ on: Bool)
      mutating func resetToDetecting()
  }
  ```

- [ ] **Step 1: 写失败测试**

```swift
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
```

- [ ] **Step 2: 运行测试确认失败** — `bash scripts/check-tools.sh` 编译失败。

- [ ] **Step 3: 实现**

`init`：选光标所在屏幕（否则 `0`），`phase = .detecting`，`highlightedFrame` = 命中窗口 frame，未命中则整屏 frame。`hover` 只在 `.detecting` 更新高亮。`pointerDown` 记录 `dragOrigin` 与 `startRect`；`.selected` 时若命中 handle → `activeHandle`，否则若 `selection.contains` → moving。`pointerDragged`：detecting 下距离 > `clickTolerance` 进入 `.dragging`，selection = 起点到当前点 normalize 后 clamp；selected 下按 activeHandle/moving 更新。`pointerUp`：dragging → `.selected`；未移动 → 锁定高亮窗口（clamp 到屏幕）并 `.selected`。`resizeSelection(to:)` 按 handle 改对应边并 normalize（支持反拖），最后 clamp。`nudgeSelection` 平移并 clamp。`setAnnotating(false)` 回 `.selected`。`resetToDetecting` 清空 selection/高亮为屏幕并重置 phase。

- [ ] **Step 4: 运行测试** — `all tool tests passed`。

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/Screenshot/CaptureSessionModel.swift build.sh scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(screenshot): add capture selection state machine and window snapping"
```

---

### Task 4: 标注对象模型、命中、变换、局部擦除与 Undo/Redo

**Files:**
- Create: `Sources/Tools/Screenshot/AnnotationEngine.swift`（本任务只放模型/几何/文档；渲染在 Task 6 同文件追加）
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/AnnotationEngine.swift`）
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  ```swift
  struct RGBAColor: Equatable { var red, green, blue, alpha: CGFloat }
  enum AnnotationTool: String, CaseIterable { case rectangle, ellipse, polyline, arrow, pen, highlighter, mosaic, text, eraser }
  enum MosaicMode: String { case pixelate, blur }
  enum MosaicRegionMode: String { case brush, rectangle }
  enum AnnotationKind: Equatable {
      case rectangle(CGRect), ellipse(CGRect)
      case polyline(points: [CGPoint]), arrow(start: CGPoint, end: CGPoint)
      case pen(points: [CGPoint]), highlighter(points: [CGPoint])
      case mosaic(strokes: [[CGPoint]], rect: CGRect?, mode: MosaicMode, region: MosaicRegionMode, intensity: CGFloat)
      case text(String, origin: CGPoint, size: CGSize)
  }
  struct AnnotationStyle: Equatable { var color: RGBAColor; var lineWidth: CGFloat; var fontSize: CGFloat; var filled: Bool; var mosaicMode: MosaicMode; var mosaicRegion: MosaicRegionMode; var mosaicIntensity: CGFloat; static func defaults(for tool: AnnotationTool) -> AnnotationStyle }
  struct EraseStroke: Equatable { var points: [CGPoint]; var width: CGFloat }
  struct AnnotationObject: Identifiable, Equatable {
      let id: UUID; var kind: AnnotationKind; var style: AnnotationStyle; var eraseStrokes: [EraseStroke]
      var bounds: CGRect
      mutating func translate(dx: CGFloat, dy: CGFloat)
      mutating func setBounds(_ rect: CGRect)
      mutating func setArrowEndpoints(start: CGPoint, end: CGPoint)
      mutating func setPolylinePoint(index: Int, to point: CGPoint)
      mutating func setText(_ text: String)
  }
  enum AnnotationHitTesting { static func hitTest(objects: [AnnotationObject], point: CGPoint) -> UUID?; static func distance(from: CGPoint, toSegment: CGPoint, _: CGPoint) -> CGFloat; static func objectContains(_ object: AnnotationObject, point: CGPoint, tolerance: CGFloat) -> Bool }
  struct AnnotationDocument: Equatable {
      static let undoLimit = 200
      private(set) var objects: [AnnotationObject]
      var selectedObjectID: UUID?
      private(set) var canUndo: Bool
      private(set) var canRedo: Bool
      mutating func add(_ object: AnnotationObject)
      mutating func remove(id: UUID)
      mutating func mutate(id: UUID, _ body: (inout AnnotationObject) -> Void)
      mutating func beginInteractiveEdit()
      mutating func updateInPlace(id: UUID, _ body: (inout AnnotationObject) -> Void)
      mutating func commitInteractiveEdit()
      mutating func select(id: UUID?)
      mutating func eraseStroke(_ stroke: EraseStroke) -> [UUID]
      mutating func eraseClick(at point: CGPoint) -> UUID?
      mutating func undo() -> Bool
      mutating func redo() -> Bool
      func hitTest(_ point: CGPoint) -> UUID?
      func object(id: UUID) -> AnnotationObject?
  }
  enum CaptureExport { static func pixelRect(for selection: CGRect, screenFrame: CGRect, scale: CGFloat) -> CGRect; static func pixelSize(for selection: CGRect, scale: CGFloat) -> CGSize }
  ```

- [ ] **Step 1: 写失败测试**

```swift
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
```

- [ ] **Step 2: 运行测试确认失败** — `bash scripts/check-tools.sh` 编译失败。

- [ ] **Step 3: 实现**

- `bounds` 为 computed：矩形/椭圆取 `standardized`；折线/画笔/荧光笔取点集 union 再 `insetBy(dx: -lineWidth/2, dy: -lineWidth/2)`；箭头取起止点外包再按线宽外扩；马赛克取 strokes union 与 `rect` 的并集；文字取 `CGRect(origin:size:)`。
- `translate`：对 kind 所有点、rect、`eraseStrokes` 同步偏移。
- `setBounds`：记录旧 bounds，按比例把每个点从旧 bounds 映射到新 bounds；`eraseStrokes` 同样映射，因此缺口跟随；零宽/零高时只做偏移。
- 命中：逆序；`filled` 矩形/椭圆、文字、矩形马赛克用 bounds（外扩 tolerance）；其余按线段距离，椭圆按归一化半径误差 × `min(rx,ry)`；容差 `max(style.lineWidth / 2 + 5, 8)`。
- 文档：单步操作（`add` / `remove` / `mutate` / `eraseStroke` / `eraseClick`）变更前 push `objects` 快照并清空 redo，快照数超 200 丢最旧；拖拽交互使用 `beginInteractiveEdit()`（暂存拖拽前 `objects`）→ 拖动中反复 `updateInPlace(id:_:)`（不压栈）→ `commitInteractiveEdit()`（若 `objects != snapshot` 仅压 1 条快照）。`undo`/`redo` 交换快照并清 `selectedObjectID`（若 id 不存在）。
- `eraseStroke`：对每个对象，若 stroke 任一点到对象形状距离 ≤ `width/2 + tolerance`，追加该 stroke 到对象（仅保留命中对象附近的点），返回受影响 id；`eraseClick`：命中即 remove 并返回 id。
- `CaptureExport.pixelRect`：先 `selection.offsetBy(-screenFrame.minX, -screenFrame.minY)`，再翻转 Y：`y = (screenFrame.height - local.maxY) * scale`，宽高乘 scale 后四舍五入。

- [ ] **Step 4: 运行测试** — `all tool tests passed`。

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/Screenshot/AnnotationEngine.swift build.sh scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(screenshot): add editable annotation objects, hit-testing and local erase"
```

---

### Task 5: 屏幕采集引擎（权限、多屏 Retina、窗口快照）

**Files:**
- Create: `Sources/Tools/Screenshot/ScreenCaptureEngine.swift`
- Modify: `build.sh:96-124`（仅追加 `Sources/Tools/Screenshot/ScreenCaptureEngine.swift`、`-framework CoreImage` 与 `-Xlinker -weak_framework -Xlinker ScreenCaptureKit`）

**Interfaces:**
- Consumes: `CaptureWindowInfo`、`CaptureCoordinates`。
- Produces:
  ```swift
  @available(macOS 14.0, *)
  struct ScreenCaptureResult { let screenFrame: CGRect; let scale: CGFloat; let image: CGImage; let windows: [CaptureWindowInfo] }
  @available(macOS 14.0, *)
  enum ScreenCaptureEngine {
      static func hasPermission() -> Bool
      static func requestPermission() -> Bool
      static func openPermissionSettings()
      static func capture(keepingWindowNumbers: Set<CGWindowID>, includeKuroCat: Bool, excludedWindowNumbers: Set<CGWindowID>) async throws -> [ScreenCaptureResult]
      static func windowInfos(keepingWindowNumbers: Set<CGWindowID>, includeKuroCat: Bool, excludedWindowNumbers: Set<CGWindowID>) -> [CaptureWindowInfo]
  }
  ```

- [ ] **Step 1: 实现采集（无需纯逻辑测试，靠构建与手工验收）**

- 权限：`CGPreflightScreenCaptureAccess()`；`requestPermission()` 调 `CGRequestScreenCaptureAccess()`；`openPermissionSettings()` 打开 `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`。
- `windowInfos`：`CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`；`guard let mainScreenFrame = NSScreen.screens.first?.frame` 做 Quartz→AppKit 换算；过滤 `kCGWindowLayer >= 0`、`kCGWindowAlpha > 0`、bounds 宽高 ≥ 16、ownerPID 等于自身时按规则排除（`includeKuroCat == false` 时排除除 `keepingWindowNumbers` 外所有自身窗口；`includeKuroCat == true` 时只排除 `excludedWindowNumbers`）；按 Z-order 原顺序返回（前台在前）。
- `capture`：`SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)`；按 `SCDisplay.displayID == NSScreenNumber` 匹配 `NSScreen`；排除窗口 = `content.windows` 中 `windowID ∈ excludedWindowNumbers`，或 `owningApplication.processID == getpid() && !keepingWindowNumbers.contains(windowID)` 且 `!includeKuroCat`（`includeKuroCat == true` 时只排除 `excludedWindowNumbers`）；每个 display 用 `TaskGroup` 并发 `SCScreenshotManager.captureImage`，`SCStreamConfiguration.width = Int(screen.frame.width * scale)`、`height` 同理、`showsCursor = false`、`scalesToFit = false`；将 `windowInfos` 按所属 `screen.frame` 求交集裁切（保留交集宽高 ≥ 16pt）后挂到对应的 `ScreenCaptureResult`；结果按 `NSScreen.screens` 顺序排序。
- 兜底：任一屏幕抓取失败则整体 `throw`，由上层清理，不显示半套遮罩。

- [ ] **Step 2: 更新 `build.sh`**

`SWIFT_SOURCES` 追加 `"$ROOT/Sources/Tools/Screenshot/ScreenCaptureEngine.swift"`（只加当前已存在的文件，后续 Task 7–11 每建一个再追加一个）；`COMMON_FLAGS` 追加 `-framework CoreImage` 与 `-Xlinker -weak_framework -Xlinker ScreenCaptureKit`。

- [ ] **Step 3: 构建验证**

Run: `./build.sh`
Expected: `Built successfully`（此时 `ScreenshotTool` 尚未注册，截图按钮还不出现）。
Run: `otool -L KuroCat.app/Contents/MacOS/KuroCat | grep -i ScreenCaptureKit`
Expected: `... (weak)`。

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/ScreenCaptureEngine.swift build.sh
git commit -m "feat(screenshot): add ScreenCaptureKit capture engine with weak linking"
```

---

### Task 6: 标注渲染与马赛克/模糊管线（追加到 `AnnotationEngine.swift`）

**Files:**
- Modify: `Sources/Tools/Screenshot/AnnotationEngine.swift`
- Modify: `scripts/check-tools.sh`（`-framework CoreImage -framework CoreGraphics`）

**Interfaces:**
- Produces:
  ```swift
  final class MosaicImageCache {
      func image(for base: CGImage, mode: MosaicMode, intensity: CGFloat) -> CGImage?
      func clear()
  }
  enum AnnotationRenderer {
      static func draw(objects: [AnnotationObject], in context: CGContext, selectionSize: CGSize, mosaicImage: ((MosaicMode, CGFloat) -> CGImage?)?)
      static func renderComposite(baseImage: CGImage, selection: CGRect, screenFrame: CGRect, scale: CGFloat, objects: [AnnotationObject], mosaicCache: MosaicImageCache) -> CGImage?
      static func intensityRange(for mode: MosaicMode) -> ClosedRange<CGFloat>   // pixelate 6...32, blur 4...24
  }
  ```

- [ ] **Step 1: 写失败测试（纯数学部分）**

```swift
check(AnnotationRenderer.intensityRange(for: .pixelate) == 6...32, "pixelate intensity range")
check(AnnotationRenderer.intensityRange(for: .blur) == 4...24, "blur intensity range")
```

- [ ] **Step 2: 实现**

- `MosaicImageCache`：单个 `CIContext(options: [.useSoftwareRenderer: false])`；键 = base 指针 + 尺寸 + mode + 取整 intensity；`CIPixellate` 的 `kCIInputScaleKey = intensity`；`CIGaussianBlur` 先 `clampedToExtent()`、半径 = intensity、裁回 extent；`NSCache` 上限 8，`clear()` 清空。
- `draw`：统一使用 **AppKit 左下角选区局部逻辑坐标系**（与 `CaptureCanvasView` 默认 `isFlipped == false` 100% 一致，零翻转）；`context.saveGState()`；文字在 `NSGraphicsContext(cgContext: context, flipped: false)` 中用 `NSAttributedString` + `NSColor` 正立绘制；矩形/椭圆按 `filled` 填充或描边；折线与画笔用二次贝塞尔中点平滑；荧光笔 `alpha 0.38` 宽笔触；箭头画渐宽实心多边形；马赛克：`context.clip` 到 strokes（宽笔触）或 rect，绘制预烘焙图到 `CGRect(origin: .zero, size: selectionSize)`。
- 局部擦除：若 `eraseStrokes` 非空，`beginTransparencyLayer` → 画对象本体 → 每个 stroke 以 `.clear` 混合、圆头线帽描边 → `endTransparencyLayer`。
- `renderComposite`：像素尺寸来自 `CaptureExport.pixelSize`；建位图 `CGContext`（sRGB、premultipliedFirst，原生左下角原点）；将 `baseImage` 按 `CaptureExport.pixelRect(...)` 裁剪后铺满输出画布；`context.scaleBy(x: scale, y: scale)` 后直接以**选区左下角 `(0, 0)` 为原点**调用 `draw`（不做 Y 轴翻转）；返回 `makeImage()`。
- 文字渲染需要 `import AppKit`；其余保持 CoreGraphics/CoreImage。

- [ ] **Step 3: 运行测试与构建**

Run: `bash scripts/check-tools.sh` → `all tool tests passed`
Run: `./build.sh` → `Built successfully`

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/AnnotationEngine.swift scripts/check-tools.sh
git commit -m "feat(screenshot): add annotation renderer with mosaic and local erase"
```

---

### Task 7: 冻结遮罩画布（`CaptureCanvasView.swift`）

**Files:**
- Create: `Sources/Tools/Screenshot/CaptureCanvasView.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/CaptureCanvasView.swift`）

**Interfaces:**
- Consumes: `CaptureSessionModel`、`AnnotationDocument`、`AnnotationRenderer`、`MosaicImageCache`、`MagnifierMath`、`CaptureToolbarLayout`。
- Produces:
  ```swift
  final class CaptureSessionState {
      let screens: [ScreenCaptureResult]; var model: CaptureSessionModel
      var document: AnnotationDocument; var activeTool: AnnotationTool?
      var style: AnnotationStyle
      var mosaicCache: MosaicImageCache
      var showsMagnifier: Bool
      var magnifierUsesRGB: Bool
  }
  protocol CaptureCanvasDelegate: AnyObject {
      func canvasDidChange(_ canvas: CaptureCanvasView)
      func canvasDidRequestToolbar(_ canvas: CaptureCanvasView)
      func canvasDidRequestCopy(_ canvas: CaptureCanvasView)
      func canvasDidRequestSave(_ canvas: CaptureCanvasView)
      func canvasDidRequestPin(_ canvas: CaptureCanvasView)
      func canvasDidRequestCancel(_ canvas: CaptureCanvasView)
      func canvasDidCopyColor(_ canvas: CaptureCanvasView, text: String)
      func canvasDidActivateScreen(_ canvas: CaptureCanvasView, screenIndex: Int)
  }
  final class CaptureCanvasView: NSView {
      weak var delegate: CaptureCanvasDelegate?
      let screenIndex: Int
      let session: CaptureSessionState
      init(screenIndex: Int, session: CaptureSessionState)
      func refresh()
      func commitActiveTextIfNeeded()
  }
  ```

- [ ] **Step 1: 实现绘制**

- `draw(_:)`：绘制该屏 `ScreenCaptureResult.image` 到 `bounds`；未选区时整屏叠 `black alpha 0.45`（并在悬停命中的窗口外围画高亮蓝框）；有选区时用四块暗色矩形包围选区，选区内保持原图；画蓝色 `2pt` 选区框；当 `document.objects.isEmpty && session.activeTool == nil` 时画 8 个 `8×8` 白色选区控制点（蓝边）；在选区/高亮窗口左上角上方绘制实时尺寸浮标（`W × H`，显示实际导出像素尺寸，靠屏幕上缘时内缩防裁切）。
- 标注绘制：在 `translateBy(dx: selection.minX - screenFrame.minX, dy: selection.minY - screenFrame.minY)` 后调用 `AnnotationRenderer.draw`（AppKit 选区左下角局部坐标）绘制已提交对象与拖拽中的临时草稿对象 `draftObject`（含折线橡皮筋预览）；若有 `document.selectedObjectID`，绘制该对象的虚线选中框及类型专属控制点（矩形/椭圆/矩形马赛克 8 控制点、箭头 2 端点、折线各顶点、画笔/荧光笔/笔刷马赛克/文字外包框）。
- 放大镜：仅在 `.detecting` / `.dragging` / `.selected`（拖选区控制点时）且 `showsMagnifier` 绘制；`MagnifierMath.panelFrame` 定位；用 `CGImage.cropping` 取 15×15 物理像素，`interpolationQuality = .none` 放大 8 倍；中心画 1px 十字；信息条显示 `(x, y)`、色块、`#HEX` 或 `RGB(...)`、提示 `Shift 切换 / C 复制色值`。取色用 1×1 位图重绘读取 RGBA。
- 光标：十字；命中选区控制点或选中标注控制点/边框时切对应 `NSCursor` resize / openHand 光标。

- [ ] **Step 2: 实现交互**

- `updateTrackingAreas` + `acceptsMouseMovedEvents`；`mouseMoved`：若 `.detecting` 且光标跨入本屏，通知 `delegate?.canvasDidActivateScreen(self, screenIndex: screenIndex)` 将本屏 panel 切为 key window 并刷新所有屏清理旧屏残留高亮；更新 `model.hover` + 放大镜重绘。
- `mouseDown`：先提交正在编辑的内联文字。`.selected/.annotating` 下：
  1. 优先检测是否命中当前选中标注的控制点 → 进入控制点拖拽并调用 `document.beginInteractiveEdit()`；
  2. 非橡皮擦时检测 `document.hitTest(localPoint)`：若点中已有标注（双击文字则原地重开内联 `NSTextView` 编辑）→ 选中该对象（通知 delegate 同步二级工具栏显示其样式），并调用 `document.beginInteractiveEdit()` 准备平移；
  3. 点击选区空白处且有 `activeTool`：
     - `.text`：在点击处弹出透明无边框内联 `NSTextView`（支持中/英/俄 IME）；
     - `.polyline`：单击依次追加顶点并更新橡皮筋草稿（支持 `Shift` 吸附 45°；按住拖拽直接拉直线；双击或 `Enter` 提交）；
     - `.eraser`：记录起点准备收集擦除路径（`mouseUp` 若移动 ≤ 3pt 走 `document.eraseClick`，否则走 `document.eraseStroke`）；
     - 其余 6 种工具（矩形/椭圆/箭头/画笔/荧光笔/马赛克）：初始化 `draftObject`（不提前写入 `document`）；
  4. 无 `activeTool` 且 `document.objects.isEmpty`：交由 `model.pointerDown` 处理选区框选/平移/8 控制点微调（双击选区空白触发 `canvasDidRequestCopy`）。
- `mouseDragged`：
  - 选中标注对象平移/控制点缩放：调 `document.updateInPlace(id:_:)`（**不压 Undo 栈**，避免拖一次冲爆历史）；
  - 创建中 `draftObject`：更新预览坐标（`Shift` 约束正方形/正圆/45°/荧光笔水平直线）；
  - 橡皮擦拖拽：追加局部擦除预览路径；
  - 其余走 `model.pointerDragged`。
- `mouseUp`：
  - 标注对象交互拖拽结束 → 调 `document.commitInteractiveEdit()`（整次拖拽仅压 **1 步** Undo）；
  - `draftObject` 创建结束 → 校验最小有效尺寸后 `document.add(draft)`，清空 `draftObject`；
  - 橡皮擦结束 → `eraseClick` 或 `eraseStroke` 提交 1 步 Undo；
  - 选区拖拽结束 → `model.pointerUp` 并刷新工具栏；一旦 `document.objects` 非空，选区框锁定。
- `rightMouseDown`：`.selected` 且无标注 → `resetToDetecting`；`.detecting` → 取消会话；折线绘制中右键结束当前折线。
- `keyDown`：`Esc`（文字编辑中先提交 → 有选中对象先取消选中 → 否则取消会话）；`Enter`/`⌘C` → `canvasDidRequestCopy`；`⌘S` → `canvasDidRequestSave`；`⌘T` → `canvasDidRequestPin`；`Delete/Backspace` → 删除选中对象；`⌘Z`/`⌘⇧Z` → undo/redo；方向键 → 无标注时 `nudgeSelection`（Shift 10pt）；`C` → `.detecting/.dragging` 时复制色值并退出；`Shift`（`flagsChanged`）切换 HEX/RGB。
- 内联文字：`NSTextViewDelegate`，点击外部或 `⌘↩` 提交；空文本删除/丢弃对象；双击已有文字对象重新进入编辑（保留字号/颜色/位置）。

- [ ] **Step 3: 构建验证**

Run: `./build.sh` → `Built successfully`（此时尚无控制器创建画布，但类型必须可编译）。

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/CaptureCanvasView.swift build.sh
git commit -m "feat(screenshot): add frozen capture canvas with magnifier and annotation editing"
```

---

### Task 8: 双层浮动标注工具栏（`CaptureToolbarView.swift`）

**Files:**
- Create: `Sources/Tools/Screenshot/CaptureToolbarView.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/CaptureToolbarView.swift`）

**Interfaces:**
- Consumes: `AnnotationTool`、`AnnotationStyle`、`CaptureToolbarLayout`。
- Produces:
  ```swift
  enum CaptureToolbarAction { case selectTool(AnnotationTool?); case undo; case redo; case save; case pin; case confirm }
  final class CaptureToolbarView: NSView {
      var onAction: ((CaptureToolbarAction) -> Void)?
      var onStyleChanged: ((AnnotationStyle) -> Void)?
      func update(activeTool: AnnotationTool?, displayToolForSecondary: AnnotationTool?, style: AnnotationStyle, canUndo: Bool, canRedo: Bool, secondaryVisible: Bool)
  }
  ```

- [ ] **Step 1: 实现主栏**

尺寸 `470 × 40`；9 个工具按钮（`AnnotationTool.allCases` 顺序：矩形、椭圆、折线、箭头、画笔、荧光笔、马赛克、文字、橡皮擦），SF Symbols 依次 `rectangle`、`circle`、`line.diagonal`、`arrow.up.right`、`pencil`、`highlighter`、`square.grid.3x3.fill`、`textformat`、`eraser`；分隔线；撤销 `arrow.uturn.backward`、重做 `arrow.uturn.forward`；保存 `square.and.arrow.down`、贴图 `pin`、确认 `checkmark`。激活工具以系统蓝 `#0A84FF` 背景高亮。`update` 禁用不可用的撤销/重做；拦截自身区域内的鼠标按下事件避免穿透到底层画布。

- [ ] **Step 2: 实现二级参数栏**

尺寸 `430 × 34`，按 `displayToolForSecondary`（当前激活工具，或未选工具时按选中对象的工具类型）切换：
- 矩形/椭圆/折线/箭头/画笔：3 档线宽 + 8 色色板 + 矩形/椭圆空心/实心。
- 荧光笔：3 档宽笔触 + 色板。
- 马赛克：3 档笔刷 + 画笔/矩形模式 + 像素格/模糊 + 强度 `NSSlider`（按模式取 `intensityRange`）。
- 文字：3 档字号 + 色板。
- 橡皮擦：3 档粗细。
任一控件变化即回调 `onStyleChanged`；马赛克切换模式时把强度钳制到对应范围。色板 8 色：红、橙、黄、绿、青蓝、紫、黑、白。

- [ ] **Step 3: 构建验证** — `./build.sh` → `Built successfully`。

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/CaptureToolbarView.swift build.sh
git commit -m "feat(screenshot): add two-row Snipaste-style annotation toolbar"
```

---

### Task 9: 多窗口贴图（`PinWindowManager.swift`）

**Files:**
- Create: `Sources/Tools/Screenshot/PinWindowManager.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/PinWindowManager.swift`）

**Interfaces:**
- Consumes: `PinWindowMath`、`ScreenshotOptions`。
- Produces:
  ```swift
  final class PinWindowManager {
      static let shared: PinWindowManager
      static let maximumPins = 32
      var onToast: ((String) -> Void)?
      private(set) var pinnedWindowNumbers: Set<CGWindowID>
      var count: Int
      func pin(image: CGImage, at frame: CGRect, defaultSaveDirectory: URL, defaultFormat: ScreenshotImageFormat)
      func closeAll()
  }
  ```

- [ ] **Step 1: 实现 PinPanel**

- `NSPanel`：`.borderless` + `.nonactivatingPanel`、`canBecomeKey == true`、`becomesKeyOnlyIfNeeded = true`、`level = .floating`、`[.canJoinAllSpaces, .fullScreenAuxiliary]`、`hasShadow = true`、`isOpaque = false`；内容视图绘制图像 + `1pt` 半透明边框，悬停高亮。
- 左键拖拽移动（跨屏）；双击关闭；`keyDown` Esc 关闭。
- `scrollWheel`：默认缩放，每 tick 10%（`PinWindowMath.scaleStep`），以光标为中心保持比例；`⌥ + 滚轮` 调透明度（`clampOpacity`）。`magnify(with:)` 支持触控板捏合。缩放/透明度变化时在窗口角落显示胶囊 `120%` / `70%`，0.8s 后淡出。
- 右键菜单：复制图片（`⌘C`）、另存为…（`⌘S`）、重置为 100%、透明度子菜单（100/75/50/25%）、关闭此贴图、关闭全部贴图（≥2 张时）。
- 注册/注销时维护 `pinnedWindowNumbers = Set(panel.windowNumber)`；关闭即移除并释放 `CGImage`；达到 32 张时 Toast `最多同时固定 32 张贴图` 并拒绝。
- 另存为：`NSSavePanel` + `CGImageDestination`（PNG/JPEG）。

- [ ] **Step 2: 构建验证** — `./build.sh` → `Built successfully`。

- [ ] **Step 3: Commit**

```bash
git add Sources/Tools/Screenshot/PinWindowManager.swift build.sh
git commit -m "feat(screenshot): add multi-window pin manager with zoom and opacity"
```

---

### Task 10: 会话控制器与输出动作（`CaptureOverlayController.swift`）

**Files:**
- Create: `Sources/Tools/Screenshot/CaptureOverlayController.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/CaptureOverlayController.swift`）

**Interfaces:**
- Consumes: Task 5–9 全部类型、`PinWindowManager`、`ScreenshotOptions`、`ToolPreferences`。
- Produces:
  ```swift
  @available(macOS 14.0, *)
  final class CaptureOverlayController: NSObject {
      static let shared: CaptureOverlayController
      var onToast: ((String) -> Void)?
      var onActiveChanged: ((Bool) -> Void)?
      private(set) var isActive: Bool
      func start(options: ScreenshotOptions, excludedWindowNumbers: Set<CGWindowID>)
      func cancel()
  }
  ```

- [ ] **Step 1: 会话生命周期与多屏协调**

- `start`：已有会话直接 return；通知 `onActiveChanged(true)` 隐藏 rail；记录 `NSWorkspace.shared.frontmostApplication`；检查权限，未授权 → 调 `ScreenCaptureEngine.requestPermission()` 并弹本地化 `NSAlert`（「打开系统设置」/「取消」），不建遮罩并立即恢复；抓屏失败同样提示并恢复。
- 每个 `ScreenCaptureResult` 建一个 `CaptureOverlayPanel`（`NSPanel`，`.borderless`，`canBecomeKey == true`，level `screenSaverWindow`，`[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`，`hasShadow = false`，`acceptsMouseMovedEvents = true`），frame = 屏幕 frame，contentView = `CaptureCanvasView`。
- 鼠标所在屏幕的 panel `makeKeyAndOrderFront`，`NSApp.activate(ignoringOtherApps: true)`；实现 `canvasDidActivateScreen`：光标移到另一块屏幕时将该屏 panel 设为 key window 并刷新所有画布（清理原屏残留高亮）。
- 监听 `NSApplication.didChangeScreenParametersNotification` → `cancel()`。
- `cancel`：提交/关闭内联文字、关所有 panel、清空 session/`MosaicImageCache`、`restoreFrontmost()`、`onActiveChanged(false)`；幂等。

- [ ] **Step 2: 工具栏双向联动与输出**

- 工具栏作为活动屏 panel 的 subview，位置来自 `CaptureToolbarLayout.frames`；`secondaryVisible = (session.activeTool != nil || session.document.selectedObjectID != nil)`；选区/工具/选中对象变化时刷新位置与样式。
- **双向联动**：点选已有标注对象时，从该对象读取 `style` 与所属工具类型回显到二级参数栏；用户在二级栏调整粗细/颜色/字号/空心实心/马赛克模式与强度时，若有 `selectedObjectID`，通过 `document.mutate(id:)` 实时更新该对象（压 1 步 Undo）并重绘画布，同时更新新建默认 `session.style`。
- 确认复制：先 `commitActiveTextIfNeeded()` → `AnnotationRenderer.renderComposite` → 清空 pasteboard → 写 `.png` 与 `.tiff` → 清理 → Toast `已复制到剪贴板`。
- 保存：先提交文字并合成，再清理遮罩，`NSSavePanel` 默认目录 = 生效 `saveDirectory`，默认名 `KuroCat_yyyy-MM-dd_HH-mm-ss.png/.jpg`，写盘后 Toast `已保存截图`。
- 贴图：先提交文字并合成 → `PinWindowManager.shared.pin(image:at: selection, defaultSaveDirectory:defaultFormat:)` → 清理（贴图先于遮罩关闭创建，视觉上浮起）。
- 失败（合成 nil / 写盘失败）Toast 本地化错误并安全清理退出。

- [ ] **Step 3: 构建验证** — `./build.sh` → `Built successfully`。

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/CaptureOverlayController.swift build.sh
git commit -m "feat(screenshot): add capture overlay session and output actions"
```

---

### Task 11: `ScreenshotTool` 与 AppDelegate / Rail 接线

**Files:**
- Create: `Sources/Tools/Screenshot/ScreenshotTool.swift`
- Modify: `build.sh`（追加 `Sources/Tools/Screenshot/ScreenshotTool.swift`）
- Modify: `Sources/AppDelegate.swift:969-1068`（注册、门控、播种、Toast、快捷键、UI 活跃判定、设置回调）
- Modify: `Sources/Tools/ToolRailController.swift`（`onOpenSettings` 传 toolID）

**Interfaces:**
- Consumes: 上述全部。
- Produces:
  ```swift
  final class ScreenshotTool: NSObject, KuroTool, KuroToolType {
      static let typeID = "screenshot"
      let id, title, iconKey: String; let order: Int; let isEnabled: Bool
      let options: ScreenshotOptions
      var onToast: ((String) -> Void)?
      var effectiveSaveDirectory: URL { get }
      var effectiveImageFormat: ScreenshotImageFormat { get }
      var effectiveIncludeKuroCat: Bool { get }
      func startCapture()
  }
  ```

- [ ] **Step 1: 实现工具**

- `init(config:)` 解析 `ScreenshotOptions`，应用 `ToolPreferences` 覆盖。
- `activate(from:)`：`if #available(macOS 14.0, *) { CaptureOverlayController.shared.start(options: ..., excludedWindowNumbers: ...) }`。
- `settingsFolderURL = effectiveSaveDirectory`，`openFolderMenuTitle = L("打开截图保存目录", ...)`。
- `isOverlayOpen`：14+ 时 `CaptureOverlayController.shared.isActive`，否则 false。
- `contextMenuItems()`：14+ 时返回「开始截图」「关闭全部贴图 (N)」（N>0 时）；低于 14 返回空。

- [ ] **Step 2: AppDelegate 接线**

- `setupTools()`：`ensureDefaultConfigIfNeeded()`；始终 `register(FileMenuTool.self)`；`if #available(macOS 14.0, *) { ensureDefaultScreenshotConfigIfNeeded(); ToolRegistry.shared.register(ScreenshotTool.self) } else { ToolRegistry.shared.ignoreUnsupportedType("screenshot") }`。
- `isUIActiveProvider` 加入 `CaptureOverlayController.shared.isActive`（14+ 判断）。
- `installToolToastHandlers` 同时给 `ScreenshotTool` 与 `PinWindowManager.shared` 绑定 toast。
- `applyToolHotKeys`：14+ 找首个 `ScreenshotTool` id → `seedDefaultScreenshotIfNeeded`；其余逻辑不变。
- `toolRail.onOpenSettings = { [weak self] _ in self?.showSettingsWindow(tab: 3) }`（Task 12 再把 `toolID` 透传到 `showSettingsWindow(tab:toolID:)`，确保本步独立可编译）。
- `CaptureOverlayController.shared.onActiveChanged` → 捕获期间 `toolRail.hideNow()`；结束时刷新 rail 状态。

- [ ] **Step 3: 构建与手工冒烟**

Run: `./build.sh` → `Built successfully`
Run: 启动 `KuroCat.app`，悬停小猫 → 出现剪刀按钮；点击 → 权限提示或冻结遮罩；Esc 退出。

- [ ] **Step 4: Commit**

```bash
git add Sources/Tools/Screenshot/ScreenshotTool.swift build.sh Sources/AppDelegate.swift Sources/Tools/ToolRailController.swift
git commit -m "feat(screenshot): wire screenshot tool into registry, rail and hotkeys"
```

---

### Task 12: 设置第 4 页升级为通用「工具」页

**Files:**
- Modify: `Sources/OverlayWindow.swift:1550-1572`（属性）、`:1734-1740`（标签名）、`:2105-2270`（工具页渲染）、`:2582-2653`（选择/启用/恢复默认快捷键）
- Modify: `Sources/AppDelegate.swift:1237`（`showSettingsWindow(tab:toolID:)`）

**Interfaces:**
- Produces: `SettingsWindowController.show(tab: Int, toolID: String? = nil)`；`preselectedToolID`；截图配置卡片。

- [ ] **Step 1: 泛化渲染**

- 标签名改为 `工具 / Tools / Инструменты`；`show(tab:toolID:)` 设置 `activeTab` 与 `selectedToolID`；同步将 `AppDelegate` 中 `toolRail.onOpenSettings` 改为 `{ [weak self] toolID in self?.showSettingsWindow(tab: 3, toolID: toolID) }`。
- 选择器列出 `ToolRegistry.shared.tools`（文件菜单 + 截图，按现有 order 排序）；默认选第一个。
- `if let fileTool = selected as? FileMenuTool` → 保留现有 5 行卡片与快捷键卡片 100% 行为，仅把 `selectedFileMenuTool` 的启用动作泛化为 `onToggleToolEnabled` 作用于任意 `KuroTool`。
- `else if let shot = selected as? ScreenshotTool` → 渲染两张卡片：
  1. 启用开关（写隐藏）、默认保存目录（路径标签 + 「选择目录」`NSOpenPanel`）、保存格式 `PNG/JPEG` 分段。
  2. 截图时包含桌宠开关、屏幕录制权限状态（已授权绿字；未授权显示「前往系统设置授权…」按钮，点击 `CGRequestScreenCaptureAccess()` 后打开系统设置）、全局快捷键录制器 + 恢复默认 `⌃⌥A` + 状态行。
- `onRestoreDefaultHotkey` 按工具类型选默认组合。

- [ ] **Step 2: 构建与手工验收**

Run: `./build.sh` → `Built successfully`
手工：设置 → 工具，切换「快速访问」/「截图」，开关、目录、格式、权限、快捷键均即时生效。

- [ ] **Step 3: Commit**

```bash
git add Sources/OverlayWindow.swift Sources/AppDelegate.swift
git commit -m "feat(screenshot): generalize settings tools tab and add screenshot options"
```

---

### Task 13: 文档、全量校验与最终验收

**Files:**
- Modify: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`
- Modify: `THIRD_PARTY_NOTICES.md`（仅在最终确认无外部源码复用时保持不改；若有改编则补 MIT 署名）

- [ ] **Step 1: 更新工具文档**

`docs/tools-module.md` 增加：`type: "screenshot"` 配置表（`saveDirectory` / `imageFormat` / `includeKuroCat`）、macOS 14+ 门控、图标 `screenshot`、默认快捷键 `⌃⌥A`、屏幕录制权限、选区/标注/贴图操作说明、32 张贴图上限、右键菜单项、设置页截图卡片。

- [ ] **Step 2: 更新产品进度**

`docs/PRODUCT_PROGRESS.md` 在「未发布（Tools 模块，macOS）」下新增「Snipaste 风格截图（macOS 14+）」小节，记录：门控、弱链接、权限、选区/标注/贴图能力、单测覆盖点；P2 Tools 条目备注补充截图工具。

- [ ] **Step 3: 运行全部强制校验**

```bash
bash scripts/check-tools.sh
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
./build.sh
otool -L KuroCat.app/Contents/MacOS/KuroCat | grep -i ScreenCaptureKit
```

Expected: 所有测试 `passed`/退出码 0；`otool` 显示 `(weak)`。

- [ ] **Step 4: 手工交互验收（macOS 14+ 实机）**

逐项核对 Spec 第 7.3 节：按钮/快捷键触发、无权限引导、单双屏 Retina、放大镜 HEX/RGB 与 C 复制、9 种标注 + 二级栏 + 撤销重做 + 橡皮擦、复制/保存/多贴图、设置页切换、三语切换。

- [ ] **Step 5: Commit**

```bash
git add docs/tools-module.md docs/PRODUCT_PROGRESS.md THIRD_PARTY_NOTICES.md
git commit -m "docs(tools): document macOS 14 screenshot tool"
```

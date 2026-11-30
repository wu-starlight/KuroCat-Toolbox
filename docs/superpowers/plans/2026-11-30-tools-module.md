# KuroCat Tools 模块（macOS v1）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 给 KuroCat 增加可扩展的工具模块：悬停小猫出现工具侧栏，点击弹出可配置目录的文件菜单；支持多个实例、⌘ 复制路径、⌥ 终端打开、每实例全局快捷键和设置「快捷键」页。

**Architecture:** 纯逻辑放在 `Sources/Tools/ToolModel.swift`（配置解析、文件列表、布局/状态机、文件菜单参数、终端解析），UI 放在 `FileMenuTool.swift` / `ToolRailController.swift` / `ShortcutRecorderView.swift`，Carbon 热键在 `HotKeyManager.swift`。文件菜单与热键控件适配 SuperMenu（MIT）实现。AppDelegate 负责启动、菜单栏、渲染 tick 与设置回调。

**Tech Stack:** Swift 5、AppKit、Carbon `RegisterEventHotKey`、`NSMenu`/`NSWorkspace`、`NSOpenPanel`、UserDefaults；无第三方依赖。

**Spec:** `docs/superpowers/specs/2026-11-30-tools-module-design.md`

## Global Constraints

- 部署目标 macOS 11.0，Swift 5；不要使用 macOS 12+ 专属 API（`preferredImageVisibility` 需 `#available(macOS 27.0, *)` 包裹）。
- 首版仅 macOS；Windows/Linux 移植记录为 `PRODUCT_PROGRESS.md` 的 P2 待办，本次不实现。
- 不修改 `Sources/CatRenderer.swift`、`Sources/CatPhysics.swift` 的物理/渲染逻辑、`shared/rig.json`、皮肤格式、更新校验。
- 不发起网络请求、不执行 shell、不申请提权；文件访问只用 `NSWorkspace` 打开用户配置的路径。
- 所有内置界面文案必须用 `L(zh, en, ru)`；用户配置的 `title` 原样显示。
- 新 Swift 文件必须加入 `build.sh` 的 `SWIFT_SOURCES`。
- 上限：32 个配置文件、64KB/文件、8 个 rail 按钮、每层 500 项、子菜单深度 20、`maxItems` 20–500（默认 200）、128 条快捷键绑定。
- 工具配置目录：`~/Library/Application Support/KuroCat/tools/`。
- 快捷键规则：至少两个修饰键（⌘/⌥/⌃/⇧）且至少含 ⌘/⌥/⌃；拉黑 `⌘⇧Q`、`⌃⌘Q`、`⌘⌥Esc`、`⌘⇧3`、`⌘⇧4`、`⌘⇧5`、`⌃⌘Space`。
- 复用 SuperMenu 的代码必须在源文件头保留版权声明，并新增 `THIRD_PARTY_NOTICES.md`（MIT 全文）。
- 版本号只在正式发版时更新 6 处；本计划不提前改版本号。

## Review Focus

- **受保护目录被拒绝（桌面/文稿/下载/iCloud）**：菜单应显示「无法读取」并可打开系统设置，而不是崩溃或 pretend empty；加载配置时不得枚举目录。
- **Finder 别名 / 符号链接 / 失效目标**：目录别名要展开子菜单，文件别名要能打开，失效项显示「(失效)」且禁用；不能因环或断链卡死。
- **大目录与 .app bundle**：超过上限时菜单仍可用并显示「还有 N 项…」；`.app`、`.webloc` 必须作为叶子项打开，不能当文件夹递归。
- **热点快捷键冲突**：单修饰键、系统保留组合、被其他 App 占用的组合都不能写入；失败时必须保留上一个可用组合。
- **完全穿透 / OBS / 全屏隐藏状态**：rail 必须按状态隐藏，菜单不能意外出现或消失；快捷键是用户显式触发，仍应可用。

---

### Task 1: 工具配置模型与测试脚手架

**Files:**
- Create: `Sources/Tools/ToolModel.swift`
- Create: `tests/tools/main.swift`
- Create: `scripts/check-tools.sh`
- Modify: `build.sh`（`SWIFT_SOURCES` 加 `Sources/Tools/ToolModel.swift`）

**Interfaces:**
- Consumes: 无。
- Produces:
  ```swift
  struct ToolConfig {
      let id: String
      let type: String
      let title: String
      let iconKey: String
      let order: Int
      let enabled: Bool
      let options: [String: Any]
      let sourceURL: URL
  }
  struct ToolLoadIssue: Equatable { let filename: String; let message: String }
  enum ToolConfigError: Error, Equatable { case unreadable; case invalid(String) }
  enum ToolConfigLoader {
      static let maximumFiles: Int          // 32
      static let maximumFileBytes: Int      // 65536
      static func toolsDirectory() -> URL   // ~/Library/Application Support/KuroCat/tools
      static func load(directory: URL) -> (configs: [ToolConfig], issues: [ToolLoadIssue])
      static func parse(data: Data, filename: String, sourceURL: URL) throws -> ToolConfig
  }
  enum ToolIconKey {
      static let fallback: String           // "grid"
      static let known: [String]            // folder, doc, star, clock, link, grid, terminal, image, music, code, download, home
      static func sfSymbol(for key: String) -> String
  }
  ```

- [ ] **Step 1: 写失败的测试与脚本**

创建 `tests/tools/main.swift`，用顶层 `var failures = 0` 和 `func check(_:_:)`，覆盖：
- 解析最小配置 `{"schemaVersion":1,"type":"fileMenu","title":"工作","icon":"folder","order":10,"config":{"root":"~/Work"}}`，文件名 `work.json` → `id == "work"`、`enabled == true`、默认 `iconKey` 规则。
- 中文/空格文件名 `周报 文件.json` 未写 `id` → `id == "周报 文件"`。
- 显式 `id: "work-files"` 通过；显式 `id: "工作"` 抛 `ToolConfigError.invalid`。
- 缺 `schemaVersion`、`schemaVersion: 2`、`schemaVersion: 0` 均报错；`type` 缺失报错；`title` 超过 40 字符报错。
- 未知顶层字段被忽略。
- `ToolConfigLoader.load` 读一个临时目录：两个文件产生同一 `id` → 第二个进 `issues`；按文件名排序加载；第 33 个文件进 `issues`；超过 64KB 的文件进 `issues`。
- `ToolIconKey.sfSymbol(for: "grid") == "square.grid.2x2"`、`sfSymbol(for: "folder") == "folder"`、`sfSymbol(for: "unknown") == "square.grid.2x2"`。

创建 `scripts/check-tools.sh`：
```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
swiftc -swift-version 5 -O -module-cache-path "$TMP/cache" \
  "$ROOT/Sources/Tools/ToolModel.swift" "$ROOT/tests/tools/main.swift" \
  -o "$TMP/tools_test"
"$TMP/tools_test"
```
给脚本 `chmod +x`，并加入 `build.sh` 的源文件列表。

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: FAIL，`error: no such file or directory: .../Sources/Tools/ToolModel.swift`。

- [ ] **Step 3: 实现 ToolModel 的配置部分**

`ToolModel.swift` 用 `JSONSerialization`（与现有皮肤解析风格一致）解析 `[String: Any]`：
- `schemaVersion` 必须是整数 1；大于 1 的错误文案包含「更新 KuroCat」；缺失或 <1 为无效。
- `id` 显式时匹配 `^[A-Za-z0-9_-]{1,32}$`；缺省用 `URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent`。
- `title` 默认 `id`，长度 1–40；`type` 非空；`icon` 默认 `grid`，未知键保留原值（映射时回退）；`order` 默认 0；`enabled` 默认 true；`config` 必须是对象，缺省空对象。
- `load` 只读 `.json`，文件按名字排序，超过 32 个文件把后续文件记为 issue；单文件超过 64KB 记为 issue；同一有效 id 的第二个配置记为 issue。
- 不枚举 `root` 目录（只保存配置）。

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: PASS，无 `FAIL` 输出。

- [ ] **Step 5: 编译 App**

Run: `./build.sh`
Expected: `==> Built successfully: .../KuroCat.app`。

- [ ] **Step 6: 提交**

```bash
git add Sources/Tools/ToolModel.swift tests/tools/main.swift scripts/check-tools.sh build.sh
git commit -m "feat(tools): add tool config model and headless test harness"
```

---

### Task 2: 工具协议、注册表、文件列表与终端解析

**Files:**
- Modify: `Sources/Tools/ToolModel.swift`
- Modify: `tests/tools/main.swift`
- Modify: `scripts/check-tools.sh`（`swiftc` 增加 `-framework AppKit -framework Carbon`）

**Interfaces:**
- Consumes: Task 1 的 `ToolConfig`、`ToolLoadIssue`。
- Produces:
  ```swift
  enum ToolAnchor { case view(NSView); case screen(CGPoint) }
  protocol KuroTool: AnyObject {
      var id: String { get }
      var title: String { get }
      var iconKey: String { get }
      var order: Int { get }
      var isEnabled: Bool { get }
      func activate(from anchor: ToolAnchor)
  }
  protocol KuroToolType {
      static var typeID: String { get }
      static func make(config: ToolConfig) throws -> any KuroTool
  }
  final class ToolRegistry {
      static let shared: ToolRegistry
      init()
      private(set) var tools: [any KuroTool]
      private(set) var issues: [ToolLoadIssue]
      private(set) var revision: Int
      var onChange: (() -> Void)?
      var activeTools: [any KuroTool] { get }   // enabled only
      var toolsDirectory: URL { get }
      func register(_ type: any KuroToolType.Type)
      func reload()
  }
  enum ToolSortMode: String { case foldersFirst, foldersLast, name }
  struct FileMenuOptions: Equatable {
      let root: URL
      let showHidden: Bool
      let sort: ToolSortMode
      let maxItems: Int
      static func parse(_ config: ToolConfig) throws -> FileMenuOptions
  }
  enum ToolFileKind: Equatable { case folder, file, broken }
  struct ToolFileEntry: Equatable {
      let url: URL
      let resolvedURL: URL
      let title: String
      let kind: ToolFileKind
  }
  struct ToolDirectoryListing: Equatable {
      let entries: [ToolFileEntry]
      let overflow: Int
      let unreadable: Bool
  }
  enum ToolFileList {
      static func listing(in directory: URL, showHidden: Bool, maxItems: Int) -> ToolDirectoryListing
      static func sorted(_ entries: [ToolFileEntry], mode: ToolSortMode) -> [ToolFileEntry]
      static func classify(_ url: URL) -> ToolFileEntry
  }
  enum FileMenuClickAction: Equatable { case open, copyPath, terminal }
  enum FileMenuModifiers {
      static let copyPath: UInt32      // UInt32(cmdKey)
      static let terminal: UInt32      // UInt32(optionKey)
      static func action(for carbonModifiers: UInt32) -> FileMenuClickAction
  }
  enum TerminalApp: Int { case terminal = 0, iTerm, custom }
  struct TerminalSettings: Equatable { var app: TerminalApp; var customPath: String? }
  enum TerminalResolution {
      static func applicationURL(
          for settings: TerminalSettings,
          fileExists: (String) -> Bool,
          bundleURL: (String) -> URL?
      ) -> URL?
  }
  ```

- [ ] **Step 1: 写失败的测试**

在 `tests/tools/main.swift` 增加：
- `FakeTool` / `FakeToolType`：注册后 `reload()` 只保留已知类型；未知 type 进 `issues`；`tools` 按 `order` 升序、同 order 按 title；`activeTools` 排除 `enabled == false`。
- `FileMenuOptions.parse`：`root: "~"` 展开为 home；`root` 缺失、指向普通文件、不存在均抛错；`showHidden` 默认 false；`sort` 默认 `.foldersFirst`；`maxItems` 5 → 20，900 → 500。
- 文件列表：临时目录放普通文件、文件夹、`Fake.app` 目录、符号链接目录、断链符号链接、`.hidden` 文件；`showHidden == false` 时隐藏 `.hidden`；`.app` 的 kind 是 `.file`；断链 kind 是 `.broken`；`maxItems: 2` 时 `overflow > 0`；三种排序的文件夹/文件顺序正确。另外把临时目录 `chmod 000` 后断言 `unreadable == true`，测试结束恢复权限。
- `FileMenuModifiers.action(for:)`：仅 `cmdKey` → `.copyPath`，仅 `optionKey` → `.terminal`，其他 → `.open`。
- `TerminalResolution.applicationURL`：custom 空路径 → nil；custom 指向存在的路径 → 该 URL；iTerm `bundleURL` 返回 nil → nil；terminal 返回固定 `Terminal.app` 路径。

- [ ] **Step 2: 运行确认失败**

Run: `bash scripts/check-tools.sh`
Expected: FAIL，缺少 `ToolRegistry` / `FileMenuOptions` 等符号。

- [ ] **Step 3: 实现协议、注册表与纯逻辑**

- 注册表在 `register` 前先清空类型表；`reload()` 调用 `ToolConfigLoader.load`，未知 type / `make` 抛错都变成 `ToolLoadIssue(filename:message:)`；成功后 `revision += 1`、`onChange?()`。
- `ToolFileList.classify` 用 `URLResourceValues` 的 `isAliasFileKey`、`isSymbolicLinkKey`、`isDirectoryKey`、`isPackageKey`；别名用 `URL(resolvingAliasFileAt:options: [.withoutUI])`，符号链接用 `resolvingSymlinksInPath()`；`fileExists` 判断 broken。
- `listing` 用 `FileManager.contentsOfDirectory`，`.skipsHiddenFiles` 由 `showHidden` 决定；`.DS_Store` 永远过滤；超过 `maxItems` 截断并记录 `overflow`；读取失败返回 `unreadable: true`。
- `title` 去掉 `.app` / `.webloc` / `.txt` 扩展名，其余保留完整名。
- `FileMenuOptions.parse` 只做 `stat`（`fileExists(isDirectory:)`），不枚举。
- 终端类型/自定义路径直接从 `UserDefaults` 读取由 Task 6 负责；本任务只做纯解析。

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/ToolModel.swift tests/tools/main.swift scripts/check-tools.sh
git commit -m "feat(tools): add registry, file listing and terminal resolution"
```

---

### Task 3: FileMenuTool（原生文件菜单）

**Files:**
- Create: `Sources/Tools/FileMenuTool.swift`
- Modify: `build.sh`（加入新文件）

**Interfaces:**
- Consumes: Task 2 的 `KuroTool`、`FileMenuOptions`、`ToolFileList`、`FileMenuModifiers`、`TerminalResolution`、`ToolAnchor`。
- Produces:
  ```swift
  final class FileMenuTool: NSObject, KuroTool, NSMenuDelegate {
      static let typeID: String            // "fileMenu"
      var onToast: ((String) -> Void)?     // AppDelegate 注入
      init(config: ToolConfig) throws
      func activate(from anchor: ToolAnchor)
      static func make(config: ToolConfig) throws -> any KuroTool
  }
  enum ToolMenuPresenter {
      static private(set) var isTracking: Bool
      static func present(_ menu: NSMenu, from anchor: ToolAnchor)
  }
  enum ToolMenuNotifications {
      static let didBegin: Notification.Name
      static let didClose: Notification.Name
  }
  enum TerminalLauncher {
      static func open(directory: URL, defaults: UserDefaults = .standard,
                       completion: ((Error?) -> Void)? = nil)
  }
  ```

- [ ] **Step 1: 写失败的测试并接入测试脚本**

在 `tests/tools/main.swift` 顶部加一个测试专用桩（因为没有编译 `CatPhysics.swift`）：
```swift
func L(_ zh: String, _ en: String, _ ru: String) -> String { zh }
```
增加测试：合法配置 `FileMenuTool.make(config:)` 返回的 `id/title/iconKey/order` 与配置一致；非法 root 抛错。在 `scripts/check-tools.sh` 的 `swiftc` 命令加入 `Sources/Tools/FileMenuTool.swift` 与 `-framework AppKit`。

Run: `bash scripts/check-tools.sh`
Expected: FAIL，`FileMenuTool` 未定义。

- [ ] **Step 2: 实现 FileMenuTool**

适配 SuperMenu 的 `MenuManager.swift`，文件头加：
```swift
// Portions adapted from SuperMenu (https://github.com/wu-starlight/SuperMenu)
// Copyright (c) 2026 wu-starlight, MIT License. See THIRD_PARTY_NOTICES.md.
```
实现要点：
- `FolderMenu: NSMenu` 携带 `folderURL`；`menuNeedsUpdate` 懒加载子目录；深度上限 20。
- `IconLoader`：`NSCache` 上限 256，超过 80 项时后台队列异步取图标；`NSWorkspace.shared.icon(forFile:)`，16pt。
- 菜单项：根目录第一项「打开「<title>」文件夹」+ 分隔线；文件夹带子菜单；`.app`/`.webloc` 按 `ToolFileList` 的 kind 当叶子；失效项禁用。
- `menu(_:willHighlight:)`：按住 `FileMenuModifiers.copyPath` 或 `.terminal` 时临时移除文件夹 `submenu`，`menuDidClose` 恢复。
- `itemClicked`：用 `NSApp.currentEvent?.modifierFlags` 转 Carbon 位，按 `FileMenuModifiers.action` 执行；`.copyPath` 写剪贴板 + `onToast("已复制路径")`；`.terminal` 调 `TerminalLauncher.open`（失败 toast「终端不可用」）；`.open` 用 `NSWorkspace.shared.open`。
- `TerminalLauncher` 放在本文件：从 `UserDefaults` 读取 `KuroCat.TerminalApp` / `KuroCat.CustomTerminalPath`，调用 `TerminalResolution.applicationURL`，再用 `NSWorkspace.open([directory], withApplicationAt:)`。
- `activate(from:)`：构建根菜单，`ToolMenuPresenter.present`；`.screen(point)` 用 `NSApp.activate(ignoringOtherApps: true)` + `menu.popUp(positioning: nil, at: point, in: nil)`，并记录原前台 App，在 `menuDidClose` 后尝试恢复。`present` 期间设置 `isTracking = true` 并发送 `ToolMenuNotifications.didBegin/didClose`。
- 所有字符串用 `L(zh, en, ru)`。

- [ ] **Step 3: 运行测试与编译**

Run: `bash scripts/check-tools.sh && ./build.sh`
Expected: PASS 且构建成功。

- [ ] **Step 4: 手动验证菜单**

创建临时配置并启动 App（详细命令见 Task 9），确认：文件打开、文件夹子菜单、⌘ 复制、⌥ 终端、`.app` 叶子、空目录/不可读提示。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/FileMenuTool.swift build.sh tests/tools/main.swift scripts/check-tools.sh
git commit -m "feat(tools): add native file menu tool"
```

---

### Task 4: 快捷键模型、存储与 Carbon 管理器

**Files:**
- Create: `Sources/Tools/HotKeyManager.swift`
- Modify: `build.sh`
- Modify: `tests/tools/main.swift`
- Modify: `scripts/check-tools.sh`（加入 `HotKeyManager.swift` 与 `-framework Carbon`）

**Interfaces:**
- Consumes: 无（`KeyCombo` 自带 Carbon 常量）。
- Produces:
  ```swift
  struct KeyCombo: Equatable, Codable {
      let keyCode: UInt32
      let carbonModifiers: UInt32
      var display: String { get }
  }
  enum KeyComboIssue: Equatable { case needsTwoModifiers, needsNonShiftModifier, reserved }
  enum HotKeyRegistrationIssue: Equatable { case invalid(KeyComboIssue), occupied }
  enum KeyComboValidator {
      static let defaultCombo: KeyCombo        // keyCode 46, controlKey | optionKey
      static func validate(keyCode: UInt32, modifiers: UInt32) -> KeyComboIssue?
      static func display(keyCode: UInt32, modifiers: UInt32) -> String
  }
  struct HotKeyBinding: Codable, Equatable {
      let keyCode: UInt32
      let modifiers: UInt32
      let savedAt: TimeInterval
  }
  final class HotKeyStore {
      static let shared: HotKeyStore
      init(defaults: UserDefaults)
      func binding(for id: String) -> HotKeyBinding?
      func setBinding(_ binding: HotKeyBinding?, for id: String)
      func allBindings() -> [String: HotKeyBinding]
      func owningID(of combo: KeyCombo, among ids: Set<String>) -> String?
      var hasSeededDefault: Bool { get set }
      func seedDefaultIfNeeded(firstFileMenuID: String?)
  }
  final class HotKeyManager {
      static let shared: HotKeyManager
      var onTrigger: ((String) -> Void)?
      private(set) var lastIssues: [String: HotKeyRegistrationIssue]
      func apply(_ bindings: [String: KeyCombo]) -> [String: HotKeyRegistrationIssue]
      func suspend()
      func resume()
      func unregisterAll()
  }
  ```

- [ ] **Step 1: 写失败的测试**

在 `tests/tools/main.swift` 增加：
- 单修饰键 `cmdKey`、仅 `shiftKey` → 对应 issue；`cmdKey|shiftKey` 通过；`controlKey|optionKey` 通过。
- 黑名单：`⌘⇧Q`（keyCode 12）、`⌃⌘Q`、`⌘⌥Esc`（53）、`⌘⇧3/4/5`（20/21/23）、`⌃⌘Space`（49）→ `.reserved`。
- 显示：`⌃⌥M` → `"⌃⌥M"`，`⌘⇧P` → `"⇧⌘P"`（按 SuperMenu 的 ⌃⌥⇧⌘ 顺序）。
- `HotKeyStore` 用 `UserDefaults(suiteName:)`：设置/读取/清除；`seedDefaultIfNeeded` 首次写入默认组合，第二次不覆盖；清除后 `hasSeededDefault` 仍为 true；`owningID(of:)` 只匹配传入的 id 集合（孤儿绑定不算）。
- 绑定超过 128 条时淘汰 `savedAt` 最小的一条。

- [ ] **Step 2: 运行确认失败**

Run: `bash scripts/check-tools.sh`
Expected: FAIL，`KeyCombo` 未定义。

- [ ] **Step 3: 实现模型、存储与 Carbon 管理器**

- `KeyComboValidator`：统计 `UInt32(cmdKey/optionKey/controlKey/shiftKey)` 位数；`< 2` → `.needsTwoModifiers`；无 ⌘/⌥/⌃ → `.needsNonShiftModifier`；精确匹配黑名单 → `.reserved`。
- `display` 复用 SuperMenu 的修饰键顺序与 keyCode 表（0–126、F1–F12、方向键等），未知键回退 `Key<code>`。
- `HotKeyStore` 把 `[String: HotKeyBinding]` 编码成 JSON Data 存 `KuroCat.ToolHotkeys`；`KuroCat.ToolHotkeysSeeded` 存 Bool；`setBinding(nil,...)` 删除并保留 seeded=true。
- `HotKeyManager` 以 SuperMenu 的 `HotKeyManager.swift` 为参考，改成 `[String: EventHotKeyRef]` + `[UInt32: String]`；`apply` 对每个 binding 先 `KeyComboValidator.validate`，非法组合返回 `.invalid` 不注册；注册失败返回 `.occupied` 并保留旧注册；事件处理器读取 `EventHotKeyID.id` 分发；`suspend/resume` 保存并移除/恢复注册。
- 文件头保留 SuperMenu 版权说明。

- [ ] **Step 4: 运行测试与编译**

Run: `bash scripts/check-tools.sh && ./build.sh`
Expected: PASS 且构建成功。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/HotKeyManager.swift build.sh tests/tools/main.swift scripts/check-tools.sh
git commit -m "feat(tools): add global hotkey model and manager"
```

---

### Task 5: 工具侧栏（rail）

**Files:**
- Create: `Sources/Tools/ToolRailController.swift`
- Modify: `Sources/Tools/ToolModel.swift`（仅当布局/状态机未在 Task 2 定义时补上）
- Modify: `tests/tools/main.swift`
- Modify: `build.sh`

**Interfaces:**
- Consumes: `ToolRegistry`、`KuroTool`、`ToolAnchor`、`OverlayWindow`、`CatSettings`。
- Produces:
  ```swift
  struct ToolRailLayout {
      static let buttonSize: CGSize        // 30×30
      static let spacing: CGFloat          // 4
      static let padding: CGFloat          // 4
      static let gap: CGFloat              // 8
      static let maximumTools: Int         // 8
      static func frame(toolCount: Int, catWindowFrame: CGRect, visibleFrame: CGRect) -> CGRect
  }
  struct ToolRailStateMachine {
      static let showDelay: TimeInterval   // 0.20
      static let hideDelay: TimeInterval   // 0.40
      mutating func update(pointerInside: Bool, pointerOnRail: Bool, now: TimeInterval) -> Bool
  }
  final class ToolRailController {
      init(overlayWindow: OverlayWindow, registry: ToolRegistry)
      var isEnabled: Bool                  // KuroCat.ToolsEnabled
      var isPetVisibleProvider: (() -> Bool)?
      var isDraggingProvider: (() -> Bool)?
      var isUIActiveProvider: (() -> Bool)?   // 设置/换装间/皮肤管理窗口打开
      func update(cursor: CGPoint, now: TimeInterval)
      func hideNow()
      func reloadTools()
  }
  ```

- [ ] **Step 1: 写失败的测试**

在 `tests/tools/main.swift` 增加：
- 布局：猫窗口在屏幕左半 → rail 在右侧；靠近右边缘 → rail 在左侧；rail 上下不超出 `visibleFrame`；`toolCount: 0` 返回 `.zero`。
- 状态机：`pointerInside` 持续 0.19s 不可见、0.20s 可见；移出后 0.39s 仍可见、0.40s 隐藏；`pointerOnRail` 时保持可见；再次进入重置隐藏计时。

- [ ] **Step 2: 运行确认失败**

Run: `bash scripts/check-tools.sh`
Expected: FAIL，`ToolRailStateMachine` 未定义。

- [ ] **Step 3: 实现布局、状态机与 rail 面板**

- `ToolRailLayout.frame`：优先放在猫窗口右侧（`maxX + gap`），右侧放不下则左侧（`minX - gap - width`）；`y = midY - height/2`，再钳制到 `visibleFrame`；最多 8 个按钮。
- `ToolRailPanel: NSPanel`：borderless、nonactivating、透明、无阴影；level 跟随猫窗口（全屏覆盖时 `popUpMenuWindow + 1`，否则 `.floating`）；`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`；初始 `ignoresMouseEvents = true`。
- 按钮：30×30、模板 SF Symbol、hover/pressed 浅色圆角、tooltip = title；点击调用 `tool.activate(from: .view(button))`。
- `update(cursor:now:)`：
  - 禁用条件：`!isEnabled`、无 activeTools、猫不可见、`isDraggingProvider?() == true`、`obsCaptureMode > 0`、全屏自动隐藏、设置/换装间窗口打开。
  - 完全穿透：仅当光标在猫窗口外扩 8pt 且按住 ⌥ 时算 `pointerInside`；菜单跟踪期间不隐藏。
  - 用 `ToolRailStateMachine` 计算可见性；显示时 `ignoresMouseEvents = false`，隐藏时恢复 true。
  - 每次 tick 重算布局并钳制；图标/按钮仅在工具列表 revision 或尺寸变化时重建。
- 菜单弹出后：观察 `ToolMenuNotifications.didBegin` 暂停隐藏计时，观察 `.didClose` 后重新计时；不在菜单跟踪期间拆面板。

- [ ] **Step 4: 运行测试与编译**

Run: `bash scripts/check-tools.sh && ./build.sh`
Expected: PASS 且构建成功。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/ToolRailController.swift Sources/Tools/ToolModel.swift tests/tools/main.swift build.sh
git commit -m "feat(tools): add hover tool rail"
```

---

### Task 6: AppDelegate 集成、菜单栏与启用开关

**Files:**
- Modify: `Sources/AppDelegate.swift`
- Modify: `Sources/CatPhysics.swift`（`CatSettings` 增加 `toolsEnabled`）
- Modify: `Sources/Tools/ToolModel.swift`（如需暴露 registry 目录/错误）
- Modify: `build.sh`（若还有文件未加入）

**Interfaces:**
- Consumes: Task 1–5 的全部类型。
- Produces:
  ```swift
  // CatSettings
  var toolsEnabled: Bool { get set }      // UserDefaults key "KuroCat.ToolsEnabled"，默认 true

  // AppDelegate（private）
  var toolRail: ToolRailController!
  func reloadTools()
  func applyToolHotKeys()
  func activateTool(id: String, anchor: ToolAnchor)
  func startToolsWatcher()
  ```

- [ ] **Step 1: 写失败的测试**

目前没有 AppDelegate 的无头测试；用构建作为失败检查：先在 `CatSettings` 加 `toolsEnabled` 的测试？`CatSettings` 依赖 UserDefaults 全局，跳过单元测试，改在 Task 9 手动验证。此处 Step 1 为：在 `tests/tools/main.swift` 增加 `ToolRegistry.shared` 的目录/错误读取测试（已覆盖）并运行，确认当前仍 PASS；随后开始集成。

Run: `bash scripts/check-tools.sh`
Expected: PASS（回归基线）。

- [ ] **Step 2: 增加 `toolsEnabled` 设置**

在 `CatPhysics.swift` 的 `CatSettings`：
- 声明 `var toolsEnabled: Bool { didSet { UserDefaults.standard.set(toolsEnabled, forKey: "KuroCat.ToolsEnabled") } }`。
- 在 `private init()` 中读 `d.object(forKey: "KuroCat.ToolsEnabled") as? Bool ?? true`。

- [ ] **Step 3: 启动与渲染 tick 集成**

在 `AppDelegate`：
- `private var toolRail: ToolRailController!`。
- `applicationDidFinishLaunching` 中，在 overlay 创建之后：
  ```swift
  ToolRegistry.shared.register(FileMenuTool.self)
  ToolRegistry.shared.onChange = { [weak self] in
      self?.installToolToastHandlers()
      self?.applyToolHotKeys()
      self?.toolRail?.reloadTools()
  }
  toolRail = ToolRailController(overlayWindow: overlayWindow, registry: .shared)
  toolRail.isEnabled = CatSettings.shared.toolsEnabled
  toolRail.isPetVisibleProvider = { [weak self] in self?.isPetVisible ?? false }
  toolRail.isDraggingProvider = { [weak self] in self?.overlayWindow.catView.isDraggingOrResizing ?? false }
  toolRail.isUIActiveProvider = { [weak self] in
      guard let self else { return false }
      return self.settingsWindow?.window?.isVisible == true
          || self.dressingRoom?.window?.isVisible == true
          || self.skinManagerWindow?.window?.isVisible == true
  }
  HotKeyManager.shared.onTrigger = { [weak self] id in
      self?.activateTool(id: id, anchor: .screen(NSEvent.mouseLocation))
  }
  reloadTools()
  startToolsWatcher()
  ```
- `reloadTools()`：调用 `ToolRegistry.shared.reload()`（其 `onChange` 会注入 toast、应用热键、刷新 rail）。
- `installToolToastHandlers()`：遍历 `ToolRegistry.shared.tools`，对 `FileMenuTool` 设置 `onToast = { [weak self] text in self?.overlayWindow.catView.showToast(text: text) }`。
- `renderTick` 在 `view.updateHoverAndClickThrough()` 后调用 `toolRail.update(cursor: NSEvent.mouseLocation, now: now)`；在 `guard isPetVisible...` 提前返回前调用 `toolRail.hideNow()`。
- `activateTool`：`ToolMenuPresenter.isTracking == true` 或 `NSApp.modalWindow != nil` 时直接返回；找到 tool 后调用 `activate(from:)`；如果 `tool` 来自 rail，anchor 由 rail 传入。

- [ ] **Step 4: 热键绑定应用**

`applyToolHotKeys()`：
- 若 `!CatSettings.shared.toolsEnabled`：`HotKeyManager.shared.unregisterAll()` 并返回。
- `HotKeyStore.shared.seedDefaultIfNeeded(firstFileMenuID: 首个 enabled fileMenu 的 id)`。
- 组装 `[id: combo]`：只包含 `ToolRegistry.shared.tools` 中存在且 `isEnabled` 的工具；禁用工具保留在 store 但不注册。
- `HotKeyManager.shared.apply(bindings)`；失败结果由 `HotKeyManager.lastIssues` 提供给设置页。
- 设置开关变化时调用：`toolRail.isEnabled = CatSettings.shared.toolsEnabled`；关闭时 `unregisterAll()`，开启时重新 `applyToolHotKeys()`。

- [ ] **Step 5: 菜单栏「工具」子菜单**

在 `buildMenu()` 的 `settingsItem` 之前插入：
- 「启用工具」勾选项（`CatSettings.shared.toolsEnabled`）。
- 「重新加载工具」→ `reloadTools()`。
- 「打开工具配置文件夹」→ 创建并 `NSWorkspace.shared.open`。
- 若有 `ToolRegistry.shared.issues`：分隔线 + 最多 5 条禁用项，标题为 `⚠️ <filename>：<message>`；超过 5 条显示「还有 N 个错误」。
- 没有工具：禁用项「暂无工具 · 打开配置文件夹」。

- [ ] **Step 6: 配置目录变化自动重载**

在 `AppDelegate` 实现 `startToolsWatcher()`：
- 用 `DispatchSource.makeFileSystemObjectSource(fileDescriptor: open(dir, O_EVTONLY), eventMask: [.write, .delete, .rename], queue: .main)` 监听 `toolsDirectory`。
- 事件后 300ms 防抖再 `reloadTools()`；若目录被替换/删除，重新打开并重新监听。
- 应用退出时取消 source；监听失败只记录 `NSLog`，不影响手动「重新加载工具」。

- [ ] **Step 7: 错误呈现**

- 配置错误不弹窗、不打断启动，只进菜单栏子菜单。
- 快捷键注册失败通过 `HotKeyManager.lastIssues` 显示在设置页，不写回 store。

- [ ] **Step 8: 构建与手动验证**

Run: `./build.sh`
Expected: 构建成功。
Run: `open KuroCat.app`，用 Task 9 的样例配置确认：悬停出现按钮、菜单栏有「工具」、禁用开关后 rail 消失；新增/删除 JSON 后 300ms 内自动刷新。

- [ ] **Step 9: 提交**

```bash
git add Sources/AppDelegate.swift Sources/CatPhysics.swift Sources/Tools/ToolModel.swift build.sh
git commit -m "feat(tools): wire tools module into app lifecycle"
```

---

### Task 7: 设置「快捷键」页与录制控件

**Files:**
- Create: `Sources/Tools/ShortcutRecorderView.swift`
- Modify: `Sources/OverlayWindow.swift`
- Modify: `build.sh`

**Interfaces:**
- Consumes: `KeyCombo`、`KeyComboValidator`、`HotKeyStore`、`ToolRegistry`、`L()`。
- Produces:
  ```swift
  final class ShortcutRecorderView: NSView {
      var combo: KeyCombo?
      var onChange: ((KeyCombo?) -> Void)?
      var onRecordingChanged: ((Bool) -> Void)?
      override var acceptsFirstResponder: Bool { true }
  }
  // SettingsWindowController 新增
  var onHotkeysChanged: (() -> Void)?
  var onToolsEnabledChanged: (() -> Void)?
  ```

- [ ] **Step 1: 写失败的测试**

在 `tests/tools/main.swift` 增加 `ShortcutRecorderView` 无法无头测试的说明，改为测试 `KeyComboValidator.display`（已覆盖）；增加 `HotKeyStore.owningID` 在禁用工具集合中的行为（已覆盖）。运行：

Run: `bash scripts/check-tools.sh`
Expected: PASS（回归基线）。

- [ ] **Step 2: 实现 ShortcutRecorderView**

适配 SuperMenu 的 `ShortcutRecorderView.swift`：
- `mouseDown` → `window?.makeFirstResponder(self)`；`becomeFirstResponder/resignFirstResponder` 切换录制态与红/灰描边。
- `keyDown`：Esc/⌫ 清除并回调 `nil`；否则用 `KeyComboValidator.validate` 校验，失败 beep + 行内显示原因（`var validationIssue: KeyComboIssue?`），成功回调并退出录制。
- `performKeyEquivalent`：录制中吞掉所有按键，避免 ⌘Q 等 App 菜单快捷键抢先。
- 文案用 `L("请按下快捷键…", "Press a shortcut…", "Нажмите сочетание…")`。
- 文件头保留 SuperMenu 版权说明。

- [ ] **Step 3: 增加第 4 个设置页**

在 `SettingsWindowController`：
- `tabBar.titles` 增加 `tr("快捷键", "Shortcuts", "Горячие клавиши")`；`activeTab == 3` 分支。
- 卡片「工具快捷键」：遍历 `ToolRegistry.shared.tools`（含禁用），每行 41pt：icon + title + `ShortcutRecorderView` + 清除按钮；禁用行置灰、recorder 禁用。
- 录制时挂起热键：`ShortcutRecorderView.onRecordingChanged` 为 true 时 `HotKeyManager.shared.suspend()`，为 false 时 `resume()`；`onHotkeysChanged` 由 AppDelegate 重新 apply。
- 冲突：`HotKeyStore.shared.owningID(of: combo, among: Set(tools.map(\.id)))` 命中其他工具时拒绝并显示「已被其他工具使用」；`HotKeyManager.shared.lastIssues[id]` 非空时显示「快捷键被其他应用占用」并恢复旧值。
- 无工具空状态；底部说明「全局生效；可能会短暂激活 KuroCat（无窗口），菜单关闭后焦点返回原 App；⌫ 清除」。
- 在「系统」页追加「终端」行：`NSPopUpButton`（Terminal / iTerm / 自定义…）+ 自定义选择按钮（`NSOpenPanel` 选 `.app`），写入 `KuroCat.TerminalApp` / `KuroCat.CustomTerminalPath`；无效自定义路径行内提示。
- 在「互动」页新增 `KuroCat.ToolsEnabled` 开关（复用 `KuroSwitchControl`），切换时调用 `onToolsEnabledChanged`；AppDelegate 里用该回调更新 `toolRail.isEnabled` 并重新 apply 热键。
- AppDelegate 的 `openSettingsWindow` 里连接 `onHotkeysChanged` 与 `onToolsEnabledChanged`。

- [ ] **Step 4: 构建与手动验证**

Run: `./build.sh`
Expected: 构建成功。
手动：设置窗口有 4 个 tab；录制 `⌃⌥M`；清除；尝试 `⌘C` 被拒；两个工具用同一组合被拒；改终端为 iTerm 后 ⌥ 点击文件夹生效。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/ShortcutRecorderView.swift Sources/OverlayWindow.swift build.sh
git commit -m "feat(tools): add shortcuts settings tab"
```

---

### Task 8: 资源、本地化与文档

**Files:**
- Modify: `Resources/Info.plist`
- Modify: `Resources/zh-Hans.lproj/InfoPlist.strings`
- Modify: `Resources/en.lproj/InfoPlist.strings`
- Modify: `Resources/ru.lproj/InfoPlist.strings`
- Create: `THIRD_PARTY_NOTICES.md`
- Create: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`

**Interfaces:**
- Consumes: 最终实现。
- Produces: 用户文档与授权说明。

- [ ] **Step 1: 补 Info.plist 文件访问说明**

在 `Resources/Info.plist` 增加（英文基础值）：
- `NSDesktopFolderUsageDescription`
- `NSDocumentsFolderUsageDescription`
- `NSDownloadsFolderUsageDescription`
- `NSRemovableVolumesUsageDescription`
- `NSNetworkVolumesUsageDescription`

三个 `InfoPlist.strings` 各增加对应三语翻译，措辞与现有输入监控说明一致（本地驱动、不上传）。

- [ ] **Step 2: 添加第三方声明**

创建 `THIRD_PARTY_NOTICES.md`，包含：
- SuperMenu 项目地址、Copyright (c) 2026 wu-starlight、MIT 全文。
- 说明 `MenuManager.swift`、`HotKeyManager.swift`、`ShortcutRecorderView.swift` 有适配使用。

- [ ] **Step 3: 写用户文档**

创建 `docs/tools-module.md`：
- 配置目录与 JSON schema（完整字段、默认值、上限）。
- 两个示例：`work-files.json`（`~/Work`）与 `supermenu.json`（指向 `~/Library/Application Support/SuperMenu/Items`）。
- 图标键映射表（12 个键 → SF Symbol）。
- 快捷键规则、默认 `⌃⌥M`、冲突处理、存储位置。
- 文件菜单操作：打开、子菜单、⌘ 复制、⌥ 终端、终端选择。
- 限制：首版 macOS；无脚本插件；TCC 授权；OBS 下 rail 隐藏。

- [ ] **Step 4: 更新产品进度**

在 `docs/PRODUCT_PROGRESS.md`：
- 在待办表增加 P2「Tools 模块移植到 Windows / Linux（macOS v1 已实现）」。
- 在版本履历的未发布/下一版本部分记录 Tools 模块、文件菜单、快捷键页。不要修改现有红线。

- [ ] **Step 5: 校验资源**

Run: `plutil -lint Resources/Info.plist`
Expected: `Resources/Info.plist: OK`。
Run: `./build.sh`
Expected: 构建成功。

- [ ] **Step 6: 提交**

```bash
git add Resources/Info.plist Resources/*.lproj/InfoPlist.strings THIRD_PARTY_NOTICES.md docs/tools-module.md docs/PRODUCT_PROGRESS.md
git commit -m "docs(tools): add user docs, licenses and file access descriptions"
```

---

### Task 9: 端到端验证与验收

**Files:**
- Modify: 仅修复验证中发现的问题。
- Test: 手动验收矩阵。

**Interfaces:**
- Consumes: 全部任务。
- Produces: 可运行、通过检查的 macOS v1。

- [ ] **Step 1: 运行全部自动检查**

```bash
bash scripts/check-tools.sh
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
./build.sh
```
Expected: 全部 PASS，构建成功。

- [ ] **Step 2: 准备两份示例配置**

```bash
mkdir -p "$HOME/Library/Application Support/KuroCat/tools"
cat > "$HOME/Library/Application Support/KuroCat/tools/work-files.json" <<'JSON'
{
  "schemaVersion": 1,
  "type": "fileMenu",
  "title": "工作文件",
  "icon": "folder",
  "order": 10,
  "config": { "root": "~/Work", "showHidden": false, "sort": "foldersFirst" }
}
JSON
mkdir -p "$HOME/Library/Application Support/KuroCat/tools"
cat > "$HOME/Library/Application Support/KuroCat/tools/downloads.json" <<'JSON'
{
  "schemaVersion": 1,
  "type": "fileMenu",
  "title": "下载",
  "icon": "download",
  "order": 20,
  "config": { "root": "~/Downloads", "sort": "name" }
}
JSON
```
若 `~/Work` 不存在，先 `mkdir -p ~/Work` 或把 root 改成现有目录。

- [ ] **Step 3: 启动并验证交互**

```bash
open KuroCat.app
```
逐项确认：
1. 悬停猫 200ms，rail 出现在屏幕内侧；两个按钮；移开 400ms 后消失。
2. 点击「工作文件」弹出菜单；文件夹展开子菜单；点击文件打开；⌘ 点击文件/文件夹复制路径并显示 toast；⌥ 点击文件/文件夹在终端打开。
3. 打开 `~/Downloads` 首次触发系统「文件与文件夹」授权；拒绝后菜单显示「无法读取」并可跳转系统设置。
4. 拖拽、双击缩放、水平翻转、旋转后 rail 位置正确；抚摸/拖拽不受影响。
5. 开启「完全鼠标穿透」：不按 ⌥ 不出现 rail、点击穿透；按住 ⌥ 出现并可点击；打开菜单后松开 ⌥，菜单保持。
6. 进入 OBS 透明/绿幕模式、全屏自动隐藏、隐藏桌宠：rail 不出现；按工具快捷键仍能打开菜单。
7. 菜单栏「工具」：启用开关、重新加载、打开配置文件夹、错误项。
8. 设置 →「快捷键」：录制 `⌃⌥M`；按 `⌘C` 被拒；两个工具同一组合被拒；清除后失效；重新加载后保留。
9. 在其他 App 前台按 `⌃⌥M`：文件菜单在鼠标处弹出，无 Dock/主窗口，关闭后焦点返回原 App。
10. 删除 `downloads.json` 后重新加载：按钮消失，其快捷键不再触发；恢复文件后绑定恢复。
11. 坏配置（语法错误、未知 type、root 不存在、断链别名）不崩溃；错误进菜单栏。
12. 空闲 CPU 无明显上升。

- [ ] **Step 4: 更新文档中的验收结果**

在 `docs/PRODUCT_PROGRESS.md` 记录已验证的平台、macOS 版本、未覆盖项（Windows/Linux 待移植）。

- [ ] **Step 5: 提交**

```bash
git add -A
git commit -m "test(tools): verify macOS tools module end to end"
```

---

## 自检

- **Spec coverage:** 配置 schema/上限 → Task 1；注册表/文件列表/终端解析 → Task 2；文件菜单/快捷键动作 → Task 3；热键模型/存储/管理 → Task 4；rail/悬停状态机 → Task 5；App 生命周期/菜单栏/开关 → Task 6；快捷键 tab/录制/终端设置 → Task 7；Info.plist/本地化/许可/文档 → Task 8；验收 → Task 9。设计中的 TCC、OBS、完全穿透、别名、`.app`、默认快捷键、绑定生命周期均有对应任务。
- **Type consistency:** `ToolConfig`、`KuroTool`、`ToolRegistry`、`FileMenuOptions`、`KeyCombo`、`HotKeyStore`、`ToolRailController` 的签名在首次定义后未改名；后续任务只消费这些接口。
- **Review Focus tests:** TCC/不可读 → Task 2 listing + Task 9 手动；别名/断链 → Task 2 单元测试 + Task 3 手动；大目录/.app → Task 2 单元测试；快捷键冲突/黑名单 → Task 4 单元测试；穿透/OBS/全屏 → Task 5 状态机测试 + Task 9 手动。
- **Proportion:** 计划只给出签名、测试断言与关键值，未复写实现 body；UI 细节留给实现者。

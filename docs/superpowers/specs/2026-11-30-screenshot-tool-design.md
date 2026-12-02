# KuroCat Snipaste 风格截图工具设计文档（macOS 14+）

日期：2026-11-30  
状态：已确认（Approved，可直接用于编写实施计划与开发）  
目标平台：macOS 14.0+（`KuroCat.app` 主体保持支持 macOS 11.0+，macOS 11–13 不展示也不激活此工具）

---

## 1. 背景与目标（Intent & Why）

KuroCat 的 `Tools` 模块目前仅内置了 `fileMenu`（SuperMenu 快捷文件菜单）。用户希望在小猫悬停工具栏中新增一个类似 **Snipaste** 的截图工具按钮，同时支持全局快捷键：

- 想要截图时，直接点击小猫旁边的截图按钮或按下全局快捷键；
- 屏幕瞬间冻结，支持**窗口级自动吸附**与**实时像素放大镜/取色器**；
- 框选完成后，在选区下方出现与 Snipaste 一致的**双层浮动标注工具栏**（9 种标注工具 + 二级参数栏 + 撤销/重做 + 保存/贴图/确认复制）；
- 点击「贴图（Pin）」后生成可置顶悬浮、缩放、拖拽、调透明度的贴图窗口。

该功能作为 `Sources/Tools/` 的第二个原生工具类型（`type: "screenshot"`）接入现有可扩展工具框架，延续 KuroCat 轻量、零第三方依赖、三语本地化与低权限负担的产品定位。

---

## 2. 范围界定（Goals, Non-Goals, Anti-Goals）

### Goals
1. **无缝接入 Tools 框架**：作为 `KuroTool` / `KuroToolType` 注册，由 `tools/screenshot.json` 声明，在悬停 rail 中与 SuperMenu 并列展示，并支持独立全局快捷键（`HotKeyManager`）。
2. **Tools 管理体验升级**：泛化 `ToolRailController` 右键菜单，将设置第 4 页从写死的 `SuperMenu` 升级为通用的「工具 / Tools / Инструменты」页，按工具类型渲染对应配置项。
3. **macOS 14+ 专属启用**：利用 `ScreenCaptureKit`（`SCScreenshotManager`）实现多显示器原生 Retina 内存抓屏；macOS 11–13 上不生成默认配置、不显示按钮、不注册快捷键、不报配置错误。
4. **Snipaste 风格选区体验**：全屏冻结遮罩、窗口级自动吸附高亮、8 控制点选区微调、实时像素放大镜 + RGB/HEX 取色与快捷键复制色值。
5. **完整双层标注工具栏**：
   - 主栏：矩形、椭圆、折线、箭头、画笔、荧光笔、马赛克/模糊、文字、橡皮擦 ｜ 撤销、重做 ｜ 保存、贴图（Pin）、确认复制（✓）。
   - 二级参数栏：按选中工具动态切换（线宽/笔刷三档、颜色板、空心/实心、马赛克 vs 模糊与笔刷/区域模式、强度滑块、字号等）。
6. **多窗口贴图（Pin）系统**：无边框置顶浮窗、支持同时贴多张图、拖拽移动、滚轮缩放、透明度调节、右键菜单（复制/保存/重置大小/透明度/关闭/关闭全部）、双击或 Esc 关闭。
7. **完整三语本地化与纯逻辑单元测试**：覆盖简体中文 / English / Русский，并在 `tests/tools/main.swift` 覆盖配置、状态机、坐标换算、矢量标注与工具栏定位逻辑。

### Non-Goals
- **不支持 macOS 11–13 的截图能力**：macOS 11–13 用户看不到此按钮，无需维护 `/usr/sbin/screencapture` CLI 回退链路。
- **本期不做跨进程 UI 子控件级吸附（AXUIElement）**：避免引入额外的 macOS「辅助功能」隐私权限；保留架构扩展点，未来可作为可选开关叠加。
- **本期不做长截图（滚动截屏）、OCR 识字、录屏/GIF**。
- **本期仅实现 macOS 端**：Windows / Linux 后续按同一 `tools/*.json` 配置协议独立移植。

### Anti-Goals（绝不可发生）
- **不可破坏 macOS 11–13 启动兼容性**：`ScreenCaptureKit` 必须弱链接（`-weak_framework ScreenCaptureKit`），禁止在 macOS 11–13 上因缺少框架符号崩溃。
- **不可锁死桌面**：任何异常、按 `Esc`、右键取消、显示器热插拔或权限缺失，都必须彻底清理全屏遮罩窗口并恢复焦点。
- **不可默认把小猫自己或工具栏截进画面**：抓屏时默认排除 KuroCat 自身小猫窗口、rail 和采集遮罩（允许在设置中可选开启「包含桌宠」）。
- **不可破坏空闲内存与性能**：非截图/非贴图期间不常驻大尺寸位图缓存，关闭贴图或结束截图后立即释放 `CGImage` / `CIImage` 内存。
- **不可违背 `docs/PRODUCT_PROGRESS.md` 中的任何红线**（拖拽前臂一致性、喷枪印章缓存、自动更新校验、坐标/皮肤校验脚本等）。

---

## 3. 技术约束（Constraints）

- **构建体系**：[build.sh](file:///Users/dounai/Project/KuroCat/build.sh) 使用 `swiftc -swift-version 5 -Osize` 直接编译 `arm64 + x86_64` Universal 二进制，部署目标 `-target *-apple-macos11.0`，零 SwiftPM/第三方库依赖。
  - 需新增链接参数：`-framework CoreImage` 与 `-Xlinker -weak_framework -Xlinker ScreenCaptureKit`。
- **隐私权限**：
  - 仅按需请求 macOS「屏幕录制（Screen Recording）」权限（`CGPreflightScreenCaptureAccess()` / `CGRequestScreenCaptureAccess()`）；未授权时弹出本地化引导并支持一键跳转 `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`。
  - 不新增「辅助功能」权限。
- **全屏与多空间**：遮罩与贴图窗口需正确配置 `collectionBehavior`（`.canJoinAllSpaces`、`.fullScreenAuxiliary`、`.stationary`）并协调 `OverlayWindow` 与 `ToolRailController` 的层级与显隐。
- **本地化**：所有新增 UI 文案、菜单、提示气泡、配置报错均通过 `L(zh, en, ru)` / `tr(zh, en, ru)` 实现三语。

---

## 4. 方案选型与开源参考（Approaches & Open-Source References）

在正式设计前评估了以下 3 个方案：

| 方案 | 核心思路 | 权衡 |
|---|---|---|
| **方案一（已选）**：纯原生 AppKit + CoreGraphics + ScreenCaptureKit（窗口级吸附，macOS 14+） | 进程内纯原生实现抓屏、全屏冻结选区、放大镜、**可二次编辑的矢量标注对象系统** + CoreImage 马赛克/模糊与多贴图浮窗，利用 `CGWindowListCopyWindowInfo` 做窗口级吸附 | 零依赖、毫秒级启动、内存极低、仅增「屏幕录制」1 项权限；放弃 macOS 11–13 后无需 CLI 回退，链路极简。不含跨进程按钮级子控件吸附 |
| **方案二**：纯原生 + `AXUIElement` 子控件级吸附 | 在方案一基础上通过 Accessibility API 识别软件内部单个按钮/侧边栏/图片块 | 自动框选更细，但会多增加敏感的「辅助功能」权限弹窗，且 Electron / 自绘应用兼容性差。可在方案一稳定后作为可选增强追加 |
| **方案三**：原生抓屏 + `WKWebView`（HTML5 Canvas）标注层 | 抓屏与贴图用原生，标注画布与工具栏放全屏透明 `WKWebView` | 工具栏样式开发快且理论上利于跨端复用，但常驻 WebContent 进程吃数十 MB 内存、冷启动易白屏闪烁、多屏 Retina 坐标与中文输入法焦点风险高 |

**选定方案一（并仅面向 macOS 14+ 提供此工具）**：最符合 KuroCat 轻量、原生、零依赖、低权限负担的产品定位，同时去掉 macOS 11–13 兼容包袱后，抓屏完全走官方现代 `SCScreenshotManager`，代码更简洁稳定。

### 开源项目调研与合规复用策略（对照 `SuperMenu` 适配方式）

KuroCat 主体采用 **MIT License**（见 [LICENSE](file:///Users/dounai/Project/KuroCat/LICENSE) 与 [THIRD_PARTY_NOTICES.md](file:///Users/dounai/Project/KuroCat/THIRD_PARTY_NOTICES.md)）。调研了当前社区的 macOS Swift 截图/标注/贴图开源项目后，结论如下：

- **可合法参考与按需适配的 MIT 项目**（适配代码需按 `SuperMenu` 同样规范在文件头与 `THIRD_PARTY_NOTICES.md` 声明版权）：
  1. **[joeynyc/SnapClean](https://github.com/joeynyc/SnapClean)**（MIT）：零外部依赖、Swift + `ScreenCaptureKit`（macOS 14+），专注「抓屏 + 标注 + 贴图」三件事，结构最贴近 KuroCat 的轻量化目标。
  2. **[lzhgus/Capso](https://github.com/lzhgus/Capso)**（MIT）：模块化拆分为 `CaptureKit` / `AnnotationKit`，其矢量标注对象模型、原地标注与贴图设计可直接参考。
  3. **[8tp/ScreenCap](https://github.com/8tp/ScreenCap)** 与 **[OMARVII/Shotnix](https://github.com/OMARVII/Shotnix)**（MIT）：Swift + `ScreenCaptureKit`，覆盖标注工具、模糊/像素化遮挡与可调透明度的桌面贴图。
- **明确不复用代码的项目（协议不兼容或缺失）**：
  - `sw33tLie/macshot`、`iSoldLeo/Mio` 均为 **GPLv3**，与 MIT 协议不兼容，**禁止复制或改编其源码**。
  - `JFSAS/Snaplet` 缺少明确的根目录开源协议文件，存在分发合规风险，不直接复用源码。
- **落地方式**：上述 MIT 项目大多基于 SwiftUI 独立编辑器窗口或 SPM 多包组织，而 KuroCat 要求**选区原地双层工具栏（Snipaste 风格）+ 纯 AppKit 零 SPM 依赖直编**，因此不能整包照搬，但在实现阶段可优先参考并按需适配上述 MIT 项目的成熟核心逻辑（如 `ScreenCaptureKit` 多屏抓屏封装、矢量标注命中检测与控制点变换、`CoreImage` 马赛克/模糊管线、贴图浮窗面板），避免从零踩坑；凡直接改编自 MIT 项目的模块均同步登记至 [THIRD_PARTY_NOTICES.md](file:///Users/dounai/Project/KuroCat/THIRD_PARTY_NOTICES.md)。

---

## 5. 架构与模块划分

在 `Sources/Tools/` 下新增 `Screenshot/` 目录，与 `FileMenuTool.swift` 平级协作：

```text
Sources/Tools/
├── ToolModel.swift               # 扩展 ToolIconKey("screenshot")、KuroTool 上下文菜单能力、迁移播种
├── HotKeyManager.swift           # 扩展 Screenshot 默认快捷键一次性播种（⌃⌥A）
├── ToolRailController.swift      # 泛化右键菜单，支持按工具实例跳设置页并预选该工具
├── FileMenuTool.swift            # 实现通用上下文菜单协议
└── Screenshot/
    ├── ScreenshotTool.swift          # KuroTool / KuroToolType 接入、配置解析、权限引导、会话协调
    ├── ScreenCaptureEngine.swift     # macOS 14+ ScreenCaptureKit 多屏抓屏 & CGWindowList 窗口矩形采集
    ├── CaptureSessionModel.swift     # 纯 Swift 选区状态机、窗口吸附、坐标换算、放大镜取色计算（可单测）
    ├── CaptureOverlayController.swift# 多屏全屏冻结 NSPanel 生命周期、键盘/鼠标事件分发、保存/复制/贴图输出
    ├── CaptureCanvasView.swift       # 冻结底图、暗色遮罩、选区框/8控制点、实时像素放大镜、矢量标注预览与内联文字编辑
    ├── AnnotationEngine.swift        # 9 种矢量标注模型、Undo/Redo 栈、CoreImage 马赛克/模糊、透明层合成与橡皮擦（可单测）
    ├── CaptureToolbarView.swift      # Snipaste 风格双层浮动工具栏（主栏 + 二级参数栏 + 边界自动避让布局）
    └── PinWindowManager.swift        # 多张置顶贴图浮窗管理（拖拽、滚轮缩放、透明度、右键菜单、双击/Esc 关闭）
```

同时修改：
- [Sources/AppDelegate.swift](file:///Users/dounai/Project/KuroCat/Sources/AppDelegate.swift)：按 `@available(macOS 14.0, *)` 条件注册 `ScreenshotTool`，协调截图期间隐藏 rail、阻止重入、绑定 Toast、更新菜单栏「🧰 工具」子菜单。
- [Sources/OverlayWindow.swift](file:///Users/dounai/Project/KuroCat/Sources/OverlayWindow.swift)：将设置第 4 页从 `SuperMenu` 升级为通用的「工具」页，支持选择并配置不同类型工具（`FileMenuTool` / `ScreenshotTool`）。
- [build.sh](file:///Users/dounai/Project/KuroCat/build.sh)：加入新增源文件与 `-framework CoreImage`、`-Xlinker -weak_framework -Xlinker ScreenCaptureKit`。

---

## 6. 核心详细设计

### 6.1 Tools 框架接入、配置协议与 macOS 14+ 门控

#### JSON 配置格式（`~/Library/Application Support/KuroCat/tools/screenshot.json`）
```json
{
  "schemaVersion": 1,
  "id": "screenshot",
  "type": "screenshot",
  "title": "截图",
  "icon": "screenshot",
  "order": 1,
  "enabled": true,
  "config": {
    "saveDirectory": "~/Desktop",
    "imageFormat": "png",
    "includeKuroCat": false
  }
}
```
- `saveDirectory`：默认 `~/Desktop`（允许配置自定义目录，不存在时回退桌面）。
- `imageFormat`：`"png"`（默认）或 `"jpeg"`（用于保存文件时的默认格式）。
- `includeKuroCat`：默认 `false`（抓屏时排除小猫窗口与工具栏；设为 `true` 时保留小猫本体，但仍始终排除工具栏和采集遮罩）。

#### 首次启动与老用户迁移播种
- 在 `ToolConfigLoader.ensureDefaultConfigIfNeeded()` 之外，新增按系统版本判断的 `ensureDefaultScreenshotConfigIfNeeded()`：
  - 仅在 `ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14`（或 `#available(macOS 14.0, *)`）执行；
  - 由 UserDefaults 键 `KuroCat.ScreenshotToolSeeded` 保护，仅播种一次：如果 `tools/` 目录中还没有 `type == "screenshot"` 的配置，则写入 `screenshot.json`（`order: 1`，排在 `quick-access.json` 的 `order: 0` 之后）。用户若手动删除，不再复活。
- **macOS 11–13 行为**：
  - 不注册 `ScreenshotTool`，不播种 `screenshot.json`；
  - `ToolRegistry.reload()` 若读到用户同步过来的 `type == "screenshot"` 文件，在 macOS < 14 上静默忽略（不记入 `issues` 报错，不显示按钮，不注册快捷键）。

#### 图标键、默认快捷键与右键菜单
- **图标键**（*设计师默认决定*）：`ToolIconKey` 新增 `"screenshot"`，映射到 macOS SF Symbol `"scissors"`（剪刀图标直观且与 `supermenu` 视觉区分明显，支持 `isTemplate = true` 自动适配明暗模式）。
- **默认全局快捷键**（*设计师默认决定*）：`HotKeyStore` 新增独立一次性播种标记 `KuroCat.ScreenshotHotkeySeeded`，为首个 `screenshot` 工具默认绑定 **`⌃⌥A`**（`keyCode: 0`, `controlKey | optionKey`），避开 SuperMenu 的 `⌃⌥M` 和系统保留的 `⌘⇧3/4/5`。
- **Rail 右键菜单泛化**：为 `KuroTool` 增加可选扩展（如 `ToolContextMenuProvider` 协议或默认方法）：
  - `FileMenuTool` 保持现有「打开配置文件夹 / 设置… / 隐藏」；
  - `ScreenshotTool` 显示：「开始截图」「打开截图保存目录」「关闭全部贴图 (N)」（仅存在贴图时显示）「设置…」「隐藏」。
  - 点击任意工具右键的「设置…」会打开设置第 4 页并**自动预选该工具**。

#### 设置第 4 页升级（「工具 / Tools / Инструменты」）
- 标签名称由 `SuperMenu` 改为 `工具 / Tools / Инструменты`。
- 顶部显示工具选择器（下拉框或分段切换，列出所有已加载工具，例如 `快速访问 (SuperMenu)`、`截图`）。
- 选中 `FileMenuTool` 时渲染原有 SuperMenu 配置卡片（行为 100% 保持不变）。
- 选中 `ScreenshotTool` 时渲染截图配置卡片：
  1. **启用**开关（同步控制 rail 按钮显隐与全局快捷键注册）；
  2. **截图全局快捷键**录制器（`ShortcutRecorderView` + 恢复默认 `⌃⌥A` + 冲突状态提示）；
  3. **默认保存目录**（显示路径 + 选择目录按钮，覆盖 JSON 默认值，保存在 `ToolPreferences`）；
  4. **保存格式**（PNG / JPEG 分段控件）；
  5. **截图时包含桌宠**开关（默认关）；
  6. **屏幕录制权限状态**行（已授权显示绿字；未授权显示「前往系统设置授权…」按钮）。

---

### 6.2 屏幕采集与窗口检测（`ScreenCaptureEngine.swift`）

1. **权限前置检查**：
   - 触发截图时先调用 `CGPreflightScreenCaptureAccess()`。
   - 若为 `false`：调用 `CGRequestScreenCaptureAccess()` 并弹出本地化提示（告知需在「系统设置 → 隐私与安全性 → 屏幕录制」中勾选 KuroCat，附「打开系统设置」按钮），不打开空白黑屏遮罩。
2. **多显示器同步抓屏（macOS 14+ `ScreenCaptureKit`）**：
   - 触发前立即隐藏 `ToolRailController`，记录当前前台应用 `previousFrontmostApp`。
   - 调用 `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)`。
   - 收集排除窗口列表：始终排除 `ToolRailPanel`、采集遮罩；当 `includeKuroCat == false` 时排除 `OverlayWindow`（小猫窗口）；**保留**当前屏幕上的已贴图 `PinPanel`（与 Snipaste 一致，允许对贴图再截图）。
   - 对每个 `SCDisplay` 通过 `NSScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]` 匹配对应的 `NSScreen`，在 `TaskGroup` 中并发调用 `SCScreenshotManager.captureImage(contentFilter:configuration:)`：
     - `configuration.width = Int(screen.frame.width * screen.backingScaleFactor)`
     - `configuration.height = Int(screen.frame.height * screen.backingScaleFactor)`
     - `configuration.showsCursor = false`
     - `configuration.scalesToFit = false`
3. **窗口矩形快照（窗口级自动吸附）**：
   - 抓屏同时调用 `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`。
   - 过滤掉：自身 `ownerPID == getpid()` 的非贴图窗口、`kCGWindowAlpha <= 0`、宽高 `< 16pt`、`kCGWindowLayer < 0`（壁纸/桌面底层）或系统不可见透明覆盖层（如 WindowServer 菜单阴影）。
   - 将 Quartz 坐标（主屏左上角为原点、Y 向下）统一换算为 AppKit 全局坐标（主屏左下角为原点、Y 向上），按 Z-order 从前到后保存，并裁切到所属显示器边界。

---

### 6.3 全屏冻结选区与像素放大镜（`CaptureSessionModel.swift` / `CaptureOverlayController.swift` / `CaptureCanvasView.swift`）

#### 全屏冻结窗口布局
- 为每个已抓屏的 `NSScreen` 创建一个无边框 `NSPanel`：
  - `frame = screen.frame`
  - `level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))`（覆盖菜单栏与 Dock）
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`
  - `hasShadow = false`，`isOpaque = true`，`acceptsMouseMovedEvents = true`。
- 激活规则：短暂 `NSApp.activate(ignoringOtherApps: true)` 让鼠标所在屏幕的遮罩成为 key window 以接收键盘事件（Esc / ⌘Z / ⌘C / Shift / C / 方向键）；结束或取消时调用 `restoreFrontmost` 归还焦点。
- **防重入与安全退出**：
  - 已有活动会话时再次触发工具：直接忽略（不叠加双层遮罩）。
  - 监听 `NSApplication.didChangeScreenParametersNotification`：截图期间若显示器热插拔，安全取消并清理。
  - `AppDelegate` 的 `toolRail.isUIActiveProvider` 纳入 `isCaptureSessionActive`，保证截图期间悬停小猫区域不会弹出工具栏。

#### 选区状态机（`CaptureSessionState`）
1. **`.detecting`（待选/窗口自动吸附）**：
   - 鼠标移动时在当前屏幕的窗口列表中按 Z-order 命中首个包含光标的窗口，高亮其边界（若无命中则高亮整块屏幕）；
   - 在选区左上角上方显示尺寸浮标（如 `840 × 520`，显示物理像素或逻辑点——*设计师默认决定*：按 macOS 截图与 Snipaste 习惯，在 Retina 屏上显示逻辑点尺寸或可清晰标注，默认显示实际导出像素尺寸 `W × H`）；
   - **左键单击**（移动距离 ≤ 3pt）：立即锁定该高亮窗口为选区，进入 `.selected` 并弹出工具栏；
   - **左键按下拖拽**（移动距离 > 3pt）：进入 `.dragging`，按拖拽起点与当前光标生成自定义选区，松手进入 `.selected` 并弹出工具栏；
   - **右键单击**或 **`Esc`**：直接取消截图并退出。
2. **`.selected`（选区已确定，未选中标注工具）**：
   - 当尚未有任何标注时：显示高亮蓝框 + 8 个白色带蓝边控制点（四角 + 四边中点），拖拽控制点可微调选区尺寸（支持反拖翻转），选区内部拖动平移，方向键每次移动 `1pt`（按住 `Shift` 移动 `10pt`）；
   - 当已有标注且取消选中绘图工具时：点击已有标注对象可选中并二次编辑（移动/缩放/删改，见 6.4 节），选区框保持锁定直到标注被清空或全部撤销回空（与 Snipaste 一致，避免裁剪框变动导致马赛克与矢量坐标错位）；
   - **双击选区空白处** / **`Enter`** / **`⌘C`**：直接合成并复制到剪贴板后退出；
   - **右键单击**：若尚未开始标注，取消本次选区回到 `.detecting`（再次右键退出，贴合 Snipaste 手感）。
3. **`.annotating`（已选中任一标注工具）**：
   - 鼠标在选区内部操作交由当前标注工具处理（8 个选区控制点隐藏以避免误触）；
   - 悬停到已有标注对象的边框/主体或当前选中对象的控制点上时，光标切换为移动/缩放指示，可直接点选并拖动或调整该对象；点击空白处则按当前工具新建标注（与 Snipaste 的丝滑无缝切换一致）；
   - 再次点击主栏中当前激活的工具图标可取消选中，回到 `.selected` 纯选择状态。

#### 实时像素放大镜与取色器
- 在 `.detecting`、`.dragging` 以及拖拽 8 个控制点微调选区时自动显示；进入 `.annotating` 时自动隐藏，避免挡住画图视野。
- **内容**：
  - 上半部：`120 × 120 pt` 放大区，取光标为中心 `15 × 15` 物理像素，采用最近邻插值（`interpolationQuality = .none`）8 倍放大，中心绘制 `1` 像素十字准星；
  - 下半部：深色毛玻璃/半透明信息条，展示：
    - 坐标 `(x, y)`
    - 中心像素色块 + 色值文本（默认 HEX 如 `#2B7CF6`，按 `Shift` 切换为 `RGB(43, 124, 246)`）
    - 底部小字提示 `Shift 切换 / C 复制色值`
- **快捷键**：按 `C` 键将当前显示的 HEX 或 RGB 文本复制到剪贴板，在小猫上显示 Toast（如 `已复制 #2B7CF6`），并直接结束截图。
- **避让逻辑**：默认显示在光标右下方偏移 `(18, -18)`；靠近屏幕右边缘或下边缘时自动翻转到左侧或上方，永不超出屏幕。

---

### 6.4 可二次编辑的矢量标注引擎与马赛克/模糊管线（`AnnotationEngine.swift`）

#### 数据模型与对象级可编辑架构（已选方案 B）
所有标注均作为独立可寻址对象存储在选区局部坐标系的 `AnnotationDocument` 中：
- `objects: [AnnotationObject]`（每个对象拥有唯一 `id: UUID`、类型负载 `kind`、样式参数，以及可选的对象局部擦除路径 `localErasePaths: [EraseStroke]`）
- `selectedObjectID: UUID?`
- `undoStack: [[AnnotationObject]]` / `redoStack: [[AnnotationObject]]`（不可变值快照栈，上限 200 步）

#### 事后点选、变换与再编辑能力
1. **命中检测（Hit-Testing）**：
   - 按 `objects` **逆序（从顶层到底层）**遍历检测；
   - 描边类图形（空心矩形/椭圆、折线、箭头、画笔、荧光笔、笔刷马赛克）按点到路径/线段的最短距离判定，命中容差取 `max(strokeWidth / 2 + 5, 8) pt`；
   - 填充类图形（实心矩形/椭圆、矩形马赛克、文字）命中外包框内部即选中。
2. **选中态与控制点变换**：
   - **矩形 / 椭圆 / 矩形马赛克**：显示虚线选中框 + **8 个控制点**（四角 + 四边中点）支持拖拽缩放与反拖规范化，拖动边框/主体平移；
   - **箭头**：显示**起点与箭头端点 2 个控制点**支持独立改向改长，拖动箭身平移；
   - **折线**：显示各**顶点控制点**支持逐点拖动调整，拖动线段整体平移；
   - **画笔 / 荧光笔 / 笔刷马赛克 / 文字**：显示外包选中框，支持整体拖拽平移；
   - **文字双击再编辑**：双击已有文字标注原地重新打开无边框内联 `NSTextView`（保留原字号、颜色与位置），编辑后点击外部或 `⌘↩` 提交（若清空文本则删除该对象）。
3. **实时属性联动与删除**：
   - 选中任一对象时，二级参数栏同步展示该对象的当前粗细/颜色/字号/强度；修改任一参数即刻更新该对象并压入 Undo 快照；
   - 选中状态下按 `Delete` / `Backspace` 删除该对象（支持 `⌘Z` 撤销）；
   - 按 `Esc` 优先取消当前选中态（若正在输入文字则先提交文字），无选中态时取消截图。

#### 对象级局部擦除与双层合成管线（解决「可移动对象 + 橡皮擦」冲突）
渲染由预览与导出共用的 `AnnotationRenderer` 执行：
1. **底层**：原始高分屏截图按选区裁剪后的 `CGImage`（永不破坏）。
2. **逐对象渲染**：按 `objects` 顺序绘制每个对象：
   - 若该对象 `localErasePaths.isEmpty`（绝大多数情况）：直接绘制到画布（零额外离屏开销）；
   - 若该对象存在 `localErasePaths`：调用 `CGContext.beginTransparencyLayer` → 绘制该对象本体（马赛克/模糊对象裁剪自预烘焙底图）→ 以 `CGBlendMode.clear` 绘制其局部 `localErasePaths` → `endTransparencyLayer`。
3. **橡皮擦交互**：
   - 拖拽橡皮擦时，命中路径覆盖到的每个 `AnnotationObject` 会按其局部坐标追加一条 `EraseStroke`（并在平移该对象时随对象一起平移，擦除缺口紧跟对象不留残影；对缩放后的矩形/椭圆按比例映射或随局部坐标同步缩放）；
   - 若某对象几乎被完全擦除或用户用橡皮擦直接单击非自由手绘小对象（*设计师默认决定*：单击可直接删除该标注，拖拽则做局部精细擦除），均可单步 `⌘Z` 完美还原。
4. **最终导出**：`Copy` / `Save` / `Pin` 调用同一个 `AnnotationRenderer.renderComposite(...)` 在原生 Retina 分辨率下输出无锯齿成图。

#### 9 种标注工具规格（对应参考图主栏从左到右）
| # | 工具 | 创建与二次编辑 | 二级参数栏配置 |
|---|---|---|---|
| 1 | **矩形** | 拖拽创建（`Shift` 正方形）；选中后 8 控制点缩放 + 平移 | 3 档线宽（2 / 4 / 7 pt）+ 空心/实心切换 + 颜色板 |
| 2 | **椭圆** | 拖拽创建（`Shift` 正圆）；选中后 8 控制点缩放 + 平移 | 3 档线宽 + 空心/实心切换 + 颜色板 |
| 3 | **折线 / 直线** | 点击依次添加顶点，双击/`Enter` 结束（按住拖拽直接拉直线，`Shift` 吸附 45°）；选中后可拖顶点 + 平移 | 3 档线宽 + 颜色板 |
| 4 | **箭头** | 拖拽绘制 Snipaste 风格渐宽实心箭头；选中后可拖起止端点 + 平移 | 3 档粗细 + 颜色板 |
| 5 | **画笔（铅笔）** | 二次贝塞尔中点平滑手绘；选中后可平移、改色/粗细 | 3 档粗细 + 颜色板 |
| 6 | **荧光笔（马克笔）** | 宽笔触半透明（`alpha = 0.38`）手绘（`Shift` 水平直线）；选中后可平移、改色/粗细 | 3 档宽笔触（10 / 18 / 28 pt）+ 颜色板（默认高亮色） |
| 7 | **马赛克 / 模糊** | 支持**自由涂抹（画笔）**与**框选矩形区域**两种模式；矩形马赛克支持 8 控制点缩放 + 平移 + 实时调强度，笔刷马赛克支持平移与调强度 | 对应参考图：3 档笔刷粗细（点）+ **画笔/框选区域**模式 + **马赛克（像素格）/ 高斯模糊**切换 + **强度滑块**（像素块 `6–32 px` / 模糊半径 `4–24 px`） |
| 8 | **文字** | 点击弹出透明无边框内联 `NSTextView`（完整支持中/英/俄系统输入法），点击外部或 `⌘↩` 提交；选中后可平移、改字号/颜色，**双击原地再编辑** | 3 档字号（小 14 / 中 20 / 大 28 pt）+ 颜色板 |
| 9 | **橡皮擦** | 拖拽对命中的标注对象追加局部擦除蒙版（仅擦标注不伤原图，对象移动时缺口跟随），单击可快速移除单个标注 | 3 档橡皮擦粗细（12 / 24 / 40 pt） |

#### 马赛克 / 模糊性能优化
- 仅在用户切换到马赛克/模糊工具或拖动强度滑块时，用 `CoreImage`（复用单个 `CIContext`）对当前选区底图做一次 `CIPixellate`（按 `kCIInputScaleKey`）或 `CIGaussianBlur`（先 `clampedToExtent()` 再模糊并裁回原 `extent` 消除边缘发白）预烘焙并按 `(mode, intensity)` 缓存。
- 拖拽涂抹或移动矩形马赛克期间，每帧只做轻量的 `CGContext.clip` + `draw(cachedFilteredImage)`（对象挪动到新位置时自然呈现新位置底图的马赛克效果），保证 60/120 FPS 丝滑不掉帧。
- 会话结束时清空该缓存。

---

### 6.5 双层浮动工具栏（`CaptureToolbarView.swift`）

严格对照用户提供的参考图结构实现：

```text
主栏（Row 1）:
[ ▭ ] [ ○ ] [ ∧ ] [ ↗ ] [ ✎ ] [ 🖍 ] [ ❖ ] [ I ] [ ⌫ ]  |  [ ↶ ] [ ↷ ]  |  [ 💾 ] [ ❐ ] [ ✓ ]
 矩形   椭圆   折线   箭头   画笔  荧光笔 马赛克 文字 橡皮擦     撤销   重做       保存   贴图  复制完成

二级参数栏（Row 2，随当前激活工具出现，以马赛克为例）:
[ • ] [ ● ] [ ⬤ ] [ ▨ / ✎ ] | [ ⊞  ━━━▢━━━━━ ]
 小     中     大    区域/涂抹   像素格/模糊 + 强度滑块
```

- **视觉风格**（*设计师默认决定*）：采用干净的浅色/系统适配圆角卡片（`cornerRadius = 6`，细描边 + 轻微阴影，激活按钮高亮系统蓝色 `#0A84FF`），与参考图和 KuroCat 极简设置页视觉协调，图标使用统一矢量路径或 SF Symbols，确保 Retina 锐利。
- **工具栏智能定位**：
  1. 优先放在选区**下方右对齐**（距离选区底部 `8pt`，右边缘对齐选区右边缘，若左侧超出屏幕则向右夹紧）；
  2. 若选区下方剩余高度不足以容纳双层工具栏（约 `76pt`），翻转至选区**上方右对齐**；
  3. 若上下空间均不足（如全屏截图），停靠在选区**内部右下角**留 `10pt` 边距；
  4. 二级参数栏紧贴主栏下方（若主栏在选区上方，二级栏放在主栏与选区之间或主栏上方，始终不跑出屏幕）。
- **键盘快捷操作**：
  - `⌘Z` 撤销、`⌘⇧Z` 重做
  - `⌘S` 保存、`⌘C` / `Enter` 确认复制、`⌘T`（或按钮点击）贴图
  - `Esc`：若正在输入文字则提交/退出文字框；否则取消并关闭截图遮罩

---

### 6.6 输出动作与多窗口贴图系统（`PinWindowManager.swift`）

1. **确认复制（✓）**：
   - 调用 `AnnotationRenderer.renderComposite(...)` 生成 Retina `CGImage`；
   - 写入 `NSPasteboard.general`（同时写入 `.png` 与 `.tiff` 表示以兼容所有 macOS 应用与微信/飞书/浏览器）；
   - 关闭遮罩、归还原前台 App、小猫弹 Toast `已复制到剪贴板`。
2. **保存（💾）**：
   - 先合成最终 `CGImage` 并关闭全屏冻结遮罩（避免 `NSSavePanel` 被高层级遮罩挡住）；
   - 弹出 `NSSavePanel`，默认路径取设置的 `saveDirectory`，默认文件名 `KuroCat_yyyy-MM-dd_HH-mm-ss.png`（或 `.jpg`，跟随 `imageFormat` 设置）；
   - 写入成功后小猫弹 Toast `已保存截图`。
3. **贴图（❐ Pin）**：
   - 合成最终 `CGImage`，在**选区对应的精确屏幕坐标与尺寸**上创建一个 `PinPanel`，再无缝关闭冻结遮罩，视觉上选区直接「浮起」成为贴图；
   - **窗口属性**：
     - `NSPanel`，`.borderless` + `.nonactivatingPanel`（移动/滚轮缩放时尽量不抢当前工作窗口焦点，点击或快捷键需要时可响应）；
     - 窗口层级：`NSWindow.Level.floating`（当 KuroCat 开启 `fullScreenOverlay` 时协调层级避免异常遮挡），`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`；
     - 外观：柔和阴影 `hasShadow = true`，默认 `1pt` 半透明边框，鼠标悬停时略微高亮边框便于辨识边界。
   - **贴图交互**：
     - **左键拖拽**：自由拖动到任意位置（支持跨显示器）；
     - **鼠标滚轮 / 触控板双指捏合**：以 `10%` 步进平滑缩放，范围 `20% – 500%`，保持宽高比，窗口角落短暂浮现比例胶囊（如 `120%`，0.8s 后淡出）；
     - **`⌥ + 滚轮`（Option + Scroll）**：调节贴图透明度 `20% – 100%`，短暂浮现透明度胶囊（如 `70%`）；
     - **双击贴图** 或 **聚焦状态下按 `Esc`**：关闭当前贴图；
     - **右键菜单**：
       - 复制图片（`⌘C`）
       - 另存为…（`⌘S`）
       - 重置为 100% 大小
       - 透明度子菜单（100% / 75% / 50% / 25%）
       - 关闭此贴图
       - 关闭全部贴图（当存在 ≥ 2 张贴图时显示）
   - **数量与内存保护**：最多同时保留 `32` 张贴图（超出时提示或关闭最早的一张，*设计师默认决定*：超出 32 张时弹出 Toast 提示「最多同时固定 32 张贴图」）；关闭贴图立即从管理器移除并释放图像内存。

---

## 7. 测试与验证计划

1. **新增纯逻辑单元测试（扩展 `tests/tools/main.swift`）**：
   - `ScreenshotOptions` JSON 配置解析（默认值、非法 `imageFormat`、路径展开、`includeKuroCat`）；
   - macOS 14 门控与静默跳过逻辑（模拟 `< 14` 版本时 `type: "screenshot"` 不产生 `ToolLoadIssue`、不播种默认配置）；
   - `CaptureSessionModel` 选区状态机（窗口 Z-order 吸附命中、单击锁定 vs 拖拽框选、8 控制点微调与反拖规范化、Quartz ↔ AppKit 多屏坐标换算）；
   - `AnnotationDocument` & `AnnotationRenderer`（9 种对象创建、逆序命中测试 hit-testing、控制点缩放/端点调整/平移变换、对象级局部擦除随对象同步平移、Undo/Redo 栈与上限、Delete 删除、Retina 导出尺寸校验）；
   - `CaptureToolbarLayout` 智能定位（下/上/内三段避让永不越界）；
   - `PinWindowMath` 缩放范围 `0.2...5.0` 与透明度 `0.2...1.0` 钳制。
2. **仓库强制校验脚本**：
   - `bash scripts/check-rig.sh`
   - `bash scripts/check-skins.sh`
   - `bash scripts/check-eye-closure.sh`
   - `c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test`
   - `c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test`
   - `./build.sh`（验证 `arm64 + x86_64` Universal 编译与弱链接 `ScreenCaptureKit` 符号表）
3. **手工交互验收清单（macOS 14+ 实机）**：
   - 工具栏按钮点击 & 全局快捷键 `⌃⌥A` 触发；
   - 无屏幕录制权限时的引导弹窗与跳转；
   - 单屏 / 双屏 Retina 抓屏清晰度与鼠标跨屏吸附；
   - 放大镜实时像素跟随、`Shift` 切 HEX/RGB、`C` 复制色值；
   - 9 种标注工具 + 二级参数栏 + 撤销/重做 + 橡皮擦擦除马赛克/文字；
   - 复制、保存、多张贴图（缩放/拖拽/透明度/双击与右键关闭）；
   - 设置第 4 页切换 SuperMenu 与截图配置并立即生效；
   - 简体中文 / English / Русский 三语切换检查。

---

## 8. 交由实现阶段自行敲定的细节（Left to the Builder）

以下细节不影响整体产品形态与架构，可在计划和实现时直接采用合理默认值：
- 标注色板的具体 8 个默认预设色值（推荐红/橙/黄/绿/青蓝/紫/黑/白）及各工具的默认初始颜色（如矩形/箭头默认红、荧光笔默认亮黄）；
- 工具栏按钮具体像素间距、矢量图标路径细节与暗色模式微调；
- 折线工具结束绘制的交互细节（双击末尾点 / `Enter` / 右键结束当前折线）；
- 贴图阴影半径、缩放胶囊样式与淡出时长。

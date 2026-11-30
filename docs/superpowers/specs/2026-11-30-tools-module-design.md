# KuroCat Tools 模块设计（v1 · macOS）

- 日期：2026-11-30
- 状态：决策项已确认，待最终批准
- 首版范围：macOS；Windows / Linux 后续按同一套配置协议移植
- 关联文档：`docs/PRODUCT_PROGRESS.md`、`docs/superpowers/specs/`

## 1. 意图

给 KuroCat 增加一个可扩展的「工具（Tools）」模块：开发者只需实现一种工具类型，用户通过配置文件就能添加任意多个工具实例。第一个工具是「快捷文件菜单」——鼠标悬停到小猫上时，猫的左侧或右侧出现工具按钮，点击弹出可配置目录的文件列表，行为参考 [SuperMenu](https://github.com/wu-starlight/SuperMenu)。

同时支持 SuperMenu 的全局热键能力：在「设置 → 快捷键」里为每个工具实例录制一个全局快捷键，按下后无需激活 App，直接在鼠标位置弹出该工具（文件菜单即弹出文件列表）。

选 B 方案（内置工具类型 + 声明式实例配置）而不是纯代码注册（A）或外部进程插件（C），因为目标明确是「可扩展的小工具框架」：新增实例不应要求重新编译，但第一版也不值得为脚本插件付出安全与 UI 一致性的代价。

## 2. 目标

1. 悬停小猫约 200ms 后，在猫窗口外侧出现纵向工具按钮栏（rail），移开后约 400ms 消失。
2. 工具实例由 `~/Library/Application Support/KuroCat/tools/*.json` 声明；一个 JSON = 一个按钮，可配置多个文件菜单。
3. 内置 `fileMenu` 工具类型：点击按钮弹出原生文件菜单，支持文件夹子菜单、图标、按配置过滤隐藏文件、按配置排序、点击打开文件/App/网页书签。
4. 开发者新增工具类型只需实现协议并注册，不需要改配置文件格式。
5. 不干扰现有交互：抚摸、拖拽、甩尾、点击穿透、缩放/旋转、OBS 模式、全屏自动隐藏。
6. 配置错误可见、可恢复：坏文件被跳过，并在菜单栏「工具」子菜单里列出原因。
7. 新增界面文案走现有 `L(zh, en, ru)` 三语体系。
8. 每个工具实例可绑定一个全局快捷键；按下时在鼠标位置激活该工具，不要求 App 在前台。
9. 设置窗口新增「快捷键」页，可录制、修改、清除工具快捷键，并显示注册冲突。

## 3. 非目标（v1 不做）

- Windows / Linux 实现（协议保持可移植，后续移植）。
- 外部脚本 / 可执行插件（C 方案）。
- 图形化工具配置编辑器（提供「打开配置文件夹」和示例文件即可）。
- SuperMenu 的其余能力：终端中打开、菜单栏图标、开机自启。
- 工具与皮肤系统联动、工具皮肤、工具拖拽排序。

## 4. 反目标（做了就算失败）

- 变成一个常驻的启动器/ Dock，拦截用户点击或占用屏幕空间。
- 在渲染 tick 中做磁盘 IO、目录扫描或图标加载，抬高空闲 CPU。
- 修改 `drawNativeScruffDragCat`、`drawDragLimb`、`drawMark` 等红线渲染函数或 `shared/rig.json`。
- 申请输入监控之外的新权限类别（文件访问只遵循 macOS「文件与文件夹」授权，不申请辅助功能权限）、发起网络请求或增加后台常驻进程。
- 因 rail 导致猫本身无法拖拽、无法穿透、无法抚摸。

## 5. 现状与约束

- 悬浮窗 `OverlayWindow` 尺寸严格等于 `360×320 × scale`，再加 `contentTopInset = 64` 的头顶提示区；窗口紧贴猫身，**没有侧边空间**。因此 rail 必须是独立的小面板，不能画进猫窗口。
- 悬停已有每帧信号：`AppDelegate.renderTick()` → `CatCanvasView.updateHoverAndClickThrough()`。rail 复用同一帧循环，不新增定时器。
- 猫窗口默认 `ignoresMouseEvents = true`，按命中区域动态切换；「完全鼠标穿透」开启时只有权限提示可点，按住 ⌥ 临时解锁。
- 应用未启用 App Sandbox；已有 `Application Support/KuroCat/skins` 的路径习惯，tools 目录沿用。
- 部署目标 macOS 11.0，Swift 5；避免仅 macOS 12+ 可用的 API。
- `build.sh` 显式列出 Swift 源文件，新增文件必须同步加入。
- 仓库红线要求三端同步核心交互；本设计把首版限定 macOS，并在 `docs/PRODUCT_PROGRESS.md` 记录 Windows/Linux 移植待办，避免默默破坏规则。

## 6. 方案选择

| 方案 | 内容 | 结论 |
|---|---|---|
| A | 代码内 `KuroTool` 协议 + 注册表，新增工具必须改 Swift 并重编译 | 作为 B 的底层机制保留 |
| B | 内置工具类型 + `tools/*.json` 声明实例；新增实例免编译 | **采用** |
| C | 外部进程插件，KuroCat 调用可执行文件 | 第一版不采用：安全、UI 一致性、IPC、调试成本高 |

## 7. 设计

### 7.1 模块边界与文件

新增 `Sources/Tools/`：

- `ToolModel.swift`
  - `ToolConfig`：解码与校验一个 JSON 实例。
  - `KuroTool` / `KuroToolType` 协议。
  - `ToolRegistry`：内置类型注册、配置目录加载、revision、错误收集。
- `FileMenuTool.swift`
  - `fileMenu` 类型实现：目录读取、排序、图标、NSMenu 构建、打开动作。
- `ToolRailController.swift`
  - `ToolRailPanel`（无边框非激活 `NSPanel`）、按钮布局、悬停显示/隐藏状态机、跟随猫窗口定位。
- `HotKeyManager.swift`
  - Carbon `RegisterEventHotKey` 封装、组合键模型与序列化、注册/注销/冲突处理。
- `ShortcutRecorderView.swift`
  - 设置页里的快捷键录制控件：点击进入录制、显示组合键、⌫/Esc 清除、合法性校验。

修改：

- `Sources/AppDelegate.swift`：启动时创建 rail、在 `renderTick` 末调用 `toolRail.update(...)`、菜单栏增加「工具」子菜单、设置变更联动。
- `Sources/OverlayWindow.swift`：设置窗口「互动」页加入「悬停显示工具按钮」开关（`KuroCat.ToolsEnabled`，默认 true）；新增第 4 个「快捷键」页。
- `build.sh`：把 5 个新文件加入 `SWIFT_SOURCES`。
- 文档：新增 `docs/tools-module.md`（面向用户的配置说明）；更新 `docs/PRODUCT_PROGRESS.md`。

### 7.2 配置文件格式

目录：`~/Library/Application Support/KuroCat/tools/`，一个 `.json` 一个实例，按文件名忽略大小写排序后加载，最多 32 个文件。

```json
{
  "schemaVersion": 1,
  "id": "work-files",
  "type": "fileMenu",
  "title": "工作文件",
  "icon": "folder",
  "order": 10,
  "enabled": true,
  "config": {
    "root": "~/Work",
    "showHidden": false,
    "sort": "foldersFirst",
    "maxItems": 200
  }
}
```

校验规则：

- `schemaVersion`：必须为 1；大于 1 时跳过并提示「需要更新 KuroCat」，小于 1 视为无效。
- `id`：显式写 `id` 时必须匹配 `[A-Za-z0-9_-]{1,32}`；未写时用文件名（去扩展名）原样作为 id，允许中文和空格。有效 id 在同一目录内必须唯一。
- `type`：必须是已注册类型，未知类型跳过并提示。
- `title`：1–40 字符，缺省用 `id`。
- `icon`：平台中立的图标键，不是原始 SF Symbol。v1 键表：`folder`、`doc`、`star`、`clock`、`link`、`grid`、`terminal`、`image`、`music`、`code`、`download`、`home`。macOS 映射到 SF Symbol（如 `folder`→`folder`、`grid`→`square.grid.2x2`、`code`→`curlybraces`）；未知或缺失回退 `grid`。完整映射表写入 `docs/tools-module.md`，Windows/Linux 移植时映射到各自图标。
- `order`：整数，升序；相同则按 `title` 本地化排序。
- `config.root`：展开 `~`、标准化、解析符号链接；用 `stat` 校验必须是存在的目录，否则该实例加载失败并显示原因。**加载阶段只 stat，不枚举目录**，避免启动即触发系统文件授权弹窗。
- `root` 可以直接指向 SuperMenu 的 `~/Library/Application Support/SuperMenu/Items`；已确认它是普通文件夹（文件、文件夹、别名、符号链接），别名解析见 7.4。
- `showHidden`：默认 false。
- `sort`：`foldersFirst`（默认）/ `foldersLast` / `name`。
- `maxItems`：钳制到 20–500，默认 200；超出显示「还有 N 项…」禁用项。
- 未知字段忽略，便于向前兼容；单个文件上限 64KB。
- `enabled: false` 的实例保留但不出现在 rail。

示例文件不自动创建；文档给出一个可复制的 `work-files.json`，并说明把 `root` 指向 SuperMenu 的 `Items` 目录即可复用其内容。

### 7.3 工具类型协议

```swift
protocol KuroToolType {
    static var typeID: String { get }
    static func make(config: ToolConfig) throws -> any KuroTool
}

protocol KuroTool: AnyObject {
    var id: String { get }
    var title: String { get }
    var iconName: String { get }
    var order: Int { get }
    /// 点击 rail 按钮或按下全局快捷键时调用；负责在锚点附近呈现自己的 UI。
    func activate(from anchor: ToolAnchor)
}

enum ToolAnchor {
    case view(NSView)        // rail 按钮：菜单贴着按钮弹出
    case screen(CGPoint)     // 全局快捷键：菜单贴着光标弹出
}
```

- `ToolRegistry` 在启动时注册 `FileMenuTool.self`（`typeID = "fileMenu"`）。
- 配置在加载阶段完成校验，坏实例不进入 rail。
- 未来新类型：新增 Swift 文件、实现协议、在注册表加一行；配置格式不变。

### 7.4 文件菜单工具行为

- 点击按钮时即时构建 `NSMenu`，不在启动或悬停时扫描目录。
- 菜单结构：
  1. `打开「<title>」文件夹`（打开根目录本身）；
  2. 分隔线；
  3. 根目录内容。
- 文件夹项带子菜单，用 `NSMenuDelegate.menuNeedsUpdate` 在展开时懒加载；递归深度上限 20，防止符号链接环。
- 文件、App、`.webloc`：`NSWorkspace.shared.open(url)`。`.app` 等 bundle 在磁盘上是目录，但按 `isPackage` 当作叶子项，不展开子菜单。
- 隐藏文件按 `showHidden` 过滤；`.DS_Store` 始终隐藏。
- 符号链接和 Finder 别名都解析到目标（别名用 `URL(resolvingAliasFileAt:options:.withoutUI)`）；失效目标显示为禁用项，标题追加「(失效)」。
- 图标：`NSWorkspace.shared.icon(forFile:)`，16pt；`NSCache` 上限 256；单目录超过 80 项时后台队列异步加载，避免首次展开卡顿。
- ⌘ + 点击（文件或文件夹）：复制完整路径到剪贴板，并用现有猫头 toast 提示「已复制路径」。
- ⌥ + 点击文件：在父目录打开终端；⌥ + 点击文件夹：在该文件夹打开终端；终端不存在时 toast 提示「终端不可用」。
- 文件夹项默认带子菜单；按住 ⌘/⌥ 时通过 `menu(_:willHighlight:)` 临时移除 `submenu`，让父项 action 能触发，`menuDidClose` 时恢复（移植 SuperMenu 的做法）。
- 终端选择：默认 `/System/Applications/Utilities/Terminal.app`；设置「系统」页新增「终端」下拉（Terminal / iTerm / 自定义 .app），持久化 `KuroCat.TerminalApp` 与 `KuroCat.CustomTerminalPath`。打开方式为 `NSWorkspace.open([directory], withApplicationAt:)`。
- 空目录显示禁用的「（空文件夹）」；不可读目录显示禁用的「无法读取」。
- 排序使用 `localizedStandardCompare`；按实例配置 `foldersFirst` / `foldersLast` / `name`。
- `.app`、`.webloc`、`.txt` 等扩展名在菜单标题中隐藏，完整文件名仍用于打开与复制路径（与 SuperMenu 一致）。
- 以上实现以 SuperMenu（MIT）的 `MenuManager.swift` 为参考适配；源文件头部保留版权说明，并新增 `THIRD_PARTY_NOTICES.md` 收录完整 MIT 文本。

### 7.5 悬停侧栏（rail）

面板：

- `NSPanel`，`styleMask: [.borderless, .nonactivatingPanel]`，透明背景、无阴影。
- 层级与猫窗口一致或 +1：全屏覆盖模式用 `CGWindowLevelForKey(.popUpMenuWindow) + 1`，否则 `.floating`。
- `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`，不抢焦点、不进 Mission Control。
- 初始 `ignoresMouseEvents = true`；显示时才接收鼠标。

布局：

- 按钮 30×30，间距 4，内边距 4，面板宽 38；最多显示 8 个工具，超出部分 v1 不滚动（配置上限提示）。
- 位置：根据猫窗口所在屏幕的 `visibleFrame`，选择左右两侧空间更大的一边；`x = window.maxX + 8` 或 `window.minX - 8 - railWidth`；`y` 以猫窗口竖直中心对齐，再钳制进 `visibleFrame`。
- 每次 tick 只在窗口 frame、屏幕或工具列表变化时重算位置。

显示状态机（复用 render tick，无新定时器）：

- 指针进入猫窗口外扩 8pt 的区域：开始 200ms 悬停计时。
- 计时到达且 rail 有可用工具：淡入 120ms 显示，面板开始接收鼠标。
- 指针移到 rail 上：保持显示，重置隐藏计时。
- 指针离开猫窗口和 rail：400ms 后淡出并恢复 `ignoresMouseEvents = true`。
- 以下情况立即隐藏：没有工具、用户关闭工具、猫被隐藏、`obsCaptureMode > 0`（所有 OBS 模式，rail 不在捕获画面内，避免直播时桌面上多出按钮）、全屏自动隐藏、拖拽中、编辑模式、设置/换装间窗口打开。
- 菜单弹出期间（menu tracking）保持 rail 可见；此时 ⌥ 只决定“是否显示 rail”，不再影响已打开的菜单；`menuDidClose` 后重新判断光标位置与 ⌥ 状态，按正常计时隐藏。
- **完全鼠标穿透开启时**：只有光标位于猫悬停区域内且按住 ⌥ 才显示 rail 并接受点击；⌥ 不会在其他位置凭空唤出 rail。菜单一旦打开，松开 ⌥ 不关闭菜单、也不隐藏 rail，直到菜单关闭后重新判断。

按钮：

- 原生 `NSButton`，仅图片（模板 SF Symbol），hover/pressed 自绘浅色圆角背景，tooltip 为实例 `title`，无障碍标签同 `title`。
- 点击调用 `tool.activate(from: .view(button))`；文件菜单在按钮下方弹出 `NSMenu`（`popUp(positioning:at:in:)`）。与全局热键共用同一个 present 辅助方法：必要时先激活 KuroCat，菜单关闭后把焦点还给原 App。
- 若 `popUp` 在非激活面板上出现焦点问题，回退方案是先把 rail 设为 key（不激活 App）再弹出；实现时验证。

### 7.6 全局快捷键

- 使用 Carbon `RegisterEventHotKey`（`HotKeyManager.swift`），与 SuperMenu 相同；**不需要辅助功能权限**。`build.sh` 已链接 `Carbon`。
- 组合键模型 `KeyCombo`：`keyCode: UInt32` + Carbon 修饰键（⌘ / ⌥ / ⌃ / ⇧）。安全规则：
  - 至少需要两个修饰键（⌘/⌥/⌃/⇧ 中任取 ≥2），且至少包含 ⌘/⌥/⌃ 之一；单修饰键组合（如 `⌘C`、`⌥M`）和仅 ⇧ 组合一律不接受，避免注册后全局吞掉其他 App 的常用操作。
  - 额外拒绝系统保留组合：`⌘⇧Q`、`⌃⌘Q`、`⌘⌥Esc`、`⌘⇧3`、`⌘⇧4`、`⌘⇧5`、`⌃⌘Space`（按 keyCode + modifiers 精确匹配）。
  - 录制控件实时校验；非法组合显示行内原因，不写入。
- 每个工具实例最多一个快捷键。App 内重复分配时，后设置的组合被拒绝，行内提示「已被其他工具使用」，保留原值。
- 注册失败（被其他 App 占用）时：不保存新组合，恢复上一个可用组合，设置页对应行显示「⚠️ 快捷键被其他应用占用」。
- 绑定存储：`UserDefaults` 键 `KuroCat.ToolHotkeys`，值为 `[toolID: {keyCode, modifiers, savedAt}]`。**不写回工具 JSON**——JSON 是声明式实例配置，快捷键属于本机偏好，避免重写用户文件。
- 绑定生命周期：
  - 工具加载 / 重载后立即应用绑定。
  - `enabled: false` 的工具保留绑定，在快捷键页显示为停用行（不可录制），其组合仍视为被占用。
  - 工具 JSON 被删除后绑定保留在 UserDefaults 中，但**不占用**组合；同名 id 再次出现时自动恢复。
  - 绑定上限 128 条，超出按 `savedAt` 淘汰最旧。
- 按下快捷键时：
  - 忽略：NSMenu 正在跟踪、`ShortcutRecorderView` 正在录制、`NSApp.modalWindow != nil`。
  - 否则记住当前前台 App，`NSApp.activate(ignoringOtherApps: true)` 后调用 `tool.activate(from: .screen(NSEvent.mouseLocation))`，在光标处弹出；菜单关闭后把焦点还给原 App（若仍在运行）。SuperMenu 的实际做法同样是先 `activate` 再 `popUp`，因此本设计不承诺“完全不激活”；KuroCat 是 `LSUIElement`，不会出现 Dock 图标或主窗口。
  - 热键会被现有只监听模式的 `InputEngine` 看到，继续触发猫咪的按键动画，不做额外抑制。
- 快捷键是否生效只看 `KuroCat.ToolsEnabled` 与上述忽略条件；猫被隐藏、OBS 任一模式、全屏自动隐藏、编辑模式、设置窗口打开时**仍然可用**（它们是用户显式触发的）。rail 的显示条件独立，见 7.5。
- 录制期间临时挂起全部全局热键，录制结束后恢复，避免录制时误触发。
- 默认值：首个 `fileMenu` 实例（`order` 最小）在用户从未配置过任何工具快捷键时默认绑定 `⌃⌥M`（SuperMenu 的默认值）；注册失败则保持未绑定并提示。使用 `KuroCat.ToolHotkeysSeeded` 标记“已播种/已清除”，用户清除后不再自动恢复。
- `HotKeyManager` 以 SuperMenu（MIT）的 Carbon 封装为基础改成多实例：每个 tool id 一个注册，单个事件处理器读取 `EventHotKeyID` 分发；仍然遵循「先注册新组合成功，再释放旧组合」。
- `ShortcutRecorderView` 移植 SuperMenu 的录制控件：录制时通过 `performKeyEquivalent` 吞掉 App 菜单快捷键，文案改用 `L(zh, en, ru)`，并补充 ⌫ 清除。

### 7.7 菜单栏与设置

菜单栏新增「🧰 工具」子菜单：

- `启用工具`（勾选，绑定 `KuroCat.ToolsEnabled`；关闭后 rail 和全局快捷键一起停用）。
- `重新加载工具`。
- `打开工具配置文件夹`（不存在则创建）。
- 若有加载错误：分隔线 + 若干禁用项，如 `⚠️ work.json：root 不存在`。
- 没有任何工具：显示禁用项「暂无工具 · 打开配置文件夹」+ 打开项。

设置窗口「互动」页新增开关「启用工具」，同时控制 rail 与全局快捷键，与菜单栏项双向同步。

设置窗口新增第 4 个 tab「快捷键」（`KuroTabBarView` 由 3 段改为 4 段）：

- 卡片「工具快捷键」：每个已加载工具一行，行高沿用 41pt，内容为 icon + 标题 + `ShortcutRecorderView` + 清除按钮 + 状态文案；`enabled: false` 的行置灰并禁用录制。
- 无工具时显示空状态「还没有可设置快捷键的工具」。
- 录制中：控件显示红色描边和「请按下快捷键…」；按 7.6 的安全规则校验；⌫ 或 Esc 清除。
- 冲突：被本 App 其他工具占用时拒绝并提示；被系统/其他 App 占用时显示 ⚠️，保留上一个可用组合。
- 底部说明：「全局生效；可能会短暂激活 KuroCat（无窗口），菜单关闭后焦点返回原 App；⌫ 清除」。
- 工具列表重载后，若设置窗口正停在该页则刷新行。

### 7.8 本地化

- 新增内置文案全部通过 `L(zh, en, ru)`：工具、重新加载工具、打开配置文件夹、无效配置、空文件夹、无法读取、失效、还有 N 项、需要更新 KuroCat、快捷键、请按下快捷键、已被其他工具使用、快捷键被其他应用占用、清除等。
- 用户配置的 `title` 原样显示，不做翻译；v1 不支持 `titleI18n`。

### 7.9 性能与安全

- render tick 只做几何判断和状态位切换，不读磁盘、不建菜单。
- 菜单点击时读一层目录；子菜单展开时才读下一层；单层条目钳制 500。
- 配置目录用 `DispatchSourceFileSystemObject` 监听，300ms 防抖后重载；无轮询。
- 图标 LRU 缓存；不缓存目录内容。
- 不发起网络请求、不执行 shell、不提权；只用 `NSWorkspace` 打开用户配置的路径。
- 文件访问遵循 macOS「文件与文件夹」TCC：加载配置只用 stat 校验，不枚举目录；首次打开桌面 / 文稿 / 下载 / iCloud 等受保护目录时由系统弹授权框。拒绝后菜单显示「无法读取」并提供打开系统设置的入口；Info.plist 补充 `NSDesktopFolderUsageDescription`、`NSDocumentsFolderUsageDescription`、`NSDownloadsFolderUsageDescription`、`NSRemovableVolumesUsageDescription`、`NSNetworkVolumesUsageDescription` 及三语 `InfoPlist.strings`。
- 单文件 64KB 上限；路径必须绝对且存在；深度上限 20。

### 7.10 三端策略

- `tools/*.json` 的 schema、`type` ID、图标名称表按平台中立设计；macOS 把中立图标键映射到 SF Symbol，Windows/Linux 映射到各自内置图标名。
- 本次不修改 `shared/`、`shared/rig.json`、皮肤格式、更新校验。
- 在 `docs/PRODUCT_PROGRESS.md` 增加一条 P2 待办：Tools 模块移植到 Windows / Linux，并注明 macOS 已实现。

## 8. 验收标准

1. 配置两个 `fileMenu` JSON，悬停猫 200ms，rail 出现两个按钮，左右位置随猫所在屏幕自动选择且不出屏。
2. 每个按钮弹出各自根目录的文件列表；文件夹悬停展开子菜单；点击文件用默认 App 打开；⌘ 点击文件或文件夹复制路径；⌥ 点击文件在父目录打开终端，⌥ 点击文件夹在目标目录打开终端。
3. 鼠标移到 rail 再移开，rail 正常消失；配置为空或关闭开关时不出现。
4. 抚摸猫头、拖拽猫、双击缩放、水平翻转、旋转后，rail 位置正确且不影响原有交互。
5. 完全鼠标穿透开启时，不按 ⌥ 不出现 rail、不拦截点击；在猫悬停区域内按住 ⌥ 才出现并可点击。⌥ 打开菜单后松开，菜单保持打开，关闭菜单后 rail 正常隐藏。
6. 任一 OBS 模式（透明 / 绿幕 / 隐藏桌面）下 rail 都不出现；全屏自动隐藏、猫隐藏时也一起隐藏。
7. 首次打开桌面 / 文稿 / 下载等受保护目录会弹系统「文件与文件夹」授权；拒绝后显示「无法读取」并可打开系统设置，不崩溃。启动加载配置时不弹授权框。
8. 坏配置（JSON 语法错误、未知 type、root 不存在、失效别名）不导致崩溃；菜单栏「工具」显示具体原因。
9. 设置 →「快捷键」页能为文件菜单录制 `⌃⌥M`；焦点在任何其他 App 时按下，文件菜单在鼠标位置弹出；KuroCat 不出现 Dock 图标或主窗口，菜单关闭后焦点回到原 App。
10. 清除快捷键后立即失效；被其他 App 占用时显示 ⚠️ 且不保存；重新加载工具后已有绑定保留；`enabled: false` 的工具显示为停用行且组合仍被占用；删除工具后恢复同名 id，绑定恢复。
11. 多屏 + 非 1x 缩放 + 150% 缩放下位置正确。
12. `./build.sh`、`check-rig.sh`、`check-skins.sh`、`check-eye-closure.sh`、`parse_test`、`update_verify_test` 全部通过。
13. 空闲时 CPU 无明显上升；悬停未触发时无磁盘读。
14. 单修饰键组合（如 `⌘C`、`⌥M`）、仅 ⇧、系统保留组合（`⌘⇧Q` 等）无法录制；合法组合至少包含两个修饰键。
15. 猫被隐藏、OBS 任一模式、全屏自动隐藏时 rail 不出现，但按下工具快捷键仍能打开文件菜单。
16. 终端缺失或自定义路径失效时提示「终端不可用」，不崩溃。
17. `.app` 在菜单中作为叶子项直接打开，不展开子菜单；Finder 别名目录能展开子菜单。

## 9. 风险与缓解

| 风险 | 缓解 |
|---|---|
| rail 抢点击或闪烁 | 窄面板、显示才接收鼠标、200/400ms 防抖、完全穿透下要求 ⌥ |
| 从背景 App 弹菜单需要激活，可能抢焦点 | 先记住前台 App，`activate` 后 `popUp`；`menuDidClose` 恢复原 App；LSUIElement 不显示窗口 |
| NSMenu 跟踪期间 render tick 暂停，rail 残留 | `menuDidClose` 后强制重算隐藏计时 |
| 大目录菜单卡顿 | 单层 500 上限、图标惰性加载与 LRU 缓存、子菜单懒加载 |
| 多屏/缩放/旋转位置错误 | 只用窗口 frame + `screen.visibleFrame` 计算，每 tick 钳制 |
| 忘记把新文件加入 build.sh | 实现第一步就改 `SWIFT_SOURCES`，用 `./build.sh` 验证 |
| 全局热键被其他 App 占用 | 注册失败时恢复上一个可用组合，设置页显示 ⚠️；不写入坏绑定 |
| 非 US 键盘布局下组合键显示不对 | 用 keyCode 记录物理键，显示名经当前布局转换；未知键回退 `Key 0x..` |
| 录制时误触已有全局热键 | 录制期间挂起全部热键，结束恢复 |
| 受保护目录触发 TCC 授权，拒绝后菜单不可用 | 加载只 stat；首次展开时才枚举；拒绝时给明确文案与系统设置入口 |
| Finder 别名 / 符号链接形成环 | 子菜单深度上限 20；解析失败按失效项处理 |
| 破坏三端红线 | 不动渲染/物理/rig；PRODUCT_PROGRESS 记录移植待办 |
| 全局热键吞掉其他 App 常用组合 | 要求至少两个修饰键 + 系统保留组合黑名单 + 录制实时校验 |
| 绑定残留 / 默认热键反复出现 | 孤儿绑定保留但不占用组合；`ToolHotkeysSeeded` 标记已播种或已清除 |

## 10. 交付物

- 上述 5 个 Swift 文件 + AppDelegate / OverlayWindow（含第 4 个设置页）/ build.sh 集成。
- `Resources/Info.plist` 与三个 `InfoPlist.strings`：文件与文件夹授权说明。
- `THIRD_PARTY_NOTICES.md`：SuperMenu 的 MIT 版权与许可全文。
- 设置「系统」页新增「终端」选择行（Terminal / iTerm / 自定义 .app）。
- `docs/tools-module.md`：配置 schema、示例、图标键映射表、SuperMenu 目录复用方式、快捷键说明、限制。
- `docs/PRODUCT_PROGRESS.md`：功能记录 + Windows/Linux 移植待办。
- 可选：`tests/tools/config_test.swift` + `scripts/check-tools.sh`，覆盖配置解码、钳制规则与快捷键序列化。
- 版本号只在正式发版时按红线要求更新 6 处；本次功能开发不提前改版本号。

## 11. 留给实现者的决定

- 按钮视觉细节（圆角半径、hover 色）、rail 与猫的间距微调。
- 配置监听的具体实现（DispatchSource 路径、目录替换时的重新监听）。
- 日志格式（`NSLog` 前缀）与错误文案的具体措辞。
- 文件菜单是否额外显示根目录标题行、是否显示「还有 N 项…」的具体阈值。
- 测试脚手架的形态；若时间紧，至少保证配置解码与 `root` 校验有测试。

## 12. 已确认的决定

1. **平台范围**：A——macOS 先行，Windows/Linux 按同一协议补齐后再发版；`PRODUCT_PROGRESS.md` 记录 P2 移植待办。
2. **文件访问授权**：A——接受系统「文件与文件夹」授权，补 Info.plist 描述与三语文案；拒绝时菜单显示「无法读取」并可跳转系统设置；加载阶段只 stat，不枚举。
3. **文件菜单 v1**：打开 + 文件夹子菜单 + ⌘ 复制路径 + ⌥ 终端打开；复用 SuperMenu（MIT）的 `MenuManager`、`HotKeyManager`、`ShortcutRecorderView` 实现并保留版权声明。
4. **上限**：8 个工具按钮、每层 500 项、32 个配置文件。
5. **默认快捷键**：首个文件菜单默认 `⌃⌥M`，可修改 / 清除；用户清除后不再自动恢复。

以上为最终设计；批准后进入实现计划。

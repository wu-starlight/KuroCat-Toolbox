# KuroCat Tools 模块（macOS）

Tools 是 KuroCat 的可扩展小工具模块。鼠标悬停到小猫上约 200ms 后，猫的左侧或右侧出现工具按钮栏；点击按钮打开对应工具。内置类型有两个：

- **快捷文件菜单**（`type: "fileMenu"`）：灵感与部分实现来自 [SuperMenu](https://github.com/wu-starlight/SuperMenu)（MIT，见 `THIRD_PARTY_NOTICES.md`）。
- **截图**（`type: "screenshot"`，仅 macOS 14+）：Snipaste 风格的冻结选区、像素放大镜/取色、9 种可二次编辑标注、复制/保存/多窗口贴图。

Windows / Linux 将按同一配置协议后续移植。

## 配置目录

```
~/Library/Application Support/KuroCat/tools/
```

每个 `.json` 文件是一个工具实例，最多 32 个，单文件最大 64KB。新增、修改或删除文件后约 300ms 自动重载；也可以在菜单栏「🧰 工具 → 重新加载工具」手动刷新。

## 配置格式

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

| 字段 | 必填 | 说明 |
|---|---|---|
| `schemaVersion` | 是 | 目前只能为 `1`；更新格式会提示先升级 KuroCat。 |
| `id` | 否 | 工具唯一标识。显式填写时只能包含字母、数字、`_`、`-`，最长 32 字符；不填则使用文件名（允许中文和空格）。快捷键绑定以 id 为键。 |
| `type` | 是 | 工具类型：`fileMenu`，或 macOS 14+ 的 `screenshot`。 |
| `title` | 否 | 显示名称，1–40 字符，默认等于 id。 |
| `icon` | 否 | 平台中立图标键，见下表；默认 `grid`。 |
| `order` | 否 | rail 中的排序，默认 0。 |
| `enabled` | 否 | 默认 `true`；`false` 时不出现在 rail，也不注册快捷键，但配置保留。 |
| `config` | 否 | 类型专属配置。 |

### `fileMenu` 配置

| 字段 | 默认 | 说明 |
|---|---|---|
| `root` | 必填 | 菜单显示的目录。支持 `~`，必须是存在的绝对路径目录。 |
| `showHidden` | `false` | 是否显示以 `.` 开头的文件。`.DS_Store` 始终隐藏。 |
| `sort` | `foldersFirst` | `foldersFirst` / `foldersLast` / `name`。 |
| `maxItems` | `200` | 单层最多显示条目数，钳制到 20–500；超出显示「还有 N 项…」。 |

示例：直接复用 SuperMenu 的文件目录：

```json
{
  "schemaVersion": 1,
  "type": "fileMenu",
  "title": "SuperMenu",
  "icon": "grid",
  "order": 20,
  "config": {
    "root": "~/Library/Application Support/SuperMenu/Items"
  }
}
```

### `screenshot` 配置（macOS 14+）

| 字段 | 默认 | 说明 |
|---|---|---|
| `saveDirectory` | `~/Desktop` | 保存截图的默认目录。支持 `~`，必须是存在的绝对路径目录，否则回退桌面。设置页可用「选择目录」覆盖。 |
| `imageFormat` | `png` | `png` 或 `jpeg`（保存文件时的默认格式）。非法值回退 `png`。 |
| `includeKuroCat` | `false` | 抓屏时是否包含桌宠本体。无论取值如何，工具按钮栏与采集遮罩始终排除；贴图窗口始终保留（可对贴图再截图）。 |

示例：

```json
{
  "schemaVersion": 1,
  "id": "screenshot",
  "type": "screenshot",
  "title": "截图",
  "icon": "screenshot",
  "order": 1,
  "config": {
    "saveDirectory": "~/Desktop",
    "imageFormat": "png",
    "includeKuroCat": false
  }
}
```

macOS 14+ 首次启动会在 `tools/` 目录旁缺失时自动写入 `screenshot.json`（一次性标记 `KuroCat.DefaultScreenshotSeeded`；手动删除后不会复活）。macOS 11–13 不注册此工具、不播种配置、不注册快捷键；若用户同步来 `type: "screenshot"` 的配置，会被静默忽略且不产生配置错误。

## 图标键

| 键 | macOS SF Symbol |
|---|---|
| `folder` | `folder` |
| `doc` | `doc.text` |
| `star` | `star` |
| `clock` | `clock` |
| `link` | `link` |
| `grid` | `square.grid.2x2` |
| `terminal` | `terminal` |
| `image` | `photo` |
| `music` | `music.note` |
| `code` | `curlybraces` |
| `download` | `arrow.down.circle` |
| `home` | `house` |
| `supermenu` | 内置模板图标 `MenuBarIconTemplate.pdf` |
| `screenshot` | `scissors` |

未知键回退到 `grid`。

## 默认快速访问文件夹

首次启动且还没有任何工具配置时，KuroCat 会自动创建：

- 配置：`~/Library/Application Support/KuroCat/tools/quick-access.json`
- 默认文件夹：`~/Library/Application Support/KuroCat/QuickAccess`

在 Finder 里按住 `⌘ + ⌥` 把需要的文件夹或文件拖进 `QuickAccess`，Finder 会生成别名；文件菜单会把这些别名解析成可展开的子菜单或可点击项。也可以从菜单栏「🧰 工具 → 打开快速访问文件夹」或右键工具按钮「打开配置文件夹」直接打开它。

## 工具按钮

- 左键点击：直接弹出文件列表。
- 右键点击：弹出工具菜单
  - `fileMenu`：「打开配置文件夹」在 Finder 中打开该工具的 `root` 目录。
  - `screenshot`：「开始截图」「打开截图保存目录」，以及存在贴图时的「关闭全部贴图 (N)」。
  - 「设置…」：打开「设置 → 工具」页并自动预选该工具。
  - 「隐藏」：立即隐藏（禁用）这个工具按钮；可在「设置 → 工具 → 启用」重新开启。

## 文件菜单操作

- 点击文件、App、`.webloc`：用默认应用打开。
- 点击文件夹：悬停展开子菜单；子菜单按需加载，深度上限 20。
- `⌘ + 点击`（默认）：复制完整路径（文件和文件夹都可以）。
- `⌥ + 点击`（默认）：在终端打开。文件打开其父目录；文件夹直接打开该目录。
- 修饰键可在「设置 → SuperMenu」里改成其他组合，默认是 ⌘ 和 ⌥。
- Finder 别名与符号链接会解析到目标；失效目标显示为「(失效)」且不可点击。
- 空目录显示「（空文件夹）」；没有权限的目录显示「无法读取」，并提供「打开系统设置…」。

## 工具设置页

「设置 → 工具」顶部可切换到任意已加载的工具实例：

- **启用**：关闭后隐藏该工具按钮并注销其快捷键，等同于右键「隐藏」。
- **fileMenu**：显示隐藏文件 / 排序 / 图标大小 / 终端 / 全局快捷键（默认 `⌃⌥M`）/ 复制路径与终端修饰键，行为与原 SuperMenu 设置页一致。
- **screenshot**：默认保存目录（「选择目录」）、保存格式 PNG / JPEG、截图时包含桌宠、屏幕录制权限状态（未授权时提供「前往系统设置授权…」）、全局快捷键（默认 `⌃⌥A`，可恢复默认）。
- **图标大小**：16 / 32 pt，作用于文件菜单图标与悬停工具按钮。

## 全局快捷键

- 每个工具实例最多一个快捷键；在「设置 → 工具」录制。
- 首个 `fileMenu` 实例在用户从未配置过快捷键时默认绑定 `⌃⌥M`；首个 `screenshot` 实例默认绑定 `⌃⌥A`（一次性标记 `KuroCat.ScreenshotHotkeySeeded`）。清除后不会自动恢复。
- 组合键至少需要两个修饰键（⌘/⌥/⌃/⇧），且至少包含 ⌘/⌥/⌃。`⌘C`、`⌥M` 等单修饰键组合会被拒绝；系统保留组合（`⌘⇧Q`、`⌃⌘Q`、`⌘⌥Esc`、`⌘⇧3/4/5`、`⌃⌘Space`）也会被拒绝。
- 绑定保存在 UserDefaults（`KuroCat.ToolHotkeys`），不会写回工具 JSON；删除配置文件后绑定保留，同名 id 再次出现时恢复。
- 按下快捷键时 KuroCat 会短暂激活（菜单栏应用，不显示 Dock 或主窗口）再在鼠标位置弹出菜单，关闭后把焦点还给原来的 App。
- 快捷键在猫隐藏、OBS 模式、全屏自动隐藏时仍然可用；rail 在这些状态下隐藏。

## 行为与限制

- 悬停约 200ms 出现 rail，移开约 400ms 后消失；最多显示 8 个工具按钮。
- 工具菜单打开期间，小猫窗口会临时降到菜单下方，避免子菜单被猫挡住。
- 开启「完全鼠标穿透」时，需要按住 `⌥` 才会显示 rail。
- 任一 OBS 捕获模式、全屏自动隐藏、隐藏桌宠、拖拽或编辑时，rail 不显示。
- 首次访问桌面 / 文稿 / 下载 / iCloud / 网络卷等目录时，macOS 会请求「文件与文件夹」权限；拒绝后菜单显示「无法读取」，不会崩溃。
- 不发起网络请求、不执行脚本、不申请提权。配置文件只读。
- 目前仅 macOS；Windows / Linux 按同一 JSON 协议后续实现。

## 截图工具（macOS 14+）

- **门控与兼容**：`ScreenCaptureKit` 弱链接，主程序仍以 `macos11.0` Universal 构建；所有截图代码在 `@available(macOS 14.0, *)` 内。macOS 11–13 不显示按钮、不注册快捷键、不播种配置。
- **权限**：仅「屏幕录制」。首次触发时按需引导，可一键跳转「系统设置 → 隐私与安全性 → 屏幕录制」；不申请辅助功能权限，窗口吸附只使用 `CGWindowListCopyWindowInfo`。
- **选区**：全屏冻结，鼠标悬停自动吸附窗口（Z-order）；单击锁定窗口，拖拽自定义选区；8 个控制点微调，方向键 1pt（Shift 10pt）。
- **放大镜/取色**：光标周围 15×15 物理像素 8 倍放大，实时坐标与 HEX/RGB 色值；`Shift` 切换 HEX/RGB，`C` 复制色值并结束截图。
- **标注**：矩形、椭圆、折线、箭头、画笔、荧光笔、马赛克/模糊、文字、橡皮擦；双层工具栏（主栏 470×40、参数栏 430×34）优先位于选区下方，空间不足翻到上方或选区内部。标注可再次选中、平移、缩放、改色/粗细/字号，`Delete` 删除，整次拖拽只占 1 步撤销。
- **快捷键**：`⌘Z` / `⌘⇧Z` 撤销/重做，`⌘C` / `Enter` 复制，`⌘S` 保存，`⌘T` 贴图，`Esc` 取消（文字编辑中先提交）。
- **输出**：复制同时写入 PNG 与 TIFF 到剪贴板；保存使用默认目录与 PNG/JPEG；贴图为置顶浮窗，可拖拽、滚轮缩放 20%–500%、`⌥ + 滚轮` 调透明度 20%–100%，双击或 `Esc` 关闭，右键可复制/另存/重置/调透明度/关闭。最多同时 32 张贴图，超出会提示。

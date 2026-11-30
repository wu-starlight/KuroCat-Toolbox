# KuroCat Tools 模块（macOS）

Tools 是 KuroCat 的可扩展小工具模块。鼠标悬停到小猫上约 200ms 后，猫的左侧或右侧出现工具按钮栏；点击按钮打开对应工具。第一个内置类型是「快捷文件菜单」，灵感与部分实现来自 [SuperMenu](https://github.com/wu-starlight/SuperMenu)（MIT，见 `THIRD_PARTY_NOTICES.md`）。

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
| `type` | 是 | 工具类型，目前支持 `fileMenu`。 |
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

未知键回退到 `grid`。

## 默认快速访问文件夹

首次启动且还没有任何工具配置时，KuroCat 会自动创建：

- 配置：`~/Library/Application Support/KuroCat/tools/quick-access.json`
- 默认文件夹：`~/Library/Application Support/KuroCat/QuickAccess`

在 Finder 里按住 `⌘ + ⌥` 把需要的文件夹或文件拖进 `QuickAccess`，Finder 会生成别名；文件菜单会把这些别名解析成可展开的子菜单或可点击项。也可以从菜单栏「🧰 工具 → 打开快速访问文件夹」或右键工具按钮「打开配置文件夹」直接打开它。

## 工具按钮

- 左键点击：直接弹出文件列表。
- 右键点击：弹出工具菜单
  - 「打开配置文件夹」：在 Finder 中打开该工具配置的 `root` 目录。
  - 「设置…」：打开「设置 → SuperMenu」页。
  - 「隐藏」：立即隐藏（禁用）这个工具按钮；可在「设置 → SuperMenu → 启用」重新开启。

## 文件菜单操作

- 点击文件、App、`.webloc`：用默认应用打开。
- 点击文件夹：悬停展开子菜单；子菜单按需加载，深度上限 20。
- `⌘ + 点击`（默认）：复制完整路径（文件和文件夹都可以）。
- `⌥ + 点击`（默认）：在终端打开。文件打开其父目录；文件夹直接打开该目录。
- 修饰键可在「设置 → SuperMenu」里改成其他组合，默认是 ⌘ 和 ⌥。
- Finder 别名与符号链接会解析到目标；失效目标显示为「(失效)」且不可点击。
- 空目录显示「（空文件夹）」；没有权限的目录显示「无法读取」，并提供「打开系统设置…」。

## SuperMenu 设置页

「设置 → SuperMenu」按工具实例配置：

- **启用**：关闭后隐藏该工具按钮并注销其快捷键，等同于右键「隐藏」。
- **显示隐藏文件 / 排序**：覆盖该工具 JSON 里的 `showHidden`、`sort`。
- **图标大小**：16 / 32 pt，作用于文件菜单图标与悬停工具按钮。
- **终端**：Terminal、iTerm 或自定义 `.app`；默认 `/System/Applications/Utilities/Terminal.app`，失效时提示「终端不可用」。
- **显示菜单（全局快捷键）**：录制、清除、恢复默认 `⌃⌥M`。
- **复制完整路径 / 在终端中打开**：录制鼠标修饰键，默认 ⌘ 和 ⌥。

## 全局快捷键

- 每个工具实例最多一个快捷键；在「设置 → SuperMenu」录制。
- 首个 `fileMenu` 实例在用户从未配置过快捷键时默认绑定 `⌃⌥M`。清除后不会自动恢复。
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

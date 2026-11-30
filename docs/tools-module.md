# KuroCat Tools 模块（macOS）

Tools 是 KuroCat 的可扩展小工具模块。鼠标悬停到小猫上约 200ms 后，猫的左侧或右侧出现工具按钮栏；点击按钮打开对应工具。内置类型包括「快捷文件菜单」（灵感与部分实现来自 [SuperMenu](https://github.com/wu-starlight/SuperMenu)，MIT）、「便签」（改编自 [Noty](https://github.com/aimen08/noty)，MIT；需要 macOS 15+）和「剪贴板」（改编自 [Maccy](https://github.com/p0deje/Maccy)，MIT；需要 macOS 14+），署名见 `THIRD_PARTY_NOTICES.md`。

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
| `type` | 是 | 工具类型：`fileMenu`、`stickyNotes`（仅 macOS 15+）或 `clipboard`（仅 macOS 14+）；旧系统会静默跳过不支持的类型，不报错。 |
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

### `stickyNotes` 配置（macOS 15+）

| 字段 | 默认 | 说明 |
|---|---|---|
| `storageDir` | `~/Library/Application Support/KuroCat/notes` | 便签存储目录。支持 `~`，必须是绝对路径；不存在时自动创建。 |
| `defaultColor` | `lemon` | 新建便签默认色卡：`lemon` / `peach` / `rose` / `lilac` / `sky` / `mint` / `sand` / `slate`（忽略大小写，未知值回退 `lemon`）。 |
| `maxVisibleTabs` | `5` | 叠卡顶部同时展示的便签条数，钳制到 `3...8`。 |

首次启动（包括从旧版本升级）且尚未存在 `stickyNotes` 配置时，KuroCat 会写入一次 `sticky-notes.json`（`order: 10`，紧跟 SuperMenu 下方），并用 `UserDefaults` 键 `KuroCat.DefaultStickyNotesSeeded` 保证只写一次；之后删除或隐藏该工具都不会自动复活。

```json
{
  "schemaVersion": 1,
  "id": "sticky-notes",
  "type": "stickyNotes",
  "title": "便签",
  "icon": "noty",
  "order": 10,
  "enabled": true,
  "config": {
    "storageDir": "~/Library/Application Support/KuroCat/notes",
    "defaultColor": "lemon",
    "maxVisibleTabs": 5
  }
}
```

数据保存在 `<storageDir>/notes.json`（`version: 1`，人类可读）。写入为 250ms 防抖 + 原子写；文件损坏时会自动备份为 `notes.corrupt-<时间戳>.json` 并以空库启动。单条正文软上限 64 KB，最多 200 张便签。内嵌图片保存在 `<storageDir>/images/`（目录只在实际写入时创建，长边超过 2048 px 会等比缩小）；`notes.json` 成功解析后才会清理未被引用的图片，损坏回退时不会执行孤儿清理。

#### 便签交互（方案 A）

- **平时零存在感**：不显示屏边药丸或常驻浮标。点击工具栏便签按钮在按钮旁弹出叠卡面板；按全局快捷键 `⌃⌥N` 在光标旁弹出。再次触发、点击外部或按 `Esc` 收起，并把焦点归还给打开前的 App。
- **叠卡**：顶部彩色瓦片最多显示 `maxVisibleTabs` 张便签，超出折叠为 `+N` 抽屉；悬停瓦片显示预览卡。
- **实时 Markdown**：非光标行隐藏 `#`、`**`、`` ` `` 等语法符，光标移入后显形；支持标题、粗体、斜体、删除线、行内代码、引用、列表与安全链接（`http` / `https` / `mailto`）。
- **待办**：输入 `- [ ] ` / `- [x] ` 自动转为 `☐` / `☑`；点击复选框切换，完成后淡化并加删除线；`Return` 自动续行，空条目退出列表。
- **单卡临时钉住**：点 `📌` 时叠卡收起，该便签原地撕成独立 `.floating` 浮窗，可拖动、可缩放（最小 280 × 220），最多 8 张。**仅本次运行有效**：重启 KuroCat 后钉住状态全部清零（`notes.json` 只记忆上次位置/尺寸，不记忆是否钉住）。
- **环境联动**：进入 OBS 捕获、全屏自动隐藏、屏幕休眠或停用工具时收起叠卡并隐藏钉住浮窗；恢复后本次运行仍钉住的便签重新显示。全屏/OBS 下 `⌃⌥N` 仍可唤出叠卡。
- **删除可撤销**：`⌘⌫`、卡片底栏垃圾桶或瓦片右键删除后，屏幕底部弹出 10 秒「便签已删除 · 撤销」提示条；撤销会恢复原便签（位置、颜色、标题、图片引用），并清理删除最后一张卡时生成的空白占位卡。
- **归档与全部便签**：卡片底栏「全部便签与归档…」或 `⌥⌘A` 打开管理窗口，左侧「全部便签 / 已归档」分段切换与全文搜索，右侧完整编辑；归档便签移出叠卡但不删除，可在归档页恢复或永久删除。
- **极速速记（`⇧⌘Space`）**：全局快捷键、右键便签按钮或菜单栏「🧰 工具 → 极速速记…」唤出 460×150 非激活浮框；`⌘1` 新建、`⌘2–9` 追加到对应活跃便签，`↩` 保存、`⇧↩` 换行、`Esc` 取消；中文输入法组合期间不会误提交。
- **内嵌图片**：粘贴截图、从 Finder 拖入或右键「插入图片…」写入 `<storageDir>/images/`，正文只保存 `![image](noty-img://UUID)`（可带宽度）token；点击选中后拖角点等比缩放，右键可复制、在预览中打开或删除。孤儿图片只在 `notes.json` 正常解析后清理，损坏回退时绝不删除。
- **字体 / 字号 / Markdown**：「设置 → 工具 → 便签」可选 9 种精选字体、`10–24 pt` 字号并开关 Markdown；修改即时作用于已打开的叠卡。编辑区也可用 `⌃=` / `⌃-` 调整字号。
- **拖动排序与瓦片菜单**：上下拖动顶部瓦片可重排，松手即保存；瓦片右键提供钉住/归档/8 色/删除。

## 便签快捷键

- 编辑区独占（仅文本区为第一响应者时）：`⌘B` 粗体、`⌘I` 斜体、`⌘E` 行内代码、`⌘L` 链接、`⌘T` 切换待办、`⌘⌫` 删除便签（可撤销）。
- 卡片级：`⌘F` 查找、`⌘.` 循环换色、`⌘P` 钉住/取消、`⌘N` 新建、`⇧⌘A` 归档、`⌥⌘A` 全部便签、`⌘W` 关闭。
- 字号：`⌃=` / `⌃+` 放大、`⌃-` 缩小。
- 标准编辑 `⌘C` / `⌘V` / `⌘X` / `⌘Z` / `⇧⌘Z` / `⌘A` 通过 `.accessory` 应用的最小 Edit 主菜单派发，全应用可用。

### `clipboard` 配置（macOS 14+）

| 字段 | 默认 | 说明 |
|---|---|---|
| `storageDir` | `~/Library/Application Support/KuroCat/clipboard` | 历史与图片分片存储目录。支持 `~`，必须是绝对路径；不存在时自动创建。 |
| `maxItems` | `200` | 非置顶历史条数上限，钳制到 `20...500`；置顶条目不计入淘汰配额。调低上限不会立即删除，下一次新复制入库时才淘汰并回收无引用图片。 |
| `pasteByDefault` | `false` | 选中后是否模拟 `⌘V` 自动粘贴（需辅助功能权限）。默认仅写回剪贴板，不申请任何新权限。 |
| `searchMode` | `mixed` | `exact` / `fuzzy` / `regexp` / `mixed`，未知值回退 `mixed`。 |
| `sortBy` | `lastCopiedAt` | `lastCopiedAt` / `firstCopiedAt` / `numberOfCopies`，未知值回退 `lastCopiedAt`。 |
| `pinTo` | `top` | 置顶区位置：`top` / `bottom`，未知值回退 `top`。 |
| `ignoredApps` | `[]` | 忽略捕获的来源 App Bundle ID（区分大小写），例如 `["com.1password.1password"]`。 |
| `ignoreRegexps` | `[]` | 忽略捕获的文本正则；无效正则安全跳过。 |

首次在 macOS 14+ 启动（包括从旧版本升级）且尚未存在 `clipboard` 配置时，KuroCat 会写入一次 `clipboard.json`（`order: 20`，排在文件菜单与便签之后），并用 `UserDefaults` 键 `KuroCat.DefaultClipboardSeeded` 保证只写一次；之后删除或隐藏都不会自动复活。

```json
{
  "schemaVersion": 1,
  "id": "clipboard",
  "type": "clipboard",
  "title": "剪贴板",
  "icon": "maccy",
  "order": 20,
  "enabled": true,
  "config": {
    "storageDir": "~/Library/Application Support/KuroCat/clipboard",
    "maxItems": 200,
    "pasteByDefault": false,
    "searchMode": "mixed",
    "sortBy": "lastCopiedAt",
    "pinTo": "top",
    "ignoredApps": [],
    "ignoreRegexps": []
  }
}
```

数据保存在 `<storageDir>/history.json`（`version: 1`，人类可读，`pinOrder` 按条目 `id` 记录置顶顺序）与 `<storageDir>/blobs/<sha256>.<ext>`。短文本（≤ 64 KB）直接内联，图片 / 富文本按 SHA-256 分片去重；单条持久化上限 20 MB。写入为 250ms 防抖 + 原子写；损坏时自动备份为 `history.corrupt-<时间戳>.json` 并以空库启动。删除、淘汰或清空历史时自动回收无引用的 `blobs/*`。

#### 剪贴板行为

- **捕获范围**：纯文本、RTF / HTML、PNG / TIFF / JPEG / HEIC 图片、Finder 多文件列表。Retina 截屏会丢弃冗余的未压缩 `public.tiff`；仅有的大 TIFF（> 2 MB）会转成 PNG；超过 20 MB 的纯图片条目跳过入库。
- **隐私过滤**：带 `ConcealedType`（密码管理器）、`TransientType`、`AutoGeneratedType`、WebKit 页面归档、`dyn.*` 和 Microsoft OLE 临时类型的剪贴板一律忽略；支持 `ignoredApps` 与 `ignoreRegexps`；空白纯文本不入库。
- **去重**：同一内容再次复制时只更新末次复制时间与次数并移到顶部，不新增条目；KuroCat 自己写回剪贴板时带 `cc.kurocat.clipboard.self` 标记，不会自循环。
- **唤出**：点击 rail 按钮在按钮旁弹出；按全局快捷键 `⌃⌥V` 在光标旁弹出。再次触发、点击外部或失焦自动收起；`Esc` 先清空搜索词，再按一次才关闭；中文/日文输入法组合期间 `Esc` / `↩` 交给输入法。
- **浮窗**：非激活面板（`.nonactivatingPanel` + `orderFrontRegardless()` + `makeKey()`，绝不 `NSApp.activate()`），毛玻璃 `NSVisualEffectView(.popover)`，小猫窗口通过 `ToolOverlayCoordinator` 临时降层，不遮挡。
- **键盘流**：`↑`/`↓`、`⌃N`/`⌃P`/`⌃J`/`⌃K`、`PageUp`/`PageDown` 移动；`↩` 选中；`⌥P` 置顶/取消；`⌥⌫` 删除单条；`⌥⌘⌫` 清空未置顶；`⌥⇧⌘⌫` 清空全部；`⌥⌘P` 暂停/恢复记录；`⌘,` 打开设置；`⌘1`–`⌘9` 快速选中，`⌘B` 等置顶字母键快速选中置顶条目。
- **选中动作**：`pasteByDefault=false` 时，点击 / `↩` / `⌘1-9` 只复制并收起；`⌥` 复制并尝试粘贴；`⌥⇧` 去格式复制并尝试粘贴。`pasteByDefault=true` 时，点击 / `↩` 自动粘贴；`⌥` 只复制；`⌘⇧` 去格式粘贴。未授予辅助功能权限时安全退回仅复制并弹猫头 Toast，不弹阻塞对话框。
- **暂停记录**：本次运行态（不写入 `UserDefaults`，重启自动恢复），暂停期间浮窗顶部显示黄色提示条；菜单栏「🧰 工具」也可切换。
- **环境联动**：OBS 捕获、全屏自动隐藏、屏幕休眠或停用工具时自动收起浮窗，但不会中断后台记录（除非用户主动暂停或停用工具）。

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
| `noty` | 内置模板图标 `NotyIconTemplate.pdf`（找不到时回退 SF Symbol `note.text`） |
| `note` | `note.text` |
| `maccy` | 内置模板图标 `MaccyIconTemplate.pdf`（找不到时回退 SF Symbol `doc.on.clipboard`） |
| `clipboard` | `doc.on.clipboard` |

未知键回退到 `grid`。

## 默认快速访问文件夹

首次启动且还没有任何工具配置时，KuroCat 会自动创建：

- 配置：`~/Library/Application Support/KuroCat/tools/quick-access.json`
- 默认文件夹：`~/Library/Application Support/KuroCat/QuickAccess`

在 Finder 里按住 `⌘ + ⌥` 把需要的文件夹或文件拖进 `QuickAccess`，Finder 会生成别名；文件菜单会把这些别名解析成可展开的子菜单或可点击项。也可以从菜单栏「🧰 工具 → 打开快速访问文件夹」或右键工具按钮「打开配置文件夹」直接打开它。

## 工具按钮

- 左键点击：打开该工具（文件菜单直接弹出列表；便签在按钮旁弹出叠卡；剪贴板在按钮旁弹出浮窗）。
- 右键点击：弹出工具菜单
  - 「极速速记…」（便签）：在光标所在屏幕弹出速记浮框。
  - 「全部便签与归档…」（便签）：打开便签管理窗口。
  - 「打开配置文件夹 / 打开便签文件夹 / 打开剪贴板文件夹」：在 Finder 中打开该工具的数据目录（文件菜单为 `root`，便签为 `storageDir`，剪贴板为 `storageDir`）。
  - 「设置…」：打开「设置 → 工具」页，并自动选中被点击的工具。
  - 「隐藏」：立即隐藏（禁用）这个工具按钮；可在「设置 → 工具 → 启用」重新开启。隐藏便签时会同时收起叠卡并取消全部钉住；隐藏剪贴板时会收起浮窗并停止该实例的监听。

## 文件菜单操作

- 点击文件、App、`.webloc`：用默认应用打开。
- 点击文件夹：悬停展开子菜单；子菜单按需加载，深度上限 20。
- `⌘ + 点击`（默认）：复制完整路径（文件和文件夹都可以）。
- `⌥ + 点击`（默认）：在终端打开。文件打开其父目录；文件夹直接打开该目录。
- 修饰键可在「设置 → SuperMenu」里改成其他组合，默认是 ⌘ 和 ⌥。
- Finder 别名与符号链接会解析到目标；失效目标显示为「(失效)」且不可点击。
- 空目录显示「（空文件夹）」；没有权限的目录显示「无法读取」，并提供「打开系统设置…」。

## 设置 → 工具

第 4 页标题为「工具 / Tools / Инструменты」，顶部下拉框列出全部已加载工具（`fileMenu` + macOS 15+ 的 `stickyNotes` + macOS 14+ 的 `clipboard`），右键工具按钮的「设置…」会直接选中对应工具。

选中文件菜单时：

- **启用**：关闭后隐藏该工具按钮并注销其快捷键，等同于右键「隐藏」。
- **显示隐藏文件 / 排序**：覆盖该工具 JSON 里的 `showHidden`、`sort`。
- **图标大小**：16 / 32 pt，作用于文件菜单图标与悬停工具按钮。
- **终端**：Terminal、iTerm 或自定义 `.app`；默认 `/System/Applications/Utilities/Terminal.app`，失效时提示「终端不可用」。
- **显示菜单（全局快捷键）**：录制、清除、恢复默认 `⌃⌥M`。
- **复制完整路径 / 在终端中打开**：录制鼠标修饰键，默认 ⌘ 和 ⌥。

选中便签时：

- **启用**：关闭后隐藏按钮并收起叠卡、取消全部钉住。
- **默认便签颜色**：8 种 Noty 纸感色卡，覆盖该工具 JSON 里的 `defaultColor`。
- **字体 / 字号 / Markdown 排版**：9 种精选字体（按本机已安装过滤）、`10–24 pt`（步进 `1.5`）与 Markdown 开关；直接写入共享显示偏好，不重载工具注册表，已打开的叠卡不会被关闭。
- **打开文件夹 / 全部便签与归档… / 取消全部钉住**。
- **显示便签（全局快捷键）**：`150 pt` 录制框，默认 `⌃⌥N`。
- **极速速记（全局快捷键）**：`150 pt` 录制框，默认 `⇧⌘Space`。
- 两个「恢复默认」都会跨所有工具的普通快捷键与 `#quickCapture` 快捷键检查冲突。

选中剪贴板时：

- **启用**：关闭后隐藏按钮、收起浮窗并停止该实例的监听。
- **选中后自动粘贴**：默认关闭；开启时才检查并引导「辅助功能」权限，下方会显示授权状态与「打开系统设置…」按钮。未授权时运行时退回仅复制 + 猫头 Toast。
- **历史上限**：50 / 100 / 200 / 500，覆盖该工具 JSON 里的 `maxItems`；调低不会立即删除旧记录。
- **搜索模式**：混合 / 模糊 / 精确 / 正则，覆盖 `searchMode`。
- **剪贴板数据**：打开文件夹、清空未置顶。
- **显示剪贴板（全局快捷键）**：录制、清除、恢复默认 `⌃⌥V`。

## 全局快捷键

- 每个工具实例最多一个快捷键；在「设置 → 工具」录制。便签额外拥有一个独立的「极速速记」快捷键（命名空间 id 为 `<toolID>#quickCapture`）。
- 首个 `fileMenu` 实例在用户从未配置过快捷键时默认绑定 `⌃⌥M`；首个 `stickyNotes` 实例默认绑定 `⌃⌥N`，其极速速记默认绑定 `⇧⌘Space`；首个 `clipboard` 实例默认绑定 `⌃⌥V`（已被其他工具占用时留空）。清除后不会自动恢复。
- 触发极速速记时先匹配字面 `tool.id`，只有不存在同名工具时才解析 `#quickCapture` 后缀，避免文件名派生的 id 冲突。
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
- 文件菜单目前仅 macOS；便签仅 macOS 15+，剪贴板仅 macOS 14+（主程序仍支持 macOS 11+，旧系统静默跳过对应类型配置，不报错）。Windows / Linux 按同一 JSON 协议与 `notes.json` / `history.json + blobs/` 格式后续实现。
- 剪贴板后台监听为 0.5s 轮询 `NSPasteboard.changeCount`，无剪贴板变化时立即返回；窗口关闭、暂停或停用工具时停止计时器并刷盘。
- 剪贴板的「暂停记录」仅本次运行有效，重启 KuroCat 自动恢复记录。

## 截图工具（`type: "screenshot"`，macOS 14+）

- **门控**：`ScreenCaptureKit` 弱链接，主程序仍为 macOS 11 Universal；全部截图代码在 `@available(macOS 14.0, *)` 内。macOS 11–13 不显示按钮、不注册快捷键、不播种配置，`type: "screenshot"` 配置会被静默忽略。
- **配置**：

| 字段 | 默认 | 说明 |
|---|---|---|
| `saveDirectory` | `~/Desktop` | 保存目录。支持 `~`，必须是存在的绝对路径，否则回退桌面。 |
| `imageFormat` | `png` | `png` 或 `jpeg`；非法值回退 `png`。 |
| `includeKuroCat` | `false` | 是否把桌宠本体截进画面；工具栏与采集遮罩始终排除，贴图窗口始终保留。 |

- **图标/快捷键**：图标键 `screenshot` 使用内置模板 `Resources/crop_image_icon.pdf`（缺失时回退 SF Symbol `scissors`）；首个截图工具默认 `⌃⌥A`（一次性标记 `KuroCat.ScreenshotHotkeySeeded`，清除后不复活）。
- **权限**：仅「屏幕录制」。首次触发按需引导，可跳转「系统设置 → 隐私与安全性 → 屏幕录制」；不申请辅助功能权限。
- **选区**：冻结全屏，悬停吸附 `layer == 0` 的普通窗口（Z-order）；单击锁窗口、拖拽框选、8 控制点微调（对应拉伸光标）、方向键 1pt / Shift 10pt；拉伸时工具栏隐藏，松开恢复。
- **放大镜/取色**：15×15 物理像素 8 倍放大，实时坐标与 HEX/RGB；按一下 `Shift` 切换 HEX/RGB（再按切回），`C` 复制色值并结束截图。
- **标注**：矩形、椭圆、折线、箭头、画笔、荧光笔、马赛克/模糊、文字、橡皮擦；双层工具栏优先位于选区下方，空间不足翻到上方或选区内部。标注可再次选中、平移、缩放、改色/粗细/字号，`Delete` 删除；整次拖拽只占 1 步撤销；橡皮擦拖拽实时擦除，单击删除对象。
- **工具栏**：按内容自适应宽度；关闭、另存为、贴图、确认；按钮有 normal/hover/pressed/active 状态；遮罩内自绘 tooltip（系统 tooltip 会被 screenSaver 级遮罩遮挡）。
- **快捷键**：`⌘Z` / `⌘⇧Z` 撤销/重做，`⌘C` / `Enter` 复制，`⌘S` 保存，`⌘T` 贴图，`Esc` 取消。
- **输出**：复制写入 PNG + TIFF；保存按默认目录/格式；贴图为置顶浮窗，支持拖拽、滚轮 20%–500%、`⌥ + 滚轮` 透明度 20%–100%、双击或 `Esc` 关闭、右键复制/另存/重置/透明度/关闭；最多 32 张，超出提示。

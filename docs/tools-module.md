# KuroCat Tools 模块（macOS）

Tools 是 KuroCat 的可扩展小工具模块。鼠标悬停到小猫上约 200ms 后，猫的左侧或右侧出现工具按钮栏；点击按钮打开对应工具。内置类型包括「快捷文件菜单」（灵感与部分实现来自 [SuperMenu](https://github.com/wu-starlight/SuperMenu)，MIT）、「便签」（改编自 [Noty](https://github.com/aimen08/noty)，MIT；需要 macOS 15+）、「剪贴板」（改编自 [Maccy](https://github.com/p0deje/Maccy)，MIT；需要 macOS 14+）、「截图」（原创，需要 macOS 14+）和「图片处理」（原创，Rust 引擎；仅 Apple Silicon / `arm64`），署名见 `THIRD_PARTY_NOTICES.md`。

Windows / Linux 将按同一配置协议后续移植；图片处理的 `shared/image-core` Rust 引擎与 C ABI 已按跨平台设计，Windows / Linux 原生窗口壳待补齐。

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
| `type` | 是 | 工具类型：`fileMenu`、`stickyNotes`（仅 macOS 15+）、`clipboard`（仅 macOS 14+）、`screenshot`（仅 macOS 14+）或 `imageProcessor`（仅 Apple Silicon / `arm64`）；旧系统与 Intel Mac 会静默跳过不支持的类型，不报错。 |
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
| `maxVisibleTabs` | `5` | 窄条列表同时展示的便签条数，钳制到 `3...8`；超出的条数折叠为 `+N`。 |

启动时若 `tools/` 下不存在任何 `stickyNotes` 类型配置，KuroCat 会写入默认 `sticky-notes.json`（`order: 10`，紧跟 SuperMenu 下方）。判断依据只有配置是否存在，没有一次性标记——手动删除或文件丢失会在下次启动自动重建；「隐藏/停用」只写 `KuroCat.ToolHidden` 标记而不删文件，因此隐藏状态不受影响。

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
    "maxVisibleTabs": 5
  }
}
```

数据保存在 `<storageDir>/notes.json`（`version: 1`，人类可读）。写入为 250ms 防抖 + 原子写；文件损坏时会自动备份为 `notes.corrupt-<时间戳>.json` 并以空库启动。单条正文软上限 64 KB，最多 200 张便签。内嵌图片保存在 `<storageDir>/images/`（目录只在实际写入时创建，长边超过 2048 px 会等比缩小）；`notes.json` 成功解析后才会清理未被引用的图片，损坏回退时不会执行孤儿清理。

#### 便签交互（方案 A）

- **平时零存在感**：不显示屏边药丸或常驻浮标。点击工具栏便签按钮在按钮旁弹出 `212 pt` 窄条便签列表；按全局快捷键 `⌃⇧X` 在光标旁弹出。再次触发、点击外部或按 `Esc` 收起，并把焦点归还给打开前的 App。空便签库首次打开会自动新建一张空白便签并直接展开；仅剩一张未编辑空白便签时重新打开也会直接展开。
- **手风琴窄条列表（方案 A）**：初始只显示 `212 pt` 宽的便签名称列表，从上到下按 `45 ms` 级联丝滑入场（开启「减弱动态效果」时立即显示）。悬停某一条时，在其右侧弹出独立、可穿透点击的预览卡；靠近屏幕右边缘时自动翻到左侧，纵向贴边钳制。点击某一条原位平滑展开为 `360 × 300 pt` 便签卡，下方条目平滑下移、上方条目保持不动；未选中的条目始终保持 `212 pt` 窄宽左对齐。展开卡顶栏的 `chevron.up` 按钮可收起回列表。
- **底部快捷条**：`212 pt` 紧凑底栏提供 `+ 新建`、`+N`（溢出搜索抽屉）与 `全部`（全部便签与归档窗口）；`+N` 中选中排序靠后的便签也会保留在可见切片内并原位展开。
- **展开 / 收起节奏**：展开前先同步扩大面板窗口，再播放 SwiftUI 弹簧动画，避免卡片被裁切；收起先播放动画，`0.34 s` 后再缩回窄条；若期间快速点开另一条，会取消待执行的缩框，绝不把已展开的 `360 pt` 卡片裁回 `212 pt`。
- **反向退场**：再次触发、点击外部或按 `Esc` 关闭时，列表由底部向顶部反向级联淡出；若当前有展开卡，先把卡片缩回收起态，再播放退场。退场期间列表不再响应点击；开启「减弱动态效果」时立即关闭。钉住、打开全部便签、极速速记以及 OBS / 全屏隐藏等需要立刻切换界面的路径仍即时关闭。
- **实时 Markdown**：非光标行隐藏 `#`、`**`、`` ` `` 等语法符，光标移入后显形；支持标题、粗体、斜体、删除线、行内代码、引用、列表与安全链接（`http` / `https` / `mailto`）。
- **待办**：输入 `- [ ] ` / `- [x] ` 自动转为 `☐` / `☑`；点击复选框切换，完成后淡化并加删除线；`Return` 自动续行，空条目退出列表。
- **单卡临时钉住**：点 `📌` 时叠卡收起，该便签原地撕成独立 `.floating` 浮窗，可拖动、可缩放（最小 280 × 220），最多 8 张。**仅本次运行有效**：重启 KuroCat 后钉住状态全部清零（`notes.json` 只记忆上次位置/尺寸，不记忆是否钉住）。
- **环境联动**：进入 OBS 捕获、全屏自动隐藏、屏幕休眠或停用工具时收起叠卡并隐藏钉住浮窗；恢复后本次运行仍钉住的便签重新显示。全屏/OBS 下 `⌃⇧X` 仍可唤出叠卡。
- **删除可撤销**：`⌘⌫`、卡片底栏垃圾桶或窄条右键删除后，屏幕底部弹出 10 秒「便签已删除 · 撤销」提示条；撤销会恢复原便签（位置、颜色、标题、图片引用），并清理删除最后一张卡时生成的空白占位卡。删除已展开的便签后，若仍有其他便签则收起回纯列表并隐藏预览浮层；删除最后一张时会展开自动新建的空白占位便签。
- **归档与全部便签**：卡片底栏「全部便签与归档…」或 `⌥⌘A` 打开管理窗口，左侧「全部便签 / 已归档」分段切换与全文搜索，右侧完整编辑；归档便签移出列表但不删除，可在归档页恢复或永久删除。归档已展开的便签且仍有其他便签时同样收起回纯列表。
- **极速速记（`⇧⌘Space`）**：全局快捷键、右键便签按钮或菜单栏「🧰 工具 → 极速速记…」唤出 460×150 非激活浮框；`⌘1` 新建、`⌘2–9` 追加到对应活跃便签，`↩` 保存、`⇧↩` 换行、`Esc` 取消；中文输入法组合期间不会误提交。
- **内嵌图片**：粘贴截图、从 Finder 拖入或右键「插入图片…」写入 `<storageDir>/images/`，正文只保存 `![image](noty-img://UUID)`（可带宽度）token；点击选中后拖角点等比缩放，右键可复制、在预览中打开或删除。孤儿图片只在 `notes.json` 正常解析后清理，损坏回退时绝不删除。
- **字体 / 字号 / Markdown**：「设置 → 工具 → 便签」可选 9 种精选字体、`10–24 pt` 字号并开关 Markdown；修改即时作用于已打开的叠卡。编辑区也可用 `⌃=` / `⌃-` 调整字号。
- **拖动排序与窄条菜单**：上下拖动窄条可重排，松手即保存；窄条右键提供钉住/归档/8 色/删除。列表收起（无展开卡片）时 `⌘N` 可直接新建并展开一条便签。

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

首次在 macOS 14+ 启动（包括从旧版本升级）且 `tools/` 下不存在任何 `clipboard` 类型配置时，KuroCat 会写入默认 `clipboard.json`（`order: 20`，排在文件菜单与便签之后）。判断只看配置是否存在、没有一次性标记：手动删除或文件丢失会在下次启动重建；「隐藏/停用」只写 `KuroCat.ToolHidden` 标记、不删文件，隐藏状态不受影响。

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
- **隐私过滤**：整条剪贴板只有在没有任何支持类型、或带有 `ConcealedType`（密码管理器）/ `TransientType` / `AutoGeneratedType` 时才忽略；`dyn.*`、WebKit 页面归档和 Microsoft OLE 临时类型只作为单个 flavor 在捕获与清洗时剔除，同一剪贴板里的 `.string` / `.html` / `.rtf` / 图片仍会入库。支持 `ignoredApps` 与 `ignoreRegexps`；空白纯文本不入库。
- **通用剪贴板**：识别 `com.apple.is-remote-clipboard`；Handoff 图片以 `jpeg` 文件 URL 形式携带时，`hasImage` / `imageData` / 缩略图 / 预览 / OCR 都能读取该文件；通用剪贴板文本存在时不把文件 URL 当作路径预览。文件被系统清理后预览失效（与 Maccy 一致）。
- **去重**：同一内容再次复制时只更新末次复制时间与次数并移到顶部，不新增条目；KuroCat 自己写回剪贴板时带 `cc.kurocat.clipboard.self` 标记，不会自循环。
- **唤出**：点击 rail 按钮在按钮旁弹出；按全局快捷键 `⌃⇧V` 在光标旁弹出。再次触发、点击外部或失焦自动收起；`Esc` 先清空搜索词，再按一次才关闭；中文/日文输入法组合期间 `Esc` / `↩` 交给输入法。
- **浮窗**：非激活面板（`.nonactivatingPanel` + `orderFrontRegardless()` + `makeKey()`，绝不 `NSApp.activate()`），毛玻璃 `NSVisualEffectView(.popover)`，小猫窗口通过 `ToolOverlayCoordinator` 临时降层，不遮挡。列表行支持鼠标悬停选中（静止光标不会在 `↑↓` 滚动后抢回选中）；存在选中项时约 1 秒后自动展开右侧/左侧预览，手动关闭后在本次打开周期内不再自动弹回。
- **键盘流**：`↑`/`↓`、`⌃N`/`⌃P`/`⌃J`/`⌃K`、`PageUp`/`PageDown` 移动；`↩` 选中；`⌥P` 置顶/取消；`⌥⌫` 删除单条；`⌥⌘⌫` 清空未置顶；`⌥⇧⌘⌫` 清空全部；`⌥⌘P` 暂停/恢复记录；`⌘,` 打开设置；`⌃Space` / `⌥Space` 切换预览；`⌃H` / `⌃W` 删除搜索词最后一个字符 / 词；`⌘1`–`⌘9`、`⌥1`–`⌥9`、`⌥⇧1`–`⌥⇧9`、`⌘⇧1`–`⌘⇧9`（自动粘贴模式）快速选中，`⌘B`、`⌘[`、`⌥;` 等置顶字母/符号键快速选中置顶条目。置顶项命中时优先于系统编辑快捷键；未命中任何条目时事件放行给搜索框。
- **选中动作**：`pasteByDefault=false` 时，点击 / `↩` / `⌘1-9` 只复制并收起；`⌥` 复制并尝试粘贴；`⌥⇧` 去格式复制并尝试粘贴。`pasteByDefault=true` 时，点击 / `↩` 自动粘贴；`⌥` 只复制；`⌘⇧` 去格式粘贴。未授予辅助功能权限时安全退回仅复制并弹猫头 Toast，不弹阻塞对话框。
- **徽章与预览**：行右侧徽章显示完整修饰符号（`⌘1`，按住 `⌥` 变 `⌥1`，按住 `⌥⇧` 变 `⌥⇧1`），置顶项带 `pin.fill` 标识；长文本（≥ 1000 UTF-8 字节）预览使用只读 `NSTextView`；来源应用显示本地化名称与 11×11 图标。
- **搜索与尺寸**：搜索输入 150ms 防抖，清空立即刷新；搜索激活时浮窗高度平滑收缩并保持顶部锚定，清空后恢复；整个浮窗可拖拽缩放，主内容最小 `280×220`，展开预览时最小宽度加上预览宽，缩放结果持久化且不会把预览宽度重复累加。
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
| `image` | 内置模板图标 `ImageProcessorIconTemplate.pdf`（找不到时回退 SF Symbol `photo`） |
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

- 左键点击：打开该工具（文件菜单直接弹出列表；便签在按钮旁弹出窄条手风琴列表；剪贴板在按钮旁弹出浮窗）。
- 右键点击：弹出工具菜单
  - 「极速速记…」（便签）：在光标所在屏幕弹出速记浮框。
  - 「全部便签与归档…」（便签）：打开便签管理窗口。
  - 「打开配置文件夹 / 打开便签文件夹 / 打开剪贴板文件夹」：在 Finder 中打开该工具的数据目录（文件菜单为 `root`，便签为 `storageDir`，剪贴板为 `storageDir`）。
  - 「设置…」：打开「设置 → 工具」页，并自动选中被点击的工具。
  - 「隐藏」：立即隐藏（禁用）这个工具按钮；可在「设置 → 工具 → 启用」重新开启。隐藏便签时会同时收起窄条列表并取消全部钉住；隐藏剪贴板时会收起浮窗并停止该实例的监听。

## 文件菜单操作

- 点击文件、App、`.webloc`：用默认应用打开。
- 点击文件夹：悬停展开子菜单；子菜单按需加载，深度上限 20。
- `⌘ + 点击`（默认）：复制完整路径（文件和文件夹都可以）。
- `⌥ + 点击`（默认）：在终端打开。文件打开其父目录；文件夹直接打开该目录。
- 修饰键可在「设置 → SuperMenu」里改成其他组合，默认是 ⌘ 和 ⌥。
- Finder 别名与符号链接会解析到目标；失效目标显示为「(失效)」且不可点击。
- 空目录显示「（空文件夹）」；没有权限的目录显示「无法读取」，并提供「打开系统设置…」。

## 设置 → 工具

第 4 页标题为「工具 / Tools / Инструменты」，顶部下拉框列出全部已加载工具（`fileMenu` + macOS 15+ 的 `stickyNotes` + macOS 14+ 的 `clipboard` / `screenshot` + Apple Silicon 的 `imageProcessor`），右键工具按钮的「设置…」会直接选中对应工具。

选中文件菜单时：

- **启用**：关闭后隐藏该工具按钮并注销其快捷键，等同于右键「隐藏」。
- **显示隐藏文件 / 排序**：覆盖该工具 JSON 里的 `showHidden`、`sort`。
- **图标大小**：16 / 32 pt，作用于文件菜单图标与悬停工具按钮。
- **终端**：Terminal、iTerm 或自定义 `.app`；默认 `/System/Applications/Utilities/Terminal.app`，失效时提示「终端不可用」。
- **显示菜单（全局快捷键）**：录制、清除、恢复默认 `⌃⇧Z`。
- **复制完整路径 / 在终端中打开**：录制鼠标修饰键，默认 ⌘ 和 ⌥。

选中便签时：

- **启用**：关闭后隐藏按钮并收起叠卡、取消全部钉住。
- **新建便签颜色**：按列表上一条自动轮换 8 色，空列表从柠檬色开始。
- **字体 / 字号 / Markdown 排版**：9 种精选字体（按本机已安装过滤）、`10–24 pt`（步进 `1.5`）与 Markdown 开关；直接写入共享显示偏好，不重载工具注册表，已打开的叠卡不会被关闭。
- **打开文件夹 / 全部便签与归档… / 取消全部钉住**。
- **显示便签（全局快捷键）**：`150 pt` 录制框，默认 `⌃⇧X`。
- **极速速记（全局快捷键）**：`150 pt` 录制框，默认 `⇧⌘Space`。
- 两个「恢复默认」都会跨所有工具的普通快捷键与 `#quickCapture` 快捷键检查冲突。

选中剪贴板时：

- **启用**：关闭后隐藏按钮、收起浮窗并停止该实例的监听。
- **选中后自动粘贴**：默认关闭；开启时才检查并引导「辅助功能」权限，下方会显示授权状态与「打开系统设置…」按钮。未授权时运行时退回仅复制 + 猫头 Toast。
- **历史上限**：50 / 100 / 200 / 500，覆盖该工具 JSON 里的 `maxItems`；调低不会立即删除旧记录。
- **搜索模式**：混合 / 模糊 / 精确 / 正则，覆盖 `searchMode`。
- **排序方式**：最近复制 / 首次复制 / 复制次数，覆盖 `sortBy`。
- **置顶位置**：列表顶部 / 列表底部，覆盖 `pinTo`。
- **清空时不再提示**：开启后清空历史直接执行；也可在清空确认条勾选「不再提示」，在此重新关闭。
- **剪贴板数据**：打开文件夹、清空未置顶。
- **显示剪贴板（全局快捷键）**：录制、清除、恢复默认 `⌃⇧V`。

选中图片处理时（仅 Apple Silicon）：

- **启用**：关闭后隐藏按钮并注销其快捷键，已打开的窗口随工具停用关闭。
- **默认输出格式**：JPEG / PNG / HEIC / TIFF / BMP / GIF / AVIF（只列出当前系统 `ImageIO` 真正可编码的格式，AVIF 通常在 macOS 13+ 出现）。
- **默认质量**：`1–100` 滑块，覆盖 JSON 的 `defaultQuality`；HEIC / AVIF 同样使用该值。
- **默认导出后缀**：覆盖 JSON 的 `outputSuffix`；即时清洗路径分隔符与 `..`，最长 32 字符。
- **打开图片处理（全局快捷键）**：录制、清除、恢复默认 `⌃⇧C`。以上偏好写入 `UserDefaults`，不会回写用户 JSON。

## 全局快捷键

- 每个工具实例最多一个快捷键；在「设置 → 工具」录制。便签额外拥有一个独立的「极速速记」快捷键（命名空间 id 为 `<toolID>#quickCapture`）。
- 首个 `fileMenu` 实例在用户从未配置过快捷键时默认绑定 `⌃⇧Z`；首个 `stickyNotes` 实例默认绑定 `⌃⇧X`，其极速速记默认绑定 `⇧⌘Space`；首个 `clipboard` 实例默认绑定 `⌃⇧V`；首个 `screenshot` 实例默认绑定 `⌃⇧A`；首个 `imageProcessor` 实例（仅 Apple Silicon）默认绑定 `⌃⇧C`（均在被其他工具占用时留空）。清除后不会自动恢复。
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
- 文件菜单目前仅 macOS；便签仅 macOS 15+，剪贴板 / 截图仅 macOS 14+，图片处理仅 Apple Silicon（`arm64`）macOS 11+（主程序仍支持 macOS 11+ Universal，旧系统与 Intel 切片静默跳过对应类型配置，不报错）。Windows / Linux 按同一 JSON 协议与 `notes.json` / `history.json + blobs/` 格式后续实现。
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

- **图标/快捷键**：图标键 `screenshot` 使用内置模板 `Resources/crop_image_icon.pdf`（缺失时回退 SF Symbol `scissors`）；首个截图工具默认 `⌃⇧A`（一次性标记 `KuroCat.ScreenshotHotkeySeeded`，清除后不复活）。
- **权限**：仅「屏幕录制」。首次触发按需引导，可跳转「系统设置 → 隐私与安全性 → 屏幕录制」；不申请辅助功能权限。
- **选区**：冻结全屏，悬停吸附 `layer == 0` 的普通窗口（Z-order）；单击锁窗口、拖拽框选、8 控制点微调（对应拉伸光标）、方向键 1pt / Shift 10pt；拉伸时工具栏隐藏，松开恢复。
- **放大镜/取色**：15×15 物理像素 8 倍放大，实时坐标与 HEX/RGB；按一下 `Shift` 切换 HEX/RGB（再按切回），`C` 复制色值并结束截图。
- **标注**：矩形、椭圆、折线、箭头、画笔、荧光笔、马赛克/模糊、文字、橡皮擦；双层工具栏优先位于选区下方，空间不足翻到上方或选区内部。标注可再次选中、平移、缩放、改色/粗细/字号，`Delete` 删除；整次拖拽只占 1 步撤销；橡皮擦拖拽实时擦除，单击删除对象。
- **工具栏**：按内容自适应宽度；关闭、另存为、贴图、确认；按钮有 normal/hover/pressed/active 状态；遮罩内自绘 tooltip（系统 tooltip 会被 screenSaver 级遮罩遮挡）。
- **快捷键**：`⌘Z` / `⌘⇧Z` 撤销/重做，`⌘C` / `Enter` 复制，`⌘S` 保存，`⌘T` 贴图，`Esc` 取消。
- **输出**：复制写入 PNG + TIFF；保存按默认目录/格式；贴图为置顶浮窗，支持拖拽、滚轮 20%–500%、`⌥ + 滚轮` 透明度 20%–100%、双击或 `Esc` 关闭、右键复制/另存/重置/透明度/关闭；最多 32 张，超出提示。

## 图片处理工具（`type: "imageProcessor"`，仅 Apple Silicon）

- **门控**：编解码核心为 `shared/image-core` Rust 静态库（`libkuro_image.a`），只链接进 `arm64` 切片。Universal `KuroCat.app` 的 `x86_64` 切片不含任何 `kuro_img_` 符号，Intel Mac 上不注册工具、不显示按钮、不播种配置；若同步来 `type: "imageProcessor"` 的 JSON，会被静默跳过，不产生配置错误。Windows / Linux 原生窗口壳待移植，Rust 引擎与 C ABI 已按跨平台设计。
- **种子配置**：Apple Silicon 上启动时若 `tools/` 下不存在任何 `imageProcessor` 类型配置，写入默认 `~/Library/Application Support/KuroCat/tools/image-processor.json`（`order: 20`）。判断只看配置是否存在、没有一次性标记：Intel 切片因工具未注册不会播种；手动删除或文件丢失会在下次启动重建，「隐藏/停用」只写 `KuroCat.ToolHidden`、不删文件。
- **配置**（全部可选，非法值回退安全默认）：

| 字段 | 默认 | 说明 |
|---|---|---|
| `defaultMode` | `compress` | `compress` / `convert`。`compress` 按每张原图格式压缩；`convert` 统一转为 `defaultFormat`。非法值回退 `compress`。 |
| `defaultFormat` | `jpeg` | 转格式模式的默认目标格式：`jpeg` / `png` / `webp` / `heic` / `tiff` / `bmp` / `gif` / `avif`（大小写不敏感）。当前系统 `ImageIO` 无法编码的格式（如旧系统上的 AVIF）回退 `jpeg`；WebP 由内置静态 `libwebp` 编码，始终可用。 |
| `defaultQuality` | `80` | 有损格式质量，钳制到 `1...100`；非整数回退 `80`。 |
| `outputSuffix` | `_compressed` | 同扩展名导出时追加的后缀；清洗 `/`、`\` 与 `..`，最长 32 字符，允许为空。 |

```json
{
  "schemaVersion": 1,
  "id": "image-processor",
  "type": "imageProcessor",
  "title": "图片处理",
  "icon": "image",
  "order": 20,
  "enabled": true,
  "config": {
    "defaultMode": "compress",
    "defaultFormat": "jpeg",
    "defaultQuality": 80,
    "outputSuffix": "_compressed"
  }
}
```

- **唤起方式**：点击 rail 图片按钮；把图片文件拖到 rail 按钮上直接进窗；**把图片文件或包含图片的文件夹直接拖到小猫本体**（见下条）；全局快捷键（默认不预占，设置里自由录制）；菜单栏「🧰 工具」顶部动态工具项与「工具设置…」；窗口内拖放、`⌘V` 粘贴剪贴板图片/文件路径、顶部「+ 添加图片」。
- **拖到小猫本体**：把受支持的图片或文件夹拖到桌宠身上时，小猫立刻睁圆眼睛、微微前倾并轻摆尾巴进入期待姿态，拖走或松手后自然回落（睡眠中也会被唤醒；皮肤文件始终优先走原有换肤流程）。松手后头顶先显示「正在加载图片…」，目录展开、元信息与缩略图检查全部在后台队列执行，因此拖入大文件夹时小猫不会卡住；批次就绪后才打开（或置前）窗口，并提示「打开图片处理工具」。空文件夹提示「没有找到可处理的图片」且不打开窗口。拖拽悬停期间只做扩展名 / 目录的顶层快速判定，不枚举磁盘；文件拖拽经过时跳过抚摸判定，避免闭眼盖住期待姿态。Intel 切片或工具关闭 / 隐藏时不接管图片拖放。
- **双模式**：右侧面板顶部 `[ 压缩 | 转格式 ]`。**压缩**模式自动保持每张原图格式（PNG 压 PNG、JPEG 压 JPEG、WebP 压 WebP、HEIC 压 HEIC、AVIF 压 AVIF），批量混合拖入时逐张按各自格式输出；BMP / TIFF / GIF / PSD / ICO 等不适合原格式压缩的源图回退为 PNG（有透明通道）或 JPEG，并在面板提示「当前源格式将按 PNG/JPEG 压缩输出」。**转格式**模式按用途排序 `JPEG / PNG / WebP / HEIC / AVIF` ─ 分割线 ─ `GIF / TIFF / BMP`，进入时使用高画质默认（有损质量 90、PNG 标准无损），批量统一转成目标格式。界面不再显示 `MozJPEG` / `OxiPNG` 等底层引擎名。
- **输入格式**：PNG / JPEG / HEIC / HEIF / WebP / GIF / TIFF / TIF / BMP / AVIF / ICO / PSD（由 `ImageIO` 解码，EXIF Orientation 自动归正为直立 sRGB）。动图只处理首帧，界面显示「动图仅处理首帧」提示。支持多选、文件夹（仅扫一级，最多 200 张）和剪贴板位图。
- **安全上限**：单文件 ≤ 100 MB、单边 ≤ 16384 px、总像素 ≤ 100 MP；超限在分配像素缓冲前拒绝并给出三语提示。
- **输出格式**：JPEG（MozJPEG，progressive + trellis，质量 1–100）；PNG（OxiPNG 无损，优化级别「快速 / 标准 / 极限」对应预设 1 / 2 / 4；默认勾选「减少调色板 (PNG-8)」，用 ExoQuant 量化到 256 / 128 / 64 / 32 / 16 色并默认抖动，再由 OxiPNG 二次压缩；切换转格式模式后回到压缩模式会恢复该勾选；大图直方图采样始终保留透明 / 半透明像素，不会丢失 `tRNS`）；WebP（静态链接的 Google `libwebp`，有损质量 1–100 或「WebP 无损」开关，完整保留透明通道）；TIFF / BMP / GIF（`image` crate）；HEIC / AVIF（macOS `ImageIO`，仅列表中存在可用编码器时提供）。所有输出统一归正方向并剥离 EXIF / GPS 等元数据。
- **调整尺寸**：显式「像素 / 百分比 / 最大边」三模式；像素模式可锁定纵横比并按 `宽 × 高` 边界盒等比装入；百分比快捷 25% / 50% / 75%，最大边快捷 1920 / 1280 / 1080；默认「不放大原图」；采样算法 Lanczos3 / Catmull-Rom / Bilinear / Nearest。
- **快速旋转**：顶栏 `↺` / `↻` 按 90° 逆时针 / 顺时针旋转（`KuroProcessOptions.rotate_quarter_turns`，0–3），旋转在缩放前执行；左侧原图同步旋转，宽高输入与输出尺寸在 90°/270° 时正确对调，预览、复制、保存与批量导出一致。
- **预览底色**：顶栏「底色」紧凑下拉可切换棋盘格 / 白色 / 黑色 / 深灰；纯色同步给画布外围着色，切换时弹出使用提示，不透明图也能得到反馈。仅影响画布预览，不改变导出的透明通道或透明底色参数。
- **分屏对比**：左侧原图、右侧由真实编码字节再解码得到的压缩结果；**整条竖直分屏线在任意高度均可拖动**（不再只限中间圆球），适应窗口 / 1:1 / 缩放、平移；画布显式裁剪到自身边界并置于不透明顶栏 / 右侧面板之下，放大平移不会覆盖其他界面。底部实时显示前后格式、尺寸、体积与增减百分比。参数变化经 150ms 防抖后后台重编码，旧的过期任务（generation 不匹配）自动丢弃，拖分割线与缩放不会触发重编码。
- **批量流程**：加载 ≥2 张图时底部自动展开缩略图队列条，点击切换主画布，可追加 / 移除 / 清空；在单图上调好参数后「全部应用并导出」选择目标文件夹，导出前会在该文件夹内创建唯一的 `KuroCat Export yyyy-MM-dd HH-mm-ss` 包装文件夹，所有输出都放进去，不再平铺打乱目标目录结构。点击导出后按钮立即变为「正在导出…」并显示不确定进度条，首张完成后切换为 `已完成 / 总数` 的确定进度条与取消按钮；后台最多 2 个并发任务逐张处理。完成弹窗（全部成功或部分失败）汇总成功 / 失败数与失败原因、原图 / 输出总体积、带符号的总节省，并提供「在 Finder 中显示 / Show in Finder / Показать в Finder」定位全部输出文件。队列条使用自绘细滚动指示条（放得下时自动隐藏，可点击 / 拖动），溢出时左右边缘渐隐并显示翻页箭头，垂直滚轮也可横向滚动，避免长队列藏图。
- **导出安全**：绝不静默覆盖原文件。保存（`⌘S`）与批量导出使用同一命名规则：目标扩展名与原扩展名相同（`jpg` / `jpeg` 视为相同）时默认 `<原名><outputSuffix>.<扩展名>`，后缀不以 `_` / `-` 开头时自动补 `_`；扩展名改变时默认 `<原名>.<新扩展名>`；冲突自动编号 `_1`、`_2`… 保存面板还会阻止直接选中原文件路径，并用 `resolvingSymlinksInPath` + 大小写不敏感比较 + `fileResourceIdentifier` 文件标识拦截大小写变体、符号链接或硬链接别名。批量导出在锁内预占文件名，同一批次不会互相覆盖。
- **复制与缓存**：`⌘C` 复制真实压缩字节（按目标格式写入对应 UTType，并附加按需生成的 TIFF 位图表示以兼容只读位图的应用，避免每次复制都编码数百 MB 的未压缩位图），不再写入未压缩 NSImage；复制、保存优先复用最近一次匹配 `(选中项, 设置)` 的预览编码结果，避免 OxiPNG 极限模式重复耗时。
- **窗口**：默认 `880×580`、最小 `720×480` 的独立原生窗口；标题栏置顶按钮使用 SF Symbol `pin` / `pin.fill`（无 emoji），已置顶时带强调色浅底、描边与「已置顶」文案，未置顶时为中性「置顶」态；非模态，打开期间 rail 仍可用（仅文件选择面板弹出时暂停）。
- **设置 → 工具**：选中图片处理时可调整「启用」、默认模式（压缩 / 转格式）、转格式默认格式、默认质量（1–100）、默认导出后缀与全局快捷键（默认 `⌃⇧C`，支持恢复默认）；偏好存入 `UserDefaults`，不回写 JSON。菜单栏「🧰 工具」会列出已启用的图片处理工具作为直接入口。
- **隐私与资源**：100% 本地处理，不发起网络请求、不新增系统权限；选中图只解码一次，画布原图与预览共用同一份 RGBA 缓存（provider 直接引用，不复制）；队列项仅保留 96×96 缩略图与元信息；关闭窗口会取消在途任务、清空队列与全尺寸缓存。
- **Rust 命名模块**：`shared/image-core/src/naming.rs` 目前是引擎内部保留实现，为未来 Windows / Linux 原生壳复用而维护；macOS Swift 端（含 x86_64，无 Rust）仍使用 `ImageCodecBridge.resolveUniqueOutputURL` 等 Swift 实现作为权威逻辑，并有意与 `naming.rs` 的规则保持镜像一致（同一扩展名加后缀、冲突编号、后缀清洗）。
- **许可**：引擎使用 MozJPEG（BSD / IJG / Zlib）、OxiPNG（MIT）、ExoQuant（MIT）、`webp`（MIT / Apache-2.0）与静态内置的 Google `libwebp`（BSD-3-Clause，`libwebp-sys` 以 `cc` 编译进静态库，绝不链接 Homebrew `.dylib`）、fast_image_resize（MIT / Apache-2.0）、image（MIT / Apache-2.0）与 png（MIT / Apache-2.0），不含 GPL / LGPL 或 `libimagequant`；完整声明见 `THIRD_PARTY_NOTICES.md`。

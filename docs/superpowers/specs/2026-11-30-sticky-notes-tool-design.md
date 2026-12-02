# KuroCat 便签工具设计（Sticky Notes · macOS 15+）

- 日期：2026-11-30
- 状态：已批准（工具栏图标确认采用单色模板风）
- 系统范围：KuroCat 主程序保持 **macOS 11.0+（arm64 + x86_64 Universal）**；便签工具以 `@available(macOS 15.0, *)` 门控，**仅在 macOS 15+ 启用**（macOS 11–14 不加载也不显示该按钮）；Windows / Linux 后续按同一配置与数据协议移植
- 参考与复用项目：[aimen08/noty](https://github.com/aimen08/noty)（MIT License, Copyright © 2026 Aymen Hamza）
- 关联文档：[docs/PRODUCT_PROGRESS.md](../../PRODUCT_PROGRESS.md)、[docs/tools-module.md](../../tools-module.md)、[docs/superpowers/specs/2026-11-30-tools-module-design.md](2026-11-30-tools-module-design.md)

---

## 1. 意图

在 KuroCat 现有的 Tools 模块中新增第二个内置工具——**便签（Sticky Notes）**，与现有的快捷文件菜单（SuperMenu）并列显示在小猫悬停工具栏中。

核心体验目标：
- **平时零存在感**：去掉 Noty 原版的屏幕边缘常驻药丸，平时桌面不显示任何便签元素；需要记东西或看一眼时，点击小猫工具栏上的便签按钮（或按全局快捷键 `⌃⌥N`）立刻在原地唤出，点外部 / 按 `Esc` / 再按快捷键立即收回。
- **高保真复用 Noty 核心**：借助 `@available(macOS 15.0, *)` 门控，在不破坏 KuroCat 主程序 `macOS 11.0+` 兼容性的前提下，直接复用并精简改编 `aimen08/noty` 的核心编辑器（实时隐藏符号 Markdown、`☐`/`☑` 可点击待办、中文输入法安全）、8 色纸感色卡、卡片外观和可拖拽悬浮窗，省去大量重复造轮子。
- **单卡临时「📌 钉住」**：偶尔需要边工作边对照某条内容时，可将单张便签原地「撕下来」临时钉在屏幕上自由拖动和调整大小；**仅本次运行有效，重启 KuroCat 后全部自动收回卡组**。

## 2. 目标

1. 在 Tools 框架中新增内置工具类型 `stickyNotes`（`schemaVersion: 1`），仅在 `if #available(macOS 15.0, *)` 时注册；在 macOS 11–14 上静默忽略 `type == "stickyNotes"` 的配置（不报错误、不显示按钮、不生成默认配置）。
2. 首次启动与**老用户升级**（macOS 15+）时，通过一次性标记 `KuroCat.DefaultStickyNotesSeeded` 自动生成默认 `sticky-notes.json`（`order: 10`，排在 SuperMenu 下方）；用户手动删除或隐藏后不再复活。
3. **方案 A · 跟随触发点弹出的 Noty 叠卡面板**：
   - 点击小猫工具按钮：在按钮旁（屏幕内侧，自动钳制在 `visibleFrame` 内）平滑弹出；
   - 按全局快捷键（默认 `⌃⌥N`）：在光标附近弹出；
   - 已打开时再次点击按钮或按快捷键：切换收起；
   - 点外部、按 `Esc`（输入法非组合态）或失焦时自动收起，立即落盘并把焦点归还给原 App。
4. **复用 Noty 核心卡片与叠卡界面**：
   - 顶部以彩色瓦片叠放展示最多 `maxVisibleTabs`（默认 5）张便签标题，超出折叠为 `+N` 条目，点击展开滚动列表切换；支持悬停预览卡（复用 `NotePreviewCard`）；
   - 激活卡片直接沿用 Noty 的纸感渐变底色 + 虚线装订边 + 顶栏（标题 / 保存状态 / `📌` 钉住 / 待办切换 / `⌘F` 页内搜索）+ 底栏（8 色圆点 / 新建 / 删除 / 关闭）。
5. **复用 Noty 实时 Markdown 与待办引擎**：
   - 直接移植 `EditorStyleEngine.swift` + `HidingLayoutManager` + `TaskTextView` + `EditorBridge`：
     - 非光标所在行自动隐藏 Markdown 语法符号（`.notyHidden` 零宽字形），光标移入该行自动显形编辑；
     - 支持 `#`–`######` 标题、`**粗体**`、`*斜体*`、`~~删除线~~`、`` `行内代码` ``、`> 引用`、无序列表、`[文本](https://...)` 安全链接；
     - 支持 `☐`/`☑` 可点击复选框（输入 `- [ ] ` / `- [x] ` 自动转换），勾选后自动淡化并加删除线；支持 `Return` 自动续行与空行退出、`Tab`/`Shift-Tab` 缩进、`⌘F` 页内查找；
     - 完整保留 `EditorEditAccumulator` 的 `hasMarkedText()` 保护，中文/日文输入法拼写不乱跳、不吞字。
6. **单卡临时「📌 钉住」（本次运行有效）**：
   - 在叠卡面板中点击 `📌` 时，**叠卡面板自动收起**，该便签在原地「撕下来」成为独立 `PinnedNotePanel`（复用 Noty `FloatingNote` 的无边框可调大小 `NSPanel` + 顶栏 `WindowDragGesture()` 拖动），保持输入焦点方便立刻继续编辑或拖走；
   - 若该便签记录过上次的 `pinnedX`/`pinnedY` 且在当前可见屏幕内，也可记忆尺寸/位置（首次钉住原地弹出，之后拖到哪记住位置；最多同时钉住 8 张）；
   - 叠卡与钉住卡片共用同一个 `StickyNotesStore`，两边实时同步；再次点击 `📌` 或关闭按钮即取消钉住、回到纯按需卡组；
   - **重启重置**：应用重启时，所有便签的运行时钉住状态一律清零（不在启动时弹出任何悬浮窗，也无需启动期读盘，`StickyNotesStore` 延迟到首次唤出时懒加载）。
7. **图标方案**：
   - **卡片内部操作图标**：全部直接沿用 Noty 源码中的 macOS 系统内置 SF Symbols（`pin` / `pin.fill`、`checklist`、`magnifyingglass`、`plus`、`trash`、`xmark`、`checkmark.square.fill`、`square` 等），零额外素材；
   - **小猫工具栏按钮图标**：采用与 SuperMenu 同风格的**单色模板风**（`isTemplate = true`，自动适配深浅色主题）：新增图标键 `noty`（内置单色矢量模板 `Resources/NotyIconTemplate.pdf`，以 Noty 圆角卡片 + 右侧竖排便签条轮廓绘制，视觉线宽与 `MenuBarIconTemplate.pdf` 统一）以及通用键 `note`（SF Symbol `note.text`）。
8. **设置页泛化、三语与合规署名**：
   - 设置第 4 页改名为「工具 / Tools / Инструменты」，复用现有工具下拉框切换配置 `FileMenuTool` 与 `StickyNotesTool`；
   - 全部新增 UI 文案走 `L(zh, en, ru)`；
   - 在 `THIRD_PARTY_NOTICES.md` 与改编文件头完整补齐 `aimen08/noty`（MIT）声明。

## 3. 非目标（v1 不做）

- Windows / Linux 实现（配置与 `notes.json` 保持跨端可移植，在 `docs/PRODUCT_PROGRESS.md` 登记待办）。
- macOS 11–14 上的便签功能（主程序继续支持 macOS 11.0+，便签通过 `@available(macOS 15.0, *)` 门控）。
- Noty 原版的屏边常驻药丸 (`PillView`) 与屏边悬停自动展开 (`DeckController`)。
- Noty 原版的 AES-GCM 加密 (`Crypto`)、SQLite 存储 (`Store.swift`)、iCloud Drive 同步 (`CloudFolder`/`CloudSync`)、Sparkle 自动更新 (`Updater.swift`)、内嵌图片 (`ImageStore`/`NoteImages`)、归档库窗口 (`LibraryWindow`)、`.stickies` 导入导出 (`ExportImport`)、URL Scheme (`noty://`)。

## 4. 反目标（做了就算失败）

- 破坏 `build.sh` 的 **macOS 11.0+（arm64 + x86_64 Universal）** 构建，或在 macOS 11–14 上因未加 `@available(macOS 15.0, *)` 导致启动崩溃/链接失败。
- 无便签被钉住时，屏幕上残留任何常驻浮标、边缘条或 Dock 图标；或应用重启后擅自弹出历史钉住便签。
- 启动阶段同步扫描/读取便签数据，或在 `AppDelegate.renderTick()` 中做磁盘 IO 抬高空闲 CPU。
- 中文/日文输入法组合期间打断候选词或光标错位。
- 叠卡面板打开时被小猫窗口挡住，或关闭后 KuroCat 抢占前台不归还焦点。
- 触碰产品红线（`shared/rig.json`、`drawNativeScruffDragCat`、`drawDragLimb`、`drawMark`、自动更新校验），或新增辅助功能/网络权限。

## 5. 方案对比与选定

### 5.1 显示形态

| 方案 | 描述 | 结论 |
|---|---|---|
| **方案 A** | 平时零存在感；点小猫按钮在按钮旁 / 按快捷键在光标旁弹出 Noty 叠卡面板，点外部/`Esc` 收起；支持单卡原地 📌 撕出临时钉住（重启清空） | **用户选定** |
| 方案 B | 平时隐身，触发时从屏幕边缘滑出 Noty 原版抽屉 | 放弃（小猫远离屏边时跨屏距离长） |
| 方案 C | 一键显隐散落桌面的自由便利贴层 | 放弃（容易散乱，缺少 Noty 卡组感） |

### 5.2 技术实现与 Noty 复用策略

| 路线 | 做法 | 结论 |
|---|---|---|
| **路线 1（`@available(macOS 15.0, *)` 门控 + 深度复用 Noty 核心）** | KuroCat 主程序保持 `macOS 11.0+`，便签工具用 `@available(macOS 15.0, *)` 门控；直接移植改编 `noty` 的 `EditorStyleEngine`、`NoteEditor`、`FloatingNote`、`Core` 色卡/模型、`DeckViews` 叠卡组件与 `NoteStore` 状态管理 | **用户选定**（最省重写、手感原汁原味，且完全不伤 macOS 11–14 老用户） |
| 路线 2 | 纯 AppKit 从零重写叠卡 UI 以支持 macOS 11–14 | 放弃（UI 重写量大，且用户已确认便签仅支持 macOS 15+） |
| 路线 3 | 整个 KuroCat 全局抬升到 macOS 15+ | 放弃（与路线 1 复用范围完全一致，但会不必要地切断老系统用户） |

---

## 6. 详细设计

### 6.1 `aimen08/noty` 源码逐文件核对与复用清单

已实测核对 `aimen08/noty` 全仓（31 个 Swift 文件，共 ~10,300 行），裁剪后的精确复用映射如下：

| Noty 原文件 | 处理策略 | 具体复用与裁剪内容 |
|---|---|---|
| `EditorStyleEngine.swift`（370 行） | **几乎原样移植** | 完整保留 `EditorEditAccumulator`、`EditorStyleEngine`（标题/粗体/斜体/代码/删除线/引用/列表/安全链接、`.notyHidden` 隐藏语法符、`hasMarkedText()` 安全保护、已完成待办淡化与删除线）。 |
| `Core.swift`（512 行） | **裁剪移植（~180 行）** | 保留 `NoteColor`（8 色：Lemon / Peach / Rose / Lilac / Sky / Mint / Sand / Slate 的 `paper`/`dash`/`ink`）、`Note` 模型（`id`/`title`/`body`/`color`/`created`/`modified`/`order`/`textDirection`、`derivedTitle`、`displayTitle`、`taskProgress`）、`Tasks`（`☐`/`☑` 助手与 `- [ ]` 识别）、`Ink` 字体解析。**删掉** `Paths`、`Crypto`（AES-GCM）、`ImageStore` 引用。 |
| `NoteEditor.swift`（1320 行） | **裁剪移植（~650 行）** | 保留 `EditorBridge`（`⌘F` 搜索、`toggleTaskLine`、`focusText`）、`HidingLayoutManager`、`TaskTextView`（点击勾选、回车续行、Tab 缩进）、`NoteTextView`（`NSViewRepresentable` + `Coordinator`）、`NoteEditorView`（纸感渐变卡片、左侧虚线装订边、顶栏标题/保存状态/`📌`/待办/搜索、底栏 8 色点/新建/删除/关闭）。**删掉** `NoteImages`/`imageOverlays` 相关代码与拖边分离手势（改为点击 `📌` 一键原地撕出）。 |
| `FloatingNote.swift`（281 行） | **适配升级（~220 行）** | 保留 `FloatingPanel`（`.borderless, .nonactivatingPanel, .resizable`）与 `FloatingNoteView`（含 `WindowDragGesture()` 原生拖窗与边缘缩放）。将单例改造为多卡管理器 `PinnedNoteManager`（最多 8 张，**去掉自动空闲收回定时器和重启恢复**，点击 `📌` 或关闭即收回卡组）。 |
| `DeckViews.swift`（887 行） | **组件复用 + 重排（~320 行）** | 复用 Noty 瓦片叠卡视觉、`NotePreviewCard` 悬停预览、`+N` 折叠列表和 `PlusButton`。**去掉** `PillView`、全屏高 `DeckRootView` 与屏边定位逻辑，改为紧凑的**方案 A 顶部横向瓦片叠卡 + 主体 `NoteEditorView`** 组合布局。 |
| `NoteStore.swift`（298 行） | **适配移植（~200 行）** | 保留 `ObservableObject` + `@Published`、`250ms` 防抖自动保存、`flush(id:)`/`flushAll()`、增删改/换色/排序，将底层 `Store`（SQLite）替换为原子写入的 `notes.json` 持久化（人类可读、零第三方库、方便 Windows/Linux 移植）。 |
| 其余 25 个文件（`DeckController`、`Cloud*`、`ImageStore`、`NoteImages`、`Store`、`Updater`、`LibraryWindow`、`QuickCapture`、`ExportImport`、`Settings*`、`HotKeys` 等） | **不引入** | 与 KuroCat 现有能力重复或属非目标，彻底剥离。 |

### 6.2 `build.sh` 与 `@available(macOS 15.0, *)` 兼容性保障

- `build.sh` 保持 `-target arm64-apple-macos11.0` 与 `-target x86_64-apple-macos11.0` 不变，仅在 `COMMON_FLAGS` 中追加 `-framework SwiftUI -framework Combine`（均自 macOS 10.15/11.0 起系统自带）。
- 新增的便签模块所有 SwiftUI / macOS 15 API 类型统一标注 `@available(macOS 15.0, *)`；
- 工具注册与默认配置入口使用运行时检查：
  ```swift
  if #available(macOS 15.0, *) {
      ToolConfigLoader.ensureDefaultStickyNotesIfNeeded()
      ToolRegistry.shared.register(StickyNotesTool.self)
  }
  ```
- 在 macOS 11–14 上：`ToolConfigLoader` 读取到 `type == "stickyNotes"` 时静默跳过（不作为错误报在「配置错误」菜单里，避免跨机同步配置时报错），工具栏和设置页只展示可用工具。

### 6.3 配置协议与默认实例初始化

配置格式（`~/Library/Application Support/KuroCat/tools/sticky-notes.json`）：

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

| 字段 | 必填 | 默认值 | 说明 |
|---|---|---|---|
| `storageDir` | 否 | `~/Library/Application Support/KuroCat/notes` | 便签存储目录；支持 `~`，必须是绝对路径，不存在时自动创建。 |
| `defaultColor` | 否 | `"lemon"` | 新建便签默认色卡键（`lemon` / `peach` / `rose` / `lilac` / `sky` / `mint` / `sand` / `slate`，忽略大小写；未知值回退 `"lemon"`）。 |
| `maxVisibleTabs` | 否 | `5` | 瓦片区最多同时展示的便签条数，钳制到 `3...8`。 |

**一次性初始化（含老用户升级）**：
- 使用 `UserDefaults` 键 `KuroCat.DefaultStickyNotesSeeded`（Bool，默认 `false`）；
- macOS 15+ 启动时若该标记为 `false`：若 `tools/` 中尚未存在 `type == "stickyNotes"` 的配置文件且无 `sticky-notes.json`，则创建默认 `sticky-notes.json`（`order: 10`）；随后将标记置 `true`。用户手动删除或隐藏后不再重建。

### 6.4 持久化数据格式（`notes.json`）

路径：`<storageDir>/notes.json`（懒加载：首次打开便签面板时加载，应用启动期零磁盘 IO）。

```json
{
  "version": 1,
  "selectedNoteId": "uuid-1",
  "notes": [
    {
      "id": "uuid-1",
      "title": "",
      "body": "# 周会待办\n☐ 同步三端配置\n☑ 更新文档",
      "color": 0,
      "order": -1,
      "textDirection": "automatic",
      "pinnedX": 820,
      "pinnedY": 440,
      "pinnedWidth": 340,
      "pinnedHeight": 300,
      "created": 1795920000,
      "modified": 1795920120
    }
  ]
}
```

- **重启不恢复钉住**：JSON 中**不持久化** `isPinned` 激活状态（仅可选记录上次拖拽后的 `pinnedX/Y/Width/Height` 作为下次再钉住时的记忆尺寸/位置）；每次启动时运行态钉住集合恒为空。
- **原子落盘 & 损坏兜底**：`250ms` 防抖 + 面板关闭/切换/应用退出时 `flushAll()`，使用 `Data.write(to:options:.atomic)`；JSON 损坏时自动备份为 `notes.corrupt-<timestamp>.json` 并弹 Toast 提示，以空集合启动。
- **空库与空白卡清理**：若库为空，打开叠卡时自动建一张默认色空白卡并聚焦输入；关闭面板时若某张未编辑过的新卡仍完全空白且库中还有其他便签，自动清理避免残留空白卡。
- **上限保护**：单条正文软上限 `64 KB`，最多 `200` 张便签。

### 6.5 显示与交互流程（方案 A + 临时钉住）

#### 叠卡面板布局（`StickyNotesDeckPanel`）

```text
  ┌────────────────────────────────────┐  ← 彩色瓦片 1（Lemon）：买菜清单
 ┌┴────────────────────────────────────┴┐ ← 彩色瓦片 2（Sky）：发版检查
┌┴─┬────────────────────────────────────┐
│  │ 周会纪要          Saved [📌][☑][🔍] │ ← Noty 原版顶栏
│周│────────────────────────────────────│
│会│ # 周会纪要                          │ ← NoteTextView (EditorStyleEngine
│纪│ ☑ 核对红线清单                      │   + HidingLayoutManager
│要│ ☐ 补充 `THIRD_PARTY_NOTICES`       │   + TaskTextView)
│  │────────────────────────────────────│
│  │ ● ● ● ● ● ● ● ●     [+] [🗑] [关闭] │ ← Noty 8 色点 + 新建/删除/关闭
└──┴────────────────────────────────────┘
```

- **面板默认尺寸**：宽度 `360 pt`（含左侧 `26 pt` 虚线装订边 + `334 pt` 编辑区），主体卡片高度 `300 pt`，上方每条可见非选中瓦片高 `28 pt`（最多 `maxVisibleTabs - 1` 条，外加超过上限时的 1 条 `+N` 折叠条）。
- **锚点定位**：
  - 点击工具栏按钮 `.view(button)`：贴近按钮的屏幕内侧（避免挡住按钮和小猫）弹出，自动钳制在 `visibleFrame.insetBy(dx: 8, dy: 8)` 内；
  - 全局快捷键 `.screen(cursorPoint)`：以光标所在屏幕为准，贴近光标偏移 `(12, -12)` 弹出并钳制在 `visibleFrame` 内；
  - 再次点击按钮或再按 `⌃⌥N`：切换收起。
- **收起条件**：
  - 点击面板外部（排除点击在自身叠卡或当前打开的 `PinnedNotePanel` 内部）；
  - 按 `Esc`（若页内搜索栏打开，首次 `Esc` 先关闭搜索栏；若处于输入法组合态，交给输入法取消候选；否则收起面板）；
  - 应用失活（`didResignActiveNotification`）；
  - 收起时刷盘，若此时焦点不在任何已钉住卡片上，将前台焦点归还给打开前记录的 `previousApp`。

#### 单卡「📌 临时钉住」交互（已采纳自审修复）

- **原地撕出（解决窗口层级遮挡）**：
  - 叠卡面板层级为 `popUpMenuWindow`（确保压过小猫 `OverlayWindow`），而钉住卡片层级为 `.floating`（不压过系统菜单）。
  - 因此在叠卡中点击 `📌` 时，**叠卡面板自动收起**，该卡片在**原叠卡主体区域的屏幕坐标**（若此前拖过且坐标仍在当前可见屏内则沿用记忆位置，多张并存时自动错开 `24 pt`）生成 `PinnedNotePanel` 并保持 key 焦点——视觉上就像把这张便利贴直接从卡组里撕下来留在桌上，绝不会藏在叠卡后面。
- **拖动、缩放与同步**：
  - 顶栏直接用 Noty 原版 `WindowDragGesture()` 拖动，四边支持原生 `.resizable` 缩放（最小 `280 × 220`）；
  - 与叠卡共用同一 `StickyNotesStore`，任意一侧编辑/换色/勾选待办立即同步；
  - 再次点击钉住卡片上的 `📌` 或 `×` 关闭浮窗，卡片回到纯按需卡组状态；
  - 若在叠卡中点击某张**已经钉住**的便签瓦片上的 `📌`，则直接将其取消钉住并关闭对应浮窗；点选该瓦片正文则在叠卡中同样可编辑（两边同步）。

#### 桌面状态与 OBS / 全屏联动（已采纳自审结论）

- **进入 OBS 捕获模式（`obsCaptureMode != 0`）、全屏自动隐藏、屏幕休眠，或用户通过菜单栏停用「🧰 工具」**：
  - 立即收起打开中的叠卡面板，并临时隐藏所有已钉住浮窗；
  - 退出 OBS / 全屏 / 唤醒后，本次运行中仍处于钉住状态的卡片自动恢复显示（若用户是停用工具再重启启用，则同样恢复本次运行未取消的钉住卡片，或提供设置页「取消全部钉住」一键清场）。
- **OBS / 全屏下的全局快捷键 `⌃⌥N`**：
  - 与现有 `FileMenuTool` 的 `⌃⌥M` 保持完全一致（见 [docs/tools-module.md](../../tools-module.md#L135)）：只要工具总开关开启且该工具未被隐藏，主动按下 `⌃⌥N` 仍可按需唤出叠卡面板（面板配置 `.fullScreenAuxiliary` 支持在全屏空间正常显示；且 OBS 窗口捕获仅捕 `OverlayWindow` 不会误捕便签面板）。
- **小猫防遮挡协调**：
  - 抽取轻量的 `ToolOverlayCoordinator`（统一替代 `ToolMenuPresenter` 单独发通知的做法）：引用计数管理「文件菜单追踪中」和「便签叠卡打开中」，只要计数 > 0 就把 `overlayWindow` 临时降到 `popUpMenuWindow - 1` 并暂停 `ToolRailController` 干扰，归零后调用 `overlayWindow.applyOBSMode()` 恢复。

### 6.6 图标资源与 `ToolRailController` 适配

- **卡片内图标**：全部使用 macOS 系统内置 SF Symbols（与 `aimen08/noty` 源码一致）：
  - `pin` / `pin.fill`（钉住/取消钉住）
  - `checklist`（待办行切换）
  - `magnifyingglass`（页内查找）
  - `plus`（新建便签）
  - `trash`（删除便签）
  - `xmark`（关闭）
  - `checkmark.square.fill` / `square`（预览卡待办状态）
- **小猫工具栏按钮图标（已确认：单色模板风）**：
  - 新增 `Resources/NotyIconTemplate.pdf`（单色矢量模板图标，取 Noty 标志性的圆角卡片 + 右侧 4 颗竖排便签条剪影，线宽与圆角风格与 `Resources/MenuBarIconTemplate.pdf` 一致，`isTemplate = true` 自动随深浅色主题反色），对应图标键 `"noty"`；
  - 同时新增通用模板键 `"note"` → SF Symbol `"note.text"`；
  - `ToolIconKey.image(for:side:)` 参照 `supermenu` 加载 `NotyIconTemplate.pdf`（找不到资源时优雅回退到 SF Symbol `note.text`）；`ToolRailController` 保持 `isTemplate = true` 统一风格；
  - `build.sh` 复制 `Resources/NotyIconTemplate.pdf` 到 `.app/Contents/Resources/`。

### 6.7 设置页、快捷键与右键菜单集成

1. **快捷键种子（`HotKeyManager.swift`）**：
   - 新增 `KeyComboValidator.defaultStickyNotesCombo = KeyCombo(keyCode: 45 /* N */, carbonModifiers: UInt32(controlKey | optionKey))`（`⌃⌥N`）；
   - `HotKeyStore` 新增独立种子标记 `KuroCat.ToolHotkeysStickyNotesSeeded` 与 `seedDefaultStickyNotesIfNeeded(firstStickyNotesID:)`；若 `⌃⌥N` 已被其他工具占用则不覆盖，留空提示用户自选；用户清除后不自动恢复。
2. **工具栏右键菜单（`ToolRailController.swift`）**：
   - 在 `KuroTool` 协议中增加默认属性：`var settingsFolderURL: URL? { nil }` 与 `var openFolderMenuTitle: String`；`FileMenuTool` 返回配置根目录，`StickyNotesTool` 返回 `storageDir`（「打开便签文件夹」）；
   - `ToolRailController.onOpenSettings` 改为 `((String?) -> Void)?`，右键点「设置…」直接打开设置第 4 页并选中被点击的那个工具。
3. **设置窗口第 4 页泛化（`OverlayWindow.swift`）**：
   - 标签名从 `SuperMenu` 改为 `工具` / `Tools` / `Инструменты`；
   - 工具下拉框列出全部已加载工具（`FileMenuTool` + macOS 15+ 下的 `StickyNotesTool`）；
   - 选中 `FileMenuTool` 时 UI 与行为完全不变；
   - 选中 `StickyNotesTool` 时显示：
     - 启用开关（联动 `ToolPreferences.shared.isHidden` 与快捷键注销，隐藏时同时收起叠卡并关闭已钉住浮窗）；
     - 默认便签颜色（8 色下拉/色块选择器，覆盖 `config.defaultColor`）；
     - 显示便签（全局快捷键录制 + 恢复默认 `⌃⌥N` + 冲突状态提示）；
     - 快捷操作行：「打开便签文件夹」按钮 + 「取消全部钉住」按钮（无钉住卡片时置灰）。
4. **菜单栏「🧰 工具」子菜单（`AppDelegate.swift`）**：
   - 在 macOS 15+ 下追加「打开便签文件夹」菜单项。

### 6.8 新增与修改文件清单

新增（同步加入 `build.sh` 的 `SWIFT_SOURCES`）：
- `Sources/Tools/StickyNotesCore.swift`（改编自 `noty` `Core.swift` + `NoteStore.swift`：模型、8 色卡、`Tasks`、`Ink`、`StickyNotesOptions`、`StickyNotesStore` 原子 `notes.json` 持久化、标题与瓦片分页纯逻辑）
- `Sources/Tools/StickyNotesMarkdown.swift`（移植自 `noty` `EditorStyleEngine.swift`：`EditorEditAccumulator`、`EditorStyleEngine`）
- `Sources/Tools/StickyNotesEditor.swift`（裁剪移植自 `noty` `NoteEditor.swift`：`EditorBridge`、`HidingLayoutManager`、`TaskTextView`、`NoteTextView`、`NoteEditorView`）
- `Sources/Tools/StickyNotesUI.swift`（改编自 `noty` `DeckViews.swift` + `FloatingNote.swift`：`StickyNotesDeckView`、瓦片条、`+N` 抽屉、`NotePreviewCard`、`StickyNotesDeckPanel`、`PinnedNotePanel`、`PinnedNoteManager`）
- `Sources/Tools/StickyNotesTool.swift`（`StickyNotesTool: KuroTool, KuroToolType` 入口、定位/收起/焦点归还/OBS 与全屏同步）
- `Resources/NotyIconTemplate.pdf`（单色矢量模板图标，Noty 卡片 + 侧边便签条轮廓）

修改：
- `Sources/Tools/ToolModel.swift`：`ToolIconKey` 新增 `noty` / `note`、一次性 `sticky-notes.json` 初始化（macOS 15+）、`ToolPreferences` 便签默认色覆盖、`KuroTool` 文件夹入口协议扩展、`ToolOverlayCoordinator`。
- `Sources/Tools/HotKeyManager.swift`：`defaultStickyNotesCombo` (`⌃⌥N`) 与 `seedDefaultStickyNotesIfNeeded`。
- `Sources/Tools/FileMenuTool.swift`：接入 `ToolOverlayCoordinator`。
- `Sources/Tools/ToolRailController.swift`：右键菜单泛化、`onOpenSettings(toolID)`。
- `Sources/AppDelegate.swift`：macOS 15+ 条件注册 `StickyNotesTool.self`、菜单栏「打开便签文件夹」、快捷键 toggle、OBS/全屏/休眠/退出刷盘联动。
- `Sources/OverlayWindow.swift`：设置第 4 页改名「工具」并支持配置 `StickyNotesTool`。
- `build.sh`：追加 `-framework SwiftUI -framework Combine`、5 个新 Swift 文件与 `NotyIconTemplate.pdf` 资源复制（目标仍保持 `macos11.0` Universal）。
- `THIRD_PARTY_NOTICES.md`：补入 `aimen08/noty` 完整 MIT 声明与改写文件列表。
- `docs/tools-module.md`、`docs/PRODUCT_PROGRESS.md`：同步便签配置文档与进度/三端待办。

### 6.9 测试与验证策略

1. **单元测试（扩展 `tests/tools/main.swift` 或新增 `tests/tools/sticky_notes_test.swift`）**：
   - 移植 `noty` 原仓的 `EditorStyleEngineTests` 与 `TaskMarkerTests` 核心断言（Markdown 范围、隐藏标记、IME `hasMarkedText()` 延迟、已完成待办样式、`- [ ]` ↔ `☐`/`☑` 切换）；
   - `stickyNotes` 配置解析、默认色回退、`maxVisibleTabs` 钳制、老用户一次性初始化与删除不复活；
   - `StickyNotesStore` 原子读写、损坏 JSON 自动备份、瓦片可见分页与 `+N` 计数、重启后钉住状态不恢复；
   - 快捷键种子：`fileMenu` → `⌃⌥M`、`stickyNotes` → `⌃⌥N`，互不冲突。
2. **仓库强制红线校验**：
   - `bash scripts/check-rig.sh`
   - `bash scripts/check-skins.sh`
   - `bash scripts/check-eye-closure.sh`
   - `c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test`
   - `./build.sh`（验证 `-target arm64-apple-macos11.0` 与 `-target x86_64-apple-macos11.0` 在 `@available(macOS 15.0, *)` + SwiftUI 下双架构零警告/零错误编过）
3. **手工真机验收**：
   - 悬停小猫出现 SuperMenu + Noty 两个按钮；
   - 点击按钮在按钮旁弹出，按 `⌃⌥N` 在光标旁弹出，再次触发收起；小猫不遮挡叠卡；点外部/`Esc` 收起并还焦点给原 App；
   - 实时 Markdown（非光标行隐藏符号、光标行显形）、`☐`/`☑` 点击勾选、中文输入法打字流畅、`⌘F` 页内搜索、8 色切换；
   - 点 `📌` 叠卡自动收起且该卡片原地「撕下」可拖动缩放、与叠卡实时同步；退出重开 KuroCat 后无悬浮卡片残留；
   - OBS 透明/绿幕模式与全屏自动隐藏下已钉住卡片正确隐藏，退出后恢复。

---

## 7. 交由实现者决定的细节

- 瓦片叠层间距、阴影参数、`+N` 列表抽屉的最大可视行数（建议 8 行以内滚动）；
- 空白卡片与非空卡片删除时的轻提示/撤销机制（可直接复用 Noty `NoteStore.pendingUndo` 或猫头 Toast）；
- `PinnedNotePanel` 多张同时钉住时的默认级联错位步长（建议 `24 pt`）。

# KuroCat 便签工具 v2 设计（深度对齐 Noty 能力 · macOS 15+）

- 日期：2026-11-30
- 状态：已完成独立实现评审并修订，供实现阶段直接执行
- 基线版本：已完成 v1（`Sources/Tools/StickyNotes*.swift`，commits `be56266..8041dab`）
- 参考源码：`aimen08/noty`（MIT License, Copyright © 2026 Aymen Hamza；本地参考目录 `/tmp/noty-ref`）
- 关联文档：[docs/PRODUCT_PROGRESS.md](../../PRODUCT_PROGRESS.md)、[v1 设计文档](2026-11-30-sticky-notes-tool-design.md)、[docs/tools-module.md](../../tools-module.md)

---

## 1. 意图

在 v1（方案 A 按需叠卡 + 实时隐藏符号 Markdown + `☐`/`☑` 待办 + 单卡临时 `📌` 钉住）的基础上，对齐 `aimen08/noty` 的全部高频生产力与编辑细节，同时坚持 KuroCat 桌宠的「平时零存在感、无 Dock 图标抖动、零外部依赖、主程序 `macOS 11.0+` Universal」红线。

## 2. 本轮新增与修复目标（共 10 项）

1. **删除 10 秒可撤销（Undo Toast）**：
   - 移植 Noty `UndoToast.swift` 交互：删除便签后进入 10 秒待删除窗口并在当前屏幕底部居中浮出带环形倒计时的「便签已删除 · 撤销」提示条；
   - 窗口层级设为 `popUpMenuWindow + 2`（确保不被 `.popUpMenu` 叠卡或 `fullScreenOverlay` 小猫盖住），并在叠卡的点击外部监听中豁免 `UndoToast` 窗口区域（点「撤销」不会误关叠卡）；
   - 点击「撤销」完整恢复原便签（含原顺序、颜色、自定义标题、图片引用），并自动清理删除最后一张卡时生成的空白占位卡；超时或再次删除另一张便签时才提交永久清理（包括清理孤儿图片）。
2. **归档（Archive）与「全部便签 / 归档」双栏管理窗口**：
   - `StickyNote` 新增向后兼容字段 `archived: Bool = false`（自定义 `Decodable` 使用 `decodeIfPresent`，v1 `notes.json` 无此字段时默认 `false`，绝不触发损坏备份）；
   - 叠卡、`+N`、空白卡清理与空库自动建卡**全部以活跃便签（`activeNotes`）为准**；归档便签移出卡组但不删除；
   - 移植 Noty `LibraryWindow.swift` 为 `StickyNotesLibraryWindow`（普通 `NSWindow`，**绝不调用 `NSApp.setActivationPolicy(.regular)`，不在 Dock 出现图标**；窗口层级通过注入闭包与设置窗口保持一致，避免从设置页点开时藏在设置窗后面）；
   - 左侧分段切换「全部便签 / 已归档」+ 跨便签标题与正文全文搜索框 + 便签列表（含色点、标题、摘要、任务进度 `done/total`、更新时间），右侧实时完整编辑（选中项始终从 `filtered` 列表解析，归档或搜索过滤离开当前列表后自动切到下一项；不显示卡片底栏关闭按钮 `showsCloseButton: false`）；
   - 叠卡的 `+N` 弹出列表顶部也新增实时搜索过滤框。
3. **Quick Capture 极速速记**：
   - 移植 Noty `QuickCapture.swift`：全局快捷键（默认 `⇧⌘Space`，独立注册、可改绑可清空）、右键便签按钮「极速速记…」、菜单栏「🧰 工具 → 极速速记…」触发；**不在小猫工具栏多占新按钮**；
   - 弹出 460×150 pt 纸感非激活浮框（窗口层级 `popUpMenuWindow + 2`，唤出前先收起打开中的叠卡，不调用 `NSApp.activate()` 防止前台 App 焦点环闪烁；保留 350ms 连发防抖与 `windowDidResignKey` 350ms 宽限期）；
   - **中文/日文输入法安全**：`↩` 保存与 `Esc` 取消必须检查当前 `NSTextView.hasMarkedText() != true`，拼音组合期间绝不误提交或误取消；
   - 顶栏彩色圆点（`⌘1` 新建，`⌘2`–`⌘9` 追加到对应活跃便签末尾）实时切换浮框纸色预览目标便签（新建预览使用 `defaultColorIndex`），响应式跟随 `StickyNotesDisplayPrefs` 的字体与字号；
   - 遵循 OBS / 全屏自动隐藏 / 休眠 / 停用工具门控（`environmentHidden` 时禁止弹出并关闭已开浮框）。
4. **内嵌图片（粘贴 / 拖入 / 插入 / 缩放 / 孤儿清理）**：
   - 移植 Noty `ImageStore.swift` 与 `NoteImages.swift`（实例级封装 `StickyImageStore`，按 `storageDir` 隔离存放在 `<storageDir>/images/`，**仅在真正写入时懒创建目录**）；
   - **基础 Edit 菜单补齐**：在 `AppDelegate.applicationDidFinishLaunching` 为 `.accessory` 应用安装最小 `NSApp.mainMenu` Edit 子菜单（`undo:`/`redo:`/`cut:`/`copy:`/`paste:`/`selectAll:`，不显示菜单栏），保证全应用 `⌘V`/`⌘C`/`⌘X`/`⌘Z`/`⇧⌘Z`/`⌘A` 正常派发；
   - `TaskTextView` 注册拖拽类型 `[.fileURL, .tiff, .png]` 并覆写 `validateUserInterfaceItem(_:)`（在 `isRichText = false` 下剪贴板含图时允许 `paste:`），支持 `⌘V` 粘贴截图、Finder 拖入图片、右键「插入图片…」；
   - **模态文件面板协调**：右键「插入图片…」弹出 `NSOpenPanel` 前，暂停叠卡的 `localClick` / `resignObserver` 并将 `deckPanel` 临时降到 `.modalPanel` 以下，防止点击文件选择框时销毁叠卡或被叠卡遮挡；
   - 正文保存单行 token：`![image](noty-img://<UUID>)` 或带宽度 `![image|300](noty-img://<UUID>)`；
   - **渲染与开关解耦**：`EditorStyleEngine.apply` 在 `if markdownEnabled` **之前**无条件对图片 token 施加 `.notyHidden`（关闭 Markdown 排版后内嵌图片依然正常显示、不露裸链接），并让 `link` 正则跳过与图片 token 重叠的区间；
   - `ImageLineLayoutDelegate` 撑开行高，`NoteImageOverlayManager` 支持点击选中框 + 角点/边点拖拽缩放（实时显示 `宽 × 高` 角标并写回 token）、方向键跨图移动、退格整图可撤销删除、图片右键菜单（复制图片 / 在预览中打开 / 删除，全部文案 `L(zh, en, ru)`）；
   - > **默认范围决策**：本轮保留粘贴、拖入、插入、等比拖拽缩放、复制、预览打开与删除，**暂不移植图片裁剪工具栏**（裁剪 UI 在 Noty 中占 400+ 行且含硬编码文案，收益低）。
   - `StickyNote.derivedTitle`、`preview` 与 `StickyNotePreviewCard` 自动剥离 `noty-img://` token；
   - **安全孤儿清理**：仅在 `notes.json` **成功解析**后的 `loadIfNeeded()`，以及 `commitPendingDelete()` / `deletePermanently()` 时清理孤儿图片（**损坏回退空库时绝不执行孤儿清理，防止误删用户图片**）；清理保留集合为所有 `notes`（活跃 + 归档）与 `pendingUndo?.note` 的引用并集；超过 `2048px` 的粘贴大图自动等比缩放后存 PNG。
5. **字体 / 字号 / Markdown 总开关配置**：
   - 新增共享响应式偏好对象 `StickyNotesDisplayPrefs`（持久化于 `UserDefaults`，默认字号 `13.5`，范围 `10.0...24.0`，步进 `1.5`；默认字体 `""` 系统字体；默认 `markdownEnabled = true`）；
   - 移植 Noty 精选 9 种字体（System、Noteworthy、Bradley Hand、Marker Felt、Chalkboard、Avenir Next、New York、Georgia、Menlo，按本机已安装过滤）；
   - 编辑区支持 `⌃+`（`⌃=`）/`⌃-` 实时增减字号；设置页「工具 → 便签」修改字体/字号/Markdown 时**直接更新 `StickyNotesDisplayPrefs.shared`，不触发 `ToolRegistry.reload()`**（避免调字号时把打开的叠卡关掉）。
6. **卡内全套快捷键（严格区分焦点，绝不误伤输入框）**：
   - 在 `TaskTextView` 中：
     - **编辑区独占**（仅当 `window?.firstResponder === self` 时生效，防止在标题框/查找框/全部便签搜索框按 `⌘⌫` 删掉整张便签）：`⌘B`（粗体）、`⌘I`（斜体）、`⌘E`（行内代码）、`⌘L`（链接）、`⌘T`（切换待办行）、`⌘⌫`（软删除 + 10s 撤销）；
     - **卡片级**（精确匹配修饰键掩码，绝不劫持 `⌘A` 全选）：`⌘F`（页内查找）、`⌘.`（循环换色）、`⌘P`（钉住/取消，归档卡禁用）、`⌘N`（新建）、`⇧⌘A`（归档，归档卡禁用）、`⌥⌘A`（打开全部便签与归档窗口）、`⌘W`（关闭当前卡/叠卡）；
     - **Control 字号缩放**：`⌃=`/`⌃+` 与 `⌃-` 在 `TaskTextView.keyDown(with:)` 中处理（因纯 Control 组合在无菜单项时走 `keyDown` 而非 `performKeyEquivalent`）；
     - **`Esc` 窗口隔离**：叠卡的 `Esc` 监听必须校验 `event.window === self.deckPanel`（不抢 `LibraryWindow`/`QuickCapture` 的 `Esc`）；`PinnedNotePanel` 也补齐 `Esc`（先退出输入法 → 再关查找栏 → 再关钉住浮窗）。
7. **瓦片拖拽排序 + 瓦片右键菜单**：
   - `StickyNotesStore` 新增 `reorderActive(fromID:toID:)`（重写活跃便签 `order` 并原子保存）；
   - `StickyShingleTab` 改用 `.onTapGesture` + `DragGesture`（避免 SwiftUI `Button` 与拖拽手势冲突），支持上下拖动瓦片重排顺序（拖动开始时立即取消悬停预览计时器）；
   - 瓦片右键 `.contextMenu` 提供：「钉在屏幕上 / 取消钉住」、「归档」、「切换颜色（8 色子菜单）」、「删除（可撤销）」。
8. **钉住卡片完整顶栏（紧凑适配 `280 pt` 最小宽）**：
   - 去掉 `PinnedNoteView` 重复的 `dragBar`，直接复用 `StickyNoteCardView(showsHeader: true, isDraggableHeader: true, showsSpine: false, showsShadow: false)`：顶栏非交互空白与标题边缘支持 `WindowDragGesture()` 拖动，同时具备可编辑自定义标题、动态保存状态（低布局优先级防挤占标题）、段落方向菜单、待办切换、搜索、`📌` 取消钉住与关闭按钮；
   - 紧凑优化 `StickyNoteCardView.footer`（左右 `10 pt` 边距、`13 pt` 色点间距 `4 pt`、`20×19` 动作按钮，总宽 `≤ 274 pt`），确保在 `PinnedNotePanel` 最小宽度 `280 pt` 下 8 色点 + 归档/全部/新建/删除/关闭全部完整显示、零溢出。
9. **RTL / LTR / Auto 段落方向菜单**：
   - 复刻 Noty `NoteTextDirectionMenu` 放到卡片顶栏（叠卡、钉住卡、全部便签窗一致），直接绑定 `StickyNotesStore.setTextDirection(id:direction:)`。
10. **修复 v1 两个体验瑕疵**：
    - **悬停预览卡不再被遮挡且不拦截点击**：把 `StickyNotePreviewCard` 提升到 `StickyNotesDeckView` 最顶层 `ZStack`（渲染在 `StickyNoteCardView` 之后），加 `220ms` 防抖，施加 `.allowsHitTesting(false)`（不挡下方瓦片点击与悬停），并剥离正文中的 `noty-img://` token；
    - **动态保存状态指示**：`StickyNotesStore` 暴露 `@Published private(set) var isSaving: Bool`（同步到主线程异步更新，避免在 SwiftUI `.onDisappear` 视图更新期触发发布警告），顶栏动态显示「正在保存… / 刚刚保存 / N 分钟前」。

## 3. 非目标（v2 仍不做）

- Windows / Linux 实现（保持 `notes.json` 与 `<storageDir>/images/` 跨端可移植，在 `docs/PRODUCT_PROGRESS.md` 同步待办）。
- 屏幕边缘常驻药丸 / 贴边自动展开 / 空闲自动收回。
- 图片裁剪编辑器、iCloud Drive 同步、SQLite + AES-GCM 加密、`noty://` URL Scheme、Sparkle 更新、`.stickies` 导入导出。
- macOS 11–14 上的便签功能（继续通过 `@available(macOS 15.0, *)` 门控）。

## 4. 关键架构决策与边界

### 4.1 生命周期与 `ToolRegistry.reload()` 安全

- 孤儿图片清理直接由 `StickyNotesStore` 自身调用 `imageStore.removeOrphans(keeping: referencedImageIDs())`（不通过指向易被 `reload()` 释放的 `StickyNotesTool` 的闭包）；
- `StickyNotesLibraryWindow` 与 `PinnedNoteManager` 均按规范化后的 `storageDir` 缓存，彼此通过 `PinnedNoteManager.shared(for: store.storageDir)` 交互，避免重载工具配置导致悬空回调；
- `StickyNotesTool.openLibrary` 与 `toggleQuickCapture` 均须先调用 `ensureStore()`（同时拉起 `StickyUndoToastController`），确保即使从未打开过叠卡，在全部便签窗或钉住卡删除便签也能弹出 10 秒撤销条。

### 4.2 Quick Capture 全局快捷键复用现有 Carbon 机制

- 命名空间键：`StickyNotesHotKeys.quickCaptureBindingID(for: toolID)` = `"\(toolID)#quickCapture"`；
- 默认快捷键：`KeyComboValidator.defaultQuickCaptureCombo` = `⇧⌘Space`（`keyCode: 49`, `cmdKey | shiftKey`），由独立一次性标记 `KuroCat.ToolHotkeysQuickCaptureSeeded` 种子化；
- **文件名 ID 冲突兜底**：因文件名派生的 `id` 允许包含 `#`，`HotKeyManager.onTrigger` 优先匹配字面 `tool.id == id`，仅当无字面工具匹配时再解析 `#quickCapture` 后缀路由到 `StickyNotesTool.toggleQuickCapture()`；
- 触发门控：必须同时满足 `toolsEnabled`、`!ToolMenuPresenter.isTracking`、`!isPresentingModalAlert`、工具已启用且未隐藏、以及 `!environmentHidden`（OBS/全屏自动隐藏/休眠时不弹出）；
- 设置页中，便签的两个 `ShortcutRecorderView` 宽度均统一为 `150 pt`（与 `FileMenuTool` 对齐，完整显示 `"⇧⌘Space"` 与提示文案），「恢复默认」按钮也必须经过跨所有工具 ID + `#quickCapture` ID 的冲突检查。

### 4.3 文件组织

新增文件（同步加入 `build.sh` 与 `scripts/check-tools.sh`）：
- `Sources/Tools/StickyNotesImages.swift`（改编自 `noty` `ImageStore.swift` + `NoteImages.swift`：macOS 11+ 的 `StickyImageTokenParser` / `StickyImageStore` / `StickyImagePasteboard` / `NoteImageMetrics` / `ImageLineLayoutDelegate` + `@available(macOS 15.0, *)` 的 `NoteImageOverlayManager` 与缩放手柄）
- `Sources/Tools/StickyNotesExtras.swift`（改编自 `noty` `UndoToast.swift` + `QuickCapture.swift` + `LibraryWindow.swift`，全部 `@available(macOS 15.0, *)`：`StickyUndoToastController`、`StickyQuickCaptureController`、`StickyNotesLibraryWindow`）

修改文件：
- `Sources/Tools/ToolModel.swift`：`ToolPreferences` 新增字体/字号/Markdown 存取（向后兼容）。
- `Sources/Tools/HotKeyManager.swift`：`StickyNotesHotKeys`、`defaultQuickCaptureCombo`（`⇧⌘Space`）、`seedDefaultQuickCaptureIfNeeded`。
- `Sources/Tools/StickyNotesCore.swift`：`StickyNote.archived` 向后兼容解码、图片 token 剥离、`StickyNotesDisplayPrefs` + 9 字体列表、`lazy var imageStore`、`activeNotes`/`archivedNotes`、`setArchived`、`reorderActive`、`softDelete`/`undoDelete`/`commitPendingDelete`/`deletePermanently`、`isSaving`、`referencedImageIDs`。
- `Sources/Tools/StickyNotesMarkdown.swift`：无条件隐藏图片 token 且 `link` 正则避开图片 token。
- `Sources/Tools/StickyNotesEditor.swift`：`StickyNoteTextView` 接入 `imageStore` 与 `fontName`（进入 `styleToken`）、`TaskTextView` 拖拽/粘贴/右键插图（含模态面板暂停监听回调）与全套焦点安全快捷键、`StickyNoteTextDirectionMenu`、动态保存状态、`isDraggableHeader`、`showsCloseButton`、紧凑底栏。
- `Sources/Tools/StickyNotesUI.swift`：顶层 `ZStack` 非遮挡预览卡（`.allowsHitTesting(false)` + 剥离图片 token）、`StickyShingleTab` 拖拽排序与右键菜单、`+N` 搜索框、`PinnedNoteView` 完整顶栏 + `Esc` 关闭。
- `Sources/Tools/StickyNotesTool.swift`：集成 UndoToast / QuickCapture / LibraryWindow、`activeNotes` 全量替换、`UndoToast` 点击豁免、`NSOpenPanel` 模态期挂起监听与降层、`Esc` 严格限定 `deckPanel`、`OBS`/全屏联动。
- `Sources/Tools/ToolRailController.swift`：便签按钮右键菜单（强转 `StickyNotesTool`）新增「极速速记…」「全部便签与归档…」。
- `Sources/OverlayWindow.swift`：设置「工具 → 便签」页扩充字体/字号/Markdown（直接写 `StickyNotesDisplayPrefs.shared` 不重载 `ToolRegistry`）、统一 `150 pt` 宽的两个快捷键录制框 + 冲突校验的恢复默认、打开「全部便签与归档」按钮。
- `Sources/AppDelegate.swift`：安装 `.accessory` 最小 `NSApp.mainMenu` Edit 菜单（修复全应用 `⌘V`/`⌘C`/`⌘X`/`⌘Z`/`⌘A`）、注册并路由 `#quickCapture` 快捷键（含字面 ID 优先与环境门控）、注入 `LibraryWindow` 窗口层级闭包、菜单栏「🧰 工具」新增「极速速记…」与「全部便签与归档…」、`toolRail.isUIActiveProvider` 纳入 `isLibraryVisible || isQuickCaptureVisible`。
- `build.sh`、`scripts/check-tools.sh`、`tests/tools/main.swift`、`THIRD_PARTY_NOTICES.md`、`docs/tools-module.md`、`docs/PRODUCT_PROGRESS.md`。

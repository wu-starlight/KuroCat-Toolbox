# KuroCat 剪贴板工具 Maccy 2.x 完整对齐设计

- 日期：2026-12-02
- 状态：待批准
- 范围：`Sources/Tools/ClipboardCore.swift`、`ClipboardMonitor.swift`、`ClipboardState.swift`、`ClipboardUI.swift`、`ClipboardTool.swift`、`ToolModel.swift`、`Sources/OverlayWindow.swift`、`tests/tools/main.swift`、`docs/tools-module.md`、`docs/PRODUCT_PROGRESS.md`
- 平台：macOS 14.0+（主程序仍为 macOS 11.0+ Universal；剪贴板类型全部 `@available(macOS 14.0, *)`）
- 参考：`/tmp/maccy-ref`（MIT，Maccy 2.x）
- 基线设计：`docs/superpowers/specs/2026-11-30-clipboard-tool-design.md`

## 意图

把已经实现的 macOS 剪贴板工具补齐到 Maccy 2.x 的日常可用体验：修掉会丢历史、丢键盘操作、预览画错边等真实缺陷，并补上用户在 Maccy 里已经习惯的悬停选中、自动预览、快捷键徽章、窗口缩放、长文本预览、来源应用、通用剪贴板和设置项。要求零第三方依赖、保持 `.nonactivatingPanel`、默认只复制、可选自动粘贴、三语文案。

## 目标

1. 复制带动态 UTI（`dyn.*`、`com.apple.webarchive`、`com.microsoft.ole.source.*`）的内容不再整条丢失。
2. 鼠标悬停行会选中，并且不会在 `↑↓` 键盘导航后被静止光标抢回；浮窗打开且有选中项时自动展开预览，手动关闭后在本次打开周期内不再自动弹回。
3. `⌃Space` / `⌥Space` 能切换预览。
4. 预览在左侧展开时 UI 顺序与窗口几何一致，顶栏图标方向正确。
5. `⌥1`–`⌥9`、`⌥⇧1`–`⌥⇧9`、`⌘⇧1`–`⌘⇧9` 与符号置顶键都按合法动作矩阵触发，且不吞掉 `⌘A/⌘C/⌘V/⌘Z` 等编辑键。
6. `history.json` 损坏备份时 Toast 不再静默丢失。
7. 行右侧显示完整快捷键徽章、置顶图标，并随实时按住的 `⌥/⇧` 动态变化。
8. 浮窗可拖拽缩放并持久化，最小尺寸受保护；搜索过滤时平滑缩高/恢复。
9. 长文本（≥1000 UTF-8 字节）预览改用 `NSTextView`。
10. 预览来源显示应用名称与 11×11 图标。
11. 搜索输入 150ms 防抖；补 `⌃H` / `⌃W`。
12. Handoff 通用剪贴板图片能被读取、预览和 OCR。
13. 设置页补齐排序方式、置顶位置、清空确认抑制。

## 非目标

- 不移植 Maccy 的 PasteStack、多选、拖拽排序、iCloud 同步、菜单栏模式、Sauce/KeyboardShortcuts 依赖。
- 不改 Windows / Linux（暂无剪贴板工具原生壳）。
- 不改 `shared/rig.json`、渲染器红线、自动更新校验。
- 不新增第三方包、`Package.swift`、`.xcodeproj`、Swift 宏。
- 不改变“默认只复制、可选自动粘贴”的权限模型，不调用 `NSApp.activate()`。
- 不做列表/预览分隔条拖拽，不新增预览宽度拖动控件（继续使用现有偏好值）。
- 不扩展 Scheme-3 动作矩阵，`⌘⇧` 的合法性继续由 `pasteByDefault` 决定。

## 方案选择

用户已经给出逐项修复方案，并指定以 Maccy 参考实现为准，因此不存在需要用户在多种架构间选择的空间。这里是“按指定方案实现”，不是重新设计架构。

- **采用：在现有 SwiftUI + AppKit 结构上逐项补齐**，纯逻辑抽到 `ClipboardCore` / `ClipboardState` / `ClipboardUI` 的可测函数，UI/窗口行为留在对应文件。
- **否决：整包替换成 Maccy 源码**。会引入 Sauce、KeyboardShortcuts、Default、Logging、SwiftData/Observation 等依赖和 macOS 15 假设，违反零依赖与 macOS 11 Universal 约束。
- **否决：只修 Bug、不做体验对齐**。与用户“一次性补齐 7 项核心交互”的要求冲突。

## 设计决定（我做的调用，可被纠正）

1. **快速选择的合法性在模型层判断。** `ClipboardKeyChord.match` 只负责把 `⌘/⌥/⌥⇧/⌘⇧ + 数字/符号/字母` 识别成 `.quickSelect`；是否真的触发由 `ClipboardPopupViewModel`（持有 `pasteByDefault`）用 `ClipboardItemAction.resolve` 判断，`unknown` 时返回未处理，避免吞键。这样不会把 `pasteByDefault` 塞进纯匹配函数。
2. **悬停选中用“指针真的移动过”判定。** 键盘导航时记录 `isKeyboardNavigating = true`；行的 `.onContinuousHover(.active)` 只有在屏幕坐标与上次记录不同时才清除键盘态并选中。静止光标不会在滚动后抢走选中。
3. **自动预览的抑制是会话级的。** `ClipboardSlideoutController` 增加 `autoOpenSuppressed`；手动关闭预览置 true，手动打开置 false；浮窗打开/重新聚焦时重置。自动展开固定延迟 `1.0s`。
4. **顶栏图标表示预览实际出现的一侧。** `.right` 用 `sidebar.right`，`.left` 用 `sidebar.left`；关闭时默认按 `.right` 展示，展开后按实际 placement 更新。
5. **清空确认抑制放在 `ToolPreferences`，设置页提供复位开关。** 确认条上的“不再提示”勾选会持久化；设置页同一开关可重新打开确认。多工具按 tool id 独立。
6. **通用剪贴板按 Maccy 的最小兼容集处理。** 识别 `com.apple.is-remote-clipboard`；仅当 file URL 扩展名为 `jpeg` 时把该文件当图片读取；通用剪贴板文本存在时 `fileURLs` 返回空，避免把 Handoff 文本显示成文件路径。
7. **搜索缩高保持顶部 `maxY` 锚定。** 仅在非 live-resize 时调整；目标高度 `clamp(118 + 可见行数 × 26, 220, 已存高度)`；搜索清空后恢复 `panelSize()` 计算出的高度（仍受当前行数封顶），而不是无条件恢复原始 `storedHeight`。
8. **长文本阈值固定 1000 字节。** 以 `previewText.utf8.count >= 1_000` 为准，和 Maccy 一致。
9. **不扩展 Scheme-3 动作矩阵。** `⌘⇧` 是否合法由 `ClipboardItemAction.resolve` 按当前 `pasteByDefault` 决定：默认复制模式下 `⌘⇧` 仍为 `.unknown`（纯文本变体是 `⌥⇧`），自动粘贴模式下 `⌘⇧` 才是纯文本粘贴、`⌥⇧` 是去格式复制。匹配器只负责识别四类组合，模型负责拒绝非法组合且不吞键。
10. **置顶键优先于系统编辑快捷键。** 当 `⌘C/⌘X/⌘B/⌘I/⌘U` 恰好命中一条置顶项时按快速选择处理并吞掉事件；只有“未命中任何置顶项或 1–9 项”时才放行给搜索框（与规格的 consume 规则和 Maccy 一致）。不预留、不移除、不迁移现有置顶字母。
11. **通用剪贴板图片按需读取，不落 blob 快照。** `hasImage` 在存在通用剪贴板 JPEG file URL 时也为 true；`imageData` 惰性 `Data(contentsOf:)` 读取，缩略图/预览/OCR 复用该路径。文件被 Handoff 清理后预览会失效，这是与 Maccy 一致的取舍；不改变存储格式、去重和写回路径。
12. **悬停选中不滚动列表。** 模型区分 `selectionScrollTarget`（仅键盘导航设置）与 `selectedID`；行视图只对 `selectionScrollTarget` 执行 `scrollTo`，悬停选中只更新高亮，避免光标下的行被重新居中后点错。
13. **分隔条拖拽不在本次范围。** 预览宽度继续使用现有 `clipboardPreviewWidth` 偏好；本次只做整窗拖拽缩放与持久化。
14. **搜索缩高只在搜索激活时生效。** 新条目到达、预览展开、暂停横幅出现都不触发高度调整；live resize 期间也不调整。


## 各部分设计

### 1. 粘贴板过滤（Bug 1）

- `ClipboardPasteboardFilter.shouldIgnore(types:)` 只保留两条拒绝：`types.isDisjoint(with: supportedTypes)` 或 `!types.isDisjoint(with: defaultIgnoredTypes)`；删除 `!isPersistable` 的整条拒绝。
- `sanitizedTypes` 继续按 `isPersistable` 剔除单个 flavor，保留同条中的 `.string/.html/.rtf/.png` 等。
- 回归：`[.string, .safariWebArchive, dyn.*]` 不忽略且清洗后保留 `.string`；仅 `[.safariWebArchive]` 忽略。

### 2. 悬停选中与自动预览（Bug 2）

- `ClipboardPopupViewModel` 增加 `isKeyboardNavigating`、`lastPointerLocation`、`hoverSelect(id:screenPoint:)`；`moveSelection` 置键盘态并写入 `selectionScrollTarget`。
- 行视图用 `.onContinuousHover`：指针位置变化时清除键盘态并选中当前行；只对 `selectionScrollTarget` 执行 `scrollTo`，悬停选中不滚动。
- `ClipboardSlideoutController` 增加 `autoOpenSuppressed`、`manualToggle()`、`resetAutoOpenSuppression()`、`shouldAutoOpen`；`scheduleAutoOpen` 在抑制/已打开时直接返回。
- `ClipboardTool.openPanel` 后重置抑制；`selectedID` 变化、浮窗刚打开且存在选中项时调用 `scheduleAutoOpen(delay: 1.0)`；窗口关闭、开始 live resize、手动关闭预览时取消。
- 纯逻辑 `ClipboardHoverSelection`（是否接管选中）与抑制状态可测。

### 3. 预览快捷键（Bug 3）

- `ClipboardKeyChord.match` 增加：`keyCode == 49 && flags == .control` 或 `flags == .option` → `.togglePreview`。
- 现有 `⌃U`（keyCode 32）清空搜索不受影响。
- 单测覆盖 `⌃Space`、`⌥Space`。

### 4. 左侧预览布局（Bug 4）

- `ClipboardContentView` 在 `slideout.isOpen` 时按 `placement` 排列：`.left` = 预览 + Divider + 列表；`.right` = 列表 + Divider + 预览。
- 顶栏图标抽成 `ClipboardSlideoutIcon.systemName(isOpen:placement:)`，`.right` → `sidebar.right`，`.left` → `sidebar.left`；单测覆盖。

### 5. 快速选择键（Bug 5）

- 新增 `ClipboardQuickKey`：ANSI 数字 keyCode（18,19,20,21,23,22,26,28,25 → `1`–`9`）与符号 keyCode（`[`=33, `]`=30, `;`=41, `'`=39, `.`=47, `/`=44, `-`=27, `=`=24, `\`=42）到基准字符的映射；Shift 改变字符时仍按 keyCode 取基准。
- `match` 允许 `.command`、`.option`、`[.option,.shift]`、`[.command,.shift]` 四种组合命中数字/符号/字母置顶键。
- `ClipboardPopupViewModel` 保存 `pasteByDefault`；`handleKeyChord(.quickSelect)` 在找到条目后检查 `ClipboardItemAction.resolve`，`unknown` 返回 `false`，事件不被 `ClipboardKeyInterception` 吞掉。默认复制模式下 `⌘⇧` 不会触发；自动粘贴模式下才触发纯文本粘贴。置顶键命中时优先于系统编辑快捷键（不预留字母）。
- 纯逻辑 `ClipboardQuickSelect` 覆盖“是否消费”：条目存在且动作合法才消费。

### 6. Store Toast（Bug 6）

- `ClipboardStore` 从单一 `onToast` 改为多播：`addToastHandler(_:) -> UUID` / `removeToastHandler(_:)`；保留内部 `emitToast`。
- `ClipboardTool` 在 `init` 注册 store toast handler，`deinit` 注销；`openPanel` 不再依赖绑定顺序。
- `ClipboardMonitor` 的 toast 同样改为多播或至少在工具创建时绑定，避免面板未打开时丢失；（实现时按同一模式处理）。
- 单测：两个 handler 都收到损坏提示；移除后不再收到。

### 7. 行徽章与置顶视觉（体验 1）

- `ClipboardPopupViewModel` 保存 `pasteByDefault`。
- `ClipboardShortcutBadge.symbols(key:modifiers:pasteByDefault:)`：空修饰键或非法组合退回基础 `⌘`；合法时按 `⌃⌥⌘⇧` 顺序输出符号；单测覆盖 `1`、`⌥1`、`⌥⇧1`、`⌘⇧1`（仅自动粘贴模式合法，复制模式回退 `⌘`）、非法 `⌃1` 回退、符号键 `[`。
- 行视图右侧显示徽章；置顶行在徽章旁显示 `pin.fill` 小图标，并保留置顶字母/符号键。

### 8. 缩放与搜索缩高（体验 2）

- `ClipboardFloatingPanel` 实现 `windowWillResize` / `windowWillStartLiveResize` / `windowDidResize` / `windowDidEndLiveResize`，通过闭包把事件交给 `ClipboardTool`。
- 最小尺寸：主内容宽 `≥280`，展开预览时再加预览宽；高 `≥220`。`windowWillResize` 直接 clamp。
- 缩放结束：主列表宽 = 面板宽 −（预览打开时的预览宽），高 = 面板高，写回 `ToolPreferences.setClipboardWindowSize`。
- live resize 开始取消自动预览计时器。
- 搜索缩高：模型发布 `visibleItemCount`；仅在 `searchQuery` 非空且非 live-resize 时调整面板，保持 `maxY` 不动，目标高度 `clamp(118 + rows×26, 220, storedHeight)`；搜索清空后恢复 `panelSize()` 计算高度（当前行数封顶）。新条目到达、预览展开、暂停横幅都不触发高度调整。
- 预览宽度保持固定偏好（`clipboardPreviewWidth`），本次不做列表/预览分隔条拖拽。
- 纯逻辑 `ClipboardPanelLayout.resizedPanelSize`、`searchHeight` 可测。

### 9. 长文本预览（体验 3）

- `ClipboardUI.swift` 新增 `ClipboardLargeTextView: NSViewRepresentable`：`NSScrollView + NSTextView`，只读、可选择复制、自动换行、垂直滚动、宽度跟随。
- `ClipboardPreview.usesLargeText(_:)` 以 UTF-8 字节数 ≥1000 判断；短文本继续 SwiftUI `Text`。

### 10. 来源应用（体验 4）

- `ClipboardApplicationIconCache` 增加 `name(for:)`：`NSWorkspace.urlForApplication` → `FileManager.displayName(atPath:)`，失败回退 Bundle ID。
- 预览元数据“来源”行显示 11×11 图标 + 名称。

### 11. 搜索防抖与 `⌃H/⌃W`（体验 5）

- `ClipboardPopupViewModel` 的搜索改为 150ms 防抖；空查询立即刷新；提供 `flushPendingSearch()` 供测试同步。
- 新 chord：`.deleteSearchCharacter`（`⌃H`，keyCode 4）、`.deleteLastWordFromSearch`（`⌃W`，keyCode 13），按 Maccy 语义删除最后一个字符/最后一个空格分隔词。
- 保持 IME `hasMarkedText()` 时不拦截。

### 12. 通用剪贴板（体验 6）

- 新增 `com.apple.is-remote-clipboard` 常量。
- `ClipboardHistoryItem`：`isUniversalClipboard`、`universalClipboardImageURL`（首个 `.jpeg` file URL）、`universalClipboardText`。
- `hasImage` 在存在通用剪贴板 JPEG file URL 时返回 true；`imageData` 在无图片 record 时惰性 `Data(contentsOf:)` 读取该 JPEG；`fileURLs` 在通用剪贴板文本存在时返回空；缩略图/预览/OCR 复用现有 `imageData` 路径自动生效。不做 blob 快照，文件被 Handoff 清理后预览失效（与 Maccy 一致）。

### 13. 设置与清空确认（体验 7）

- `ToolPreferences.Overrides` 新增 `clipboardSortBy`、`clipboardPinTo`、`clipboardSuppressClearAlert`，解码用 `try? decodeIfPresent ?? [:]` 保持旧配置兼容；提供 getter/setter。
- `ClipboardTool` 暴露 `effectiveSortBy`、`effectivePinTo`、`suppressClearAlert`；打开面板时写入模型。
- 设置页「工具 → 剪贴板」新增：排序方式（最近复制/首次复制/复制次数）、置顶位置（顶部/底部）、清空时不再提示开关。
- 确认条新增“不再提示”勾选；确认清空时若勾选则持久化。抑制开启时 `.clearUnpinned/.clearAll` 直接执行，不弹确认条。
- 单测覆盖 Overrides 旧配置解码、新 setter/getter、抑制时直接清空。

## 测试策略

- 纯逻辑测试全部进 `tests/tools/main.swift`：过滤、chord 匹配、快速选择消费、悬停选中判定、预览占位图标、徽章符号、窗口几何、搜索阈值、防抖可测入口、通用剪贴板图片、prefs 兼容。
- UI/窗口行为（缩放手感、自动预览动画、LargeTextView 滚动、设置页控件）由 `./build.sh` 通过 + 手动冒烟确认。
- 强制校验：

```bash
bash scripts/check-tools.sh
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
./build.sh
```

## 风险与回退

- **最大风险**：体验 2（窗口缩放/搜索缩高）和体验 1（动态徽章）牵涉 SwiftUI 与 AppKit 的尺寸/焦点协作，容易出现抖动或与预览宽度的双重累加。缓解：所有几何计算抽纯函数并测试；缩放结束减去当前预览宽；搜索缩高仅在非 live-resize 时执行。
- **快速选择吞键风险**：模型层 `unknown` 时返回未处理，并由单测锁定 `⌘A/⌘C/⌘V/⌘Z` 不被消费。
- **通用剪贴板**：只支持 Maccy 的 JPEG file URL 形态，其他 Handoff 形态按现有文本/图片路径处理。
- 回退：每项独立提交；如某项回归可直接 revert 对应提交，不影响其他条目。

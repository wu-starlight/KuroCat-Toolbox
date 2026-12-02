# 便签新建颜色循环 + 展开态标题输入框 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新建便签自动沿 8 色盘取列表上一条颜色的下一个，彻底移除默认颜色配置；展开态标题显示为可见输入框。

**Architecture:** 颜色决策集中到 `StickyNotesStore.nextNoteColorIndex`（基于 `activeNotes.first`），所有创建入口改为无参 `create()`；随后删除 `defaultColor` 的配置、偏好与设置 UI；最后只改 `StickyNoteCardView.header` 的标题容器外观。

**Tech Stack:** Swift 5 / AppKit / SwiftUI；测试为 `tests/tools/main.swift` 自建断言，由 `scripts/check-tools.sh` 编译运行。

**Spec:** `docs/superpowers/specs/2026-12-02-sticky-note-color-cycle-and-title-input-design.md`

## Global Constraints

- 便签工具仅 macOS；不改 Windows / Linux。
- 8 色顺序固定为 `lemon → peach → rose → lilac → sky → mint → sand → slate`，空列表从 `lemon`（索引 0）开始。
- 不改 `notes.json` 的 `color` 整数字段格式；不迁移已有便签颜色。
- 旧配置中的 `defaultColor` 键必须被静默忽略，不得导致解码失败或重置其他设置。
- 顶栏总高保持 32pt；标题框仅在展开态出现，收起窄条保持纯文字。
- 提交前运行 `bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`bash scripts/check-tools.sh`、`./build.sh`。

## Review Focus

- 极速速记浮框的“新便签”颜色圆点必须与真正创建出的颜色一致（使用 `store.nextNoteColorIndex`，不能保留旧的默认色）。
- 空库、全部便签已归档、删除最后一张后的空白占位都必须安全回退到 `lemon`，不能出现负索引或崩溃。
- 旧 `notes.json`、含 `defaultColor` 的旧 `sticky-notes.json`、含 `defaultColor` 的旧 `ToolOverrides` 都必须继续解码且不丢其他字段。
- 拖拽排序后新建便签的颜色必须跟随当前列表顶部，而不是创建历史。
- 长标题 / 中文 / emoji 下展开态标题框不得挤压保存状态与右侧图标；归档只读详情中的标题框应禁用。

---

### Task 1: 颜色循环与所有创建入口

**Files:**
- Modify: `Sources/Tools/StickyNotesCore.swift:489-531`（Options）、`Sources/Tools/StickyNotesCore.swift` 中 `activeNotes` 之后（新增属性）、`create`、`softDelete`、`makeBlankNote`
- Modify: `Sources/Tools/StickyNotesTool.swift:51-66, 100, 145, 168-179, 189, 202, 214, 284`
- Modify: `Sources/Tools/StickyNotesUI.swift:183, 798, 818`
- Modify: `Sources/Tools/StickyNotesExtras.swift:15-38, 225-285, 315-335, 470-525, 630-635, 785-790, 820-827`
- Test: `tests/tools/main.swift`（便签颜色循环、quick capture、options 断言）

**Interfaces:**
- Produces: `StickyNotesStore.nextNoteColorIndex: Int`
- Produces: `StickyNotesStore.create() -> StickyNote`（无参数）
- Produces: `StickyNotesStore.softDelete(id:undoWindow:ensureNonEmptyDeck:)`
- Produces: `StickyQuickCaptureLogic.apply(text:intoTargetID:store:)`
- Produces: `StickyNotesStore.nextNoteColorIndex` 供 `StickyCaptureView` 预览
- Produces: `StickyNotesOptions(storageDir:maxVisibleTabs:)`（无颜色字段）

- [ ] **Step 1: 写颜色循环失败测试**

在 `tests/tools/main.swift` 的 `if #available(macOS 15.0, *)` 便签区块内、空白便签清理用例之后加入：

```swift
// New notes continue the palette from the note at the top of the list.
do {
    let dir = makeTempDir("sticky-color-cycle")
    let store = StickyNotesStore(storageDir: dir)
    store.loadIfNeeded()

    check(store.nextNoteColorIndex == 0, "empty store previews lemon")
    let first = store.create()
    check(first.color == 0, "first note starts on lemon")
    check(store.nextNoteColorIndex == 1, "next colour follows the top note")
    let second = store.create()
    check(second.color == 1, "second note takes the next colour")
    let third = store.create()
    check(third.color == 2, "third note continues the cycle")

    for _ in 0..<5 { _ = store.create() }  // 3, 4, 5, 6, 7
    let wrapped = store.create()
    check(wrapped.color == 0, "colour cycle wraps from slate to lemon")
}
```

```swift
// The top note's current colour decides the next one.
do {
    let dir = makeTempDir("sticky-color-top")
    let store = StickyNotesStore(storageDir: dir)
    store.loadIfNeeded()
    _ = store.create()
    let top = store.create()
    store.setColor(id: top.id, color: 5)
    check(store.create().color == 6, "manual top colour decides the next colour")

    let archivedTop = store.create()
    store.setArchived(true, id: archivedTop.id)
    check(store.create().color == 7, "archived note is skipped and the new top decides")
}
```

```swift
// Drag reorder changes which note is “previous”.
do {
    let dir = makeTempDir("sticky-color-reorder")
    let store = StickyNotesStore(storageDir: dir)
    store.loadIfNeeded()
    let a = store.create()
    let b = store.create()
    let c = store.create()  // list is [c, b, a]
    store.reorderActive(fromID: a.id, toID: c.id)  // list is [a, c, b]
    check(store.create().color == 1, "reordered top note decides the next colour")
    _ = b
}
```

同时更新已有断言：

- 持久化用例：`store.create(defaultColorIndex: 2)` → `store.create()`（`tests/tools/main.swift:983`）。
- 极速速记用例中所有 `defaultColorIndex:` 参数删除；`created?.color == 2` 改为 `created?.color == 0`。
- `StickyNotesOptions` 断言删除 `defaultColorKey` / `defaultColorIndex`；把原来的大小写用例改为“未知键被忽略”：

```swift
let ignoredColor = try StickyNotesOptions.parse(try stickyConfig(#"{"defaultColor":"SKY"}"#))
check(ignoredColor.maxVisibleTabs == 5, "legacy defaultColor key is ignored")
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译通过，但输出 `FAIL: second note takes the next colour`（当前所有新便签都是颜色 0）。

- [ ] **Step 3: 在 store 中实现颜色决策**

`Sources/Tools/StickyNotesCore.swift`，在 `activeNotes` / `ordered` 附近加入：

```swift
/// The colour a new note should use: one step after the note currently at
/// the top of the deck, wrapping through the eight-colour palette. An empty
/// deck starts at the first colour.
var nextNoteColorIndex: Int {
    let count = StickyNoteColor.all.count
    guard count > 0 else { return 0 }
    guard let previous = activeNotes.first else { return 0 }
    return (previous.color + 1) % count
}
```

`create` 改为无参并使用该属性；`makeBlankNote` 同样改为无参并使用它；`softDelete` 删除 `defaultColorIndex` 参数并调用 `makeBlankNote()`。

`StickyNotesOptions` 删除 `defaultColorKey` / `defaultColorIndex` 两个字段及 `parse` 中从 `config.options["defaultColor"]` 取值的整段逻辑。

- [ ] **Step 4: 更新所有调用点**

- `StickyNotesTool.init`：改为 `options = try StickyNotesOptions.parse(config)`，删除 `storedColor` 与颜色索引计算。
- `StickyNotesTool` 中所有 `store.create(defaultColorIndex: options.defaultColorIndex)` → `store.create()`；`softDelete(..., defaultColorIndex:)` 删除该参数；`StickyNotesDeckView(... defaultColorIndex: ...)` 删除该参数；`quickCapture.toggle(store:onBeforeShow:)`；`libraryWindow.show(mode:store:)`；删除 `pinnedManager.defaultColorIndex = ...`。
- `StickyNotesUI.swift`：删除 `StickyNotesDeckView.defaultColorIndex` 与 `PinnedNoteManager.defaultColorIndex`；`store.create(defaultColorIndex:)` → `store.create()`；`show(mode:store:defaultColorIndex:)` → `show(mode:store:)`。
- `StickyNotesExtras.swift`：`StickyQuickCaptureLogic.apply` 删除 `defaultColorIndex` 参数；`StickyCaptureView` 删除 `defaultColorIndex` 字段，`palette` 回退改为 `StickyNoteColor.at(store.nextNoteColorIndex)`；`StickyQuickCaptureController.toggle(store:onBeforeShow:)`、`show(store:)`、`StickyNotesLibraryWindow.show(mode:store:)`、`StickyLibraryView(store:mode:)`、`StickyLibraryView.defaultColorIndex`、`PinnedNoteManager.defaultColorIndex` 全部移除；`createPinnedNote` 改用 `store.create()`。

- [ ] **Step 5: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: 无 `FAIL`，退出码 0。

- [ ] **Step 6: 提交**

```bash
git add Sources/Tools/StickyNotesCore.swift Sources/Tools/StickyNotesTool.swift \
  Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesExtras.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): cycle new-note colours from the list"
```

---

### Task 2: 移除默认颜色偏好、配置与设置项

**Files:**
- Modify: `Sources/Tools/ToolModel.swift:147, 938, 951, 966, 1043-1050`
- Modify: `Sources/OverlayWindow.swift:1573, 1667, 2298-2322, 3310-3316`
- Modify: `tests/tools/main.swift:735-760, 2038-2043`
- Modify: `docs/tools-module.md:75, 91, 241`

**Interfaces:**
- Consumes: Task 1 的 `StickyNotesOptions`（已无颜色字段）
- Removes: `ToolPreferences.defaultNoteColor(for:fallback:)`、`setDefaultNoteColor(_:for:)`、`Overrides.defaultColor`

- [ ] **Step 1: 移除 `ToolPreferences` 的颜色覆盖**

`Sources/Tools/ToolModel.swift`：

- 删除 `Overrides` 的 `var defaultColor: [String: String] = [:]`、`CodingKeys` 中的 `defaultColor` 与 `init(from:)` 中对应的 decode 行。
- 删除 `defaultNoteColor(for:fallback:)` 与 `setDefaultNoteColor(_:for:)` 两个方法。

- [ ] **Step 2: 移除播种配置中的 `defaultColor`**

`Sources/Tools/ToolModel.swift:147` 删除 `"defaultColor": "lemon",`。

- [ ] **Step 3: 移除设置页的“默认便签颜色”行**

`Sources/OverlayWindow.swift`：

- 删除 `private var noteColorPopup: NSPopUpButton?`（1573）与 `clearControlRefs()` 中的 `noteColorPopup = nil`（1667）。
- `addCard(rows: 6)` 改为 `addCard(rows: 5)`。
- 删除整段 `let r1 = r0 + rh` … `addRowDivider(card, yPos: r1 + rh)`（默认颜色行）。
- 后续行整体上移：`r2`（字体）→ `let r1 = r0 + rh`，`r3`（字号）→ `let r2 = r1 + rh`，`r4`（Markdown）→ `let r3 = r2 + rh`，`r5`（数据）→ `let r4 = r3 + rh`；对应 `yPos:` / 分隔线同步改名。
- 删除 `@objc private func onNoteColorChanged(_:)`（3310-3316）。

- [ ] **Step 4: 更新旧偏好兼容测试**

`tests/tools/main.swift:735-760`：删除 `defaultNoteColor` / `setDefaultNoteColor` 相关五条断言，保留 `showHidden`、`sort` 的遗留 JSON 解码断言。

`tests/tools/main.swift:2038-2043`：保留含 `"defaultColor":{"b":"sky"}` 的旧 JSON，删除 `legacyPrefs.defaultNoteColor(...)` 断言；其余剪贴板字段断言不变。

- [ ] **Step 5: 更新工具配置文档**

`docs/tools-module.md`：

- 删除表格中的 `defaultColor` 行（75）。
- 删除示例 JSON 中的 `"defaultColor": "lemon",`（91）。
- 将设置说明中“**默认便签颜色**：…”一条（241）改为“**新建便签颜色**：按列表上一条自动轮换 8 色，空列表从柠檬色开始。”

- [ ] **Step 6: 运行验证**

Run: `bash scripts/check-tools.sh && ./build.sh`
Expected: 两者退出码 0；设置页不再出现“默认便签颜色”。

- [ ] **Step 7: 提交**

```bash
git add Sources/Tools/ToolModel.swift Sources/OverlayWindow.swift \
  tests/tools/main.swift docs/tools-module.md
git commit -m "refactor(sticky-notes): remove default note colour setting"
```

---

### Task 3: 展开态标题输入框

**Files:**
- Modify: `Sources/Tools/StickyNotesEditor.swift:1309-1326`

**Interfaces:**
- Consumes: 现有 `titleBinding`、`titleFocused`、`note.palette`
- Produces: 无新 API，仅视觉容器

- [ ] **Step 1: 给标题 `ZStack` 加可见输入框外观**

在 `header(_:)` 中，把现有的标题 `ZStack` 包成输入框（其余图标、Spacer、保存状态不动）：

```swift
ZStack(alignment: .leading) {
    if note.title.isEmpty {
        Text(note.displayTitle)
            .foregroundStyle(note.palette.ink.opacity(titleFocused ? 0.32 : 0.55))
            .lineLimit(1)
            .allowsHitTesting(false)
    }
    TextField("", text: titleBinding)
        .textFieldStyle(.plain)
        .foregroundStyle(note.palette.ink.opacity(0.92))
        .focused($titleFocused)
        .disabled(isReadOnlyArchive)
}
.padding(.horizontal, 7)
.frame(maxWidth: .infinity, alignment: .leading)
.frame(height: 22)
.background(
    RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(note.palette.ink.opacity(0.06))
)
.overlay(
    RoundedRectangle(cornerRadius: 6, style: .continuous)
        .strokeBorder(note.palette.ink.opacity(0.16), lineWidth: 1)
)
.font(StickyNotesInk.bodyFont(12.5, fontName: prefs.fontName).weight(.semibold))
.tint(note.palette.ink)
.onSubmit { bridge.focusText() }
```

注意：原来的 `.font` / `.tint` / `.onSubmit` 作用在同一 `ZStack` 上，替换时保留，不要重复。

- [ ] **Step 2: 构建验证**

Run: `./build.sh`
Expected: 构建通过，顶栏总高仍为 32pt。

- [ ] **Step 3: 手工检查**

启动应用，展开一张便签，确认：

- 标题区域有淡色圆角框与描边，明显可点击；
- 输入/清空标题、长中文与 emoji 不挤压右侧保存状态和图标；
- 收起为窄条后仍是纯文字标题；
- “全部便签”归档只读详情中标题框为禁用状态。

- [ ] **Step 4: 提交**

```bash
git add Sources/Tools/StickyNotesEditor.swift
git commit -m "feat(sticky-notes): show a visible title field when expanded"
```

---

### Task 4: 文档与全量验证

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md`

- [ ] **Step 1: 更新进度文档**

在 `docs/PRODUCT_PROGRESS.md` 第三节“未发布”区域新增小节：

```markdown
#### 便签新建颜色循环与标题输入框（macOS）
- **新建自动轮换颜色**：读取列表上一条（插入位置前一条）的颜色，使用 8 色盘的下一个并循环；空列表从 `lemon` 开始。所有入口（rail `+`、列表“新建”、`⌘N`、极速速记、全部便签、删空占位）统一走 `StickyNotesStore.nextNoteColorIndex`。
- **移除默认颜色配置**：设置页“默认便签颜色”、`ToolPreferences` 覆盖项、`sticky-notes.json` 的 `defaultColor` 与播种值全部删除；旧配置中的该键被静默忽略。
- **展开态标题输入框**：`StickyNoteCardView` 顶栏标题改为淡墨底 + 细描边的可见输入框，收起窄条保持纯文字。
```

- [ ] **Step 2: 运行全部回归**

```bash
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
bash scripts/check-tools.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
./build.sh
```

Expected: 全部退出码 0，无 `FAIL`。

- [ ] **Step 3: 提交**

```bash
git add docs/PRODUCT_PROGRESS.md
git commit -m "docs(sticky-notes): record colour cycle and title field"
```

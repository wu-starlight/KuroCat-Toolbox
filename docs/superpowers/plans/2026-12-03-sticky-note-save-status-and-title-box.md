# 便签保存状态下移与标题框悬停显示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把便签保存状态移到色卡与右侧按钮之间，并让标题框随文字收缩、仅悬停 / 编辑时显示。

**Architecture:** 新增纯计算的 `StickyNoteTitleBox` 负责宽度测量与钳制；`StickyNoteCardView` 用 `titleHovered` + `titleFocused` 控制标题框淡入；`footer` 用两个 `Spacer` 把保存状态夹在中间。最后更新产品进度文档并跑全套校验。

**Tech Stack:** Swift 5 / AppKit / SwiftUI；测试为 `tests/tools/main.swift` 自建断言，由 `scripts/check-tools.sh` 编译运行。

**Spec:** `docs/superpowers/specs/2026-12-03-sticky-note-save-status-and-title-box-design.md`

## Global Constraints

- 便签工具仅 macOS；不改 Windows / Linux。
- 保存状态文案与 9.5pt / 墨色 40% 样式不变，`now` 30 秒刷新不变。
- 标题框宽度范围 `72...180pt`，横向内边距 `22pt`；顶栏高度保持 `32pt`，底栏高度保持 `30pt`。
- 标题框常态透明，悬停或编辑时淡入 `0.12s`；Reduce Motion 时瞬时。
- 不改变底栏按钮、顶栏图标、拖拽窗口与重命名行为。
- 提交前运行 `bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`bash scripts/check-tools.sh`、两个 C++ 测试与 `./build.sh`。

## Review Focus

- 保存状态在 360pt 卡片底栏内不得与 8 色色卡或 5 个右侧按钮重叠，也不得把 30pt 底栏撑高。
- 俄语长文案（如「Сохранено только что」）必须单行缩放而不是撑破布局。
- 标题为空时占位文字（`displayTitle`）不得把框撑到 180pt 后无法收缩；长标题不得挤压右侧图标。
- 悬停后移开鼠标框必须淡出；编辑中鼠标移开时框必须保持可见。
- 标题框固定宽度后，点击聚焦、输入、`onSubmit` 与顶栏拖拽窗口必须仍然正常。

---

### Task 1: 标题框宽度辅助与单测

**Files:**
- Modify: `Sources/Tools/StickyNotesEditor.swift`（`StickySaveStatus` 之后、`StickyNoteShortcutAction` 之前）
- Test: `tests/tools/main.swift`（末尾 `if failures > 0` 之前）

**Interfaces:**
- Produces: `enum StickyNoteTitleBox`，含 `static let minWidth: CGFloat = 72`、`static let maxWidth: CGFloat = 180`、`static let horizontalPadding: CGFloat = 22`、`static func width(for text: String, fontName: String) -> CGFloat`

- [ ] **Step 1: 写失败测试**

在 `tests/tools/main.swift` 的 `if failures > 0 {` 之前加入：

```swift
// MARK: - Sticky note title box width

check(
    StickyNoteTitleBox.width(for: "", fontName: "") == StickyNoteTitleBox.minWidth,
    "empty title box clamps to minimum width"
)
check(
    StickyNoteTitleBox.width(for: "ab", fontName: "") == StickyNoteTitleBox.minWidth,
    "very short title box clamps to minimum width"
)
check(
    StickyNoteTitleBox.width(for: "Hello world", fontName: "") > StickyNoteTitleBox.minWidth
        && StickyNoteTitleBox.width(for: "Hello world", fontName: "") < StickyNoteTitleBox.maxWidth,
    "medium title box sits between bounds"
)
check(
    StickyNoteTitleBox.width(
        for: String(repeating: "长标题", count: 30),
        fontName: ""
    ) == StickyNoteTitleBox.maxWidth,
    "long title box clamps to maximum width"
)
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译失败，提示找不到 `StickyNoteTitleBox`。

- [ ] **Step 3: 实现辅助类型**

在 `Sources/Tools/StickyNotesEditor.swift` 的 `StickySaveStatus` 之后加入：

```swift
// MARK: - Title box width

enum StickyNoteTitleBox {
    static let minWidth: CGFloat = 72
    static let maxWidth: CGFloat = 180
    static let horizontalPadding: CGFloat = 22

    static func width(for text: String, fontName: String) -> CGFloat {
        let font = StickyNotesInk.body(12.5, fontName: fontName)
        let measured = (text as NSString).size(withAttributes: [.font: font]).width
        return min(max(measured + horizontalPadding, minWidth), maxWidth)
    }
}
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesEditor.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): measure title box width from text"
```

---

### Task 2: 保存状态下移与标题框悬停显示

**Files:**
- Modify: `Sources/Tools/StickyNotesEditor.swift`（`StickyNoteCardView` 状态区、`header`、`footer`）

**Interfaces:**
- Consumes: `StickyNoteTitleBox.width(for:fontName:)`（Task 1）
- Produces: `StickyNoteCardView.showsTitleBox: Bool`、`titleBoxWidth(for:) -> CGFloat`

- [ ] **Step 1: 增加状态**

在 `StickyNoteCardView` 的 `@FocusState private var findFocused: Bool` 之后加入：

```swift
    @State private var titleHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
```

- [ ] **Step 2: 增加计算属性**

在 `textBinding` 之后加入：

```swift
    private var showsTitleBox: Bool {
        titleHovered || titleFocused
    }

    private func titleBoxWidth(for note: StickyNote) -> CGFloat {
        StickyNoteTitleBox.width(
            for: note.title.isEmpty ? note.displayTitle : note.title,
            fontName: prefs.fontName
        )
    }
```

- [ ] **Step 3: 修改标题框**

`header(_:)` 中的标题 ZStack：

- `.frame(maxWidth: .infinity, alignment: .leading)` 改为 `.frame(width: titleBoxWidth(for: note), alignment: .leading)`；
- 底色 `fill` 与描边 `strokeBorder` 两个形状各加 `.opacity(showsTitleBox ? 1 : 0)`；
- 在描边 overlay 之后、`.font(...)` 之前加入：

```swift
            .onHover { titleHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: showsTitleBox)
```

- [ ] **Step 4: 从顶栏移除保存状态**

删除 `header(_:)` 中这段 `Text`（及其字体、颜色、行数、布局优先级修饰符）：

```swift
            Text(StickySaveStatus.text(
                isSaving: store.isSaving,
                modified: note.modified,
                now: now.timeIntervalSince1970
            ))
            .font(StickyNotesInk.bodyFont(9.5))
            .foregroundStyle(note.palette.ink.opacity(0.4))
            .lineLimit(1)
            .layoutPriority(0)
```

保留其前面的 `Spacer(minLength: 4)`，右侧图标顺序不变。

- [ ] **Step 5: 把保存状态放进底栏中间**

`footer(_:)` 中把原来的 `Spacer(minLength: 3)` 替换为：

```swift
            Spacer(minLength: 4)
            Text(StickySaveStatus.text(
                isSaving: store.isSaving,
                modified: note.modified,
                now: now.timeIntervalSince1970
            ))
            .font(StickyNotesInk.bodyFont(9.5))
            .foregroundStyle(note.palette.ink.opacity(0.4))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
```

- [ ] **Step 6: 编译并运行工具测试**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 7: 提交**

```bash
git add Sources/Tools/StickyNotesEditor.swift
git commit -m "feat(sticky-notes): move save status to footer and reveal title box on hover"
```

---

### Task 3: 文档与全套校验

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md`

- [ ] **Step 1: 更新产品进度文档**

在「未发布」小节、上一节「便签按钮三态反馈（macOS）」之后加入：

```markdown
#### 便签底栏保存状态与标题框悬停（macOS）
- **保存状态下移**：展开卡顶栏的「正在保存… / 刚刚保存 / N 分钟前」移到下方底栏，居中夹在 8 色色卡与右侧按钮之间；俄语长文案单行缩放，不撑高底栏。
- **标题框悬停显示**：标题输入框常态只显示文字，悬停或编辑时淡入淡墨底 + 描边（`0.12s`，减少动态效果时瞬时）；框宽按标题文字测量收缩，限制在 `72–180pt`，不再拉满整行。
```

- [ ] **Step 2: 运行全套校验**

```bash
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
bash scripts/check-tools.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
./build.sh
```

Expected: 全部 exit 0；`check-tools.sh` 输出 `all tool tests passed`；`./build.sh` 生成 `KuroCat-Toolbox.app`。

- [ ] **Step 3: 提交**

```bash
git add docs/PRODUCT_PROGRESS.md docs/superpowers/specs/2026-12-03-sticky-note-save-status-and-title-box-design.md docs/superpowers/plans/2026-12-03-sticky-note-save-status-and-title-box.md
git commit -m "docs(sticky-notes): record save status and title box changes"
```

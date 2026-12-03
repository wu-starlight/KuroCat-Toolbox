# 便签按钮三态反馈 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 撤销便签内可点击控件的手型光标，改为克制的常态 / 悬停 / 按下三态底色反馈。

**Architecture:** 在 `StickyNotesUI.swift` 增加纯计算的 `StickyNoteButtonHighlight` 与共享 `StickyNoteHoverButtonStyle`；把 10 处 `.pointerStyle(.link)` 对应的 `Button` 换成该样式；叠卡窄条行走 `@GestureState` 按压态。最后同步产品进度文档并跑全套校验。

**Tech Stack:** Swift 5 / AppKit / SwiftUI；测试为 `tests/tools/main.swift` 自建断言，由 `scripts/check-tools.sh` 编译运行。

**Spec:** `docs/superpowers/specs/2026-12-03-sticky-note-button-three-states-design.md`

## Global Constraints

- 便签工具仅 macOS；不改 Windows / Linux。
- 三态强度：悬停 `0.08`、按下 `0.14`，不做缩放 / 位移 / 颜色以外的动画。
- 禁用控件（归档只读态色卡）不产生高亮；「减弱动态效果」时瞬时切换。
- 不改变点击、拖拽排序、右键菜单、悬停预览与焦点逻辑。
- 提交前运行 `bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`bash scripts/check-tools.sh`、`c++ … tests/skin-format/parse_test.cpp`、`c++ … tests/update-verify/update_verify_test.cpp`、`./build.sh`。

## Review Focus

- 悬停后移开鼠标，高亮必须消失，不能因 `onHover` 漏掉离开事件而卡住。
- 按下后拖出按钮再松手，高亮必须复位（`@GestureState` 自动复位）。
- 归档只读态色卡禁用后不得出现悬停 / 按下高亮。
- 叠卡窄条行的零距离按压手势不得吞掉点击展开或拖拽排序。
- 深色纸（如 `slate`）与浅色纸（如 `lemon`）上高亮都要可见但不刺眼。

---

### Task 1: 三态高亮辅助与共享 ButtonStyle

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift`（在 `PinnedEscapePolicy` 之后、`PinnedNoteModel` 之前插入）
- Test: `tests/tools/main.swift`（文件末尾 `if failures > 0` 之前）

**Interfaces:**
- Produces: `enum StickyNoteButtonHighlight`，含 `static let hoverOpacity: Double = 0.08`、`static let pressedOpacity: Double = 0.14`、`static func opacity(isEnabled: Bool, isHovered: Bool, isPressed: Bool) -> Double`
- Produces: `struct StickyNoteHoverButtonStyle: ButtonStyle`，含 `enum HighlightShape { case roundedRect(cornerRadius: CGFloat), circle }`，属性 `var shape: HighlightShape = .roundedRect(cornerRadius: 7)`、`var tint: Color = .primary`

- [ ] **Step 1: 写失败测试**

在 `tests/tools/main.swift` 的 `if failures > 0 {` 之前加入：

```swift
// MARK: - Sticky note button three-state highlight

check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: false, isPressed: false) == 0,
    "idle button has no highlight"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: true, isPressed: false) == 0.08,
    "hovered button uses 0.08 highlight"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: true, isHovered: true, isPressed: true) == 0.14,
    "pressed button wins over hover at 0.14"
)
check(
    StickyNoteButtonHighlight.opacity(isEnabled: false, isHovered: true, isPressed: true) == 0,
    "disabled button never highlights"
)
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译失败，提示找不到 `StickyNoteButtonHighlight`。

- [ ] **Step 3: 实现辅助类型与 ButtonStyle**

在 `Sources/Tools/StickyNotesUI.swift` 的 `PinnedEscapePolicy` 之后加入：

```swift
// MARK: - Button three-state feedback

/// Restrained idle / hover / pressed feedback for note controls. The hand
/// cursor is intentionally gone; opacity is the only state change.
enum StickyNoteButtonHighlight {
    static let hoverOpacity: Double = 0.08
    static let pressedOpacity: Double = 0.14

    static func opacity(isEnabled: Bool, isHovered: Bool, isPressed: Bool) -> Double {
        guard isEnabled else { return 0 }
        if isPressed { return pressedOpacity }
        return isHovered ? hoverOpacity : 0
    }
}

struct StickyNoteHoverButtonStyle: ButtonStyle {
    enum HighlightShape {
        case roundedRect(cornerRadius: CGFloat)
        case circle
    }

    var shape: HighlightShape = .roundedRect(cornerRadius: 7)
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        StickyNoteHoverButtonBody(
            configuration: configuration,
            shape: shape,
            tint: tint
        )
    }
}

private struct StickyNoteHoverButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let shape: StickyNoteHoverButtonStyle.HighlightShape
    let tint: Color

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let opacity = StickyNoteButtonHighlight.opacity(
            isEnabled: isEnabled,
            isHovered: isHovered,
            isPressed: configuration.isPressed
        )
        configuration.label
            .background(highlight(opacity: opacity))
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: opacity)
    }

    @ViewBuilder
    private func highlight(opacity: Double) -> some View {
        if opacity > 0 {
            switch shape {
            case .roundedRect(let cornerRadius):
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(opacity))
            case .circle:
                Circle().fill(tint.opacity(opacity))
            }
        }
    }
}
```

注意：样式不要添加 `.contentShape`，避免覆盖色卡 / 圆点原有的圆形命中区域。

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): add restrained three-state button highlight"
```

---

### Task 2: 替换便签内的可点击按钮并移除手型光标

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift:485-487, 507-509, 536-538, 605-607, 628-630`
- Modify: `Sources/Tools/StickyNotesEditor.swift:1405-1412, 1471-1473, 1525-1537`
- Modify: `Sources/Tools/StickyNotesExtras.swift:423-424`

**Interfaces:**
- Consumes: `StickyNoteHoverButtonStyle(shape:tint:)` 与 `StickyNoteHoverButtonStyle.HighlightShape`（Task 1）
- Produces: 便签内不再存在 `.pointerStyle(.link)`

- [ ] **Step 1: 替换底部快捷条三个按钮**

`StickyNotesUI.swift` 的 `footer(overflowCount:)` 中，把三处 `.buttonStyle(.plain)` + `.pointerStyle(.link)` 改为：

```swift
.buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 7)))
```

分别对应「新建」「+N」「全部」按钮；`.help(...)` 与 `.popover(...)` 保持原位。

- [ ] **Step 2: 替换溢出列表两处按钮**

`StickyNotesUI.swift` 的 `overflowPicker` 中，列表行按钮与底部「全部便签与归档…」按钮改为：

```swift
.buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 6), tint: note.palette.ink))
```

- [ ] **Step 3: 替换展开卡按钮与色卡**

`StickyNotesEditor.swift`：

- `iconButton(_:symbol:help:action:)` 改为 `.buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 6), tint: ink))`；
- `footer(_:)` 中 8 色圆点按钮改为 `.buttonStyle(StickyNoteHoverButtonStyle(shape: .circle, tint: note.palette.ink))`；
- `footerButton(_:symbol:help:action:)` 改为 `.buttonStyle(StickyNoteHoverButtonStyle(shape: .roundedRect(cornerRadius: 6), tint: note.palette.ink))`。

- [ ] **Step 4: 替换极速速记目标圆点**

`StickyNotesExtras.swift` 的 `dot(_:)` 改为：

```swift
.buttonStyle(StickyNoteHoverButtonStyle(shape: .circle, tint: palette.ink))
```

- [ ] **Step 5: 确认手型光标全部移除**

Run: `grep -rn "pointerStyle" Sources/Tools/StickyNotes*.swift`
Expected: 无输出（叠卡窄条行在 Task 3 处理）。

- [ ] **Step 6: 编译并运行工具测试**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 7: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesEditor.swift Sources/Tools/StickyNotesExtras.swift
git commit -m "feat(sticky-notes): replace hand cursor with three-state button feedback"
```

---

### Task 3: 叠卡窄条行的悬停 / 按下反馈

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift:691-778`（`StickyAccordionRow`）

**Interfaces:**
- Consumes: `StickyNoteButtonHighlight.opacity(isEnabled:isHovered:isPressed:)`（Task 1）
- Produces: 窄条行无 `.pointerStyle(.link)`，保留点击展开与拖拽排序

- [ ] **Step 1: 加入按压手势状态**

在 `StickyAccordionRow` 的 `@State private var isHovered = false` 旁加入：

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion
@GestureState private var isPressing = false
```

- [ ] **Step 2: 在行内容上叠加三态底色**

在 `content` 的 `.overlay(RoundedRectangle…strokeBorder…)` 之后、删除 `.pointerStyle(.link)`，加入：

```swift
.overlay(
    RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(note.palette.ink.opacity(highlightOpacity))
        .allowsHitTesting(false)
)
.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: highlightOpacity)
.simultaneousGesture(
    DragGesture(minimumDistance: 0)
        .updating($isPressing) { _, state, _ in state = true }
)
```

并在 `content` 内定义：

```swift
private var highlightOpacity: Double {
    StickyNoteButtonHighlight.opacity(
        isEnabled: true,
        isHovered: isHovered,
        isPressed: isPressing && !isDragging
    )
}
```

保留现有 `offset(x: isHovered && !isDragging ? 2 : 0)` 以及 `.gesture(DragGesture(minimumDistance: 5)…)`、`.onTapGesture`、`.contextMenu`。

- [ ] **Step 3: 确认手型光标全部移除**

Run: `grep -rn "pointerStyle" Sources/Tools/StickyNotes*.swift`
Expected: 无输出。

- [ ] **Step 4: 编译**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift
git commit -m "feat(sticky-notes): add hover and press feedback to deck rows"
```

---

### Task 4: 文档与全套校验

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md`（「未发布」小节新增一条；如适用同步「便签悬停预览与指针」条目说明）

- [ ] **Step 1: 更新产品进度文档**

在 `docs/PRODUCT_PROGRESS.md` 的「未发布（独立品牌 `KuroCat-Toolbox` & Tools 模块，macOS）」下新增：

```markdown
#### 便签按钮三态反馈（macOS）
- **撤销手型光标**：便签底部「新建 / +N / 全部」、溢出列表、展开卡顶栏 / 底栏按钮、8 色色卡、叠卡窄条行与极速速记目标圆点不再使用 `.pointerStyle(.link)`，恢复系统箭头光标。
- **三态底色**：统一 `StickyNoteHoverButtonStyle`，悬停叠加 `0.08`、按下叠加 `0.14` 底色，不做缩放；禁用色卡不高亮，开启「减少动态效果」时瞬时切换。
```

同时把「便签悬停预览与指针」中的「可点击控件手型指针」一条标注为已被本节取代。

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
git add docs/PRODUCT_PROGRESS.md
git commit -m "docs(sticky-notes): record three-state button feedback"
```

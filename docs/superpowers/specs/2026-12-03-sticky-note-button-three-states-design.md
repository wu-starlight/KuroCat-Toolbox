# 便签按钮三态反馈（设计）

- 日期：2026-12-03
- 范围：macOS 便签工具（`Sources/Tools/StickyNotesUI.swift`、`StickyNotesEditor.swift`、`StickyNotesExtras.swift`）
- 状态：已与用户确认（强度采用「更克制」）

## 1. 意图与原因

上一轮改动给便签内所有可点击控件加了 `.pointerStyle(.link)`，鼠标悬停时变成手型光标。用户希望撤销这个光标变化，改用按钮自身的**常态 / 悬停 / 按下**三态视觉反馈，并且保持便签安静、不抢眼的观感。

## 2. 目标与非目标

**目标**

- 删除便签工具内全部 10 处 `.pointerStyle(.link)`，恢复系统箭头光标。
- 所有原本带手型光标的可点击控件获得统一三态反馈：
  - 常态：保持现状；
  - 悬停：叠加约 `0.08` 的底色高亮；
  - 按下：叠加约 `0.14` 的底色高亮。
- 统一由一个内部 `ButtonStyle` 提供，避免每个按钮重复 `onHover` 状态。
- 叠卡窄条行保留现有 `+2pt` 右移悬停反馈，并追加悬停 / 按下的底色高亮。
- 禁用控件（归档只读态色卡）不产生悬停或按下高亮。
- 系统开启「减弱动态效果」时，三态变化瞬时完成。

**非目标**

- 不做缩放、位移或颜色以外的动画（用户选择「更克制」）。
- 不改变任何点击、拖拽排序、右键菜单、悬停预览或焦点逻辑。
- 不处理 Windows / Linux（便签工具目前仅 macOS 实现）。
- 不给未带手型光标的按钮（如查找栏上下箭头）新增三态，避免扩大范围。

**反目标（即失败）**

- 仍有控件悬停变手型光标。
- 按下时没有视觉变化，或悬停 / 按下互相闪烁、回弹。
- 禁用色卡出现高亮。
- 深色纸上高亮不可见，或浅色纸上高亮过重。
- 叠卡窄条行的拖拽排序或点击展开被按压手势干扰。

## 3. 方案与取舍

- **A（已选）统一内部 `ButtonStyle`**：一个 `StickyNoteHoverButtonStyle` 负责 hover 状态与 `configuration.isPressed`，所有 `Button` 直接替换 `.buttonStyle(.plain)`；窄条行复用同一个纯计算辅助类型。改动集中、行为一致。
- B 每个按钮各自加 `onHover` 与 `@State`：重复代码多，容易出现某些按钮漏掉按下态；不采用。
- C 使用系统 `.bordered` / `.borderless` 按钮样式：会引入系统控件外观，与便签的自绘纸感卡片冲突；不采用。

## 4. 具体设计

### 4.1 纯计算辅助

在 `StickyNotesUI.swift` 增加 internal 辅助类型，便于测试：

```swift
enum StickyNoteButtonHighlight {
    static let hoverOpacity: Double = 0.08
    static let pressedOpacity: Double = 0.14

    static func opacity(isEnabled: Bool, isHovered: Bool, isPressed: Bool) -> Double {
        guard isEnabled else { return 0 }
        if isPressed { return pressedOpacity }
        return isHovered ? hoverOpacity : 0
    }
}
```

### 4.2 按钮样式

```swift
struct StickyNoteHoverButtonStyle: ButtonStyle {
    enum HighlightShape { case roundedRect(cornerRadius: CGFloat), circle }
    var shape: HighlightShape = .roundedRect(cornerRadius: 7)
    var tint: Color = .primary
}
```

- `makeBody` 内用一个小 View 保存 `@State isHovered`，读取 `@Environment(\.isEnabled)` 与 `@Environment(\.accessibilityReduceMotion)`。
- 底色放在 `configuration.label` 的 `.background(...)`：圆角矩形或圆形，透明度由 `StickyNoteButtonHighlight.opacity` 决定。
- 动画 `easeOut(duration: 0.12)`，减弱动态效果时 `nil`。
- 不改动 label 内部既有的 `0.07` 底、描边、字体与尺寸；高亮叠加在既有半透明底之上。

### 4.3 各控件替换

| 控件 | 位置 | 形状 |
|---|---|---|
| 底部「新建」/「+N」/「全部」 | `StickyNotesUI.footer` | 圆角 7 |
| 溢出列表行与底部「全部」 | `StickyNotesUI.overflowPicker` | 圆角 6 |
| 展开卡顶栏图标 | `StickyNotesEditor.iconButton` | 圆角 6 |
| 8 色色卡圆点 | `StickyNotesEditor.footer` | 圆形 |
| 展开卡底栏图标 | `StickyNotesEditor.footerButton` | 圆角 6 |
| 极速速记目标圆点 | `StickyNotesExtras.dot` | 圆形 |

统一把 `.buttonStyle(.plain)` + `.pointerStyle(.link)` 替换为 `.buttonStyle(StickyNoteHoverButtonStyle(...))`；`.help(...)`、`.disabled(...)`、`.popover(...)` 等保留。

### 4.4 叠卡窄条行

`StickyAccordionRow.content` 移除 `.pointerStyle(.link)`。在整行上：

- 悬停：保留现有 `offset(x: 2)`，叠加 `0.08` 圆角 8 底色；
- 按下：叠加 `0.14` 底色，使用 `DragGesture(minimumDistance: 0)` 的 `@GestureState` 跟踪，松手自动复位；
- 拖拽中（`isDragging == true`）不显示按压高亮，避免与排序反馈混淆；
- 不改动现有 `onTapGesture`、`DragGesture(minimumDistance: 5)` 与 `contextMenu`。

## 5. 测试与验收

- 在 `tests/tools/main.swift` 增加 `StickyNoteButtonHighlight` 的纯逻辑断言：禁用恒为 0、按下优先于悬停、悬停 0.08、常态 0、按下 0.14。
- `bash scripts/check-tools.sh` 通过。
- `./build.sh` 通过。
- 人工检查：便签底部按钮、溢出列表、展开卡顶栏 / 底栏、色卡、极速速记圆点在悬停 / 按下时有克制的底色变化，光标保持箭头；窄条行拖拽排序正常。
- 更新 `docs/PRODUCT_PROGRESS.md` 记录本次变更。

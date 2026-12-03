# 便签保存状态下移与标题框悬停显示（设计）

- 日期：2026-12-03
- 范围：macOS 便签展开卡（`Sources/Tools/StickyNotesEditor.swift`，必要时 `tests/tools/main.swift`）
- 状态：已与用户确认（标题框采用「随文字收缩」）

## 1. 意图与原因

1. **保存状态下移**：现在「4 分钟前 / 刚刚保存 / 正在保存…」位于展开卡顶栏、标题框与右侧图标之间，占用标题可用宽度。用户希望把它移到下方，放在底栏的 8 色色卡与右侧按钮中间。
2. **标题框不再常驻**：展开卡顶栏的标题输入框目前始终显示淡墨底 + 1px 描边，而且 `maxWidth: .infinity` 拉满整行，短标题也有大量留白。用户希望：
   - 常态只显示标题文字，不显示框；
   - 鼠标悬停时才出现框；
   - 点击后仍可继续重命名；
   - 框宽随标题文字收缩，不再拉满。

## 2. 目标与非目标

**目标**

- 从 `header` 移除保存状态，改放到 `footer`：色卡 → `Spacer` → 保存状态 → `Spacer` → 右侧按钮，使状态位于两组控件中间。
- 保存状态保持原有文案与 9.5pt、墨色 40% 的样式，`now` 每 30 秒刷新逻辑不变。
- 标题框宽度按标题实际文字测量，最小 `72pt`、最大 `180pt`，横向内边距约 `22pt`。
- 标题框的底色与描边在常态透明；`hover` 或标题处于编辑焦点时淡入（`0.12s easeOut`；Reduce Motion 时瞬时）。
- 标题文字始终可见；`TextField` 与点击聚焦重命名行为不变。

**非目标**

- 不改变保存状态文案、计时器或 `StickySaveStatus` 逻辑。
- 不改变底栏按钮顺序、尺寸、图标或三态反馈。
- 不改变卡片 / 浮窗尺寸、顶栏高度（保持 `32pt`）与底栏高度（保持 `30pt`）。
- 不处理 Windows / Linux（便签仅 macOS）。

**反目标（即失败）**

- 保存状态与色卡或右侧按钮重叠，或把底栏撑高。
- 长标题被截断到无法阅读，或标题框挤压右侧图标。
- 框只在鼠标悬停时出现、编辑时却消失。
- 点击标题无法进入重命名，或拖拽顶栏窗口的手势被破坏。
- 空标题占位文字把框撑到最大宽度且无法收缩。

## 3. 方案与取舍

- **A（已选）按文字测量收缩**：用与标题相同的 `StickyNotesInk.body(12.5, fontName:)` 测量文字宽度，加内边距并钳制在 `72...180`。短标题紧贴文字，长标题有上限。
- B 固定 `140pt`：实现最简单，但短标题仍有较多留白，用户未选。
- C 常态用 `Text`、点击后切换为 `TextField`：框天然贴合文字，但会引入焦点切换与状态同步的新逻辑，改动面和回归风险更大；不采用。

## 4. 具体设计

### 4.1 纯计算辅助

在 `StickyNotesEditor.swift` 的 `StickySaveStatus` 附近新增：

```swift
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

- 空标题时调用方传入 `note.displayTitle`（占位文字），同样受上限钳制。
- 纯函数，便于单测钳制与测量。

### 4.2 顶栏

- 删除 `header` 中保存状态的 `Text` 及其修饰符。
- `StickyNoteCardView` 新增 `@State private var titleHovered = false` 与 `@Environment(\.accessibilityReduceMotion) private var reduceMotion`。
- 标题 ZStack：
  - 把 `.frame(maxWidth: .infinity, alignment: .leading)` 改为 `.frame(width: titleBoxWidth(for: note), alignment: .leading)`；
  - 底色与描边保持现有形状，改为 `.opacity(showsTitleBox ? 1 : 0)`；
  - 加 `.onHover { titleHovered = $0 }` 与 `.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: showsTitleBox)`。
- `showsTitleBox = titleHovered || titleFocused`；`titleBoxWidth` 使用 `note.title.isEmpty ? note.displayTitle : note.title`。
- 保留 `TextField`、`.focused($titleFocused)`、`.disabled(isReadOnlyArchive)`、`.onSubmit { bridge.focusText() }`。

### 4.3 底栏

- `ForEach` 色卡之后：`Spacer(minLength: 4)`、保存状态 `Text`、`Spacer(minLength: 4)`，再接现有右侧按钮。
- 保存状态沿用 `StickySaveStatus.text(isSaving:modified:now:)`，字体 `StickyNotesInk.bodyFont(9.5)`、`note.palette.ink.opacity(0.4)`，加 `.lineLimit(1)` 与 `.minimumScaleFactor(0.8)`，避免俄语长文案撑破。
- 删除原 `Spacer(minLength: 3)`。

## 5. 测试与验收

- `tests/tools/main.swift` 增加 `StickyNoteTitleBox` 纯逻辑断言：空文本 / 短文本为 `minWidth`，超长文本为 `maxWidth`，中等文本落在区间内。
- `bash scripts/check-tools.sh` 通过。
- `./build.sh` 通过。
- 人工检查：
  - 底栏状态在色卡与右侧按钮之间居中，不重叠、不撑高；
  - 标题框常态无框，悬停淡入，移开淡出，编辑时保持可见；
  - 短标题框明显变窄，长标题在 180pt 内可编辑；
  - 点击标题可重命名，顶栏拖拽、其他图标与快捷键不受影响。
- 更新 `docs/PRODUCT_PROGRESS.md`。

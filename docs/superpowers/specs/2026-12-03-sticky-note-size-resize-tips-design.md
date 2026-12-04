# 便签尺寸、钉住缩放与按钮提示（设计）

- 日期：2026-12-03
- 范围：macOS 便签（`StickyNotesCore.swift`、`StickyNotesUI.swift`、`StickyNotesEditor.swift`、`StickyNotesExtras.swift`、`StickyNotesTool.swift`、`tests/tools/main.swift`、`docs/PRODUCT_PROGRESS.md`）
- 状态：尺寸 / 钉住同步 / 提示样式已与用户确认；实现细节待批准

## 1. 意图与原因

1. **展开尺寸偏小**：当前展开卡 `360×300`，用户希望对照 Noty。Noty 源码内置四档：小 `400×320`、中 `460×380`（默认）、大 `560×470`、特大 `680×560`。用户选择 **`460×380`（中，Noty 默认）**。
2. **钉住浮窗不能直观缩放**：窗口虽然是 `.resizable`，但为了自绘阴影，可见卡片比窗口内缩了 `shadowInset`（上 10 / 左 12 / 下 16 / 右 12），系统缩放热区在卡片外的透明边上。用户希望**直接拖拽可见卡片的四边和四角**改变尺寸。
3. **按钮缺少可见提示**：顶栏的待办 / 查找图标与底栏的归档 / 全部 / 新建 / 删除 / 关闭按钮已有 `.help(...)`，但钉住与叠卡都是非激活面板，系统 tooltip 不可靠。用户希望补上和工具 rail 一致的**自绘深色提示**。

## 2. 目标与非目标

**目标**

- 展开卡改为 `460×380`；钉住浮窗默认尺寸同步为 `460×380`，已有 `pinnedWidth/Height` 的便签保持各自尺寸。
- 钉住浮窗的四边 / 四角可直接拖拽缩放，带对应 resize 光标；缩放下限仍为卡片 `280×220`；松手后持久化卡片尺寸。
- 顶栏 `iconButton`（钉住 / 待办 / 查找 / 收起）与底栏 `footerButton`（归档 / 全部 / 新建 / 删除 / 关闭）以及叠卡底部「新建 / +N / 全部」在悬停时显示自绘深色提示。
- 提示沿用工具 rail 的视觉：深色底 `0.075/0.075/0.09`、暖杏 1px 描边、奶油色 11pt 文字、圆角 7。
- 所有改动保持 macOS 11+ 编译；便签相关类型继续 `@available(macOS 15.0, *)` 门控。

**非目标**

- 不新增 Noty 的「便笺大小」设置项；只改默认尺寸。
- 不改变折叠窄条宽度 `212`、便签字体、正文排版或 `notes.json` 格式。
- 不改变悬停预览浮窗的扁平无阴影策略。
- 不处理 Windows / Linux（便签仅 macOS）。
- 不为色卡圆点、溢出列表项、极速速记圆点新增自绘提示（保留现有 `.help`）。

**反目标（即失败）**

- 460 宽展开后在常见屏幕上被裁切或把小猫完全盖住，且无屏幕内钳制。
- 钉住窗口缩放时卡片边缘与鼠标脱节、越界、跳动，或缩放后尺寸没有持久化。
- 缩放热区吃掉正文、标题、按钮的点击，或与顶部拖拽窗口冲突。
- 提示在按钮外被卡片裁切、被正文/按钮遮挡，或抢走鼠标事件。
- 系统 `.help` 与自绘提示同时出现、互相重叠。

## 3. 方案与取舍

### 3.1 展开尺寸

- **A（已选）直接采用 Noty 默认中档 `460×380`**：只改 `StickyNotesDeckLayout.cardWidth/cardHeight` 与钉住默认尺寸常量；改动集中。
- B 增加四档尺寸设置：更灵活，但本次用户只要求改默认尺寸，增加设置项会扩大 UI 与配置改动面；不采用。
- C 只加宽不加高：改善有限，用户明确说“还是小了”；不采用。

### 3.2 钉住缩放

- **A（已选）自定义 8 区拖拽手柄**：在窗口内容上加一层透明 `PinnedResizeHandleView`，只在外圈 6pt / 角落 12pt 宽命中，内部事件透传给 SwiftUI；`resetCursorRects` 提供四边 / 四角光标；拖动时按纯函数计算新的窗口 frame。
- B 缩小 / 去掉 `shadowInset`，让卡片贴窗口边缘：能复用系统缩放，但会重新出现黑边或裁切阴影；不采用。
- C 只保留系统窗口边缘缩放：用户已经反馈拖卡片边缘无效；不采用。

### 3.3 按钮提示

- **A（已选）独立 `NSPanel` 提示**：和工具 rail 一样用非激活、`ignoresMouseEvents`、高层级的小面板，悬停后延迟显示在光标上方；不受卡片裁切与正文图层影响。
- B 卡片内 SwiftUI overlay：实现简单，但会被卡片 `clipShape` 裁切、被正文 NSTextView 盖住，且 z-order 难控；不采用。
- C 继续用系统 `.help`：在非激活面板中不可靠，已被用户否定；不采用。

## 4. 具体设计

### 4.1 尺寸常量

- `StickyNotesDeckLayout.cardWidth = 460`、`cardHeight = 380`。
- 新增 `StickyNotesDeckLayout.defaultPinnedSize = CGSize(width: cardWidth, height: cardHeight)`。
- 三处钉住默认值统一改为 `note.pinnedWidth ?? defaultPinnedSize.width` / `note.pinnedHeight ?? defaultPinnedSize.height`：
  - `StickyNotesExtras.togglePin`
  - `PinnedNoteManager.createPinnedNote`
  - `StickyNotesTool` 的钉住入口
- 已有 `pinnedWidth/Height` 的便签不迁移、不重置。
- 更新 `tests/tools/main.swift` 中 `cardWidth == 360` / `cardHeight == 300` 的断言，并新增 `defaultPinnedSize == 460×380`。

### 4.2 钉住缩放

新增纯函数辅助（可单测）：

```swift
enum PinnedResizeEdge {
    case top, bottom, left, right
    case topLeft, topRight, bottomLeft, bottomRight

    func resizedFrame(
        _ frame: CGRect,
        delta: CGSize,
        minSize: CGSize
    ) -> CGRect
}
```

- 左 / 右 / 上 / 下按 delta 调整对应边；角落同时调整两边。
- 宽或高小于 `minSize` 时，固定对侧边并夹到最小值。
- 新增 `PinnedResizeHandleView: NSView`（`@available(macOS 15.0, *)`）：
  - `isFlipped = true`；卡片 rect = `bounds` 去掉 `PinnedNotePanel.shadowInset`。
  - 命中区：四边内侧 `6pt`、四角 `12pt 宽 × 6pt 高`；角落优先。底部角落只占 6pt 高，避免与底栏色卡 / 按钮重叠。
  - `hitTest` 仅在命中区返回 self，其余返回 nil，让 SwiftUI 内容继续接收事件。
  - `resetCursorRects` 用 `NSCursor.frameResize(position:directions:.all)` 为四边 / 四角添加光标；窗口尺寸变化时 `invalidateCursorRects`。
  - `mouseDown` 记录初始窗口 frame 与鼠标位置；`mouseDragged` 调 `PinnedResizeEdge` 计算并 `window.setFrame(_:display:)`；`mouseUp` 触发 `onResizeEnd`。
  - 改动 `PinnedNoteManager.present`：用容器 `NSView` 承载 `NSHostingView` 与手柄层；手柄 `onResizeEnd` 调用现有 `persistFrame(for:)`。
- 缩放下限使用 `PinnedNotePanel.minWindowSize`（卡片 `280×220` + `shadowInset`）。

### 4.3 按钮提示

- 新增 `StickyNoteTipController` 单例与 `StickyNoteTipPanel: NSPanel`：
  - 样式：深色底、暖杏 1px 描边、奶油色 11pt、圆角 7；`hasShadow = false`（避免透明窗口硬边）、`ignoresMouseEvents = true`、层级高于便签库 / 钉住 / 撤销提示（`popUpMenu + 4`）。
  - `scheduleShow(text:owner:)` 延迟约 `0.25s`；切换到另一个按钮时立即隐藏旧提示；`hide(owner:)` 只在 owner 匹配时关闭，避免多个按钮互相误关。
  - `hideAll()` 在叠卡关闭、钉住浮窗关闭 / 批量隐藏、按钮按下、应用失去激活、`onDisappear` 时调用，避免窗口消失后提示残留。
  - 位置：光标上方 `18pt` 居中；越界时翻到下方，并夹在屏幕 `visibleFrame` 内；最长 `240pt` 单行截断。
- `StickyNoteHoverButtonStyle` 新增 `tip: String? = nil`；body 在 `isHovered` / `isEnabled` / 按下状态变化时调用 controller，`onDisappear` 关闭提示。
- 目标按钮：
  - `StickyNotesEditor.iconButton(...)`：钉住、待办、查找、收起。
  - `StickyNotesEditor.footerButton(...)`：归档、全部、新建、删除、关闭。
  - `StickyNotesUI.footer` 的三个按钮：新建、`+N`、全部。
- 这些按钮的 `.help(help)` 改为 `.accessibilityLabel(help)`，提示文字由 `tip:` 提供，避免系统 tooltip 与自绘提示重叠。
- 色卡圆点、溢出列表、极速速记圆点保持现状。

## 5. 测试与验收

- 单测：`cardWidth/cardHeight/defaultPinnedSize`；`PinnedResizeEdge` 各方向、角落、最小尺寸夹取。
- `bash scripts/check-tools.sh` 通过。
- `./build.sh` 通过。
- 人工检查：
  - 展开卡为 `460×380`，内容不被裁切，屏幕边缘自动钳制；
  - 新钉住浮窗默认 `460×380`；拖四边 / 四角可连续缩放，光标正确，松手后尺寸保留；
  - 顶栏与底栏按钮悬停出现深色提示，不被卡片裁切、不挡点击；
  - 折叠窄条、溢出列表、色卡、三态反馈、标题框与保存状态不受影响。
- 更新 `docs/PRODUCT_PROGRESS.md`。

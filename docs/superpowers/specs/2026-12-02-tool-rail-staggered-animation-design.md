# Tool Rail Staggered Show/Hide + Hover Tips (macOS)

- 日期：2026-12-02
- 状态：待批准
- 范围：`Sources/Tools/ToolRailController.swift`（必要时小幅调整 `Sources/Tools/ToolModel.swift` 中的 rail 常量）、`docs/PRODUCT_PROGRESS.md`
- 端：仅 macOS（Windows / Linux 目前还没有工具 rail，不做同步移植）

## 意图

悬停小猫出现的工具按钮目前是整块面板 0.12s 淡入淡出，缺少逐项出现/消失的层次感。给每个按钮加上便签列表同款的逐项入场/退场动画，并补上悬停提示（tips），让一排能力按钮出现和收起时更有节奏、也更易辨认。

## 现状

- 便签列表（`StickyNotesUI.swift:326-390`）：每行 `spring(0.34, 0.84)`，逐行延迟 `0.045s`，从上方 10pt、0.97 缩放、透明度 0→1；退场从下到上级联（每项 `0.03s`），`easeIn 0.18s`。
- 工具 rail（`ToolRailController.swift`）：`NSPanel` + `NSButton` 垂直排列，只有 `applyVisibility` 里整块 0.12s 的 alpha 动画；按钮已有系统 `toolTip`，但系统提示延迟长、样式与 rail 不一致，用户要求补自定义 tips。

## 方案选择

采用「方案 2 · 按工具栏位置微调的级联」：

- 视觉方向与便签一致：垂直方向入场（面板只有 54pt 宽，水平位移会被裁边）。
- 级联间隔缩短、时长加快，因为 rail 是悬停 0.2s 后出现的快捷工具栏，0.65s 的铺开节奏会显得迟滞。
- 已否决：完全照搬便签时长（太慢）；整块淡入 + 轻微上移（没有逐项层次，用户明确要“这一套”）。

## 动画规格

新增 `ToolRailAnimation` 常量（放在 `ToolRailController.swift` 内即可）：

| 阶段 | 时长 | 级联 | 位移 | 缩放 | 透明度 | 曲线 |
|---|---|---|---|---|---|---|
| 入场 | 0.30s | 0.03s，自上而下 | 从上方 10pt 落到 0 | 0.97 → 1 | 0 → 1 | ease-out，带轻微回弹 |
| 退场 | 0.16s | 0.025s，自下而上 | 向上 8pt | 1 → 0.97 | 1 → 0 | ease-in |

- 面板本体不再做 0.12s 整块淡入；`orderFront` 时面板 alpha 直接设为 1，由按钮承担动画。
- 退场开始后立即 `ignoresMouseEvents = true`，等最后一个按钮动画结束再 `orderOut`。
- 退场途中指针回到 rail（`stateMachine` 重新可见）时取消待执行的 `orderOut`，把按钮反向动画回可见，避免闪烁。
- `hideNow()`（猫隐藏、全屏、OBS、失焦等强制路径）保持瞬时，不播放动画。
- 系统「减少动态效果」开启时，入场/退场都改为瞬时状态切换。
- 动画实现用 `NSAnimationContext` + `allowsImplicitAnimation` 驱动 `alphaValue` 与 layer `transform`（位移 + 缩放），不改变按钮 frame，避免影响命中区域与拖放。
- `rebuildIfNeeded` 重建按钮时按当前可见状态直接落位（可见即静态显示，隐藏即 alpha 0），不误播动画。

## Hover Tips

- 新增 `ToolRailTipPanel`：无边框、非激活、`ignoresMouseEvents = true` 的独立小面板，层级比 rail 高一级，沿用 rail 的 `collectionBehavior`，避免被 54pt 窄面板裁切，也不挡桌面点击。
- 内容为工具标题（`tool.title`，已本地化）。
- 样式与 rail 一致：深色底（约 `#15151A`、0.94 不透明）、暖杏 1px 描边、圆角 7、11pt medium 奶油色文字。
- 悬停按钮立即显示（与截图工具栏的自绘 tip 行为一致）；离开按钮、rail 收起、重建按钮、点击按钮/右键菜单、所属面板失焦时立即隐藏。
- 位置：垂直居中对齐按钮，放在**远离小猫的一侧**；超出屏幕 `visibleFrame` 时翻到另一侧并做垂直夹取。
- 移除按钮上的系统 `toolTip`，只保留 `setAccessibilityLabel`，避免系统 tip 与自绘 tip 重叠。

## 非目标

- 不改便签列表动画。
- 不改 Windows / Linux（暂无工具 rail）。
- 不新增工具、不改工具排序或配置格式。
- 不改 rail 的悬停显隐延时（`showDelay 0.20s` / `hideDelay 0.40s`）。

## 验收

- 悬停小猫 0.2s 后，按钮自上而下逐个弹出；移开后自下而上逐个收起，随后面板消失。
- 8 个按钮时总入场约 0.5s、总退场约 0.35s，节奏轻快不拖沓。
- 快速进出、动画中途重新悬停不闪烁、不残留半透明按钮。
- 每个按钮悬停出现对应中文/英文/俄文 tips，位置不越出屏幕，不遮挡按钮点击。
- 文件拖放高亮、右键菜单、点击启动工具、全屏/OBS/隐藏猫等路径行为不变。
- 通过 `bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`./build.sh`。
- 更新 `docs/PRODUCT_PROGRESS.md` 的未发布记录。

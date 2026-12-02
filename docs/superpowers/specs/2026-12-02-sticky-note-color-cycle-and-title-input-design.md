# 便签：新建颜色循环 + 展开态标题输入框（设计）

- 日期：2026-12-02
- 范围：macOS 便签工具（`Sources/Tools/StickyNotes*.swift`、`Sources/OverlayWindow.swift`、`Sources/Tools/ToolModel.swift`）
- 状态：已与用户确认

## 1. 意图与原因

1. **新建便签自动轮换颜色**：现在每张新便签都使用同一个“默认颜色”，连续新建时一片同色，难以区分。用户希望新建时读取列表里上一条便签的颜色，使用调色板中的下一个颜色，按图定顺序循环：
   `lemon → peach → rose → lilac → sky → mint → sand → slate → lemon …`
   该顺序已经存在于 `StickyNoteColor.all`，无需改动色值。
2. **默认颜色设置退场**：既然颜色由列表自动决定，设置里的“默认便签颜色”不再有意义。用户确认彻底移除该设置项与相关配置/偏好，空列表时固定从第一个颜色 `lemon` 开始。
3. **展开态标题要像输入框**：展开卡顶栏其实已有可编辑标题 `TextField`，但使用完全透明的 plain 样式，用户不知道可以点进去改名。需要在展开态把它显示成明显的输入框；收起态保持纯文字标题。

## 2. 目标与非目标

**目标**

- 所有新建入口（rail `+`、列表底部“+ 新建”、`⌘N`、极速速记、全部便签窗口新建、删空后的空白占位）颜色行为一致。
- 新便签颜色 = 新建前列表第一条（`activeNotes.first`，即即将被新便签挤下去的那条）的颜色 + 1，按 8 色回绕。
- 列表为空时固定使用 `StickyNoteColor.all[0]`（`lemon`）。
- 移除设置行、`ToolPreferences.defaultNoteColor` 覆盖、`sticky-notes.json` 的 `defaultColor` 字段与播种值，以及内部 `defaultColorIndex` 传参。
- 展开态标题输入框：圆角 6pt、淡墨色底（`ink` 6%）、1px 描边（`ink` 16%）、高约 22pt，title 为空时沿用 `displayTitle` 浅色占位。

**非目标**

- 不改变 8 色具体色值、顺序或 `notes.json` 的 `color` 字段格式。
- 不改变收起态窄条标题的外观（仍为纯文字，点击展开）。
- 不新增颜色设置项、开关或配置项。
- 不处理 Windows / Linux（便签工具目前仅 macOS 实现）。

**反目标（即失败）**

- 新建颜色仍被旧 `defaultColor` 配置或旧偏好覆盖，与“默认第一个颜色”矛盾。
- 旧 `notes.json` / 旧 `KuroCat.ToolOverrides` 因字段移除而解码失败。
- 展开态输入框挤压顶栏图标或导致标题不可编辑。
- 任何已有便签颜色被迁移或改写。

## 3. 方案与取舍

**颜色归属与移除范围**

- **A（已选）彻底移除默认颜色配置**：删除设置行、偏好覆盖、JSON 配置项与内部参数，空列表固定回退 `lemon`。旧 JSON 中的 `defaultColor` 作为未知键被忽略。代价是改动面较大，但不会留下无法从 UI 修改的死配置。
- B 只删设置行：改动小，但旧配置仍能改变第一张便签颜色，与需求矛盾；不采用。

**标题输入框**

只有一种合理做法：保留现有 `TextField` 与 `titleBinding`，只改外观与容器；收起态不参与。不需要新增编辑器或状态。

## 4. 具体设计

### 4.1 颜色循环

在 `StickyNotesStore` 内新增统一的取色逻辑：

```swift
var nextNoteColorIndex: Int {
    let count = StickyNoteColor.all.count
    guard count > 0 else { return 0 }
    guard let previous = activeNotes.first else { return 0 }
    return (previous.color + 1) % count
}
```

- 该属性保持 internal 而非 private：极速速记浮框的“新便签”颜色圆点需要预览与真正创建一致的颜色。
- `create()` 不再接收颜色参数，直接使用 `nextNoteColorIndex`；`makeBlankNote()` 同样调用它。
- `create` 仍把 `order` 设为当前最小 `order - 1`，新便签在列表顶部；因此“上一条”在创建前就是 `activeNotes.first`。
- 已归档便签不在 `activeNotes` 中，自然不参与。
- 用户拖拽排序或手动改色后，下一次新建按当时列表顶部的颜色继续。
- `softDelete` 不再接收 `defaultColorIndex`；删除最后一张时的空白占位走统一逻辑，空列表得到 `lemon`。

### 4.2 移除默认颜色配置

- `StickyNotesOptions`：删除 `defaultColorKey`、`defaultColorIndex`，不再解析 `config.options["defaultColor"]`。
- `ToolPreferences.Overrides`：删除 `defaultColor` 字段、CodingKey 与解码；删除 `defaultNoteColor(for:fallback:)`、`setDefaultNoteColor(_:for:)`。旧 JSON 中残留键被忽略，其他覆盖字段不受影响。
- `StickyNotesTool` / `StickyNotesUI` / `StickyNotesExtras`：删除 `defaultColorIndex` 属性与全部传参；新建、极速速记预览、钉住管理器、全部便签窗口改为无参创建。
- `ToolConfigLoader.ensureDefaultStickyNotesIfNeeded`：播种配置中删除 `"defaultColor": "lemon"`。
- `OverlayWindow`：删除“默认便签颜色”行、`noteColorPopup` 属性、`onNoteColorChanged` 选择器；便签设置卡 `rows: 6 → 5`，后续行的 `y` 坐标整体上移一行。
- 文档：`docs/tools-module.md` 删除 `defaultColor` 配置说明与设置项描述；`docs/PRODUCT_PROGRESS.md` 记录本次变更。

### 4.3 展开态标题输入框

在 `StickyNoteCardView.header(_:)` 中，把现有 `ZStack { 占位文字 + TextField }` 包进：

- `RoundedRectangle(cornerRadius: 6, style: .continuous)` 底色 `note.palette.ink.opacity(0.06)`；
- 叠加 1px 描边 `note.palette.ink.opacity(0.16)`；
- 水平内边距约 7pt、高度 22pt，保持顶栏总高 32pt 不变；
- 占位文字与输入文字样式沿用现有逻辑，仅调整容器；
- 收起态（窄条）不变。

顶栏为共享组件，因此叠卡展开态、钉住浮窗、“全部便签”详情都会出现同一输入框，保持视觉一致。

## 5. 测试与验证

`tests/tools/main.swift` 新增/调整：

- 空 store：`create()` 颜色为 `0`（lemon）。
- 连续新建：`lemon → peach → rose`。
- `slate` 顶部时新建回绕到 `lemon`（例如把第一张设为 7 或连续新建 8 张）。
- 顶部便签手动改色后，新便签跟随其后一位。
- 归档顶部便签后，按新的 `activeNotes.first` 计算。
- 删除/移除 `defaultColor` 相关旧断言，改为断言 `StickyNotesOptions` 不再包含颜色字段、旧 `ToolOverrides` JSON 仍可解码其他字段。
- 标题输入框为 SwiftUI 视觉改动，由 `./build.sh` 与 `bash scripts/check-tools.sh` 覆盖编译；手工核对展开态外观。

提交前按 AGENTS.md 运行：`bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`bash scripts/check-tools.sh`、`./build.sh`。

# 便签 460×380、钉住边缘缩放与按钮提示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把展开卡与钉住默认尺寸改为 Noty 中档 `460×380`，让钉住卡片四边 / 四角可拖拽缩放，并给顶栏 / 底栏图标补自绘深色提示。

**Architecture:** 尺寸改动集中到 `StickyNotesDeckLayout` 与三处钉住默认值；缩放在 `PinnedNotePanel` 上加一层透明 `PinnedResizeHandleView`，用纯函数 `PinnedResizeEdge` 计算窗口 frame；提示用独立的 `StickyNoteTipController` + `NSPanel`，由 `StickyNoteHoverButtonStyle` 的 `tip` 参数驱动。

**Tech Stack:** Swift 5 / AppKit / SwiftUI；测试为 `tests/tools/main.swift` 自建断言，由 `scripts/check-tools.sh` 编译运行。

**Spec:** `docs/superpowers/specs/2026-12-03-sticky-note-size-resize-tips-design.md`

## Global Constraints

- 便签工具仅 macOS；不改 Windows / Linux。
- 展开卡与钉住默认尺寸 `460×380`；已有 `pinnedWidth/Height` 不迁移、不重置；钉住缩放下限卡片 `280×220`。
- 缩放热区只占卡片外圈：四边内侧 `6pt`、四角 `12pt 宽 × 6pt 高`；内部事件必须透传。
- 提示样式与工具 rail 一致：深色底、暖杏 1px 描边、奶油色 11pt、圆角 7；不抢鼠标事件。
- 不改变折叠窄条 `212`、字体、正文排版、`notes.json` 格式与悬停预览策略。
- 提交前运行 `bash scripts/check-rig.sh`、`bash scripts/check-skins.sh`、`bash scripts/check-eye-closure.sh`、`bash scripts/check-tools.sh`、两个 C++ 测试与 `./build.sh`。

## Review Focus

- 460 宽展开卡在 1440×900 与小屏上不得超出屏幕；靠边展开时面板钳制仍生效。
- 钉住缩放拖动左 / 下边时对侧边必须固定，达到 `280×220` 后不得继续缩小或跳动；松手后尺寸必须持久化。
- 缩放热区不得吃掉标题点击、正文点击、底栏按钮或顶栏拖拽；四边 / 四角光标必须正确。
- 提示面板不得被卡片裁切、不得挡住按钮点击；快速从一个按钮移到另一个时不得残留旧提示。
- 系统 `.help` 与自绘提示不得同时出现；移除 `.help` 的按钮必须有 `accessibilityLabel`。
- 尺寸增大后顶栏 / 底栏布局、标题框与保存状态仍正常。

---

### Task 1: 尺寸常量与钉住默认值

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift:113-121`（`StickyNotesDeckLayout`）、`:1308-1310`（`createPinnedNote`）
- Modify: `Sources/Tools/StickyNotesExtras.swift:801`
- Modify: `Sources/Tools/StickyNotesTool.swift:398-400`
- Test: `tests/tools/main.swift:1447-1557`

**Interfaces:**
- Produces: `StickyNotesDeckLayout.cardWidth: CGFloat = 460`
- Produces: `StickyNotesDeckLayout.cardHeight: CGFloat = 380`
- Produces: `StickyNotesDeckLayout.defaultPinnedSize: CGSize`（等于 `460×380`）

- [ ] **Step 1: 先更新测试期望**

在 `tests/tools/main.swift` 中：

```swift
check(StickyNotesDeckLayout.cardWidth == 460, "deck card width")
check(StickyNotesDeckLayout.cardHeight == 380, "deck card height")
check(
    StickyNotesDeckLayout.defaultPinnedSize == CGSize(width: 460, height: 380),
    "pinned default matches the Noty medium size"
)
```

同一区块内把展开面板期望改为：

```swift
check(middle.width == 484, "expanded deck panel width includes shadow insets")
check(middle.height == 560, "middle expansion adds card, gaps and both breathing margins")
check(top.height == 556, "top expansion omits the upper breathing margin")
```

`anchoredResizeFrame` 用例改为 `newSize: CGSize(width: 484, height: 560)`，并更新：

```swift
check(resized.origin.y == 144, "expanding grows downward from the fixed top edge")
```

`expandedPanel` 高度改为 `560`（`CGRect(x: 640, y: 100, width: 484, height: 560)`）；`shifted.maxY` 的期望仍为 `220`（面板高度与卡片高度同步增加，行位置不变）。

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译失败（找不到 `defaultPinnedSize`）或尺寸断言失败。

- [ ] **Step 3: 实现常量与默认值**

`StickyNotesDeckLayout`：

```swift
static let cardWidth: CGFloat = 460
static let cardHeight: CGFloat = 380
static let defaultPinnedSize = CGSize(width: cardWidth, height: cardHeight)
```

三处钉住默认尺寸统一改为：

```swift
width: note.pinnedWidth ?? StickyNotesDeckLayout.defaultPinnedSize.width,
height: note.pinnedHeight ?? StickyNotesDeckLayout.defaultPinnedSize.height
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesExtras.swift Sources/Tools/StickyNotesTool.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): match Noty medium note size"
```

---

### Task 2: 钉住缩放纯函数与单测

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift`（`PinnedNotePanel` 之后）
- Test: `tests/tools/main.swift`（末尾 `if failures > 0` 之前）

**Interfaces:**
- Produces: `enum PinnedResizeEdge`，含 `case top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight` 与 `func resizedFrame(_ frame: CGRect, delta: CGSize, minSize: CGSize) -> CGRect`

- [ ] **Step 1: 写失败测试**

```swift
// MARK: - Pinned note resize math

do {
    let base = CGRect(x: 100, y: 200, width: 400, height: 300)
    let minSize = CGSize(width: 300, height: 200)

    check(
        PinnedResizeEdge.right.resizedFrame(base, delta: CGSize(width: 20, height: 0), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 420, height: 300),
        "right edge grows width"
    )
    check(
        PinnedResizeEdge.left.resizedFrame(base, delta: CGSize(width: 20, height: 0), minSize: minSize)
            == CGRect(x: 120, y: 200, width: 380, height: 300),
        "left edge moves origin and shrinks width"
    )
    check(
        PinnedResizeEdge.bottom.resizedFrame(base, delta: CGSize(width: 0, height: 10), minSize: minSize)
            == CGRect(x: 100, y: 210, width: 400, height: 290),
        "bottom edge moves origin and shrinks height"
    )
    check(
        PinnedResizeEdge.top.resizedFrame(base, delta: CGSize(width: 0, height: 10), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 400, height: 310),
        "top edge grows height"
    )
    check(
        PinnedResizeEdge.left.resizedFrame(base, delta: CGSize(width: 200, height: 0), minSize: minSize)
            == CGRect(x: 200, y: 200, width: 300, height: 300),
        "left edge clamps to minimum width"
    )
    check(
        PinnedResizeEdge.right.resizedFrame(base, delta: CGSize(width: -200, height: 0), minSize: minSize)
            == CGRect(x: 100, y: 200, width: 300, height: 300),
        "right edge clamps to minimum width"
    )
    check(
        PinnedResizeEdge.bottomLeft.resizedFrame(base, delta: CGSize(width: -30, height: 20), minSize: minSize)
            == CGRect(x: 70, y: 220, width: 430, height: 280),
        "bottom-left corner adjusts both axes"
    )
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash scripts/check-tools.sh`
Expected: 编译失败，找不到 `PinnedResizeEdge`。

- [ ] **Step 3: 实现辅助枚举**

```swift
enum PinnedResizeEdge {
    case top, bottom, left, right
    case topLeft, topRight, bottomLeft, bottomRight

    var movesLeft: Bool { self == .left || self == .topLeft || self == .bottomLeft }
    var movesRight: Bool { self == .right || self == .topRight || self == .bottomRight }
    var movesBottom: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }
    var movesTop: Bool { self == .top || self == .topLeft || self == .topRight }

    func resizedFrame(
        _ frame: CGRect,
        delta: CGSize,
        minSize: CGSize
    ) -> CGRect {
        var minX = frame.minX
        var maxX = frame.maxX
        var minY = frame.minY
        var maxY = frame.maxY

        if movesLeft { minX += delta.width }
        if movesRight { maxX += delta.width }
        if movesBottom { minY += delta.height }
        if movesTop { maxY += delta.height }

        if maxX - minX < minSize.width {
            if movesLeft { minX = maxX - minSize.width }
            else { maxX = minX + minSize.width }
        }
        if maxY - minY < minSize.height {
            if movesBottom { minY = maxY - minSize.height }
            else { maxY = minY + minSize.height }
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): add pinned resize frame math"
```

---

### Task 3: 钉住四边 / 四角拖拽缩放

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift`（`PinnedNotePanel` 之后、`PinnedNoteView` 之前；`PinnedNoteManager.present`）

**Interfaces:**
- Consumes: `PinnedResizeEdge.resizedFrame(_:delta:minSize:)`（Task 2）
- Produces: `PinnedResizeHandleView: NSView`，含 `weak var panel: PinnedNotePanel?` 与 `var onResizeEnd: (() -> Void)?`

- [ ] **Step 1: 实现 `PinnedResizeHandleView`**

```swift
@available(macOS 15.0, *)
final class PinnedResizeHandleView: NSView {
    weak var panel: PinnedNotePanel?
    var onResizeEnd: (() -> Void)?

    private var activeEdge: PinnedResizeEdge?
    private var initialFrame: CGRect = .zero
    private var initialMouse: NSPoint = .zero
    private let edgeThickness: CGFloat = 6
    private let cornerSize: CGFloat = 12

    override var isFlipped: Bool { true }

    private var cardRect: CGRect {
        let inset = PinnedNotePanel.shadowInset
        return CGRect(
            x: bounds.minX + inset.left,
            y: bounds.minY + inset.top,
            width: bounds.width - inset.left - inset.right,
            height: bounds.height - inset.top - inset.bottom
        )
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        return edge(at: local) != nil ? self : nil
    }

    override func resetCursorRects() {
        let card = cardRect
        let t = edgeThickness
        let c = cornerSize
        addCursorRect(CGRect(x: card.minX, y: card.minY, width: c, height: c), cursor: cursor(for: .topLeft))
        addCursorRect(CGRect(x: card.maxX - c, y: card.minY, width: c, height: c), cursor: cursor(for: .topRight))
        addCursorRect(CGRect(x: card.minX, y: card.maxY - c, width: c, height: c), cursor: cursor(for: .bottomLeft))
        addCursorRect(CGRect(x: card.maxX - c, y: card.maxY - c, width: c, height: c), cursor: cursor(for: .bottomRight))
        addCursorRect(CGRect(x: card.minX + c, y: card.minY, width: card.width - 2 * c, height: t), cursor: cursor(for: .top))
        addCursorRect(CGRect(x: card.minX + c, y: card.maxY - t, width: card.width - 2 * c, height: t), cursor: cursor(for: .bottom))
        addCursorRect(CGRect(x: card.minX, y: card.minY + c, width: t, height: card.height - 2 * c), cursor: cursor(for: .left))
        addCursorRect(CGRect(x: card.maxX - t, y: card.minY + c, width: t, height: card.height - 2 * c), cursor: cursor(for: .right))
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel,
              let edge = edge(at: convert(event.locationInWindow, from: nil)) else { return }
        activeEdge = edge
        initialFrame = panel.frame
        initialMouse = NSEvent.mouseLocation
        panel.makeKey()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel, let activeEdge else { return }
        let current = NSEvent.mouseLocation
        let delta = CGSize(
            width: current.x - initialMouse.x,
            height: current.y - initialMouse.y
        )
        panel.setFrame(
            activeEdge.resizedFrame(initialFrame, delta: delta, minSize: panel.minSize),
            display: true
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard activeEdge != nil else { return }
        activeEdge = nil
        onResizeEnd?()
    }

    private func edge(at point: NSPoint) -> PinnedResizeEdge? {
        let card = cardRect
        guard card.contains(point) else { return nil }
        let t = edgeThickness
        let c = cornerSize
        let nearLeft = point.x <= card.minX + t
        let nearRight = point.x >= card.maxX - t
        let nearTop = point.y <= card.minY + t
        let nearBottom = point.y >= card.maxY - t
        let cornerLeft = point.x <= card.minX + c
        let cornerRight = point.x >= card.maxX - c
        let cornerTop = point.y <= card.minY + c
        let cornerBottom = point.y >= card.maxY - c
        if cornerLeft && cornerTop { return .topLeft }
        if cornerRight && cornerTop { return .topRight }
        if cornerLeft && cornerBottom { return .bottomLeft }
        if cornerRight && cornerBottom { return .bottomRight }
        if nearLeft { return .left }
        if nearRight { return .right }
        if nearTop { return .top }
        if nearBottom { return .bottom }
        return nil
    }

    private func cursor(for edge: PinnedResizeEdge) -> NSCursor {
        let position: NSCursor.FrameResizePosition
        switch edge {
        case .top: position = .top
        case .bottom: position = .bottom
        case .left: position = .left
        case .right: position = .right
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        case .bottomLeft: position = .bottomLeft
        case .bottomRight: position = .bottomRight
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }
}
```

- [ ] **Step 2: 在 `PinnedNoteManager.present` 中挂载手柄层**

把 `panel.contentView = NSHostingView(rootView: PinnedNoteView(...))` 改为容器 + hosting + handles：

```swift
let container = NSView(frame: NSRect(origin: .zero, size: panel.frame.size))
container.autoresizingMask = [.width, .height]

let hosting = NSHostingView(rootView: PinnedNoteView(
    noteID: noteID,
    store: store,
    model: model,
    onUnpin: { [weak self] in self?.dismiss(noteID) },
    onNewNote: { [weak self] in self?.createPinnedNote(store: store) },
    onDelete: { [weak self] in
        store.softDelete(id: noteID)
        self?.dismiss(noteID)
    },
    onClose: { [weak self] in self?.dismiss(noteID) },
    onArchive: { [weak self] in
        store.setArchived(true, id: noteID)
        self?.dismiss(noteID)
    },
    onOpenLibrary: {
        StickyNotesLibraryWindow.shared(for: store.storageDir).show(
            mode: .all,
            store: store
        )
    },
    onModalPanelVisibilityChanged: { [weak panel] visible in
        panel?.level = visible ? .normal : level
    }
))
hosting.frame = container.bounds
hosting.autoresizingMask = [.width, .height]
container.addSubview(hosting)

let handles = PinnedResizeHandleView(frame: container.bounds)
handles.autoresizingMask = [.width, .height]
handles.panel = panel
handles.onResizeEnd = { [weak self, weak panel] in
    guard let self, let panel else { return }
    self.persistFrame(for: panel)
}
container.addSubview(handles)

panel.contentView = container
```

保留 `panel.contentView?.layoutSubtreeIfNeeded()` 与 `store.setPinned(...)`。

- [ ] **Step 3: 编译并运行工具测试**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 4: 构建**

Run: `./build.sh`
Expected: `==> Built successfully: …/KuroCat-Toolbox.app`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift
git commit -m "feat(sticky-notes): resize pinned notes from card edges and corners"
```

---

### Task 4: 自绘按钮提示

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift`（`StickyNoteHoverButtonStyle` 附近、`footer` 三个按钮）
- Modify: `Sources/Tools/StickyNotesEditor.swift`（`iconButton`、`footerButton`）

**Interfaces:**
- Produces: `StickyNoteTipController.shared.scheduleShow(_ text: String, owner: UUID)`、`hide(owner: UUID)`
- Produces: `StickyNoteHoverButtonStyle.tip: String? = nil`

- [ ] **Step 1: 实现提示面板与 controller**

在 `StickyNotesUI.swift` 的 `StickyNoteHoverButtonStyle` 之前加入：

```swift
private enum StickyNoteTipPalette {
    static let fill = NSColor(calibratedRed: 0.075, green: 0.075, blue: 0.09, alpha: 0.95)
    static let border = NSColor(srgbRed: 1.00, green: 0.82, blue: 0.68, alpha: 0.32)
    static let text = NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.90, alpha: 1)
}

private final class StickyNoteTipLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class StickyNoteTipPanel: NSPanel {
    private let plate = NSView()
    private let label = StickyNoteTipLabel(labelWithString: "")
    private static let maxTextWidth: CGFloat = 240

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        ignoresMouseEvents = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSView(frame: .zero)

        plate.wantsLayer = true
        plate.layer?.backgroundColor = StickyNoteTipPalette.fill.cgColor
        plate.layer?.cornerRadius = 7
        plate.layer?.cornerCurve = .continuous
        plate.layer?.borderWidth = 1
        plate.layer?.borderColor = StickyNoteTipPalette.border.cgColor
        contentView?.addSubview(plate)

        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = StickyNoteTipPalette.text
        label.alignment = .center
        label.isBordered = false
        label.isEditable = false
        label.drawsBackground = false
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        contentView?.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(text: String, near mouse: NSPoint) {
        label.stringValue = text
        label.sizeToFit()
        let textWidth = min(label.frame.width, Self.maxTextWidth)
        let size = CGSize(width: textWidth + 16, height: 22)
        label.frame = CGRect(x: 8, y: 4, width: textWidth, height: 14)

        var origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y + 18)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            if origin.y + size.height > visible.maxY {
                origin.y = mouse.y - size.height - 18
            }
            origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)
            origin.y = min(max(origin.y, visible.minY + 4), visible.maxY - size.height - 4)
        }

        setFrame(CGRect(origin: origin, size: size), display: true)
        plate.frame = CGRect(origin: .zero, size: size)
        orderFrontRegardless()
    }

    func hideTip() {
        orderOut(nil)
    }
}

final class StickyNoteTipController {
    static let shared = StickyNoteTipController()

    private let panel = StickyNoteTipPanel()
    private var currentOwner: UUID?
    private var showWork: DispatchWorkItem?

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hideAll()
        }
    }

    func scheduleShow(_ text: String, owner: UUID) {
        showWork?.cancel()
        currentOwner = owner
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentOwner == owner else { return }
            self.panel.present(text: text, near: NSEvent.mouseLocation)
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func hide(owner: UUID) {
        guard currentOwner == owner else { return }
        showWork?.cancel()
        showWork = nil
        currentOwner = nil
        panel.hideTip()
    }

    private func hideAll() {
        showWork?.cancel()
        showWork = nil
        currentOwner = nil
        panel.hideTip()
    }
}
```

- [ ] **Step 2: 给 `StickyNoteHoverButtonStyle` 增加 `tip`**

```swift
var tip: String? = nil
```

在 `makeBody` 传给 body；body 增加 `let tip: String?` 与：

```swift
@State private var tipOwner = UUID()
```

把 `onHover` 改为：

```swift
.onHover { hovering in
    isHovered = hovering
    guard let tip, isEnabled else {
        if tip != nil {
            StickyNoteTipController.shared.hide(owner: tipOwner)
        }
        return
    }
    if hovering {
        StickyNoteTipController.shared.scheduleShow(tip, owner: tipOwner)
    } else {
        StickyNoteTipController.shared.hide(owner: tipOwner)
    }
}
.onDisappear {
    if tip != nil {
        StickyNoteTipController.shared.hide(owner: tipOwner)
    }
}
```

- [ ] **Step 3: 给目标按钮传提示并移除 `.help`**

`StickyNotesEditor.iconButton`：

```swift
.buttonStyle(StickyNoteHoverButtonStyle(
    shape: .roundedRect(cornerRadius: 6),
    tint: ink,
    tip: help
))
.accessibilityLabel(help)
```

`StickyNotesEditor.footerButton`：

```swift
.buttonStyle(StickyNoteHoverButtonStyle(
    shape: .roundedRect(cornerRadius: 6),
    tint: note.palette.ink,
    tip: help
))
.accessibilityLabel(help)
```

`StickyNotesUI.footer(overflowCount:)` 三个按钮：在函数开头定义：

```swift
let newHelp = L("新建便签", "New Note", "Новая заметка")
let overflowHelp = L("显示其余便签", "Show Remaining Notes", "Показать остальные заметки")
let allHelp = L("全部便签与归档…", "All Notes & Archive…", "Все заметки и архив…")
```

三个 `.help(...)` 改为 `.accessibilityLabel(...)`，并在各自 `.buttonStyle` 加 `tip: newHelp` / `tip: overflowHelp` / `tip: allHelp`。

- [ ] **Step 4: 编译并运行工具测试**

Run: `bash scripts/check-tools.sh`
Expected: 输出 `all tool tests passed`。

- [ ] **Step 5: 提交**

```bash
git add Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesEditor.swift
git commit -m "feat(sticky-notes): add custom hover tips to note controls"
```

---

### Task 5: 文档与全套校验

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md`

- [ ] **Step 1: 更新产品进度文档**

在「未发布」小节新增：

```markdown
#### 便签尺寸、钉住缩放与按钮提示（macOS）
- **尺寸对齐 Noty**：展开卡与钉住浮窗默认尺寸改为 Noty 中档 `460×380`；已有 `pinnedWidth/Height` 的便签保留各自尺寸。
- **钉住四边 / 四角缩放**：钉住浮窗在可见卡片外圈增加 6pt 边 / 12pt 宽 × 6pt 高角拖拽手柄与对应光标，拖动即连续缩放，下限 `280×220`，松手持久化；内部点击与顶栏拖拽不受影响。
- **按钮提示**：顶栏钉住 / 待办 / 查找 / 收起、底栏归档 / 全部 / 新建 / 删除 / 关闭与叠卡底部按钮补充自绘深色提示（暖杏描边、奶油色 11pt），悬停约 0.25s 后显示在光标上方并自动翻边 / 钳制。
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

Expected: 全部 exit 0；`all tool tests passed`；`==> Built successfully`。

- [ ] **Step 3: 提交**

```bash
git add docs/PRODUCT_PROGRESS.md docs/superpowers/specs/2026-12-03-sticky-note-size-resize-tips-design.md docs/superpowers/plans/2026-12-03-sticky-note-size-resize-tips.md
git commit -m "docs(sticky-notes): record size, resize, and tip changes"
```

# Tool Rail Staggered Show/Hide + Hover Tips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the tool rail's whole-panel fade with a per-button staggered entrance/exit animation and add styled hover tips for every rail button.

**Architecture:** Pure timing and tip-placement math goes in `ToolModel.swift` (`ToolRailAnimation`, `ToolRailTipLayout`) and is covered by `tests/tools/main.swift`. `ToolRailController.swift` consumes that math: it animates each `ToolRailButton`'s `alphaValue` + layer `transform` through `NSAnimationContext`, and shows a separate click-through `ToolRailTipPanel` on button hover.

**Tech Stack:** Swift 5, AppKit (`NSPanel`, `NSButton`, `NSAnimationContext`), Core Animation layer transforms, existing `scripts/check-tools.sh` test harness.

**Spec:** `docs/superpowers/specs/2026-12-02-tool-rail-staggered-animation-design.md`

## Global Constraints

- macOS only. Do not touch `StickyNotes*`, `Screenshots*`, Windows, or Linux sources.
- Rail geometry stays as-is: `buttonSize 44×44`, `spacing 6`, `padding 5`, `maximumTools 8`, rail width `54`.
- Entrance: duration `0.30s`, stagger `0.03s` top→bottom, offset `10pt` down into place, scale `0.97 → 1`, alpha `0 → 1`.
- Exit: duration `0.16s`, stagger `0.025s` bottom→top, offset `8pt` up, scale `1 → 0.97`, alpha `1 → 0`.
- When `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is true, show/hide is instantaneous.
- Tips: dark plate, cream text, warm 1px border, corner radius `7`, 11pt medium; gap `6pt`, screen edge inset `4pt`; text is `tool.title`.
- Keep `setAccessibilityLabel` on buttons; remove the native `toolTip` so two tip systems never overlap.
- Verification commands: `bash scripts/check-tools.sh`, `bash scripts/check-rig.sh`, `bash scripts/check-skins.sh`, `bash scripts/check-eye-closure.sh`, `KUROCAT_ARCH_ONLY=arm64 ./build.sh`.

## Review Focus

- Rapid re-hover during the 0.16–0.35s exit cascade must not leave invisible-but-clickable buttons or a panel that never returns.
- Reduced-motion enabled must still show and hide the full rail immediately, with buttons clickable.
- A rail on the left side or at a screen edge must place tips on the open side, flip when needed, and clamp inside `visibleFrame`.
- Tools added/removed through the context menu while the rail is visible must rebuild into the correct final state, with no stale tip.
- Click, right-click, and file-drop hit targets must keep working during and after the entrance animation; the tip panel must never intercept clicks.

---

### Task 1: Animation and tip-placement math

**Files:**
- Modify: `Sources/Tools/ToolModel.swift` (add both structs immediately after `ToolRailLayout`, before `ToolRailStateMachine`)
- Test: `tests/tools/main.swift` (add a `// MARK: - Tool rail staggered animation + tips` section after the existing rail tests at `// MARK: - Task 5`)

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `ToolRailAnimation.entranceDuration: TimeInterval` = `0.30`
  - `ToolRailAnimation.entranceStagger: TimeInterval` = `0.03`
  - `ToolRailAnimation.entranceOffset: CGFloat` = `10`
  - `ToolRailAnimation.entranceScale: CGFloat` = `0.97`
  - `ToolRailAnimation.exitDuration: TimeInterval` = `0.16`
  - `ToolRailAnimation.exitStagger: TimeInterval` = `0.025`
  - `ToolRailAnimation.exitOffset: CGFloat` = `8`
  - `ToolRailAnimation.exitScale: CGFloat` = `0.97`
  - `ToolRailAnimation.entranceDelay(forIndex index: Int) -> TimeInterval`
  - `ToolRailAnimation.exitDelay(forIndex index: Int, count: Int) -> TimeInterval`
  - `ToolRailAnimation.totalEntranceDuration(count: Int) -> TimeInterval`
  - `ToolRailAnimation.totalExitDuration(count: Int) -> TimeInterval`
  - `ToolRailTipLayout.gap: CGFloat` = `6`, `.edgeInset: CGFloat` = `4`, `.padding: CGSize` = `(8, 5)`, `.minimumSize: CGSize` = `(30, 22)`
  - `ToolRailTipLayout.tipSize(forTextWidth textWidth: CGFloat, textHeight: CGFloat) -> CGSize`
  - `ToolRailTipLayout.frame(buttonFrame: CGRect, railFrame: CGRect, tipSize: CGSize, visibleFrame: CGRect, preferLeft: Bool) -> CGRect` — all rects in screen coordinates, origin bottom-left.

- [ ] **Step 1: Write the failing tests**

Append to `tests/tools/main.swift`:

```swift
// MARK: - Tool rail staggered animation + tips

check(ToolRailAnimation.entranceDelay(forIndex: 0) == 0, "first rail button enters immediately")
check(abs(ToolRailAnimation.entranceDelay(forIndex: 3) - 0.09) < 1e-9, "rail entrance cascades by 0.03s")
check(abs(ToolRailAnimation.exitDelay(forIndex: 0, count: 4) - 0.075) < 1e-9, "top rail button exits last")
check(ToolRailAnimation.exitDelay(forIndex: 3, count: 4) == 0, "bottom rail button exits first")
check(ToolRailAnimation.exitDelay(forIndex: 99, count: 4) == 0, "exit delay clamps out-of-range index")
check(ToolRailAnimation.exitDelay(forIndex: 0, count: 0) == 0, "empty rail exit delay is zero")
check(
    abs(ToolRailAnimation.totalEntranceDuration(count: 8) - (7 * 0.03 + 0.30)) < 1e-9,
    "8-button entrance total"
)
check(
    abs(ToolRailAnimation.totalExitDuration(count: 8) - (7 * 0.025 + 0.16)) < 1e-9,
    "8-button exit total"
)
check(ToolRailAnimation.totalEntranceDuration(count: 0) == 0, "empty rail entrance total is zero")

check(
    ToolRailTipLayout.tipSize(forTextWidth: 10, textHeight: 8) == ToolRailTipLayout.minimumSize,
    "tiny tip text uses minimum size"
)
check(
    ToolRailTipLayout.tipSize(forTextWidth: 60, textHeight: 20)
        == CGSize(width: 76, height: 30),
    "tip size adds padding"
)

let tipVisible = CGRect(x: 0, y: 0, width: 1440, height: 900)
let tipButton = CGRect(x: 500, y: 400, width: 44, height: 44)
let tipRail = CGRect(x: 495, y: 300, width: 54, height: 250)
let tipSize = CGSize(width: 80, height: 24)

let rightTip = ToolRailTipLayout.frame(
    buttonFrame: tipButton,
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(rightTip.minX == tipRail.maxX + ToolRailTipLayout.gap, "tip opens on the rail's open side")
check(rightTip.midY == tipButton.midY, "tip is vertically centered on its button")
check(rightTip.size == tipSize, "tip keeps its fitted size")

let leftTip = ToolRailTipLayout.frame(
    buttonFrame: tipButton,
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: true
)
check(leftTip.maxX == tipRail.minX - ToolRailTipLayout.gap, "tip opens left when the rail is left of the cat")

let edgeRail = CGRect(x: 1380, y: 300, width: 54, height: 250)
let flippedTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 1385, y: 400, width: 44, height: 44),
    railFrame: edgeRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(flippedTip.maxX <= tipVisible.maxX - ToolRailTipLayout.edgeInset, "tip flips away from the screen edge")
check(flippedTip.minX >= tipVisible.minX + ToolRailTipLayout.edgeInset, "flipped tip stays on screen")

let topTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 500, y: 870, width: 44, height: 44),
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(topTip.maxY <= tipVisible.maxY - ToolRailTipLayout.edgeInset, "tip clamps below the top screen edge")

let bottomTip = ToolRailTipLayout.frame(
    buttonFrame: CGRect(x: 500, y: -20, width: 44, height: 44),
    railFrame: tipRail,
    tipSize: tipSize,
    visibleFrame: tipVisible,
    preferLeft: false
)
check(bottomTip.minY >= tipVisible.minY + ToolRailTipLayout.edgeInset, "tip clamps above the bottom screen edge")
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `bash scripts/check-tools.sh`
Expected: compile failure naming `ToolRailAnimation` / `ToolRailTipLayout` as undefined.

- [ ] **Step 3: Implement the two structs in `Sources/Tools/ToolModel.swift`**

`entranceDelay` is `Double(max(0, index)) * entranceStagger`. `exitDelay` clamps `index` into `0...max(0, count-1)` and returns `Double(total - 1 - clamped) * exitStagger`. `totalEntranceDuration` / `totalExitDuration` return `0` for empty counts, otherwise `Double(count - 1) * stagger + duration`.

`tipSize(forTextWidth:textHeight:)` is `max(minimumSize.width, textWidth + padding.width * 2)` × `max(minimumSize.height, textHeight + padding.height * 2)`.

`frame(...)`:
- preferred x = `preferLeft ? railFrame.minX - gap - tipSize.width : railFrame.maxX + gap`
- alternate x = the opposite side
- `minAllowedX = visibleFrame.minX + edgeInset`, `maxAllowedX = visibleFrame.maxX - edgeInset - tipSize.width`
- use preferred x when it fits in `minAllowedX...maxAllowedX`, otherwise alternate x when it fits, otherwise clamp preferred x into that range.
- y is `buttonFrame.midY - tipSize.height / 2`, clamped into `visibleFrame.minY + edgeInset ... visibleFrame.maxY - edgeInset - tipSize.height` (when the range is valid; otherwise use its lower bound).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ToolModel.swift tests/tools/main.swift
git commit -m "feat(tools): add rail animation and tip layout math"
```

---

### Task 2: Per-button staggered entrance and exit

**Files:**
- Modify: `Sources/Tools/ToolRailController.swift` (`hideNow`, `update`, `rebuildIfNeeded`, replace `applyVisibility`)

**Interfaces:**
- Consumes: `ToolRailAnimation` from Task 1.
- Produces (controller-internal, private):
  - `setRailVisible(_ visible: Bool)`
  - `animateButtonsIn(generation: Int, reset: Bool)`
  - `animateButtonsOut(generation: Int)`
  - `finishDismissal()`
  - `resetButtonPresentation(presented: Bool)`
  - `buttonTransform(offsetY: CGFloat, scale: CGFloat) -> CATransform3D`
  - stored state: `railIsShown`, `isDismissingRail`, `presentationGeneration`, `pendingHideWork`

- [ ] **Step 1: Add the presentation state**

Add to `ToolRailController`:

```swift
private var railIsShown = false
private var isDismissingRail = false
private var presentationGeneration = 0
private var pendingHideWork: DispatchWorkItem?

private var reduceMotion: Bool {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
}
```

- [ ] **Step 2: Replace the whole-panel fade with `setRailVisible`**

Delete `applyVisibility(_:)` and add:

```swift
private func setRailVisible(_ visible: Bool) {
    guard visible != railIsShown else { return }
    pendingHideWork?.cancel()
    pendingHideWork = nil
    presentationGeneration += 1
    let generation = presentationGeneration
    let wasDismissing = isDismissingRail
    railIsShown = visible

    if visible {
        isDismissingRail = false
        panel.ignoresMouseEvents = false
        if !panel.isVisible {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
        panel.alphaValue = 1
        animateButtonsIn(generation: generation, reset: !wasDismissing)
    } else {
        isDismissingRail = true
        panel.ignoresMouseEvents = true
        animateButtonsOut(generation: generation)
    }
}
```

Call `setRailVisible(...)` at the three former `applyVisibility(...)` call sites in `update()`.

- [ ] **Step 3: Implement the button animations**

Use layer transforms so the button frames that hit-testing and drag-and-drop use never change. In AppKit layer coordinates `+y` is up, so “above” is a positive translation:

```swift
private func buttonTransform(offsetY: CGFloat, scale: CGFloat) -> CATransform3D {
    CATransform3DScale(CATransform3DMakeTranslation(0, offsetY, 0), scale, scale, 1)
}

private func animateButtonsIn(generation: Int, reset: Bool) {
    guard !buttons.isEmpty else { return }
    guard !reduceMotion else {
        resetButtonPresentation(presented: true)
        return
    }
    for (index, button) in buttons.enumerated() {
        button.layer?.removeAllAnimations()
        if reset {
            button.alphaValue = 0
            button.layer?.transform = buttonTransform(
                offsetY: ToolRailAnimation.entranceOffset,
                scale: ToolRailAnimation.entranceScale
            )
        }
        let delay = ToolRailAnimation.entranceDelay(forIndex: index)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak button] in
            guard let self, let button, self.presentationGeneration == generation else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = ToolRailAnimation.entranceDuration
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.90, 0.32, 1.00)
                context.allowsImplicitAnimation = true
                button.animator().alphaValue = 1
                button.layer?.transform = CATransform3DIdentity
            }
        }
    }
}

private func animateButtonsOut(generation: Int) {
    guard !buttons.isEmpty else {
        finishDismissal()
        return
    }
    guard !reduceMotion else {
        resetButtonPresentation(presented: false)
        finishDismissal()
        return
    }
    let count = buttons.count
    for (index, button) in buttons.enumerated() {
        button.layer?.removeAllAnimations()
        let delay = ToolRailAnimation.exitDelay(forIndex: index, count: count)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak button] in
            guard let self, let button, self.presentationGeneration == generation else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = ToolRailAnimation.exitDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                context.allowsImplicitAnimation = true
                button.animator().alphaValue = 0
                button.layer?.transform = self.buttonTransform(
                    offsetY: ToolRailAnimation.exitOffset,
                    scale: ToolRailAnimation.exitScale
                )
            }
        }
    }
    let work = DispatchWorkItem { [weak self] in
        guard let self, self.presentationGeneration == generation, !self.railIsShown else { return }
        self.finishDismissal()
    }
    pendingHideWork = work
    DispatchQueue.main.asyncAfter(
        deadline: .now() + ToolRailAnimation.totalExitDuration(count: count),
        execute: work
    )
}

private func finishDismissal() {
    isDismissingRail = false
    panel.orderOut(nil)
    panel.alphaValue = 1
    resetButtonPresentation(presented: false)
}

private func resetButtonPresentation(presented: Bool) {
    for button in buttons {
        button.layer?.removeAllAnimations()
        button.alphaValue = presented ? 1 : 0
        button.layer?.transform = presented
            ? CATransform3DIdentity
            : buttonTransform(
                offsetY: ToolRailAnimation.entranceOffset,
                scale: ToolRailAnimation.entranceScale
            )
    }
}
```

- [ ] **Step 4: Make forced hides instantaneous and rebuilds state-aware**

In `hideNow()`, before tearing down the panel:

```swift
presentationGeneration += 1
pendingHideWork?.cancel()
pendingHideWork = nil
railIsShown = false
isDismissingRail = false
resetButtonPresentation(presented: false)
```

Keep the existing `stateMachine.reset()`, drag-highlight cleanup, `ignoresMouseEvents = true`, `alphaValue = 0`, and `orderOut(nil)`.

At the end of `rebuildIfNeeded(tools:)`, after `layoutButtons()`, call `resetButtonPresentation(presented: railIsShown)` so rebuilt buttons start in the correct static state and never replay the entrance.

- [ ] **Step 5: Build**

Run: `KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: ends with a successful `lipo -info`/signing step and no Swift errors.

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ToolRailController.swift
git commit -m "feat(tools): animate rail buttons in and out with a stagger"
```

---

### Task 3: Hover tips for rail buttons

**Files:**
- Modify: `Sources/Tools/ToolRailController.swift` (`ToolRailButton`, add `ToolRailTipPanel`, `showTip`/`hideTip`, wiring in `rebuildIfNeeded` and `update`)

**Interfaces:**
- Consumes: `ToolRailTipLayout` from Task 1; `railIsShown`, `buttons`, `panel`, `registry`, `setRailVisible` from Task 2.
- Produces (controller-internal, private):
  - `ToolRailTipPanel.present(text:at:level:)` and `ToolRailTipPanel.size(for:)`
  - `showTip(for button: ToolRailButton)` / `hideTip()`
  - `ToolRailButton.onHoverChanged: ((Bool) -> Void)?`

- [ ] **Step 1: Add hover callbacks and drop the native tooltip**

In `ToolRailButton`:
- add `var onHoverChanged: ((Bool) -> Void)?`
- delete `self.toolTip = tooltip` (keep `setAccessibilityLabel(tooltip)`)
- call `onHoverChanged?(true)` at the end of `mouseEntered(with:)` and `onHoverChanged?(false)` at the end of `mouseExited(with:)`

- [ ] **Step 2: Add the tip panel**

Add a file-private `ToolRailTipPanel: NSPanel` with the same window setup as `ToolRailPanel` (`borderless`, `.nonactivatingPanel`, clear, `hasShadow = true`, `ignoresMouseEvents = true`, floating, same `collectionBehavior`) plus:
- a layer-backed plate view: background `NSColor(calibratedRed: 0.075, green: 0.075, blue: 0.09, alpha: 0.95)`, corner radius `7` continuous, 1px border using `ToolRailButtonPalette.hoverBorder`
- a non-hit-testing `NSTextField(labelWithString:)` centered in the plate: 11pt `.medium`, `ToolRailButtonPalette.cream`, transparent background
- `func size(for text: String) -> CGSize` using `ToolRailTipLayout.tipSize(forTextWidth:textHeight:)` after `sizeToFit()`
- `func present(text: String, at frame: CGRect, level: NSWindow.Level)` which lays out the plate/text, sets the window frame and level, then `orderFrontRegardless()`

Add `private let tipPanel = ToolRailTipPanel()` and `private var railIsLeftOfCat = false` to `ToolRailController`.

- [ ] **Step 3: Show and hide the tip**

```swift
private func showTip(for button: ToolRailButton) {
    guard railIsShown, panel.isVisible,
          let tool = registry.tools.first(where: { $0.id == button.toolID }) else { return }
    let visibleFrame = panel.screen?.visibleFrame
        ?? NSScreen.main?.visibleFrame
        ?? .zero
    guard !visibleFrame.isEmpty else { return }
    let text = tool.title
    let size = tipPanel.size(for: text)
    let buttonFrame = panel.convertToScreen(button.convert(button.bounds, to: nil))
    let frame = ToolRailTipLayout.frame(
        buttonFrame: buttonFrame,
        railFrame: panel.frame,
        tipSize: size,
        visibleFrame: visibleFrame,
        preferLeft: railIsLeftOfCat
    )
    tipPanel.present(text: text, at: frame, level: NSWindow.Level(rawValue: panel.level.rawValue + 1))
}

private func hideTip() {
    tipPanel.orderOut(nil)
}
```

- [ ] **Step 4: Wire tip lifecycle**

In `rebuildIfNeeded`:
- after `layoutButtons()` call `hideTip()` and `resetButtonPresentation(presented: railIsShown)`
- for each button set:

```swift
button.onHoverChanged = { [weak self, weak button] hovering in
    guard let self, let button else { return }
    if hovering {
        self.showTip(for: button)
    } else {
        self.hideTip()
    }
}
```

In `update()`:
- after computing `railFrame`, set `railIsLeftOfCat = railFrame.midX < catFrame.midX`
- when `panel.frame != railFrame`, call `hideTip()` alongside `layoutButtons()`

In `setRailVisible` and `hideNow()`, call `hideTip()` when hiding. Also call `hideTip()` at the start of `buttonClicked(_:)` and in the `onRightClick` closure before `showContextMenu(for:)`.

- [ ] **Step 5: Build**

Run: `KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: build succeeds with no Swift errors.

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ToolRailController.swift
git commit -m "feat(tools): show styled hover tips on rail buttons"
```

---

### Task 4: Product progress and full verification

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md` (under `### 未发布（独立品牌 ...）`, add a `#### 工具 rail 逐项动画与悬停提示（macOS）` entry)

**Interfaces:**
- Consumes: everything from Tasks 1–3.
- Produces: no code.

- [ ] **Step 1: Record the change**

Add a section describing:
- rail buttons now enter top→bottom (`0.30s`, `0.03s` stagger, 10pt/0.97) and exit bottom→top (`0.16s`, `0.025s` stagger, 8pt/0.97)
- reduced-motion switches to instant
- every button has a dark/cream hover tip that opens away from the cat and flips at screen edges
- native `toolTip` removed to avoid duplicate tips
- macOS only

- [ ] **Step 2: Run the required checks**

```bash
bash scripts/check-tools.sh
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
KUROCAT_ARCH_ONLY=arm64 ./build.sh
```

Expected: every command exits `0`; the tools harness prints `all tool tests passed`.

- [ ] **Step 3: Manual smoke test**

Launch the built app (`open -n KuroCat-Toolbox.app`), hover the cat until the rail appears, then verify:
1. buttons cascade in top→bottom and cascade out bottom→top;
2. moving the pointer back onto the rail mid-exit brings all buttons back without flicker;
3. hovering each button shows its localized title tip on the side away from the cat;
4. a rail near a screen edge flips the tip inward;
5. clicking, right-clicking, and dropping a file on a tool still work;
6. hiding one tool from a button's context menu rebuilds the rail into the correct final state without replaying the entrance;
7. enabling “Reduce motion” in System Settings makes show/hide instantaneous.

- [ ] **Step 4: Commit**

```bash
git add docs/PRODUCT_PROGRESS.md
git commit -m "docs(tools): record rail stagger animation and hover tips"
```

# KuroCat Clipboard Maccy 2.x Parity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix six real clipboard defects and close seven Maccy 2.x interaction gaps in `Sources/Tools/Clipboard*.swift`, with TDD coverage for every pure rule.

**Architecture:** Pure rules (pasteboard filtering, chord matching, quick-select legality, hover gating, slideout icon, badge symbols, panel geometry, search threshold, universal-clipboard detection, preference decoding) live in `ClipboardCore.swift`, `ClipboardMonitor.swift`, `ClipboardState.swift`, `ClipboardUI.swift`, and `ToolModel.swift` and are tested in `tests/tools/main.swift`. SwiftUI/AppKit wiring stays in `ClipboardUI.swift`, `ClipboardTool.swift`, and `Sources/OverlayWindow.swift` and is verified by `./build.sh` plus manual smoke.

**Tech Stack:** Swift 5, AppKit (`NSPanel`, `NSTextView`, `NSWindowDelegate`), SwiftUI (`NSViewRepresentable`), Combine, existing `scripts/check-tools.sh` harness. Zero third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-02-clipboard-maccy-parity-design.md`

## Global Constraints

- macOS 14.0+ only for clipboard code; main app stays `arm64-apple-macos11.0` + `x86_64-apple-macos11.0` Universal.
- Zero third-party packages, no `Package.swift` / `.xcodeproj`, no Swift macros, no macOS 26-only APIs.
- Keep `.nonactivatingPanel`; never call `NSApp.activate()`.
- Default behavior stays “copy only”; auto-paste remains opt-in.
- All new user-facing strings use `L(zh, en, ru)`.
- Do not touch `shared/rig.json`, renderer red lines, auto-update verification, Windows, or Linux.
- Do not extend `ClipboardItemAction.resolve`; `⌘⇧` legality follows `pasteByDefault`.
- Pinned quick keys win over system shortcuts only when an item actually matches; otherwise the event must reach the search field.
- Intermediate build verification: `KUROCAT_ARCH_ONLY=arm64 ./build.sh`; final verification: `./build.sh`.
- Test command for every task: `bash scripts/check-tools.sh`.

## Review Focus

- A pasteboard carrying `dyn.*` / `com.apple.webarchive` / `com.microsoft.ole.source.*` alongside `.string` must be kept and store the string flavor.
- A pinned `c` makes `⌘C` copy that item; with no pinned `c`, `⌘C` must reach the search field and edit text.
- A universal-clipboard JPEG file removed by Handoff must degrade to “no preview”, never crash.
- After `↑/↓`, a stationary pointer must not steal selection when the list scrolls under it; only real pointer movement may hover-select.
- Active search shrinks the panel; new copies, preview opening, and live resize must not fight that sizing, and a resize must store width excluding the open preview.

---

### Task 1: Pasteboard filter keeps valid flavors

**Files:**
- Modify: `Sources/Tools/ClipboardMonitor.swift:71-76` (remove the unpersistable rejection)
- Test: `tests/tools/main.swift` (Clipboard Task 3 section, after `isPersistable` checks)

**Interfaces:**
- Consumes: nothing.
- Produces: `ClipboardPasteboardFilter.shouldIgnore(types:)` returns `true` only when types are disjoint from `supportedTypes` or intersect `defaultIgnoredTypes`.

- [ ] **Step 1: Write the failing tests**

```swift
let dynType = NSPasteboard.PasteboardType("dyn.ah62d4rv4ge81g6pq")
check(
    ClipboardPasteboardFilter.shouldIgnore(types: [stringType, .safariWebArchive, dynType]) == false,
    "valid string survives dyn/webarchive companions"
)
let cleanedCompanions = ClipboardPasteboardFilter.sanitizedTypes([stringType, .safariWebArchive, dynType])
check(cleanedCompanions == [stringType], "sanitized types keep only the persistable string")
check(
    ClipboardPasteboardFilter.shouldIgnore(types: [.safariWebArchive]) ,
    "webarchive-only pasteboard is ignored"
)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bash scripts/check-tools.sh`
Expected: FAIL on “valid string survives dyn/webarchive companions”.

- [ ] **Step 3: Remove the whole-item rejection**

Delete `if types.contains(where: { !isPersistable($0) }) { return true }` from `shouldIgnore(types:)`; keep the two disjoint/ignored checks. No change to `sanitizedTypes`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardMonitor.swift tests/tools/main.swift
git commit -m "fix(clipboard): keep valid flavors alongside dyn and webarchive types"
```

---

### Task 2: Key chords, quick-select mapping, and consumption

**Files:**
- Modify: `Sources/Tools/ClipboardCore.swift` (add `ClipboardQuickKey` near `ClipboardHistoryItem`)
- Modify: `Sources/Tools/ClipboardState.swift` (`ClipboardKeyChord.match`, add `ClipboardQuickSelect`, model `pasteByDefault`)
- Test: `tests/tools/main.swift` (Clipboard Task 4 key-chord section)

**Interfaces:**
- Consumes: `ClipboardItemAction.resolve(modifiers:pasteByDefault:)`.
- Produces:
  - `ClipboardQuickKey.baseCharacter(forKeyCode: UInt16) -> String?` (digits and `[ ] ; ' . / - = \`)
  - `ClipboardQuickKey.isQuickSelectModifierSet(_ flags: NSEvent.ModifierFlags) -> Bool` — true for `.command`, `.option`, `[.option,.shift]`, `[.command,.shift]`
  - `ClipboardQuickSelect.shouldConsume(itemFound: Bool, modifiers: NSEvent.ModifierFlags, pasteByDefault: Bool) -> Bool`
  - `ClipboardPopupViewModel.init(store:options:pasteByDefault:sortBy:pinTo:suppressClearAlert:)` with defaults `false`, `nil`, `nil`, `false`
  - `ClipboardKeyChord.togglePreview` on `⌃Space` / `⌥Space`

- [ ] **Step 1: Write the failing tests**

```swift
check(chord(49, " ", .control) == .togglePreview, "control-space toggles preview")
check(chord(49, " ", .option) == .togglePreview, "option-space toggles preview")
check(chord(18, "1", .option) == .quickSelect("1"), "option-1 quick selects")
check(chord(18, "!", [.option, .shift]) == .quickSelect("1"), "option-shift-1 quick selects")
check(chord(18, "!", [.command, .shift]) == .quickSelect("1"), "command-shift-1 quick selects")
check(chord(33, "[", .command) == .quickSelect("["), "command-[ quick selects a symbol pin")
check(chord(41, ";", .option) == .quickSelect(";"), "option-; quick selects a symbol pin")
check(chord(11, "b", .option) == .quickSelect("b"), "option-letter quick selects a pin")
check(chord(0, "a", .command) == .unknown, "command-a is not a quick key")
check(
    ClipboardQuickSelect.shouldConsume(itemFound: true, modifiers: [.command, .shift], pasteByDefault: false) == false,
    "command-shift is not consumed in copy mode"
)
check(
    ClipboardQuickSelect.shouldConsume(itemFound: true, modifiers: [.command, .shift], pasteByDefault: true),
    "command-shift is consumed in paste mode"
)
check(
    ClipboardQuickSelect.shouldConsume(itemFound: false, modifiers: .command, pasteByDefault: false) == false,
    "no matching item leaves the event to the editor"
)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bash scripts/check-tools.sh`
Expected: compile failure on `ClipboardQuickSelect` / mismatched chord cases.

- [ ] **Step 3: Implement the mapping and matching**

Add `ClipboardQuickKey` with the key-code table and modifier-set helper. In `match`, replace the current `flags == .command` alphanumerics branch with: if `ClipboardQuickKey.isQuickSelectModifierSet(flags)`, return `.quickSelect` for `baseCharacter(forKeyCode:)` first, then for `charactersIgnoringModifiers` lowercased when in `ClipboardHistoryItem.supportedPins`. Add the two `keyCode == 49` toggle-preview cases.

Add `ClipboardQuickSelect.shouldConsume` as `itemFound && ClipboardItemAction.resolve(...) != .unknown`. In `ClipboardPopupViewModel`, store `let pasteByDefault: Bool`; in `.quickSelect`, find the item, guard `ClipboardQuickSelect.shouldConsume(...)` before selecting/`onSelect`, else return `false`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardCore.swift Sources/Tools/ClipboardState.swift tests/tools/main.swift
git commit -m "feat(clipboard): support option and shift quick keys and preview chord"
```

---

### Task 3: Store toast multicast

**Files:**
- Modify: `Sources/Tools/ClipboardCore.swift` (`ClipboardStore` toast API)
- Modify: `Sources/Tools/ClipboardTool.swift` (register/unregister handler in init/deinit; remove `openPanel`-only reliance)
- Test: `tests/tools/main.swift` (Clipboard Task 2 store section)

**Interfaces:**
- Produces:
  - `ClipboardStore.addToastHandler(_ handler: @escaping (String) -> Void) -> UUID`
  - `ClipboardStore.removeToastHandler(_ id: UUID)`
  - internal `ClipboardStore.emitToast(_ message: String)`
  - `ClipboardTool` removes its handler in `deinit`

- [ ] **Step 1: Write the failing tests**

```swift
let corruptDir = makeTempDir("clipboard-toast")
try Data("not json".utf8).write(to: corruptDir.appendingPathComponent("history.json"))
let toastStore = ClipboardStore.shared(for: corruptDir)
var first = 0
var second = 0
let firstToken = toastStore.addToastHandler { _ in first += 1 }
_ = toastStore.addToastHandler { _ in second += 1 }
toastStore.loadIfNeeded()
check(first == 1 && second == 1, "every store toast handler receives corruption notice")
toastStore.removeToastHandler(firstToken)

let silentDir = makeTempDir("clipboard-toast-removed")
try Data("not json".utf8).write(to: silentDir.appendingPathComponent("history.json"))
let silentStore = ClipboardStore.shared(for: silentDir)
var removedCount = 0
let removedToken = silentStore.addToastHandler { _ in removedCount += 1 }
silentStore.removeToastHandler(removedToken)
silentStore.loadIfNeeded()
check(removedCount == 0, "removed toast handler is not called")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bash scripts/check-tools.sh`
Expected: compile failure on `addToastHandler`.

- [ ] **Step 3: Implement multicast and bind in the tool**

Replace `var onToast` with a lock-free handler dictionary (all calls are main-thread), `addToastHandler` returning `UUID()`, `removeToastHandler`, and `emitToast` iterating a snapshot. In `ClipboardTool.init`, after `super.init()`, register `store.addToastHandler { [weak self] in self?.onToast?($0) }` and store the token; remove it in `deinit`. Keep `monitor.onToast` bound in `openPanel` (auto-paste toast only matters while a panel is open).

- [ ] **Step 4: Run tests to verify they pass**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardCore.swift Sources/Tools/ClipboardTool.swift tests/tools/main.swift
git commit -m "fix(clipboard): multicast store toasts so corruption notices survive"
```

---

### Task 4: Hover selection and auto preview

**Files:**
- Modify: `Sources/Tools/ClipboardState.swift` (`ClipboardHoverSelection`, model selection state, slideout suppression)
- Modify: `Sources/Tools/ClipboardUI.swift` (row hover + scroll target)
- Modify: `Sources/Tools/ClipboardTool.swift` (schedule/cancel auto open, reset suppression)
- Test: `tests/tools/main.swift` (Clipboard Task 4 slideout/popup section)

**Interfaces:**
- Consumes: `ClipboardSlideoutController.scheduleAutoOpen(delay:)`.
- Produces:
  - `ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: Bool, pointerMoved: Bool) -> Bool`
  - `ClipboardSlideoutController.autoOpenSuppressed`, `manualToggle()`, `resetAutoOpenSuppression()`, `shouldAutoOpen: Bool`
  - `ClipboardPopupViewModel.selectionScrollTarget: String?`, `isKeyboardNavigating`, `hoverSelect(id:screenPoint:)`
  - UI scrolls only on `selectionScrollTarget`

- [ ] **Step 1: Write the failing tests**

```swift
check(
    ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: true, pointerMoved: false) == false,
    "stationary pointer cannot steal keyboard selection"
)
check(
    ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: true, pointerMoved: true),
    "moving pointer takes selection after keyboard navigation"
)
check(
    ClipboardHoverSelection.shouldTakeSelection(isKeyboardNavigating: false, pointerMoved: false),
    "normal hover selects without keyboard state"
)

let slide = ClipboardSlideoutController()
slide.open()
check(slide.autoOpenSuppressed == false, "new slideout starts unsuppressed")
slide.manualToggle()
check(slide.isOpen == false && slide.shouldAutoOpen == false, "manual close suppresses auto open")
slide.resetAutoOpenSuppression()
check(slide.shouldAutoOpen, "reset re-enables auto open")
slide.isOpen = true
check(slide.shouldAutoOpen == false, "already open does not auto open")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bash scripts/check-tools.sh`
Expected: compile failure on `ClipboardHoverSelection` / `autoOpenSuppressed`.

- [ ] **Step 3: Implement the state**

`ClipboardHoverSelection` returns `pointerMoved || !isKeyboardNavigating`. Add slideout `@Published private(set) var autoOpenSuppressed`, `shouldAutoOpen = !isOpen && !autoOpenSuppressed`, `manualToggle()` (close→suppress true, open→false, then toggle), `resetAutoOpenSuppression()`, and guard `scheduleAutoOpen`/`open()` with `shouldAutoOpen`. Model `moveSelection` sets `isKeyboardNavigating = true` and `selectionScrollTarget = newID`; `hoverSelect` compares `NSEvent.mouseLocation` to `lastPointerLocation`, updates it, and selects when the helper allows (without setting scroll target).

- [ ] **Step 4: Wire the UI and tool**

Row uses `.onContinuousHover` active → `model.hoverSelect`; list `.onChange(of: selectionScrollTarget)` scrolls and calls `model.clearScrollTarget()`. Header uses `slideout.manualToggle()`. In `ClipboardTool.openPanel`, reset suppression after model creation; observe `model.$selectedID` and call `scheduleAutoOpen(delay: 1.0)` when non-nil; cancel in `closePanel`, on live resize start, and when `slideout.isOpen` becomes true.

- [ ] **Step 5: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: tests pass; build succeeds.

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ClipboardState.swift Sources/Tools/ClipboardUI.swift Sources/Tools/ClipboardTool.swift tests/tools/main.swift
git commit -m "feat(clipboard): hover selection and automatic preview"
```

---

### Task 5: Slideout placement order and icon

**Files:**
- Modify: `Sources/Tools/ClipboardUI.swift` (HStack ordering, header icon)
- Test: `tests/tools/main.swift` (Task 4 slideout section)

**Interfaces:**
- Produces: `ClipboardSlideoutIcon.systemName(isOpen: Bool, placement: ClipboardSlideoutPlacement) -> String`

- [ ] **Step 1: Write the failing tests**

```swift
check(
    ClipboardSlideoutIcon.systemName(isOpen: false, placement: .right) == "sidebar.right",
    "closed preview icon points right"
)
check(
    ClipboardSlideoutIcon.systemName(isOpen: true, placement: .left) == "sidebar.left",
    "left preview icon points left"
)
check(
    ClipboardSlideoutIcon.systemName(isOpen: true, placement: .right) == "sidebar.right",
    "right preview icon points right"
)
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: `ClipboardSlideoutIcon` undefined.

- [ ] **Step 3: Implement and reorder**

Add the helper in `ClipboardUI.swift`. Change the content HStack to use `@ViewBuilder` for `.left` (preview, Divider, historyList) and `.right` (historyList, Divider, preview). Header uses the helper.

- [ ] **Step 4: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardUI.swift tests/tools/main.swift
git commit -m "fix(clipboard): draw left preview on the left"
```

---

### Task 6: Shortcut badges and pin visual

**Files:**
- Modify: `Sources/Tools/ClipboardCore.swift` (`ClipboardShortcutBadge`)
- Modify: `Sources/Tools/ClipboardState.swift` (model `modifierFlags` exposure already present; `pasteByDefault` from Task 2)
- Modify: `Sources/Tools/ClipboardUI.swift` (row badge + pin icon)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces: `ClipboardShortcutBadge.symbols(key: String, modifiers: NSEvent.ModifierFlags, pasteByDefault: Bool) -> String`

- [ ] **Step 1: Write the failing tests**

```swift
check(ClipboardShortcutBadge.symbols(key: "1", modifiers: [], pasteByDefault: false) == "⌘1", "base badge is command")
check(ClipboardShortcutBadge.symbols(key: "1", modifiers: .option, pasteByDefault: false) == "⌥1", "option badge")
check(ClipboardShortcutBadge.symbols(key: "1", modifiers: [.option, .shift], pasteByDefault: false) == "⌥⇧1", "option-shift badge")
check(ClipboardShortcutBadge.symbols(key: "1", modifiers: [.command, .shift], pasteByDefault: false) == "⌘1", "illegal command-shift falls back in copy mode")
check(ClipboardShortcutBadge.symbols(key: "1", modifiers: [.command, .shift], pasteByDefault: true) == "⌘⇧1", "command-shift badge in paste mode")
check(ClipboardShortcutBadge.symbols(key: "[", modifiers: .command, pasteByDefault: false) == "⌘[", "symbol pin badge")
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: `ClipboardShortcutBadge` undefined.

- [ ] **Step 3: Implement and render**

Helper normalizes flags, returns the base `⌘` when flags are empty or `ClipboardItemAction.resolve` is `.unknown`, otherwise prefixes in `⌃⌥⌘⇧` order. In `ClipboardHistoryRowView`, show `pin.fill` (8pt) when `model.isPinned`, and replace `shortcut.uppercased()` with the helper using the row’s inherited `pasteByDefault` and `modifierFlags`. Pass both from `ClipboardContentView.row`.

- [ ] **Step 4: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardCore.swift Sources/Tools/ClipboardState.swift Sources/Tools/ClipboardUI.swift tests/tools/main.swift
git commit -m "feat(clipboard): dynamic shortcut badges and pin marker"
```

---

### Task 7: Search debounce and ⌃H / ⌃W

**Files:**
- Modify: `Sources/Tools/ClipboardState.swift` (debounce, new chords)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  - `ClipboardKeyChord.deleteSearchCharacter`, `.deleteLastWordFromSearch`
  - `ClipboardPopupViewModel.flushPendingSearch()`
  - `ClipboardPopupViewModel.visibleItemCount: Int`
  - `ClipboardPopupViewModel.searchDebounceInterval: TimeInterval = 0.15`

- [ ] **Step 1: Write the failing tests**

```swift
check(chord(4, "h", .control) == .deleteSearchCharacter, "control-h deletes a search character")
check(chord(13, "w", .control) == .deleteLastWordFromSearch, "control-w deletes a search word")

let debounceDir = makeTempDir("clipboard-debounce")
let debounceStore = ClipboardStore.shared(for: debounceDir)
debounceStore.loadIfNeeded()
_ = debounceStore.add(
    captured: [ClipboardCapturedContent(type: stringType.rawValue, data: Data("alpha".utf8))],
    application: nil,
    maxItems: 200,
    runOCR: false
)
_ = debounceStore.add(
    captured: [ClipboardCapturedContent(type: stringType.rawValue, data: Data("beta".utf8))],
    application: nil,
    maxItems: 200,
    runOCR: false
)
let debounceConfig = try parse(
    #"{"schemaVersion":1,"id":"clipboard","type":"clipboard","config":{}}"#,
    filename: "clipboard-debounce.json",
    base: optionsBase
)
let options = try ClipboardOptions.parse(debounceConfig)
let debounceModel = ClipboardPopupViewModel(store: debounceStore, options: options)
let initialCount = debounceModel.visibleItemCount
debounceModel.searchQuery = "alpha"
check(debounceModel.visibleItemCount == initialCount, "search waits for debounce")
debounceModel.flushPendingSearch()
check(debounceModel.visibleItemCount == 1, "flushing search filters immediately")
debounceModel.searchQuery = ""
check(debounceModel.visibleItemCount == initialCount, "clearing search refreshes immediately")
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: missing chord cases / `flushPendingSearch` / `visibleItemCount`.

- [ ] **Step 3: Implement**

Match `keyCode 4`/`13` with `.control`. Model: cancel-and-schedule on non-empty query; empty query refreshes immediately; `flushPendingSearch()` cancels and refreshes. Set `visibleItemCount` at the end of `refresh()`. Handle `.deleteSearchCharacter` with `searchQuery.popLast()`; `.deleteLastWordFromSearch` mirrors Maccy: split on spaces, drop last, rejoin with a trailing space (or empty).

- [ ] **Step 4: Run tests**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardState.swift tests/tools/main.swift
git commit -m "feat(clipboard): debounce search and add control-h and control-w"
```

---

### Task 8: Large text preview

**Files:**
- Modify: `Sources/Tools/ClipboardUI.swift` (`ClipboardPreview`, `ClipboardLargeTextView`, preview branch)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces: `ClipboardPreview.usesLargeText(_ text: String) -> Bool` (UTF-8 count ≥ 1000)

- [ ] **Step 1: Write the failing tests**

```swift
check(ClipboardPreview.usesLargeText(String(repeating: "a", count: 999)) == false, "999 bytes uses lightweight text")
check(ClipboardPreview.usesLargeText(String(repeating: "a", count: 1000)), "1000 bytes uses the native text view")
check(ClipboardPreview.usesLargeText(String(repeating: "猫", count: 334)), "multibyte text is measured in UTF-8 bytes")
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: `ClipboardPreview` undefined.

- [ ] **Step 3: Implement the representable and branch**

Add `ClipboardLargeTextView: NSViewRepresentable` wrapping an `NSScrollView` with a selectable, non-editable `NSTextView`; width tracks the view, vertical scroller on. In `ClipboardSlideoutPreviewView`, branch on `ClipboardPreview.usesLargeText(selected.previewText)`.

- [ ] **Step 4: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardUI.swift tests/tools/main.swift
git commit -m "feat(clipboard): use a native text view for long previews"
```

---

### Task 9: Application name and icon in preview

**Files:**
- Modify: `Sources/Tools/ClipboardState.swift` (`ClipboardApplicationIconCache.name(for:)`, view-model name)
- Modify: `Sources/Tools/ClipboardUI.swift` (metadata row)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  - `ClipboardApplicationIconCache.name(for bundleIdentifier: String?) -> String?` (resolved display name, bundle ID fallback, `nil` for `nil`)
  - `ClipboardItemViewModel.applicationName: String?`

- [ ] **Step 1: Write the failing tests**

```swift
check(ClipboardApplicationIconCache.shared.name(for: nil) == nil, "nil bundle has no application name")
check(
    ClipboardApplicationIconCache.shared.name(for: "not.a.real.bundle.identifier") == "not.a.real.bundle.identifier",
    "unknown bundle falls back to its identifier"
)
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: `name(for:)` undefined.

- [ ] **Step 3: Implement**

Resolve `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`, then `FileManager.default.displayName(atPath: url.path)`; cache by bundle ID; return bundle ID when resolution fails. Add `applicationName` to the view model. In metadata, replace the raw application string with an HStack of the 11×11 icon and the name.

- [ ] **Step 4: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardState.swift Sources/Tools/ClipboardUI.swift tests/tools/main.swift
git commit -m "feat(clipboard): show application name and icon in preview"
```

---

### Task 10: Universal clipboard images

**Files:**
- Modify: `Sources/Tools/ClipboardMonitor.swift` (type constant)
- Modify: `Sources/Tools/ClipboardCore.swift` (`ClipboardHistoryItem` universal support)
- Test: `tests/tools/main.swift` (Clipboard Task 2 item section)

**Interfaces:**
- Produces:
  - `ClipboardPasteboardFilter.universalClipboardType`
  - `ClipboardHistoryItem.isUniversalClipboard: Bool`
  - `ClipboardHistoryItem.universalClipboardImageURL: URL?`
  - `ClipboardHistoryItem.universalClipboardText: Bool`
  - `hasImage` and `imageData(dataLoader:)` honor the universal JPEG fallback

- [ ] **Step 1: Write the failing tests**

```swift
let universalDir = makeTempDir("clipboard-universal")
let jpegURL = universalDir.appendingPathComponent("handoff.jpeg")
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
bitmap.setColor(.red, atX: 0, y: 0)
try bitmap.representation(using: .jpeg, properties: [:])!.write(to: jpegURL)
let fileURLData = jpegURL.absoluteString.data(using: .utf8)!
let universalImageItem = ClipboardHistoryItem(contents: [
    ClipboardContentRecord(type: ClipboardPasteboardFilter.universalClipboardType.rawValue, text: nil, blob: nil, byteCount: 0),
    ClipboardContentRecord(type: "public.file-url", text: nil, blob: nil, byteCount: 0)
])
check(universalImageItem.hasImage, "universal JPEG file URL counts as an image")
check(
    universalImageItem.imageData { _ in fileURLData } != nil,
    "universal JPEG bytes are read from the file"
)

let universalTextItem = ClipboardHistoryItem(contents: [
    ClipboardContentRecord(type: ClipboardPasteboardFilter.universalClipboardType.rawValue, text: nil, blob: nil, byteCount: 0),
    ClipboardContentRecord(type: "public.utf8-plain-text", text: "handoff", blob: nil, byteCount: 0),
    ClipboardContentRecord(type: "public.file-url", text: nil, blob: nil, byteCount: 0)
])
check(universalTextItem.universalClipboardText, "universal text is detected")
check(universalTextItem.fileURLs { _ in fileURLData }.isEmpty, "universal text does not expose file paths")
check(universalTextItem.previewableText { _ in fileURLData } == "handoff", "universal text previews the text")
```

Use the real `ClipboardContentRecord` initializer shape from `ClipboardCore.swift`; adapt the fixture if its stored properties differ.

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: missing universal API / wrong image detection.

- [ ] **Step 3: Implement**

Add the type constant. Add computed properties: universal if a record has the type; image URL = first file URL with `pathExtension == "jpeg"`; text = universal && any of html/tiff/png/jpeg/rtf/string/heic. `hasImage` returns `contents contains image type || universalClipboardImageURL != nil`. `imageData` falls back to `try? Data(contentsOf:)` for that URL. `fileURLs` returns `[]` when `universalClipboardText`. Capture already stores file-URL bytes, so no monitor change beyond the constant.

- [ ] **Step 4: Run tests**

Run: `bash scripts/check-tools.sh`
Expected: `all tool tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardMonitor.swift Sources/Tools/ClipboardCore.swift tests/tools/main.swift
git commit -m "feat(clipboard): support universal clipboard images"
```

---

### Task 11: Window resize persistence and search height

**Files:**
- Modify: `Sources/Tools/ClipboardUI.swift` (`ClipboardPanelLayout` geometry helpers)
- Modify: `Sources/Tools/ClipboardTool.swift` (`ClipboardFloatingPanel` delegate, tool wiring)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  - `ClipboardPanelLayout.minimumWindowSize(previewOpen: Bool, previewWidth: CGFloat) -> NSSize`
  - `ClipboardPanelLayout.storedWindowSize(from panelSize: CGSize, previewOpen: Bool, previewWidth: CGFloat) -> CGSize`
  - `ClipboardPanelLayout.searchHeight(rowCount: Int, storedHeight: CGFloat) -> CGFloat`
  - `ClipboardPanelLayout.frameKeepingTop(_ frame: CGRect, newHeight: CGFloat) -> CGRect`
  - `ClipboardFloatingPanel.onResizeBegan`, `.onResizeEnded`, minimum-size provider

- [ ] **Step 1: Write the failing tests**

```swift
let minSize = ClipboardPanelLayout.minimumWindowSize(previewOpen: true, previewWidth: 300)
check(minSize.width == 580 && minSize.height == 220, "preview open raises minimum width")
check(
    ClipboardPanelLayout.storedWindowSize(
        from: CGSize(width: 660, height: 500), previewOpen: true, previewWidth: 300
    ) == CGSize(width: 360, height: 500),
    "stored width excludes the open preview"
)
check(ClipboardPanelLayout.searchHeight(rowCount: 2, storedHeight: 440) == 220, "search height clamps to minimum")
check(ClipboardPanelLayout.searchHeight(rowCount: 20, storedHeight: 440) == 440, "search height is capped by stored height")
let anchor = ClipboardPanelLayout.frameKeepingTop(
    CGRect(x: 100, y: 100, width: 360, height: 440), newHeight: 300
)
check(anchor.maxY == 540 && anchor.minY == 240, "height changes keep the top edge fixed")
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: geometry helpers undefined.

- [ ] **Step 3: Implement geometry and panel delegate**

Add constants (`minimumContentWidth 280`, `minimumHeight 220`, `chromeHeight 118`, `rowHeight 26`) and the four functions. In `ClipboardFloatingPanel`, add closures and `windowWillResize`, `windowWillStartLiveResize`, `windowDidResize` (live only), `windowDidEndLiveResize`. In `ClipboardTool`, set the minimum provider (`previewOpen == slideout.isOpen`), cancel auto-open on resize begin, persist `storedWindowSize` on end, and observe `model.$visibleItemCount` + `$searchQuery` to animate height only while the query is non-empty and `!panel.inLiveResize`.

- [ ] **Step 4: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ClipboardUI.swift Sources/Tools/ClipboardTool.swift tests/tools/main.swift
git commit -m "feat(clipboard): persist window resize and adapt height to search"
```

---

### Task 12: Preferences, settings, and clear-confirmation suppression

**Files:**
- Modify: `Sources/Tools/ToolModel.swift` (`Overrides`, getters/setters)
- Modify: `Sources/Tools/ClipboardCore.swift` (no new type unless needed)
- Modify: `Sources/Tools/ClipboardState.swift` (model sort/pin/suppress handling)
- Modify: `Sources/Tools/ClipboardUI.swift` (confirmation checkbox)
- Modify: `Sources/Tools/ClipboardTool.swift` (effective values, model wiring)
- Modify: `Sources/OverlayWindow.swift` (settings card rows and actions)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Produces:
  - `ToolPreferences.clipboardSortBy(for:fallback:) -> String`, `setClipboardSortBy(_:for:)`
  - `ToolPreferences.clipboardPinTo(for:fallback:) -> String`, `setClipboardPinTo(_:for:)`
  - `ToolPreferences.clipboardSuppressClearAlert(for:fallback:) -> Bool`, `setClipboardSuppressClearAlert(_:for:)`
  - `ClipboardPopupViewModel.suppressClearAlert: Bool`, `onSuppressClearAlertChanged: ((Bool) -> Void)?`
  - `ClipboardTool.effectiveSortBy`, `effectivePinTo`

- [ ] **Step 1: Write the failing tests**

```swift
let (clipPrefsDefaults, clipPrefsSuite) = freshDefaults("clipboard-parity-prefs")
defer { clipPrefsDefaults.removePersistentDomain(forName: clipPrefsSuite) }
let clipPrefs = ToolPreferences(defaults: clipPrefsDefaults)
check(clipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "lastCopiedAt", "sort fallback")
clipPrefs.setClipboardSortBy("numberOfCopies", for: "clip")
check(clipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "numberOfCopies", "sort override")
clipPrefs.setClipboardPinTo("bottom", for: "clip")
check(clipPrefs.clipboardPinTo(for: "clip", fallback: "top") == "bottom", "pin override")
clipPrefs.setClipboardSuppressClearAlert(true, for: "clip")
check(clipPrefs.clipboardSuppressClearAlert(for: "clip", fallback: false), "clear suppression override")

let legacy = Data(#"{"showHidden":{"a":true},"sort":{"a":"name"},"defaultColor":{"b":"sky"}}"#.utf8)
clipPrefsDefaults.set(legacy, forKey: "KuroCat.ToolOverrides")
let legacyClipPrefs = ToolPreferences(defaults: clipPrefsDefaults)
check(legacyClipPrefs.showHidden(for: "a", fallback: false), "legacy overrides survive new clipboard keys")
check(legacyClipPrefs.clipboardSortBy(for: "clip", fallback: "lastCopiedAt") == "lastCopiedAt", "new sort key falls back")
check(legacyClipPrefs.clipboardPinTo(for: "clip", fallback: "top") == "top", "new pin key falls back")
check(legacyClipPrefs.clipboardSuppressClearAlert(for: "clip", fallback: false) == false, "new clear-alert key falls back")
```

- [ ] **Step 2: Run to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: new preference methods undefined.

- [ ] **Step 3: Implement preferences and model behavior**

Add the three maps to `Overrides` with matching `CodingKeys` and `try? container.decode(...) ?? [:]` lines. Validate sort/pin raw values on read; fall back when unknown. Store `clipboardSuppressClearAlert` per tool. In model, when `suppressClearAlert` is true, `.clearUnpinned`/`.clearAll` clear immediately and refresh instead of setting `pendingClearAll`; `confirmPendingClear()` invokes `onSuppressClearAlertChanged(true)` when the checkbox is on.

- [ ] **Step 4: Wire tool and settings UI**

`ClipboardTool` computes effective sort/pin/suppress and passes them into the model at open. Settings adds three rows (sort popup, pin popup, suppression switch) and handlers that write preferences; the card grows to 9 rows. Confirmation bar adds a checkbox bound to `model.suppressClearAlert`.

- [ ] **Step 5: Run tests and build**

Run: `bash scripts/check-tools.sh && KUROCAT_ARCH_ONLY=arm64 ./build.sh`
Expected: pass/success.

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ToolModel.swift Sources/Tools/ClipboardState.swift Sources/Tools/ClipboardUI.swift Sources/Tools/ClipboardTool.swift Sources/OverlayWindow.swift tests/tools/main.swift
git commit -m "feat(clipboard): sort, pin position, and clear confirmation settings"
```

---

### Task 13: Documentation and full verification

**Files:**
- Modify: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`
- Test: full suite below

**Interfaces:**
- Consumes: all prior tasks.
- Produces: docs only.

- [ ] **Step 1: Update docs**

In `docs/tools-module.md`, document the new clipboard behavior (filter fix, hover/auto preview, quick keys, badges, resize, large text, app name, debounce, universal clipboard, settings). In `docs/PRODUCT_PROGRESS.md`, add an unpublished entry listing all 13 changes and note macOS-only.

- [ ] **Step 2: Run every required check**

```bash
bash scripts/check-tools.sh
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
./build.sh
```

Expected: every command exits `0`; tools harness prints `all tool tests passed`; build prints `Built successfully`.

- [ ] **Step 3: Manual smoke test**

Open the built app, open the clipboard panel, and verify:
1. copying from Safari/VS Code/Word stores the item;
2. hovering selects without recentering, and after `↑↓` a stationary pointer does not steal selection;
3. the preview opens automatically after about 1s and stays closed for the session after manual close;
4. `⌃Space`/`⌥Space` toggles preview; left placement draws the preview on the left;
5. `⌥1`, `⌥⇧1`, `⌘⇧1` (paste mode), `⌘[` trigger the right items, while `⌘C` edits when no `c` pin exists;
6. long text preview scrolls smoothly;
7. resizing persists after reopening, search shrinks/restores height, and preview width is not double-counted;
8. source app shows its name and icon;
9. sort/pin/suppression settings persist and “不再提示” suppresses the clear bar.

- [ ] **Step 4: Commit**

```bash
git add docs/tools-module.md docs/PRODUCT_PROGRESS.md
git commit -m "docs(clipboard): record Maccy parity fixes and features"
```

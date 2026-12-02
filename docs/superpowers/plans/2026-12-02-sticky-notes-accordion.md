# Sticky Notes Accordion List Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign KuroCat's macOS Sticky Notes popup deck from Noty's wide shingle stack into a narrow (`212pt`) top-to-bottom cascading title list with an independent right-side hover preview panel and Scheme A in-place accordion expansion (`360×300pt` card while unselected rows stay `212pt`).

**Architecture:** `StickyNoteDeckPagination` preserves natural note order instead of extracting the active note to the bottom. `StickyNotesDeckLayout` computes pure geometry for the narrow/expanded panel sizes, top-left anchored resizes, per-row frames, and right/left-flipping hover preview frames. `StickyNotesDeckView` animates staggered entrance and in-place accordion expansion inside a shadow-inset transparent `StickyNotesDeckPanel`, while `StickyPreviewPanelController` presents `StickyNotePreviewCard` in a separate click-through `NSPanel` managed alongside `StickyNotesTool`'s expand-before / shrink-after resize lifecycle.

**Tech Stack:** Swift 5, SwiftUI, AppKit (`NSPanel`, `NSHostingView`), Combine, macOS 15.0+ gated inside macOS 11.0 Universal target, verified by `scripts/check-tools.sh` and `./build.sh`.

**Spec:** `docs/superpowers/specs/2026-12-02-sticky-notes-accordion-design.md`

## Global Constraints

- Main app deployment target remains macOS 11.0 Universal; all Sticky Notes types stay `@available(macOS 15.0, *)` where AppKit/SwiftUI 15 APIs are used (pure layout/pagination structs stay OS-version-neutral so tests run cleanly).
- Never call `NSApp.setActivationPolicy(.regular)`; no Dock icon.
- All user-visible copy must go through `L(zh, en, ru)`.
- Do not change `notes.json` persistence schema, `StickyNoteCardView` editor mechanics, `PinnedNoteManager`, `StickyQuickCaptureController`, `StickyUndoToastController`, or `StickyNotesLibraryWindow`.
- Verification before completion requires: `bash scripts/check-tools.sh`, `bash scripts/check-rig.sh`, `bash scripts/check-skins.sh`, `bash scripts/check-eye-closure.sh`, `parse_test`, `update_verify_test`, and `./build.sh`.

## Review Focus

1. **Deep overflow selection**: Picking a note ranked beyond `maxVisibleTabs` from the `+N` overflow popover must keep that note visible in the sliced list without duplicating it or exceeding `maxVisibleTabs` rows (tested in Task 1).
2. **Right-edge hover preview flip**: Hovering a row when the deck sits near the right edge of `visibleFrame` must flip `StickyPreviewPanelController` to the left side of the row instead of clipping off-screen (tested in Task 1).
3. **Top-edge stability during middle-row expansion**: Expanding a row in the middle of the list must keep `frame.maxY` fixed (unless clamped against bottom screen inset) so rows above never jump upward (tested in Task 1).
4. **Rapid expand → collapse → re-expand race**: Clicking another row within the `0.34s` post-collapse shrink delay must cancel the pending shrink timer so the panel never shrinks back to `212pt` over an open `360pt` card (tested in Task 3).
5. **Empty store first-open & last-note deletion**: Opening the deck with 0 active notes must auto-create and immediately expand a blank note (not show an unexpanded "未命名便签" row); deleting an expanded note when other notes remain must collapse back to pure list (`expandedNoteID == nil`) without leaking the preview panel (tested in Task 3).

---

### Task 1: Order-Preserving Accordion Pagination & Deck Geometry

**Files:**
- Modify: `Sources/Tools/StickyNotesCore.swift:533-556`
- Modify: `Sources/Tools/StickyNotesUI.swift:43-157`
- Test: `tests/tools/main.swift:949-972`, `tests/tools/main.swift:1257-1326`, `tests/tools/main.swift:1729-1744`

**Interfaces:**
- Consumes: `StickyNote` from `Sources/Tools/StickyNotesCore.swift`
- Produces:
  - `StickyNoteDeckPagination.accordionSlice(notes: [StickyNote], expandedID: String?, maxVisibleTabs: Int) -> (visibleNotes: [StickyNote], overflowCount: Int)`
  - `StickyNotesDeckLayout.narrowWidth: CGFloat` (`212`)
  - `StickyNotesDeckLayout.cardWidth: CGFloat` (`360`)
  - `StickyNotesDeckLayout.cardHeight: CGFloat` (`300`)
  - `StickyNotesDeckLayout.rowHeight: CGFloat` (`32`)
  - `StickyNotesDeckLayout.rowSpacing: CGFloat` (`5`)
  - `StickyNotesDeckLayout.footerHeight: CGFloat` (`30`)
  - `StickyNotesDeckLayout.expandedExtraSpacing: CGFloat` (`4`)
  - `StickyNotesDeckLayout.shadowInset: NSEdgeInsets` (`top: 10, left: 12, bottom: 16, right: 12`)
  - `StickyNotesDeckLayout.previewWidth: CGFloat` (`224`)
  - `StickyNotesDeckLayout.previewGap: CGFloat` (`10`)
  - `StickyNotesDeckLayout.panelSize(visibleCount: Int, expandedIndex: Int?) -> CGSize`
  - `StickyNotesDeckLayout.rowScreenFrame(rowIndex: Int, visibleCount: Int, expandedIndex: Int?, panelFrame: CGRect) -> CGRect`
  - `StickyNotesDeckLayout.anchoredResizeFrame(currentFrame: CGRect, newSize: CGSize, visibleFrame: CGRect) -> CGRect`
  - `StickyNotesDeckLayout.previewFrame(rowScreenFrame: CGRect, previewSize: CGSize, visibleFrame: CGRect) -> (frame: CGRect, onLeft: Bool)`

- [ ] **Step 1: Update and add failing tests in `tests/tools/main.swift`**

Replace the old shingle pagination tests (`lines 949-971`), deck geometry tests (`lines 1259-1295`), and `previewOffsetY` tests (`lines 1729-1743`) with assertions for:
- `accordionSlice`:
  - 5 notes, `expandedID: nil`, `maxVisibleTabs: 5` → `visibleNotes.map(\.id) == ["note-0", "note-1", "note-2", "note-3", "note-4"]`, `overflowCount == 0`.
  - 5 notes, `expandedID: "note-2"`, `maxVisibleTabs: 5` → keeps exact order with `"note-2"` still at index `2` (never moved to end).
  - 8 notes, `expandedID: "note-6"`, `maxVisibleTabs: 5` → `visibleNotes.count == 5`, `visibleNotes.last?.id == "note-6"`, no duplicates, `overflowCount == 3`.
  - 0 notes → empty `visibleNotes`, `overflowCount == 0`.
- `StickyNotesDeckLayout`:
  - Constants: `narrowWidth == 212`, `cardWidth == 360`, `cardHeight == 300`, `rowHeight == 32`, `rowSpacing == 5`, `footerHeight == 30`.
  - `panelSize(visibleCount: 4, expandedIndex: nil)`: width `212 + 24 == 236`, height `(4 * 32 + 3 * 5) + 5 + 30 + 26 == 204`.
  - `panelSize(visibleCount: 4, expandedIndex: 1)` (middle row expanded): width `360 + 24 == 384`, height includes 3 collapsed rows (`96`) + 1 card (`300`) + inter-row gaps (`15`) + top & bottom `expandedExtraSpacing` (`8`) + footer gap (`5`) + footer (`30`) + shadow insets (`26`) `== 480`.
  - `panelSize(visibleCount: 4, expandedIndex: 0)` (top row expanded): omits top `expandedExtraSpacing`, height `476`.
  - `anchoredResizeFrame`: expanding from `(x: 100, y: 500, w: 236, h: 204)` to `(384, 480)` in `1440×900` preserves `maxY == 704` and `minX == 100` (`origin.y == 224`). When near bottom (`y: 50, h: 204`), clamps `minY >= 8` inside `visibleFrame.insetBy(dx: 8, dy: 8)`.
  - `rowScreenFrame`: returns visible narrow-row rect (width `212`, height `32`) offset inside `panelFrame` by `shadowInset.left` and `shadowInset.top`, shifting rows below `expandedIndex` down by the expanded card's height + extra spacing.
  - `previewFrame`:
    - Normal row at `x: 200, w: 212`: `onLeft == false`, `frame.minX == 422` (`200 + 212 + 10`), `frame.maxY == row.maxY`.
    - Right-edge row at `x: 1180, w: 212` in `1440×900`: `onLeft == true`, `frame.maxX == 1170` (`1180 - 10`), stays inside inset `visibleFrame`.
    - Bottom-edge row at `y: 20, h: 32` with `previewSize.height == 120`: clamps `frame.minY >= 8`.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to confirm compilation fails**

Run: `bash scripts/check-tools.sh`
Expected: FAIL with missing `accordionSlice`, `narrowWidth`, `anchoredResizeFrame`, `previewFrame`.

- [ ] **Step 3: Implement `accordionSlice` in `Sources/Tools/StickyNotesCore.swift` and updated `StickyNotesDeckLayout` in `Sources/Tools/StickyNotesUI.swift`**

- In `StickyNotesCore.swift`: replace `StickyNoteDeckPagination.slice` with `accordionSlice(notes:expandedID:maxVisibleTabs:)` (removing unused `slice` once no callers remain in Task 2/3, or keeping `slice` temporarily until Task 2/3 compiles cleanly — keep `slice` deprecated/private or update callers in same compile unit? Wait: `check-tools.sh` compiles `StickyNotesUI.swift` and `StickyNotesTool.swift` too! So keep `slice` & `shingleHeight` temporarily until Task 3 deletes them, OR keep clean coexistence during Task 1 so `check-tools.sh` goes green immediately after Task 1!).
  - Yes: add `accordionSlice` alongside `slice` in Task 1, and add the new `StickyNotesDeckLayout` constants & methods alongside legacy `shingleHeight`/`panelSize(shingleCount:hasOverflow:)`/`previewOffsetY`, then delete the obsolete legacy symbols in Task 3 once all callers are migrated.
- Implement `panelSize(visibleCount:expandedIndex:)`, `rowScreenFrame(rowIndex:visibleCount:expandedIndex:panelFrame:)`, `anchoredResizeFrame(currentFrame:newSize:visibleFrame:)`, and `previewFrame(rowScreenFrame:previewSize:visibleFrame:)` using exact values from Section 5.2 of the spec.
- Update `StickyNotesDeckLayout.frame(size:anchorRect:cursorPoint:visibleFrame:)` so the visible list edge (accounting for `shadowInset.left`/`right`) sits `screenInset` (`8pt`) from `anchorRect`, while the full `size` remains clamped inside `visibleFrame`.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify Task 1 passes**

Run: `bash scripts/check-tools.sh`
Expected: PASS (`All tool tests passed` or exit code 0).

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/Tools/StickyNotesCore.swift Sources/Tools/StickyNotesUI.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): add accordion pagination and layout geometry"
```

---

### Task 2: Collapse Card Action, Independent Hover Preview Panel & Accordion Deck View

**Files:**
- Modify: `Sources/Tools/StickyNotesEditor.swift:106-116`, `Sources/Tools/StickyNotesEditor.swift:1360-1375`
- Modify: `Sources/Tools/StickyNotesUI.swift:158-607`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyNoteDeckPagination.accordionSlice`, `StickyNotesDeckLayout.*` from Task 1; `StickyNoteCardView` from `StickyNotesEditor.swift`
- Produces:
  - `StickyNoteCardActions.onCollapse: (() -> Void)?` (defaults to `nil`)
  - `StickyNotesDeckModel`: `@Published var expandedNoteID: String?`, `@Published var isFinding: Bool`, `@Published var showOverflow: Bool`, `let maxVisibleTabs: Int`, `let initialExpandedID: String?`
  - `StickyPreviewPanelController`:
    - `func show(note: StickyNote, rowScreenFrame: CGRect, visibleFrame: CGRect, relativeTo parentWindow: NSWindow?)`
    - `func hide()`
    - `var isVisible: Bool`
  - `StickyNotesDeckView`:
    - Callbacks: `onSelectRow: (String) -> Void`, `onCollapse: () -> Void`, `onHoverRow: ((note: StickyNote, rowIndex: Int, visibleCount: Int, expandedIndex: Int?)?) -> Void`, `onPinToggle: (String) -> Void`, `onNewNote: () -> Void`, `onDeleteNote: (String) -> Void`, `onClose: () -> Void`, `onArchive: (String) -> Void`, `onOpenLibrary: () -> Void`, `onModalPanelVisibilityChanged: (Bool) -> Void`
  - `StickyNotesDeckPanel`: `hasShadow = false` (SwiftUI renders per-card shadows cleanly inside `shadowInset`)

- [ ] **Step 1: Add failing tests in `tests/tools/main.swift` for `StickyNotesDeckModel` and `StickyNoteCardActions`**

Assert:
- `StickyNotesDeckModel(maxVisibleTabs: 5)` starts with `expandedNoteID == nil`, `isFinding == false`, `showOverflow == false`.
- `StickyNotesDeckModel(maxVisibleTabs: 5, initialExpandedID: "n1")` starts with `expandedNoteID == "n1"`.
- `StickyNoteCardActions()` has `onCollapse == nil` by default, and accepts a non-nil `onCollapse` closure.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify test fails**

Run: `bash scripts/check-tools.sh`
Expected: FAIL because `StickyNotesDeckModel.expandedNoteID` and `StickyNoteCardActions.onCollapse` do not exist yet.

- [ ] **Step 3: Add optional `onCollapse` button to `StickyNoteCardView` in `Sources/Tools/StickyNotesEditor.swift`**

- Add `var onCollapse: (() -> Void)? = nil` to `StickyNoteCardActions`.
- In `StickyNoteCardView.header(_:)`, after the `magnifyingglass` Find button, when `let onCollapse = resolvedActions.onCollapse`, render an `iconButton` with symbol `"chevron.up"` and localized help `L("收起回列表", "Collapse to List", "Свернуть в список")` invoking `onCollapse()`.

- [ ] **Step 4: Implement `StickyPreviewPanelController` and rewrite `StickyNotesDeckView` in `Sources/Tools/StickyNotesUI.swift`**

- `StickyPreviewPanelController`:
  - Owns a reusable borderless, non-activating `NSPanel` (`isOpaque = false`, `backgroundColor = .clear`, `hasShadow = true`, `ignoresMouseEvents = true`, `isReleasedWhenClosed = false`, `level = .popUpMenu`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`).
  - Measures `StickyNotePreviewCard(note:)` fitted height (clamped `72...160`) at `width = StickyNotesDeckLayout.previewWidth`, computes `(frame, onLeft)` via `StickyNotesDeckLayout.previewFrame(...)`, sets frame, orders `.above` relative to `parentWindow` (or `orderFrontRegardless()`), and animates subtle opacity + `6pt` horizontal slide (`-6 → 0` when on right, `+6 → 0` when on left, instant when Reduce Motion is enabled).
  - `hide()` orders out immediately.
- `StickyNotesDeckView`:
  - Renders `VStack(alignment: .leading, spacing: StickyNotesDeckLayout.rowSpacing)` wrapped in `.padding(EdgeInsets(top: 10, leading: 12, bottom: 16, trailing: 12))`.
  - Uses `StickyNoteDeckPagination.accordionSlice(notes: store.activeNotes, expandedID: model.expandedNoteID, maxVisibleTabs: model.maxVisibleTabs)`.
  - Staggered entrance: `@State private var appeared = false`; on appear, if `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` or `model.initialExpandedID != nil`, set `appeared = true` immediately; otherwise set `appeared = true` in `DispatchQueue.main.async` and apply per-row `.opacity(appeared ? 1 : 0)`, `.offset(y: appeared ? 0 : -10)`, `.scaleEffect(appeared ? 1 : 0.97, anchor: .topLeading)`, `.animation(.spring(response: 0.34, dampingFraction: 0.84).delay(Double(index) * 0.045), value: appeared)`.
  - Each item in `visibleNotes`:
    - When `note.id == model.expandedNoteID`: renders `StickyNoteCardView` at `width: cardWidth`, `height: cardHeight`, passing `onCollapse`, with `padding(.top, index > 0 ? expandedExtraSpacing : 0)` and `padding(.bottom, expandedExtraSpacing)`, transition `.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)), removal: .opacity)`.
    - Otherwise: renders `StickyAccordionRow` at `width: narrowWidth (212)`, `height: rowHeight (32)` with color dot, title (`lineLimit(1)`), task progress, pin indicator, subtle hover nudge (`offset(x: isHovered ? 2 : 0)`), soft per-card `.shadow(...)`, drag-to-reorder (`store.reorderActive`), right-click context menu (pin/archive/color/delete), tap → `onSelectRow(note.id)`, hover → debounced `0.18s` `onHoverRow(...)` (suppressed while dragging or `model.showOverflow`).
  - Footer strip (`width: narrowWidth (212)`, `height: footerHeight (30)`, `.regularMaterial` pill with subtle border & shadow, animated at the tail of the stagger):
    - Left: `+ 新建` (`plus`) → `onNewNote()`.
    - Right: if `overflowCount > 0`, `+\(overflowCount)` button opening the existing `overflowPicker` popover (picking a note calls `onSelectRow(note.id)` and closes popover) + compact `rectangle.stack` icon button for `onOpenLibrary()`; else `全部` (`rectangle.stack`) button calling `onOpenLibrary()`.
  - Set `StickyNotesDeckPanel.hasShadow = false`.

- [ ] **Step 5: Temporarily keep `StickyNotesTool.swift` compiling (or proceed directly to Task 3 before running tests if `StickyNotesDeckView` init changed)**

Note: Since `StickyNotesTool.swift` constructs `StickyNotesDeckView`, update the minimal initializer call site or land Task 2 + Task 3 cleanly — wait: to keep Task 2 independently green and committable, keep `StickyNotesTool.swift` updated in Task 3 and make new `StickyNotesDeckView` parameters have sensible defaults (`onSelectRow`, `onCollapse`, `onHoverRow` defaulted) so `StickyNotesTool.swift` still compiles at the end of Task 2!
- Verify `bash scripts/check-tools.sh` passes cleanly.

- [ ] **Step 6: Commit Task 2**

```bash
git add Sources/Tools/StickyNotesEditor.swift Sources/Tools/StickyNotesUI.swift tests/tools/main.swift
git commit -m "feat(sticky-notes): implement accordion deck view and hover preview panel"
```

---

### Task 3: Wire Lifecycle, Expand-Before / Shrink-After Resize, Cleanup Legacy Shingles & Docs

**Files:**
- Modify: `Sources/Tools/StickyNotesTool.swift:24-485`
- Modify: `Sources/Tools/StickyNotesCore.swift` (remove unused `StickyNoteDeckPagination.slice`)
- Modify: `Sources/Tools/StickyNotesUI.swift` (remove unused `shingleHeight`, `panelSize(shingleCount:hasOverflow:)`, `previewOffsetY`)
- Modify: `tests/tools/main.swift`
- Modify: `docs/PRODUCT_PROGRESS.md`
- Modify: `docs/tools-module.md`

**Interfaces:**
- Consumes: `StickyNotesDeckModel`, `StickyNotesDeckView`, `StickyPreviewPanelController`, `StickyNotesDeckLayout.*`, `StickyNoteDeckPagination.accordionSlice` from Tasks 1 & 2.
- Produces: Pure testable coordinator helper `StickyDeckResizePolicy` (or `StickyNotesDeckResizeState`) governing expand-before / shrink-after timer cancellation and delete/empty-store expansion decisions.

- [ ] **Step 1: Add failing tests in `tests/tools/main.swift` for `StickyDeckExpansionPolicy`**

Test pure state transitions:
- Opening with non-empty active notes → `initialExpandedID == nil`.
- Opening with empty active notes → creates blank note and `initialExpandedID == fresh.id`.
- Deleting expanded note when other active notes remain → next `expandedID == nil`.
- Deleting the last active note (placeholder created) → next `expandedID == placeholder.id`.
- Archiving expanded note when other active notes remain → next `expandedID == nil`.
- Switching from `idA` → `nil` schedules shrink; switching `nil` → `idB` cancels pending shrink (`shouldScheduleShrink == false`, `shouldResizeImmediately == true`).

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify tests fail**

Run: `bash scripts/check-tools.sh`
Expected: FAIL with missing `StickyDeckExpansionPolicy`.

- [ ] **Step 3: Implement `StickyDeckExpansionPolicy` and wire `StickyNotesTool.swift`**

- Add `previewController = StickyPreviewPanelController()` and `pendingShrinkWork: DispatchWorkItem?` to `StickyNotesTool`.
- `openDeck(from anchor:)`:
  - If `store.activeNotes.isEmpty`, create blank note and set `initialExpandedID = fresh.id`, `store.selectedNoteID = fresh.id`.
  - Else set `initialExpandedID = nil`.
  - Compute initial panel size via `StickyNotesDeckLayout.panelSize(visibleCount:expandedIndex:)` and initial frame via `StickyNotesDeckLayout.frame(...)`.
  - Wire `onSelectRow`, `onCollapse`, `onHoverRow`, `onNewNote`, `onDeleteNote`, `onArchive`, `onPinToggle`, `onOpenLibrary`, `onClose`.
- `selectRow(_ id: String)`:
  - `previewController.hide()`
  - Cancel `pendingShrinkWork`.
  - `store.selectedNoteID = id`
  - Compute expanded `visibleCount` / `expandedIndex` and resize `deckPanel` synchronously via `anchoredResizeFrame` BEFORE animating `withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { model.expandedNoteID = id }`.
- `collapseExpandedRow()`:
  - `previewController.hide()`
  - `model.isFinding = false`
  - `withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) { model.expandedNoteID = nil }`
  - Schedule cancellable `pendingShrinkWork` after `0.34s` to shrink `deckPanel` back to narrow `panelSize(visibleCount:expandedIndex: nil)` via `anchoredResizeFrame`.
- `handleHoverRow(_ payload:)`:
  - If `nil` or `deckPanel == nil`: `previewController.hide()`.
  - Else compute `rowScreenFrame` via `StickyNotesDeckLayout.rowScreenFrame(...)` and call `previewController.show(note:rowScreenFrame:visibleFrame:relativeTo: deckPanel)`.
- `newDeckNote()`: create note, `selectRow(fresh.id)` (expands immediately at top).
- `deleteNote` / `archiveNote`: hide preview, apply `StickyDeckExpansionPolicy`, and update `model.expandedNoteID` + `resizeDeckIfNeeded()`.
- Local keyDown monitor: handle `⌘N` on `deckPanel` when no editor is focused (`expandedNoteID == nil`) to call `newDeckNote()`; keep `Esc` closing find bar first, then closing deck.
- Hide `previewController` and cancel `pendingShrinkWork` in `closeDeck`, `setEnvironmentHidden(true)`, `setModalPanelVisible(true)`, `flushAndCloseAll`, and `deinit`.
- Remove obsolete legacy shingle helpers (`StickyNoteDeckPagination.slice`, `shingleHeight`, `panelSize(shingleCount:hasOverflow:)`, `previewOffsetY`).

- [ ] **Step 4: Run full verification suite**

Run:
1. `bash scripts/check-tools.sh`
2. `bash scripts/check-rig.sh`
3. `bash scripts/check-skins.sh`
4. `bash scripts/check-eye-closure.sh`
5. `c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test`
6. `c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test`
7. `./build.sh`

Expected: All 7 checks PASS with exit code 0.

- [ ] **Step 5: Update `docs/PRODUCT_PROGRESS.md` and `docs/tools-module.md`**

- Document the Sticky Notes accordion list redesign (Scheme A narrow list, staggered top-to-bottom entrance, independent right-side hover preview panel with auto-flip, in-place accordion expansion, compact footer strip) in both docs.

- [ ] **Step 6: Commit Task 3**

```bash
git add Sources/Tools/StickyNotesCore.swift Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesTool.swift tests/tools/main.swift docs/PRODUCT_PROGRESS.md docs/tools-module.md
git commit -m "feat(sticky-notes): wire accordion lifecycle, hover preview panel and docs"
```

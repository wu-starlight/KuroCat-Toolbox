# Sticky Notes Accordion List Redesign (macOS)

Date: 2026-12-02  
Scope: macOS `Sources/Tools/StickyNotes*.swift`, `tests/tools/main.swift`, `docs/PRODUCT_PROGRESS.md`, `docs/tools-module.md`  
Size: Focused single-module UI/interaction redesign

---

## 1. Intent & Why

Clicking the Sticky Notes tool button currently opens Noty's shingle-stack deck (`StickyNotesDeckView`): every inactive note stretches across a `330–360pt` wide horizontal strip, and the active note is unconditionally opened as a `360×300pt` card below them. On the desktop beside KuroCat's compact vertical tool rail, this feels wide, heavy, and cluttered when the user just wants to glance at their notes or pick one.

We want clicking the Sticky Notes button to open a **compact, narrow list of note titles** that cascades smoothly from top to bottom, shows the existing hover preview card to the **right** of the hovered item, and **expands any clicked note in-place** like an accordion—smoothly pushing the rows beneath it downward—while keeping the unselected rows narrow (Scheme A).

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **Initial pure title list**: Clicking the rail button (or pressing `⌃⌥N`) opens a compact `212pt`-wide vertical list of note titles with no note expanded by default (unless the store has 0 notes, in which case a fresh note is created and expanded immediately).
- **Staggered entrance animation**: List rows and the bottom action bar cascade in smoothly from top to bottom (`45ms` stagger, spring ease-out; instant when Reduce Motion is enabled).
- **Right-side hover preview**: Hovering a collapsed row displays `StickyNotePreviewCard` in an independent click-through panel to the **right** of that row, automatically flipping to the **left** when near the right screen edge.
- **In-place accordion expansion (Scheme A)**: Clicking a row expands it in-place into the full `360×300pt` `StickyNoteCardView`, pushing all rows below it smoothly downward while keeping all unselected rows above/below narrow (`212pt`, left-aligned with the card).
- **Compact list actions**: Provide a slim `212pt` bottom strip (`+ 新建` / `全部` and `+N` overflow picker when notes exceed `maxVisibleTabs`) so creating, searching, or opening All Notes & Archive works without first expanding a note.
- **Feature parity**: Retain drag-to-reorder on collapsed rows, right-click context menu (pin/archive/color/delete), session-only pinning, 10s undo-delete toast, Quick Capture, Library window, `notes.json` format, and zh/en/ru localization.

### Non-Goals
- Changing the `notes.json` storage schema or rich-text/Markdown/image editor behavior inside `StickyNoteCardView`.
- Changing Pinned Note floating windows, Quick Capture, or the All Notes & Archive library window.
- Porting Sticky Notes to Windows or Linux (tracked separately in `docs/PRODUCT_PROGRESS.md`).

### Anti-Goals
- **No jump on expand**: Expanding a row in the middle must not shift rows above it upward or jump the deck horizontally away from the rail button (except when clamped against screen bounds).
- **No transparent hit-target theft**: Transparent space beside narrow rows or where the preview card appears must never swallow clicks meant for underlying windows.
- **No clipped shadows or AppKit/SwiftUI resize jitter**: Animating accordion open/close must not clip card shadows or stutter against `NSWindow.setFrame`.

---

## 3. Constraints

- Main binary deployment target remains macOS 11.0 Universal; all Sticky Notes code stays gated under `@available(macOS 15.0, *)`.
- Must stay `.accessory` (no Dock icon, no activation policy changes).
- All user-visible strings use `L(zh, en, ru)`.
- Must pass `scripts/check-tools.sh` plus the standard repo checks (`check-rig.sh`, `check-skins.sh`, `check-eye-closure.sh`, `parse_test`, `update_verify_test`, `./build.sh`).

---

## 4. Approaches Considered

### Approach 1 (Selected): Main Accordion `NSPanel` + Independent Hover Preview `NSPanel`
- `StickyNotesDeckPanel` wraps only the accordion list and expanded card. At rest it is sized tightly to the narrow list (`212pt` content + shadow inset).
  - **On expand**: resize `deckPanel` synchronously to the expanded target frame (keeping top-left anchored, clamped to `visibleFrame`), then trigger the SwiftUI spring animation. Zero clipping, zero frame-vs-SwiftUI desync.
  - **On collapse**: run the SwiftUI spring collapse first, then shrink `deckPanel` back to the narrow width after `~0.34s` via a cancellable timer (keeping top-left anchored).
- `StickyPreviewPanelController` owns a lightweight borderless, non-activating `NSPanel` (`ignoresMouseEvents = true`, `.popUpMenu` level ordered above `deckPanel`) that positions `StickyNotePreviewCard` directly beside the hovered row (right by default, auto-flipping left near the right screen edge).
- **Trade-off**: Adds a small auxiliary panel lifecycle to sync with close/hide events (same pattern as `StickyUndoToastController`), in exchange for clean hit-testing, zero hover resize flicker, and tight anchoring beside the rail button.

### Approach 2 (Rejected): Single Oversized Transparent `NSPanel`
- Pre-allocate a ~`600pt`-wide transparent `NSPanel` hosting both the accordion and the right-side preview card inside one SwiftUI view.
- **Why rejected**: Oversized transparent `NSHostingView` frames intercept background mouse clicks and get pushed far away from the rail button whenever KuroCat sits near the right half of the screen.

---

## 5. Detailed Design

### 5.1 Ordering & Pagination (`StickyNoteDeckPagination`)
- Replace "extract active note to bottom" with **order-preserving slicing**:
  - `accordionSlice(notes:expandedID:maxVisibleTabs:) -> (visibleNotes: [StickyNote], overflowCount: Int)`
  - Sort active notes by `order <` (tie-break `modified >`).
  - If `expandedID` is `nil` or already within `sorted.prefix(maxVisibleTabs)`, return `Array(sorted.prefix(maxVisibleTabs))`.
  - If `expandedID` is beyond `maxVisibleTabs` (e.g., picked from `+N` overflow search), take `sorted.prefix(maxVisibleTabs - 1)` plus that expanded note so it stays visible in the deck.
  - `overflowCount = max(0, sorted.count - visibleNotes.count)`.

### 5.2 Geometry & Layout (`StickyNotesDeckLayout`)
- Constants:
  - `narrowWidth: CGFloat = 212`
  - `cardWidth: CGFloat = 360`, `cardHeight: CGFloat = 300`
  - `rowHeight: CGFloat = 32`, `rowSpacing: CGFloat = 5`
  - `footerHeight: CGFloat = 30`
  - `expandedExtraSpacing: CGFloat = 4` (top/bottom breathing margin around an expanded card when adjacent to other rows)
  - `shadowInset = EdgeInsets(top: 10, leading: 12, bottom: 16, trailing: 12)` (since `deckPanel.hasShadow = false`, SwiftUI renders crisp per-card shadows inside the inset without clipping or stale WindowServer shadow artifacts).
  - `previewWidth: CGFloat = 224`, `previewGap: CGFloat = 10`.
- `panelSize(visibleCount:isExpanded:expandedIndex:) -> CGSize`:
  - Content width: `isExpanded ? cardWidth : narrowWidth`.
  - Content height: sum of row heights (`cardHeight` for expanded row, `rowHeight` for each collapsed row) + inter-row `rowSpacing` + `expandedExtraSpacing` margins + footer gap + `footerHeight`.
  - Total panel size adds horizontal (`leading + trailing`) and vertical (`top + bottom`) shadow insets.
- `anchoredResizeFrame(currentFrame:newSize:visibleFrame:) -> CGRect`:
  - Preserves `currentFrame.maxY` (top edge fixed) and `currentFrame.minX` (left edge fixed), clamped into `visibleFrame.insetBy(dx: screenInset, dy: screenInset)` so rows above the expanded item stay rock-steady.
- `previewFrame(rowScreenFrame:previewSize:visibleFrame:) -> CGRect`:
  - Preferred `x = rowScreenFrame.maxX + previewGap`.
  - If `x + previewSize.width > bounds.maxX`, flip to `rowScreenFrame.minX - previewGap - previewSize.width`.
  - `y = rowScreenFrame.maxY - previewSize.height` (top-aligned with hovered row), clamped inside `bounds`.

### 5.3 Interactions & State Machine
- **Opening the deck (`StickyNotesTool.openDeck`)**:
  - If `store.activeNotes.isEmpty`: create one blank note and set `model.expandedNoteID = fresh.id` (skip stagger so user can type immediately).
  - Otherwise: set `model.expandedNoteID = nil` and run the staggered top-to-bottom cascade entrance (`45ms` per row).
- **Row hover**:
  - After `0.18s` hover on any collapsed row (when not dragging and overflow popover is closed), show `StickyPreviewPanelController` for that note at `previewFrame(...)` with a quick opacity + 6pt horizontal slide-in.
  - Mouse exit, clicking any row, starting a drag, opening overflow, or closing the deck cancels the timer and hides the preview panel immediately.
- **Click row**:
  - Clicking a collapsed row sets `expandedNoteID = note.id` (and updates `store.selectedNoteID = note.id`), hides preview, expands `deckPanel` synchronously, and runs the SwiftUI spring accordion transition.
  - Clicking another collapsed row while one is already expanded smoothly collapses the previous one and expands the new one in-place.
- **Collapse to list**:
  - `StickyNoteCardView` gains optional `onCollapse: (() -> Void)?` in `StickyNoteCardActions`, rendering a `chevron.up` button in the card header when provided.
  - Clicking collapse sets `expandedNoteID = nil` with spring animation and shrinks `deckPanel` back to `narrowWidth` after `0.34s` (cancelled if another row is opened before completion).
- **Keyboard**:
  - `Esc` inside deck: if `isFinding` is true, close find bar; otherwise close the deck (unchanged).
  - `⌘N` inside deck (collapsed or expanded): create a new note at the top of the list and immediately expand it.
- **Footer bar (`212pt` wide)**:
  - Left: `+ 新建` (`plus`) → creates and expands a new note.
  - Right: if `overflowCount > 0`, `+N` button opens the search/overflow popover (selecting a note expands it in-place) alongside a compact `rectangle.stack` icon for All Notes; if `overflowCount == 0`, shows `全部` (`rectangle.stack`) button opening `StickyNotesLibraryWindow`.

### 5.4 Left to the Builder
- Exact spring tuning (`response` / `dampingFraction`), subtle row hover nudge (`+2pt`), and preview panel transition curves so it feels native on macOS 15.
- Updating unit tests in `tests/tools/main.swift` to cover `accordionSlice`, `panelSize`, `anchoredResizeFrame`, `previewFrame` (including right-edge flip), and expand/collapse state behavior.
- Updating `docs/PRODUCT_PROGRESS.md` and `docs/tools-module.md` after implementation and verification.

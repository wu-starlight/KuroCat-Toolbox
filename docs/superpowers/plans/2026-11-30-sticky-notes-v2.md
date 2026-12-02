# Sticky Notes v2 (Noty Feature Parity) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring KuroCat's macOS 15+ Sticky Notes tool to full everyday feature parity with `aimen08/noty` — adding 10-second Undo Toast deletion, Archive + All Notes searchable library window, Quick Capture (`⇧⌘Space`), inline resizable images, font/size/Markdown settings, full in-note shortcuts, drag-to-reorder shingle tabs, tab context menu, full-header pinned cards, RTL/LTR direction menu, plus fixing `NSApp.mainMenu` Edit dispatch, hover-preview occlusion, and dynamic saved-status timestamps.

**Architecture:** Extends the v1 `Sources/Tools/StickyNotes*.swift` suite in-place and adds two focused modules — `StickyNotesImages.swift` (adapted from Noty `ImageStore.swift` + `NoteImages.swift`, scoped per `storageDir`) and `StickyNotesExtras.swift` (adapted from Noty `UndoToast.swift`, `QuickCapture.swift`, and `LibraryWindow.swift`, without Dock activation policy bouncing). Quick Capture reuses KuroCat's existing Carbon `HotKeyStore`/`HotKeyManager` via a namespaced `"\(toolID)#quickCapture"` key. Everything remains gated by `@available(macOS 15.0, *)` so `build.sh` stays `macOS 11.0+` Universal (`arm64` + `x86_64`) with zero third-party packages.

**Tech Stack:** Swift 5, AppKit, SwiftUI (`@available(macOS 15.0, *)`), Combine, Carbon (`HotKeyManager`), UniformTypeIdentifiers; compiled via `build.sh` and tested via `scripts/check-tools.sh`.

**Spec:** [docs/superpowers/specs/2026-11-30-sticky-notes-v2-design.md](../specs/2026-11-30-sticky-notes-v2-design.md)

## Global Constraints

- `build.sh` keeps `-target arm64-apple-macos11.0` and `-target x86_64-apple-macos11.0` Universal build with zero external dependencies.
- All v2 SwiftUI / macOS 15 types stay gated with `@available(macOS 15.0, *)`; macOS 11–14 silently skips `type == "stickyNotes"`.
- Zero Dock icon bouncing: `StickyNotesLibraryWindow` is a normal `NSWindow` and must NEVER call `NSApp.setActivationPolicy(.regular)`.
- `AppDelegate.applicationDidFinishLaunching` must install a minimal `NSApp.mainMenu` Edit submenu (`undo:`/`redo:`/`cut:`/`copy:`/`paste:`/`selectAll:`) so standard editing & `⌘V` image paste work in `.accessory` mode.
- Zero on-screen presence at rest when no note is pinned; pinned notes remain session-only and reset on launch.
- Quick Capture adds NO extra button on the cat's hover rail — triggered via global hotkey (`⇧⌘Space` default), rail right-click menu, or menu bar.
- All user-facing strings (including all ported image context menus/tooltips) localized via `L(zh, en, ru)`.
- Must not touch `shared/rig.json`, cat rendering red lines (`drawNativeScruffDragCat`, `drawDragLimb`, `drawMark`), or auto-update verification.
- Must attribute all newly adapted Noty modules (`ImageStore`, `NoteImages`, `UndoToast`, `QuickCapture`, `LibraryWindow`) in `THIRD_PARTY_NOTICES.md` and file headers.

## Review Focus

1. **v1 → v2 `notes.json` backward compatibility & `activeNotes` everywhere:** Existing v1 `notes.json` lacks `"archived"`; decoding must default `archived = false` without corrupt-file backup, and all deck/selection/blank-cleanup paths must operate on `activeNotes` (never opening an empty blank panel when all notes are archived) (pinned in Tasks 1 & 6).
2. **Image token security, Markdown-off resilience & corrupt-load orphan safety:** Path-traversal tokens (`../`) must be rejected; image tokens must be hidden unconditionally BEFORE `if markdownEnabled` and skipped by `link` regex; orphan cleanup must NEVER run after a corrupt `notes.json` fallback and must protect `pendingUndo?.note` references during the 10-second undo window (pinned in Tasks 1 & 2).
3. **AppKit focus, `NSApp.mainMenu` Edit dispatch & `NSWindow.Level` layering:** `.accessory` app requires a minimal Edit `mainMenu` plus `TaskTextView.validateUserInterfaceItem` + `registerForDraggedTypes` for `⌘V` image paste & drag-drop; `NSOpenPanel` ("Insert Image…") must suspend deck dismissal and lower `deckPanel` below `.modalPanel`; `UndoToast` and `QuickCapture` must use `popUpMenuWindow + 2` (never `.statusBar` 25 behind `.popUpMenu` 101 / `fullScreenOverlay` 102); `UndoToast` clicks must be exempted from deck outside-click; `Esc` must be scoped to `deckPanel` and separately supported on `PinnedNotePanel` (pinned in Tasks 3, 5, 6, 7).
4. **CJK IME composition & first-responder shortcut safety:** `QuickCapture`'s `.onKeyPress(.return/.escape)` must yield when `hasMarkedText() == true`; `⌘⌫`/`⌘B`/`⌘I`/`⌘E`/`⌘L`/`⌘T` must require `window?.firstResponder === self` so pressing `⌘⌫` in Title/Find/Library Search never deletes the note; `⌃+`/`⌃-` must be handled in `TaskTextView.keyDown(with:)` rather than `performKeyEquivalent` (pinned in Tasks 3 & 5).
5. **Layout fit, Quick Capture hotkey routing & macOS 11 compile verification:** Compact card footer (`≤ 274 pt`) must fit `280 pt` `PinnedNotePanel.minSize.width`; Settings `ShortcutRecorderView` must be `150 pt` wide (fitting `"⇧⌘Space"`) with conflict-checked Reset across all tool + `#quickCapture` IDs; `#quickCapture` routing must prefer literal `tool.id` matches first and enforce `environmentHidden`; font/size/Markdown edits must NOT reload `ToolRegistry` (pinned in Tasks 4 & 7).

---

### Task 1: Model Backward Compat, Archive, Reorder, 10s Soft-Delete Undo, Display Prefs & Quick Capture Hotkey

**Files:**
- Modify: `Sources/Tools/ToolModel.swift`
- Modify: `Sources/Tools/HotKeyManager.swift`
- Modify: `Sources/Tools/StickyNotesCore.swift`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: Existing `ToolPreferences`, `HotKeyStore`, `KeyComboValidator`, `StickyNote`, `StickyNotesStore`.
- Produces:
  - `ToolPreferences`: `noteFontName: String` (default `""`), `noteFontSize: CGFloat` (default `13.5`, clamped `10...24`), `noteMarkdownEnabled: Bool` (default `true`), persisted to `UserDefaults` (`KuroCat.NoteFontName`, `KuroCat.NoteFontSize`, `KuroCat.NoteMarkdownEnabled`).
  - `StickyNotesHotKeys.quickCaptureBindingID(for toolID: String) -> String` (`"\(toolID)#quickCapture"`) and `StickyNotesHotKeys.toolID(fromQuickCaptureBindingID:) -> String?`.
  - `KeyComboValidator.defaultQuickCaptureCombo` (`keyCode: 49`, `cmdKey | shiftKey`, display `"⇧⌘Space"`) and `HotKeyStore.seedDefaultQuickCaptureIfNeeded(firstStickyNotesID: String?)` (key `"KuroCat.ToolHotkeysQuickCaptureSeeded"`).
  - `StickyNoteFace` & `StickyNotesInk.faces` (Noty's 9 curated faces filtered by `NSFont(name:size:) != nil`) + `StickyNotesInk.body(_:fontName:)` / `bodyFont(_:fontName:)` (un-gated macOS 11+ by taking explicit `fontName: String = ""`).
  - `@available(macOS 15.0, *) final class StickyNotesDisplayPrefs: ObservableObject`: `static let shared`, `@Published var fontName: String`, `@Published var fontSize: CGFloat`, `@Published var markdownEnabled: Bool`, `stepFontSize(by delta: CGFloat)`.
  - `StickyNote`: adds `var archived: Bool = false` with custom backward-compatible `init(from:)` (`decodeIfPresent(Bool.self, forKey: .archived) ?? false`), plus `StickyNote.strippingImageTokens(_:)` applied inside `derivedTitle(from:)` and `preview`.
  - `StickyNotesStore`:
    - `activeNotes: [StickyNote]` (`!archived`, sorted by `order` asc, `modified` desc)
    - `archivedNotes: [StickyNote]` (`archived`, sorted by `modified` desc)
    - `activeNote` & `cleanupUnusedBlankNote` updated to check `activeNotes` (never deleting the only active note when archived notes exist)
    - `@Published private(set) var isSaving: Bool` (updated safely off view-update cycles)
    - `@Published private(set) var pendingUndo: PendingDelete?` (`struct PendingDelete: Equatable { let note: StickyNote; let placeholderID: String?; let deadline: Date }`)
    - `setArchived(_ archived: Bool, id: String)` (updates `selectedNoteID` to next active note if archiving selected)
    - `reorderActive(fromID: String, toID: String)` (rewrites `order` strictly ascending for `activeNotes` and saves)
    - `softDelete(id: String, undoWindow: TimeInterval = 10, ensureNonEmptyDeck: Bool = false, defaultColorIndex: Int = 0)` (commits previous pending delete first, removes target, optionally creates blank placeholder tracked in `PendingDelete.placeholderID`, sets 10s timer)
    - `undoDelete() -> StickyNote?` (restores `pendingUndo.note`, deletes `placeholderID` if still blank, selects restored note, cancels timer, saves)
    - `commitPendingDelete()` (clears `pendingUndo`, triggers orphan cleanup via `onCommitOrphanSweep` / direct `imageStore` wired in Task 2)
    - `deletePermanently(id: String)` (permanent delete from Archive view, no undo toast)
    - `referencedImageIDs() -> Set<String>` (union across all `notes` + `pendingUndo?.note`)
    - `didLoadCleanly: Bool` (true only when `notes.json` decoded without error or did not exist yet; false after corrupt-file backup so orphan cleanup never wipes user images on corrupt load).

- [ ] **Step 1: Write failing tests in `tests/tools/main.swift`**

Add unit tests asserting:
1. Decoding a v1 `notes.json` payload (without `"archived"` field) succeeds with `note.archived == false` and produces zero `notes.corrupt-*` files.
2. `StickyNotesStore.setArchived(true, id:)` moves the note from `activeNotes` to `archivedNotes`, clears it from `pinnedIDs`, and `cleanupUnusedBlankNote` does NOT delete the sole active blank note even when archived notes exist.
3. `StickyNotesStore.reorderActive(fromID:toID:)` updates `activeNotes.map(\.id)` to the requested order and survives `flushAll()` + fresh reload.
4. `StickyNotesStore.softDelete(id:undoWindow: 10, ensureNonEmptyDeck: true)` sets `pendingUndo`, keeps `referencedImageIDs()` containing the deleted note's image UUIDs, and `undoDelete()` restores the deleted note while removing the auto-created blank placeholder (note count stays 1, not 2!); `commitPendingDelete()` removes the deleted note's UUIDs from `referencedImageIDs()`.
5. `StickyNote.derivedTitle(from: "![image](noty-img://ABC-123)\nHello")` returns `"Hello"`, and `preview` strips `![image|300](noty-img://ABC-123)`.
6. `KeyComboValidator.defaultQuickCaptureCombo.display == "⇧⌘Space"`, `StickyNotesHotKeys.quickCaptureBindingID(for: "sticky-notes") == "sticky-notes#quickCapture"`, and `HotKeyStore.seedDefaultQuickCaptureIfNeeded` assigns `⇧⌘Space` once without clobbering existing bindings.
7. `ToolPreferences` persists `noteFontName`, clamps `noteFontSize` to `10...24`, and persists `noteMarkdownEnabled`.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing new symbols).

- [ ] **Step 3: Implement updates in `ToolModel.swift`, `HotKeyManager.swift`, and `StickyNotesCore.swift`**

- Add display preferences to `ToolPreferences` (`ToolModel.swift`).
- Add `StickyNotesHotKeys`, `defaultQuickCaptureCombo`, and `seedDefaultQuickCaptureIfNeeded` (`HotKeyManager.swift`).
- Add `archived` backward-compatible `Codable`, `StickyNoteFace` + Noty's 9 fonts (`StickyNotesInk`), `StickyNotesDisplayPrefs`, `activeNotes`/`archivedNotes`, `setArchived`, `reorderActive`, `softDelete`/`undoDelete`/`commitPendingDelete`/`deletePermanently`, `isSaving`, `didLoadCleanly`, and image-token stripping in `StickyNotesCore.swift`.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ToolModel.swift Sources/Tools/HotKeyManager.swift Sources/Tools/StickyNotesCore.swift tests/tools/main.swift
git commit -m "feat(tools): add note archive, reorder, 10s undo delete, display prefs, and quick-capture hotkey"
```

---

### Task 2: Per-Store Inline Images Engine (`StickyNotesImages.swift`) & Markdown Token Hiding

**Files:**
- Create: `Sources/Tools/StickyNotesImages.swift`
- Modify: `Sources/Tools/StickyNotesCore.swift` (`lazy var imageStore` + safe orphan sweep hooks)
- Modify: `Sources/Tools/StickyNotesMarkdown.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `NSAttributedString.Key.notyHidden`, `EditorStyleEngine`, `StickyNotesStore`.
- Produces:
  - **macOS 11+ types (un-gated so tests and `StickyNotesMarkdown` compile cleanly under `-target ...macos11.0`):**
    - `StickyImageToken: Equatable` (`id: String`, `width: CGFloat?`, `range: NSRange`).
    - `StickyImageTokenParser`: `scheme = "noty-img"`, `tokens(in:)`, `token(id:width:)`, `isValidID(_:)`, `strippingTokens(from:)`.
    - `final class StickyImageStore`: `static func shared(for storageDir: URL) -> StickyImageStore`, stores under `<storageDir>/images/` (**directory created ONLY inside `save(data:ext:)`, never on read/init**), `save(image:)` (scales longest side to `≤ 2048 px` before PNG), `save(data:ext:)`, `image(id:)` (rejects invalid/traversal IDs, cached via `NSCache`), `fileURLIfExists(id:)` (for "Open in Preview"), `removeOrphans(keeping:)`.
    - `StickyImagePasteboard` (`isImageFile`, `saveFile(at:into:)`, `imageIDs(from:into:)`, `canProvideImage`).
    - `NoteImageMetrics` (`displaySize(id:tokenWidth:containerWidth:store:)`).
    - `ImageLineLayoutDelegate: NSObject, NSLayoutManagerDelegate`.
  - **`@available(macOS 15.0, *)` types:**
    - `NoteImageOverlayManager` (takes `textView: TaskTextView` and `imageStore: StickyImageStore`; renders clickable image overlays, selection ring, corner/edge drag resize handles with live `W × H` badge writing width back to token, keyboard arrow/delete helpers, and localized `L(zh, en, ru)` image context menu: Copy Image / Open in Preview / Delete — **image cropping omitted per Spec §2 item 4**).
  - `StickyNotesStore.imageStore: StickyImageStore` (lazy per `storageDir`); calls `imageStore.removeOrphans(keeping: referencedImageIDs())` directly inside `loadIfNeeded()` (**ONLY when `didLoadCleanly == true`**), `commitPendingDelete()`, and `deletePermanently()`.
  - `EditorStyleEngine.apply(...)` hides `StickyImageTokenParser.tokens(in: fragment)` with `.notyHidden` unconditionally **BEFORE** `if markdownEnabled`, and passes those ranges into `markdown(...)` so `each(link)` skips any range intersecting an image token.

- [ ] **Step 1: Add `StickyNotesImages.swift` to `scripts/check-tools.sh` and write failing tests in `tests/tools/main.swift`**

Tests assert:
1. `StickyImageTokenParser.tokens(in:)` parses both `![image](noty-img://UUID-1)` and `![image|320](noty-img://UUID-2)` with exact `id`, `width`, and UTF-16 `range`.
2. `StickyImageStore` does NOT create `<tempDir>/images/` on `shared(for:)` or `image(id:)`, rejects path-traversal IDs (`"../secret"`, `"a/b"`, `""`), saves valid PNG data into `<tempDir>/images/`, reloads it, and `removeOrphans(keeping:)` deletes only unreferenced files.
3. Corrupt `notes.json` reload does NOT delete existing files in `<tempDir>/images/` (orphan cleanup skipped when `didLoadCleanly == false`).
4. `EditorStyleEngine.apply` with `markdownEnabled: false` STILL applies `.notyHidden` to `![image](noty-img://ABC-123)`; with `markdownEnabled: true`, `![image](noty-img://ABC-123)` has `.notyHidden` and NO `.underlineStyle` / `.link` attribute from the link regex, even on `activeLine`.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `StickyNotesImages.swift`).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesImages.swift`, wire `StickyNotesCore.swift` & `StickyNotesMarkdown.swift`**

- Port `/tmp/noty-ref/Sources/ImageStore.swift` and `/tmp/noty-ref/Sources/NoteImages.swift` (with MIT header), converting to per-directory `StickyImageStore`, removing crop UI/crop toolbar & `.stickies` hooks, localizing all remaining menu/tooltip strings with `L(zh, en, ru)`.
- Wire `lazy var imageStore = StickyImageStore.shared(for: storageDir)` and safe orphan cleanup into `StickyNotesStore`.
- Update `StickyNotesMarkdown.swift` to hide image tokens unconditionally before `if markdownEnabled` and skip intersecting matches in `each(link)`.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesImages.swift Sources/Tools/StickyNotesCore.swift Sources/Tools/StickyNotesMarkdown.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): port Noty per-store inline images, token hiding, and safe orphan cleanup"
```

---

### Task 3: Full Editor Upgrade — Images, RTL/LTR Menu, Dynamic Save Status, Font/Size/Markdown & Focus-Safe Shortcuts

**Files:**
- Modify: `Sources/Tools/StickyNotesEditor.swift`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyImageStore`, `StickyImagePasteboard`, `NoteImageOverlayManager`, `ImageLineLayoutDelegate`, `StickyNotesDisplayPrefs`, `StickyNotesInk`, `StickyNoteTextDirection`, `StickyNotesStore.isSaving`.
- Produces (`@available(macOS 15.0, *)`):
  - `StickyNoteCardActions` struct holding closures (`onPinToggle`, `onArchive`, `onNewNote`, `onDeleteNote`, `onOpenLibrary`, `onClose`, `onModalPanelVisibilityChanged: (Bool) -> Void`).
  - `StickySaveStatus.text(isSaving: Bool, modified: TimeInterval, now: TimeInterval) -> String` (pure, macOS 11+ testable).
  - `StickyNoteShortcutAction.resolve(key: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> StickyNoteShortcutAction?` (pure, macOS 11+ testable, using exact normalized modifier set `modifiers.intersection([.command, .shift, .option, .control])`).
  - `TaskTextView`:
    - Calls `registerForDraggedTypes([.fileURL, .tiff, .png])` in `init(frame:textContainer:)`.
    - Overrides `validateUserInterfaceItem(_:)` so `paste:` / `pasteAsPlainText:` returns `true` when `StickyImagePasteboard.canProvideImage(.general)` (required since `isRichText = false`).
    - Overrides `paste(_:)`, `draggingEntered(_:)`, `performDragOperation(_:)`, `menu(for:)` (adds「插入图片… / Insert Image… / Вставить изображение…」invoking `onModalPanelVisibilityChanged(true)` before `NSOpenPanel.runModal()` and `false` after!), `deleteBackward(_:)`, `deleteForward(_:)`, and arrow-key image stepping.
    - Focus-safe shortcuts:
      - In `performKeyEquivalent(with:)`: requires `window?.firstResponder === self` for editor-scoped shortcuts (`⌘B`/`⌘I`/`⌘E`/`⌘L`/`⌘T`/`⌘⌫`), preventing `⌘⌫` in Title/Find/Library Search from deleting the note; dispatches card-scoped shortcuts (`⌘F`/`⌘.`/`⌘P`/`⌘N`/`⇧⌘A`/`⌥⌘A`/`⌘W`) with exact modifier flags (disabled `⌘P`/`⇧⌘A` when `isArchived == true`).
      - In `keyDown(with:)`: handles Control-only font-size shortcuts (`⌃=`/`⌃+` → `+1.5`, `⌃-` → `-1.5`) via `StickyNotesDisplayPrefs.shared.stepFontSize(by:)`.
      - Overrides `cancelOperation(_:)` so `Esc` closes find bar first or invokes `onClose` (enabling `Esc` inside `PinnedNotePanel` as well as deck!).
  - `StickyNoteTextView` takes `imageStore: StickyImageStore` and `fontName: String` (included in `styleToken` alongside `color|fontSize|fontName|markdownEnabled`, and passed into `StickyNotesInk.body(_:fontName:)`).
  - `StickyNoteTextDirectionMenu: View` (adapted from Noty `NoteTextDirectionMenu`: Auto / LTR / RTL borderless menu).
  - `StickyNoteCardView`:
    - Observes `StickyNotesDisplayPrefs.shared`.
    - Accepts `isDraggableHeader: Bool = false`, `showsCloseButton: Bool = true`, `isReadOnlyArchive: Bool = false`, `actions: StickyNoteCardActions`.
    - Header: editable title + compact dynamic `StickySaveStatus` (`.layoutPriority(-1)`, refreshes every 30s while visible) + `StickyNoteTextDirectionMenu` + `📌` (hidden when archived) + `checklist` + `magnifyingglass` + optional `WindowDragGesture()` on non-interactive header areas when `isDraggableHeader == true`.
    - Compact Footer (`padding(.horizontal, 10)`, `13 pt` color dots `spacing: 4`, `20×19` buttons, total width `≤ 274 pt` to fit `PinnedNotePanel.minSize.width == 280`): 8 color dots + Archive (`archivebox`, hidden when archived) + All Notes (`rectangle.stack`) + New (`plus`) + Delete (`trash`) + optional Close (`xmark` when `showsCloseButton`).

- [ ] **Step 1: Write failing unit tests in `tests/tools/main.swift`**

Tests assert:
1. `StickySaveStatus.text(isSaving: true, ...)` returns localized "Saving…"; `isSaving: false` with `now - modified == 15` returns "Saved · just now"; `now - modified == 180` contains `"3"`.
2. `StickyNoteShortcutAction.resolve`:
   - `⌘T` → `.toggleTask`, `⌘.` → `.cycleColor`, `⌘P` → `.togglePin`, `⌘N` → `.newNote`, `⌘⌫` (`keyCode == 51`) → `.deleteNote`, `⇧⌘A` → `.archiveNote`, `⌥⌘A` → `.openLibrary`, `⌘W` → `.close`, `⌃=` / `⌃+` → `.biggerText`, `⌃-` → `.smallerText`.
   - Plain `⌘A`, `⌘C`, `⌘V`, `⌘Z`, `⇧⌘Z` return `nil` (never hijacked!).
   - `isEditorOnly` is `true` for `.bold`, `.italic`, `.code`, `.link`, `.toggleTask`, `.deleteNote` and `false` for card-level chords.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (`StickySaveStatus` / `StickyNoteShortcutAction` not defined).

- [ ] **Step 3: Implement editor upgrades in `Sources/Tools/StickyNotesEditor.swift`**

Implement all items in Interfaces above, ensuring `StickyNoteTextView` attaches `ImageLineLayoutDelegate` to `HidingLayoutManager`, wires `NoteImageOverlayManager` (refreshing after every incremental & full style pass), and passes `fontName` everywhere.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesEditor.swift tests/tools/main.swift
git commit -m "feat(tools): add inline image editor integration, RTL/LTR menu, dynamic save status, and focus-safe shortcuts"
```

---

### Task 4: Deck UX Upgrade — Non-Occluded Preview Card, Drag-to-Reorder Tabs, Tab Context Menu, `+N` Search & Full-Header Pinned Cards

**Files:**
- Modify: `Sources/Tools/StickyNotesUI.swift`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyNotesStore.activeNotes`, `reorderActive(fromID:toID:)`, `setArchived(_:id:)`, `softDelete(id:)`, `StickyNoteCardView` (`isDraggableHeader`, `actions`), `StickyImageTokenParser.strippingTokens(from:)`.
- Produces (`@available(macOS 15.0, *)`):
  - `StickyNoteSearch.filter(_ notes: [StickyNote], query: String) -> [StickyNote]` (pure, macOS 11+ testable; case-insensitive across `displayTitle` and image-token-stripped `body`).
  - `StickyNotesDeckLayout.previewOffsetY(tabIndex:shingleCount:panelHeight:previewHeight:) -> CGFloat` (pure, macOS 11+ testable).
  - `StickyNotesDeckView`:
    - Paginates `store.activeNotes`.
    - Top-level `ZStack(alignment: .topLeading)`: renders shingle stack + active `StickyNoteCardView`, then renders `StickyNotePreviewCard` LAST with `.allowsHitTesting(false)` after a `220ms` hover debounce (cancelled immediately when drag-to-reorder starts or selection changes).
    - `StickyNotePreviewCard` strips `noty-img://` tokens before rendering preview lines.
    - `StickyShingleTab` uses `.onTapGesture` + `DragGesture(minimumDistance: 5)` (NOT `Button`, so drag does not fight click) to reorder tabs via `store.reorderActive(fromID:toID:)` with visual lift feedback, and attaches `.contextMenu` (Pin/Unpin, Archive, Color submenu with 8 colors, Delete).
    - `overflowPicker` (`+N` popover) has a top search field filtering `store.activeNotes` via `StickyNoteSearch.filter` + a bottom button to open「全部便签与归档」.
  - `PinnedNoteView`:
    - Removes duplicate `dragBar`; wraps `StickyNoteCardView(showsSpine: false, showsHeader: true, showsShadow: false, isDraggableHeader: true, showsCloseButton: true, actions: ...)` inside rounded card chrome.
    - Handles `Esc` (via `TaskTextView.cancelOperation` + panel-level `cancelOperation(_:)` override on `PinnedNotePanel`: closes find bar if open, otherwise dismisses pinned card!).
  - `PinnedNoteManager`:
    - Delete callback calls `store.softDelete(id:)` (never hard delete); archive callback calls `store.setArchived(true, id:)` + `dismiss(noteID)`; openLibrary callback opens `StickyNotesLibraryWindow.shared(for: store.storageDir)`.

- [ ] **Step 1: Write failing unit tests in `tests/tools/main.swift`**

Tests assert:
1. `StickyNoteSearch.filter` matches Chinese and case-insensitive ASCII queries against both `title` and `body`, does NOT match raw `"noty-img"` or image UUID strings inside `![image](noty-img://UUID-XYZ)`, and returns all notes for whitespace-only queries.
2. `StickyNotesDeckLayout.previewOffsetY(tabIndex:shingleCount:panelHeight:previewHeight:)` clamps cleanly inside `[0, panelHeight - previewHeight]` for both top and bottom tabs.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (`StickyNoteSearch` / `previewOffsetY` not defined).

- [ ] **Step 3: Implement deck & pinned-card UX upgrades in `Sources/Tools/StickyNotesUI.swift`**

Implement all items in Interfaces above, verifying `StickyNoteCardView` footer fits comfortably at `280 pt` pinned minWidth.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesUI.swift tests/tools/main.swift
git commit -m "feat(tools): fix preview occlusion, add drag-reorder/context menu/+N search, and full pinned header"
```

---

### Task 5: Undo Toast, Quick Capture (`⇧⌘Space`) & All Notes / Archive Library Window (`StickyNotesExtras.swift`)

**Files:**
- Create: `Sources/Tools/StickyNotesExtras.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyNotesStore`, `StickyNoteCardView`, `StickyNoteSearch`, `StickyNotesDisplayPrefs`, `StickyNotesInk`, `PinnedNoteManager`, `ToolOverlayCoordinator`.
- Produces (`@available(macOS 15.0, *)`):
  - `StickyQuickCaptureLogic.apply(text: String, intoTargetID: String?, store: StickyNotesStore, defaultColorIndex: Int) -> StickyNote?` (checks `!note.archived` for `intoTargetID`, calls `create` + `updateBody`, returns `nil` if blank or if `maximumNotes` blocked creation).
  - `StickyUndoToastController` (cached per `storageDir`):
    - Observes `store.$pendingUndo`, displays 268×44 bottom-center panel at `NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2)` (above deck `101` & `fullScreenOverlay` cat `102`), `.nonactivatingPanel`, `.fullScreenAuxiliary`, with 10s countdown ring +「撤销」calling `store.undoDelete()`.
    - Exposes `var visibleFrame: CGRect?` and `func contains(window: NSWindow?) -> Bool` so `StickyNotesTool`'s outside-click monitor exempts clicks on the Undo Toast!
    - Supports `setEnvironmentHidden(_:)`.
  - `StickyQuickCaptureController` (cached per `storageDir`):
    - `toggle(store:defaultColorIndex:onBeforeShow:)`, `dismiss()`, `var isVisible: Bool`.
    - `CapturePanel` at `NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2)` (no `NSApp.activate()`, 350ms repeat debounce, 350ms `windowDidResignKey` grace).
    - `CaptureView` observes `@ObservedObject var store: StickyNotesStore` & `@ObservedObject var prefs = StickyNotesDisplayPrefs.shared`; previews `StickyNoteColor.at(defaultColorIndex)` when `targetID == nil`; guards `.onKeyPress(.return)` and `.onKeyPress(.escape)` with `(NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true` so CJK IME composition is never broken!
  - `StickyNotesLibraryWindow` (cached per `storageDir`):
    - `static var windowLevelProvider: (() -> NSWindow.Level)?` (injected by `AppDelegate` to match Settings window `.floating` / `popUpMenu + 1`, avoiding `CatSettings` coupling in `check-tools.sh`).
    - `show(mode: StickyLibraryMode, store: StickyNotesStore, defaultColorIndex: Int)`, `var isVisible: Bool`.
    - Standard `NSWindow` (`760×520`, min `640×400`, **NEVER calls `NSApp.setActivationPolicy(.regular)`**).
    - Sidebar: segmented picker「全部便签 / 已归档」+ search field (`StickyNoteSearch.filter`) + note rows (color dot, title, `done/total` badge, image-stripped snippet, relative time, context menu); Detail pane resolves `selected` strictly against `filtered` (advancing selection cleanly when archiving/filtering removes the current note!) and embeds `StickyNoteCardView(showsSpine: false, showsHeader: true, showsShadow: false, showsCloseButton: false, ...)` for active notes or a Restore / Permanently Delete bar + read-only preview for archived notes; pin button talks directly to `PinnedNoteManager.shared(for: store.storageDir)`.

- [ ] **Step 1: Add `StickyNotesExtras.swift` to `scripts/check-tools.sh` and write failing tests in `tests/tools/main.swift`**

Tests assert:
1. `StickyQuickCaptureLogic.apply(text: "   ", ...)` returns `nil` and creates no note.
2. `StickyQuickCaptureLogic.apply(text: "Buy milk", intoTargetID: nil, ...)` creates a new active note with body `"Buy milk"` and `color == defaultColorIndex`.
3. `StickyQuickCaptureLogic.apply(text: "Eggs", intoTargetID: existing.id, ...)` appends `"\nEggs"` to `existing.body`.
4. `StickyQuickCaptureLogic.apply(text: "Into archived", intoTargetID: archived.id, ...)` creates a NEW active note instead of appending into an archived note.
5. `StickyQuickCaptureLogic.apply(text: "Fallback", intoTargetID: "deleted-id", ...)` creates a new active note instead of dropping text.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `StickyNotesExtras.swift`).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesExtras.swift`**

Port `/tmp/noty-ref/Sources/UndoToast.swift`, `QuickCapture.swift`, and `LibraryWindow.swift` with MIT header, `L(zh, en, ru)`, `popUpMenuWindow + 2` levels, IME-safe `CaptureView`, `filtered`-based selection in `LibraryView`, and zero `setActivationPolicy` calls.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesExtras.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): add UndoToast, IME-safe QuickCapture, and Library window"
```

---

### Task 6: `StickyNotesTool` Orchestration, Modal-Panel Guard & Monitor Hardening

**Files:**
- Modify: `Sources/Tools/StickyNotesTool.swift`

**Interfaces:**
- Consumes: `StickyUndoToastController`, `StickyQuickCaptureController`, `StickyNotesLibraryWindow`, `StickyNotesStore` (`activeNotes`, `softDelete`, `setArchived`, `commitPendingDelete`), `StickyNoteCardActions`.
- Produces (`@available(macOS 15.0, *)` on `StickyNotesTool`):
  - `func toggleQuickCapture()` (respects `!environmentHidden`; calls `ensureStore()`, closes any open deck first via `onBeforeShow`, toggles `StickyQuickCaptureController`).
  - `func openLibrary(mode: StickyLibraryMode = .all)` (calls `ensureStore()` so `UndoToast` is active even if deck never opened, closes open deck, shows `StickyNotesLibraryWindow`).
  - `var isLibraryVisible: Bool` / `var isQuickCaptureVisible: Bool`.
  - All deck operations (`openDeck`, `deleteNote`, `archiveNote`, `resizeDeckIfNeeded`) strictly use `store.activeNotes`.
  - **Modal file panel guard (`isPresentingModalPanel: Bool`)**: when `onModalPanelVisibilityChanged(true)` fires for right-click「插入图片…」(`NSOpenPanel`), suspends `localClick` / `outside` / `resignObserver` and temporarily lowers `deckPanel?.level = .normal` so `NSOpenPanel` (`.modalPanel` = 8) opens cleanly in front without destroying the deck; restores `.popUpMenu` and re-focuses deck when `false`.
  - **Monitor hardening**:
    - `Esc` monitor checks `event.window === self.deckPanel` (never swallows `Esc` from `LibraryWindow`, `QuickCapture`, or `PinnedNotePanel`).
    - `localClick` and `outside` monitors exempt `StickyUndoToastController.shared(for: options.storageDir)` (`contains(window:)` / `visibleFrame?.contains(point)`), so clicking「撤销」never closes an open deck.
  - `setEnvironmentHidden(_:)`: hides/dismisses deck, pinned panels, Quick Capture, and Undo Toast.
  - `flushAndCloseAll()`: commits pending delete, dismisses Quick Capture & Undo Toast, flushes store, unpins all.

- [ ] **Step 1: Update `Sources/Tools/StickyNotesTool.swift`**

Implement all orchestration and monitor fixes listed in Interfaces above.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 3: Commit**

```bash
git add Sources/Tools/StickyNotesTool.swift
git commit -m "feat(tools): harden deck monitors, modal open-panel guard, and wire v2 controllers"
```

---

### Task 7: Minimal Edit `mainMenu`, Rail Context Menu, Expanded Settings Tab, `AppDelegate` Routing & `build.sh`

**Files:**
- Modify: `Sources/Tools/ToolRailController.swift`
- Modify: `Sources/OverlayWindow.swift`
- Modify: `Sources/AppDelegate.swift`
- Modify: `build.sh`

**Interfaces:**
- Consumes: `StickyNotesTool.toggleQuickCapture()`, `openLibrary(mode:)`, `isLibraryVisible`, `isQuickCaptureVisible`, `StickyNotesDisplayPrefs.shared`, `StickyNotesInk.faces`, `StickyNotesHotKeys`, `HotKeyStore.seedDefaultQuickCaptureIfNeeded`, `StickyNotesLibraryWindow.windowLevelProvider`.
- Produces:
  - **`AppDelegate.installEditMainMenu()`** (called in `applicationDidFinishLaunching`): installs a minimal `NSApp.mainMenu` containing an Edit submenu (`undo:`, `redo:`, `cut:`, `copy:`, `paste:`, `selectAll:`) — draws zero menu bar in `.accessory` mode while making `⌘V` (image + text paste), `⌘C`, `⌘X`, `⌘Z`, `⇧⌘Z`, `⌘A` work across all panels and windows.
  - `ToolRailController`: right-click menu on `StickyNotesTool` (via `if #available(macOS 15.0, *), let noteTool = tool as? StickyNotesTool`) adds「极速速记…」「全部便签与归档…」above「打开便签文件夹 / 设置… / 隐藏」。
  - `OverlayWindow.swift` Settings Tab 4 (`工具` → `StickyNotesTool`):
    - Card 1: Enable toggle, Default Color (8 colors), Font selector (`StickyNotesInk.faces`), Font Size stepper/control (`10–24 pt` with current pt label), Markdown toggle (font/size/Markdown mutate `StickyNotesDisplayPrefs.shared` directly **without** calling `notifyToolPreferencesChanged()` so open decks stay open!), plus action buttons「全部便签与归档…」「打开便签文件夹」「取消全部钉住」。
    - Card 2: Two `150 pt`-wide `ShortcutRecorderView` rows (matching `FileMenuTool` geometry: label `200`, recorder `x: 220 width: 150`, reset `x: 380 width: 84`) — Row 1:「显示便签（全局快捷键）」(`⌃⌥N`), Row 2:「极速速记（全局快捷键）」(`⇧⌘Space`, key `StickyNotesHotKeys.quickCaptureBindingID(for: toolID)`). Both recorders AND both Reset buttons check conflicts across `allBindingIDs = toolIDs ∪ quickCaptureBindingIDs`!
  - `AppDelegate`:
    - Sets `StickyNotesLibraryWindow.windowLevelProvider` to match `SettingsWindowController` (`.floating` or `popUpMenu + 1` under `fullScreenOverlay`).
    - `applyToolHotKeys()` seeds and registers `quickCaptureBindingID(for: tool.id)` for every active, non-hidden `StickyNotesTool`.
    - `HotKeyManager.onTrigger` checks for a literal `tool.id == id` match FIRST; only if none exists does it parse `StickyNotesHotKeys.toolID(fromQuickCaptureBindingID:)` and call `tool.toggleQuickCapture()` (gated on `toolsEnabled`, `!ToolMenuPresenter.isTracking`, `!isPresentingModalAlert`, `tool.isEnabled`, `!isHidden`, and `!environmentHidden`).
    - Menu bar「🧰 工具」submenu adds「极速速记…」and「全部便签与归档…」under `#available(macOS 15.0, *)`.
    - `toolRail.isUIActiveProvider` includes `isLibraryVisible || isQuickCaptureVisible`.
  - `build.sh`: adds `Sources/Tools/StickyNotesImages.swift` and `Sources/Tools/StickyNotesExtras.swift` to `SWIFT_SOURCES` (keeping `-target arm64-apple-macos11.0` and `-target x86_64-apple-macos11.0`).

- [ ] **Step 1: Update `Sources/Tools/ToolRailController.swift`**

Add right-click items「极速速记…」and「全部便签与归档…」for `StickyNotesTool`.

- [ ] **Step 2: Expand Sticky Notes Settings UI in `Sources/OverlayWindow.swift`**

Implement Card 1 (font, font size, Markdown toggle mutating `StickyNotesDisplayPrefs.shared` directly, plus Library button) and Card 2 (two `150 pt`-wide shortcut recorders with conflict-checked Reset across all tool + `#quickCapture` binding IDs).

- [ ] **Step 3: Wire Edit `mainMenu`, Quick Capture routing, `LibraryWindow` level & menu items in `Sources/AppDelegate.swift`**

Implement `installEditMainMenu()`, `StickyNotesLibraryWindow.windowLevelProvider`, `#quickCapture` registration & literal-first routing, menu bar items, and `isUIActiveProvider`.

- [ ] **Step 4: Update `build.sh` and compile Universal binary**

Add `StickyNotesImages.swift` and `StickyNotesExtras.swift` to `SWIFT_SOURCES`, then run:
- `bash scripts/check-tools.sh`
- `./build.sh`
Expected: Both `arm64-apple-macos11.0` and `x86_64-apple-macos11.0` slices compile cleanly with zero availability/linker errors, Universal `KuroCat.app` succeeds, and `check-tools.sh` passes with 0 failures.

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ToolRailController.swift Sources/OverlayWindow.swift Sources/AppDelegate.swift build.sh
git commit -m "feat(tools): add Edit mainMenu, Quick Capture routing, expanded Tools settings, and build.sh entries"
```

---

### Task 8: Third-Party Notices, Docs & Full Mandatory Verification

**Files:**
- Modify: `THIRD_PARTY_NOTICES.md`
- Modify: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`

**Interfaces:**
- Consumes: Completed implementation from Tasks 1–7.
- Produces: Updated MIT attribution, user docs, progress log, and verified clean build + tests.

- [ ] **Step 1: Update `THIRD_PARTY_NOTICES.md`, `docs/tools-module.md`, and `docs/PRODUCT_PROGRESS.md`**

- `THIRD_PARTY_NOTICES.md`: list newly added `StickyNotesImages.swift` and `StickyNotesExtras.swift` under `## Noty`.
- `docs/tools-module.md`: document Quick Capture (`⇧⌘Space`), inline images (`<storageDir>/images/`), Archive & All Notes window, 10-second Undo Toast, drag-to-reorder & right-click tab menu, font/size/Markdown settings, and full in-card shortcuts.
- `docs/PRODUCT_PROGRESS.md`: update the unreleased Tools section with Sticky Notes v2 parity additions.

- [ ] **Step 2: Run full mandatory `AGENTS.md` verification suite**

Run:
```bash
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
bash scripts/check-tools.sh
./build.sh
```
Expected: Every single command exits with code 0.

- [ ] **Step 3: Commit**

```bash
git add THIRD_PARTY_NOTICES.md docs/tools-module.md docs/PRODUCT_PROGRESS.md
git commit -m "docs: update Noty notices, tools-module, and PRODUCT_PROGRESS for Sticky Notes v2"
```

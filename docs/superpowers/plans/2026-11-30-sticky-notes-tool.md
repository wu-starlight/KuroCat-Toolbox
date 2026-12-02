# Sticky Notes Tool (Noty-Adapted) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a macOS 15+ Sticky Notes tool (`type: "stickyNotes"`) to KuroCat's Tools rail — zero on-screen presence at rest, summoned on demand beside the tool button or cursor (`⌃⌥N`), featuring Noty's shingled card deck, live syntax-hiding Markdown + clickable checklists, and session-only single-card pinning (`📌`).

**Architecture:** KuroCat's main binary stays `macOS 11.0+` Universal (`arm64` + `x86_64`) via `build.sh`, adding `-framework SwiftUI -framework Combine`, while all Sticky Notes runtime types are gated with `@available(macOS 15.0, *)`. Core editor styling, 8-color paper palette, `TaskTextView`, card UI, and resizable floating panel mechanics are adapted directly from MIT-licensed `aimen08/noty` (cloned at `/tmp/noty-ref` for reference during implementation), stripped of edge-docking, iCloud, SQLite/AES-GCM encryption, inline images, and Sparkle, and wired to a portable atomic `notes.json` store and KuroCat's `ToolRegistry` / `HotKeyManager` / `ToolOverlayCoordinator`.

**Tech Stack:** Swift 5, AppKit, SwiftUI (`@available(macOS 15.0, *)`), Combine, Carbon (`HotKeyManager`), CoreGraphics/QuartzCore; compiled directly with `swiftc` via `build.sh` (zero third-party packages).

**Spec:** [docs/superpowers/specs/2026-11-30-sticky-notes-tool-design.md](../specs/2026-11-30-sticky-notes-tool-design.md)

## Global Constraints

- KuroCat main app deployment target stays `arm64-apple-macos11.0` and `x86_64-apple-macos11.0` in `build.sh`; zero external dependencies or SPM packages.
- Sticky Notes tool is strictly gated with `@available(macOS 15.0, *)`; on macOS 11–14, `type == "stickyNotes"` configs are silently skipped (no load error, no rail button, no default seed).
- Zero on-screen presence at rest when no note is pinned; pinned notes are session-only and reset on app launch (lazy-loaded on first activation, zero startup disk IO).
- Rail button icon uses monochrome template style (`Resources/NotyIconTemplate.pdf`, `isTemplate = true`, key `"noty"`; plus `"note"` → SF Symbol `"note.text"`); card internal icons use macOS SF Symbols.
- All user-facing strings localized via `L(zh, en, ru)` (Simplified Chinese / English / Russian).
- Must not touch `shared/rig.json`, cat rendering red lines (`drawNativeScruffDragCat`, `drawDragLimb`, `drawMark`), or auto-update verification.
- Must not add Accessibility or network permissions; all disk writes atomic and off `renderTick()`.
- Must attribute `aimen08/noty` (Copyright © 2026 Aymen Hamza, MIT License) in `THIRD_PARTY_NOTICES.md` and top-of-file headers of adapted files.

## Review Focus

1. **Backward-compatible `ToolPreferences.Overrides` decoding:** Existing users have `KuroCat.ToolOverrides` JSON without the new `defaultColor` key; decoding must preserve existing `showHidden` and `sort` overrides instead of resetting them (pinned in Task 1).
2. **IME composition safety (`hasMarkedText() == true`):** Chinese/Japanese pinyin composition in `NSTextView` must defer `EditorEditAccumulator` consumption so styling never strips marked text or jumps the caret (pinned in Task 3).
3. **Corrupt `notes.json` recovery:** Truncated or invalid `notes.json` must back up the corrupt file as `notes.corrupt-<timestamp>.json` and start clean instead of crashing or silently overwriting data (pinned in Task 2).
4. **Window-level overlap on pin & cat overlay:** Clicking `📌` inside the `popUpMenuWindow`-level deck must close the deck and detach the `.floating` pinned panel in place (never spawning hidden underneath the deck), and `ToolOverlayCoordinator` must keep `OverlayWindow` below open menus/decks without race conditions across both tools (pinned in Tasks 1 & 5).
5. **macOS 11–14 graceful config handling & Universal build:** Compiling with `-target arm64-apple-macos11.0` and `-target x86_64-apple-macos11.0` must succeed with zero errors, and an unregistered `"stickyNotes"` type ignored on < macOS 15 must produce zero `ToolLoadIssue` entries (pinned in Tasks 1 & 6).

---

### Task 1: Tools Framework Extensions, Template Icon & `⌃⌥N` Default Hotkey

**Files:**
- Create: `Resources/NotyIconTemplate.pdf`
- Modify: `Sources/Tools/ToolModel.swift`
- Modify: `Sources/Tools/HotKeyManager.swift`
- Modify: `Sources/Tools/FileMenuTool.swift`
- Test: `tests/tools/main.swift`
- Modify: `scripts/check-tools.sh`

**Interfaces:**
- Consumes: Existing `ToolConfigLoader`, `ToolIconKey`, `KuroTool`, `ToolRegistry`, `ToolPreferences`, `HotKeyStore`, `KeyComboValidator`, `ToolMenuPresenter`.
- Produces:
  - `ToolIconKey.known` adds `"noty"` and `"note"`; `ToolIconKey.image(for:side:)` loads bundled `NotyIconTemplate.pdf` for `"noty"` (falling back to SF Symbol `"note.text"`) and SF Symbol `"note.text"` for `"note"`.
  - `ToolConfigLoader.notesDirectory() -> URL` (`~/Library/Application Support/KuroCat/notes`).
  - `ToolConfigLoader.ensureDefaultStickyNotesIfNeeded(toolsDirectory: URL, notesDirectory: URL, defaults: UserDefaults)` guarded by `KuroCat.DefaultStickyNotesSeeded`, writes `sticky-notes.json` (`id: "sticky-notes"`, `type: "stickyNotes"`, `icon: "noty"`, `order: 10`) once when no `type == "stickyNotes"` config exists.
  - `ToolRegistry.ignoreUnsupportedType(_ typeID: String)` so macOS < 15 skips `"stickyNotes"` without recording a `ToolLoadIssue`.
  - `KuroTool` default extension properties: `var settingsFolderURL: URL? { get }` (default `nil`), `var openFolderMenuTitle: String { get }`, `var isOverlayOpen: Bool { get }` (default `false`).
  - `ToolPreferences.defaultNoteColor(for id: String, fallback: String) -> String` and `setDefaultNoteColor(_ value: String, for id: String)` with backward-compatible `Overrides` decoding.
  - `ToolOverlayCoordinator` (shared singleton with `beginPresentation()` / `endPresentation()`, `isPresenting: Bool`, `didBegin` / `didClose` notifications) wired into `ToolMenuPresenter`.
  - `KeyComboValidator.defaultStickyNotesCombo` (`keyCode: 45`, `controlKey | optionKey`, display `"⌃⌥N"`) and `HotKeyStore.seedDefaultStickyNotesIfNeeded(firstStickyNotesID: String?)`.

- [ ] **Step 1: Write failing tests in `tests/tools/main.swift`**

Add tests asserting:
1. `ToolIconKey.known.contains("noty")` and `ToolIconKey.known.contains("note")`, and `ToolIconKey.sfSymbol(for: "note") == "note.text"`.
2. `ToolConfigLoader.ensureDefaultStickyNotesIfNeeded(...)` creates `sticky-notes.json` (`type == "stickyNotes"`, `icon == "noty"`, `order == 10`) even when `quick-access.json` already exists; deleting `sticky-notes.json` and calling it again with the same `UserDefaults` does NOT recreate it.
3. `ToolRegistry.ignoreUnsupportedType("stickyNotes")` causes a directory with `sticky-notes.json` and no registered `StickyNotesTool` to load with `issues.isEmpty`.
4. `ToolPreferences` decodes legacy `KuroCat.ToolOverrides` JSON (`{"showHidden":{"a":true},"sort":{"a":"name"}}` without `defaultColor`) without losing `showHidden`/`sort`, and persists `setDefaultNoteColor("sky", for: "sticky-notes")`.
5. `ToolOverlayCoordinator` reference-counts nested `beginPresentation()` / `endPresentation()` calls, posting `didBegin` only on `0 -> 1` and `didClose` only on `1 -> 0`.
6. `KeyComboValidator.defaultStickyNotesCombo.display == "⌃⌥N"` and `HotKeyStore.seedDefaultStickyNotesIfNeeded(firstStickyNotesID:)` assigns `⌃⌥N` without clobbering an existing binding or stealing an occupied `⌃⌥N`, and does not re-seed after manual clear.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify tests fail**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (compile error: missing symbols).

- [ ] **Step 3: Generate monochrome vector `Resources/NotyIconTemplate.pdf`**

Generate a crisp monochrome PDF vector icon (18×18 pt / matching `MenuBarIconTemplate.pdf` stroke weight and margins) depicting a rounded card outline on the left + 4 stacked pill tabs along the right edge (the silhouette of Noty's app icon in pure black with transparent background for `isTemplate = true`). Inspect the rendered PDF with `read_file` to verify visual clarity and alignment with `Resources/MenuBarIconTemplate.pdf`.

- [ ] **Step 4: Implement framework extensions in `ToolModel.swift`, `HotKeyManager.swift`, and `FileMenuTool.swift`**

1. In `Sources/Tools/ToolModel.swift`:
   - Add `notesDirectory()`, `ensureDefaultStickyNotesIfNeeded(toolsDirectory:notesDirectory:defaults:)` (seed key `"KuroCat.DefaultStickyNotesSeeded"`).
   - Extend `ToolIconKey` with `"noty"` (loads `NotyIconTemplate.pdf`, template=true, fallback `"note.text"`) and `"note"` → `"note.text"`.
   - Extend `KuroTool` with default implementations for `settingsFolderURL`, `openFolderMenuTitle`, `isOverlayOpen`.
   - Add `ignoredTypes: Set<String>` + `ignoreUnsupportedType(_:)` in `ToolRegistry.reload()`.
   - Add `defaultColor: [String: String]` with custom backward-compatible `init(from:)` in `ToolPreferences.Overrides`, plus `defaultNoteColor(for:fallback:)` and `setDefaultNoteColor(_:for:)`.
   - Add `ToolOverlayCoordinator` (`static let shared`, `beginPresentation()`, `endPresentation()`, `isPresenting`, `didBegin`, `didClose`).
2. In `Sources/Tools/FileMenuTool.swift`:
   - Update `ToolMenuPresenter.present` to call `ToolOverlayCoordinator.shared.beginPresentation()` / `endPresentation()` (keeping `ToolMenuPresenter.isTracking` for menu-specific checks).
   - Provide `FileMenuTool.openFolderMenuTitle` returning `L("打开配置文件夹", "Open Config Folder", "Открыть папку настроек")`.
3. In `Sources/Tools/HotKeyManager.swift`:
   - Add `KeyComboValidator.defaultStickyNotesCombo = KeyCombo(keyCode: 45, carbonModifiers: UInt32(controlKey | optionKey))`.
   - Add `stickyNotesSeededKey = "KuroCat.ToolHotkeysStickyNotesSeeded"` and `HotKeyStore.seedDefaultStickyNotesIfNeeded(firstStickyNotesID:)`.

- [ ] **Step 5: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 6: Commit**

```bash
git add Resources/NotyIconTemplate.pdf Sources/Tools/ToolModel.swift Sources/Tools/HotKeyManager.swift Sources/Tools/FileMenuTool.swift tests/tools/main.swift
git commit -m "feat(tools): add stickyNotes protocol hooks, Noty template icon, and Ctrl+Opt+N default"
```

---

### Task 2: Sticky Notes Core Model, 8-Color Palette, Config Parsing & Atomic `notes.json` Store

**Files:**
- Create: `Sources/Tools/StickyNotesCore.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `ToolConfig`, `ToolConfigError`, `ToolConfigLoader.notesDirectory()`, `L(zh, en, ru)`.
- Produces (pure/non-UI types available across macOS 11+ for tests, SwiftUI `Color` helpers gated `@available(macOS 15.0, *)` or standard SwiftUI):
  - `StickyNoteColor` (8 Noty colors: `lemon`, `peach`, `rose`, `lilac`, `sky`, `mint`, `sand`, `slate` with exact Noty sRGB hex `paper`, `dash`, `ink` + `NSColor` & SwiftUI `Color` accessors + `localizedName` + `index(forKey:)`).
  - `StickyNoteTextDirection` (`automatic`, `leftToRight`, `rightToLeft` with `paragraphStyle(for:)` adapted from Noty `Core.swift`).
  - `StickyTasks` (`open = "☐"`, `done = "☑"`, `openPrefix = "☐ "`, `donePrefix = "☑ "`, `isTask`, `marker(of:)`, `stripped`, `toggleMarkdownOrTaskPrefix`).
  - `StickyNote: Identifiable, Hashable, Codable` (`id`, `title`, `body`, `color: Int`, `order: Double`, `textDirection`, `pinnedX/Y/Width/Height: Double?`, `created: TimeInterval`, `modified: TimeInterval`, `derivedTitle(from:)`, `displayTitle`, `taskProgress`, `preview`).
  - `StickyNotesOptions: Equatable` (`storageDir: URL`, `defaultColorKey: String`, `defaultColorIndex: Int`, `maxVisibleTabs: Int` clamped `3...8`, `static func parse(_ config: ToolConfig) throws -> StickyNotesOptions`).
  - `StickyNoteDeckPagination.slice(notes: [StickyNote], selectedID: String?, maxVisibleTabs: Int) -> (active: StickyNote?, shingleTabs: [StickyNote], overflowCount: Int)`.
  - `@available(macOS 15.0, *) final class StickyNotesStore: ObservableObject`:
    - `static func shared(for storageDir: URL) -> StickyNotesStore`
    - Lazy `loadIfNeeded()` (never called at app launch); corrupt JSON triggers backup `notes.corrupt-<timestamp>.json` + `onToast` callback + clean empty state.
    - `@Published private(set) var notes: [StickyNote]`
    - `@Published var selectedNoteID: String?`
    - `@Published private(set) var pinnedIDs: Set<String>` (in-memory only, always empty on launch!)
    - `create(defaultColorIndex:) -> StickyNote`, `updateTitle(id:title:)`, `updateBody(id:body:)` (soft cap 64KB, 250ms debounced atomic save), `setColor(id:color:)`, `delete(id:)`, `cleanupUnusedBlankNote(id:)`, `setPinned(_:id:frame:)`, `updatePinnedFrame(id:frame:)`, `unpinAll()`, `flushAll()`.

- [ ] **Step 1: Add `StickyNotesCore.swift` + SwiftUI/Combine flags to `scripts/check-tools.sh` and write failing tests in `tests/tools/main.swift`**

Tests in `tests/tools/main.swift` assert:
1. `StickyNotesOptions.parse`: default values (`notes` dir, `"lemon"`, `maxVisibleTabs == 5`), unknown `defaultColor` falls back to `"lemon"`, `maxVisibleTabs` clamps `1 -> 3` and `20 -> 8`, relative `storageDir` throws `ToolConfigError.invalid`.
2. `StickyNoteColor.all.count == 8` with Noty hex values (`lemon` paper `0xFCE795`, `slate` ink `0x1A242E`), case-insensitive key lookup.
3. `StickyNote.derivedTitle(from:)` strips `# ` heading markers and `☐ `/`☑ ` task markers; empty body yields localized untitled fallback; `taskProgress` counts `done`/`total`.
4. `StickyNoteDeckPagination.slice`: with ≤ 5 notes returns `overflowCount == 0` and excludes `active` from `shingleTabs`; with 8 notes and `maxVisibleTabs == 5` always keeps `active` (even if 7th in list), returns 4 `shingleTabs` and `overflowCount == 3`.
5. `StickyNotesStore` (guarded `if #available(macOS 15.0, *)`):
   - Lazy load does not touch disk until `loadIfNeeded()`.
   - Create, update body/color, `flushAll()`, reload fresh store instance from same directory preserves notes and `selectedNoteID`, while `pinnedIDs` resets to empty (session-only pin!) even though `pinnedX`/`pinnedY` coordinates persist.
   - Corrupt `notes.json` creates a `notes.corrupt-*.json` backup file, calls `onToast`, and starts with empty `notes`.
   - `cleanupUnusedBlankNote` removes an empty note when other notes exist, and preserves it if non-empty.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `StickyNotesCore.swift`).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesCore.swift`**

Adapt `NoteColor`, `NoteTextDirection`, `Tasks`, `Note` (stripping `ImageStore` / `Crypto` / `Paths`), `StickyNotesInk` font resolver, and `StickyNotesStore` from `/tmp/noty-ref/Sources/Core.swift` and `/tmp/noty-ref/Sources/NoteStore.swift`. Add MIT attribution header (`Portions adapted from Noty (https://github.com/aimen08/noty), Copyright (c) 2026 Aymen Hamza, MIT License`). Implement atomic `notes.json` encoding/decoding (`version: 1`), 250ms debounced save, 200-note & 64KB soft caps, and corrupt-file backup.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesCore.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): add StickyNotesCore model, Noty palette, and atomic notes.json store"
```

---

### Task 3: Live Markdown & Completed-Task Style Engine (`StickyNotesMarkdown.swift`)

**Files:**
- Create: `Sources/Tools/StickyNotesMarkdown.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyNoteTextDirection`, `StickyTasks` from Task 2.
- Produces:
  - `NSAttributedString.Key.notyHidden`
  - `EditorEditAccumulator` (`hasPendingEdits`, `record(_ range: NSRange)`, `consume(in text: NSString, hasMarkedText: Bool) -> [NSRange]`, `clear()`)
  - `EditorStyleEngine`:
    - `static func openableURL(_ raw: String) -> URL?` (`http`, `https`, `mailto` only)
    - `static func lineRange(containing location: Int, in text: NSString) -> NSRange`
    - `static func affectedLineRanges(for edits: [NSRange], in text: NSString) -> [NSRange]`
    - `static func normalizedStyleRanges(_ ranges: [NSRange], length: Int) -> [NSRange]`
    - `static func apply(to textView: NSTextView, ranges: [NSRange], revealing activeLine: NSRange?, ink: NSColor, size: CGFloat, markdownEnabled: Bool, textDirection: StickyNoteTextDirection, bodyFont: @escaping (CGFloat) -> NSFont, isCompletedTask: @escaping (String) -> Bool) -> [NSRange]`

- [ ] **Step 1: Add `StickyNotesMarkdown.swift` to `scripts/check-tools.sh` and write failing tests in `tests/tools/main.swift`**

Port core assertions from `/tmp/noty-ref/Tests/EditorStyleEngineTests.swift` and `TaskMarkerTests.swift`:
1. `EditorEditAccumulator` returns `[]` and preserves `hasPendingEdits == true` when `hasMarkedText == true` (IME composition safety); returns expanded line ranges once `hasMarkedText == false`.
2. `EditorStyleEngine.apply` on an offscreen `NSTextView`:
   - On inactive line `# Title`, sets `.notyHidden` on `# ` and larger bold font on `Title`; when `activeLine` is that line, does NOT set `.notyHidden` (syntax revealed while editing).
   - Inline `**bold**`, `*italic*`, `~~struck~~`, `` `code` `` apply expected traits/background/strikethrough.
   - Completed task line `☑ Done` gets dimmed foreground + `.strikethroughStyle`; open task `☐ Todo` does not.
   - `openableURL` accepts `https://kurocat.cc` and `mailto:hi@example.com`, rejects `javascript:alert(1)` and `file:///etc/passwd`.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `StickyNotesMarkdown.swift`).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesMarkdown.swift`**

Port `/tmp/noty-ref/Sources/EditorStyleEngine.swift` with MIT header, binding `StickyNoteTextDirection` and `StickyTasks` from `StickyNotesCore.swift`, keeping pure AppKit (no macOS 15-only APIs needed so tests run everywhere).

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify PASS**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesMarkdown.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): port Noty EditorStyleEngine for live Markdown and IME-safe styling"
```

---

### Task 4: Noty Paper Editor & Card View (`StickyNotesEditor.swift`)

**Files:**
- Create: `Sources/Tools/StickyNotesEditor.swift`
- Modify: `scripts/check-tools.sh` (or compile-check against `macos11.0` target)
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `StickyNote`, `StickyNoteColor`, `StickyNotesStore`, `StickyTasks`, `StickyNotesInk`, `EditorEditAccumulator`, `EditorStyleEngine`, `.notyHidden`.
- Produces (all `@available(macOS 15.0, *)`):
  - `StickyEditorBridge: ObservableObject` (`textView: NSTextView?`, `matchCount: Int`, `recount(_:)`, `findNext(_:forward:)`, `toggleTaskLine()`, `focusText()`).
  - `HidingLayoutManager: NSLayoutManager` (collapses `.notyHidden` glyphs to `.null`).
  - `TaskTextView: NSTextView` (clickable `☐`/`☑` checkboxes, typing `- [ ] ` / `- [x] ` auto-converts to `☐ ` / `☑ `, Return continues task/bullet list or clears empty marker, Tab/Shift-Tab indents, `⌘B`/`⌘I`/`⌘E`/`⌘L` shortcuts).
  - `StickyNoteTextView: NSViewRepresentable` (wraps `TaskTextView` + `HidingLayoutManager` + `EditorStyleEngine` coordinator with IME `hasMarkedText()` safety).
  - `StickyNoteCardView: View` (Noty pastel paper card: left `26 pt` vertical spine with dashed perforation line, header with editable/derived title + saved indicator + `📌` pin button + checklist toggle + `⌘F` find toggle, optional find bar, `StickyNoteTextView`, bottom bar with 8 color dots + `+` new + `🗑` delete + close).

- [ ] **Step 1: Add pure list-continuation & `- [ ] ` conversion helper tests to `tests/tools/main.swift`**

Write failing unit tests for `StickyTaskInputLogic` (pure functions used by `TaskTextView`):
1. Typing space after `- [ ]` converts line prefix to `"☐ "`; after `- [x]` or `- [X]` converts to `"☑ "`.
2. Clicking checkbox toggles `"☐ Buy milk"` ↔ `"☑ Buy milk"`.
3. Pressing Return on `"☐ Buy milk"` yields continuation `"\n☐ "`; pressing Return on empty `"☐ "` clears the line prefix.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (`StickyTaskInputLogic` not defined).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesEditor.swift`**

Port `/tmp/noty-ref/Sources/NoteEditor.swift` (with MIT header), removing all `NoteImages` / `ImageStore` / `imageOverlays` / drag-detach code, localizing all strings via `L(zh, en, ru)`, wiring `StickyTaskInputLogic` into `TaskTextView`, and accepting closures `onPinToggle`, `onNewNote`, `onDeleteNote`, `onClose` on `StickyNoteCardView`. Mark SwiftUI views & `StickyEditorBridge` `@available(macOS 15.0, *)`.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` and verify macOS 11.0 target compilation**

Add `Sources/Tools/StickyNotesEditor.swift` to `scripts/check-tools.sh` and run:
- `bash scripts/check-tools.sh` → Expected: PASS.
- `swiftc -swift-version 5 -typecheck -target arm64-apple-macos11.0 -framework AppKit -framework SwiftUI -framework Combine -framework Carbon Sources/Tools/ToolModel.swift Sources/Tools/HotKeyManager.swift Sources/Tools/StickyNotesCore.swift Sources/Tools/StickyNotesMarkdown.swift Sources/Tools/StickyNotesEditor.swift` (with minimal `L()` stub if needed, or verified full-app in Task 6).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesEditor.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): add Noty-adapted paper Markdown editor and card view"
```

---

### Task 5: Approach A Shingled Deck Panel, Peel-Off Pinned Cards & `StickyNotesTool`

**Files:**
- Create: `Sources/Tools/StickyNotesUI.swift`
- Create: `Sources/Tools/StickyNotesTool.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `KuroTool`, `KuroToolType`, `ToolAnchor`, `ToolOverlayCoordinator`, `ToolPreferences`, `StickyNotesCore`, `StickyNotesEditor`.
- Produces:
  - `StickyNotesDeckLayout` (pure geometry, available on macOS 11+ for tests):
    - `static let cardWidth: CGFloat = 360`
    - `static let cardHeight: CGFloat = 300`
    - `static let shingleHeight: CGFloat = 28`
    - `static func panelSize(shingleCount: Int, hasOverflow: Bool) -> CGSize`
    - `static func frame(size: CGSize, anchorRect: CGRect?, cursorPoint: CGPoint?, visibleFrame: CGRect) -> CGRect` (clamped inside `visibleFrame.insetBy(dx: 8, dy: 8)`, prefers screen-inner side beside anchor button).
    - `static func pinnedOrigin(preferred: CGPoint?, size: CGSize, fallbackDeckFrame: CGRect, existingFrames: [CGRect], visibleFrame: CGRect) -> CGPoint` (in-place detach or remembered position, cascades by `24 pt` to avoid exact overlap, clamped in `visibleFrame`).
  - `@available(macOS 15.0, *) StickyNotesDeckView`, `StickyNotePreviewCard`, `StickyNotesDeckPanel` (`level = .popUpMenu`, `.nonactivatingPanel`, `canBecomeKey = true`, `.fullScreenAuxiliary`), `PinnedNotePanel` (`level = .floating`, `.borderless, .nonactivatingPanel, .resizable`, `minSize = 280x220`, `WindowDragGesture()` header).
  - `@available(macOS 15.0, *) final class StickyNotesTool: KuroTool, KuroToolType`:
    - `static let typeID = "stickyNotes"`
    - `var onToast: ((String) -> Void)?`
    - `func activate(from anchor: ToolAnchor)` (toggle open/close; lazy-loads store; records `previousApp`; lowers cat via `ToolOverlayCoordinator`; installs outside-click & `Esc` monitors; cleans up unused blank card & restores focus on close).
    - `func setEnvironmentHidden(_ hidden: Bool)` (dismisses deck + hides pinned cards during OBS / fullscreen auto-hide / screen sleep / tools disabled; restores session-pinned cards when `hidden == false`).
    - `func unpinAll()` / `var pinnedCount: Int`
    - `func flushAndCloseAll()` (called on hide tool / app terminate).

- [ ] **Step 1: Write failing geometry & placement tests in `tests/tools/main.swift`**

Tests assert:
1. `StickyNotesDeckLayout.panelSize(shingleCount: 2, hasOverflow: false)` equals `360 × (300 + 56)`; with `hasOverflow: true` adds one extra `28 pt` strip.
2. `StickyNotesDeckLayout.frame` beside a right-edge button flips to the left side and stays completely inside `visibleFrame.insetBy(dx: 8, dy: 8)`.
3. `StickyNotesDeckLayout.frame` from cursor near bottom-right corner clamps cleanly inside `visibleFrame`.
4. `StickyNotesDeckLayout.pinnedOrigin` reuses `preferred` when inside `visibleFrame`, falls back to `fallbackDeckFrame` when `preferred` is off-screen (disconnected monitor), and cascades by `(24, -24)` when an existing pinned panel already occupies the exact same origin.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (`StickyNotesDeckLayout` not defined).

- [ ] **Step 3: Implement `Sources/Tools/StickyNotesUI.swift` and `Sources/Tools/StickyNotesTool.swift`**

- In `StickyNotesUI.swift` (MIT header noting adaptation of `DeckViews.swift` & `FloatingNote.swift`):
  - Implement `StickyNotesDeckLayout` (unannotated so tests run on all macOS).
  - Implement `@available(macOS 15.0, *)`:
    - Top shingled tab stack (`StickyShingleStrip`) showing up to `maxVisibleTabs - 1` non-active colored title strips (hover shows `StickyNotePreviewCard` adapted from Noty `NotePreviewCard`; pinned badge dot if pinned; click switches active note) + optional `+N` strip toggling compact scrollable picker popover (up to 8 visible rows).
    - Active `StickyNoteCardView` directly below the shingle stack.
    - `StickyNotesDeckPanel` (`NSPanel` subclass with `canBecomeKey = true`, `.popUpMenu` level, `.fullScreenAuxiliary`).
    - `PinnedNotePanel` + `PinnedNoteView` (adapted from Noty `FloatingNote.swift` with `WindowDragGesture()`, `.resizable`, color dots, `📌` unpin, `×` close, `NSWindowDelegate` saving dragged/resized frame back to `StickyNotesStore`).
    - `PinnedNoteManager` managing up to 8 session-pinned `PinnedNotePanel`s, cached per normalized `storageDir` (matching `StickyNotesStore.shared(for:)`) so `ToolRegistry.reload()` neither orphans panels nor drops active pinned cards for the same storage folder.
- In `StickyNotesTool.swift`:
  - Implement `StickyNotesTool` conforming to `KuroTool` & `KuroToolType`.
  - When `📌` is clicked on an unpinned note inside the deck: **close the deck first** (ending `ToolOverlayCoordinator` presentation without restoring `previousApp`), then open `PinnedNotePanel` in place with `makeKeyAndOrderFront(nil)` so it peels off cleanly and never hides behind the deck!
  - When `📌` is clicked on an already-pinned note inside the deck: unpin and close that floating panel.
  - Handle outside-click dismissal (ignoring clicks inside the deck panel or any active `PinnedNotePanel`), `Esc` (yielding to IME `hasMarkedText()` and open find bar first), and `NSApplication.didResignActiveNotification`.

- [ ] **Step 4: Add `StickyNotesUI.swift` & `StickyNotesTool.swift` to `scripts/check-tools.sh` and run tests**

Run: `bash scripts/check-tools.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/StickyNotesUI.swift Sources/Tools/StickyNotesTool.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(tools): implement Approach A shingled deck, peel-off pinned cards, and StickyNotesTool"
```

---

### Task 6: Rail Right-Click Generalization, Settings "Tools" Tab, `AppDelegate` Integration & `build.sh`

**Files:**
- Modify: `Sources/Tools/ToolRailController.swift`
- Modify: `Sources/OverlayWindow.swift`
- Modify: `Sources/AppDelegate.swift`
- Modify: `build.sh`

**Interfaces:**
- Consumes: `StickyNotesTool`, `ToolOverlayCoordinator`, `ToolPreferences.defaultNoteColor`, `HotKeyStore.seedDefaultStickyNotesIfNeeded`, `KuroTool.settingsFolderURL` / `openFolderMenuTitle`.
- Produces:
  - `ToolRailController.onOpenSettings: ((String?) -> Void)?` (passes clicked `tool.id`).
  - `SettingsWindowController.show(tab:selectedToolID:)` selecting the requested tool on tab 3 (`工具` / `Tools` / `Инструменты`).
  - Complete macOS 15+ runtime wiring in `AppDelegate` and Universal `macOS 11.0+` build in `build.sh`.

- [ ] **Step 1: Generalize `Sources/Tools/ToolRailController.swift`**

- Update `ToolRailController.update` to use `ToolOverlayCoordinator.shared.isPresenting` alongside `ToolMenuPresenter.isTracking`.
- Update `showContextMenu(for:)`: use `tool.openFolderMenuTitle` and `tool.settingsFolderURL` (omitting the open-folder item if `nil`), and pass `tool.id` to `onOpenSettings?(tool.id)`.
- When hiding a tool via `contextHideTool`, if `tool` is `StickyNotesTool` (macOS 15+), call `flushAndCloseAll()` so hiding the tool also cleans up open deck / pinned cards.

- [ ] **Step 2: Generalize Settings Tab 4 in `Sources/OverlayWindow.swift`**

- Rename tab 4 title from `"SuperMenu"` to `tr("工具", "Tools", "Инструменты")`.
- Support optional `selectedToolID` parameter in `show(tab:selectedToolID:)`.
- Populate the tool picker with all `ToolRegistry.shared.tools` (both `FileMenuTool` and macOS 15+ `StickyNotesTool`).
- Keep existing `FileMenuTool` settings UI unchanged when a `FileMenuTool` is selected.
- When a `StickyNotesTool` is selected (guarded `if #available(macOS 15.0, *), let noteTool = selected as? StickyNotesTool`):
  - Card 1: Enable toggle (`ToolPreferences.shared.isHidden`), Default Color picker (8 localized Noty colors), "Open Notes Folder" button, "Unpin All Notes" button (enabled when `noteTool.pinnedCount > 0`).
  - Card 2: "Show Sticky Notes (Global Shortcut)" `ShortcutRecorderView` + Reset button (restores `KeyComboValidator.defaultStickyNotesCombo`, `⌃⌥N`) + conflict status label.

- [ ] **Step 3: Wire `StickyNotesTool` into `Sources/AppDelegate.swift`**

- In `setupTools()`:
  - If `#available(macOS 15.0, *)`: call `ToolConfigLoader.ensureDefaultStickyNotesIfNeeded()` and `ToolRegistry.shared.register(StickyNotesTool.self)`. Else: `ToolRegistry.shared.ignoreUnsupportedType("stickyNotes")`.
  - Observe `ToolOverlayCoordinator.didBegin` / `didClose` (instead of `ToolMenuPresenter` directly) to lower/restore `overlayWindow.level`.
  - Update `toolRail.onOpenSettings` to forward `toolID` into `showSettingsWindow(tab: 3, selectedToolID: toolID)`.
- In `installToolToastHandlers()`: attach `onToast` to both `FileMenuTool` and `StickyNotesTool`.
- In `applyToolHotKeys()`: call `HotKeyStore.shared.seedDefaultStickyNotesIfNeeded(firstStickyNotesID:)`.
- In `activateTool(id:anchor:)`: allow triggering `StickyNotesTool` when its own deck is open (so `⌃⌥N` toggles it closed!) while still blocking when `ToolMenuPresenter.isTracking` or modal alerts are active.
- Add `syncStickyNotesVisibility()` called whenever `CatSettings.shared.obsCaptureMode`, `hiddenByFullscreen`, `screensAsleep`, or `CatSettings.shared.toolsEnabled` changes.
- In menu bar「🧰 工具」submenu: add「打开便签文件夹 / Open Notes Folder / Открыть папку заметок」when `#available(macOS 15.0, *)`.
- In `applicationWillTerminate`: flush & close all `StickyNotesTool` instances.

- [ ] **Step 4: Update `build.sh`**

- Add `-framework SwiftUI` and `-framework Combine` to `COMMON_FLAGS`.
- Add the 5 new Swift files to `SWIFT_SOURCES`:
  - `Sources/Tools/StickyNotesCore.swift`
  - `Sources/Tools/StickyNotesMarkdown.swift`
  - `Sources/Tools/StickyNotesEditor.swift`
  - `Sources/Tools/StickyNotesUI.swift`
  - `Sources/Tools/StickyNotesTool.swift`
- Copy `Resources/NotyIconTemplate.pdf` into `$RES_DIR/NotyIconTemplate.pdf` alongside `MenuBarIconTemplate.pdf`.
- Keep `-target arm64-apple-macos11.0` and `-target x86_64-apple-macos11.0` untouched!

- [ ] **Step 5: Build Universal binary & run tool tests**

Run:
- `bash scripts/check-tools.sh`
- `./build.sh`
Expected: Both `arm64` and `x86_64` macOS 11.0+ slices compile cleanly, `lipo` produces Universal `KuroCat.app`, and `check-tools.sh` passes with 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ToolRailController.swift Sources/OverlayWindow.swift Sources/AppDelegate.swift build.sh
git commit -m "feat(tools): wire StickyNotesTool into rail, Tools settings tab, AppDelegate, and build.sh"
```

---

### Task 7: Third-Party Notices, User/Progress Docs & Full Red-Line Verification

**Files:**
- Modify: `THIRD_PARTY_NOTICES.md`
- Modify: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`

**Interfaces:**
- Consumes: Completed implementation from Tasks 1–6.
- Produces: Complete MIT attribution for `aimen08/noty`, updated Tools user documentation, and updated `docs/PRODUCT_PROGRESS.md` backlog/changelog.

- [ ] **Step 1: Update `THIRD_PARTY_NOTICES.md`**

Add a `## Noty` section crediting `https://github.com/aimen08/noty` (Copyright © 2026 Aymen Hamza, full MIT license text) and listing the adapted files (`StickyNotesCore.swift`, `StickyNotesMarkdown.swift`, `StickyNotesEditor.swift`, `StickyNotesUI.swift`, `Resources/NotyIconTemplate.pdf`).

- [ ] **Step 2: Update `docs/tools-module.md` and `docs/PRODUCT_PROGRESS.md`**

- In `docs/tools-module.md`: document `stickyNotes` tool type, `noty` / `note` icon keys, `storageDir` / `defaultColor` / `maxVisibleTabs`, default `sticky-notes.json` & `⌃⌥N`, Approach A deck & session-only pinning behavior, macOS 15+ requirement, and generalized Settings「工具」tab.
- In `docs/PRODUCT_PROGRESS.md`: update the unreleased Tools section with Sticky Notes (adapted from Noty, MIT, macOS 15+) and note Windows/Linux porting in the Tools backlog entry.

- [ ] **Step 3: Run all mandatory `AGENTS.md` verification checks**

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
Expected: Every single check passes with exit code 0.

- [ ] **Step 4: Commit**

```bash
git add THIRD_PARTY_NOTICES.md docs/tools-module.md docs/PRODUCT_PROGRESS.md
git commit -m "docs: add Noty MIT notice and update tools-module & PRODUCT_PROGRESS"
```

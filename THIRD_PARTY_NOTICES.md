# Third-Party Notices

KuroCat includes code adapted from the following MIT-licensed projects.

## SuperMenu

- Project: https://github.com/wu-starlight/SuperMenu
- Used in:
  - `Sources/Tools/FileMenuTool.swift` (menu building, alias resolution, modifier-click handling, terminal launch)
  - `Sources/Tools/HotKeyManager.swift` (Carbon `RegisterEventHotKey` wrapper, key display table)
  - `Sources/Tools/ShortcutRecorderView.swift` (shortcut recorder interaction)
- Adapted, not copied verbatim: strings are localized through KuroCat's `L(zh, en, ru)`, settings are stored in KuroCat's UserDefaults keys, and hotkey handling supports multiple tool instances.

```
MIT License

Copyright (c) 2026 wu-starlight

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Maccy

- Project: https://github.com/p0deje/Maccy
- Used in:
  - `Sources/Tools/ClipboardCore.swift` (history item model, content records, title/OCR, search modes, sorting, pasteboard color parsing)
  - `Sources/Tools/ClipboardMonitor.swift` (pasteboard polling, privacy type filtering, multi-item merge, write-back, clear-formatting, `⌘V` auto-paste)
  - `Sources/Tools/ClipboardState.swift` (action matrix, key chords, slideout controller, popup navigation, application icon cache)
  - `Sources/Tools/ClipboardUI.swift` (frosted floating panel layout, search header, history/pin list, row rendering, slideout preview, footer)
  - `Resources/MaccyIconTemplate.pdf` (template rail icon derived from Maccy's clipboard mark)
- Adapted, not copied verbatim: KuroCat replaces SwiftData with atomic `history.json` + SHA-256 `blobs/`, `@Observable` with `ObservableObject`/`@Published`, Fuse with a zero-dependency weighted subsequence matcher, SwiftHEXColors with a native parser, and the SPM packages (`Defaults`, `Sauce`, `KeyboardShortcuts`, `Settings`, `Sparkle`, `Logging`) with KuroCat's own preferences and Carbon hotkey store. Paste Stack, App Intents, inline item editing, menu-bar status item, App Store review and `NSGlassEffectView` are removed. Strings are localized through `L(zh, en, ru)`.

```
MIT License

Copyright (c) 2025 Alex Rodionov

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Noty

- Project: https://github.com/aimen08/noty
- Used in:
  - `Sources/Tools/StickyNotesCore.swift` (paper palette, note model, tasks, deck pagination, store shape)
  - `Sources/Tools/StickyNotesMarkdown.swift` (live Markdown style engine and IME-safe edit accumulator)
  - `Sources/Tools/StickyNotesEditor.swift` (paper card editor, hidden-syntax layout manager, task text view)
  - `Sources/Tools/StickyNotesUI.swift` (shingled deck, preview card, resizable floating note panel)
  - `Sources/Tools/StickyNotesImages.swift` (image tokens, per-store image files, line-fragment inflation, resize handles and image context menu)
  - `Sources/Tools/StickyNotesExtras.swift` (undo toast, quick capture, all-notes/archive library window)
  - `Resources/NotyIconTemplate.pdf` (template rail icon derived from Noty's card mark)
- Adapted, not copied verbatim: KuroCat removes Noty's edge-docking pill, SQLite/AES-GCM storage, iCloud sync, image cropping toolbar, Sparkle updater and Dock activation; notes are stored in KuroCat's atomic `notes.json`, images in `<storageDir>/images/`, strings are localized through `L(zh, en, ru)`, and the deck is summoned on demand from KuroCat's Tools rail.

```
MIT License

Copyright (c) 2026 Aymen Hamza

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

# KuroCat-Toolbox

**A macOS Productivity Toolbox Living Beside Your KuroCat Desktop Pet**

<p>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest"><img src="https://img.shields.io/github/v/release/wu-starlight/KuroCat-Toolbox?style=flat-square&color=1f6feb&label=Release" alt="Latest Release"/></a>
  <img src="https://img.shields.io/badge/Platform-macOS-555555?style=flat-square" alt="Platform: macOS"/>
  <a href="https://github.com/chanke17/KuroCat/releases/tag/v1.7.3"><img src="https://img.shields.io/badge/Upstream-KuroCat%20v1.7.3-2ea44f?style=flat-square" alt="Upstream KuroCat v1.7.3"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/wu-starlight/KuroCat-Toolbox?style=flat-square&color=8957e5" alt="MIT License"/></a>
</p>

<p>
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a> ·
  <a href="docs/user-guide.md">User Guide</a> ·
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest">Download Latest</a>
</p>

</div>

---

## Upstream Base & Platform Scope

- **Upstream Version**: Built directly on **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)** **`v1.7.3`** (MIT License).
- **100% Reused Pet Core**: All desktop pet features—keyboard/mouse input tracking, 2.5D rendering, skins, music headphones, gamepad mode, multi-language UI, and update verification—are reused directly from upstream without modification to core pet behavior. For full desktop pet documentation, please visit the [upstream repository](https://github.com/chanke17/KuroCat).
- **macOS Only**: All toolbox additions introduced in this project currently target **macOS only** (base app runs on macOS 11+ Universal; individual tools have system/architecture requirements noted below).

---

## macOS Productivity Toolbox

### How to Summon

- **Hover Rail**: Move your cursor over the cat (~200 ms) to reveal a compact utility rail beside the pet (hold `⌥ Option` while hovering if Full Click-Through is active).
- **Global Shortcuts**: Bind system-wide shortcuts in **Settings → Tools** so every tool works even when the cat is hidden or in click-through mode.
- **Drag & Drop to Cat** *(Apple Silicon)*: Drag supported image files or folders directly onto the cat—it perks up with wide expectant eyes and opens them in the Image Processor once ready.

<p align="center">
  <img src="assets/tools/tool-rail.gif" width="365" alt="Hover over the cat to open the utility rail"/>
</p>

### Built-in Tools

- **Quick File Menu** (`⌃⇧Z`)
  - Instant cascading menus for your favorite folders, apps, and Finder aliases/symlinks.
  - `⌘ + Click` copies the full path; `⌥ + Click` opens the folder (or parent folder) in Terminal / iTerm.
  - Supports multiple independent folder menus.
- **Sticky Notes** (`⌃⇧X` / Quick Capture `⇧⌘Space`)
  - Compact accordion strip list with side hover preview and smooth in-place card expansion.
  - Live Markdown syntax hiding, clickable `☐` / `☑` checklists, 8 paper tints, inline images, and tear-off floating pinned cards (resizable from any edge or corner).
  - Includes a 10-second undo-delete bar, archive & full-text search window, and non-activating Quick Capture (`⇧⌘Space` with `⌘1` new / `⌘2–9` append).
- **Clipboard History** (`⌃⇧V`)
  - Local-only history for plain text, RTF/HTML, images, and Finder files.
  - Privacy filtering (concealed/transient pasteboard types, ignored apps, custom regexps), instant mixed/fuzzy/exact/regex search, pinning, side preview, keyboard-first shortcuts, and optional auto-paste.
- **Screenshot & Pin** (`⌃⇧A`)
  - Native `ScreenCaptureKit` multi-display Retina capture with window snapping and 8-handle selection resizing.
  - 8× pixel magnifier with HEX/RGB color picker (`Shift` to toggle, `C` to copy), 9 re-editable vector annotations (shapes, arrows, freehand, highlighter, mosaic/blur, text, eraser), and up to 32 floating pinned image windows (scroll to zoom 20%–500%, `⌥ + scroll` for opacity 20%–100%).
- **Offline Image Processor** *(Apple Silicon `arm64`, `⌃⇧C`)*
  - Native split-view before/after compression comparison and one-click batch export powered by an embedded Rust engine.
  - Dual **Compress / Convert** modes supporting JPEG, PNG (lossless & PNG-8 palette quantization), WebP (lossy & lossless with alpha), HEIC, AVIF, TIFF, BMP, and GIF, plus pixel/percentage/max-edge resizing and 90° rotation.
  - Automatically normalizes EXIF orientation, strips EXIF/GPS metadata on export, and never silently overwrites original files.

<details>
<summary><b>Preview All Tools (Click to expand)</b></summary>
<br/>

| Quick File Menu | Sticky Notes |
| :---: | :---: |
| <img src="assets/tools/file-menu.gif" width="420" alt="Quick File Menu"/> | <img src="assets/tools/sticky-notes.png" width="420" alt="Sticky Notes"/> |

| Clipboard History | Screenshot & Pin |
| :---: | :---: |
| <img src="assets/tools/clipboard.png" width="420" alt="Clipboard History"/> | <img src="assets/tools/screenshot.png" width="420" alt="Screenshot and Pin"/> |

| Offline Image Processor | Drag Images onto Cat |
| :---: | :---: |
| <img src="assets/tools/image-processor.png" width="420" alt="Offline Image Processor"/> | <img src="assets/tools/cat-image-drop.gif" width="420" alt="Drag images onto the cat"/> |

</details>

### User Guide & Privacy

- **Illustrated User Guide**: Step-by-step usage, shortcuts, and tips for every tool are available in [docs/user-guide.md](docs/user-guide.md).
- **100% Local & Private**: All clipboard history, sticky notes, screenshots, file listings, and image processing remain strictly on your Mac. Aside from optional GitHub Release update checks, zero network requests are made.

---

## macOS Installation & Permissions

1. Download `KuroCat-Toolbox-macOS-universal.zip` from **[GitHub Releases](https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest)**, unzip, and drag `KuroCat-Toolbox.app` into **Applications** (menu bar app, no Dock icon).
2. **Coexistence & Data Compatibility**: Uses an independent Bundle ID (`com.wu-starlight.kurocat-toolbox`) so it can run alongside upstream `KuroCat` while sharing `~/Library/Application Support/KuroCat`.

> **First launch is blocked by Gatekeeper (the current release is ad-hoc signed and not notarized)**
>
> macOS will say it cannot verify `KuroCat-Toolbox.app`. This is **not** a malware detection — it is the default policy for apps that have not been notarized. Allow it once, either way:
>
> - **System Settings**: open `System Settings → Privacy & Security`, scroll to the bottom, click **Open Anyway**, authenticate, then double-click the app again and choose **Open**.
> - **Terminal**: `xattr -dr com.apple.quarantine /Applications/KuroCat-Toolbox.app`

### Permissions (Requested Only When Needed)

- **Input Monitoring**: Required by the desktop pet for global keyboard and mouse reactions.
- **Screen Recording**: Requested on demand only when you trigger the Screenshot tool.
- **Files & Folders**: Prompted by macOS if you add protected directories (Desktop, Documents, Downloads, etc.) to Quick File Menu.
- **Accessibility**: Not requested by default; only prompted if you explicitly enable **Auto-Paste** in **Settings → Tools → Clipboard**.

<details>
<summary>Build from source on macOS</summary>

```bash
chmod +x build.sh
./build.sh
open KuroCat-Toolbox.app
```

</details>

---

## Acknowledgments & License

- **Upstream Project**: Sincere thanks to **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)** (**`v1.7.3`**, MIT License). All desktop pet capabilities in this project are reused from upstream.
- **License**: Released under the [MIT License](LICENSE).

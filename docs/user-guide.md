# KuroCat-Toolbox User Guide (macOS)

**English** | [简体中文](user-guide.zh-CN.md) · [Back to README](../README.md)

---

## 1. Summoning the Toolbox

All KuroCat-Toolbox utilities stay out of your way until you need them:

1. **Hover over the Cat**: Rest your pointer on the desktop cat for ~200 ms to reveal the compact utility rail beside it (hold `⌥ Option` while hovering if Full Click-Through is active).
2. **Global Shortcuts**: Trigger any tool from anywhere using its system-wide shortcut, even when the cat is hidden or click-through is enabled. Customize all shortcuts in **Menu Bar → Settings → Tools**.
3. **Right-Click a Tool Button**: Open the tool's folder in Finder, jump straight to its settings tab, or hide the button (you can re-enable it anytime in Settings).
4. **Menu Bar (`🧰 Tools`)**: Access quick actions (Quick Capture, Image Processor), reload tool configurations, or open Settings directly from the menu bar icon.

<p>
  <img src="../assets/tools/tool-rail.gif" width="365" alt="Hover Tool Rail"/>
</p>

---

## 2. Built-in Tools

### 1. Quick File Menu (Default Shortcut: `⌃⇧Z`)

Keep your favorite project directories, apps, and Finder aliases one click away from your desktop pet.

<p>
  <img src="../assets/tools/file-menu.gif" width="680" alt="Quick File Menu"/>
</p>

#### Everyday Actions
- **Click a file, `.app`, or `.webloc`**: Opens it with its default application.
- **Hover over a folder**: Lazily expands cascading submenus (resolves Finder aliases and symlinks).
- **`⌘ + Click`**: Copies the full path of the file or folder.
- **`⌥ + Click`**: Opens the folder (or the file's parent folder) in Terminal / iTerm / your configured terminal app.

#### Tips
- On first launch with no configured tools, KuroCat-Toolbox creates `~/Library/Application Support/KuroCat/QuickAccess`. Hold `⌘ + ⌥` in Finder to drag folders or apps into `QuickAccess` as aliases and build a curated launcher menu.

---

### 2. Sticky Notes (Default Shortcut: `⌃⇧X` · Quick Capture: `⇧⌘Space`)

Zero-clutter floating notes that open as a slim strip list, expand smoothly in place, and tear off into resizable desktop pins whenever you need to keep something visible.

<p>
  <img src="../assets/tools/sticky-notes.png" width="720" alt="Sticky Notes"/>
</p>

#### Everyday Actions
- **Accordion List & Hover Preview**: Click the rail button or press `⌃⇧X` to open the narrow title list. Hovering an item previews its contents beside the list; clicking expands the card smoothly in place.
- **Tear-Off Desktop Pins**: Click the pin icon (or press `⌘P`) to tear a note out into an always-on-top floating window resizable from any edge or corner. Pinned states reset on app restart to keep your desktop clean.
- **Quick Capture (`⇧⌘Space`)**: Summons a compact non-activating input bar from anywhere—press `⌘1` to create a new note or `⌘2–9` to append to an existing note without stealing focus.
- **Live Markdown & Checklists**: Headings, bold/italic, inline code, blockquotes, lists, and links render cleanly while hiding syntax markers on inactive lines. Typing `- [ ] ` creates clickable `☐` / `☑` checkboxes.
- **Inline Images**: Paste screenshots, drag images from Finder, or right-click to insert images, then drag corner handles to resize proportionally.
- **Undo Delete & Archive**: Deleting a note triggers a 10-second **Undo** toast; click **All** (or press `⌥⌘A`) to open the All Notes & Archive library window with full-text search.

#### Shortcuts
| Shortcut | Action |
| :--- | :--- |
| `⌃⇧X` | Toggle Sticky Notes list |
| `⇧⌘Space` | Open Quick Capture bar |
| `⌘N` / `⌘F` / `⌘.` | New note / Find in note / Cycle 8 paper tints |
| `⌘P` / `⇧⌘A` / `⌥⌘A` | Pin or unpin / Archive / Open All Notes & Archive window |
| `⌘B` / `⌘I` / `⌘E` / `⌘L` / `⌘T` | Bold / Italic / Inline code / Link / Toggle checklist (in editor) |
| `⌃=` / `⌃-` | Increase / decrease font size |
| `⌘⌫` | Delete current note (10s undo available) |

---

### 3. Clipboard History (Default Shortcut: `⌃⇧V`)

100% local history for plain text, RTF/HTML, images, and Finder files, featuring instant search, item pinning, and privacy filtering.

<p>
  <img src="../assets/tools/clipboard.png" width="760" alt="Clipboard History"/>
</p>

#### Everyday Actions
- **Search & Preview**: Press `⌃⇧V` or click the rail button and start typing to filter history (mixed, fuzzy, exact, or regex search). Selecting an item opens a side preview after ~1 second (or toggle anytime with `⌃Space` / `⌥Space`) showing full content and source app info.
- **Copy vs. Auto-Paste**: By default, pressing `Return` or clicking copies the item back to your clipboard. If you prefer immediate pasting into the active app, enable **Auto-Paste** in **Settings → Tools → Clipboard** (Accessibility permission is requested only if you turn this on).
- **Privacy Controls**: Automatically skips concealed/transient items from password managers, and supports `ignoredApps` and `ignoreRegexps` rules. You can also pause recording temporarily for the current session.

#### Shortcuts
| Shortcut | Action |
| :--- | :--- |
| `⌃⇧V` | Toggle Clipboard History panel |
| `↑` / `↓` or `⌃N` / `⌃P` | Move selection |
| `↩` or `⌘1–9` | Select item 1–9 (hold `⌥` to copy & paste; `⌥⇧` to paste plain text) |
| `⌃Space` / `⌥Space` | Toggle side preview |
| `⌥P` | Pin or unpin selected item |
| `⌥⌫` / `⌥⌘⌫` / `⌥⇧⌘⌫` | Delete item / Clear unpinned / Clear all |
| `⌥⌘P` / `⌘,` | Pause or resume capture / Open Clipboard settings |

---

### 4. Screenshot & Pin (Default Shortcut: `⌃⇧A`)

Native Retina screen capture built with `ScreenCaptureKit`, combining window snapping, pixel color picking, re-editable vector annotations, and floating desktop pins.

<p>
  <img src="../assets/tools/screenshot.png" width="720" alt="Screenshot and Pin"/>
</p>

#### Everyday Actions
- **Capture & Fine-Tune**: Press `⌃⇧A` or click the rail button to freeze all displays (Screen Recording permission is requested on demand). Hover to snap to windows, click to lock or drag a custom region, and adjust edges via 8 handles or arrow keys (`1 pt`, or `10 pt` with `Shift`).
- **8× Magnifier & Color Picker**: Shows real-time coordinates and color values while selecting. Press `Shift` to toggle **HEX / RGB**, and press `C` to copy the color value and exit.
- **Re-Editable Vector Annotations**: Choose from 9 tools—rectangle, ellipse, polyline, arrow, brush, highlighter, mosaic/blur, text, and eraser. Click existing annotations to move, resize, recolor, or delete (`Delete`), with `⌘Z` / `⌘⇧Z` undo/redo.
- **Pin to Desktop**: Click Pin or press `⌘T` to float the captured region as an always-on-top window (up to 32 pins):
  - **Scroll wheel**: Zoom 20%–500%.
  - **`⌥ + Scroll wheel`**: Adjust opacity 20%–100%.
  - **Double-click or `Esc`**: Close pin; right-click to copy, save, or reset.

#### Shortcuts
| Shortcut | Action |
| :--- | :--- |
| `⌃⇧A` | Start Screenshot capture |
| `Shift` / `C` | Toggle HEX / RGB / Copy color & exit |
| `⌘Z` / `⌘⇧Z` | Undo / Redo annotation |
| `⌘C` or `Enter` | Copy capture to clipboard |
| `⌘S` / `⌘T` / `Esc` | Save image / Pin to desktop / Cancel |

---

### 5. Offline Image Processor (Apple Silicon · Default Shortcut: `⌃⇧C`)

A local image compressor and format converter embedded right beside your desktop pet—no cloud uploads, real-time split comparison, and one-click batch export.

<p>
  <img src="../assets/tools/image-processor.png" width="760" alt="Offline Image Processor"/>
</p>

<p>
  <img src="../assets/tools/cat-image-drop.gif" width="640" alt="Drag images onto the cat to open Image Processor"/>
</p>

#### Everyday Actions
- **Multiple Ways to Open**:
  - Click the rail button, or drop images/folders directly into the processor window;
  - **Drag images or folders directly onto the cat**: The cat perks up with wide expectant eyes and opens your batch in the Image Processor once loaded;
  - Press `⌘V` inside the window to paste clipboard images or file paths.
- **Compress vs. Convert Modes**:
  - **Compress**: Keeps each image's original format (JPEG, PNG, WebP, HEIC, AVIF) while optimizing size—even across mixed batches.
  - **Convert**: Batch-converts to JPEG, PNG (including PNG-8 palette quantization), WebP (lossy or lossless with alpha), HEIC, AVIF, GIF, TIFF, or BMP.
- **Live Split Comparison**: Drag the vertical divider anywhere along its height to inspect the real re-encoded result vs. the original alongside live size delta. Supports 90° rotation (`↺` / `↻`), preview background switching (checkerboard / white / black / dark gray), and pixel / percentage / max-edge resizing.
- **Safe Batch Export**: Loading 2+ images reveals the thumbnail strip at the bottom. Tune settings on one image and click **Apply All & Export**—orientation is normalized from EXIF, EXIF/GPS metadata is stripped, and **original files are never silently overwritten** (same-format exports append `_compressed` by default).

#### Shortcuts
| Shortcut | Action |
| :--- | :--- |
| `⌘O` / `⌘V` | Open files / Paste clipboard image or paths |
| `⌘C` / `⌘S` | Copy compressed image / Save current image |
| `⌘0` / `⌘1` | Zoom to fit / Zoom to 1:1 actual size |

---

## 3. System Requirements

- **Base App & Quick File Menu**: **macOS 11+** (Universal: Apple Silicon & Intel).
- **Per-Tool Requirements**: Clipboard History and Screenshot require **macOS 14+**; Sticky Notes requires **macOS 15+**; Offline Image Processor is enabled on **Apple Silicon (`arm64`)** Macs. Unsupported tools are skipped silently without errors.

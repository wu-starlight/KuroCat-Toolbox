<div align="center">

# 🐱 KuroCat-Toolbox

**Native Desktop Cat Pet & Productivity Toolbox · Full-State Keyboard & Mouse Overlay (macOS / Windows / Linux / UOS)**

<p>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest"><img src="https://img.shields.io/github/v/release/wu-starlight/KuroCat-Toolbox?style=flat-square&color=1f6feb&label=Release" alt="Latest Release"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases"><img src="https://img.shields.io/github/downloads/wu-starlight/KuroCat-Toolbox/total?style=flat-square&color=2ea44f&label=Downloads" alt="Total Downloads"/></a>
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/stargazers"><img src="https://img.shields.io/github/stars/wu-starlight/KuroCat-Toolbox?style=flat-square&color=e3b341&label=Stars" alt="GitHub Stars"/></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20UOS-555555?style=flat-square" alt="Platforms"/>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/wu-starlight/KuroCat-Toolbox?style=flat-square&color=8957e5" alt="MIT License"/></a>
</p>

<p>
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a> | <a href="README.ru.md">Русский</a> ·
  <a href="https://workshop.kurocat.cc/">🎨 Skin Workshop &amp; Plaza</a> ·
  <a href="https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest">⬇️ Download Latest</a>
</p>

<p>
  <img src="assets/demo_typing.gif" width="265" alt="Typing on keyboard"/>
  <img src="assets/demo_hunting.gif" width="265" alt="Hunting boba eyes on fast mouse movement"/>
  <img src="assets/demo_combo.gif" width="265" alt="Typing + dragging mouse + 3rd key with hind paw"/>
</p>

<sub>Native macOS (Swift + CoreGraphics + IOHIDManager + Rust image-core) · Windows (C++17 + GDI+ + Raw Input) · Linux / UOS (C++17 + GTK3/Cairo + XInput2/evdev)</sub>

</div>

---

## 🧰 Built-in Toolbox (macOS)

Hover over the cat (or press global shortcuts) to summon an unobtrusive native utility rail alongside your desktop pet:

- **📂 Quick File Menu**: Instant cascading menus for your favorite folders and apps, with `⌘` copy path, `⌥` open in Terminal, symlink/alias resolution, and `⌃⌥M` global shortcut.
- **📝 Sticky Notes v2** *(macOS 15+)*: Zero-clutter floating note deck (`⌃⌥N`) with live Markdown hiding, interactive checkboxes, 8 paper tints, single-card tear-off pinning, 10s undo-delete, archive/search manager, inline images, and quick capture (`⇧⌘Space`).
- **📋 Clipboard History** *(macOS 14+)*: Local-only clipboard manager (`⌃⌥V`) for text, RTF/HTML, images, and files with privacy filtering, instant fuzzy/regex search, pinning, side preview, and optional auto-paste.
- **✂️ Snipaste-Style Screenshot & Pin** *(macOS 14+)*: Native `ScreenCaptureKit` Retina capture (`⌃⌥A`) with window snapping, pixel magnifier/color picker, 9 re-editable vector annotations, and up to 32 pinned floating image windows.
- **🖼️ Offline Image Processor** *(Apple Silicon `arm64`)*: Native Squoosh-style split-view comparison & batch exporter powered by a local Rust engine (`MozJPEG`, `OxiPNG`, `ExoQuant` PNG-8, Lanczos3/Catmull-Rom resize, automatic EXIF orientation & metadata stripping).

See [docs/tools-module.md](docs/tools-module.md) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for architecture details and third-party attributions.

---

## ✨ Desktop Pet Highlights

- **🎮 Full-State Input Capture for Typing & Gaming (True NKRO)**
  - **macOS**: Dual-layer `IOHIDManager` (kernel HID layer) + `CGEventTap`, unaffected by IME switching. Supports holding `WASD`, combos, standalone modifiers (`⌘ / ⇧ / ⌥ / ⌃ / Fn`), arrow keys, and `F1–F12`.
  - **Windows**: Native `Raw Input API (RIDEV_INPUTSINK)` hardware scan-code capture—tracks keystrokes and mouse micro-movements even inside DirectX/Vulkan games.
  - **Linux & UOS / Kylin**: Dual-layer `XInput2` + kernel `evdev`. **Works out of the box without `sudo` on UOS / Deepin / Ubuntu X11**; on Wayland, add your user to the `input` group.
- **🌀 2.5D Spherical Head Tracking & Hunting Boba Eyes**
  - Head, ears, eyes, and whiskers rotate with realistic 2.5D spherical perspective toward your cursor.
  - Shake your mouse fast to trigger **Hunting Mode**: pupils dilate into huge round boba eyes with highlights, crouching low and wagging its tail faster.
- **🐾 Fun Interactive Details**
  - **3-Key Hind Paw & 4-Key Tail Press**, **Gamepad Mode** (Xbox / PlayStation / Switch), **Music Headphones**, **Keyboard Marquee Backlight**, **Petting & Sleep**, and **Full Click-Through**.
- **🎨 Skins, Themes & Stats**
  - Built-in skins (Classic Black, Siamese, American Shorthair, Orange & White, Brown Mackerel Tabby) plus compatible community `.kurocat` skins & `.kurokb` keyboards from the [Skin Workshop & Plaza](https://workshop.kurocat.cc/).
- **🌍 Three UI Languages**: 简体中文 / English / Русский, switchable in **Settings → Language** on every platform.
- **🔐 Verified Updates**: The in-app updater installs a release only when its SHA-256 matches the digest published by GitHub Releases (and verifies the macOS code signature).

<details>
<summary><b>🖼️ Built-in Skin 6-State Previews (Click to expand)</b></summary>
<br/>

| Classic Black Cat | Siamese Cat |
| :---: | :---: |
| <img src="assets/preview_black.jpg" width="420" alt="Classic Black Cat preview"/> | <img src="assets/preview_siamese.jpg" width="420" alt="Siamese Cat preview"/> |

| American Shorthair | Orange & White Cat |
| :---: | :---: |
| <img src="assets/preview_shorthair.jpg" width="420" alt="American Shorthair preview"/> | <img src="assets/preview_orangeWhite.jpg" width="420" alt="Orange & White Cat preview"/> |

<p align="center">
  <img src="assets/preview_tabby_windows.png" width="520" alt="Classic Black and Brown Mackerel Tabby sitting and typing"/>
</p>

</details>

---

## 📦 Download & Run

Grab the latest pre-built binaries from **[GitHub Releases](https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest)**:

### 🍎 macOS (Universal: Apple Silicon & Intel · macOS 11+)
1. Download `KuroCat-Toolbox-macOS-universal.zip`, unzip, and drag `KuroCat-Toolbox.app` into **Applications** (menu bar app, no Dock icon).
2. Click the bottom prompt pill to enable `KuroCat-Toolbox` in **System Settings → Privacy & Security → Input Monitoring**, then restart the app from the menu bar.
3. While **Full Click-Through** is active, use the menu bar icon or **hold `⌥ Option` to right-click / drag**.
4. *(Existing KuroCat users)*: `KuroCat-Toolbox` uses an independent bundle ID (`com.wu-starlight.kurocat-toolbox`) so it can coexist with upstream `KuroCat`, while keeping data compatibility with `~/Library/Application Support/KuroCat`.

<details>
<summary>🛠️ Build from source on macOS</summary>

```bash
chmod +x build.sh
./build.sh
open KuroCat-Toolbox.app
```

</details>

### 🪟 Windows (Windows 7 SP1 / 8 / 10 / 11 x64)
1. Download the single-file `KuroCat-Toolbox-Windows-x64.exe` (zero external runtime dependencies). Double-click to run; lives in the system tray.
2. While **Full Click-Through** is active, exit or open the menu anytime via **`Ctrl + Alt + Shift + P`**, holding **`Alt`**, or clicking the tray icon.

<details>
<summary>❓ Windows FAQ & Build from Source</summary>

- **Follows mouse but not keyboard in a game?** Right-click the cat → **Restart as administrator**.
- **Cat disappears in-game?** Switch the game from *Exclusive Fullscreen* to *Borderless / Windowed Fullscreen*.

**Build from source (MSVC / MinGW / CMake):**
```bat
cd windows
build.bat
:: Or via CMake
cmake -B build && cmake --build build --config Release
```

</details>

### 🐧 Linux & UOS / Kylin (x86_64 & ARM64)
Supports **Ubuntu 20.04+ / Debian 11+ / Deepin / UOS / Kylin / Arch / Fedora**:

1. **No-password install (recommended on UOS / Kylin)**: extract `KuroCat-Toolbox-Linux-x86_64.tar.gz` or `KuroCat-Toolbox-Linux-arm64.tar.gz` and run `bash install.sh` (installs to `~/.local` without `sudo`; `bash uninstall.sh` removes it).
2. **`.deb` package**:
   ```bash
   sudo apt install ./KuroCat-Toolbox-Linux-amd64.deb
   ```

<details>
<summary>❓ Linux / Wayland / Build from Source</summary>

- **Wayland sessions**: Run `sudo usermod -aG input $USER` once and re-login to enable kernel-level `evdev` capture.
- **Build from source**:
  ```bash
  sudo apt install g++ pkg-config libgtk-3-dev libcairo2-dev libx11-dev libxi-dev
  cd linux && chmod +x build.sh build_deb.sh
  ./build.sh        # Compile binary
  ./build_deb.sh    # Package .deb installer
  ```

</details>

---

## 🌐 Ecosystem & Docs

| Resource | Link | Description |
| :--- | :--- | :--- |
| **Skin Workshop & Plaza** | [workshop.kurocat.cc](https://workshop.kurocat.cc/) | Browser-based 2.5D skin editor + free `.kurocat` skins & `.kurokb` keyboards (upstream community ecosystem) |
| **Toolbox Architecture** | [docs/tools-module.md](docs/tools-module.md) | Configuration protocol and module design for File Menu, Sticky Notes, Clipboard, Screenshot, and Image Processor |
| **KuroCat-Toolbox MCP Server** | [mcp/README.md](mcp/README.md) | Zero-dependency Node.js MCP server for Claude, Cursor & Antigravity to generate and install skins |
| **Skin Format Spec** | [English](docs/skin-format.en.md) · [中文](docs/skin-format.md) · [Русский](docs/skin-format.ru.md) | `.kurocat` v1/v2 schema reference & coordinate diagram |

---

## 🤝 Contributing

- **Code & Bug Reports**: Contributions are welcome via [Issues](https://github.com/wu-starlight/KuroCat-Toolbox/issues) and Pull Requests!
- **Community Skins & Keyboards**: Compatible `.kurocat` / `.kurokb` creations can be shared via [KuroCat-Workshop](https://github.com/chanke17/KuroCat-Workshop).

<details>
<summary><b>📁 Project Structure</b></summary>

```text
KuroCat-Toolbox/
├── Sources/                    # macOS native Swift source (Pet + Toolbox)
├── Resources/                  # macOS Info.plist, localizations & icons
├── build.sh                    # macOS universal build script
├── windows/                    # Windows native C++17 (Win32 + GDI+ + Raw Input)
├── linux/                      # Linux & UOS native C++17 (GTK3 + Cairo + XInput2 + evdev)
├── shared/                     # Shared C++/Rust code: rig, skins, update verification, image-core
├── mcp/                        # Zero-dependency Node.js MCP Server
├── docs/                       # Specifications & design documents
└── .github/workflows/build.yml # Multi-platform automated release workflow
```

</details>

---

## 🔒 Privacy

All keyboard, mouse, clipboard, sticky note, screenshot, and image processing operations run **100% locally**—no keystrokes, notes, clipboard history, or images are ever uploaded. Aside from optional GitHub Release update checks, KuroCat-Toolbox makes zero network requests.

## 🙏 Acknowledgments & License

- Originally forked from **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)** (MIT License).
- Built-in tools include adaptations/dependencies from open-source projects (Noty, Maccy, SuperMenu, MozJPEG, OxiPNG, ExoQuant, etc.); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for full notices.
- Released under the [MIT License](LICENSE).

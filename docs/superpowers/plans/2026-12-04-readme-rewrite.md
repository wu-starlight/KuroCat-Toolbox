# README Rewrite Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rewrite `README.md` (English default) and `README.zh-CN.md` (Simplified Chinese) for KuroCat-Toolbox's first macOS release, removing upstream pet showcase copy and unsupported platform guides while highlighting the new macOS toolbox capabilities, upstream `chanke17/KuroCat` (`v1.7.3`) reuse statement, and upstream-only acknowledgment.

**Architecture:** Replace the forked upstream READMEs with clean bilingual Markdown documents structured around: Hero (`assets/brand/kurocat-icon.svg`) → Upstream Base & Scope (`v1.7.3`, 100% reused pet core, macOS-only toolbox) → macOS Toolbox Capabilities (rail + drag-to-cat + 5 tools + privacy) → macOS Install, Permissions & Build → Upstream Acknowledgment & MIT License. Remove stale `README.ru.md` and record the doc change in `docs/PRODUCT_PROGRESS.md`.

**Tech Stack:** Markdown, shell link/content verification, repo check scripts (`check-rig.sh`, `check-skins.sh`, `check-eye-closure.sh`).

**Spec:** [docs/superpowers/specs/2026-12-04-readme-rewrite-design.md](../specs/2026-12-04-readme-rewrite-design.md)

## Global Constraints

- `README.md` is English; `README.zh-CN.md` is Simplified Chinese; remove `README.ru.md` and all `Русский` language links.
- State clearly that the project is built on upstream `chanke17/KuroCat` `v1.7.3` (MIT) and reuses 100% of upstream's desktop pet capabilities without repeating upstream's feature showcase, GIFs, or 6-state skin previews.
- State clearly that the toolbox additions currently target **macOS only** (no Windows / Linux / UOS install or build sections).
- Acknowledgments section must credit **only** upstream `chanke17/KuroCat` (`v1.7.3`). Do NOT mention or link `THIRD_PARTY_NOTICES.md`, `SuperMenu`, `Noty`, `Maccy`, `Squoosh`, `MozJPEG`, `OxiPNG`, `ExoQuant`, `libwebp`, or `mediaremote-adapter` in either README.
- License section links only to `LICENSE` (MIT License). Keep `THIRD_PARTY_NOTICES.md` untouched in the repository root.

## Review Focus

- Broken relative links (e.g., `assets/brand/kurocat-icon.svg`, `docs/tools-module.md`, `LICENSE`, `README.zh-CN.md`, `README.md`) or lingering references to deleted `README.ru.md`.
- Accidental copy-paste of upstream GIFs (`demo_*.gif`), skin previews (`preview_*.jpg` / `preview_*.png`), Windows/Linux instructions, or third-party tool/library names.
- Inaccurate macOS version/architecture requirements or default global shortcuts across the 5 tools (`⌃⌥M`, `⌃⌥N`, `⇧⌘Space`, `⌃⌥V`, `⌃⌥A`, and optional `imageProcessor` shortcut).
- Missing `docs/PRODUCT_PROGRESS.md` update required by `AGENTS.md`.

---

### Task 1: Rewrite English `README.md` and remove stale `README.ru.md`

**Files:**
- Modify: `README.md`
- Delete: `README.ru.md`

- [ ] **Step 1: Rewrite `README.md` according to the approved spec**

Structure `README.md` with these exact sections:
1. Centered Hero: `assets/brand/kurocat-icon.svg`, `# KuroCat-Toolbox`, concise macOS tagline, badges (`Latest Release`, `Platform: macOS`, `Upstream: KuroCat v1.7.3`, `License: MIT`), `English | [简体中文](README.zh-CN.md)` + `Download Latest` link.
2. `## Upstream Base & Platform Scope`: state that `KuroCat-Toolbox` is built directly on `chanke17/KuroCat` `v1.7.3` (MIT), reuses 100% of upstream's desktop pet capabilities (linking to `https://github.com/chanke17/KuroCat` for pet details), and currently delivers toolbox features for **macOS only**.
3. `## macOS Productivity Toolbox`:
   - Entry triggers: hover rail (`200ms` hover, hold `⌥` in Full Click-Through mode), global Carbon hotkeys, and dragging images/folders directly onto the cat (Apple Silicon).
   - 5 built-in tools with exact OS/arch gates and default shortcuts:
     - Quick File Menu (`⌃⌥M`, `⌘`-click copy path, `⌥`-click open in Terminal, symlink/alias resolution)
     - Sticky Notes v2 *(macOS 15+)* (`⌃⌥N` accordion list + hover preview + in-place expandable card, live Markdown hiding, interactive checkboxes, 8 paper tints, tear-off resizable pinned cards, 10s undo-delete, archive/search library window, inline images, Quick Capture `⇧⌘Space`)
     - Clipboard History *(macOS 14+)* (`⌃⌥V` local text/RTF/HTML/image/file history, privacy & app filtering, fuzzy/exact/regex/mixed search, pinning, side preview, optional auto-paste)
     - Snipaste-Style Screenshot & Pin *(macOS 14+)* (`⌃⌥A` `ScreenCaptureKit` Retina capture, window snapping, pixel magnifier & HEX/RGB picker, 9 re-editable vector annotations, up to 32 floating pin windows)
     - Offline Image Processor *(Apple Silicon `arm64`)* (native split-view before/after comparison & batch export via local Rust engine, Compress/Convert modes for JPEG/PNG/PNG-8/WebP/HEIC/AVIF/TIFF/BMP/GIF, resize & 90° rotation, automatic EXIF orientation & metadata stripping, non-overwriting export, drag-onto-cat trigger)
   - Link to `docs/tools-module.md` for JSON configuration and shortcut customization; include a concise **100% Local & Private** note.
4. `## macOS Installation & Permissions`:
   - Download `KuroCat-Toolbox-macOS-universal.zip` from Releases (`https://github.com/wu-starlight/KuroCat-Toolbox/releases/latest`), drag `KuroCat-Toolbox.app` into Applications (`macOS 11+` Universal).
   - Permissions on demand: Input Monitoring (pet input tracking), Screen Recording (screenshot), Files & Folders (file menu directories), Accessibility (only if enabling clipboard auto-paste).
   - Coexistence & data compatibility: independent Bundle ID `com.wu-starlight.kurocat-toolbox`, shares `~/Library/Application Support/KuroCat`.
   - Collapsible `<details>` for building from source with `chmod +x build.sh && ./build.sh && open KuroCat-Toolbox.app`.
5. `## Acknowledgments & License`:
   - Credit **only** upstream `chanke17/KuroCat` (`v1.7.3`, MIT License).
   - State `Released under the [MIT License](LICENSE).`

- [ ] **Step 2: Remove `README.ru.md`**

Run: `rm README.ru.md`

- [ ] **Step 3: Verify `README.md` constraints**

Run:
```bash
grep -nE "THIRD_PARTY_NOTICES|SuperMenu|Noty|Maccy|Squoosh|MozJPEG|OxiPNG|ExoQuant|libwebp|mediaremote-adapter|Windows|Linux|UOS|README\.ru\.md|demo_|preview_" README.md || echo "OK: no forbidden terms"
```
Expected: `OK: no forbidden terms`.

---

### Task 2: Rewrite Simplified Chinese `README.zh-CN.md`

**Files:**
- Modify: `README.zh-CN.md`

- [ ] **Step 1: Rewrite `README.zh-CN.md` matching `README.md` 1:1**

Use identical section structure, badges, shortcuts, OS/arch gates, links, and constraints as Task 1 in idiomatic Simplified Chinese (`[English](README.md) | <b>简体中文</b>`).

- [ ] **Step 2: Verify `README.zh-CN.md` constraints**

Run:
```bash
grep -nE "THIRD_PARTY_NOTICES|SuperMenu|Noty|Maccy|Squoosh|MozJPEG|OxiPNG|ExoQuant|libwebp|mediaremote-adapter|Windows|Linux|UOS|README\.ru\.md|demo_|preview_" README.zh-CN.md || echo "OK: no forbidden terms"
```
Expected: `OK: no forbidden terms`.

---

### Task 3: Update `docs/PRODUCT_PROGRESS.md` and run repository verification

**Files:**
- Modify: `docs/PRODUCT_PROGRESS.md`

- [ ] **Step 1: Record the README rewrite under the unreleased section of `docs/PRODUCT_PROGRESS.md`**

Add a short subsection under `### 未发布（独立品牌 KuroCat-Toolbox & Tools 模块，macOS）` documenting the rewritten `README.md` / `README.zh-CN.md`, removal of `README.ru.md`, and preserved `THIRD_PARTY_NOTICES.md`.

- [ ] **Step 2: Verify all local file links in both READMEs resolve and run `AGENTS.md` checks**

Run:
```bash
python3 - <<'PY'
import pathlib, re
for name in ["README.md", "README.zh-CN.md"]:
    text = pathlib.Path(name).read_text()
    targets = re.findall(r'(?:href|src)="([^"]+)"|\[[^\]]+\]\(([^)]+)\)', text)
    for a, b in targets:
        t = a or b
        if t.startswith("http") or t.startswith("#"):
            continue
        p = pathlib.Path(t)
        assert p.exists(), f"{name}: missing target {t}"
print("All local links verified.")
PY
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
```
Expected: `All local links verified.` and all three `scripts/check-*.sh` commands exit 0.

# KuroCat Image Processor Tool Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Squoosh-inspired local image processing tool (`type: "imageProcessor"`) to KuroCat's macOS Tools module on Apple Silicon (`arm64`), powered by a cross-platform Rust static library (`shared/image-core`) with single-image split-compare preview and batch-apply export.

**Architecture:** A standalone Rust `staticlib` (`shared/image-core`) bundles MIT/Apache-2.0/BSD codecs (`mozjpeg`, `oxipng`, `exoquant`, `fast_image_resize`, `image`) behind a minimal panic-safe C ABI (`kuro_image.h`). On macOS `arm64`, Swift decodes inputs via `ImageIO` (normalizing EXIF orientation to upright sRGB `RGBA8888`), calls `kuro_img_process` for resizing/flattening/encoding (and hands resized RGBA8 back to `ImageIO` for HEIC/AVIF), and renders an AppKit split-compare + batch queue window; the `x86_64` slice omits the Rust library and silently ignores `imageProcessor` configs while keeping `KuroCat.app` Universal.

**Tech Stack:** Rust (`edition = "2021"`, `mozjpeg`, `oxipng`, `exoquant`, `fast_image_resize`, `image`, C ABI `staticlib`), Swift 5 / AppKit / `ImageIO` / `UniformTypeIdentifiers` (macOS 11.0+), `build.sh` (`swiftc -Osize` + `cargo` + `lipo`).

**Spec:** [docs/superpowers/specs/2026-11-30-image-processor-tool-design.md](../specs/2026-11-30-image-processor-tool-design.md)

## Global Constraints

- **Deployment & Architecture:** `KuroCat.app` stays a macOS 11.0+ Universal binary (`arm64 + x86_64`). `ImageProcessorTool` and `shared/image-core` are compiled and linked **only** into the `arm64` slice (`#if arch(arm64) && KURO_HAS_IMAGE_CORE`); `x86_64` must link zero Rust symbols and silently skip `type: "imageProcessor"` configs without surfacing `ToolLoadIssue` errors.
- **License Hygiene:** Zero GPL/LGPL dependencies (never add `libimagequant` / `imagequant`). Every added crate (`mozjpeg`, `oxipng`, `exoquant`, `fast_image_resize`, `image`) must be MIT / Apache-2.0 / BSD / IJG and recorded in `THIRD_PARTY_NOTICES.md`.
- **Rust Build Hygiene:** `mozjpeg-sys` uses `default-features = false` (no `nasm_simd` / no `nasm` tool dependency); `MACOSX_DEPLOYMENT_TARGET=11.0`; release profile sets `opt-level = "s"`, `lto = true`, `codegen-units = 1`, `panic = "abort"`, `strip = "symbols"`.
- **Metadata & Safety:** Always normalize EXIF orientation to upright pixels on decode and strip EXIF/GPS metadata on all output formats (matching Squoosh). Never silently overwrite original files (use `<stem><outputSuffix>.<ext>` when extension matches, `<stem>.<newExt>` when extension changes, and `_1`/`_2` collision numbering in batch export).
- **Input Limits & Memory:** Reject inputs exceeding `16384 px` per side, `100 MP` total pixels, or `100 MB` file size before full decode; clamp resize outputs to `1...16384 px`; shallow folder scan caps at `200` image files; keep only the active preview item's full RGBA buffer in RAM and release all buffers when the window closes.
- **Localization & Tools Rules:** All UI strings, alerts, tooltips, and error messages use trilingual `L(zh, en, ru)` / `tr(zh, en, ru)`. User `tools/*.json` files remain read-only; overrides live in `ToolPreferences` (`UserDefaults`). No WebKit/WebView, no new privacy permissions, no runtime network calls. Files under `Sources/Tools/ImageProcessor/` must use standard AppKit semantic colors and must **not** reference symbols from `OverlayWindow.swift` (such as `KuroUITheme`), because `scripts/check-tools.sh` compiles `Sources/Tools/` standalone without `OverlayWindow.swift`.
- **Existing Redlines (`AGENTS.md` / `docs/PRODUCT_PROGRESS.md`):** Never touch `drawNativeScruffDragCat`, `drawDragLimb`, `drawMark`, or `shared/rig.json`. Final verification must pass `check-rig.sh`, `check-skins.sh`, `check-eye-closure.sh`, `check-image-core.sh`, `check-tools.sh`, `parse_test.cpp`, `update_verify_test.cpp`, and `./build.sh`.

## Review Focus

1. **EXIF-rotated portrait photos (e.g., Orientation 6 / 90° CW)** decoded via `ImageIO` into upright `RGBA8888`, processed by Rust, and stripped of EXIF — must output visually upright pixels with swapped width/height (never sideways or double-rotated). -> Pinned in Task 4.
2. **Semi-transparent PNGs (soft alpha gradient / drop shadow)** resized with `Lanczos3`, quantized to PNG-8 via `exoquant` + `oxipng`, or flattened to JPEG — resized alpha edges must have no dark halo, PNG-8 must retain semi-transparency via `tRNS`, and JPEG flatten must composite over the selected matte RGB instead of black. -> Pinned in Tasks 1 & 2.
3. **Mixed-aspect-ratio and tiny images in batch export under locked-aspect `Pixels` mode with `noUpscale = true`, plus existing destination files** — portrait and landscape items must fit within `W × H` without stretching, images already smaller than `W × H` must remain unscaled, and duplicate target filenames must increment `_1`, `_2` without overwriting existing files. -> Pinned in Tasks 1 & 4.
4. **Intel (`x86_64`) isolation with synced `image-processor.json`** — `x86_64` slice must build cleanly without `kuro_image` headers/library and have zero `kuro_img_` symbols, and `ToolRegistry` with `ignoreUnsupportedType("imageProcessor")` must load zero issues when `image-processor.json` is present. -> Pinned in Tasks 3 & 8.
5. **Oversized/corrupt/animated inputs & rapid slider scrubbing** — headers exceeding `16384 px` / `100 MP` / `100 MB` or corrupt buffers must fail cleanly with localized errors without panic or giant allocation; multi-frame GIF/APNG must set `isAnimated = true` and decode frame 0; rapid parameter edits must discard stale async encodes via monotonic `generation`. -> Pinned in Tasks 2 & 4.

---

### Task 1: Rust Core Crate Scaffold, Dimension Math, Naming & Premultiplied SIMD Resizer

**Files:**
- Create: `shared/image-core/Cargo.toml`
- Create: `shared/image-core/include/kuro_image.h`
- Create: `shared/image-core/src/lib.rs`
- Create: `shared/image-core/src/resize.rs`
- Create: `shared/image-core/src/naming.rs`
- Create: `scripts/check-image-core.sh`

**Interfaces:**
- Consumes: None (foundation crate).
- Produces:
  - C ABI header `shared/image-core/include/kuro_image.h`:
    - `KuroImgStatus` (`KURO_IMG_OK = 0`, `KURO_IMG_ERR_INVALID_ARG = 1`, `KURO_IMG_ERR_DECODE = 2`, `KURO_IMG_ERR_ENCODE = 3`, `KURO_IMG_ERR_RESIZE = 4`, `KURO_IMG_ERR_LIMIT = 5`, `KURO_IMG_ERR_INTERNAL = 6`)
    - `KuroResizeMode` (`KURO_RESIZE_NONE = 0`, `KURO_RESIZE_PIXELS = 1`, `KURO_RESIZE_PERCENT = 2`, `KURO_RESIZE_MAX_EDGE = 3`)
    - `KuroResizeFilter` (`KURO_FILTER_LANCZOS3 = 0`, `KURO_FILTER_CATMULL_ROM = 1`, `KURO_FILTER_BILINEAR = 2`, `KURO_FILTER_NEAREST = 3`)
    - `KuroResizeParams` (`mode: uint32_t`, `target_width: uint32_t`, `target_height: uint32_t`, `scale_percent: uint32_t`, `max_edge: uint32_t`, `lock_aspect: uint8_t`, `no_upscale: uint8_t`, `filter: uint32_t`)
    - `KuroImgBuffer` (`data: uint8_t *`, `len: size_t`, `cap: size_t`, `width: uint32_t`, `height: uint32_t`)
    - `kuro_img_compute_dimensions(uint32_t src_w, uint32_t src_h, const KuroResizeParams *params, uint32_t *out_w, uint32_t *out_h) -> KuroImgStatus`
    - `kuro_img_free_buffer(KuroImgBuffer buf) -> void`
  - Internal Rust modules `resize::compute_dimensions`, `resize::resize_rgba8`, `naming::output_filename`, `naming::size_delta_percent`.

- [ ] **Step 1: Create `shared/image-core/Cargo.toml` and minimal stub `src/lib.rs`, `src/resize.rs`, `src/naming.rs`**

Configure `Cargo.toml` with `name = "kuro_image"`, `crate-type = ["staticlib", "rlib"]`, `edition = "2021"`, dependencies `fast_image_resize` (with default SIMD), plus release profile (`opt-level = "s"`, `lto = true`, `codegen-units = 1`, `panic = "abort"`, `strip = "symbols"`). Stub `compute_dimensions`, `resize_rgba8`, and `output_filename` to return `unimplemented!()`.

- [ ] **Step 2: Write failing unit tests in `src/resize.rs` and `src/naming.rs`**

```rust
// src/resize.rs #[cfg(test)]
#[test]
fn test_pixels_locked_aspect_bounding_box_and_no_upscale() {
    // Portrait 1080x1920 into 1280x720 -> 405x720
    let p = ResizeParams::pixels(1280, 720, true, true);
    assert_eq!(compute_dimensions(1080, 1920, &p).unwrap(), (405, 720));
    // Landscape 2560x1440 into 1280x720 -> 1280x720
    assert_eq!(compute_dimensions(2560, 1440, &p).unwrap(), (1280, 720));
    // Small 640x480 with no_upscale=true stays 640x480; with no_upscale=false -> 960x720
    assert_eq!(compute_dimensions(640, 480, &p).unwrap(), (640, 480));
    let p_up = ResizeParams::pixels(1280, 720, true, false);
    assert_eq!(compute_dimensions(640, 480, &p_up).unwrap(), (960, 720));
}

#[test]
fn test_pixels_unlocked_percent_max_edge_and_clamp() {
    let unlocked = ResizeParams::pixels(500, 300, false, true);
    assert_eq!(compute_dimensions(1000, 1000, &unlocked).unwrap(), (500, 300));
    let pct = ResizeParams::percent(50);
    assert_eq!(compute_dimensions(1001, 500, &pct).unwrap(), (501, 250));
    let max_edge = ResizeParams::max_edge(1280, true);
    assert_eq!(compute_dimensions(2560, 1280, &max_edge).unwrap(), (1280, 640));
    assert_eq!(compute_dimensions(800, 600, &max_edge).unwrap(), (800, 600));
    let huge = ResizeParams::pixels(99999, 100, false, false);
    assert_eq!(compute_dimensions(100, 100, &huge).unwrap(), (16384, 100));
}

#[test]
fn test_premultiplied_lanczos_avoids_dark_alpha_halo() {
    // Left half opaque white (255,255,255,255), right half transparent black (0,0,0,0)
    // Downscale 8x4 -> 4x2 with Lanczos3; any semi-transparent boundary pixel must keep RGB >= 240 (no dark halo).
    let mut src = vec![0u8; 8 * 4 * 4];
    for y in 0..4 {
        for x in 0..4 {
            let i = (y * 8 + x) * 4;
            src[i..i + 4].copy_from_slice(&[255, 255, 255, 255]);
        }
    }
    let out = resize_rgba8(&src, 8, 4, 4, 2, ResizeFilter::Lanczos3).unwrap();
    for px in out.chunks_exact(4) {
        if px[3] > 20 {
            assert!(px[0] >= 240 && px[1] >= 240 && px[2] >= 240, "dark halo detected: {:?}", px);
        }
    }
}

// src/naming.rs #[cfg(test)]
#[test]
fn test_output_filename_rules() {
    assert_eq!(output_filename("photo.png", "jpg", "_compressed"), "photo.jpg");
    assert_eq!(output_filename("photo.jpg", "jpg", "_compressed"), "photo_compressed.jpg");
    assert_eq!(output_filename("photo.jpeg", "jpg", "_compressed"), "photo_compressed.jpg");
    assert_eq!(output_filename("photo.png", "png", "../bad/sfx"), "photo_badsfx.png");
}
```

- [ ] **Step 3: Run `cargo test` to verify tests fail**

Run: `cargo test --manifest-path shared/image-core/Cargo.toml`
Expected: FAIL (`not yet implemented`)

- [ ] **Step 4: Implement `resize.rs`, `naming.rs`, `kuro_image.h`, `lib.rs`, and `scripts/check-image-core.sh`**

- `resize.rs`:
  - `compute_dimensions(src_w: u32, src_h: u32, params: &ResizeParams) -> Result<(u32, u32), Status>` rejecting `0` or `> 16384` source dimensions, applying `Pixels` / `Percent` / `MaxEdge` per Spec §6.2.2, clamping outputs to `1...16384`.
  - `resize_rgba8(src: &[u8], src_w: u32, src_h: u32, dst_w: u32, dst_h: u32, filter: ResizeFilter) -> Result<Vec<u8>, Status>` using `fast_image_resize::MulDiv` premultiply → `Resizer::resize` (`Lanczos3` / `CatmullRom` / `Bilinear` / `Nearest`) → unpremultiply (`divide_alpha_inplace`).
- `naming.rs`:
  - `sanitize_suffix(raw: &str) -> String` stripping `/`, `\`, `..`, clamping to 32 chars.
  - `output_filename(source_name: &str, target_ext: &str, suffix: &str) -> String` treating `jpg`/`jpeg` as equivalent extensions.
  - `size_delta_percent(original: u64, output: u64) -> f64`.
- `kuro_image.h` & `lib.rs`: declare and export `kuro_img_compute_dimensions` and `kuro_img_free_buffer` with null-pointer checks and `catch_unwind`.
- `scripts/check-image-core.sh`: runs `cargo test --manifest-path "$ROOT/shared/image-core/Cargo.toml"`.

- [ ] **Step 5: Run `bash scripts/check-image-core.sh` to verify pass**

Run: `bash scripts/check-image-core.sh`
Expected: All unit tests PASS.

- [ ] **Step 6: Commit**

```bash
git add shared/image-core scripts/check-image-core.sh
git commit -m "feat(image-core): scaffold Rust engine with resize and naming"
```

---

### Task 2: Rust Codecs (`mozjpeg`, `oxipng`, `exoquant`, `image`) & Unified `kuro_img_process` C ABI

**Files:**
- Modify: `shared/image-core/Cargo.toml`
- Modify: `shared/image-core/include/kuro_image.h`
- Modify: `shared/image-core/src/lib.rs`
- Create: `shared/image-core/src/quantize.rs`
- Create: `shared/image-core/src/encode.rs`

**Interfaces:**
- Consumes: `resize::compute_dimensions`, `resize::resize_rgba8` from Task 1.
- Produces:
  - C ABI additions in `shared/image-core/include/kuro_image.h`:
    - `KuroImageFormat` (`KURO_FMT_JPEG = 0`, `KURO_FMT_PNG = 1`, `KURO_FMT_TIFF = 2`, `KURO_FMT_BMP = 3`, `KURO_FMT_GIF = 4`, `KURO_FMT_RGBA_ONLY = 5`)
    - `KuroPngLevel` (`KURO_PNG_FAST = 0` [oxipng level 1], `KURO_PNG_STANDARD = 1` [level 2], `KURO_PNG_MAX = 2` [level 4])
    - `KuroProcessOptions` (`format: uint32_t`, `quality: uint8_t`, `png_level: uint32_t`, `png_reduce_palette: uint8_t`, `png_max_colors: uint16_t`, `png_dither: uint8_t`, `matte_r: uint8_t`, `matte_g: uint8_t`, `matte_b: uint8_t`, `resize: KuroResizeParams`)
    - `kuro_img_process(const uint8_t *rgba_ptr, size_t rgba_len, uint32_t src_w, uint32_t src_h, const KuroProcessOptions *options, KuroImgBuffer *out_buf, KuroImgBuffer *out_err) -> KuroImgStatus`

- [ ] **Step 1: Add crates to `shared/image-core/Cargo.toml`**

Add:
- `mozjpeg = { version = "0.10", default-features = false }` (disables `nasm_simd`; pure C compilation, zero `nasm` needed)
- `oxipng = { version = "9", default-features = false, features = ["parallel"] }` (libdeflater presets `1 / 2 / 4`, no CLI or `zopfli` overhead)
- `exoquant = "0.2"`
- `png = "0.17"` (for writing indexed PLTE + tRNS PNG cleanly before `oxipng`)
- `image = { version = "0.25", default-features = false, features = ["png", "jpeg", "gif", "tiff", "bmp"] }`

- [ ] **Step 2: Write failing tests in `src/quantize.rs`, `src/encode.rs`, and `src/lib.rs`**

```rust
#[test]
fn test_mozjpeg_quality_and_matte_flatten() {
    // 64x64 gradient with semi-transparent pixels over green matte (0,255,0)
    // Encode at quality 50 and quality 95: both start with 0xFF 0xD8, len(q50) < len(q95).
    // Decoding pure-transparent image flattened over (255,255,255) yields near-white pixels (R,G,B >= 250).
}

#[test]
fn test_png_oxipng_and_exoquant_palette_preserves_alpha() {
    // 128x128 synthetic UI screenshot with semi-transparent shadow (alpha=128) & smooth gradient
    // 1. Lossless PNG via oxipng produces valid PNG signature & identical dimensions.
    // 2. Palette PNG-8 (64 colors, dither=true) produces valid PNG with ColorType::Indexed,
    //    contains both PLTE and tRNS chunks, preserves transparent & semi-transparent pixels,
    //    and output size is < 50% of lossless PNG.
}

#[test]
fn test_tiff_bmp_gif_and_rgba_only_passthrough() {
    // Verify TIFF, BMP, GIF produce valid magic headers and decode back to expected resized dimensions.
    // Verify KURO_FMT_RGBA_ONLY with 50% resize returns out_buf.len == dst_w * dst_h * 4 and out_buf.width == dst_w.
}

#[test]
fn test_ffi_invalid_and_oversized_inputs_return_error_without_panic() {
    // Null pointers, mismatched rgba_len != src_w*src_h*4, src_w = 0, src_w = 20000 (> 16384),
    // and total pixels > 100_000_000 all return non-OK status and populate out_err cleanly.
}
```

- [ ] **Step 3: Run `cargo test` to verify tests fail**

Run: `bash scripts/check-image-core.sh`
Expected: FAIL (compile error / unimplemented functions)

- [ ] **Step 4: Implement `quantize.rs`, `encode.rs`, and `kuro_img_process` in `lib.rs` + `kuro_image.h`**

- `quantize.rs`:
  - `encode_png8_exoquant(rgba: &[u8], w: u32, h: u32, max_colors: u16, dither: bool, png_level: PngLevel) -> Result<Vec<u8>, String>`:
    - Clamp `max_colors` to `2...256`.
    - Run `exoquant::generate_palette` + `exoquant::Remapper` (`ditherer::FloydSteinberg` when `dither == true`, `ditherer::None` otherwise).
    - Write indexed-color PNG (`ColorType::Indexed`, `BitDepth::Eight`) with `PLTE` and `tRNS` (when any palette alpha `< 255`) using the `png` crate.
    - Pass bytes through `oxipng::optimize_from_memory` (preset `1`/`2`/`4` matching `Fast`/`Standard`/`Max`, with `strip: oxipng::StripChunks::Safe` and `bit_depth_reduction`/`color_type_reduction` preserving indexed palette cleanly).
- `encode.rs`:
  - `flatten_rgba_to_rgb(rgba: &[u8], matte: [u8; 3]) -> Vec<u8>` using straight-alpha blend `out = (c * a + matte * (255 - a) + 127) / 255`.
  - `encode_mozjpeg(rgb: &[u8], w: u32, h: u32, quality: u8) -> Result<Vec<u8>, String>` using `mozjpeg::Compress::new(ColorSpace::JCS_RGB)` with `set_quality(quality.clamp(1, 100) as f32)` and `set_progressive_mode()`.
  - `encode_png_lossless(rgba: &[u8], w: u32, h: u32, level: PngLevel) -> Result<Vec<u8>, String>` encoding RGBA8 via `png` crate then `oxipng::optimize_from_memory(..., &Options::from_preset(preset))`.
  - `encode_image_crate(rgba: &[u8], w: u32, h: u32, format: ImageFormat, matte: [u8; 3]) -> Result<Vec<u8>, String>` for TIFF, BMP (flattened RGB), and GIF.
- `lib.rs` & `kuro_image.h`:
  - Implement `kuro_img_process`: validate non-null pointers, `src_w/src_h` within `1...16384`, `src_w * src_h <= 100_000_000`, `rgba_len == src_w * src_h * 4`; compute target dimensions; resize if `(dst_w, dst_h) != (src_w, src_h)`; dispatch encoder or return resized RGBA8 for `KURO_FMT_RGBA_ONLY`; return owned `KuroImgBuffer` (freed via `kuro_img_free_buffer`).

- [ ] **Step 5: Run `cargo test` and verify `arm64` release staticlib builds cleanly without `nasm`**

Run:
```bash
bash scripts/check-image-core.sh
MACOSX_DEPLOYMENT_TARGET=11.0 cargo build --manifest-path shared/image-core/Cargo.toml --release --target aarch64-apple-darwin
ls -lh shared/image-core/target/aarch64-apple-darwin/release/libkuro_image.a
```
Expected: All Rust tests PASS; `libkuro_image.a` built cleanly with zero `nasm` errors.

- [ ] **Step 6: Commit**

```bash
git add shared/image-core
git commit -m "feat(image-core): add mozjpeg, oxipng, exoquant codecs and C ABI"
```

---

### Task 3: Tools Framework Generalization, `ImageProcessorOptions`, Seeding & Rail Drag-Drop

**Files:**
- Modify: `Sources/Tools/ToolModel.swift`
- Modify: `Sources/Tools/ToolRailController.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: Existing `KuroTool`, `ToolRegistry`, `ToolConfigLoader`, `ToolPreferences`, `ToolRailController` in `Sources/Tools/`.
- Produces:
  - `KuroTool` protocol additions (with default implementations in `extension KuroTool`):
    - `var acceptsFileDrops: Bool { get }` (default `false`)
    - `func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor)` (default no-op)
    - `func closeOwnedWindows()` (default no-op)
  - `ImageOutputFormat: String, CaseIterable` (`jpeg`, `png`, `heic`, `tiff`, `bmp`, `gif`, `avif`) + `static func availableFormats() -> [ImageOutputFormat]` (runtime-detects `public.avif` via `CGImageDestinationCopyTypeIdentifiers()`).
  - `ImageProcessorOptions: Equatable` (`defaultFormat: ImageOutputFormat`, `defaultQuality: Int`, `outputSuffix: String`) + `static func parse(_ config: ToolConfig) throws -> ImageProcessorOptions`.
  - `ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(toolsDirectory:defaults:)` using key `"KuroCat.Tools.SeededImageProcessorV1"` and `order: 20`.
  - `ToolPreferences` methods:
    - `imageDefaultFormat(for id: String, fallback: ImageOutputFormat) -> ImageOutputFormat` / `setImageDefaultFormat(_:for:)`
    - `imageDefaultQuality(for id: String, fallback: Int) -> Int` / `setImageDefaultQuality(_:for:)`
    - `imageOutputSuffix(for id: String, fallback: String) -> String` / `setImageOutputSuffix(_:for:)`
    - `var imageWindowPinned: Bool` / `setImageWindowPinned(_:)` (defaults `true`)
  - `ToolRailButton` file-drop destination (`.fileURL`) highlighting on drag enter and forwarding dropped URLs to `tool.handleDroppedFiles(_:from:)`, while keeping the rail visible during drag hover.

- [ ] **Step 1: Write failing tests in `tests/tools/main.swift`**

Add test cases verifying:
1. `ImageProcessorOptions.parse(_:)` parses defaults (`jpeg`, `80`, `"_compressed"`), clamps quality (`0 -> 1`, `999 -> 100`), sanitizes `outputSuffix` (`"../a/b"` -> `"ab"`, max 32 chars, allows `""`), and gracefully falls back invalid/unavailable format strings to `.jpeg`.
2. `ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(toolsDirectory:defaults:)` seeds `image-processor.json` (`type: "imageProcessor"`, `icon: "image"`, `order: 20`) even when `quick-access.json` already exists; sets the one-time `UserDefaults` flag so deleting the file never re-seeds it; skips seeding if another `imageProcessor` JSON already exists.
3. `ToolRegistry.ignoreUnsupportedType("imageProcessor")` silently skips `image-processor.json` with `registry.tools.isEmpty` and `registry.issues.isEmpty` (Review Focus #4).
4. `ToolPreferences` persists and reads `imageDefaultFormat`, `imageDefaultQuality`, `imageOutputSuffix`, and `imageWindowPinned` (default `true`).

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `ImageProcessorOptions` / `ImageOutputFormat` / seeding method)

- [ ] **Step 3: Implement `ToolModel.swift` and `ToolRailController.swift` updates**

- In `Sources/Tools/ToolModel.swift`:
  - Add `import ImageIO` (and add `-framework ImageIO` to `scripts/check-tools.sh`) so `ImageOutputFormat.availableFormats()` can query `CGImageDestinationCopyTypeIdentifiers()`.
  - Add `acceptsFileDrops`, `handleDroppedFiles(_:from:)`, `closeOwnedWindows()` to `KuroTool` + default extension.
  - Add `imageProcessorSeededKey = "KuroCat.Tools.SeededImageProcessorV1"` and `ToolConfigLoader.ensureDefaultImageProcessorIfNeeded(toolsDirectory:defaults:)` mirroring `ensureDefaultStickyNotesIfNeeded` (`id: "image-processor"`, `type: "imageProcessor"`, `title: L("图片处理", "Image Processor", "Обработка изображений")`, `icon: "image"`, `order: 20`).
  - Add `ImageOutputFormat`, `ImageProcessorOptions`, and `ToolPreferences` image override helpers (extending `Overrides` struct with optional dictionaries so existing persisted JSON decodes cleanly with `decodeIfPresent`).
- In `Sources/Tools/ToolRailController.swift`:
  - Add drag-and-drop destination methods (`draggingEntered`, `draggingExited`, `performDragOperation`) on `ToolRailButton` when `acceptsFileDrops == true`, with accent border highlight on hover and callbacks `onDragActiveChanged: ((Bool) -> Void)?` + `onFilesDropped: (([URL]) -> Void)?`.
  - Track `isDragHovering` in `ToolRailController` so `update(cursor:now:)` keeps the rail visible while files are dragged over a drop-accepting button.
  - Call `tool.closeOwnedWindows()` in `contextHideTool(_:)` alongside existing `StickyNotesTool.flushAndCloseAll()`.

- [ ] **Step 4: Run `bash scripts/check-tools.sh` to verify pass**

Run: `bash scripts/check-tools.sh`
Expected: PASS (all existing + new Tools tests pass).

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ToolModel.swift Sources/Tools/ToolRailController.swift tests/tools/main.swift
git commit -m "feat(tools): add imageProcessor config model, seeding, and rail file drops"
```

---

### Task 4: macOS `ImageCodecBridge` & `ImageJobModel` (Queue, Debounce, Batch Export)

**Files:**
- Create: `Sources/Tools/ImageProcessor/ImageCodecBridge.swift`
- Create: `Sources/Tools/ImageProcessor/ImageJobModel.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes:
  - `shared/image-core/include/kuro_image.h` (`kuro_img_compute_dimensions`, `kuro_img_process`, `kuro_img_free_buffer`) under `#if arch(arm64) && KURO_HAS_IMAGE_CORE`
  - `ImageOutputFormat`, `ImageProcessorOptions` from Task 3.
- Produces:
  - `ImageResizeMode` (`.none`, `.pixels`, `.percent`, `.maxEdge`), `ImageResizeFilter` (`.lanczos3`, `.catmullRom`, `.bilinear`, `.nearest`), `ImagePngLevel` (`.fast`, `.standard`, `.max`), `ImageMatteColor` (`r: UInt8`, `g: UInt8`, `b: UInt8`), `ImageProcessSettings: Equatable`.
  - `DecodedImagePayload` (`rgba: Data`, `width: Int`, `height: Int`, `originalBytes: Int`, `sourceFormatLabel: String`, `isAnimated: Bool`, `hasAlpha: Bool`).
  - `ProcessedImageResult` (`data: Data`, `previewImage: CGImage`, `width: Int`, `height: Int`, `format: ImageOutputFormat`).
  - `ImageCodecBridge`:
    - `static let maxDimension = 16384`, `maxPixels = 100_000_000`, `maxFileBytes = 100 * 1024 * 1024`
    - `static func inspectMetadata(from source: ImageInputSource) throws -> ImageItemMetadata` (header-only check + `96×96` thumbnail + bomb guard + `isAnimated`)
    - `static func decodeUprightRGBA(from source: ImageInputSource) throws -> DecodedImagePayload` (normalizes EXIF orientation 1–8 into upright sRGB `RGBA8888`)
    - `static func computeOutputDimensions(srcWidth: Int, srcHeight: Int, settings: ImageProcessSettings) -> (width: Int, height: Int)`
    - `static func process(_ decoded: DecodedImagePayload, settings: ImageProcessSettings) throws -> ProcessedImageResult` (calls Rust `kuro_img_process` for JPEG/PNG/TIFF/BMP/GIF; calls Rust `KURO_FMT_RGBA_ONLY` + `ImageIO` stripped-EXIF encode for HEIC/AVIF; re-decodes `data` into genuine `previewImage`)
    - `static func resolveUniqueOutputURL(directory: URL, sourceName: String, format: ImageOutputFormat, suffix: String, fileExists: (String) -> Bool) -> URL`
  - `ImageQueueItem` (`id: UUID`, `source: ImageInputSource`, `displayName: String`, `metadata: ImageItemMetadata`, `thumbnail: NSImage?`) — holds **no** full RGBA buffer.
  - `ImageJobCoordinator`: manages queue (`items`, `selectedID`, `settings`), active decoded cache (single item only), 150ms debounced preview with monotonic `generation` token, `exportSingle(to:)`, and `exportBatch(toDirectory:progress:completion:)` with max concurrency 2 and `cancelBatch()`.

- [ ] **Step 1: Update `scripts/check-tools.sh` to build `shared/image-core` (`arm64`) and link it when running on `arm64`**

Update `scripts/check-tools.sh` so on `arm64` hosts it builds `shared/image-core` (`cargo build --manifest-path "$ROOT/shared/image-core/Cargo.toml" --release --target aarch64-apple-darwin` or reuses existing up-to-date `libkuro_image.a`), compiles `ImageCodecBridge.swift` & `ImageJobModel.swift` with `-DKURO_HAS_IMAGE_CORE -import-objc-header "$ROOT/shared/image-core/include/kuro_image.h" -framework ImageIO -framework UniformTypeIdentifiers "$IMAGE_CORE_LIB"`.

- [ ] **Step 2: Write failing tests in `tests/tools/main.swift`**

Add end-to-end tests covering all 4 relevant Review Focus items:
1. **EXIF Orientation 6 (90° CW) round-trip (Review Focus #1)**: Create a 40×20 landscape JPEG in memory with `kCGImagePropertyOrientation = 6` (top-left red stripe), decode via `ImageCodecBridge.decodeUprightRGBA` → verify upright dimensions are `20×40` and top-right pixel is red; process to JPEG → verify output `CGImageSource` has `width == 20, height == 40`, orientation missing or `1`, and no EXIF GPS/Make tags.
2. **End-to-end Rust encode & PNG-8 alpha (Review Focus #2)**: Process a 64×64 semi-transparent PNG via `ImageCodecBridge.process` to JPEG (white matte), PNG lossless, and PNG reduce-palette (32 colors, dither on) → verify valid decoded `previewImage`, PNG-8 shrinks size and retains alpha.
3. **Batch collision avoidance & mixed-aspect sizing (Review Focus #3)**: `resolveUniqueOutputURL` returns `a.jpg` when converting `a.png` → JPEG, `a_compressed.png` when `a.png` → PNG, and `a_compressed_1.png` / `a_compressed_2.png` when existing files already occupy the path. Run `exportBatch` on a portrait (`40×80`), landscape (`80×40`), and tiny (`20×16`) image with locked-aspect `Pixels(40, 40)` + `noUpscale = true` → verify output files exist with dimensions `20×40`, `40×20`, `20×16` and original files remain untouched.
4. **Oversized header guard, animated GIF detection, and stale generation cancellation (Review Focus #5)**:
   - Synthetic 2-frame GIF sets `metadata.isAnimated == true` and decodes frame 0 cleanly.
   - Oversized metadata check helper rejects `width = 20000` or `fileBytes = 101 MB` before pixel allocation.
   - Monotonic `generation` guard drops an older completion result when a newer generation has been issued.

- [ ] **Step 3: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `ImageCodecBridge.swift` and `ImageJobModel.swift`)

- [ ] **Step 4: Implement `ImageCodecBridge.swift` and `ImageJobModel.swift`**

- `ImageCodecBridge.swift`:
  - Support `enum ImageInputSource { case file(URL); case memory(Data, filename: String) }`.
  - Pre-decode header validation via `CGImageSourceCopyPropertiesAtIndex` checking file size `<= 100 MB`, `pixelWidth/pixelHeight <= 16384`, `width * height <= 100_000_000`.
  - Orientation-correct decode: apply affine transform for EXIF orientations 1–8 into a canonical `CGColorSpace(name: CGColorSpace.sRGB)` 8-bit straight/premultiplied RGBA bitmap, converting to straight RGBA8888 for Rust FFI.
  - Under `#if arch(arm64) && KURO_HAS_IMAGE_CORE`, bridge `kuro_img_compute_dimensions` and `kuro_img_process`, always freeing returned `KuroImgBuffer` via `defer { kuro_img_free_buffer(...) }`.
  - For HEIC and AVIF (when runtime-available), pass resized RGBA8 from Rust (`KURO_FMT_RGBA_ONLY`) into `CGImageDestinationCreateWithData` with `kCGImageDestinationLossyCompressionQuality` and stripped metadata (no EXIF/GPS dictionaries copied).
  - Re-decode `encodedData` via `CGImageSourceCreateImageAtIndex` to produce genuine `previewImage`.
- `ImageJobModel.swift`:
  - Implement `ImageQueueItem`, `ImageProcessSettings`, `BatchExportSummary`, `ImageJobCoordinator` (serial preview queue with 150ms `DispatchWorkItem` debounce + monotonic `generation: UInt64`; batch export using `DispatchSemaphore(value: 2)` on `.userInitiated` concurrent queue with atomic cancellation flag; `clearAll()` releasing active RGBA cache and queue items).

- [ ] **Step 5: Run `bash scripts/check-tools.sh` to verify pass**

Run: `bash scripts/check-tools.sh`
Expected: PASS (all unit + end-to-end Rust FFI tests pass).

- [ ] **Step 6: Commit**

```bash
git add Sources/Tools/ImageProcessor/ImageCodecBridge.swift Sources/Tools/ImageProcessor/ImageJobModel.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(image-processor): add ImageCodecBridge and ImageJobModel"
```

---

### Task 5: Native Squoosh Split-Compare Canvas & Batch Queue Strip Views

**Files:**
- Create: `Sources/Tools/ImageProcessor/SplitCompareCanvasView.swift`
- Create: `Sources/Tools/ImageProcessor/BatchQueueStripView.swift`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `ImageQueueItem`, `ImageOutputFormat` from Tasks 3–4.
- Produces:
  - `SplitCompareViewport` (pure value struct, testable):
    - `zoom: CGFloat` (clamped `0.1...8.0`), `panOffset: CGPoint`, `dividerFraction: CGFloat` (`0.0...1.0`), `fitMode: Bool`
    - `mutating func setZoom(_ value: CGFloat, around anchor: CGPoint, viewSize: CGSize, imageSize: CGSize)`
    - `func effectiveScale(viewSize: CGSize, imageSize: CGSize) -> CGFloat`
    - `func imageRect(viewSize: CGSize, imageSize: CGSize) -> CGRect`
  - `ImageSizeDeltaFormatter.format(originalBytes: Int, outputBytes: Int, srcSize: (Int, Int), dstSize: (Int, Int), srcFormat: String, dstFormat: ImageOutputFormat) -> (text: String, isSmaller: Bool?)`
  - `SplitCompareCanvasView: NSView`:
    - Properties/methods: `setImages(original: CGImage?, processed: CGImage?)`, `setEmptyState(_ isEmpty: Bool)`, `setLoading(_ loading: Bool)`, `setAnimatedWarning(_ isAnimated: Bool)`, `setComparisonSummary(text: String, isSmaller: Bool?)`, `zoomToFit()`, `zoomToActualSize()`, `currentZoomPercent: Int`
    - Callbacks: `onOpenFilesRequested: (() -> Void)?`, `onFilesDropped: (([URL]) -> Void)?`, `onZoomChanged: ((Int) -> Void)?`
  - `BatchQueueStripView: NSView`:
    - Methods: `update(items: [ImageQueueItem], selectedID: UUID?)`
    - Callbacks: `onSelectItem: ((UUID) -> Void)?`, `onRemoveItem: ((UUID) -> Void)?`, `onAddMore: (() -> Void)?`, `onClearAll: (() -> Void)?`

- [ ] **Step 1: Write failing tests in `tests/tools/main.swift` for `SplitCompareViewport` and `ImageSizeDeltaFormatter`**

```swift
// Test fit scaling, 1:1 scaling, zoom clamping (0.1...8.0), divider clamping (0.0...1.0),
// and size delta formatting (smaller green "-80%", larger amber "+15%", equal "0%").
```

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `SplitCompareViewport` / `ImageSizeDeltaFormatter`)

- [ ] **Step 3: Implement `SplitCompareCanvasView.swift` and `BatchQueueStripView.swift`**

- `SplitCompareCanvasView.swift`:
  - Draws crisp light/dark checkerboard backdrop behind image rect for transparent images.
  - Clips left of `dividerX` to draw `originalImage` and right of `dividerX` to draw `processedImage`, using `interpolationQuality = .none` when `effectiveScale >= 2.0` (pixel inspection) and `.high` when downscaled.
  - Draws subtle vertical split line + circular `◀▶` drag handle (hit-test radius 16 pt); dragging handle updates `dividerFraction` with zero re-encode; dragging elsewhere pans canvas; scroll wheel / magnify gesture zooms smoothly.
  - Displays empty-state centered drop target (`photo.badge.plus` + trilingual prompt, clickable to open files), floating top-left "Original" / top-right "Compressed" pills, optional amber "动图仅处理首帧" badge when `isAnimated == true`, and floating bottom comparison capsule with spinner when re-encoding.
  - Registers `.fileURL` drag destination directly on the canvas so users can drop new images anytime.
- `BatchQueueStripView.swift`:
  - Horizontal `NSScrollView` displaying `60×60` rounded thumbnail tiles with filename tooltip, active accent ring, hover `×` remove button, trailing `+` button, and right-aligned "清空队列" button.

- [ ] **Step 4: Add `SplitCompareCanvasView.swift` and `BatchQueueStripView.swift` to `scripts/check-tools.sh` and run tests**

Run: `bash scripts/check-tools.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ImageProcessor/SplitCompareCanvasView.swift Sources/Tools/ImageProcessor/BatchQueueStripView.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(image-processor): add split-compare canvas and batch queue strip"
```

---

### Task 6: Image Processor Window Controller & `ImageProcessorTool`

**Files:**
- Create: `Sources/Tools/ImageProcessor/ImageProcessorWindowController.swift`
- Create: `Sources/Tools/ImageProcessor/ImageProcessorTool.swift`
- Modify: `scripts/check-tools.sh`
- Test: `tests/tools/main.swift`

**Interfaces:**
- Consumes: `ImageCodecBridge`, `ImageJobCoordinator`, `SplitCompareCanvasView`, `BatchQueueStripView`, `ImageProcessorOptions`, `ToolPreferences`, `KuroTool` from Tasks 3–5.
- Produces:
  - `ImageProcessorWindowController: NSWindowController, NSWindowDelegate`:
    - `init(toolID: String, defaults: ImageProcessorOptions)`
    - `var onToast: ((String) -> Void)?`
    - `var isModalPanelActive: Bool { get }`
    - `func presentWindow()` (activates app, moves to active space, brings window front)
    - `func ingestDroppedURLs(_ urls: [URL])` (expands 1-level directories capped at 200 supported image files, appends to queue, activates latest/first)
    - `func closeAndReleaseMemory()`
  - `ImageProcessorTool: NSObject, KuroTool, KuroToolType` (under `#if arch(arm64) && KURO_HAS_IMAGE_CORE`):
    - `static let typeID = "imageProcessor"`
    - `var onToast: ((String) -> Void)?`
    - `var acceptsFileDrops: Bool { true }`
    - `var isModalPanelActive: Bool { get }`
    - `func activate(from anchor: ToolAnchor)`
    - `func handleDroppedFiles(_ urls: [URL], from anchor: ToolAnchor)`
    - `func closeOwnedWindows()`
  - Helper `ImageInputScanner.expandURLs(_ urls: [URL], maxFiles: Int = 200) -> [URL]` (pure testable file/folder expansion filtering to decodable image extensions).

- [ ] **Step 1: Write failing tests in `tests/tools/main.swift` for `ImageInputScanner` and `ImageProcessorTool`**

Add tests checking:
- `ImageInputScanner.expandURLs` includes supported image extensions (`png`, `jpg`, `jpeg`, `heic`, `webp`, `gif`, `tiff`, `bmp`, `avif`), scans directories 1 level deep only (skips nested subdirectories and non-image files), deduplicates standardized URLs, and caps at `200`.
- `ImageProcessorTool.make(config:)` initializes with parsed defaults + `ToolPreferences` overrides, reports `acceptsFileDrops == true`, and `settingsFolderURL == nil`.

- [ ] **Step 2: Run `bash scripts/check-tools.sh` to verify failure**

Run: `bash scripts/check-tools.sh`
Expected: FAIL (missing `ImageInputScanner` / `ImageProcessorTool`)

- [ ] **Step 3: Implement `ImageProcessorWindowController.swift` and `ImageProcessorTool.swift`**

- `ImageProcessorWindowController.swift`:
  - Window size `880×580`, `minSize = NSSize(width: 720, height: 480)`, `styleMask: [.titled, .closable, .miniaturizable, .resizable]`.
  - Window level: reads `ToolPreferences.shared.imageWindowPinned` (default `true` → `.floating`, `false` → `.normal`; **never** `popUpMenuWindow + 1`); `collectionBehavior = [.moveToActiveSpace]`.
  - Top bar: `+ 添加图片`, `粘贴 ⌘V`, `[适应] [1:1] [缩放%]`, and right-aligned `📌 置顶` toggle button.
  - Right inspector (`256 pt` fixed width, scrollable if vertically tight):
    - Output Format popup (`ImageOutputFormat.availableFormats()`, labeling JPEG as `JPEG (MozJPEG)` and PNG as `PNG (OxiPNG)`).
    - Format-specific controls (dynamically shown/hidden):
      - Quality slider `1...100` + numeric readout (JPEG / HEIC / AVIF).
      - PNG section: Optimization level segmented control (`快速` / `标准` / `极限`), `减少调色板 (PNG-8)` checkbox, Colors popup (`256 / 128 / 64 / 32 / 16`), `抖动` checkbox.
    - Resize section: `调整尺寸` checkbox, Mode segmented control (`像素` / `百分比` / `最大边`), dynamic inputs (`宽 / 🔒 / 高` with single-image live ratio sync, or `百分比` + `[25%][50%][75%]`, or `最大边` + `[1920][1280][1080]`), `不放大原图` checkbox, Filter popup (`Lanczos3` / `Catmull-Rom` / `Bilinear` / `Nearest`).
    - Matte color row (shown for opaque target formats JPEG / BMP): White / Black / `NSColorWell` custom picker.
    - Bottom action bar: `复制图片` (`⌘C`), `保存…` (`⌘S`), and when `items.count >= 2` the primary `全部应用并导出 (N)` button + inline progress bar & Cancel button during batch export.
  - Keyboard shortcuts (`performKeyEquivalent`): `⌘V` paste clipboard URLs or bitmap (`clipboard-YYYYMMDD-HHMMSS.png`), `⌘S` save active image, `⌘C` copy processed image, `⌘O` open files, `⌘0` fit, `⌘1` 1:1.
  - Sets `isModalPanelActive = true` around `NSOpenPanel` / `NSSavePanel` runs; `windowWillClose` calls `coordinator.clearAll()` and clears canvas images immediately.
- `ImageProcessorTool.swift`:
  - Wrapped in `#if arch(arm64) && KURO_HAS_IMAGE_CORE` (while `ImageInputScanner` stays compiled on all arches for tests).
  - Lazily creates one `ImageProcessorWindowController`, wires `onToast`, brings existing window front on re-activation, and feeds dropped URLs directly into `ingestDroppedURLs`.

- [ ] **Step 4: Add new files to `scripts/check-tools.sh` and run tests**

Run: `bash scripts/check-tools.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/Tools/ImageProcessor/ImageProcessorWindowController.swift Sources/Tools/ImageProcessor/ImageProcessorTool.swift scripts/check-tools.sh tests/tools/main.swift
git commit -m "feat(image-processor): add native window controller and KuroTool integration"
```

---

### Task 7: App Wiring, Settings Tab 4 & Menu Bar「🧰 工具」Submenu

**Files:**
- Modify: `Sources/AppDelegate.swift:710-795,988-1125`
- Modify: `Sources/OverlayWindow.swift:1649-1666,2140-2375`

**Interfaces:**
- Consumes: `ImageProcessorTool`, `ImageOutputFormat`, `ToolConfigLoader.ensureDefaultImageProcessorIfNeeded`, `ToolPreferences` image helpers from Tasks 3 & 6.
- Produces:
  - `AppDelegate`:
    - Registers `ImageProcessorTool.self` + seeds default config under `#if arch(arm64) && KURO_HAS_IMAGE_CORE`, else calls `ToolRegistry.shared.ignoreUnsupportedType("imageProcessor")`.
    - Binds `onToast` for `ImageProcessorTool` and checks `isModalPanelActive` in `toolRail.isUIActiveProvider`.
    - Menu bar「🧰 工具」submenu lists active visible tools as clickable launch items at top (`@objc private func launchToolFromMenu(_ sender: NSMenuItem)`), adds「工具设置…」(opens Settings Tab 4), and shows「打开快速访问文件夹」only when at least one `FileMenuTool` exists.
  - `SettingsWindowController` (`Sources/OverlayWindow.swift`):
    - Adds `else if let imageTool = selected as? ImageProcessorTool` branch under `#if arch(arm64) && KURO_HAS_IMAGE_CORE` with Enable switch, Default Output Format popup, Default Quality slider (`1...100`), Default Output Suffix text field, and Global Shortcut recorder (no forced default hotkey).

- [ ] **Step 1: Update `Sources/AppDelegate.swift`**

- In `setupTools()`:
  - Under `#if arch(arm64) && KURO_HAS_IMAGE_CORE`, call `ToolConfigLoader.ensureDefaultImageProcessorIfNeeded()` and `ToolRegistry.shared.register(ImageProcessorTool.self)`.
  - Under `#else`, call `ToolRegistry.shared.ignoreUnsupportedType("imageProcessor")`.
- In `toolRail.isUIActiveProvider`: include check for any `ImageProcessorTool` with `isModalPanelActive == true` (do NOT hide rail merely because the non-modal window is open).
- In `installToolToastHandlers()`: wire `tool.onToast = handler` for `ImageProcessorTool`.
- In `buildMenu()`「🧰 工具」submenu:
  - Prepend active visible tools (`ToolRegistry.shared.activeTools.filter { !ToolPreferences.shared.isHidden($0.id) }`) as clickable `NSMenuItem`s with `ToolIconKey.image(for: tool.iconKey, side: 14)` targeting `launchToolFromMenu(_:)`, followed by a separator (when non-empty).
  - Keep `启用工具`, `重新加载工具`, `打开工具配置文件夹`; add `工具设置…` opening `showSettingsWindow(tab: 3)`; guard `打开快速访问文件夹` on `ToolRegistry.shared.tools.contains { $0 is FileMenuTool }`.

- [ ] **Step 2: Update `Sources/OverlayWindow.swift` Settings Tab 4**

- Add control refs (`imageFormatPopup`, `imageQualitySlider`, `imageQualityLabel`, `imageSuffixField`) cleared in `clearControlRefs()`.
- In `onToggleToolEnabled()` (`OverlayWindow.swift:2712-2720`), when `hidden == true`, call `tool.closeOwnedWindows()` so disabling `ImageProcessorTool` from Settings closes its window and releases memory cleanly.
- Add `#if arch(arm64) && KURO_HAS_IMAGE_CORE` `else if let imageTool = selected as? ImageProcessorTool` section inside the Tools tab:
  - Card 1 (4 rows): `启用` switch, `默认输出格式` popup (`ImageOutputFormat.availableFormats()`), `默认质量` slider (`1...100`) + value label, `默认导出后缀` text field.
  - Card 2 (2 rows): `打开图片处理（全局快捷键）` `ShortcutRecorderView` + status label — **omit** the `恢复默认` button (since `ImageProcessorTool` has no default shortcut, preventing accidental fallback to `⌃⌥M` in `onRestoreDefaultHotkey`).
- Persist changes via `ToolPreferences.shared` and call the existing `notifyToolPreferencesChanged()`.

- [ ] **Step 3: Smoke-build `arm64` slice to verify compilation**

Run:
```bash
MACOSX_DEPLOYMENT_TARGET=11.0 cargo build --manifest-path shared/image-core/Cargo.toml --release --target aarch64-apple-darwin
bash scripts/check-tools.sh
```
Expected: Compiles and tests PASS cleanly.

- [ ] **Step 4: Commit**

```bash
git add Sources/AppDelegate.swift Sources/OverlayWindow.swift
git commit -m "feat(tools): wire ImageProcessorTool into AppDelegate, menu bar, and Settings"
```

---

### Task 8: Universal Build (`build.sh`), CI Workflow, Third-Party Notices, Docs & Full Regression Verification

**Files:**
- Modify: `build.sh`
- Modify: `.github/workflows/build.yml`
- Modify: `THIRD_PARTY_NOTICES.md`
- Modify: `docs/tools-module.md`
- Modify: `docs/PRODUCT_PROGRESS.md`

**Interfaces:**
- Consumes: All files from Tasks 1–7.
- Produces:
  - Updated `build.sh` supporting Universal (`arm64 + x86_64`) with Rust linked **only** into `arm64`, plus `KUROCAT_ARCH_ONLY=arm64` fast local flag.
  - Updated `.github/workflows/build.yml` `build-macos` job building & testing `shared/image-core` and Tools.
  - Complete license notices in `THIRD_PARTY_NOTICES.md` and updated product/user documentation.

- [ ] **Step 1: Update `build.sh`**

- Add the 6 new Swift files under `Sources/Tools/ImageProcessor/` to `SWIFT_SOURCES`.
- Add `-framework ImageIO -framework UniformTypeIdentifiers` to `COMMON_FLAGS`.
- Before compiling `arm64`:
  - Run `MACOSX_DEPLOYMENT_TARGET=11.0 cargo build --manifest-path "$ROOT/shared/image-core/Cargo.toml" --release --target aarch64-apple-darwin`.
  - Compile `arm64` slice with `-DKURO_HAS_IMAGE_CORE -import-objc-header "$ROOT/shared/image-core/include/kuro_image.h" "$ROOT/shared/image-core/target/aarch64-apple-darwin/release/libkuro_image.a"`.
- Compile `x86_64` slice WITHOUT `-DKURO_HAS_IMAGE_CORE`, WITHOUT `-import-objc-header`, and WITHOUT `libkuro_image.a` (unless `KUROCAT_ARCH_ONLY=arm64` is set, in which case copy `arm64` directly for fast dev builds).
- Merge Universal binary via `lipo -create`, `strip -x`, and print `lipo -info`.

- [ ] **Step 2: Update `.github/workflows/build.yml` (`build-macos` job)**

- Ensure Rust toolchain with `aarch64-apple-darwin` target (`dtolnay/rust-toolchain@stable` with `targets: aarch64-apple-darwin`) and Cargo build cache (`actions/cache@v4` for `shared/image-core/target` and `~/.cargo`).
- Add test steps before `./build.sh`:
  - `bash scripts/check-image-core.sh`
  - `bash scripts/check-tools.sh`

- [ ] **Step 3: Update `THIRD_PARTY_NOTICES.md`, `docs/tools-module.md`, and `docs/PRODUCT_PROGRESS.md`**

- `THIRD_PARTY_NOTICES.md`: Document `mozjpeg` / `mozjpeg-sys` (BSD-3-Clause / IJG / Zlib), `oxipng` (MIT), `exoquant` (MIT), `fast_image_resize` (MIT / Apache-2.0), `image` (MIT / Apache-2.0), and design inspiration credit for `GoogleChromeLabs/squoosh` (Apache-2.0, no code copied).
- `docs/tools-module.md`: Document `imageProcessor` JSON schema, default `image-processor.json`, Apple Silicon (`arm64`) requirement, supported formats, split-compare & batch workflows, Settings options, and menu bar entries.
- `docs/PRODUCT_PROGRESS.md`: Record the new Image Processor tool in Section 2 Backlog (macOS `arm64` done; Windows / Linux native UI shell porting tracked as pending) and Section 3 unreleased changelog.

- [ ] **Step 4: Run full mandatory verification suite (per `AGENTS.md` & Review Focus #4)**

Run every check and confirm exit code 0:
```bash
bash scripts/check-rig.sh
bash scripts/check-skins.sh
bash scripts/check-eye-closure.sh
bash scripts/check-image-core.sh
bash scripts/check-tools.sh
c++ -std=c++17 -O2 -I shared tests/skin-format/parse_test.cpp -o /tmp/parse_test && /tmp/parse_test
c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
./build.sh
lipo -info KuroCat.app/Contents/MacOS/KuroCat
nm -arch x86_64 KuroCat.app/Contents/MacOS/KuroCat | grep -c kuro_img_ || true
```
Expected:
- All 7 test scripts/binaries PASS with 0 failures.
- `./build.sh` builds Universal `KuroCat.app` (`lipo -info` shows `x86_64 arm64`).
- `nm -arch x86_64` finds `0` `kuro_img_` symbols (confirming Review Focus #4).

- [ ] **Step 5: Commit**

```bash
git add build.sh .github/workflows/build.yml THIRD_PARTY_NOTICES.md docs/tools-module.md docs/PRODUCT_PROGRESS.md
git commit -m "build(tools): integrate arm64 Rust image-core into Universal build, CI, and docs"
```

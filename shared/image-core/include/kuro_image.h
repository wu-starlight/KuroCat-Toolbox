/*
 * kuro_image.h — stable C ABI for the KuroCat shared image-processing engine.
 *
 * The Rust `kuro_image` static library is linked into the macOS `arm64` slice
 * (and later into the Windows / Linux shells). Everything here is plain C,
 * exception-free and panic-safe: invalid arguments return a `KuroImgStatus`
 * error instead of throwing or crashing.
 *
 * Memory ownership:
 *   - Buffers returned by image-core are allocated by Rust's global allocator
 *     and must be released with `kuro_img_free_buffer()`; never `free()` them.
 *   - Do not call `kuro_img_free_buffer()` twice on the same buffer.
 */

#ifndef KURO_IMAGE_H
#define KURO_IMAGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Result codes returned by all image-core entry points.
typedef enum KuroImgStatus {
    KURO_IMG_OK = 0,
    KURO_IMG_ERR_INVALID_ARG = 1,
    KURO_IMG_ERR_DECODE = 2,
    KURO_IMG_ERR_ENCODE = 3,
    KURO_IMG_ERR_RESIZE = 4,
    KURO_IMG_ERR_LIMIT = 5,
    KURO_IMG_ERR_INTERNAL = 6,
} KuroImgStatus;

/// How the output size is derived from the source size.
typedef enum KuroResizeMode {
    KURO_RESIZE_NONE = 0,    ///< Keep the source dimensions.
    KURO_RESIZE_PIXELS = 1,  ///< Target pixel size / bounding box.
    KURO_RESIZE_PERCENT = 2, ///< Scale by `scale_percent` (1...400).
    KURO_RESIZE_MAX_EDGE = 3,///< Scale so the longest edge equals `max_edge`.
} KuroResizeMode;

/// Sampling filter used when resizing RGBA8 data.
typedef enum KuroResizeFilter {
    KURO_FILTER_LANCZOS3 = 0,
    KURO_FILTER_CATMULL_ROM = 1,
    KURO_FILTER_BILINEAR = 2,
    KURO_FILTER_NEAREST = 3,
} KuroResizeFilter;

/// Resize parameters. Mirrors `KuroResizeParams` in `src/lib.rs`.
typedef struct KuroResizeParams {
    uint32_t mode;           ///< A `KuroResizeMode` value.
    uint32_t target_width;   ///< `KURO_RESIZE_PIXELS` target width.
    uint32_t target_height;  ///< `KURO_RESIZE_PIXELS` target height.
    uint32_t scale_percent;  ///< `KURO_RESIZE_PERCENT` percentage (1...400).
    uint32_t max_edge;       ///< `KURO_RESIZE_MAX_EDGE` longest edge in px.
    uint8_t lock_aspect;     ///< Non-zero to preserve the source aspect ratio.
    uint8_t no_upscale;      ///< Non-zero to never enlarge the source.
    uint32_t filter;         ///< A `KuroResizeFilter` value.
} KuroResizeParams;

/// Output format produced by `kuro_img_process`.
typedef enum KuroImageFormat {
    KURO_FMT_JPEG = 0,      ///< MozJPEG (progressive), RGB scanlines.
    KURO_FMT_PNG = 1,       ///< OxiPNG lossless, or PNG-8 via ExoQuant.
    KURO_FMT_TIFF = 2,      ///< RGBA TIFF via the `image` crate.
    KURO_FMT_BMP = 3,       ///< RGB BMP (transparency flattened on matte).
    KURO_FMT_GIF = 4,       ///< GIF via the `image` crate.
    KURO_FMT_RGBA_ONLY = 5, ///< Raw resized RGBA8, for HEIC / AVIF hand-off.
    KURO_FMT_WEBP = 6,      ///< WebP via statically linked libwebp (lossy or lossless).
} KuroImageFormat;

/// OxiPNG optimization level used for PNG output.
typedef enum KuroPngLevel {
    KURO_PNG_FAST = 0,     ///< OxiPNG preset 1 (fast).
    KURO_PNG_STANDARD = 1, ///< OxiPNG preset 2 (balanced, default).
    KURO_PNG_MAX = 2,      ///< OxiPNG preset 4 (max compression).
} KuroPngLevel;

/// Owned buffer returned by image-core. `data` may be NULL when empty.
typedef struct KuroImgBuffer {
    uint8_t *data;
    size_t len;
    size_t cap;
    uint32_t width;
    uint32_t height;
} KuroImgBuffer;

/// Options for `kuro_img_process`.
///
/// Mirrors `KuroProcessOptions` in `src/lib.rs`; field order and types are
/// load-bearing for the C ABI.
typedef struct KuroProcessOptions {
    uint32_t format;            ///< A `KuroImageFormat` value.
    uint8_t quality;            ///< JPEG / WebP lossy quality, clamped to 1...100.
    uint32_t png_level;         ///< A `KuroPngLevel` value.
    uint8_t png_reduce_palette; ///< Non-zero quantizes PNG to an 8-bit palette.
    uint16_t png_max_colors;    ///< Palette size for PNG-8, clamped to 2...256.
    uint8_t png_dither;         ///< Non-zero enables Floyd-Steinberg dithering.
    uint8_t matte_r;            ///< Opaque matte red for JPEG / BMP flattening.
    uint8_t matte_g;            ///< Opaque matte green.
    uint8_t matte_b;            ///< Opaque matte blue.
    uint8_t webp_lossless;      ///< Non-zero encodes WebP losslessly (ignores quality).
    uint8_t rotate_quarter_turns; ///< Clockwise rotation: 0, 1, 2 or 3 quarter turns, applied before `resize`.
    KuroResizeParams resize;    ///< Optional resize applied after rotation, before encoding.
} KuroProcessOptions;

/// Compute the destination size for `src_w × src_h`.
///
/// Source dimensions are validated against `0` and `16384`; results are
/// clamped to `1...16384` px. Returns `KURO_IMG_OK` on success and writes the
/// computed dimensions to `out_w` / `out_h`.
///
/// `params`, `out_w` and `out_h` must be non-NULL.
KuroImgStatus kuro_img_compute_dimensions(uint32_t src_w,
                                          uint32_t src_h,
                                          const KuroResizeParams *params,
                                          uint32_t *out_w,
                                          uint32_t *out_h);

/// Resize (optional), flatten / quantize and encode RGBA8 input in one call.
///
/// Validation: all pointers must be non-NULL; `src_w` / `src_h` must be in
/// `1...16384`; `src_w * src_h` must be `<= 100000000`; and `rgba_len` must
/// equal `src_w * src_h * 4`.
///
/// On success, `out_buf` receives the encoded bytes (or `dst_w * dst_h * 4`
/// raw RGBA8 bytes for `KURO_FMT_RGBA_ONLY`) plus the destination dimensions;
/// `out_err` stays empty.
///
/// On failure, a non-OK `KuroImgStatus` is returned and `out_err` receives an
/// owned UTF-8 error message. Both buffers must be released with
/// `kuro_img_free_buffer()`; never `free()` them.
KuroImgStatus kuro_img_process(const uint8_t *rgba_ptr,
                               size_t rgba_len,
                               uint32_t src_w,
                               uint32_t src_h,
                               const KuroProcessOptions *options,
                               KuroImgBuffer *out_buf,
                               KuroImgBuffer *out_err);

/// Release a buffer previously returned by image-core.
///
/// Passing a buffer with a NULL `data` pointer is a no-op. The buffer must not
/// be used or freed again after this call.
void kuro_img_free_buffer(KuroImgBuffer buf);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* KURO_IMAGE_H */

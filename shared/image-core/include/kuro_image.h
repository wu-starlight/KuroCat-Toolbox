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

/// Owned buffer returned by image-core. `data` may be NULL when empty.
typedef struct KuroImgBuffer {
    uint8_t *data;
    size_t len;
    size_t cap;
    uint32_t width;
    uint32_t height;
} KuroImgBuffer;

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

/// Release a buffer previously returned by image-core.
///
/// Passing a buffer with a NULL `data` pointer is a no-op. The buffer must not
/// be used or freed again after this call.
void kuro_img_free_buffer(KuroImgBuffer buf);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* KURO_IMAGE_H */

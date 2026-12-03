//! Resize dimension math and premultiplied-alpha SIMD resampling.
//!
//! Dimension semantics mirror the Squoosh-style UI modes exposed through
//! `KuroResizeMode` in `kuro_image.h`:
//!
//! * `Pixels` — fit inside a `target_width × target_height` bounding box when
//!   `lock_aspect` is set, otherwise use the exact target size.
//! * `Percent` — scale both axes by `scale_percent` (`1..=400`).
//! * `MaxEdge` — scale so the longer edge equals `max_edge`.
//! * `None` — keep the source size.
//!
//! Both `Pixels` and `MaxEdge` honour `no_upscale`. Outputs are always clamped
//! to `1..=16384` px per axis.

/// Stable status codes shared with the C ABI (`KuroImgStatus`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum Status {
    Ok = 0,
    InvalidArg = 1,
    Decode = 2,
    Encode = 3,
    Resize = 4,
    Limit = 5,
    Internal = 6,
}

/// Resize mode mirrored by `KuroResizeMode`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum ResizeMode {
    None = 0,
    Pixels = 1,
    Percent = 2,
    MaxEdge = 3,
}

/// Sampling filter mirrored by `KuroResizeFilter`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum ResizeFilter {
    Lanczos3 = 0,
    CatmullRom = 1,
    Bilinear = 2,
    Nearest = 3,
}

/// Per-job resize parameters mirrored by `KuroResizeParams`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ResizeParams {
    pub mode: ResizeMode,
    pub target_width: u32,
    pub target_height: u32,
    pub scale_percent: u32,
    pub max_edge: u32,
    pub lock_aspect: bool,
    pub no_upscale: bool,
    pub filter: ResizeFilter,
}

impl ResizeParams {
    /// No resizing; dimensions are returned unchanged.
    pub fn none() -> Self {
        Self {
            mode: ResizeMode::None,
            target_width: 0,
            target_height: 0,
            scale_percent: 100,
            max_edge: 0,
            lock_aspect: false,
            no_upscale: false,
            filter: ResizeFilter::Lanczos3,
        }
    }

    /// Exact / bounding-box pixel resize.
    pub fn pixels(
        target_width: u32,
        target_height: u32,
        lock_aspect: bool,
        no_upscale: bool,
    ) -> Self {
        Self {
            mode: ResizeMode::Pixels,
            target_width,
            target_height,
            scale_percent: 100,
            max_edge: 0,
            lock_aspect,
            no_upscale,
            filter: ResizeFilter::Lanczos3,
        }
    }

    /// Percentage resize (`1..=400`).
    pub fn percent(scale_percent: u32) -> Self {
        Self {
            mode: ResizeMode::Percent,
            target_width: 0,
            target_height: 0,
            scale_percent,
            max_edge: 0,
            lock_aspect: true,
            no_upscale: false,
            filter: ResizeFilter::Lanczos3,
        }
    }

    /// Longest-edge resize.
    pub fn max_edge(max_edge: u32, no_upscale: bool) -> Self {
        Self {
            mode: ResizeMode::MaxEdge,
            target_width: 0,
            target_height: 0,
            scale_percent: 100,
            max_edge,
            lock_aspect: true,
            no_upscale,
            filter: ResizeFilter::Lanczos3,
        }
    }
}

pub const MAX_DIMENSION: u32 = 16_384;

const MIN_PERCENT: u32 = 1;
const MAX_PERCENT: u32 = 400;

#[inline]
fn clamp_dimension(value: u32) -> u32 {
    value.clamp(1, MAX_DIMENSION)
}

#[inline]
fn scaled_dimension(src: u32, scale: f64) -> u32 {
    let scaled = (src as f64 * scale).round();
    // `f64 as u32` saturates, but be explicit about the legal range.
    clamp_dimension(scaled as u32)
}

/// Compute the destination size for `src_w × src_h` under `params`.
///
/// Source dimensions must be in `1..=16384`; all results are clamped to the
/// same range. `Percent` is accepted in `1..=400`.
pub fn compute_dimensions(
    src_w: u32,
    src_h: u32,
    params: &ResizeParams,
) -> Result<(u32, u32), Status> {
    if src_w == 0 || src_h == 0 || src_w > MAX_DIMENSION || src_h > MAX_DIMENSION {
        return Err(Status::InvalidArg);
    }

    let (out_w, out_h) = match params.mode {
        ResizeMode::None => (src_w, src_h),
        ResizeMode::Pixels => {
            if params.lock_aspect {
                let mut scale = (params.target_width as f64 / src_w as f64)
                    .min(params.target_height as f64 / src_h as f64);
                if params.no_upscale {
                    scale = scale.min(1.0);
                }
                (
                    scaled_dimension(src_w, scale),
                    scaled_dimension(src_h, scale),
                )
            } else {
                (
                    clamp_dimension(params.target_width),
                    clamp_dimension(params.target_height),
                )
            }
        }
        ResizeMode::Percent => {
            if !(MIN_PERCENT..=MAX_PERCENT).contains(&params.scale_percent) {
                return Err(Status::InvalidArg);
            }
            let scale = params.scale_percent as f64 / 100.0;
            (
                scaled_dimension(src_w, scale),
                scaled_dimension(src_h, scale),
            )
        }
        ResizeMode::MaxEdge => {
            let longest = src_w.max(src_h) as f64;
            let mut scale = params.max_edge as f64 / longest;
            if params.no_upscale {
                scale = scale.min(1.0);
            }
            (
                scaled_dimension(src_w, scale),
                scaled_dimension(src_h, scale),
            )
        }
    };

    Ok((clamp_dimension(out_w), clamp_dimension(out_h)))
}

/// Rotate an RGBA8 (`R G B A`, straight alpha) buffer clockwise by
/// `turns * 90°`. `turns` must be `0...=3`; the returned dimensions are swapped
/// for odd turns.
pub fn rotate_rgba8(
    src: &[u8],
    src_w: u32,
    src_h: u32,
    turns: u8,
) -> Result<(Vec<u8>, u32, u32), Status> {
    if turns > 3 || src_w == 0 || src_h == 0 || src_w > MAX_DIMENSION || src_h > MAX_DIMENSION {
        return Err(Status::InvalidArg);
    }
    let expected_len = (src_w as usize)
        .checked_mul(src_h as usize)
        .and_then(|px| px.checked_mul(4))
        .ok_or(Status::Limit)?;
    if src.len() < expected_len {
        return Err(Status::InvalidArg);
    }

    let turns = turns & 3;
    if turns == 0 {
        return Ok((src[..expected_len].to_vec(), src_w, src_h));
    }

    let (dst_w, dst_h) = if turns == 2 {
        (src_w, src_h)
    } else {
        (src_h, src_w)
    };
    let mut dst = vec![0u8; expected_len];
    let (w, h) = (src_w as usize, src_h as usize);
    let stride = dst_w as usize;

    for sy in 0..h {
        for sx in 0..w {
            let (dx, dy) = match turns {
                // Clockwise 90°: top-left -> top-right.
                1 => (h - 1 - sy, sx),
                // 180°.
                2 => (w - 1 - sx, h - 1 - sy),
                // Clockwise 270° (= counter-clockwise 90°): top-left -> bottom-left.
                _ => (sy, w - 1 - sx),
            };
            let src_offset = (sy * w + sx) * 4;
            let dst_offset = (dy * stride + dx) * 4;
            dst[dst_offset..dst_offset + 4].copy_from_slice(&src[src_offset..src_offset + 4]);
        }
    }

    Ok((dst, dst_w, dst_h))
}

fn resize_algorithm(filter: ResizeFilter) -> fast_image_resize::ResizeAlg {
    use fast_image_resize::{FilterType, ResizeAlg};

    match filter {
        ResizeFilter::Lanczos3 => ResizeAlg::Convolution(FilterType::Lanczos3),
        ResizeFilter::CatmullRom => ResizeAlg::Convolution(FilterType::CatmullRom),
        ResizeFilter::Bilinear => ResizeAlg::Convolution(FilterType::Bilinear),
        ResizeFilter::Nearest => ResizeAlg::Nearest,
    }
}

/// Resize an RGBA8 (`R G B A`, 8 bits per channel, straight alpha) buffer.
///
/// Colors are premultiplied by alpha before resampling and unpremultiplied
/// afterwards, so transparent pixels cannot bleed dark fringes into
/// semi-transparent edges. `fast_image_resize` can do this internally; we do it
/// explicitly to match the design and disable its own alpha handling to avoid
/// double-premultiplying.
pub fn resize_rgba8(
    src: &[u8],
    src_w: u32,
    src_h: u32,
    dst_w: u32,
    dst_h: u32,
    filter: ResizeFilter,
) -> Result<Vec<u8>, Status> {
    if src_w == 0
        || src_h == 0
        || dst_w == 0
        || dst_h == 0
        || src_w > MAX_DIMENSION
        || src_h > MAX_DIMENSION
        || dst_w > MAX_DIMENSION
        || dst_h > MAX_DIMENSION
    {
        return Err(Status::InvalidArg);
    }

    let expected_len = (src_w as usize)
        .checked_mul(src_h as usize)
        .and_then(|px| px.checked_mul(4))
        .ok_or(Status::Limit)?;
    if src.len() < expected_len {
        return Err(Status::InvalidArg);
    }

    use fast_image_resize::images::Image;
    use fast_image_resize::{MulDiv, PixelType, ResizeOptions, Resizer};

    let mut src_image =
        Image::from_vec_u8(src_w, src_h, src[..expected_len].to_vec(), PixelType::U8x4)
            .map_err(|_| Status::Resize)?;

    let mul_div = MulDiv::new();
    mul_div
        .multiply_alpha_inplace(&mut src_image)
        .map_err(|_| Status::Resize)?;

    let mut dst_image = Image::new(dst_w, dst_h, PixelType::U8x4);
    let options = ResizeOptions::new()
        .resize_alg(resize_algorithm(filter))
        // Alpha is already premultiplied above; letting the resizer do it too
        // would square the alpha contribution and darken edges.
        .use_alpha(false);

    let mut resizer = Resizer::new();
    resizer
        .resize(&src_image, &mut dst_image, &options)
        .map_err(|_| Status::Resize)?;
    mul_div
        .divide_alpha_inplace(&mut dst_image)
        .map_err(|_| Status::Resize)?;

    Ok(dst_image.into_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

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
        assert_eq!(
            compute_dimensions(1000, 1000, &unlocked).unwrap(),
            (500, 300)
        );
        let pct = ResizeParams::percent(50);
        assert_eq!(compute_dimensions(1001, 500, &pct).unwrap(), (501, 250));
        let max_edge = ResizeParams::max_edge(1280, true);
        assert_eq!(
            compute_dimensions(2560, 1280, &max_edge).unwrap(),
            (1280, 640)
        );
        assert_eq!(compute_dimensions(800, 600, &max_edge).unwrap(), (800, 600));
        let huge = ResizeParams::pixels(99999, 100, false, false);
        assert_eq!(compute_dimensions(100, 100, &huge).unwrap(), (16384, 100));
    }

    #[test]
    fn test_rotate_quarter_turns_swaps_dimensions_and_pixels() {
        // 3x2 with distinct colors: row 0 = A B C, row 1 = D E F.
        let colors: [[u8; 4]; 6] = [
            [10, 0, 0, 255],
            [20, 0, 0, 255],
            [30, 0, 0, 255],
            [40, 0, 0, 255],
            [50, 0, 0, 255],
            [60, 0, 0, 255],
        ];
        let src: Vec<u8> = colors.iter().flatten().copied().collect();

        let (cw, w, h) = rotate_rgba8(&src, 3, 2, 1).unwrap();
        assert_eq!((w, h), (2, 3));
        // Clockwise: A lands top-right, C bottom-right.
        assert_eq!(&cw[0..4], &[40, 0, 0, 255]);
        assert_eq!(&cw[4..8], &[10, 0, 0, 255]);
        assert_eq!(&cw[16..20], &[60, 0, 0, 255]);

        let (half, w, h) = rotate_rgba8(&src, 3, 2, 2).unwrap();
        assert_eq!((w, h), (3, 2));
        assert_eq!(&half[0..4], &[60, 0, 0, 255]);

        let (ccw, w, h) = rotate_rgba8(&src, 3, 2, 3).unwrap();
        assert_eq!((w, h), (2, 3));
        assert_eq!(&ccw[0..4], &[30, 0, 0, 255]);
        assert_eq!(&ccw[16..20], &[10, 0, 0, 255]);

        assert!(rotate_rgba8(&src, 3, 2, 4).is_err(), "turns above 3 are rejected");
        assert!(rotate_rgba8(&src, 3, 2, 5).is_err());
        let (identity, w, h) = rotate_rgba8(&src, 3, 2, 0).unwrap();
        assert_eq!((w, h), (3, 2));
        assert_eq!(identity, src);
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
                assert!(
                    px[0] >= 240 && px[1] >= 240 && px[2] >= 240,
                    "dark halo detected: {:?}",
                    px
                );
            }
        }
    }
}

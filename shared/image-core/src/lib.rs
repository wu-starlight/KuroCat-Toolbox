//! KuroCat image-core: cross-platform image processing engine (Rust).
//!
//! This crate is compiled as both a `staticlib` (linked by the macOS `arm64`
//! slice, and later by Windows / Linux shells) and an `rlib` (for unit tests).
//! All C ABI entry points are panic-safe: they validate pointers and wrap the
//! implementation in `catch_unwind`.

pub mod encode;
pub mod naming;
pub mod quantize;
pub mod resize;

use std::borrow::Cow;
use std::panic::{catch_unwind, AssertUnwindSafe};

use encode::{ImageFormat, PngLevel};
use resize::{ResizeFilter, ResizeMode, ResizeParams, Status};

/// C mirror of [`resize::ResizeParams`]. Field order and types match
/// `KuroResizeParams` in `include/kuro_image.h`.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct KuroResizeParams {
    pub mode: u32,
    pub target_width: u32,
    pub target_height: u32,
    pub scale_percent: u32,
    pub max_edge: u32,
    pub lock_aspect: u8,
    pub no_upscale: u8,
    pub filter: u32,
}

impl KuroResizeParams {
    fn into_resize_params(self) -> Result<ResizeParams, Status> {
        let mode = match self.mode {
            0 => ResizeMode::None,
            1 => ResizeMode::Pixels,
            2 => ResizeMode::Percent,
            3 => ResizeMode::MaxEdge,
            _ => return Err(Status::InvalidArg),
        };
        let filter = match self.filter {
            0 => ResizeFilter::Lanczos3,
            1 => ResizeFilter::CatmullRom,
            2 => ResizeFilter::Bilinear,
            3 => ResizeFilter::Nearest,
            _ => return Err(Status::InvalidArg),
        };
        Ok(ResizeParams {
            mode,
            target_width: self.target_width,
            target_height: self.target_height,
            scale_percent: self.scale_percent,
            max_edge: self.max_edge,
            lock_aspect: self.lock_aspect != 0,
            no_upscale: self.no_upscale != 0,
            filter,
        })
    }
}

/// C mirror of `KuroImgBuffer` in `include/kuro_image.h`.
///
/// Buffers are allocated by Rust using its global allocator. Call
/// [`kuro_img_free_buffer`] to release them; never free the `data` pointer with
/// `free()`.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct KuroImgBuffer {
    pub data: *mut u8,
    pub len: usize,
    pub cap: usize,
    pub width: u32,
    pub height: u32,
}

/// C mirror of `KuroProcessOptions` in `include/kuro_image.h`.
///
/// `format` is a `KuroImageFormat` value and `png_level` a `KuroPngLevel`
/// value. `quality` only applies to JPEG. `matte_*` is the opaque background
/// used to flatten transparency for JPEG / BMP.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct KuroProcessOptions {
    pub format: u32,
    pub quality: u8,
    pub png_level: u32,
    pub png_reduce_palette: u8,
    pub png_max_colors: u16,
    pub png_dither: u8,
    pub matte_r: u8,
    pub matte_g: u8,
    pub matte_b: u8,
    pub webp_lossless: u8,
    pub rotate_quarter_turns: u8,
    pub resize: KuroResizeParams,
}

/// `KuroImageFormat` values accepted by [`kuro_img_process`].
const FMT_JPEG: u32 = 0;
const FMT_PNG: u32 = 1;
const FMT_TIFF: u32 = 2;
const FMT_BMP: u32 = 3;
const FMT_GIF: u32 = 4;
const FMT_RGBA_ONLY: u32 = 5;
const FMT_WEBP: u32 = 6;

/// Aggregate pixel limit shared with the Swift shell (100 MP).
const MAX_TOTAL_PIXELS: u64 = 100_000_000;

/// Compute destination dimensions.
///
/// # Safety
/// `params`, `out_w` and `out_h` must be non-null and valid for the duration of
/// the call.
#[no_mangle]
pub unsafe extern "C" fn kuro_img_compute_dimensions(
    src_w: u32,
    src_h: u32,
    params: *const KuroResizeParams,
    out_w: *mut u32,
    out_h: *mut u32,
) -> u32 {
    if params.is_null() || out_w.is_null() || out_h.is_null() {
        return Status::InvalidArg as u32;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let params = *unsafe { &*params };
        let params = params.into_resize_params()?;
        let (width, height) = resize::compute_dimensions(src_w, src_h, &params)?;
        unsafe {
            *out_w = width;
            *out_h = height;
        }
        Ok::<(), Status>(())
    }));

    match result {
        Ok(Ok(())) => Status::Ok as u32,
        Ok(Err(status)) => status as u32,
        Err(_) => Status::Internal as u32,
    }
}

/// Resize (optional), flatten / quantize and encode RGBA8 input in one call.
///
/// Validation order matches the Swift shell's assumptions:
/// pointers → dimension range → total-pixel limit → `rgba_len` equality.
/// On any error a non-OK [`Status`] is returned and `out_err` receives an owned
/// UTF-8 message buffer (free it with [`kuro_img_free_buffer`]).
///
/// # Safety
/// All pointers must be valid for the duration of the call. `rgba_ptr` must
/// point to `rgba_len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn kuro_img_process(
    rgba_ptr: *const u8,
    rgba_len: usize,
    src_w: u32,
    src_h: u32,
    options: *const KuroProcessOptions,
    out_buf: *mut KuroImgBuffer,
    out_err: *mut KuroImgBuffer,
) -> u32 {
    if out_buf.is_null() || out_err.is_null() {
        if !out_buf.is_null() {
            unsafe {
                *out_buf = empty_buffer();
            }
        }
        if !out_err.is_null() {
            unsafe {
                *out_err =
                    buffer_from_vec(b"out_buf and out_err must both be non-null".to_vec(), 0, 0);
            }
        }
        return Status::InvalidArg as u32;
    }

    unsafe {
        *out_buf = empty_buffer();
        *out_err = empty_buffer();
    }

    if rgba_ptr.is_null() {
        return fail(out_err, Status::InvalidArg, "rgba_ptr is null");
    }
    if options.is_null() {
        return fail(out_err, Status::InvalidArg, "options is null");
    }
    if src_w == 0 || src_h == 0 || src_w > resize::MAX_DIMENSION || src_h > resize::MAX_DIMENSION {
        return fail(
            out_err,
            Status::InvalidArg,
            &format!(
                "source dimensions {src_w}x{src_h} must be in 1..={}",
                resize::MAX_DIMENSION
            ),
        );
    }

    let total_pixels = src_w as u64 * src_h as u64;
    if total_pixels > MAX_TOTAL_PIXELS {
        return fail(
            out_err,
            Status::Limit,
            &format!("image has {total_pixels} pixels; limit is {MAX_TOTAL_PIXELS}"),
        );
    }
    let expected_len = (total_pixels as usize) * 4;
    if rgba_len != expected_len {
        return fail(
            out_err,
            Status::InvalidArg,
            &format!("rgba_len {rgba_len} does not equal src_w * src_h * 4 ({expected_len})"),
        );
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let rgba = unsafe { std::slice::from_raw_parts(rgba_ptr, rgba_len) };
        let options = unsafe { &*options };
        process_rgba(rgba, src_w, src_h, options)
    }));

    match result {
        Ok(Ok((bytes, width, height))) => {
            unsafe {
                *out_buf = buffer_from_vec(bytes, width, height);
            }
            Status::Ok as u32
        }
        Ok(Err((status, message))) => fail(out_err, status, &message),
        Err(_) => fail(out_err, Status::Internal, "panic while processing image"),
    }
}

/// Bytes returned by a successful [`kuro_img_process`] call.
type ProcessOutput = (Vec<u8>, u32, u32);

fn process_rgba(
    rgba: &[u8],
    src_w: u32,
    src_h: u32,
    options: &KuroProcessOptions,
) -> Result<ProcessOutput, (Status, String)> {
    let png_level = PngLevel::from_u32(options.png_level).ok_or_else(|| {
        (
            Status::InvalidArg,
            format!("invalid png_level {}", options.png_level),
        )
    })?;
    if options.format > FMT_WEBP {
        return Err((
            Status::InvalidArg,
            format!("invalid output format {}", options.format),
        ));
    }
    if options.rotate_quarter_turns > 3 {
        return Err((
            Status::InvalidArg,
            format!(
                "invalid rotate_quarter_turns {} (expected 0...3)",
                options.rotate_quarter_turns
            ),
        ));
    }

    // Rotation happens before resizing so 90° / 270° turns swap the size the
    // resize math and the caller's dimension fields operate on.
    let (rotated, rotated_w, rotated_h): (Cow<'_, [u8]>, u32, u32) =
        if options.rotate_quarter_turns == 0 {
            (Cow::Borrowed(rgba), src_w, src_h)
        } else {
            let (bytes, width, height) =
                resize::rotate_rgba8(rgba, src_w, src_h, options.rotate_quarter_turns)
                    .map_err(|status| (status, "rotate failed".to_string()))?;
            (Cow::Owned(bytes), width, height)
        };

    let resize_params = options
        .resize
        .into_resize_params()
        .map_err(|status| (status, "invalid resize parameters".to_string()))?;
    let (dst_w, dst_h) = resize::compute_dimensions(rotated_w, rotated_h, &resize_params)
        .map_err(|status| (status, "invalid resize dimensions".to_string()))?;

    let resized: Cow<'_, [u8]> = if (dst_w, dst_h) == (rotated_w, rotated_h) {
        rotated
    } else {
        Cow::Owned(
            resize::resize_rgba8(
                &rotated,
                rotated_w,
                rotated_h,
                dst_w,
                dst_h,
                resize_params.filter,
            )
            .map_err(|status| (status, "resize failed".to_string()))?,
        )
    };

    let matte = [options.matte_r, options.matte_g, options.matte_b];
    let bytes = match options.format {
        FMT_JPEG => {
            let rgb = encode::flatten_rgba_to_rgb(&resized, matte);
            encode::encode_mozjpeg(&rgb, dst_w, dst_h, options.quality)
                .map_err(|message| (Status::Encode, message))?
        }
        FMT_PNG => {
            if options.png_reduce_palette != 0 {
                quantize::encode_png8_exoquant(
                    &resized,
                    dst_w,
                    dst_h,
                    options.png_max_colors,
                    options.png_dither != 0,
                    png_level,
                )
                .map_err(|message| (Status::Encode, message))?
            } else {
                encode::encode_png_lossless(&resized, dst_w, dst_h, png_level)
                    .map_err(|message| (Status::Encode, message))?
            }
        }
        FMT_TIFF => encode::encode_image_crate(&resized, dst_w, dst_h, ImageFormat::Tiff, matte)
            .map_err(|message| (Status::Encode, message))?,
        FMT_BMP => encode::encode_image_crate(&resized, dst_w, dst_h, ImageFormat::Bmp, matte)
            .map_err(|message| (Status::Encode, message))?,
        FMT_GIF => encode::encode_image_crate(&resized, dst_w, dst_h, ImageFormat::Gif, matte)
            .map_err(|message| (Status::Encode, message))?,
        FMT_WEBP => encode::encode_webp(
            &resized,
            dst_w,
            dst_h,
            options.quality,
            options.webp_lossless != 0,
        )
        .map_err(|message| (Status::Encode, message))?,
        FMT_RGBA_ONLY => resized.into_owned(),
        _ => unreachable!("format validated above"),
    };

    Ok((bytes, dst_w, dst_h))
}

fn empty_buffer() -> KuroImgBuffer {
    KuroImgBuffer {
        data: std::ptr::null_mut(),
        len: 0,
        cap: 0,
        width: 0,
        height: 0,
    }
}

/// Hand ownership of `data` to the caller as a [`KuroImgBuffer`].
fn buffer_from_vec(mut data: Vec<u8>, width: u32, height: u32) -> KuroImgBuffer {
    let buffer = KuroImgBuffer {
        data: data.as_mut_ptr(),
        len: data.len(),
        cap: data.capacity(),
        width,
        height,
    };
    std::mem::forget(data);
    buffer
}

/// Populate `out_err` with an owned message and return `status`.
fn fail(out_err: *mut KuroImgBuffer, status: Status, message: &str) -> u32 {
    unsafe {
        *out_err = buffer_from_vec(message.as_bytes().to_vec(), 0, 0);
    }
    status as u32
}

/// Release a buffer previously allocated by this crate.
///
/// # Safety
/// `buf.data` must either be null or have been returned by an image-core API
/// with the same `len` and `cap`, and must not be freed twice.
#[no_mangle]
pub unsafe extern "C" fn kuro_img_free_buffer(buf: KuroImgBuffer) {
    if buf.data.is_null() || buf.cap == 0 || buf.cap < buf.len {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        drop(unsafe { Vec::from_raw_parts(buf.data, buf.len, buf.cap) });
    }));
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::GenericImageView;

    fn params_for(mode: u32, scale_percent: u32) -> KuroResizeParams {
        KuroResizeParams {
            mode,
            target_width: 0,
            target_height: 0,
            scale_percent,
            max_edge: 0,
            lock_aspect: 1,
            no_upscale: 1,
            filter: 0,
        }
    }

    #[test]
    fn abi_compute_dimensions_validates_pointers_and_computes() {
        let params = params_for(2, 50);
        let mut out_w = 0u32;
        let mut out_h = 0u32;

        let status =
            unsafe { kuro_img_compute_dimensions(1001, 500, &params, &mut out_w, &mut out_h) };
        assert_eq!(status, Status::Ok as u32);
        assert_eq!((out_w, out_h), (501, 250));

        let null_status = unsafe {
            kuro_img_compute_dimensions(1001, 500, std::ptr::null(), &mut out_w, &mut out_h)
        };
        assert_eq!(null_status, Status::InvalidArg as u32);
    }

    #[test]
    fn abi_free_buffer_accepts_null_and_rust_allocations() {
        unsafe {
            kuro_img_free_buffer(KuroImgBuffer {
                data: std::ptr::null_mut(),
                len: 0,
                cap: 0,
                width: 0,
                height: 0,
            });
        }

        let mut vec = vec![1u8, 2, 3, 4];
        let buffer = KuroImgBuffer {
            data: vec.as_mut_ptr(),
            len: vec.len(),
            cap: vec.capacity(),
            width: 1,
            height: 1,
        };
        std::mem::forget(vec);
        unsafe { kuro_img_free_buffer(buffer) };
    }

    #[test]
    fn test_process_options_layout_matches_c_header() {
        // Values produced by clang on the same header:
        //   sizeof(KuroProcessOptions)=52 align=4
        //   offsets: 0, 4, 8, 12, 14, 16, 17, 18, 19, 20, 21, 24
        assert_eq!(std::mem::size_of::<KuroProcessOptions>(), 52);
        assert_eq!(std::mem::align_of::<KuroProcessOptions>(), 4);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, format), 0);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, quality), 4);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, png_level), 8);
        assert_eq!(
            std::mem::offset_of!(KuroProcessOptions, png_reduce_palette),
            12
        );
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, png_max_colors), 14);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, png_dither), 16);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, matte_r), 17);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, matte_g), 18);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, matte_b), 19);
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, webp_lossless), 20);
        assert_eq!(
            std::mem::offset_of!(KuroProcessOptions, rotate_quarter_turns),
            21
        );
        assert_eq!(std::mem::offset_of!(KuroProcessOptions, resize), 24);
        assert_eq!(std::mem::size_of::<KuroImgBuffer>(), 32);
    }

    fn empty_buffer() -> KuroImgBuffer {
        KuroImgBuffer {
            data: std::ptr::null_mut(),
            len: 0,
            cap: 0,
            width: 0,
            height: 0,
        }
    }

    fn options_for(format: u32, percent: u32) -> KuroProcessOptions {
        KuroProcessOptions {
            format,
            quality: 80,
            png_level: 1,
            png_reduce_palette: 0,
            png_max_colors: 256,
            png_dither: 0,
            matte_r: 255,
            matte_g: 255,
            matte_b: 255,
            webp_lossless: 0,
            rotate_quarter_turns: 0,
            resize: KuroResizeParams {
                mode: 2, // percent
                target_width: 0,
                target_height: 0,
                scale_percent: percent,
                max_edge: 0,
                lock_aspect: 1,
                no_upscale: 0,
                filter: 0,
            },
        }
    }

    fn sample_rgba(w: usize, h: usize) -> Vec<u8> {
        let mut data = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                data[i] = (x * 255 / (w - 1).max(1)) as u8;
                data[i + 1] = (y * 255 / (h - 1).max(1)) as u8;
                data[i + 2] = 128;
                data[i + 3] = if (x + y) % 7 == 0 { 96 } else { 255 };
            }
        }
        data
    }

    fn call_process(
        rgba: &[u8],
        w: u32,
        h: u32,
        opts: &KuroProcessOptions,
    ) -> (u32, KuroImgBuffer, KuroImgBuffer) {
        let mut out = empty_buffer();
        let mut err = empty_buffer();
        let status =
            unsafe { kuro_img_process(rgba.as_ptr(), rgba.len(), w, h, opts, &mut out, &mut err) };
        (status, out, err)
    }

    fn take_buffer(buf: KuroImgBuffer) -> Vec<u8> {
        assert!(!buf.data.is_null(), "buffer data should be non-null");
        let bytes = unsafe { std::slice::from_raw_parts(buf.data, buf.len) }.to_vec();
        unsafe { kuro_img_free_buffer(buf) };
        bytes
    }

    #[test]
    fn test_tiff_bmp_gif_and_rgba_only_passthrough() {
        let (src_w, src_h) = (80usize, 60usize);
        let rgba = sample_rgba(src_w, src_h);
        let (dst_w, dst_h) = (40u32, 30u32);

        for format in [FMT_TIFF, FMT_BMP, FMT_GIF] {
            let opts = options_for(format, 50);
            let (status, out, err) = call_process(&rgba, src_w as u32, src_h as u32, &opts);
            assert_eq!(status, Status::Ok as u32, "format {format} status");
            assert!(
                err.data.is_null() && err.len == 0,
                "success should not populate out_err"
            );
            assert_eq!((out.width, out.height), (dst_w, dst_h));
            let bytes = take_buffer(out);
            match format {
                FMT_TIFF => assert!(
                    bytes.starts_with(&[0x49, 0x49, 0x2A, 0x00])
                        || bytes.starts_with(&[0x4D, 0x4D, 0x00, 0x2A]),
                    "TIFF magic"
                ),
                FMT_BMP => assert_eq!(&bytes[..2], b"BM", "BMP magic"),
                FMT_GIF => assert!(bytes.starts_with(b"GIF8"), "GIF magic"),
                _ => unreachable!(),
            }
            let decoded = image::load_from_memory(&bytes).expect("decode encoded image");
            assert_eq!(decoded.dimensions(), (dst_w, dst_h), "format {format} dims");
        }

        let opts = options_for(FMT_RGBA_ONLY, 50);
        let (status, out, err) = call_process(&rgba, src_w as u32, src_h as u32, &opts);
        assert_eq!(status, Status::Ok as u32);
        assert!(err.data.is_null());
        let (out_w, out_h) = (out.width, out.height);
        assert_eq!((out_w, out_h), (dst_w, dst_h));
        let bytes = take_buffer(out);
        assert_eq!(bytes.len(), (dst_w * dst_h * 4) as usize);
    }

    #[test]
    fn test_webp_format_and_rotation_through_the_c_abi() {
        let (src_w, src_h) = (40usize, 20usize);
        let rgba = sample_rgba(src_w, src_h);

        let mut opts = options_for(FMT_WEBP, 100);
        opts.quality = 80;
        opts.rotate_quarter_turns = 1;
        let (status, out, err) = call_process(&rgba, src_w as u32, src_h as u32, &opts);
        assert_eq!(status, Status::Ok as u32, "webp status");
        assert!(err.data.is_null());
        assert_eq!((out.width, out.height), (20, 40), "rotation swaps dimensions");
        let bytes = take_buffer(out);
        assert_eq!(&bytes[..4], b"RIFF");
        assert_eq!(&bytes[8..12], b"WEBP");

        let mut lossless = options_for(FMT_WEBP, 100);
        lossless.rotate_quarter_turns = 2;
        lossless.webp_lossless = 1;
        let (status, out, err) = call_process(&rgba, src_w as u32, src_h as u32, &lossless);
        assert_eq!(status, Status::Ok as u32, "lossless webp status");
        assert!(err.data.is_null());
        assert_eq!((out.width, out.height), (40, 20));
        let bytes = take_buffer(out);
        assert_eq!(&bytes[8..12], b"WEBP");

        let mut invalid = options_for(FMT_WEBP, 100);
        invalid.rotate_quarter_turns = 4;
        let (status, _out, err) = call_process(&rgba, src_w as u32, src_h as u32, &invalid);
        assert_ne!(status, Status::Ok as u32, "rotation above 3 is rejected");
        assert!(!err.data.is_null());
        unsafe { kuro_img_free_buffer(err) };
    }

    #[test]
    fn test_ffi_invalid_and_oversized_inputs_return_error_without_panic() {
        let rgba = sample_rgba(10, 10);
        let opts = options_for(FMT_JPEG, 100);

        let mut out = empty_buffer();
        let mut err = empty_buffer();

        // 1. NULL rgba pointer.
        let status =
            unsafe { kuro_img_process(std::ptr::null(), 0, 10, 10, &opts, &mut out, &mut err) };
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 2. NULL options pointer.
        let mut out = empty_buffer();
        let mut err = empty_buffer();
        let status = unsafe {
            kuro_img_process(
                rgba.as_ptr(),
                rgba.len(),
                10,
                10,
                std::ptr::null(),
                &mut out,
                &mut err,
            )
        };
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 3. NULL out_buf (out_err still receives a message).
        let mut err = empty_buffer();
        let status = unsafe {
            kuro_img_process(
                rgba.as_ptr(),
                rgba.len(),
                10,
                10,
                &opts,
                std::ptr::null_mut(),
                &mut err,
            )
        };
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 4. NULL out_err is itself invalid input.
        let mut out = empty_buffer();
        let status = unsafe {
            kuro_img_process(
                rgba.as_ptr(),
                rgba.len(),
                10,
                10,
                &opts,
                &mut out,
                std::ptr::null_mut(),
            )
        };
        assert_eq!(status, Status::InvalidArg as u32);

        // 5. Zero width.
        let (status, _out, err) = call_process(&rgba, 0, 10, &opts);
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 6. Width above the per-axis limit (16384).
        let (status, _out, err) = call_process(&rgba, 20_000, 10, &opts);
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 7. rgba_len mismatch (10 * 10 * 4 = 400, but we pass 399).
        let mut out = empty_buffer();
        let mut err = empty_buffer();
        let status = unsafe {
            kuro_img_process(
                rgba.as_ptr(),
                rgba.len() - 1,
                10,
                10,
                &opts,
                &mut out,
                &mut err,
            )
        };
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };

        // 8. Total pixels over 100 MP: 16384 x 16384 = 268M > 100M.
        //    The limit must be checked before the length equality so callers do
        //    not have to allocate a giant buffer just to be rejected.
        let (status, _out, err) = call_process(&rgba, 16_384, 16_384, &opts);
        assert_ne!(status, Status::Ok as u32);
        assert!(!err.data.is_null() && err.len > 0);
        unsafe { kuro_img_free_buffer(err) };
    }
}

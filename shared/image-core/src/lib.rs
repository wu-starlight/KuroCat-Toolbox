//! KuroCat image-core: cross-platform image processing engine (Rust).
//!
//! This crate is compiled as both a `staticlib` (linked by the macOS `arm64`
//! slice, and later by Windows / Linux shells) and an `rlib` (for unit tests).
//! All C ABI entry points are panic-safe: they validate pointers and wrap the
//! implementation in `catch_unwind`.

pub mod naming;
pub mod resize;

use std::panic::{catch_unwind, AssertUnwindSafe};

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
}

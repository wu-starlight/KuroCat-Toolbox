//! Encoders for the non-quantized output formats.
//!
//! * JPEG  — MozJPEG (progressive, pure C build, no `nasm`).
//! * PNG   — `png` crate + OxiPNG lossless recompression.
//! * TIFF / BMP / GIF — the `image` crate.
//!
//! Flattening transparent RGBA over an opaque matte is done with a
//! straight-alpha blend so JPEG / BMP never produce black fringes.

use image::{ExtendedColorType, ImageEncoder};
use std::io::Cursor;

/// PNG optimization presets exposed as `KuroPngLevel`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum PngLevel {
    /// OxiPNG preset `1` (libdeflater compression 10).
    Fast = 0,
    /// OxiPNG preset `2` (the balanced default).
    Standard = 1,
    /// OxiPNG preset `4` (brute-force filters).
    Max = 2,
}

impl PngLevel {
    /// Parse a `KuroPngLevel` value from the C ABI.
    pub fn from_u32(value: u32) -> Option<Self> {
        match value {
            0 => Some(PngLevel::Fast),
            1 => Some(PngLevel::Standard),
            2 => Some(PngLevel::Max),
            _ => None,
        }
    }

    /// OxiPNG preset number used internally.
    pub fn oxipng_preset(self) -> u8 {
        match self {
            PngLevel::Fast => 1,
            PngLevel::Standard => 2,
            PngLevel::Max => 4,
        }
    }
}

/// Formats handled by [`encode_image_crate`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImageFormat {
    Tiff,
    Bmp,
    Gif,
}

/// Blend straight-alpha RGBA over an opaque matte and drop the alpha channel.
///
/// Uses `out = (c * a + matte * (255 - a) + 127) / 255` so the result is
/// correctly rounded and a white matte yields near-white (never black) for
/// fully transparent input.
pub fn flatten_rgba_to_rgb(rgba: &[u8], matte: [u8; 3]) -> Vec<u8> {
    let mut out = Vec::with_capacity(rgba.len() / 4 * 3);
    for px in rgba.chunks_exact(4) {
        let alpha = px[3] as u32;
        let inverse = 255 - alpha;
        for channel in 0..3 {
            // Rounded straight-alpha blend: (c*a + matte*(255-a) + 127) / 255.
            let blended =
                (px[channel] as u32 * alpha + matte[channel] as u32 * inverse + 127) / 255;
            out.push(blended as u8);
        }
    }
    out
}

/// Encode RGB8 scanlines as a progressive MozJPEG.
pub fn encode_mozjpeg(rgb: &[u8], w: u32, h: u32, quality: u8) -> Result<Vec<u8>, String> {
    use mozjpeg::{ColorSpace, Compress};

    let expected = (w as usize)
        .checked_mul(h as usize)
        .and_then(|pixels| pixels.checked_mul(3))
        .ok_or_else(|| "JPEG dimensions overflow".to_string())?;
    if rgb.len() != expected {
        return Err(format!(
            "RGB buffer has {} bytes, expected {expected}",
            rgb.len()
        ));
    }
    if w == 0 || h == 0 {
        return Err("JPEG dimensions must be non-zero".to_string());
    }

    let mut compress = Compress::new(ColorSpace::JCS_RGB);
    compress.set_size(w as usize, h as usize);
    compress.set_quality(quality.clamp(1, 100) as f32);
    compress.set_progressive_mode();

    let mut started = compress
        .start_compress(Vec::new())
        .map_err(|err| format!("mozjpeg start_compress: {err}"))?;
    started
        .write_scanlines(rgb)
        .map_err(|err| format!("mozjpeg write_scanlines: {err}"))?;
    started
        .finish()
        .map_err(|err| format!("mozjpeg finish: {err}"))
}

/// Encode RGBA8 as a lossless PNG, then recompress it with OxiPNG.
pub fn encode_png_lossless(
    rgba: &[u8],
    w: u32,
    h: u32,
    level: PngLevel,
) -> Result<Vec<u8>, String> {
    let expected = (w as usize)
        .checked_mul(h as usize)
        .and_then(|pixels| pixels.checked_mul(4))
        .ok_or_else(|| "PNG dimensions overflow".to_string())?;
    if w == 0 || h == 0 {
        return Err("PNG dimensions must be non-zero".to_string());
    }
    if rgba.len() != expected {
        return Err(format!(
            "RGBA buffer has {} bytes, expected {expected}",
            rgba.len()
        ));
    }

    let mut png_bytes = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut png_bytes, w, h);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder
            .write_header()
            .map_err(|err| format!("png write_header: {err}"))?;
        writer
            .write_image_data(rgba)
            .map_err(|err| format!("png write_image_data: {err}"))?;
        writer
            .finish()
            .map_err(|err| format!("png finish: {err}"))?;
    }

    oxipng::optimize_from_memory(&png_bytes, &png_options(level))
        .map_err(|err| format!("oxipng: {err}"))
}

/// Shared OxiPNG options: strip metadata but keep chunks that affect display.
pub(crate) fn png_options(level: PngLevel) -> oxipng::Options {
    let mut options = oxipng::Options::from_preset(level.oxipng_preset());
    options.strip = oxipng::StripChunks::Safe;
    options
}

/// Encode RGBA8 as WebP through the statically linked `libwebp`.
///
/// `lossless` ignores `quality`; otherwise `quality` is clamped to `1...=100`.
/// Alpha is preserved in both modes.
pub fn encode_webp(
    rgba: &[u8],
    w: u32,
    h: u32,
    quality: u8,
    lossless: bool,
) -> Result<Vec<u8>, String> {
    let expected = (w as usize)
        .checked_mul(h as usize)
        .and_then(|pixels| pixels.checked_mul(4))
        .ok_or_else(|| "WebP dimensions overflow".to_string())?;
    if w == 0 || h == 0 {
        return Err("WebP dimensions must be non-zero".to_string());
    }
    if rgba.len() != expected {
        return Err(format!(
            "RGBA buffer has {} bytes, expected {expected}",
            rgba.len()
        ));
    }

    let encoder = webp::Encoder::from_rgba(rgba, w, h);
    let memory = if lossless {
        encoder.encode_lossless()
    } else {
        encoder.encode(quality.clamp(1, 100) as f32)
    };
    Ok(memory.to_vec())
}

/// Encode via the `image` crate, flattening over `matte` for BMP.
pub fn encode_image_crate(
    rgba: &[u8],
    w: u32,
    h: u32,
    format: ImageFormat,
    matte: [u8; 3],
) -> Result<Vec<u8>, String> {
    let expected = (w as usize)
        .checked_mul(h as usize)
        .and_then(|pixels| pixels.checked_mul(4))
        .ok_or_else(|| "image dimensions overflow".to_string())?;
    if w == 0 || h == 0 {
        return Err("image dimensions must be non-zero".to_string());
    }
    if rgba.len() != expected {
        return Err(format!(
            "RGBA buffer has {} bytes, expected {expected}",
            rgba.len()
        ));
    }

    let mut out = Vec::new();
    match format {
        ImageFormat::Tiff => {
            let encoder = image::codecs::tiff::TiffEncoder::new(Cursor::new(&mut out));
            encoder
                .write_image(rgba, w, h, ExtendedColorType::Rgba8)
                .map_err(|err| format!("tiff encode: {err}"))?;
        }
        ImageFormat::Bmp => {
            let rgb = flatten_rgba_to_rgb(rgba, matte);
            let encoder = image::codecs::bmp::BmpEncoder::new(&mut out);
            encoder
                .write_image(&rgb, w, h, ExtendedColorType::Rgb8)
                .map_err(|err| format!("bmp encode: {err}"))?;
        }
        ImageFormat::Gif => {
            let encoder = image::codecs::gif::GifEncoder::new(&mut out);
            encoder
                .write_image(rgba, w, h, ExtendedColorType::Rgba8)
                .map_err(|err| format!("gif encode: {err}"))?;
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::GenericImageView;

    fn gradient_rgba(w: usize, h: usize) -> Vec<u8> {
        let mut data = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                data[i] = (x * 255 / (w - 1).max(1)) as u8;
                data[i + 1] = (y * 255 / (h - 1).max(1)) as u8;
                data[i + 2] = ((x + y) * 255 / (w + h - 2).max(1)) as u8;
                // Sprinkle semi-transparent pixels so matte flattening matters.
                data[i + 3] = if (x + y) % 5 == 0 { 128 } else { 255 };
            }
        }
        data
    }

    #[test]
    fn test_mozjpeg_quality_and_matte_flatten() {
        let (w, h) = (64usize, 64usize);
        let rgba = gradient_rgba(w, h);
        let rgb = flatten_rgba_to_rgb(&rgba, [0, 255, 0]);
        assert_eq!(rgb.len(), w * h * 3);

        let q50 = encode_mozjpeg(&rgb, w as u32, h as u32, 50).expect("q50 encode");
        let q95 = encode_mozjpeg(&rgb, w as u32, h as u32, 95).expect("q95 encode");
        assert_eq!(&q50[..2], &[0xFF, 0xD8], "JPEG SOI marker");
        assert_eq!(&q95[..2], &[0xFF, 0xD8], "JPEG SOI marker");
        assert!(
            q50.len() < q95.len(),
            "quality 50 ({}) should be smaller than quality 95 ({})",
            q50.len(),
            q95.len()
        );

        // Fully transparent input flattened over white must be near-white,
        // never black (this is the classic premultiply bug).
        let transparent = vec![0u8; 16 * 16 * 4];
        let white = flatten_rgba_to_rgb(&transparent, [255, 255, 255]);
        for px in white.chunks_exact(3) {
            assert!(
                px[0] >= 250 && px[1] >= 250 && px[2] >= 250,
                "transparent pixel over white matte was {:?}",
                px
            );
        }
    }

    #[test]
    fn test_webp_lossy_quality_and_lossless_alpha() {
        let (w, h) = (64usize, 48usize);
        let rgba = gradient_rgba(w, h);

        let low = encode_webp(&rgba, w as u32, h as u32, 20, false).expect("q20 webp");
        let high = encode_webp(&rgba, w as u32, h as u32, 95, false).expect("q95 webp");
        for bytes in [&low, &high] {
            assert_eq!(&bytes[..4], b"RIFF", "WebP RIFF header");
            assert_eq!(&bytes[8..12], b"WEBP", "WebP signature");
        }
        assert!(
            low.len() < high.len(),
            "quality 20 ({}) should be smaller than quality 95 ({})",
            low.len(),
            high.len()
        );

        let lossless = encode_webp(&rgba, w as u32, h as u32, 75, true).expect("lossless webp");
        assert_eq!(&lossless[8..12], b"WEBP", "lossless WebP signature");
        let decoded = webp::Decoder::new(&lossless)
            .decode()
            .expect("decode lossless webp");
        assert_eq!((decoded.width(), decoded.height()), (w as u32, h as u32));
        assert!(decoded.is_alpha(), "lossless WebP keeps an alpha channel");
        // Semi-transparent pixels must survive lossless alpha encoding.
        let decoded_bytes: &[u8] = &decoded;
        let mut checked = 0;
        for index in 0..(w * h) {
            if rgba[index * 4 + 3] == 128 {
                assert_eq!(
                    decoded_bytes[index * 4 + 3],
                    128,
                    "semi-transparent alpha preserved"
                );
                checked += 1;
            }
        }
        assert!(checked > 0, "test image contains semi-transparent pixels");
    }

    #[test]
    fn test_lossless_png_is_valid_and_preserves_dimensions() {
        let (w, h) = (48usize, 32usize);
        let rgba = gradient_rgba(w, h);
        let png =
            encode_png_lossless(&rgba, w as u32, h as u32, PngLevel::Standard).expect("png encode");
        assert_eq!(
            &png[..8],
            &[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A],
            "PNG signature"
        );
        let decoded = image::load_from_memory(&png).expect("decode png");
        assert_eq!(decoded.dimensions(), (w as u32, h as u32));
    }
}

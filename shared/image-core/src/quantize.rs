//! Alpha-aware PNG-8 palette quantization.
//!
//! `exoquant` (MIT) builds a palette that includes alpha, then the indexed
//! image is written as an 8-bit indexed PNG (`PLTE` + `tRNS`) with the `png`
//! crate and finally recompressed by OxiPNG.

use crate::encode::{png_options, PngLevel};
use exoquant::{
    ditherer, generate_palette, optimizer, Color, Histogram, Remapper, SimpleColorSpace,
};

/// Upper bound for histogram samples used to build a palette.
const MAX_HISTOGRAM_SAMPLES: usize = 2_000_000;

/// Uniform stride that keeps the palette histogram at or below
/// [`MAX_HISTOGRAM_SAMPLES`]. Uses ceiling division so a 2,000,001-pixel image
/// already samples every other pixel instead of building a full histogram.
fn histogram_sample_step(pixel_count: usize) -> usize {
    pixel_count.div_ceil(MAX_HISTOGRAM_SAMPLES).max(1)
}

/// Quantize RGBA8 to an indexed PNG-8 (`2..=256` colors) and run OxiPNG.
///
/// Semi-transparent pixels are preserved: `exoquant`'s default color space
/// weights RGB by alpha, and a `tRNS` chunk is emitted whenever any palette
/// entry has alpha `< 255`. When `dither` is set, Floyd–Steinberg error
/// diffusion is applied before indexing.
pub fn encode_png8_exoquant(
    rgba: &[u8],
    w: u32,
    h: u32,
    max_colors: u16,
    dither: bool,
    png_level: PngLevel,
) -> Result<Vec<u8>, String> {
    if w == 0 || h == 0 {
        return Err("PNG dimensions must be non-zero".to_string());
    }
    let pixel_count = (w as usize)
        .checked_mul(h as usize)
        .ok_or_else(|| "PNG dimensions overflow".to_string())?;
    let expected = pixel_count
        .checked_mul(4)
        .ok_or_else(|| "PNG buffer size overflow".to_string())?;
    if rgba.len() != expected {
        return Err(format!(
            "RGBA buffer has {} bytes, expected {expected}",
            rgba.len()
        ));
    }

    let colors: Vec<Color> = rgba
        .chunks_exact(4)
        .take(pixel_count)
        .map(|px| Color::new(px[0], px[1], px[2], px[3]))
        .collect();

    // Clamp to the indexed-PNG legal range (2...256 colors).
    let num_colors = (max_colors as usize).clamp(2, 256);
    let colorspace = SimpleColorSpace::default();
    // Very large images (4K screenshots and above) can spend several seconds
    // building a full histogram. Cap the palette-building sample at ~2 MP with
    // a uniform stride; remapping below still covers every pixel, so the drawn
    // result keeps full resolution.
    let sample_step = histogram_sample_step(pixel_count);
    // Opaque pixels follow the stride, but transparent / semi-transparent
    // pixels are always represented: if the stride happened to skip every
    // alpha<255 pixel the palette would contain no alpha entry, no tRNS chunk
    // would be written, and transparency would silently become opaque.
    let transparent_count = colors.iter().filter(|color| color.a < 255).count();
    let histogram: Histogram = if sample_step == 1 {
        colors.iter().cloned().collect()
    } else {
        let alpha_step = histogram_sample_step(transparent_count);
        colors
            .iter()
            .step_by(sample_step)
            .chain(
                colors
                    .iter()
                    .filter(|color| color.a < 255)
                    .step_by(alpha_step),
            )
            .cloned()
            .collect()
    };
    let mut palette =
        generate_palette(&histogram, &colorspace, &optimizer::KMeans, num_colors);
    // KMeans may still drop the alpha entry when opaque colors dominate.
    if transparent_count > 0 && !palette.iter().any(|color| color.a < 255) {
        if let Some(transparent) = colors.iter().find(|color| color.a < 255) {
            if palette.is_empty() {
                palette.push(transparent.clone());
            } else {
                palette[0] = transparent.clone();
            }
        }
    }
    if palette.is_empty() {
        return Err("quantizer produced an empty palette".to_string());
    }

    let indexed: Vec<u8> = if dither {
        let floyd_steinberg = ditherer::FloydSteinberg::new();
        Remapper::new(&palette, &colorspace, &floyd_steinberg).remap(&colors, w as usize)
    } else {
        let no_dither = ditherer::None;
        Remapper::new(&palette, &colorspace, &no_dither).remap(&colors, w as usize)
    };

    let mut palette_rgb = Vec::with_capacity(palette.len() * 3);
    let mut transparency = Vec::with_capacity(palette.len());
    let mut has_semi_transparency = false;
    for color in &palette {
        palette_rgb.extend_from_slice(&[color.r, color.g, color.b]);
        transparency.push(color.a);
        if color.a < 255 {
            has_semi_transparency = true;
        }
    }
    // Trailing opaque entries need no tRNS bytes.
    while transparency.last() == Some(&255) {
        transparency.pop();
    }

    let mut png_bytes = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut png_bytes, w, h);
        encoder.set_color(png::ColorType::Indexed);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_palette(palette_rgb);
        if has_semi_transparency && !transparency.is_empty() {
            encoder.set_trns(transparency);
        }
        let mut writer = encoder
            .write_header()
            .map_err(|err| format!("png write_header: {err}"))?;
        writer
            .write_image_data(&indexed)
            .map_err(|err| format!("png write_image_data: {err}"))?;
        writer
            .finish()
            .map_err(|err| format!("png finish: {err}"))?;
    }

    // OxiPNG second pass. Keep it indexed: disabling color-type reduction
    // prevents an indexed image from being rewritten as grayscale (which would
    // drop PLTE/tRNS), while bit-depth reduction and palette reduction still
    // shrink the file losslessly.
    let mut options = png_options(png_level);
    options.color_type_reduction = false;
    oxipng::optimize_from_memory(&png_bytes, &options).map_err(|err| format!("oxipng: {err}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::GenericImageView;

    /// Synthetic UI screenshot: background gradient, opaque cards, and a
    /// semi-transparent drop shadow (alpha = 128) over transparency.
    fn ui_screenshot(w: usize, h: usize) -> Vec<u8> {
        let mut data = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                // Bounding box of the "window".
                let in_window = x > w / 8 && x < w * 7 / 8 && y > h / 8 && y < h * 7 / 8;
                let in_shadow =
                    x > w / 8 + 6 && x < w * 7 / 8 + 6 && y > h / 8 + 8 && y < h * 7 / 8 + 8;
                if in_window {
                    // Deterministic photographic-style detail on top of a
                    // smooth gradient, so lossless PNG cannot compress the
                    // window down to a few hundred bytes.
                    let hash =
                        (x as u32).wrapping_mul(0x9E37_79B1) ^ (y as u32).wrapping_mul(0x85EB_CA77);
                    let hash = hash ^ (hash >> 15);
                    let noise_r = (hash & 0xFF) as i32;
                    let noise_g = ((hash >> 8) & 0xFF) as i32;
                    let noise_b = ((hash >> 16) & 0xFF) as i32;
                    data[i] = (((x * 255 / w) as i32 + noise_r) / 2) as u8;
                    data[i + 1] = (((y * 255 / h) as i32 + noise_g) / 2) as u8;
                    data[i + 2] = ((200 + noise_b) / 2) as u8;
                    data[i + 3] = 255;
                } else if in_shadow {
                    data[i] = 20;
                    data[i + 1] = 20;
                    data[i + 2] = 30;
                    data[i + 3] = 128;
                }
                // Else leave fully transparent.
            }
        }
        data
    }

    #[test]
    fn test_histogram_sample_step_caps_the_palette_sample() {
        assert_eq!(histogram_sample_step(0), 1);
        assert_eq!(histogram_sample_step(2_000_000), 1);
        // Ceiling division: above the cap the stride grows immediately.
        assert_eq!(histogram_sample_step(2_000_001), 2);
        assert_eq!(histogram_sample_step(4_000_000), 2);
        assert_eq!(histogram_sample_step(4_000_001), 3);
        assert_eq!(histogram_sample_step(100_000_000), 50);
    }

    #[test]
    fn test_sampled_histogram_keeps_transparency_outside_the_stride() {
        // 1500 x 1335 = 2,002,500 px, so the opaque stride is 2. Place every
        // transparent pixel on an odd index: the plain stride never samples
        // one, which used to drop tRNS entirely.
        let (w, h) = (1500usize, 1335usize);
        let pixel_count = w * h;
        let mut rgba = vec![0u8; pixel_count * 4];
        for index in 0..pixel_count {
            let i = index * 4;
            if index % 2 == 1 {
                // Odd pixels are fully transparent.
                rgba[i] = 0;
                rgba[i + 1] = 0;
                rgba[i + 2] = 0;
                rgba[i + 3] = 0;
            } else {
                let band = index % 16;
                rgba[i] = (band * 15) as u8;
                rgba[i + 1] = (255 - band * 11) as u8;
                rgba[i + 2] = ((band * 29 + 17) % 256) as u8;
                rgba[i + 3] = 255;
            }
        }

        let indexed = encode_png8_exoquant(
            &rgba,
            w as u32,
            h as u32,
            16,
            false,
            PngLevel::Fast,
        )
        .expect("palette png");

        let decoder = png::Decoder::new(std::io::Cursor::new(indexed.as_slice()));
        let reader = decoder.read_info().expect("read png info");
        assert!(
            reader.info().trns.is_some(),
            "sampled palette must still emit tRNS"
        );

        let decoded = image::load_from_memory(&indexed)
            .expect("decode palette png")
            .to_rgba8();
        assert_eq!(
            decoded.get_pixel(1, 0)[3],
            0,
            "transparent pixel outside the stride stays transparent"
        );
        assert_eq!(
            decoded.get_pixel(0, 0)[3],
            255,
            "opaque pixel stays opaque"
        );
    }

    #[test]
    fn test_large_image_quantization_samples_the_histogram_but_remaps_every_pixel() {
        // 1500 x 1335 = 2,002,500 px, just above the 2 MP sampling threshold.
        let (w, h) = (1500usize, 1335usize);
        let mut rgba = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                // Eight flat colors in large bands so the sampled histogram
                // still represents every color used by the full image.
                let band = ((x / 188) + (y / 167) * 4) % 8;
                rgba[i] = (band * 31) as u8;
                rgba[i + 1] = 255 - (band * 27) as u8;
                rgba[i + 2] = ((band * 17 + 40) % 256) as u8;
                rgba[i + 3] = if band == 7 { 128 } else { 255 };
            }
        }

        let indexed = encode_png8_exoquant(
            &rgba,
            w as u32,
            h as u32,
            16,
            false,
            PngLevel::Fast,
        )
        .expect("large palette png");
        let decoder = png::Decoder::new(std::io::Cursor::new(indexed.as_slice()));
        let mut reader = decoder.read_info().expect("read info");
        let mut buf = vec![0; reader.output_buffer_size()];
        let frame = reader.next_frame(&mut buf).expect("decode indexed png");
        assert_eq!((frame.width, frame.height), (w as u32, h as u32));

        // The remap stage must touch the last row too, not only sampled rows.
        let decoded = image::load_from_memory(&indexed)
            .expect("decode palette png")
            .to_rgba8();
        let last = decoded.get_pixel(w as u32 - 1, h as u32 - 1);
        assert!(last[0] != 0 || last[1] != 0 || last[2] != 0 || last[3] != 0);
    }

    #[test]
    fn test_png_oxipng_and_exoquant_palette_preserves_alpha() {
        let (w, h) = (128usize, 128usize);
        let rgba = ui_screenshot(w, h);

        // 1. Lossless PNG via OxiPNG: valid signature and identical dimensions.
        let lossless =
            crate::encode::encode_png_lossless(&rgba, w as u32, h as u32, PngLevel::Standard)
                .expect("lossless png");
        assert_eq!(
            &lossless[..8],
            &[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A],
            "PNG signature"
        );
        let lossless_img = image::load_from_memory(&lossless).expect("decode lossless");
        assert_eq!(lossless_img.dimensions(), (w as u32, h as u32));

        // 2. Palette PNG-8 with 64 colors + dithering.
        let indexed = encode_png8_exoquant(&rgba, w as u32, h as u32, 64, true, PngLevel::Standard)
            .expect("palette png");
        assert_eq!(
            &indexed[..8],
            &[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A],
            "PNG signature"
        );

        let decoder = png::Decoder::new(std::io::Cursor::new(indexed.as_slice()));
        let reader = decoder.read_info().expect("read png info");
        let info = reader.info();
        assert_eq!(info.color_type, png::ColorType::Indexed, "indexed color");
        assert_eq!((info.width, info.height), (w as u32, h as u32));
        assert!(info.palette.is_some(), "PLTE chunk");
        assert!(info.trns.is_some(), "tRNS chunk for semi-transparency");

        // Decode back and make sure both fully transparent and semi-transparent
        // pixels survived quantization.
        let decoded = image::load_from_memory(&indexed)
            .expect("decode palette png")
            .to_rgba8();
        assert_eq!(decoded.dimensions(), (w as u32, h as u32));
        let mut has_transparent = false;
        let mut has_semi = false;
        for px in decoded.pixels() {
            let a = px[3];
            if a == 0 {
                has_transparent = true;
            } else if a > 0 && a < 255 {
                has_semi = true;
            }
        }
        assert!(has_transparent, "fully transparent pixels preserved");
        assert!(has_semi, "semi-transparent pixels preserved");

        assert!(
            indexed.len() < lossless.len() / 2,
            "palette png ({}) should be < 50% of lossless ({})",
            indexed.len(),
            lossless.len()
        );
    }
}

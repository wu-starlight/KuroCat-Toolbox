//! Safe output filename generation and size statistics.

const MAX_SUFFIX_CHARS: usize = 32;

/// Remove path separators and `..` from a user-provided output suffix and
/// clamp it to 32 characters, so it can never escape the output directory.
pub fn sanitize_suffix(raw: &str) -> String {
    let without_separators: String = raw.chars().filter(|ch| *ch != '/' && *ch != '\\').collect();
    without_separators
        .replace("..", "")
        .chars()
        .take(MAX_SUFFIX_CHARS)
        .collect()
}

#[inline]
fn is_jpeg_extension(ext: &str) -> bool {
    ext == "jpg" || ext == "jpeg"
}

/// Build a non-overwriting output filename.
///
/// * When the source extension differs from the target (treating `jpg`/`jpeg`
///   as equivalent), the extension is replaced and the suffix is not used.
/// * When it is the same extension, the sanitized suffix is inserted before the
///   extension (`_` is prepended if the suffix does not already start with a
///   separator).
pub fn output_filename(source_name: &str, target_ext: &str, suffix: &str) -> String {
    let path = std::path::Path::new(source_name);
    let stem = path
        .file_stem()
        .and_then(|stem| stem.to_str())
        .filter(|stem| !stem.is_empty())
        .unwrap_or(source_name);
    let source_ext = path
        .extension()
        .and_then(|ext| ext.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let target_ext = target_ext.trim_start_matches('.').to_ascii_lowercase();

    let same_extension = source_ext == target_ext
        || (is_jpeg_extension(&source_ext) && is_jpeg_extension(&target_ext));
    let suffix = sanitize_suffix(suffix);

    let mut name = String::from(stem);
    if same_extension && !suffix.is_empty() {
        if !suffix.starts_with('_') && !suffix.starts_with('-') {
            name.push('_');
        }
        name.push_str(&suffix);
    }
    if !target_ext.is_empty() {
        name.push('.');
        name.push_str(&target_ext);
    }
    name
}

/// Percentage change from `original` to `output` (negative means smaller).
/// Returns `0.0` when the original size is zero.
pub fn size_delta_percent(original: u64, output: u64) -> f64 {
    if original == 0 {
        return 0.0;
    }
    (output as f64 - original as f64) / original as f64 * 100.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_output_filename_rules() {
        assert_eq!(
            output_filename("photo.png", "jpg", "_compressed"),
            "photo.jpg"
        );
        assert_eq!(
            output_filename("photo.jpg", "jpg", "_compressed"),
            "photo_compressed.jpg"
        );
        assert_eq!(
            output_filename("photo.jpeg", "jpg", "_compressed"),
            "photo_compressed.jpg"
        );
        assert_eq!(
            output_filename("photo.png", "png", "../bad/sfx"),
            "photo_badsfx.png"
        );
    }
}

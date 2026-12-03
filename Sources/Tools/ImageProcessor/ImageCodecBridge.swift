import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Input source

/// Where an image comes from: a file on disk or bytes already in memory.
enum ImageInputSource {
    case file(URL)
    case memory(Data, filename: String)

    /// File name used for display and output naming.
    var filename: String {
        switch self {
        case .file(let url):
            return url.lastPathComponent
        case .memory(_, let filename):
            return filename
        }
    }
}

// MARK: - Errors

enum ImageProcessorError: Error, LocalizedError, Equatable {
    case unreadableSource
    case invalidImage
    case inputTooLarge(String)
    case unsupportedArchitecture
    case processingFailed(String)
    case formatUnavailable(ImageOutputFormat)
    case outputEncodingFailed
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableSource:
            return L(
                "无法读取图片文件",
                "Cannot read the image file",
                "Не удалось прочитать файл изображения"
            )
        case .invalidImage:
            return L(
                "无法识别这个图片文件",
                "This image file cannot be recognized",
                "Не удалось распознать файл изображения"
            )
        case .inputTooLarge(let detail):
            return L(
                "图片超出处理上限：\(detail)",
                "Image exceeds the processing limit: \(detail)",
                "Изображение превышает лимит обработки: \(detail)"
            )
        case .unsupportedArchitecture:
            return L(
                "此 Mac 不支持图片处理（仅支持 Apple Silicon）",
                "Image processing is not supported on this Mac (Apple Silicon only)",
                "Обработка изображений не поддерживается на этом Mac (только Apple Silicon)"
            )
        case .processingFailed(let message):
            return L(
                "图片处理失败：\(message)",
                "Image processing failed: \(message)",
                "Ошибка обработки изображения: \(message)"
            )
        case .formatUnavailable(let format):
            return L(
                "当前系统无法导出 \(format.rawValue.uppercased())",
                "This system cannot export \(format.rawValue.uppercased())",
                "Эта система не может экспортировать \(format.rawValue.uppercased())"
            )
        case .outputEncodingFailed:
            return L(
                "无法完成图片编码",
                "Failed to finish encoding the image",
                "Не удалось завершить кодирование изображения"
            )
        case .writeFailed(let message):
            return L(
                "无法写入文件：\(message)",
                "Cannot write the file: \(message)",
                "Не удалось записать файл: \(message)"
            )
        }
    }
}

// MARK: - Value types

struct ImageItemMetadata {
    let pixelWidth: Int
    let pixelHeight: Int
    let fileBytes: Int
    let sourceFormatLabel: String
    /// Format that compress mode preserves, or nil when the source format is
    /// not a compression target (BMP / TIFF / GIF / ICO / PSD).
    let sourceFormat: ImageOutputFormat?
    let isAnimated: Bool
    let hasAlpha: Bool
    let thumbnail: NSImage?
}

struct DecodedImagePayload {
    let rgba: Data
    let width: Int
    let height: Int
    let originalBytes: Int
    let sourceFormatLabel: String
    let isAnimated: Bool
    let hasAlpha: Bool
}

struct ProcessedImageResult {
    let data: Data
    let previewImage: CGImage
    let width: Int
    let height: Int
    let format: ImageOutputFormat
}

// MARK: - Codec bridge

enum ImageCodecBridge {
    static let maxDimension = 16_384
    static let maxPixels = 100_000_000
    static let maxFileBytes = 100 * 1024 * 1024

    // MARK: Limits

    /// Validate header metadata before any pixel buffer is allocated.
    static func validateInput(width: Int, height: Int, fileBytes: Int) throws {
        guard fileBytes > 0 else { throw ImageProcessorError.unreadableSource }
        guard fileBytes <= maxFileBytes else {
            throw ImageProcessorError.inputTooLarge(
                "\(fileBytes / (1024 * 1024)) MB > \(maxFileBytes / (1024 * 1024)) MB"
            )
        }
        guard width > 0, height > 0 else { throw ImageProcessorError.invalidImage }
        guard width <= maxDimension, height <= maxDimension else {
            throw ImageProcessorError.inputTooLarge(
                "\(width)x\(height) > \(maxDimension) px per side"
            )
        }
        let pixels = Int64(width) * Int64(height)
        guard pixels <= Int64(maxPixels) else {
            throw ImageProcessorError.inputTooLarge(
                "\(pixels) px > \(maxPixels) px"
            )
        }
    }

    // MARK: Inspection

    static func inspectMetadata(from input: ImageInputSource) throws -> ImageItemMetadata {
        let info = try headerInfo(for: input)
        // Orientations 5–8 rotate the stored pixels by 90°, so the displayed
        // (upright) box swaps the stored metadata dimensions. The queue
        // thumbnail, the canvas and `decodeUprightRGBA` all present the upright
        // box, so metadata must match them.
        let swapped = info.orientation >= 5 && info.orientation <= 8
        return ImageItemMetadata(
            pixelWidth: swapped ? info.height : info.width,
            pixelHeight: swapped ? info.width : info.height,
            fileBytes: info.fileBytes,
            sourceFormatLabel: info.formatLabel,
            sourceFormat: info.sourceFormat,
            isAnimated: info.isAnimated,
            hasAlpha: info.hasAlpha,
            thumbnail: makeThumbnail(from: info.imageSource)
        )
    }

    // MARK: Decode (EXIF upright, straight-alpha sRGB RGBA8888)

    static func decodeUprightRGBA(from input: ImageInputSource) throws -> DecodedImagePayload {
        let info = try headerInfo(for: input)
        guard let image = CGImageSourceCreateImageAtIndex(info.imageSource, 0, nil) else {
            throw ImageProcessorError.invalidImage
        }

        let sourceWidth = image.width
        let sourceHeight = image.height
        let swapped = info.orientation >= 5 && info.orientation <= 8
        let destWidth = swapped ? sourceHeight : sourceWidth
        let destHeight = swapped ? sourceWidth : sourceHeight
        guard destWidth > 0, destHeight > 0 else { throw ImageProcessorError.invalidImage }

        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: destWidth,
            height: destHeight,
            bitsPerComponent: 8,
            bytesPerRow: destWidth * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            throw ImageProcessorError.invalidImage
        }

        context.clear(CGRect(x: 0, y: 0, width: destWidth, height: destHeight))
        context.interpolationQuality = .none
        context.concatenate(uprightTransform(
            orientation: info.orientation,
            width: CGFloat(sourceWidth),
            height: CGFloat(sourceHeight)
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight))

        guard let baseAddress = context.data else { throw ImageProcessorError.invalidImage }
        let byteCount = destWidth * destHeight * 4
        var rgba = Data(bytes: baseAddress, count: byteCount)
        unpremultiply(&rgba)

        return DecodedImagePayload(
            rgba: rgba,
            width: destWidth,
            height: destHeight,
            originalBytes: info.fileBytes,
            sourceFormatLabel: info.formatLabel,
            isAnimated: info.isAnimated,
            hasAlpha: info.hasAlpha
        )
    }

    // MARK: Dimensions

    static func computeOutputDimensions(
        srcWidth: Int,
        srcHeight: Int,
        settings: ImageProcessSettings
    ) -> (width: Int, height: Int) {
        // Rotation is applied before resizing, so odd quarter turns swap the
        // source box the resize math sees. The resize result is already the
        // final output size and must not be swapped back.
        let turns = ((settings.rotateQuarterTurns % 4) + 4) % 4
        let swapped = turns % 2 == 1
        let inputWidth = swapped ? srcHeight : srcWidth
        let inputHeight = swapped ? srcWidth : srcHeight

        #if arch(arm64) && KURO_HAS_IMAGE_CORE
        if let rust = rustComputeDimensions(
            srcWidth: inputWidth,
            srcHeight: inputHeight,
            settings: settings
        ) {
            return rust
        }
        #endif
        return swiftComputeDimensions(
            srcWidth: inputWidth,
            srcHeight: inputHeight,
            settings: settings
        )
    }

    // MARK: Process

    static func process(
        _ decoded: DecodedImagePayload,
        settings: ImageProcessSettings
    ) throws -> ProcessedImageResult {
        #if arch(arm64) && KURO_HAS_IMAGE_CORE
        guard let formatValue = rustFormat(for: settings.format) else {
            throw ImageProcessorError.formatUnavailable(settings.format)
        }
        var options = rustOptions(format: formatValue, settings: settings)
        var outBuffer = KuroImgBuffer(data: nil, len: 0, cap: 0, width: 0, height: 0)
        var errorBuffer = KuroImgBuffer(data: nil, len: 0, cap: 0, width: 0, height: 0)

        let status = decoded.rgba.withUnsafeBytes { raw -> KuroImgStatus in
            kuro_img_process(
                raw.bindMemory(to: UInt8.self).baseAddress,
                raw.count,
                UInt32(decoded.width),
                UInt32(decoded.height),
                &options,
                &outBuffer,
                &errorBuffer
            )
        }
        defer {
            kuro_img_free_buffer(outBuffer)
            kuro_img_free_buffer(errorBuffer)
        }

        guard status == KURO_IMG_OK else {
            throw ImageProcessorError.processingFailed(errorMessage(from: errorBuffer))
        }

        let width = Int(outBuffer.width)
        let height = Int(outBuffer.height)
        let encoded: Data
        if settings.format == .heic || settings.format == .avif {
            encoded = try encodeWithImageIO(
                rgba: bufferData(outBuffer),
                width: width,
                height: height,
                format: settings.format,
                quality: settings.quality
            )
        } else {
            encoded = bufferData(outBuffer)
        }
        guard !encoded.isEmpty else {
            throw ImageProcessorError.processingFailed("empty encoder output")
        }
        guard let preview = decodePreview(from: encoded) else {
            throw ImageProcessorError.processingFailed("output bytes could not be decoded")
        }
        return ProcessedImageResult(
            data: encoded,
            previewImage: preview,
            width: width,
            height: height,
            format: settings.format
        )
        #else
        _ = decoded
        _ = settings
        throw ImageProcessorError.unsupportedArchitecture
        #endif
    }

    // MARK: Output naming

    static func resolveUniqueOutputURL(
        directory: URL,
        sourceName: String,
        format: ImageOutputFormat,
        suffix: String,
        fileExists: (String) -> Bool
    ) -> URL {
        let name = (sourceName as NSString).lastPathComponent
        let sourceURL = URL(fileURLWithPath: name)
        var stem = sourceURL.deletingPathExtension().lastPathComponent
        if stem.isEmpty { stem = name }
        let sourceExtension = sourceURL.pathExtension.lowercased()
        let targetExtension = fileExtension(for: format)

        let sourceIsJPEG = sourceExtension == "jpg" || sourceExtension == "jpeg"
        let targetIsJPEG = targetExtension == "jpg" || targetExtension == "jpeg"
        let sameExtension = sourceExtension == targetExtension || (sourceIsJPEG && targetIsJPEG)

        let sanitizedSuffix = ImageProcessorOptions.sanitizeSuffix(suffix)
        if sameExtension && !sanitizedSuffix.isEmpty {
            if !sanitizedSuffix.hasPrefix("_") && !sanitizedSuffix.hasPrefix("-") {
                stem += "_"
            }
            stem += sanitizedSuffix
        }

        let baseName = "\(stem).\(targetExtension)"
        if !fileExists(baseName) {
            return directory.appendingPathComponent(baseName)
        }

        var index = 1
        while index < 100_000 {
            let candidate = "\(stem)_\(index).\(targetExtension)"
            if !fileExists(candidate) {
                return directory.appendingPathComponent(candidate)
            }
            index += 1
        }
        return directory.appendingPathComponent("\(stem)_\(UUID().uuidString).\(targetExtension)")
    }

    static func fileExtension(for format: ImageOutputFormat) -> String {
        switch format {
        case .jpeg:
            return "jpg"
        default:
            return format.rawValue
        }
    }

    /// Pasteboard type carrying the real encoded bytes for `format`.
    static func pasteboardType(for format: ImageOutputFormat) -> UTType? {
        switch format {
        case .jpeg: return .jpeg
        case .png: return .png
        case .webp: return .webP
        case .heic: return .heic
        case .avif: return UTType("public.avif")
        case .gif: return .gif
        case .tiff: return .tiff
        case .bmp: return .bmp
        }
    }

    // MARK: Header helpers

    private struct HeaderInfo {
        let imageSource: CGImageSource
        let width: Int
        let height: Int
        let fileBytes: Int
        let isAnimated: Bool
        let hasAlpha: Bool
        let orientation: UInt32
        let formatLabel: String
        let sourceFormat: ImageOutputFormat?
    }

    private static func headerInfo(for input: ImageInputSource) throws -> HeaderInfo {
        let imageSource: CGImageSource?
        switch input {
        case .file(let url):
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ImageProcessorError.unreadableSource
            }
            imageSource = CGImageSourceCreateWithURL(url as CFURL, nil)
        case .memory(let data, _):
            guard !data.isEmpty else { throw ImageProcessorError.unreadableSource }
            imageSource = CGImageSourceCreateWithData(data as CFData, nil)
        }

        guard let source = imageSource, CGImageSourceGetCount(source) > 0 else {
            throw ImageProcessorError.invalidImage
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
            as? [CFString: Any] else {
            throw ImageProcessorError.invalidImage
        }

        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let bytes = try byteCount(for: input)
        try validateInput(width: width, height: height, fileBytes: bytes)

        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let isAnimated = CGImageSourceGetCount(source) > 1
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue ?? false
        let typeIdentifier = CGImageSourceGetType(source) as String?

        return HeaderInfo(
            imageSource: source,
            width: width,
            height: height,
            fileBytes: bytes,
            isAnimated: isAnimated,
            hasAlpha: hasAlpha,
            orientation: orientation,
            formatLabel: formatLabel(for: typeIdentifier),
            sourceFormat: sourceFormat(for: typeIdentifier)
        )
    }

    /// Source formats that compress mode keeps instead of converting. Other
    /// readable formats (BMP / TIFF / GIF / ICO / PSD) return nil and fall
    /// back to PNG or JPEG based on alpha.
    private static func sourceFormat(for identifier: String?) -> ImageOutputFormat? {
        guard let identifier else { return nil }
        if #available(macOS 11.0, *), let type = UTType(identifier),
           let extensionName = type.preferredFilenameExtension?.lowercased() {
            switch extensionName {
            case "jpg", "jpeg": return .jpeg
            case "png": return .png
            case "webp": return .webp
            case "heic", "heif": return .heic
            case "avif": return .avif
            default: return nil
            }
        }
        switch identifier {
        case "public.jpeg": return .jpeg
        case "public.png": return .png
        case "org.webmproject.webp": return .webp
        case "public.heic", "public.heif": return .heic
        case "public.avif": return .avif
        default: return nil
        }
    }

    private static func byteCount(for input: ImageInputSource) throws -> Int {
        switch input {
        case .file(let url):
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            guard let size = values?.fileSize, size > 0 else {
                throw ImageProcessorError.unreadableSource
            }
            return size
        case .memory(let data, _):
            guard !data.isEmpty else { throw ImageProcessorError.unreadableSource }
            return data.count
        }
    }

    private static func makeThumbnail(from source: CGImageSource) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 96
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            options as CFDictionary
        ) else { return nil }
        return NSImage(
            cgImage: thumbnail,
            size: NSSize(width: thumbnail.width, height: thumbnail.height)
        )
    }

    private static func formatLabel(for identifier: String?) -> String {
        guard let identifier else { return "IMAGE" }
        if #available(macOS 11.0, *),
           let type = UTType(identifier),
           let extensionName = type.preferredFilenameExtension {
            return extensionName.uppercased()
        }
        switch identifier {
        case "public.jpeg": return "JPEG"
        case "public.png": return "PNG"
        case "com.compuserve.gif": return "GIF"
        case "public.tiff": return "TIFF"
        case "com.microsoft.bmp": return "BMP"
        case "public.heic", "public.heif": return "HEIC"
        case "public.avif": return "AVIF"
        default: return identifier.uppercased()
        }
    }

    // MARK: EXIF orientation

    private static func uprightTransform(
        orientation: UInt32,
        width: CGFloat,
        height: CGFloat
    ) -> CGAffineTransform {
        switch orientation {
        case 2:
            return CGAffineTransform(translationX: width, y: 0).scaledBy(x: -1, y: 1)
        case 3:
            return CGAffineTransform(translationX: width, y: height).rotated(by: .pi)
        case 4:
            return CGAffineTransform(translationX: 0, y: height).scaledBy(x: 1, y: -1)
        case 5:
            // Transpose (mirror along the top-left/bottom-right diagonal).
            return CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: height, ty: width)
        case 6:
            // Rotate 90° clockwise.
            return CGAffineTransform(translationX: 0, y: width).rotated(by: -.pi / 2)
        case 7:
            // Transverse (mirror along the top-right/bottom-left diagonal).
            return CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 8:
            // Rotate 90° counter-clockwise.
            return CGAffineTransform(translationX: height, y: 0).rotated(by: .pi / 2)
        default:
            return .identity
        }
    }

    /// `CGBitmapContext` only supports premultiplied alpha; Rust expects
    /// straight alpha, so undo the premultiplication before crossing the FFI.
    private static func unpremultiply(_ data: inout Data) {
        data.withUnsafeMutableBytes { raw in
            let count = raw.count
            guard count >= 4, let baseAddress = raw.baseAddress else { return }
            let bytes = baseAddress.bindMemory(to: UInt8.self, capacity: count)
            var offset = 0
            while offset + 3 < count {
                let alpha = Int(bytes[offset + 3])
                if alpha == 0 {
                    bytes[offset] = 0
                    bytes[offset + 1] = 0
                    bytes[offset + 2] = 0
                } else if alpha < 255 {
                    bytes[offset] = UInt8(min(255, (Int(bytes[offset]) * 255 + alpha / 2) / alpha))
                    bytes[offset + 1] = UInt8(
                        min(255, (Int(bytes[offset + 1]) * 255 + alpha / 2) / alpha)
                    )
                    bytes[offset + 2] = UInt8(
                        min(255, (Int(bytes[offset + 2]) * 255 + alpha / 2) / alpha)
                    )
                }
                offset += 4
            }
        }
    }

    private static func decodePreview(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func encodeWithImageIO(
        rgba: Data,
        width: Int,
        height: Int,
        format: ImageOutputFormat,
        quality: Int
    ) throws -> Data {
        let available = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        let typeIdentifier: String
        switch format {
        case .heic:
            if available.contains("public.heic") {
                typeIdentifier = "public.heic"
            } else if available.contains("public.heif") {
                typeIdentifier = "public.heif"
            } else {
                throw ImageProcessorError.formatUnavailable(.heic)
            }
        case .avif:
            guard available.contains("public.avif") else {
                throw ImageProcessorError.formatUnavailable(.avif)
            }
            typeIdentifier = "public.avif"
        default:
            throw ImageProcessorError.formatUnavailable(format)
        }

        guard width > 0, height > 0, rgba.count == width * height * 4 else {
            throw ImageProcessorError.processingFailed("invalid RGBA buffer for ImageIO")
        }
        guard let provider = CGDataProvider(data: rgba as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(
                    rawValue: CGImageAlphaInfo.last.rawValue
                        | CGBitmapInfo.byteOrder32Big.rawValue
                ),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            throw ImageProcessorError.processingFailed("invalid RGBA buffer for ImageIO")
        }

        let data = CFDataCreateMutable(nil, 0)!
        guard let destination = CGImageDestinationCreateWithData(
            data,
            typeIdentifier as CFString,
            1,
            nil
        ) else {
            throw ImageProcessorError.formatUnavailable(format)
        }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: Double(min(100, max(1, quality))) / 100.0
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessorError.outputEncodingFailed
        }
        return data as Data
    }

    // MARK: Pure-Swift dimension math (mirrors `resize::compute_dimensions`)

    private static func swiftComputeDimensions(
        srcWidth: Int,
        srcHeight: Int,
        settings: ImageProcessSettings
    ) -> (width: Int, height: Int) {
        func clampDimension(_ value: Int) -> Int {
            min(max(value, 1), maxDimension)
        }
        func scaled(_ source: Int, _ scale: Double) -> Int {
            clampDimension(Int((Double(source) * scale).rounded()))
        }

        guard srcWidth > 0, srcHeight > 0 else {
            return (clampDimension(srcWidth), clampDimension(srcHeight))
        }

        switch settings.resizeMode {
        case .none:
            return (clampDimension(srcWidth), clampDimension(srcHeight))
        case .pixels:
            if settings.lockAspect {
                var scale = min(
                    Double(settings.targetWidth) / Double(srcWidth),
                    Double(settings.targetHeight) / Double(srcHeight)
                )
                if settings.noUpscale { scale = min(scale, 1) }
                return (scaled(srcWidth, scale), scaled(srcHeight, scale))
            }
            return (
                clampDimension(settings.targetWidth),
                clampDimension(settings.targetHeight)
            )
        case .percent:
            let percent = min(400, max(1, settings.scalePercent))
            let scale = Double(percent) / 100.0
            return (scaled(srcWidth, scale), scaled(srcHeight, scale))
        case .maxEdge:
            let longest = Double(max(srcWidth, srcHeight))
            var scale = Double(settings.maxEdge) / longest
            if settings.noUpscale { scale = min(scale, 1) }
            return (scaled(srcWidth, scale), scaled(srcHeight, scale))
        }
    }
}

// MARK: - Rust FFI (arm64 only)

#if arch(arm64) && KURO_HAS_IMAGE_CORE

extension ImageCodecBridge {
    fileprivate static func rustFormat(for format: ImageOutputFormat) -> UInt32? {
        switch format {
        case .jpeg: return 0
        case .png: return 1
        case .tiff: return 2
        case .bmp: return 3
        case .gif: return 4
        case .heic, .avif: return 5
        case .webp: return 6
        }
    }

    fileprivate static func rustResizeParams(
        settings: ImageProcessSettings
    ) -> KuroResizeParams {
        let mode: UInt32
        switch settings.resizeMode {
        case .none: mode = 0
        case .pixels: mode = 1
        case .percent: mode = 2
        case .maxEdge: mode = 3
        }

        let filter: UInt32
        switch settings.filter {
        case .lanczos3: filter = 0
        case .catmullRom: filter = 1
        case .bilinear: filter = 2
        case .nearest: filter = 3
        }

        return KuroResizeParams(
            mode: mode,
            target_width: UInt32(clamping: max(0, settings.targetWidth)),
            target_height: UInt32(clamping: max(0, settings.targetHeight)),
            scale_percent: UInt32(clamping: min(400, max(1, settings.scalePercent))),
            max_edge: UInt32(clamping: max(0, settings.maxEdge)),
            lock_aspect: settings.lockAspect ? 1 : 0,
            no_upscale: settings.noUpscale ? 1 : 0,
            filter: filter
        )
    }

    fileprivate static func rustOptions(
        format: UInt32,
        settings: ImageProcessSettings
    ) -> KuroProcessOptions {
        let pngLevel: UInt32
        switch settings.pngLevel {
        case .fast: pngLevel = 0
        case .standard: pngLevel = 1
        case .max: pngLevel = 2
        }

        return KuroProcessOptions(
            format: format,
            quality: UInt8(clamping: min(100, max(1, settings.quality))),
            png_level: pngLevel,
            png_reduce_palette: settings.pngReducePalette ? 1 : 0,
            png_max_colors: UInt16(clamping: min(256, max(2, settings.pngMaxColors))),
            png_dither: settings.pngDither ? 1 : 0,
            matte_r: settings.matte.r,
            matte_g: settings.matte.g,
            matte_b: settings.matte.b,
            webp_lossless: settings.webpLossless ? 1 : 0,
            rotate_quarter_turns: UInt8(clamping: ((settings.rotateQuarterTurns % 4) + 4) % 4),
            resize: rustResizeParams(settings: settings)
        )
    }

    fileprivate static func rustComputeDimensions(
        srcWidth: Int,
        srcHeight: Int,
        settings: ImageProcessSettings
    ) -> (width: Int, height: Int)? {
        guard srcWidth > 0, srcHeight > 0 else { return nil }
        var params = rustResizeParams(settings: settings)
        var width: UInt32 = 0
        var height: UInt32 = 0
        let status = kuro_img_compute_dimensions(
            UInt32(srcWidth),
            UInt32(srcHeight),
            &params,
            &width,
            &height
        )
        guard status == KURO_IMG_OK, width > 0, height > 0 else { return nil }
        return (Int(width), Int(height))
    }

    fileprivate static func bufferData(_ buffer: KuroImgBuffer) -> Data {
        guard buffer.len > 0, let data = buffer.data else { return Data() }
        return Data(bytes: data, count: buffer.len)
    }

    fileprivate static func errorMessage(from buffer: KuroImgBuffer) -> String {
        guard buffer.len > 0, let data = buffer.data else {
            return L("未知错误", "unknown error", "неизвестная ошибка")
        }
        let message = String(
            decoding: UnsafeBufferPointer(start: data, count: buffer.len),
            as: UTF8.self
        )
        return message.isEmpty
            ? L("未知错误", "unknown error", "неизвестная ошибка")
            : message
    }
}

#endif

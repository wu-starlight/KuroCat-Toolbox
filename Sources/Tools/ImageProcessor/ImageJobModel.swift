import Foundation
import AppKit

// MARK: - Settings model

enum ImageResizeMode: String, CaseIterable {
    case none
    case pixels
    case percent
    case maxEdge
}

enum ImageResizeFilter: String, CaseIterable {
    case lanczos3
    case catmullRom
    case bilinear
    case nearest
}

enum ImagePngLevel: String, CaseIterable {
    case fast
    case standard
    case max
}

struct ImageMatteColor: Equatable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    static let white = ImageMatteColor(r: 255, g: 255, b: 255)
    static let black = ImageMatteColor(r: 0, g: 0, b: 0)
}

/// Everything the encoder needs for one job. The same value is shared by the
/// single-image preview and the whole batch, matching Squoosh's "tune once,
/// apply to all" flow.
struct ImageProcessSettings: Equatable {
    var format: ImageOutputFormat = .jpeg
    var quality: Int = 80
    var pngLevel: ImagePngLevel = .standard
    var pngReducePalette: Bool = true
    var pngMaxColors: Int = 256
    /// Matches Squoosh: palette reduction dithers by default so enabling it
    /// does not immediately introduce visible banding.
    var pngDither: Bool = true
    /// WebP only: ignore `quality` and encode losslessly (alpha preserved).
    var webpLossless: Bool = false
    /// Clockwise quarter turns applied before resizing: 0, 1, 2 or 3.
    var rotateQuarterTurns: Int = 0
    var matte: ImageMatteColor = .white
    var resizeMode: ImageResizeMode = .none
    var targetWidth: Int = 0
    var targetHeight: Int = 0
    var scalePercent: Int = 100
    var maxEdge: Int = 0
    var lockAspect: Bool = true
    var noUpscale: Bool = true
    var filter: ImageResizeFilter = .lanczos3
    var outputSuffix: String = ImageProcessorOptions.defaultOutputSuffix
}

// MARK: - Queue item

/// One queued image. Deliberately holds only metadata plus a 96×96 thumbnail;
/// the full RGBA buffer lives in `ImageJobCoordinator` for the active item only.
final class ImageQueueItem {
    let id: UUID
    let source: ImageInputSource
    let displayName: String
    let metadata: ImageItemMetadata
    var thumbnail: NSImage?

    init(
        id: UUID = UUID(),
        source: ImageInputSource,
        displayName: String? = nil,
        metadata: ImageItemMetadata
    ) {
        self.id = id
        self.source = source
        self.displayName = displayName ?? source.filename
        self.metadata = metadata
        self.thumbnail = metadata.thumbnail
    }
}

// MARK: - Dropped batch loader

/// Expands dropped URLs and inspects metadata without touching the coordinator.
/// Safe to run on a background queue so a large folder never blocks the cat.
enum ImageDroppedBatchLoader {
    struct Result {
        let items: [ImageQueueItem]
        let failures: Int
    }

    static func inspect(_ urls: [URL]) -> Result {
        let files = ImageInputScanner.expandURLs(urls)
        var items: [ImageQueueItem] = []
        var failures = 0
        for file in files {
            let source = ImageInputSource.file(file)
            do {
                let metadata = try ImageCodecBridge.inspectMetadata(from: source)
                items.append(ImageQueueItem(source: source, metadata: metadata))
            } catch {
                failures += 1
            }
        }
        return Result(items: items, failures: failures)
    }
}

// MARK: - Export folder

/// Creates a unique wrapper folder inside the user's chosen destination so a
/// batch export never scatters files into (or overwrites) an existing folder.
enum ImageExportDirectory {
    static func makeWrapper(in parent: URL, date: Date = Date()) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let base = "KuroCat Export \(formatter.string(from: date))"
        var candidate = parent.appendingPathComponent(base, isDirectory: true)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent(
                "\(base)-\(index)",
                isDirectory: true
            )
            index += 1
        }
        try FileManager.default.createDirectory(
            at: candidate,
            withIntermediateDirectories: true
        )
        return candidate
    }
}

// MARK: - Batch summary

struct BatchExportFailure: Equatable {
    let displayName: String
    let message: String
}

struct BatchExportSummary: Equatable {
    let total: Int
    let succeeded: Int
    let failed: Int
    let cancelled: Bool
    let outputURLs: [URL]
    let failures: [BatchExportFailure]
    /// Sum of the original file sizes for the images that were written.
    let totalOriginalBytes: Int
    /// Sum of the encoded output sizes for the images that were written.
    let totalOutputBytes: Int

    /// Positive when the batch got smaller, negative when it grew.
    var totalSavedBytes: Int { totalOriginalBytes - totalOutputBytes }
}

// MARK: - Coordinator

/// Owns the queue, the single active decoded buffer, the debounced preview
/// generation token and the cancellable batch exporter.
final class ImageJobCoordinator {
    static let previewDebounceInterval: TimeInterval = 0.15
    static let maxBatchConcurrency = 2

    private(set) var items: [ImageQueueItem] = []
    private(set) var selectedID: UUID?
    var mode: ImageProcessorMode = .compress
    var settings = ImageProcessSettings()

    private let previewQueue = DispatchQueue(
        label: "com.kurocat.image.preview",
        qos: .userInitiated
    )
    private var previewWorkItem: DispatchWorkItem?

    private let generationLock = NSLock()
    private var previewGeneration: UInt64 = 0

    // The active-image cache is guarded by a condition rather than a plain
    // lock: decoding must happen outside the lock, and a concurrent request
    // for the same item waits for the in-flight decode instead of repeating it.
    private let cacheCondition = NSCondition()
    private var cachedDecoded: DecodedImagePayload?
    private var cachedDecodedID: UUID?
    private var decodingID: UUID?
    private var cacheEpoch: UInt64 = 0

    private let batchLock = NSLock()
    private var cancelRequested = false

    var activeDecodedByteCount: Int {
        cacheCondition.lock()
        defer { cacheCondition.unlock() }
        return cachedDecoded?.rgba.count ?? 0
    }

    // MARK: Effective settings

    /// Source formats unsuitable for "compress in place" fall back to PNG when
    /// the image has transparency, otherwise JPEG. Any natively supported
    /// source format (PNG / JPEG / WebP / HEIC / AVIF) is preserved.
    static func compressionFormat(for metadata: ImageItemMetadata) -> ImageOutputFormat {
        if let source = metadata.sourceFormat,
           ImageOutputFormat.availableFormats().contains(source) {
            return source
        }
        return metadata.hasAlpha ? .png : .jpeg
    }

    /// One settings value per queue item. Convert mode ignores the source
    /// format and applies the user's selected target format to everything.
    static func effectiveSettings(
        base: ImageProcessSettings,
        mode: ImageProcessorMode,
        metadata: ImageItemMetadata
    ) -> ImageProcessSettings {
        var effective = base
        if mode == .compress {
            effective.format = compressionFormat(for: metadata)
        }
        return effective
    }

    func settingsForItem(_ item: ImageQueueItem) -> ImageProcessSettings {
        Self.effectiveSettings(base: settings, mode: mode, metadata: item.metadata)
    }

    // MARK: Queue management

    @discardableResult
    func addSource(_ source: ImageInputSource, select: Bool = true) throws -> ImageQueueItem {
        let metadata = try ImageCodecBridge.inspectMetadata(from: source)
        let item = ImageQueueItem(source: source, metadata: metadata)
        items.append(item)
        if selectedID == nil || select {
            self.select(id: item.id)
        }
        return item
    }

    func addSources(_ sources: [ImageInputSource], selectFirst: Bool = true) throws {
        // Inspect everything first so a bad file cannot leave a half-added batch.
        var inspected: [ImageQueueItem] = []
        for source in sources {
            let metadata = try ImageCodecBridge.inspectMetadata(from: source)
            inspected.append(ImageQueueItem(source: source, metadata: metadata))
        }
        let hadSelection = selectedID != nil
        items.append(contentsOf: inspected)
        if !hadSelection, selectFirst, let first = inspected.first {
            select(id: first.id)
        }
    }

    /// Appends items whose metadata was already inspected off the main thread.
    @discardableResult
    func addPreparedItems(_ prepared: [ImageQueueItem], selectFirst: Bool = false) -> [ImageQueueItem] {
        guard !prepared.isEmpty else { return [] }
        let hadSelection = selectedID != nil
        items.append(contentsOf: prepared)
        if !hadSelection, selectFirst, let first = prepared.first {
            select(id: first.id)
        }
        return prepared
    }

    func select(id: UUID?) {
        if id != selectedID {
            clearDecodedCache()
        }
        selectedID = id
    }

    func removeItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        if selectedID == id {
            select(id: items.first?.id)
        }
    }

    /// Releases the queue, the active RGBA buffer and any pending preview.
    func clearAll() {
        previewWorkItem?.cancel()
        previewWorkItem = nil
        invalidatePreviews()
        items.removeAll()
        selectedID = nil
        clearDecodedCache()
        cancelBatch()
    }

    // MARK: Active decoded cache

    func decodedPayload(for id: UUID) throws -> DecodedImagePayload {
        guard let item = items.first(where: { $0.id == id }) else {
            throw ImageProcessorError.invalidImage
        }
        return try decodedPayload(for: id, source: item.source)
    }

    /// Decodes and caches a known source without touching the queue. The caller
    /// passes a source snapshot, so this is safe to call from a background queue.
    /// Only one decode runs at a time; a second request for the same item waits
    /// for that decode and then reuses its payload instead of decoding again.
    func decodedPayload(
        for id: UUID,
        source: ImageInputSource
    ) throws -> DecodedImagePayload {
        cacheCondition.lock()
        while true {
            if cachedDecodedID == id, let cached = cachedDecoded {
                cacheCondition.unlock()
                return cached
            }
            if decodingID == nil {
                // Reserve the decode slot, then decode outside the lock.
                decodingID = id
                let epoch = cacheEpoch
                cacheCondition.unlock()

                let decoded: DecodedImagePayload
                do {
                    decoded = try ImageCodecBridge.decodeUprightRGBA(from: source)
                } catch {
                    cacheCondition.lock()
                    decodingID = nil
                    cacheCondition.broadcast()
                    cacheCondition.unlock()
                    throw error
                }

                cacheCondition.lock()
                // Only publish the result if the selection has not changed
                // while decoding, so a stale item never replaces the active one.
                if cacheEpoch == epoch {
                    cachedDecoded = decoded
                    cachedDecodedID = id
                }
                decodingID = nil
                cacheCondition.broadcast()
                cacheCondition.unlock()
                return decoded
            }
            // Another decode is in flight (same or different item); wait for
            // it to finish, then re-check the cache.
            cacheCondition.wait()
        }
    }

    private func clearDecodedCache() {
        cacheCondition.lock()
        cacheEpoch &+= 1
        cachedDecoded = nil
        cachedDecodedID = nil
        cacheCondition.broadcast()
        cacheCondition.unlock()
    }

    // MARK: Debounced preview

    @discardableResult
    func nextPreviewGeneration() -> UInt64 {
        generationLock.lock()
        defer { generationLock.unlock() }
        previewGeneration &+= 1
        return previewGeneration
    }

    /// Returns true when `generation` is still the newest preview request.
    func shouldApplyPreview(generation: UInt64) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return generation == previewGeneration
    }

    private func invalidatePreviews() {
        generationLock.lock()
        previewGeneration &+= 1
        generationLock.unlock()
    }

    /// Schedules the selected item's real re-encode preview after the 150 ms
    /// debounce. Returns the generation token for the request.
    ///
    /// `items`, `selectedID` and `settings` are owned by the calling (UI)
    /// thread, so they are snapshotted here before dispatching. The preview
    /// queue must never read mutable coordinator state directly.
    @discardableResult
    func schedulePreview(_ completion: ((ProcessedImageResult?) -> Void)? = nil) -> UInt64 {
        previewWorkItem?.cancel()
        let generation = nextPreviewGeneration()

        let snapshot: (id: UUID, source: ImageInputSource, settings: ImageProcessSettings)?
        if let id = selectedID, let item = items.first(where: { $0.id == id }) {
            snapshot = (id: id, source: item.source, settings: settingsForItem(item))
        } else {
            snapshot = nil
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.shouldApplyPreview(generation: generation) else { return }
            let result: ProcessedImageResult?
            if let snapshot {
                result = self.producePreview(
                    id: snapshot.id,
                    source: snapshot.source,
                    settings: snapshot.settings
                )
            } else {
                result = nil
            }
            guard self.shouldApplyPreview(generation: generation) else { return }
            completion?(result)
        }
        previewWorkItem = work
        previewQueue.asyncAfter(
            deadline: .now() + Self.previewDebounceInterval,
            execute: work
        )
        return generation
    }

    private func producePreview(
        id: UUID,
        source: ImageInputSource,
        settings: ImageProcessSettings
    ) -> ProcessedImageResult? {
        do {
            let decoded = try decodedPayload(for: id, source: source)
            return try ImageCodecBridge.process(decoded, settings: settings)
        } catch {
            return nil
        }
    }

    // MARK: Single export

    @discardableResult
    func exportSingle(to url: URL) throws -> URL {
        guard let id = selectedID,
              let item = items.first(where: { $0.id == id }) else {
            throw ImageProcessorError.invalidImage
        }
        let decoded = try decodedPayload(for: id, source: item.source)
        let result = try ImageCodecBridge.process(decoded, settings: settingsForItem(item))
        do {
            try result.data.write(to: url, options: .atomic)
        } catch {
            throw ImageProcessorError.writeFailed(error.localizedDescription)
        }
        return url
    }

    // MARK: Batch export

    /// Exports every queued item into `directory` with at most two concurrent
    /// encode jobs. Names are resolved under a lock so files reserved earlier in
    /// the same batch can never be overwritten. The completion runs on a
    /// background queue once every job has finished (or been cancelled).
    func exportBatch(
        toDirectory directory: URL,
        progress: ((Int, Int) -> Void)? = nil,
        completion: ((BatchExportSummary) -> Void)? = nil
    ) {
        let snapshot = items
        let settings = self.settings
        let mode = self.mode
        let total = snapshot.count

        batchLock.lock()
        cancelRequested = false
        batchLock.unlock()

        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        guard total > 0 else {
            completion?(BatchExportSummary(
                total: 0,
                succeeded: 0,
                failed: 0,
                cancelled: false,
                outputURLs: [],
                failures: [],
                totalOriginalBytes: 0,
                totalOutputBytes: 0
            ))
            return
        }

        let semaphore = DispatchSemaphore(value: Self.maxBatchConcurrency)
        let group = DispatchGroup()
        let queue = DispatchQueue(
            label: "com.kurocat.image.batch",
            qos: .userInitiated,
            attributes: .concurrent
        )
        let namingLock = NSLock()
        var reserved = Set<String>()
        var completed = 0
        var succeeded = 0
        var failures: [BatchExportFailure] = []
        var outputURLs: [URL] = []
        var totalOriginalBytes = 0
        var totalOutputBytes = 0

        for item in snapshot {
            group.enter()
            queue.async {
                semaphore.wait()
                defer {
                    semaphore.signal()
                    group.leave()
                }

                if self.isBatchCancelled {
                    namingLock.lock()
                    completed += 1
                    let done = completed
                    namingLock.unlock()
                    progress?(done, total)
                    return
                }

                do {
                    let decoded = try ImageCodecBridge.decodeUprightRGBA(from: item.source)
                    let itemSettings = Self.effectiveSettings(
                        base: settings,
                        mode: mode,
                        metadata: item.metadata
                    )
                    let result = try ImageCodecBridge.process(
                        decoded,
                        settings: itemSettings
                    )

                    let outputURL: URL = {
                        namingLock.lock()
                        defer { namingLock.unlock() }
                        let resolved = ImageCodecBridge.resolveUniqueOutputURL(
                            directory: directory,
                            sourceName: item.displayName,
                            format: itemSettings.format,
                            suffix: itemSettings.outputSuffix,
                            fileExists: { name in
                                reserved.contains(name)
                                    || FileManager.default.fileExists(
                                        atPath: directory.appendingPathComponent(name).path
                                    )
                            }
                        )
                        reserved.insert(resolved.lastPathComponent)
                        return resolved
                    }()

                    try result.data.write(to: outputURL, options: .atomic)

                    namingLock.lock()
                    succeeded += 1
                    outputURLs.append(outputURL)
                    totalOriginalBytes += decoded.originalBytes
                    totalOutputBytes += result.data.count
                    namingLock.unlock()
                } catch {
                    namingLock.lock()
                    failures.append(BatchExportFailure(
                        displayName: item.displayName,
                        message: error.localizedDescription
                    ))
                    namingLock.unlock()
                }

                namingLock.lock()
                completed += 1
                let done = completed
                namingLock.unlock()
                progress?(done, total)
            }
        }

        group.notify(queue: .global(qos: .userInitiated)) { [weak self] in
            self?.batchLock.lock()
            let cancelled = self?.cancelRequested ?? false
            self?.batchLock.unlock()
            completion?(BatchExportSummary(
                total: total,
                succeeded: succeeded,
                failed: failures.count,
                cancelled: cancelled,
                outputURLs: outputURLs,
                failures: failures,
                totalOriginalBytes: totalOriginalBytes,
                totalOutputBytes: totalOutputBytes
            ))
        }
    }

    func cancelBatch() {
        batchLock.lock()
        cancelRequested = true
        batchLock.unlock()
    }

    private var isBatchCancelled: Bool {
        batchLock.lock()
        defer { batchLock.unlock() }
        return cancelRequested
    }
}

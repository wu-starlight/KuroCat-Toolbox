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
    var pngReducePalette: Bool = false
    var pngMaxColors: Int = 256
    var pngDither: Bool = false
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
}

// MARK: - Coordinator

/// Owns the queue, the single active decoded buffer, the debounced preview
/// generation token and the cancellable batch exporter.
final class ImageJobCoordinator {
    static let previewDebounceInterval: TimeInterval = 0.15
    static let maxBatchConcurrency = 2

    private(set) var items: [ImageQueueItem] = []
    private(set) var selectedID: UUID?
    var settings = ImageProcessSettings()

    private let previewQueue = DispatchQueue(
        label: "com.kurocat.image.preview",
        qos: .userInitiated
    )
    private var previewWorkItem: DispatchWorkItem?

    private let generationLock = NSLock()
    private var previewGeneration: UInt64 = 0

    private let cacheLock = NSLock()
    private var cachedDecoded: DecodedImagePayload?
    private var cachedDecodedID: UUID?

    private let batchLock = NSLock()
    private var cancelRequested = false

    var activeDecodedByteCount: Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachedDecoded?.rgba.count ?? 0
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
    private func decodedPayload(
        for id: UUID,
        source: ImageInputSource
    ) throws -> DecodedImagePayload {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedDecodedID == id, let cached = cachedDecoded {
            return cached
        }
        let decoded = try ImageCodecBridge.decodeUprightRGBA(from: source)
        cachedDecoded = decoded
        cachedDecodedID = id
        return decoded
    }

    private func clearDecodedCache() {
        cacheLock.lock()
        cachedDecoded = nil
        cachedDecodedID = nil
        cacheLock.unlock()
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
            snapshot = (id: id, source: item.source, settings: settings)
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
        guard let id = selectedID else { throw ImageProcessorError.invalidImage }
        let decoded = try decodedPayload(for: id)
        let result = try ImageCodecBridge.process(decoded, settings: settings)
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
                failures: []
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
                    let result = try ImageCodecBridge.process(decoded, settings: settings)

                    let outputURL: URL = {
                        namingLock.lock()
                        defer { namingLock.unlock() }
                        let resolved = ImageCodecBridge.resolveUniqueOutputURL(
                            directory: directory,
                            sourceName: item.displayName,
                            format: settings.format,
                            suffix: settings.outputSuffix,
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
                failures: failures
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

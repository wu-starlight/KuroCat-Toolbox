import Foundation
import Darwin

/// System "Now Playing" state (what the play/pause key controls), read through the bundled
/// `third_party/mediaremote-adapter` (`/usr/bin/perl` loads its framework; works on 15.4+, no prompt).
/// Music players and browsers register while they play; idle DAWs, calls and KuroCat do not.
///
/// `start()` runs the adapter's self-test, then keeps one `stream` process alive. `isPlaying` is
/// false whenever that stream isn't running (self-test pending or failed, stream restarting).
/// Every failure is retried with backoff, so a slow first self-test right after login is not final.
final class NowPlayingMonitor {
    private static let paths: (script: String, framework: String, testClient: String)? = {
        let b = Bundle.main
        guard let script = b.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let fw = b.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              let client = b.url(forAuxiliaryExecutable: "MediaRemoteAdapterTestClient"),
              FileManager.default.fileExists(atPath: fw.path) else { return nil }
        return (script.path, fw.path, client.path)
    }()

    private let ownBundleID = (Bundle.main.bundleIdentifier ?? "").lowercased()
    private let queue = DispatchQueue(label: "com.kurocat.nowplaying", qos: .utility)

    // Shared with the caller's thread: guarded by `lock`.
    private let lock = NSLock()
    private var wanted = false
    private var testProcess: Process?
    private var stream: Process?
    private var playing = false

    // Only touched on `queue`.
    private var verified = false             // self-test passed and the stream has not proven broken since
    private var retryDelay: TimeInterval = 2
    private var retryPending = false
    private var silentExits = 0              // consecutive stream exits before any output
    private var streamProducedOutput = false
    private var lineBuffer = Data()

    /// True while some app other than KuroCat reports active playback.
    var isPlaying: Bool {
        lock.lock(); defer { lock.unlock() }
        return playing
    }

    /// Idempotent. Safe to call every poll.
    func start() {
        lock.lock()
        let alreadyWanted = wanted
        wanted = true
        lock.unlock()
        if !alreadyWanted { queue.async { [self] in attempt() } }
    }

    /// Sends SIGTERM to the stream before returning (the adapter exits on it); doesn't wait.
    func stop() {
        lock.lock()
        wanted = false
        let proc = stream
        let test = testProcess
        testProcess = nil
        stream = nil
        playing = false
        lock.unlock()
        if let proc { Self.terminate(proc) }
        if let test { Self.terminate(test) }
    }

    private static func terminate(_ proc: Process) {
        guard proc.isRunning else { return }
        proc.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
        }
    }

    // MARK: - Private (all on `queue` unless noted)

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    /// Self-test if needed, then launch the stream. Any failure schedules another attempt.
    private func attempt() {
        guard withLock({ wanted && stream == nil }) else { return }
        if !verified {
            verified = runSelfTest()
            guard verified else { return scheduleAttempt(maxDelay: 600) }
            retryDelay = 2
        }
        launchStream()
    }

    private func scheduleAttempt(maxDelay: TimeInterval) {
        guard !retryPending else { return }
        retryPending = true
        let delay = min(retryDelay, maxDelay)
        retryDelay = min(delay * 2, maxDelay)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.retryPending = false
            self.attempt()
        }
    }

    /// `/usr/bin/perl` is what still gets MediaRemote access on 15.4+, so the adapter runs under it.
    private static func adapterProcess(_ args: [String]) -> Process {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = args
        proc.standardError = FileHandle.nullDevice
        return proc
    }

    private func runSelfTest() -> Bool {
        guard let p = Self.paths else { return false }
        let proc = Self.adapterProcess([p.script, p.framework, p.testClient, "test"])
        proc.standardOutput = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in done.signal() }
        lock.lock()
        guard wanted else { lock.unlock(); return false }
        do { try proc.run(); testProcess = proc } catch { lock.unlock(); return false }
        lock.unlock()
        defer { withLock { if testProcess === proc { testProcess = nil } } }
        if done.wait(timeout: .now() + 8) == .timedOut {
            Self.terminate(proc)
            return false
        }
        return proc.terminationStatus == 0
    }

    private func launchStream() {
        guard let p = Self.paths else { return }
        // --allow-missing-title: untagged local files have no title but still count as playing.
        let proc = Self.adapterProcess([p.script, p.framework, "stream",
                                        "--no-diff", "--no-artwork", "--allow-missing-title", "--debounce=200"])
        let out = Pipe()
        proc.standardOutput = out
        proc.terminationHandler = { [weak self] finished in
            out.fileHandleForReading.readabilityHandler = nil
            guard let self else { return }
            self.queue.async { self.streamExited(finished) }
        }

        lock.lock()
        defer { lock.unlock() }
        guard wanted && stream == nil else { return }
        do {
            try proc.run()
        } catch {
            verified = false
            scheduleAttempt(maxDelay: 600)
            return
        }
        stream = proc
        out.fileHandleForReading.readabilityHandler = { [weak self, weak proc] h in
            do {
                guard let chunk = try h.read(upToCount: 65536), !chunk.isEmpty else {
                    h.readabilityHandler = nil
                    return
                }
                guard let self, let proc else {
                    h.readabilityHandler = nil
                    return
                }
                self.queue.async { self.consume(chunk, from: proc) }
            } catch {
                h.readabilityHandler = nil
            }
        }
        lineBuffer.removeAll()
        streamProducedOutput = false
    }

    private func streamExited(_ finished: Process) {
        lock.lock()
        guard stream === finished else { lock.unlock(); return }  // stopped on purpose
        stream = nil
        playing = false
        let restart = wanted
        lock.unlock()
        silentExits = streamProducedOutput ? 0 : silentExits + 1
        if silentExits >= 3 {  // e.g. a macOS update closed the route: self-test again before relaunching
            silentExits = 0
            verified = false
        }
        if restart { scheduleAttempt(maxDelay: 60) }
    }

    /// Ignores output from a stream that has since been stopped or replaced.
    private func consume(_ chunk: Data, from proc: Process) {
        guard withLock({ stream === proc }) else { return }
        lineBuffer.append(chunk)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let line = lineBuffer.subdata(in: lineBuffer.startIndex..<nl)
            lineBuffer.removeSubrange(lineBuffer.startIndex...nl)
            handle(line, from: proc)
        }
    }

    private func handle(_ line: Data, from proc: Process) {
        guard !line.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        retryDelay = 2  // stream is healthy
        streamProducedOutput = true
        // `--no-diff`: every update is the full current state; a missing/null payload = nothing playing.
        let now = Self.isActivePlayback(obj["payload"] as? [String: Any], ownBundleID: ownBundleID)
        withLock { if stream === proc { playing = now } }
    }

    /// Playing only when `playing == true` and the rate (if reported) is above zero. Safari was seen
    /// sending `playing: true, playbackRate: 0` right after pausing. Muted media still counts.
    private static func isActivePlayback(_ payload: [String: Any]?, ownBundleID: String) -> Bool {
        guard let p = payload, (p["playing"] as? Bool) == true else { return false }
        if let rate = p["playbackRate"] as? Double, rate <= 0 { return false }
        let ids = [p["bundleIdentifier"], p["parentApplicationBundleIdentifier"]]
            .compactMap { ($0 as? String)?.lowercased() }
        if !ownBundleID.isEmpty && ids.contains(ownBundleID) { return false }
        return true
    }
}

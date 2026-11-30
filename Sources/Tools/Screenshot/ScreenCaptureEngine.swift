import AppKit
import CoreGraphics
import ScreenCaptureKit

// MARK: - Capture result

@available(macOS 14.0, *)
struct ScreenCaptureResult {
    let screenFrame: CGRect
    let scale: CGFloat
    let image: CGImage
    let windows: [CaptureWindowInfo]
}

// MARK: - Engine

/// ScreenCaptureKit needs macOS 14. ScreenCaptureKit is weak-linked, and every
/// symbol below stays inside `@available(macOS 14.0, *)`, so the macOS 11
/// binary launches normally even though the framework is absent.
@available(macOS 14.0, *)
enum ScreenCaptureEngine {
    // MARK: Permission

    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openPermissionSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Windows

    /// On-screen windows in front-to-back order, converted to AppKit global
    /// coordinates and filtered by the KuroCat exclusion rules.
    @MainActor
    static func windowInfos(
        keepingWindowNumbers: Set<CGWindowID>,
        includeKuroCat: Bool,
        excludedWindowNumbers: Set<CGWindowID>
    ) -> [CaptureWindowInfo] {
        guard let mainScreenFrame = NSScreen.screens.first?.frame,
              let rawList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]] else {
            return []
        }

        let ownPID = getpid()
        var result: [CaptureWindowInfo] = []

        for info in rawList {
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let alpha = info[kCGWindowAlpha as String] as? Double,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let quartzRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  CaptureWindowFilter.isSnappable(
                    layer: layer,
                    alpha: alpha,
                    width: quartzRect.width,
                    height: quartzRect.height
                  ) else {
                continue
            }

            let windowNumber = CGWindowID(number)
            let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t
            if ownerPID == ownPID {
                if includeKuroCat {
                    if excludedWindowNumbers.contains(windowNumber) { continue }
                } else if !keepingWindowNumbers.contains(windowNumber) {
                    continue
                }
            }

            let ownerName = info[kCGWindowOwnerName as String] as? String ?? ""
            result.append(CaptureWindowInfo(
                windowNumber: Int(windowNumber),
                ownerName: ownerName,
                frame: CaptureCoordinates.appKitRect(
                    fromQuartz: quartzRect,
                    mainScreenFrame: mainScreenFrame
                )
            ))
        }

        return result
    }

    // MARK: Capture

    @MainActor
    static func capture(
        keepingWindowNumbers: Set<CGWindowID>,
        includeKuroCat: Bool,
        excludedWindowNumbers: Set<CGWindowID>
    ) async throws -> [ScreenCaptureResult] {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        let ownPID = getpid()
        let excludedWindows = content.windows.filter { window in
            if excludedWindowNumbers.contains(window.windowID) { return true }
            guard window.owningApplication?.processID == ownPID else { return false }
            if includeKuroCat { return false }
            return !keepingWindowNumbers.contains(window.windowID)
        }

        var specs: [(screen: NSScreen, display: SCDisplay)] = []
        for screen in NSScreen.screens {
            guard let number = displayID(of: screen),
                  let display = content.displays.first(where: { $0.displayID == number }) else {
                continue
            }
            specs.append((screen, display))
        }

        guard !specs.isEmpty else {
            throw Self.error("No capturable display found")
        }

        let windowInfos = self.windowInfos(
            keepingWindowNumbers: keepingWindowNumbers,
            includeKuroCat: includeKuroCat,
            excludedWindowNumbers: excludedWindowNumbers
        )

        let images = try await withThrowingTaskGroup(
            of: (Int, CGImage).self
        ) { group -> [Int: CGImage] in
            for (index, spec) in specs.enumerated() {
                let screenFrame = spec.screen.frame
                let scale = spec.screen.backingScaleFactor
                let display = spec.display
                let excluded = excludedWindows
                group.addTask {
                    let image = try await captureImage(
                        display: display,
                        excluding: excluded,
                        frame: screenFrame,
                        scale: scale
                    )
                    return (index, image)
                }
            }

            var collected: [Int: CGImage] = [:]
            for try await (index, image) in group {
                collected[index] = image
            }
            return collected
        }

        var results: [ScreenCaptureResult] = []
        for (index, spec) in specs.enumerated() {
            guard let image = images[index] else {
                throw Self.error("A display failed to capture")
            }
            let clippedWindows = windowInfos.compactMap { info -> CaptureWindowInfo? in
                let intersection = info.frame.intersection(spec.screen.frame)
                guard !intersection.isNull,
                      intersection.width >= 16,
                      intersection.height >= 16 else {
                    return nil
                }
                return CaptureWindowInfo(
                    windowNumber: info.windowNumber,
                    ownerName: info.ownerName,
                    frame: intersection
                )
            }
            results.append(ScreenCaptureResult(
                screenFrame: spec.screen.frame,
                scale: spec.screen.backingScaleFactor,
                image: image,
                windows: clippedWindows
            ))
        }

        return results
    }

    // MARK: Private

    nonisolated private static func captureImage(
        display: SCDisplay,
        excluding windows: [SCWindow],
        frame: CGRect,
        scale: CGFloat
    ) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((frame.width * scale).rounded()))
        configuration.height = max(1, Int((frame.height * scale).rounded()))
        configuration.showsCursor = false
        configuration.scalesToFit = false
        configuration.queueDepth = 1

        let filter = SCContentFilter(display: display, excludingWindows: windows)
        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
    }

    private static func error(_ message: String) -> NSError {
        NSError(
            domain: "KuroCat.ScreenCapture",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

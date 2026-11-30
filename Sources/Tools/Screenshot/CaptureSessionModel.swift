import Foundation
import CoreGraphics

// MARK: - Screen geometry

struct CaptureWindowInfo: Equatable {
    let windowNumber: Int
    let ownerName: String
    let frame: CGRect
}

struct CaptureScreenGeometry: Equatable {
    let frame: CGRect
    let scale: CGFloat
    /// Windows in front-to-back (Z-order) order.
    let windows: [CaptureWindowInfo]
}

// MARK: - Selection state machine

enum CapturePhase: Equatable {
    case detecting
    case dragging
    case selected
    case annotating
}

enum SelectionHandle: CaseIterable, Equatable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

struct CaptureSessionModel: Equatable {
    static let clickTolerance: CGFloat = 3

    var screens: [CaptureScreenGeometry]
    var phase: CapturePhase
    var selection: CGRect
    var activeScreenIndex: Int
    var highlightedFrame: CGRect

    private var dragOrigin: CGPoint
    private var lastPoint: CGPoint
    private var startRect: CGRect
    private var activeHandle: SelectionHandle?
    private var isMoving: Bool
    private var didDrag: Bool

    init(screens: [CaptureScreenGeometry], cursor: CGPoint) {
        self.screens = screens
        let index = screens.firstIndex { $0.frame.contains(cursor) } ?? 0
        self.activeScreenIndex = screens.isEmpty ? 0 : index
        self.phase = .detecting
        self.selection = .zero
        self.dragOrigin = cursor
        self.lastPoint = cursor
        self.startRect = .zero
        self.activeHandle = nil
        self.isMoving = false
        self.didDrag = false
        let screenFrame = screens.isEmpty ? .zero : screens[index].frame
        self.highlightedFrame = Self.hitWindow(at: cursor, in: screens[safe: index])?.frame
            ?? screenFrame
    }

    // MARK: Static helpers

    static func hitWindow(at point: CGPoint, in screen: CaptureScreenGeometry?) -> CaptureWindowInfo? {
        guard let screen else { return nil }
        return screen.windows.first { $0.frame.contains(point) }
    }

    static func normalize(_ rect: CGRect) -> CGRect {
        rect.standardized
    }

    static func clamped(_ rect: CGRect, to screen: CGRect) -> CGRect {
        let normalized = rect.standardized
        let intersection = normalized.intersection(screen)
        guard !intersection.isNull, !intersection.isEmpty else { return .zero }
        return intersection
    }

    static func handles(for rect: CGRect, size: CGFloat) -> [SelectionHandle: CGRect] {
        let r = rect.standardized
        let points: [SelectionHandle: CGPoint] = [
            .topLeft: CGPoint(x: r.minX, y: r.maxY),
            .top: CGPoint(x: r.midX, y: r.maxY),
            .topRight: CGPoint(x: r.maxX, y: r.maxY),
            .right: CGPoint(x: r.maxX, y: r.midY),
            .bottomRight: CGPoint(x: r.maxX, y: r.minY),
            .bottom: CGPoint(x: r.midX, y: r.minY),
            .bottomLeft: CGPoint(x: r.minX, y: r.minY),
            .left: CGPoint(x: r.minX, y: r.midY)
        ]
        var result: [SelectionHandle: CGRect] = [:]
        for (handle, center) in points {
            result[handle] = CGRect(
                x: center.x - size / 2,
                y: center.y - size / 2,
                width: size,
                height: size
            )
        }
        return result
    }

    // MARK: Screen access

    private var currentScreenFrame: CGRect {
        guard screens.indices.contains(activeScreenIndex) else {
            return screens.first?.frame ?? .zero
        }
        return screens[activeScreenIndex].frame
    }

    private var currentScreen: CaptureScreenGeometry? {
        screens[safe: activeScreenIndex]
    }

    // MARK: Pointer handling

    mutating func hover(at point: CGPoint) {
        guard phase == .detecting else { return }
        guard let screen = screens.first(where: { $0.frame.contains(point) }) else { return }
        highlightedFrame = Self.hitWindow(at: point, in: screen)?.frame ?? screen.frame
    }

    mutating func pointerDown(at point: CGPoint) {
        dragOrigin = point
        lastPoint = point
        startRect = selection
        didDrag = false

        switch phase {
        case .selected:
            if let handle = handle(at: point) {
                activeHandle = handle
                isMoving = false
            } else if selection.contains(point) {
                activeHandle = nil
                isMoving = true
            }
        case .detecting, .dragging, .annotating:
            break
        }
    }

    mutating func pointerDragged(to point: CGPoint) {
        switch phase {
        case .detecting:
            guard distance(from: dragOrigin, to: point) > Self.clickTolerance else { return }
            phase = .dragging
            didDrag = true
            updateDragSelection(to: point)
        case .dragging:
            updateDragSelection(to: point)
        case .selected:
            if activeHandle != nil {
                resizeSelection(to: point)
            } else if isMoving {
                let delta = CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y)
                moveSelection(by: delta)
                lastPoint = point
            }
        case .annotating:
            break
        }
    }

    mutating func pointerUp(at point: CGPoint) {
        switch phase {
        case .dragging:
            phase = .selected
        case .detecting:
            if !didDrag {
                let screenFrame = currentScreen?.frame ?? .zero
                let target = highlightedFrame.isEmpty ? screenFrame : highlightedFrame
                selection = Self.clamped(target, to: screenFrame)
                phase = .selected
            }
        case .selected, .annotating:
            break
        }
        activeHandle = nil
        isMoving = false
        didDrag = false
    }

    private mutating func updateDragSelection(to point: CGPoint) {
        let rect = CGRect(
            x: min(dragOrigin.x, point.x),
            y: min(dragOrigin.y, point.y),
            width: abs(point.x - dragOrigin.x),
            height: abs(point.y - dragOrigin.y)
        )
        selection = Self.clamped(rect, to: currentScreenFrame)
    }

    // MARK: Handles and transforms

    mutating func handle(at point: CGPoint) -> SelectionHandle? {
        guard phase == .selected else { return nil }
        let rects = Self.handles(for: selection, size: 10)
        return SelectionHandle.allCases.first { rects[$0]?.contains(point) ?? false }
    }

    mutating func beginResize(_ handle: SelectionHandle, at point: CGPoint) {
        phase = .selected
        activeHandle = handle
        isMoving = false
        startRect = selection
        dragOrigin = point
    }

    mutating func beginMove(at point: CGPoint) {
        phase = .selected
        activeHandle = nil
        isMoving = true
        startRect = selection
        dragOrigin = point
    }

    mutating func moveSelection(by delta: CGSize) {
        let moved = selection.offsetBy(dx: delta.width, dy: delta.height)
        selection = clampKeepingSize(moved, to: currentScreenFrame)
    }

    mutating func resizeSelection(to point: CGPoint) {
        guard let handle = activeHandle else { return }
        var minX = startRect.minX
        var maxX = startRect.maxX
        var minY = startRect.minY
        var maxY = startRect.maxY

        switch handle {
        case .topLeft:
            minX = point.x; maxY = point.y
        case .top:
            maxY = point.y
        case .topRight:
            maxX = point.x; maxY = point.y
        case .right:
            maxX = point.x
        case .bottomRight:
            maxX = point.x; minY = point.y
        case .bottom:
            minY = point.y
        case .bottomLeft:
            minX = point.x; minY = point.y
        case .left:
            minX = point.x
        }

        let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        selection = Self.clamped(rect, to: currentScreenFrame)
    }

    mutating func nudgeSelection(dx: CGFloat, dy: CGFloat) {
        moveSelection(by: CGSize(width: dx, height: dy))
    }

    /// Makes `index` the screen that pointer drags and clamping target.
    mutating func activateScreen(_ index: Int) {
        guard screens.indices.contains(index) else { return }
        activeScreenIndex = index
        if phase == .detecting {
            highlightedFrame = screens[index].frame
        }
    }

    mutating func setAnnotating(_ on: Bool) {
        activeHandle = nil
        isMoving = false
        phase = on ? .annotating : .selected
    }

    mutating func resetToDetecting() {
        phase = .detecting
        selection = .zero
        activeHandle = nil
        isMoving = false
        didDrag = false
        highlightedFrame = currentScreenFrame
    }

    // MARK: Private

    private func clampKeepingSize(_ rect: CGRect, to screen: CGRect) -> CGRect {
        let width = min(rect.width, screen.width)
        let height = min(rect.height, screen.height)
        let maxX = max(screen.minX, screen.maxX - width)
        let maxY = max(screen.minY, screen.maxY - height)
        let x = max(screen.minX, min(rect.minX, maxX))
        let y = max(screen.minY, min(rect.minY, maxY))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func distance(from a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

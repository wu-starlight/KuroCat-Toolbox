import Foundation
import AppKit
import UniformTypeIdentifiers

private struct RenderedPose {
    struct ForegroundAppearance: Equatable {
        let coat: CatCoatTheme
        let skinId: String
        let eyes: EyeColorTheme
        let tabletKeyboard: KeyboardTheme?
        let size: CGSize
        let flipped: Bool
        let rotationDeg: CGFloat
        let whiteOutline: Bool
        let overrideSkinIris: Bool
        let tabletActive: Bool
    }

    struct Appearance: Equatable {
        let foreground: ForegroundAppearance
        let keyboard: KeyboardTheme
        let keyboardSkinId: String
        let showsLegends: Bool
        let levelKeyboard: Bool
        let marqueeMode: Int
        let captureMode: Int
        let showEditControls: Bool
        let language: String
    }

    let appearance: Appearance
    let marqueeBucket: Int
    let hasEffects: Bool
    let head: CGPoint
    let tail: CGPoint
    let tailBend: CGPoint
    let leftPaw: CGPoint
    let rightPaw: CGPoint
    let eyeClosure: CGFloat
    let headTurn: CGPoint
    let headTilt: CGFloat
    let eyeGaze: CGPoint
    let mouseOffset: CGPoint
    let mousePressLeft: CGFloat
    let mousePressRight: CGFloat
    let mousePressMiddle: CGFloat
    let trackpadActive: Bool
    let pawOnMouse: Bool
    let hindFoot: CGPoint
    let hindFootActive: CGFloat
    let yawnAmount: CGFloat
    let earFold: CGFloat
    let earTwitch: CGFloat
    let pupilScale: CGFloat
    let bodyTilt: CGFloat
    let bodySquash: CGFloat
    let lieIntensity: CGFloat
    let anger: CGFloat
    let dizzy: CGFloat
    let petIntensity: CGFloat
    let douniLoaf: CGFloat
    let douniMouse: CGFloat
    let douniLeftRaise: CGFloat
    let douniRightRaise: CGFloat
    let douniLeftTarget: CGPoint
    let douniRightTarget: CGPoint
    let douniBreath: CGFloat
    let douniAccentBucket: Int
    let hunt: CGFloat
    let tabletNib: CGPoint
    let tabletPress: CGFloat
    let toastActive: Bool
    let toastProgress: CGFloat
    let showPermissionPill: Bool
    let permissionPillText: String

    init(physics: CatPhysics, settings: CatSettings, skin: SkinSpec, size: CGSize,
         showPermissionPill: Bool, permissionPillText: String,
         toastActive: Bool = false, toastProgress: CGFloat = 0) {
        let coat = settings.coatTheme
        let tabletActive = physics.isTabletActive
        let kbTheme = settings.keyboardTheme
        let fgAppearance = ForegroundAppearance(
            coat: coat,
            skinId: skin.id,
            eyes: settings.eyeTheme,
            tabletKeyboard: tabletActive ? kbTheme : nil,
            size: size,
            flipped: settings.flipHorizontal,
            rotationDeg: settings.rotationDeg,
            whiteOutline: settings.whiteOutline,
            overrideSkinIris: settings.overrideSkinIris,
            tabletActive: tabletActive
        )
        appearance = Appearance(
            foreground: fgAppearance,
            keyboard: kbTheme,
            keyboardSkinId: settings.activeKeyboardSkin.id,
            showsLegends: settings.showKeyLegends,
            levelKeyboard: settings.levelKeyboard,
            marqueeMode: settings.marqueeMode.rawValue,
            captureMode: settings.obsCaptureMode,
            showEditControls: settings.isEditMode,
            language: settings.language
        )

        let scruff = physics.scruffDrag.value
        let loaf = physics.douniLoafBlend.value
        let asleep = physics.sleepiness >= 0.95
        let usesDouniDesk = (skin.renderStyle == .douni || skin.renderStyle == .beagle)
        let keyboardVisible = usesDouniDesk ? (loaf < 0.99 && scruff < 0.99) : (scruff * 2.6 < 0.99)
        marqueeBucket = (settings.showsKeyboardMarquee && keyboardVisible && !physics.holdsGamepad)
            ? CatRenderer.marqueeBucket(phase: physics.marqueePhase, asleep: asleep)
            : -1

        let pet = max(physics.petHeadIntensity, physics.petBodyIntensity)
        hasEffects = !physics.sparkles.isEmpty
            || !physics.floatingKeycaps.isEmpty || !physics.keyGlow.isEmpty
            || !physics.tabletTrail.isEmpty || physics.kbSparkTimer > 0.005
            || physics.angerIntensity.value > 0.02 || physics.dizzyIntensity.value > 0.02
            || physics.scruffDizzyIntensity.value > 0.02
            || physics.huntIntensity.value > 0.02
            || scruff > 0.02 || physics.isChangingLie
            || abs(physics.scruffSwing.value) > 0.01 || abs(physics.scruffSwingY.value) > 0.01
            || abs(physics.scruffTailSwing.value) > 0.01
            || (loaf > 0.005 && loaf < 0.995)
            || abs(physics.douniLoafBlend.velocity) > 0.02
            || abs(physics.douniLeftRaise.velocity) > 0.05 || abs(physics.douniRightRaise.velocity) > 0.05
            || abs(physics.douniMouseBlend.velocity) > 0.05
            || abs(physics.kbImpactY.value) > 0.01 || abs(physics.kbImpactTilt.value) > 0.01
            || pet > 0.02
            || toastActive

        head = CatRenderer.headPosition(physics, skin: skin)
        let tailCurve = CatRenderer.tailCurve(physics)
        tail = tailCurve.tip
        tailBend = tailCurve.control2
        leftPaw = physics.leftPaw.point
        rightPaw = physics.rightPaw.point
        eyeClosure = physics.effectiveEyeClosure
        headTurn = CGPoint(x: physics.headYaw.value, y: physics.headPitch.value)
        headTilt = physics.headTilt.value
        eyeGaze = physics.eyeGaze.point
        mouseOffset = physics.mouseOffset.point
        mousePressLeft = physics.mousePressLeft.value
        mousePressRight = physics.mousePressRight.value
        mousePressMiddle = physics.mousePressMiddle.value
        trackpadActive = physics.isTrackpadActive
        pawOnMouse = physics.leftPawOnMouse
        hindFoot = physics.hindFoot.point
        hindFootActive = physics.hindFootActive.value
        yawnAmount = physics.yawnAmount
        earFold = physics.earFold.value
        earTwitch = physics.earTwitch.value
        pupilScale = physics.pupilScale.value
        bodyTilt = physics.bodyTilt.value
        bodySquash = physics.bodySquash.value
        lieIntensity = physics.lieIntensity.value
        anger = physics.angerIntensity.value
        dizzy = max(physics.dizzyIntensity.value, physics.scruffDizzyIntensity.value)
        petIntensity = pet
        douniLoaf = loaf
        douniMouse = physics.douniMouseBlend.value
        douniLeftRaise = physics.douniLeftRaise.value
        douniRightRaise = physics.douniRightRaise.value
        douniLeftTarget = physics.douniLeftKeyTarget.point
        douniRightTarget = physics.douniRightKeyTarget.point
        if usesDouniDesk && loaf > 0.85 {
            douniBreath = sin(physics.time * (asleep ? 1.7 : 2.3))
            douniAccentBucket = (asleep || pet > 0.05) ? Int((physics.time * (asleep ? 15.0 : 24.0)).rounded()) : 0
        } else {
            douniBreath = 0
            douniAccentBucket = 0
        }
        hunt = physics.huntIntensity.value
        tabletNib = physics.tabletNib.point
        tabletPress = physics.tabletPenPress.value
        self.toastActive = toastActive
        self.toastProgress = toastProgress
        self.showPermissionPill = showPermissionPill
        self.permissionPillText = showPermissionPill ? permissionPillText : ""
    }

    func foregroundDiffers(from previous: RenderedPose) -> Bool {
        if appearance.foreground != previous.appearance.foreground || hasEffects || previous.hasEffects
            || pawOnMouse != previous.pawOnMouse || douniAccentBucket != previous.douniAccentBucket {
            return true
        }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        // Estimate how far visible features moved in canvas coordinates, then convert to screen points.
        let movement = max(distance(head, previous.head),
                           distance(tail, previous.tail),
                           distance(tailBend, previous.tailBend),
                           distance(leftPaw, previous.leftPaw),
                           distance(rightPaw, previous.rightPaw),
                           abs(eyeClosure - previous.eyeClosure) * 40,
                           distance(headTurn, previous.headTurn) * 24,
                           abs(headTilt - previous.headTilt) * 52,
                           distance(eyeGaze, previous.eyeGaze) * 10,
                           distance(mouseOffset, previous.mouseOffset),
                           distance(hindFoot, previous.hindFoot) * max(hindFootActive, previous.hindFootActive),
                           abs(hindFootActive - previous.hindFootActive) * 30,
                           abs(yawnAmount - previous.yawnAmount) * 25,
                           abs(earFold - previous.earFold) * 25,
                           abs(earTwitch - previous.earTwitch) * 18,
                           abs(pupilScale - previous.pupilScale) * 20,
                           abs(bodyTilt - previous.bodyTilt) * 45,
                           abs(bodySquash - previous.bodySquash) * 40,
                           abs(lieIntensity - previous.lieIntensity) * 60,
                           abs(anger - previous.anger) * 20,
                           abs(dizzy - previous.dizzy) * 25,
                           abs(petIntensity - previous.petIntensity) * 15,
                           abs(douniLoaf - previous.douniLoaf) * 90,
                           abs(douniMouse - previous.douniMouse) * 50,
                           abs(douniLeftRaise - previous.douniLeftRaise) * 55,
                           abs(douniRightRaise - previous.douniRightRaise) * 55,
                           distance(douniLeftTarget, previous.douniLeftTarget) * 0.4,
                           distance(douniRightTarget, previous.douniRightTarget) * 0.4,
                           abs(douniBreath - previous.douniBreath) * 15,
                           abs(hunt - previous.hunt) * 40,
                           distance(tabletNib, previous.tabletNib),
                           abs(tabletPress - previous.tabletPress) * 20)
        let scale = max(appearance.foreground.size.width / CatPhysics.canvasSize.width,
                        appearance.foreground.size.height / CatPhysics.canvasSize.height)
        return movement * scale >= 0.65
    }

    func visiblyDiffers(from previous: RenderedPose) -> Bool {
        if marqueeBucket != previous.marqueeBucket
            || appearance != previous.appearance
            || toastActive != previous.toastActive
            || abs(toastProgress - previous.toastProgress) > 0.004
            || showPermissionPill != previous.showPermissionPill
            || permissionPillText != previous.permissionPillText
            || trackpadActive != previous.trackpadActive {
            return true
        }
        let scale = max(appearance.foreground.size.width / CatPhysics.canvasSize.width,
                        appearance.foreground.size.height / CatPhysics.canvasSize.height)
        let pressMovement = max(abs(mousePressLeft - previous.mousePressLeft),
                                abs(mousePressRight - previous.mousePressRight),
                                abs(mousePressMiddle - previous.mousePressMiddle)) * 20
        if pressMovement * scale >= 0.65 {
            return true
        }
        return foregroundDiffers(from: previous)
    }
}

final class CatCanvasView: NSView {
    private static let fgColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private enum ActiveCursor { case arrow, openHand, pointingHand, crosshair, closedHand }

    let physics = CatPhysics()
    var onRequestPermission: (() -> Void)?
    var onRightClickMenu: ((NSEvent) -> Void)?
    var onUserInteraction: (() -> Void)?
    /// A `.kurocat` dropped onto the cat is imported and worn right away.
    var onDropSkinFiles: (([URL]) -> Void)?
    /// Supported image files (or folders) may also be dropped onto the cat
    /// when the image processor is available and enabled.
    var canAcceptImageDrop: (() -> Bool)?
    var onDropImageFiles: (([URL]) -> Void)?

    /// Extra transparent space reserved above the cat canvas, so the hourly
    /// toast pill (60pt above the head) never gets clipped by the view bounds.
    static let contentTopInset: CGFloat = 64

    private var lastHoverCanvasPt: CGPoint?
    private var isDragging = false
    private var cachedDropKind: CatFileDropKind?
    private var cachedDropPasteboardChangeCount: Int = -1
    private var cachedFileDragBoardChangeCount: Int = -1
    private var cachedFileDragHasImageCandidate = false
    private var pendingDoubleClickToggle = false
    private var doubleClickDownScreenPt: CGPoint = .zero
    private var isRotating = false
    private var rotateStartMouseAngle: CGFloat = 0
    private var rotateStartDeg: CGFloat = 0
    private var rotateDragged = false
    private var activeResizeCorner: Int = -1 // -1 = none, 0=TL, 1=TR, 2=BL, 3=BR
    private var resizeAnchorScreenPt: CGPoint = .zero
    private var resizeStartFrame: CGRect = .zero
    private var dragStartScreenPt: CGPoint = .zero
    private var dragStartWindowOrigin: CGPoint = .zero
    private var activeCursor: ActiveCursor = .arrow
    private var lastHoverWasInside = false
    private var lastDrawnPose: RenderedPose?
    private var cachedForegroundImage: CGImage?
    private var cachedForegroundPose: RenderedPose?
    private var cachedForegroundBackingScale: CGFloat = 0

    // MARK: - Toast (drawn directly on the canvas, above the cat's head)
    private var toastText: String? = nil
    private var toastProgress: CGFloat = 0
    private var toastPhase: Double = 0
    private let toastFadeIn: Double = 0.4
    private let toastHold: Double = 4.2
    private let toastFadeOut: Double = 0.4
    var toastActive: Bool { toastText != nil }
    var forceClickThroughForModal = false

    var isDraggingOrResizing: Bool { isDragging || isRotating || activeResizeCorner >= 0 }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        let totalCanvasH = CatPhysics.canvasSize.height + CatCanvasView.contentTopInset
        let scaleX = bounds.width / CatPhysics.canvasSize.width
        let scaleY = bounds.height / totalCanvasH
        ctx.saveGState()
        ctx.scaleBy(x: scaleX, y: scaleY)
        // Shift the cat down, leaving transparent headroom above for the toast
        ctx.translateBy(x: 0, y: CatCanvasView.contentTopInset)

        let settings = CatSettings.shared
        let skin = settings.activeSkin
        let status = InputEngine.shared.status
        let showPill = status.needsAttention
        let pillText = status.permissionPillText
        let currentPose = RenderedPose(physics: physics, settings: settings, skin: skin, size: bounds.size,
                                       showPermissionPill: showPill, permissionPillText: pillText,
                                       toastActive: toastActive, toastProgress: toastProgress)

        if physics.sleepiness >= 0.95,
           CatRenderer.canSplitLayers(physics: physics, skin: skin),
           settings.showsKeyboardMarquee,
           !currentPose.hasEffects {
            let backingScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            let needRebuild: Bool = {
                guard cachedForegroundImage != nil,
                      let fgPose = cachedForegroundPose,
                      cachedForegroundBackingScale == backingScale else { return true }
                return currentPose.foregroundDiffers(from: fgPose)
            }()
            if needRebuild {
                cachedForegroundImage = renderForegroundBitmap(backingScale: backingScale)
                cachedForegroundPose = currentPose
                cachedForegroundBackingScale = backingScale
            }
            if let fgImage = cachedForegroundImage {
                CatRenderer.drawBackdrop(in: ctx, physics: physics)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CatPhysics.canvasSize.height)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(fgImage, in: CGRect(origin: .zero, size: CatPhysics.canvasSize))
                ctx.restoreGState()
                CatRenderer.drawOverlays(in: ctx, showPermissionPill: showPill, permissionPillText: pillText)
                if toastActive, let text = toastText {
                    drawToastPill(in: ctx, text: text, alpha: toastProgress)
                }
                lastDrawnPose = currentPose
                ctx.restoreGState()
                return
            }
        }

        cachedForegroundImage = nil
        cachedForegroundPose = nil
        CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: showPill,
                         permissionPillText: pillText)
        if toastActive, let text = toastText {
            drawToastPill(in: ctx, text: text, alpha: toastProgress)
        }
        lastDrawnPose = currentPose
        ctx.restoreGState()
    }

    private func renderForegroundBitmap(backingScale: CGFloat) -> CGImage? {
        let scale = bounds.width / CatPhysics.canvasSize.width
        let pxW = max(1, Int((CatPhysics.canvasSize.width * scale * backingScale).rounded()))
        let pxH = max(1, Int((CatPhysics.canvasSize.height * scale * backingScale).rounded()))
        guard let offCtx = CGContext(data: nil, width: pxW, height: pxH,
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: Self.fgColorSpace,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        offCtx.translateBy(x: 0, y: CGFloat(pxH))
        offCtx.scaleBy(x: CGFloat(pxW) / CatPhysics.canvasSize.width,
                       y: -CGFloat(pxH) / CatPhysics.canvasSize.height)
        CatRenderer.drawForeground(in: offCtx, physics: physics)
        return offCtx.makeImage()
    }

    func poseNeedsDisplay() -> Bool {
        guard let previous = lastDrawnPose else { return true }
        let settings = CatSettings.shared
        let status = InputEngine.shared.status
        let current = RenderedPose(physics: physics, settings: settings, skin: settings.activeSkin, size: bounds.size,
                                   showPermissionPill: status.needsAttention,
                                   permissionPillText: status.permissionPillText,
                                   toastActive: toastActive, toastProgress: toastProgress)
        return current.visiblyDiffers(from: previous)
    }

    func canvasPoint(fromScreenPoint screenPt: CGPoint) -> CGPoint? {
        guard let win = window else { return nil }
        let frame = win.frame
        guard frame.contains(screenPt) else { return nil }
        let localX = (screenPt.x - frame.minX) / frame.width * CatPhysics.canvasSize.width
        // Convert bottom-up screen Y to flipped top-down canvas Y (minus the top headroom)
        let totalCanvasH = CatPhysics.canvasSize.height + CatCanvasView.contentTopInset
        let localY = (frame.maxY - screenPt.y) / frame.height * totalCanvasH - CatCanvasView.contentTopInset
        return CGPoint(x: localX, y: localY)
    }

    func dismissEditBox() {
        guard CatSettings.shared.isEditMode, !isDraggingOrResizing else { return }
        CatSettings.shared.isEditMode = false
        needsDisplay = true
        updateHoverAndClickThrough()
    }

    /// Drags are routed by the window server, which skips windows flagged as
    /// ignoring mouse events. Returns true while a file drag is in flight over
    /// this window, after making sure the window accepts it.
    ///
    /// This also drives the expectant pose from the drag pasteboard, so the
    /// cat reacts even before AppKit delivers `draggingEntered`.
    private func keepVisibleToFileDrag(in win: NSWindow) -> Bool {
        guard NSEvent.pressedMouseButtons & 0x1 != 0,
              win.frame.contains(NSEvent.mouseLocation) else { return false }
        let dragBoard = NSPasteboard(name: .drag)
        guard dragBoard.types?.contains(.fileURL) == true else { return false }
        if win.ignoresMouseEvents {
            win.ignoresMouseEvents = false
        }
        guard canAcceptImageDrop?() == true else { return true }
        if dragBoard.changeCount != cachedFileDragBoardChangeCount {
            cachedFileDragBoardChangeCount = dragBoard.changeCount
            let urls = dragBoard.pasteboardItems?.compactMap { item -> URL? in
                guard let string = item.string(forType: .fileURL),
                      let url = URL(string: string), url.isFileURL else { return nil }
                return url
            } ?? []
            cachedFileDragHasImageCandidate = CatFileDropClassifier.hasQuickImageCandidate(urls)
        }
        setImageDropHovering(cachedFileDragHasImageCandidate)
        return true
    }

    /// Updates smart click-through, cursor shape, and head petting strokes.
    func updateHoverAndClickThrough() {
        guard let win = window else { return }
        if forceClickThroughForModal {
            if !win.ignoresMouseEvents {
                win.ignoresMouseEvents = true
            }
            setCursorIfNeeded(.arrow)
            return
        }
        if isDraggingOrResizing {
            if win.ignoresMouseEvents {
                win.ignoresMouseEvents = false
            }
            return
        }
        // The window server skips windows that ignore mouse events when
        // routing a drag, so a Finder drag that reaches the cat while the
        // window is click-through would never call `draggingEntered`.
        // Keep the window in hit testing only while a file drag is in flight
        // and the pointer is over us; normal click-through resumes on drop.
        if keepVisibleToFileDrag(in: win) { return }
        // Safety net: never leave the expectant pose stuck if a drag ends
        // without an AppKit exit callback (e.g. drop outside or Esc).
        if NSEvent.pressedMouseButtons & 0x1 == 0 {
            if physics.isImageDropHovering { setImageDropHovering(false) }
            cachedFileDragBoardChangeCount = -1
            cachedFileDragHasImageCandidate = false
        }
        // While a file hovers the cat, keep the pose and skip head petting;
        // otherwise the drag movement would close the eyes as a pet stroke.
        if physics.isImageDropHovering {
            if win.ignoresMouseEvents { win.ignoresMouseEvents = false }
            return
        }

        let screenPt = NSEvent.mouseLocation
        guard let pt = canvasPoint(fromScreenPoint: screenPt) else {
            if lastHoverWasInside || lastHoverCanvasPt != nil {
                lastHoverWasInside = false
                lastHoverCanvasPt = nil
                physics.updateTailHover(canvasPoint: nil)
            }
            if !win.ignoresMouseEvents {
                win.ignoresMouseEvents = true
            }
            setCursorIfNeeded(.arrow)
            return
        }
        lastHoverWasInside = true

        if CatSettings.shared.isEditMode {
            let editHit = CatRenderer.hitTestEditOverlay(point: pt)
            let shouldIgnore = (editHit < 0)
            if win.ignoresMouseEvents != shouldIgnore {
                win.ignoresMouseEvents = shouldIgnore
            }
            if editHit == 20 {
                setCursorIfNeeded(.pointingHand)
            } else if editHit >= 0 && editHit <= 3 {
                setCursorIfNeeded(.crosshair)
            } else if editHit == 12 {
                setCursorIfNeeded(.openHand)
            } else {
                setCursorIfNeeded(.arrow)
            }
            return
        }

        let catPt = CatRenderer.canvasPointToCatSpace(pt, flipped: CatSettings.shared.flipHorizontal, rotationDeg: CatSettings.shared.rotationDeg)
        let showPill = InputEngine.shared.status.needsAttention
        let zone = CatRenderer.hitTest(point: catPt, physics: physics, showPermissionPill: showPill)
        physics.updateTailHover(canvasPoint: catPt)

        // Petting triggers strictly on the cat's head (never on keyboard or torso)!
        if zone == .head {
            let skipPetForHunt = ((CatSettings.shared.activeSkin.renderStyle == .douni || CatSettings.shared.activeSkin.renderStyle == .beagle) && physics.huntIntensity.value > 0.20)
            if !skipPetForHunt, let prev = lastHoverCanvasPt {
                let delta = hypot(catPt.x - prev.x, catPt.y - prev.y)
                if delta > 1.2 && delta < 80 {
                    physics.registerPetStroke(canvasPoint: catPt, delta: delta, isHead: true)
                    onUserInteraction?()
                }
            }
            lastHoverCanvasPt = catPt
        } else {
            lastHoverCanvasPt = nil
        }

        // Smart Click-Through logic (hold Option ⌥ to temporarily unlock Full Click-Through!)
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if CatSettings.shared.fullClickThrough && !optionHeld {
            // Keep permission pill clickable only if permission isn't granted yet
            let shouldIgnore = (zone != .permissionPill)
            if win.ignoresMouseEvents != shouldIgnore {
                win.ignoresMouseEvents = shouldIgnore
            }
            setCursorIfNeeded(.arrow)
        } else {
            let shouldIgnore = (zone == .none)
            if win.ignoresMouseEvents != shouldIgnore {
                win.ignoresMouseEvents = shouldIgnore
            }
            if zone == .head || zone == .body {
                setCursorIfNeeded(.openHand)
            } else if zone == .permissionPill {
                setCursorIfNeeded(.pointingHand)
            } else {
                setCursorIfNeeded(.arrow)
            }
        }
    }

    private func setCursorIfNeeded(_ target: ActiveCursor) {
        guard activeCursor != target else { return }
        activeCursor = target
        switch target {
        case .arrow: NSCursor.arrow.set()
        case .openHand: NSCursor.openHand.set()
        case .pointingHand: NSCursor.pointingHand.set()
        case .crosshair: NSCursor.crosshair.set()
        case .closedHand: NSCursor.closedHand.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onUserInteraction?()
        pendingDoubleClickToggle = false
        guard let win = window else { return }
        let screenPt = NSEvent.mouseLocation
        let showPill = InputEngine.shared.status.needsAttention

        if let pt = canvasPoint(fromScreenPoint: screenPt) {
            if CatSettings.shared.isEditMode {
                let hit = CatRenderer.hitTestEditOverlay(point: pt)
                if hit == 20 {
                    if event.clickCount == 2 {
                        CatSettings.shared.rotationDeg = 0
                        UserDefaults.standard.synchronize()
                        needsDisplay = true
                        return
                    }
                    isRotating = true
                    rotateDragged = false
                    rotateStartDeg = CatSettings.shared.rotationDeg
                    let center = CGPoint(x: win.frame.midX, y: win.frame.midY)
                    rotateStartMouseAngle = atan2(-(screenPt.y - center.y), screenPt.x - center.x)
                    setCursorIfNeeded(.closedHand)
                    return
                }
                if hit >= 0 && hit <= 3 {
                    activeResizeCorner = hit
                    resizeStartFrame = win.frame
                    // Anchor the opposite corner in screen space (AppKit Y is bottom-up)
                    let f = win.frame
                    switch hit {
                    case 0: resizeAnchorScreenPt = CGPoint(x: f.maxX, y: f.minY) // dragging TL -> anchor BR
                    case 1: resizeAnchorScreenPt = CGPoint(x: f.minX, y: f.minY) // dragging TR -> anchor BL
                    case 2: resizeAnchorScreenPt = CGPoint(x: f.maxX, y: f.maxY) // dragging BL -> anchor TR
                    default: resizeAnchorScreenPt = CGPoint(x: f.minX, y: f.maxY) // dragging BR -> anchor TL
                    }
                    return
                }
                if hit < 0 {
                    dismissEditBox()
                    return
                }
            }

            let catPt = CatRenderer.canvasPointToCatSpace(pt, flipped: CatSettings.shared.flipHorizontal, rotationDeg: CatSettings.shared.rotationDeg)
            let zone = CatRenderer.hitTest(point: catPt, physics: physics, showPermissionPill: showPill)
            if zone == .permissionPill {
                onRequestPermission?()
                return
            }

            // Double-clicking toggles the clean resize & direction edit box; if the user keeps
            // holding and drags past 4pt on the second click, seamlessly start scruff-drag instead.
            if event.clickCount == 2 && (zone == .head || zone == .body || CatSettings.shared.isEditMode) {
                pendingDoubleClickToggle = true
                doubleClickDownScreenPt = screenPt
                dragStartScreenPt = screenPt
                dragStartWindowOrigin = win.frame.origin
                return
            }
        }

        isDragging = true
        dragStartScreenPt = screenPt
        dragStartWindowOrigin = win.frame.origin
        physics.setDragging(true, dragDx: 0)
        setCursorIfNeeded(.closedHand)
    }

    override func mouseDragged(with event: NSEvent) {
        onUserInteraction?()
        guard let win = window else { return }
        let currentScreenPt = NSEvent.mouseLocation
        if pendingDoubleClickToggle {
            if hypot(currentScreenPt.x - doubleClickDownScreenPt.x, currentScreenPt.y - doubleClickDownScreenPt.y) >= 4.0 {
                pendingDoubleClickToggle = false
                isDragging = true
                physics.setDragging(true, dragDx: 0)
                setCursorIfNeeded(.closedHand)
            } else {
                return
            }
        }
        if isRotating {
            let center = CGPoint(x: win.frame.midX, y: win.frame.midY)
            let curAngle = atan2(-(currentScreenPt.y - center.y), currentScreenPt.x - center.x)
            var deltaDeg = (curAngle - rotateStartMouseAngle) * 180.0 / .pi
            while deltaDeg > 180 { deltaDeg -= 360 }
            while deltaDeg < -180 { deltaDeg += 360 }
            if abs(deltaDeg) > 2.0 { rotateDragged = true }
            var deg = rotateStartDeg + deltaDeg
            while deg > 180 { deg -= 360 }
            while deg < -180 { deg += 360 }
            // Soft magnetic snap near cardinal angles (0°, ±90°, ±180°)
            for snap in [-180.0, -90.0, 0.0, 90.0, 180.0] as [CGFloat] {
                if abs(deg - snap) < 5.0 { deg = (snap == -180.0) ? 180.0 : snap; break }
            }
            CatSettings.shared.rotationDeg = deg
            needsDisplay = true
            return
        }
        if activeResizeCorner >= 0 {
            let totalCanvasH = CatPhysics.canvasSize.height + CatCanvasView.contentTopInset
            let dx = abs(currentScreenPt.x - resizeAnchorScreenPt.x)
            let dy = abs(currentScreenPt.y - resizeAnchorScreenPt.y)
            let sx = dx / CatPhysics.canvasSize.width
            let sy = dy / totalCanvasH
            let newScale = max(0.45, min(2.50, max(sx, sy)))
            let newW = CatPhysics.canvasSize.width * newScale
            let newH = totalCanvasH * newScale
            let originX = (activeResizeCorner == 0 || activeResizeCorner == 2)
                ? (resizeAnchorScreenPt.x - newW)
                : resizeAnchorScreenPt.x
            let originY = (activeResizeCorner == 2 || activeResizeCorner == 3)
                ? (resizeAnchorScreenPt.y - newH)
                : resizeAnchorScreenPt.y
            CatSettings.shared.scale = newScale
            win.setFrame(CGRect(x: originX, y: originY, width: newW, height: newH), display: true)
            needsDisplay = true
            return
        }
        guard isDragging else { return }
        let prevX = win.frame.origin.x
        let prevY = win.frame.origin.y
        let newOrigin = CGPoint(
            x: dragStartWindowOrigin.x + (currentScreenPt.x - dragStartScreenPt.x),
            y: dragStartWindowOrigin.y + (currentScreenPt.y - dragStartScreenPt.y)
        )
        let rawDx = newOrigin.x - prevX
        let rawDy = -(newOrigin.y - prevY)
        // Transform world drag velocity into cat-local orientation so trailing inertia matches world motion at any angle!
        let rad = -CatSettings.shared.rotationDeg * .pi / 180.0
        let localDx = rawDx * cos(rad) - rawDy * sin(rad)
        let localDy = rawDx * sin(rad) + rawDy * cos(rad)
        physics.setDragging(true, dragDx: CatSettings.shared.flipHorizontal ? -localDx : localDx, dragDy: localDy)
        win.setFrameOrigin(newOrigin)
    }

    override func mouseUp(with event: NSEvent) {
        onUserInteraction?()
        guard let win = window else { return }
        if pendingDoubleClickToggle {
            pendingDoubleClickToggle = false
            CatSettings.shared.isEditMode.toggle()
            needsDisplay = true
            return
        }
        if isRotating {
            isRotating = false
            if !rotateDragged {
                CatSettings.shared.flipHorizontal.toggle()
            }
            UserDefaults.standard.synchronize()
            setCursorIfNeeded(.pointingHand)
            needsDisplay = true
            return
        }
        if activeResizeCorner >= 0 {
            activeResizeCorner = -1
            UserDefaults.standard.set(Double(win.frame.origin.x), forKey: "KuroCat.PosX")
            UserDefaults.standard.set(Double(win.frame.origin.y), forKey: "KuroCat.PosY")
            UserDefaults.standard.synchronize()
            return
        }
        guard isDragging else { return }
        isDragging = false
        physics.setDragging(false)
        setCursorIfNeeded(.openHand)
        // Save position immediately so restarts always preserve exact coordinates
        UserDefaults.standard.set(Double(win.frame.origin.x), forKey: "KuroCat.PosX")
        UserDefaults.standard.set(Double(win.frame.origin.y), forKey: "KuroCat.PosY")
        UserDefaults.standard.synchronize()
    }

    override func rightMouseDown(with event: NSEvent) {
        onUserInteraction?()
        onRightClickMenu?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if CatSettings.shared.fullClickThrough && !optionHeld { return }
        if event.momentumPhase != [] { return }
        let raw = event.scrollingDeltaY
        guard abs(raw) > 0.01 else { return }
        let delta: CGFloat = event.hasPreciseScrollingDeltas
            ? max(-0.18, min(0.18, raw * 0.0045))
            : max(-0.20, min(0.20, raw * 0.06))
        guard abs(delta) > 0.0005 else { return }
        onUserInteraction?()
        let newScale = max(0.45, min(2.50, CatSettings.shared.scale * (1.0 + delta)))
        (window as? OverlayWindow)?.applyScale(newScale)
    }

    override func magnify(with event: NSEvent) {
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if CatSettings.shared.fullClickThrough && !optionHeld { return }
        onUserInteraction?()
        let factor = max(0.5, min(1.5, 1.0 + event.magnification))
        let newScale = max(0.45, min(2.50, CatSettings.shared.scale * factor))
        (window as? OverlayWindow)?.applyScale(newScale)
    }

    // MARK: Drag & drop of .kurocat skins or images onto the cat

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL])
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        cachedForegroundImage = nil
        cachedForegroundPose = nil
        needsDisplay = true
    }

    /// Classified once per pasteboard change so `draggingUpdated` never walks
    /// directory contents while the pointer moves across the cat.
    private func resolveDropKind(for sender: NSDraggingInfo) -> CatFileDropKind {
        let changeCount = sender.draggingPasteboard.changeCount
        if changeCount == cachedDropPasteboardChangeCount, let cachedDropKind {
            return cachedDropKind
        }

        let skinURLs = SkinDropView.fileURLs(from: sender, kurocatOnly: true)
        let canAcceptImages = canAcceptImageDrop?() == true
        let allURLs = skinURLs.isEmpty && canAcceptImages
            ? SkinDropView.fileURLs(from: sender, kurocatOnly: false)
            : []
        let kind = CatFileDropClassifier.classify(
            hasSkinURL: !skinURLs.isEmpty,
            hasImageCandidate: CatFileDropClassifier.hasQuickImageCandidate(allURLs),
            canAcceptImages: canAcceptImages
        )

        cachedDropPasteboardChangeCount = changeCount
        cachedDropKind = kind
        return kind
    }

    private func setImageDropHovering(_ hovering: Bool) {
        guard physics.isImageDropHovering != hovering else { return }
        physics.isImageDropHovering = hovering
        onUserInteraction?()
        needsDisplay = true
    }

    /// Drags can end without a drop (Esc, drop outside, another window), so
    /// every exit path must clear the expectant pose.
    private func clearDropSession() {
        setImageDropHovering(false)
        cachedDropKind = nil
        cachedDropPasteboardChangeCount = -1
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        switch resolveDropKind(for: sender) {
        case .skin:
            setImageDropHovering(false)
            return .copy
        case .image:
            setImageDropHovering(true)
            return .copy
        case .none:
            setImageDropHovering(false)
            return []
        }
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        clearDropSession()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        clearDropSession()
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        clearDropSession()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let kind = resolveDropKind(for: sender)
        clearDropSession()

        switch kind {
        case .skin:
            let urls = SkinDropView.fileURLs(from: sender, kurocatOnly: true)
            guard !urls.isEmpty else { return false }
            // Import after the drag session ends so an error alert never blocks the drag source.
            DispatchQueue.main.async { [weak self] in self?.onDropSkinFiles?(urls) }
            return true
        case .image:
            let urls = SkinDropView.fileURLs(from: sender, kurocatOnly: false)
            guard !urls.isEmpty else { return false }
            // Expand folders after the drag session ends, off the drag loop.
            DispatchQueue.main.async { [weak self] in self?.onDropImageFiles?(urls) }
            return true
        case .none:
            return false
        }
    }

    // MARK: - Toast API (hourly announcement pill)

    func showToast(text: String) {
        toastText = text
        toastPhase = 0
        toastProgress = 0
        onUserInteraction?()
        needsDisplay = true
    }

    /// Called every frame from the render loop. Returns true while toast is alive.
    @discardableResult
    func tickToast(dt: CGFloat) -> Bool {
        guard toastActive else { return false }
        toastPhase += Double(dt)

        if toastPhase < toastFadeIn {
            toastProgress = CGFloat(toastPhase / toastFadeIn)
        } else if toastPhase < toastFadeIn + toastHold {
            toastProgress = 1.0
        } else if toastPhase < toastFadeIn + toastHold + toastFadeOut {
            let fadeOutElapsed = toastPhase - (toastFadeIn + toastHold)
            toastProgress = CGFloat(1.0 - fadeOutElapsed / toastFadeOut)
        } else {
            toastText = nil
            toastProgress = 0
            toastPhase = 0
            return false
        }
        return true
    }

    private func drawToastPill(in ctx: CGContext, text: String, alpha: CGFloat) {
        guard alpha > 0.01 else { return }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 18, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let sz = attrStr.size()

        let padX: CGFloat = 20
        let padY: CGFloat = 13
        let pillW = sz.width + padX * 2
        let pillH = sz.height + padY * 2

        // Follow the cat's actual head center so toast stays above the head
        // during scruff-drag, lie-down, sleep, and other pose transitions.
        let skin = CatSettings.shared.activeSkin
        let headCenter = CatRenderer.headPosition(physics, skin: skin)
        let headScale = skin.shape.headScale
        let headTopY = headCenter.y - 38.0 * headScale  // top of cat face ellipse

        let rect = CGRect(
            x: headCenter.x - pillW / 2,
            y: headTopY - pillH - 60,
            width: pillW,
            height: pillH
        )
        let cornerRadius = rect.height / 2

        ctx.saveGState()
        ctx.setAlpha(max(0, min(1, alpha)))
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 8,
                      color: NSColor.black.withAlphaComponent(0.35).cgColor)

        let path = CGPath(roundedRect: rect, cornerWidth: cornerRadius,
                          cornerHeight: cornerRadius, transform: nil)
        ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 0.90).cgColor)
        ctx.addPath(path)
        ctx.fillPath()

        ctx.setShadow(offset: CGSize.zero, blur: 0)
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.45, alpha: 0.55).cgColor)
        ctx.setLineWidth(1.0)
        let inner = rect.insetBy(dx: 0.5, dy: 0.5)
        let innerPath = CGPath(roundedRect: inner, cornerWidth: cornerRadius - 0.5,
                               cornerHeight: cornerRadius - 0.5, transform: nil)
        ctx.addPath(innerPath)
        ctx.strokePath()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let textY = rect.midY - sz.height / 2
        attrStr.draw(at: CGPoint(x: rect.midX - sz.width / 2, y: textY))
        NSGraphicsContext.restoreGraphicsState()

        ctx.restoreGState()
    }
}

final class OverlayWindow: NSPanel {
    let catView = CatCanvasView()

    init() {
        let scale = CatSettings.shared.scale
        let size = CGSize(
            width: CatPhysics.canvasSize.width * scale,
            height: (CatPhysics.canvasSize.height + CatCanvasView.contentTopInset) * scale
        )
        let origin = OverlayWindow.initialOrigin(for: size)

        super.init(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true

        applyWindowLevelAndBehavior()
        applyOBSMode()

        catView.frame = CGRect(origin: .zero, size: size)
        catView.autoresizingMask = [.width, .height]
        contentView = catView
    }

    func applyOBSMode() {
        let mode = CatSettings.shared.obsCaptureMode
        let hideDesktop = (mode > 0 && CatSettings.shared.obsHideDesktop)
        title = "KuroCat"
        sharingType = .readOnly
        if mode == 2 {
            isOpaque = true
            backgroundColor = NSColor(calibratedRed: 0.0, green: 1.0, blue: 0.0, alpha: 1.0)
        } else {
            isOpaque = false
            backgroundColor = .clear
        }
        if hideDesktop {
            // Tuck behind desktop/all apps while staying rendered so OBS Window Capture stays live!
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            ignoresMouseEvents = true
        } else {
            applyWindowLevelAndBehavior()
        }
        catView.needsDisplay = true
    }

    func applyWindowLevelAndBehavior() {
        if CatSettings.shared.fullScreenOverlay {
            // popUpMenuWindow (101) stays reliably above WPS/Keynote slideshows, fullscreen apps and Dock
            // while remaining below Spotlight and system Force Quit dialogs. While a tool
            // overlay (file menu or sticky deck) is open, stay one level below it so the
            // cat can never be re-raised over the panel.
            let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
            let resolved = ToolOverlayLeveling.overlayLevel(
                normalLevel: menuLevel,
                isPresenting: ToolOverlayCoordinator.shared.isPresenting,
                menuLevel: menuLevel
            )
            level = NSWindow.Level(rawValue: resolved)
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    func applyScale(_ newScale: CGFloat) {
        CatSettings.shared.scale = newScale
        let oldFrame = frame
        let newSize = CGSize(
            width: CatPhysics.canvasSize.width * newScale,
            height: (CatPhysics.canvasSize.height + CatCanvasView.contentTopInset) * newScale
        )
        // Anchor bottom-center so scaling feels grounded
        let newOrigin = CGPoint(
            x: oldFrame.midX - newSize.width * 0.5,
            y: oldFrame.minY
        )
        setFrame(CGRect(origin: newOrigin, size: newSize), display: true)
        catView.needsDisplay = true
        UserDefaults.standard.set(Double(newOrigin.x), forKey: "KuroCat.PosX")
        UserDefaults.standard.set(Double(newOrigin.y), forKey: "KuroCat.PosY")
    }

    func resetPosition() {
        let origin = OverlayWindow.defaultOrigin(for: frame.size)
        setFrameOrigin(origin)
        catView.needsDisplay = true
        UserDefaults.standard.set(Double(origin.x), forKey: "KuroCat.PosX")
        UserDefaults.standard.set(Double(origin.y), forKey: "KuroCat.PosY")
    }

    /// Frame the physics engine should treat as the cat's actual drawing area
    /// (the window is taller than the cat canvas because of the toast headroom).
    var physicsFrameInScreen: CGRect {
        let scale = frame.width / CatPhysics.canvasSize.width
        var f = frame
        f.size.height -= CatCanvasView.contentTopInset * scale
        return f
    }

    private static func initialOrigin(for size: CGSize) -> CGPoint {
        let d = UserDefaults.standard
        if d.object(forKey: "KuroCat.PosX") != nil && d.object(forKey: "KuroCat.PosY") != nil {
            let x = CGFloat(d.double(forKey: "KuroCat.PosX"))
            let y = CGFloat(d.double(forKey: "KuroCat.PosY"))
            let saved = CGPoint(x: x, y: y)
            // Ensure saved origin is still on a connected display
            let rect = CGRect(origin: saved, size: size)
            if let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) {
                if CatSettings.shared.lastSeenChangelogVersion == "1.7.2" {
                    let vis = screen.visibleFrame
                    let clampedX = min(max(saved.x, vis.minX), max(vis.minX, vis.maxX - size.width))
                    let clampedY = min(max(saved.y, vis.minY), max(vis.minY, vis.maxY - size.height))
                    if clampedX != saved.x || clampedY != saved.y {
                        d.set(Double(clampedX), forKey: "KuroCat.PosX")
                        d.set(Double(clampedY), forKey: "KuroCat.PosY")
                    }
                    return CGPoint(x: clampedX, y: clampedY)
                }
                return saved
            }
        }
        return defaultOrigin(for: size)
    }

    private static func defaultOrigin(for size: CGSize) -> CGPoint {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(
            x: screen.maxX - size.width - 28,
            y: screen.minY + 18
        )
    }
}

// MARK: - 「换装间」 skin import window (warm cream card UI shared with Windows/Linux)

private enum DressingPalette {
    static let background = NSColor(calibratedRed: 0.984, green: 0.969, blue: 0.941, alpha: 1)   // #FBF7F0
    static let card = NSColor(calibratedRed: 0.953, green: 0.914, blue: 0.863, alpha: 1)         // #F3E9DC
    static let ink = NSColor(calibratedRed: 0.231, green: 0.184, blue: 0.165, alpha: 1)          // #3B2F2A
    static let brown = NSColor(calibratedRed: 0.353, green: 0.290, blue: 0.251, alpha: 1)        // #5A4A40
    static let muted = NSColor(calibratedRed: 0.659, green: 0.600, blue: 0.553, alpha: 1)        // #A8998D
    static let orange = NSColor(calibratedRed: 0.910, green: 0.588, blue: 0.306, alpha: 1)       // #E8964E
    static let orangeDown = NSColor(calibratedRed: 0.843, green: 0.518, blue: 0.243, alpha: 1)   // #D7843E
    static let dash = NSColor(calibratedRed: 0.890, green: 0.765, blue: 0.627, alpha: 1)         // #E3C3A0
    static let zone = NSColor(calibratedRed: 1.0, green: 0.992, blue: 0.976, alpha: 1)           // #FFFDF9
    static let zoneHover = NSColor(calibratedRed: 1.0, green: 0.945, blue: 0.886, alpha: 1)      // #FFF1E2
    static let ok = NSColor(calibratedRed: 0.243, green: 0.557, blue: 0.353, alpha: 1)           // #3E8E5A
    static let err = NSColor(calibratedRed: 0.761, green: 0.286, blue: 0.231, alpha: 1)          // #C2493B
    static let note = NSColor(calibratedRed: 0.541, green: 0.482, blue: 0.439, alpha: 1)         // #8A7B70
    static let footer = NSColor(calibratedRed: 0.702, green: 0.651, blue: 0.608, alpha: 1)       // #B3A69B
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Live preview of the skin being worn, drawn by the real renderer into a rounded card.
private final class SkinPreviewView: NSView {
    private let pose = CatPhysics()
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 18, yRadius: 18)
        DressingPalette.card.setFill()
        card.fill()
        card.addClip()
        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / 290, y: bounds.height / 260)
        ctx.translateBy(x: -40, y: -36)
        CatRenderer.draw(in: ctx, physics: pose, showPermissionPill: false, isPreview: true)
        ctx.restoreGState()
    }
}

/// Dashed drop zone of the 「换装间」 window; click it to pick a file.
final class SkinDropView: NSView {
    var onFiles: (([URL]) -> Void)?
    var onClick: (() -> Void)?
    private var highlighted = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func fileURLs(from info: NSDraggingInfo, kurocatOnly: Bool) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        var urls = (objects as? [URL]) ?? []
        // Some drag sources only expose the raw `fileURL` string.
        if urls.isEmpty, let items = info.draggingPasteboard.pasteboardItems {
            for item in items {
                if let string = item.string(forType: .fileURL),
                   let url = URL(string: string), url.isFileURL {
                    urls.append(url)
                }
            }
        }
        if !kurocatOnly { return urls }
        return urls.filter { url in
            let ext = url.pathExtension.lowercased()
            return ext == "kurocat" || ext == "kurokb" || (ext == "json" && KeyboardSkinSpec.looksLikeKeyboardJSON(url))
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !SkinDropView.fileURLs(from: sender, kurocatOnly: false).isEmpty
        highlighted = ok
        return ok ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlighted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        let urls = SkinDropView.fileURLs(from: sender, kurocatOnly: false)
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async { [weak self] in self?.onFiles?(urls) }
        return true
    }

    override func mouseDown(with event: NSEvent) {
        // Claim the click so the matching mouseUp comes back to this view.
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 16, yRadius: 16)
        (highlighted ? DressingPalette.zoneHover : DressingPalette.zone).setFill()
        box.fill()
        box.lineWidth = highlighted ? 2.4 : 2
        if !highlighted {
            let dash: [CGFloat] = [7, 5]
            box.setLineDash(dash, count: dash.count, phase: 0)
        }
        (highlighted ? DressingPalette.orange : DressingPalette.dash).setStroke()
        box.stroke()

        // Paw print
        let k: CGFloat = highlighted ? 1.15 : 1
        let c = CGPoint(x: bounds.midX, y: bounds.midY - 26)
        DressingPalette.orange.withAlphaComponent(highlighted ? 1 : 0.85).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 9.5 * k, y: c.y + (6 - 7.8) * k, width: 19 * k, height: 15.6 * k)).fill()
        for (tx, ty) in [(-10.5, -5.5), (-3.8, -11.5), (3.8, -11.5), (10.5, -5.5)] as [(CGFloat, CGFloat)] {
            NSBezierPath(ovalIn: NSRect(x: c.x + (tx - 3.7) * k, y: c.y + (ty - 4.4) * k, width: 7.4 * k, height: 8.8 * k)).fill()
        }

        func centered(_ string: String, font: NSFont, color: NSColor, y: CGFloat) {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = (string as NSString).size(withAttributes: attrs)
            (string as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: y), withAttributes: attrs)
        }
        centered(highlighted ? L("松手就换上啦", "Let go to put it on", "Отпустите, чтобы надеть") : L("把 .kurocat 皮肤拖到这里", "Drop a .kurocat skin here", "Перетащите сюда скин .kurocat"), font: .systemFont(ofSize: 15, weight: .bold),
                 color: DressingPalette.brown, y: bounds.midY + 2)
        centered(L("也可以直接拖到桌面上的小猫身上 · 点这里选择文件", "You can also drop it right on the cat · Click here to choose a file", "Можно бросить прямо на кота · Нажмите, чтобы выбрать файл"), font: .systemFont(ofSize: 11.5),
                 color: DressingPalette.note, y: bounds.midY + 28)
    }
}

/// Orange pill button.
private final class PillButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: (bounds.height - 2) / 2, yRadius: (bounds.height - 2) / 2)
        (isHighlighted ? DressingPalette.orangeDown : DressingPalette.orange).setFill()
        pill.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14.5, weight: .bold), .foregroundColor: NSColor.white]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// 「换装间」: import `.kurocat` skins with drag & drop or a file picker.
final class DressingRoomWindowController: NSWindowController {
    var onImport: ((URL) -> Void)?
    private let preview = SkinPreviewView(frame: NSRect(x: 22, y: 22, width: 150, height: 134))
    private let nameLabel = NSTextField(labelWithString: "")
    private let authorLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let footerLabel = NSTextField(wrappingLabelWithString: "")

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 444, height: 472),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("换装间", "Dressing Room", "Гардероб")
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.titlebarAppearsTransparent = true
        window.backgroundColor = DressingPalette.background
        window.appearance = NSAppearance(named: .aqua)
        super.init(window: window)

        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: 444, height: 472))
        func label(_ text: String, _ font: NSFont, _ color: NSColor, _ frame: NSRect, wraps: Bool = false) -> NSTextField {
            let field = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
            field.font = font
            field.textColor = color
            field.frame = frame
            return field
        }
        content.addSubview(preview)
        content.addSubview(label(L("换装间", "Dressing Room", "Гардероб"), .systemFont(ofSize: 21, weight: .heavy), DressingPalette.ink, NSRect(x: 190, y: 22, width: 240, height: 30)))
        content.addSubview(label(L("正在穿", "Now wearing", "Сейчас надет"), .systemFont(ofSize: 11.5), DressingPalette.muted, NSRect(x: 191, y: 58, width: 230, height: 16)))
        nameLabel.font = .systemFont(ofSize: 15, weight: .bold)
        nameLabel.textColor = DressingPalette.brown
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: 190, y: 74, width: 236, height: 22)
        authorLabel.font = .systemFont(ofSize: 11.5)
        authorLabel.textColor = DressingPalette.muted
        authorLabel.lineBreakMode = .byTruncatingTail
        authorLabel.frame = NSRect(x: 191, y: 97, width: 232, height: 16)
        content.addSubview(nameLabel)
        content.addSubview(authorLabel)
        let hint = label(L("导入皮肤工坊做好的 .kurocat 文件，\n小猫会立刻换上新毛色。", "Import a .kurocat file made in the Skin Workshop\nand the cat will wear its new coat right away.", "Импортируйте файл .kurocat из мастерской скинов —\nкот сразу сменит окрас."), .systemFont(ofSize: 11.5), DressingPalette.muted,
                         NSRect(x: 191, y: 120, width: 236, height: 36), wraps: true)
        content.addSubview(hint)

        let drop = SkinDropView(frame: NSRect(x: 22, y: 172, width: 400, height: 150))
        drop.onFiles = { [weak self] urls in urls.forEach { self?.onImport?($0) } }
        drop.onClick = { [weak self] in self?.chooseFile() }
        content.addSubview(drop)

        let button = PillButton(title: L("选择文件…", "Choose File…", "Выбрать файл…"), target: self, action: #selector(chooseFile))
        button.isBordered = false
        button.frame = NSRect(x: 147, y: 338, width: 150, height: 40)
        content.addSubview(button)

        statusLabel.alignment = .center
        statusLabel.font = .systemFont(ofSize: 12.5)
        statusLabel.frame = NSRect(x: 22, y: 390, width: 400, height: 40)
        content.addSubview(statusLabel)

        footerLabel.font = .systemFont(ofSize: 10.5)
        footerLabel.textColor = DressingPalette.footer
        footerLabel.frame = NSRect(x: 22, y: 434, width: 400, height: 34)
        footerLabel.alignment = .center
        content.addSubview(footerLabel)

        window.contentView = content
        window.center()
        setStatus(L("支持拖入多个文件；坏掉的文件会告诉你哪里不对。", "You can drop several files at once; broken files will tell you what's wrong.", "Можно перетащить сразу несколько файлов; для повреждённых будет показано, что не так."), kind: 0)
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// kind: 0 neutral, 1 success, 2 error
    func setStatus(_ text: String, kind: Int) {
        statusLabel.stringValue = text
        statusLabel.textColor = kind == 1 ? DressingPalette.ok : (kind == 2 ? DressingPalette.err : DressingPalette.note)
        statusLabel.font = .systemFont(ofSize: 12.5, weight: kind == 0 ? .regular : .semibold)
    }

    /// Re-reads the worn skin (name, author, live preview).
    func refresh() {
        let skin = CatSettings.shared.activeSkin
        nameLabel.stringValue = skin.localizedName
        authorLabel.stringValue = skin.author.isEmpty ? "" : L("作者 \(skin.author)", "by \(skin.author)", "автор: \(skin.author)")
        let footerPath = (SkinLibrary.directory.path as NSString).abbreviatingWithTildeInPath
        footerLabel.stringValue = L(
            "皮肤独立保存在 \(footerPath)（软件更新会自动保留）  ·  右键小猫 → 猫咪皮肤 可切换或备份",
            "Skins are stored separately in \(footerPath) (kept across app updates)  ·  Right-click the cat → Cat Skin to switch or back up",
            "Скины хранятся отдельно в \(footerPath) (сохраняются при обновлении)  ·  ПКМ по коту → «Скин кота», чтобы сменить или сделать копию")
        preview.needsDisplay = true
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func syncWindowLevel() {
        guard let window else { return }
        window.level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func present() {
        syncWindowLevel()
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    @objc private func chooseFile() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = L("选择 .kurocat 皮肤文件", "Choose a .kurocat Skin File", "Выберите файл скина .kurocat")
        panel.prompt = L("导入", "Import", "Импорт")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "kurocat") ?? .data]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            for url in panel.urls { self?.onImport?(url) }
        }
    }
}

// MARK: - Unified KuroCat Settings & Batch Skin Manager (Minimal Pure-White Operate UI, Vector-Only)

private enum KuroUITheme {
    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        }
    }

    static let windowBg = adaptive(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark:  NSColor(srgbRed: 0.094, green: 0.094, blue: 0.102, alpha: 1)  // #18181A
    )
    static let cardBg = adaptive(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark:  NSColor(srgbRed: 0.125, green: 0.125, blue: 0.137, alpha: 1)  // #202023
    )
    static let surfaceMuted = adaptive(
        light: NSColor(srgbRed: 0.957, green: 0.957, blue: 0.965, alpha: 1), // #F4F4F6
        dark:  NSColor(srgbRed: 0.165, green: 0.165, blue: 0.180, alpha: 1)  // #2A2A2E
    )
    static let surfaceHover = adaptive(
        light: NSColor(srgbRed: 0.918, green: 0.918, blue: 0.933, alpha: 1), // #EAEAEF
        dark:  NSColor(srgbRed: 0.212, green: 0.212, blue: 0.231, alpha: 1)  // #36363B
    )
    static let border = adaptive(
        light: NSColor(srgbRed: 0.902, green: 0.902, blue: 0.922, alpha: 1), // #E6E6EB
        dark:  NSColor(srgbRed: 0.212, green: 0.212, blue: 0.235, alpha: 1)  // #36363C
    )
    static let divider = adaptive(
        light: NSColor(srgbRed: 0.941, green: 0.941, blue: 0.953, alpha: 1), // #F0F0F3
        dark:  NSColor(srgbRed: 0.176, green: 0.176, blue: 0.196, alpha: 1)  // #2D2D32
    )
    static let ink = adaptive(
        light: NSColor(srgbRed: 0.075, green: 0.075, blue: 0.086, alpha: 1), // #131316
        dark:  NSColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1)  // #F5F5F7
    )
    static let secondaryInk = adaptive(
        light: NSColor(srgbRed: 0.431, green: 0.431, blue: 0.451, alpha: 1), // #6E6E73
        dark:  NSColor(srgbRed: 0.596, green: 0.596, blue: 0.624, alpha: 1)  // #98989F
    )
    static let accent = adaptive(
        light: NSColor(srgbRed: 0.094, green: 0.094, blue: 0.106, alpha: 1), // #18181B
        dark:  NSColor(srgbRed: 0.941, green: 0.941, blue: 0.953, alpha: 1)  // #F0F0F3
    )
    static let accentForeground = adaptive(
        light: NSColor.white,
        dark:  NSColor(srgbRed: 0.075, green: 0.075, blue: 0.086, alpha: 1)
    )
    static let accentDown = adaptive(
        light: NSColor(srgbRed: 0.196, green: 0.196, blue: 0.216, alpha: 1), // #323237
        dark:  NSColor(srgbRed: 0.820, green: 0.820, blue: 0.840, alpha: 1)
    )
    static let accentSoft = adaptive(
        light: NSColor(srgbRed: 0.949, green: 0.949, blue: 0.961, alpha: 1), // #F2F2F5
        dark:  NSColor(srgbRed: 0.188, green: 0.188, blue: 0.212, alpha: 1)  // #303036
    )
    static let danger = adaptive(
        light: NSColor(srgbRed: 0.863, green: 0.149, blue: 0.149, alpha: 1), // #DC2626
        dark:  NSColor(srgbRed: 0.937, green: 0.267, blue: 0.267, alpha: 1)  // #EF4444
    )
    static let dangerSoft = adaptive(
        light: NSColor(srgbRed: 0.996, green: 0.949, blue: 0.949, alpha: 1), // #FEF2F2
        dark:  NSColor(srgbRed: 0.251, green: 0.118, blue: 0.122, alpha: 1)  // #401E1F
    )
    static let switchOff = adaptive(
        light: NSColor(srgbRed: 0.855, green: 0.855, blue: 0.878, alpha: 1), // #DADAE0
        dark:  NSColor(srgbRed: 0.267, green: 0.267, blue: 0.290, alpha: 1)  // #44444A
    )
    static let tabActiveBg = adaptive(
        light: NSColor.white,
        dark:  NSColor(srgbRed: 0.235, green: 0.235, blue: 0.259, alpha: 1)
    )
}

private final class SettingsCardView: NSView {
    var fillColor: NSColor = KuroUITheme.cardBg
    var strokeColor: NSColor = KuroUITheme.border
    var cornerRadius: CGFloat = 10

    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        fillColor.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

private final class KuroBadgePillView: NSView {
    private let text: String
    private let bg: NSColor
    private let fg: NSColor
    override var isFlipped: Bool { true }

    init(frame: NSRect, text: String, bg: NSColor, fg: NSColor) {
        self.text = text
        self.bg = bg
        self.fg = fg
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        bg.setFill()
        path.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: fg]
        let sz = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: bounds.midX - sz.width * 0.5, y: bounds.midY - sz.height * 0.5), withAttributes: attrs)
    }
}

private final class KuroThemedButton: NSButton {
    enum Variant { case primary, secondary, danger, dangerSolid }

    var variant: Variant = .secondary { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 12

    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let rad: CGFloat = 7
        let path = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)

        let bg: NSColor
        let fg: NSColor
        var stroke: NSColor? = nil
        if !isEnabled {
            bg = KuroUITheme.surfaceMuted.withAlphaComponent(0.6)
            fg = KuroUITheme.secondaryInk.withAlphaComponent(0.45)
            stroke = KuroUITheme.border.withAlphaComponent(0.6)
        } else {
            switch variant {
            case .primary:
                bg = isHighlighted ? KuroUITheme.accentDown : KuroUITheme.accent
                fg = KuroUITheme.accentForeground
            case .secondary:
                bg = isHighlighted ? KuroUITheme.surfaceHover : KuroUITheme.cardBg
                fg = KuroUITheme.ink
                stroke = KuroUITheme.border
            case .danger:
                bg = isHighlighted ? KuroUITheme.danger.withAlphaComponent(0.14) : KuroUITheme.cardBg
                fg = KuroUITheme.danger
                stroke = KuroUITheme.danger.withAlphaComponent(0.32)
            case .dangerSolid:
                bg = isHighlighted ? KuroUITheme.danger.blended(withFraction: 0.16, of: .black) ?? KuroUITheme.danger : KuroUITheme.danger
                fg = .white
            }
        }
        bg.setFill()
        path.fill()
        if let stroke {
            stroke.setStroke()
            path.lineWidth = 1.0
            path.stroke()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: (variant == .primary || variant == .dangerSolid) ? .medium : .regular),
            .foregroundColor: fg
        ]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: bounds.midX - sz.width * 0.5, y: bounds.midY - sz.height * 0.5 - 0.5), withAttributes: attrs)
    }
}

/// Minimal monochrome vector toggle switch (zero bitmap overhead).
private final class KuroSwitchControl: NSControl {
    var isOn: Bool = false { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(isOn: Bool, target: AnyObject?, action: Selector?) {
        self.isOn = isOn
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 20))
        self.target = target
        self.action = action
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isOn.toggle()
        if let action { NSApp.sendAction(action, to: target, from: self) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: track, xRadius: track.height * 0.5, yRadius: track.height * 0.5)
        let trackColor = isOn ? KuroUITheme.accent : KuroUITheme.switchOff
        (isEnabled ? trackColor : trackColor.withAlphaComponent(0.45)).setFill()
        path.fill()

        let d: CGFloat = bounds.height - 4
        let knobX = isOn ? (bounds.width - d - 2) : 2
        let knob = NSBezierPath(ovalIn: NSRect(x: knobX, y: 2, width: d, height: d))
        let knobColor = isOn ? KuroUITheme.accentForeground : NSColor.white
        knobColor.withAlphaComponent(isEnabled ? 0.98 : 0.72).setFill()
        knob.fill()
    }
}

private final class KuroTabBarView: NSView {
    var titles: [String] = [] { didSet { needsDisplay = true } }
    var selectedIndex: Int = 0 { didSet { needsDisplay = true } }
    var onSelect: ((Int) -> Void)?
    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        guard !titles.isEmpty else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let segW = bounds.width / CGFloat(titles.count)
        let idx = max(0, min(titles.count - 1, Int(pt.x / segW)))
        if idx != selectedIndex {
            selectedIndex = idx
            onSelect?(idx)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        KuroUITheme.surfaceMuted.setFill()
        bg.fill()

        guard !titles.isEmpty else { return }
        let pad: CGFloat = 3
        let segW = (bounds.width - pad * 2) / CGFloat(titles.count)
        for (i, title) in titles.enumerated() {
            let segRect = NSRect(x: pad + CGFloat(i) * segW, y: pad, width: segW, height: bounds.height - pad * 2)
            let active = (i == selectedIndex)
            if active {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
                shadow.shadowOffset = NSSize(width: 0, height: -1)
                shadow.shadowBlurRadius = 2.5
                shadow.set()
                let pill = NSBezierPath(roundedRect: segRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
                KuroUITheme.tabActiveBg.setFill()
                pill.fill()
                NSGraphicsContext.restoreGraphicsState()

                let pillStroke = NSBezierPath(roundedRect: segRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
                KuroUITheme.border.withAlphaComponent(0.8).setStroke()
                pillStroke.lineWidth = 0.75
                pillStroke.stroke()
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12.5, weight: active ? .semibold : .regular),
                .foregroundColor: active ? KuroUITheme.ink : KuroUITheme.secondaryInk
            ]
            let sz = (title as NSString).size(withAttributes: attrs)
            (title as NSString).draw(at: NSPoint(x: segRect.midX - sz.width * 0.5, y: segRect.midY - sz.height * 0.5 - 0.5), withAttributes: attrs)
        }
    }
}

/// Consolidated KuroCat Preferences window (warm light/dark adaptive cards, 3 tabs, releases contentView on close).
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onSettingsChanged: (() -> Void)?
    var onScaleChanged: ((CGFloat) -> Void)?
    var onResetPoseAndPosition: (() -> Void)?
    var onOpenDressingRoom: (() -> Void)?
    var onOpenSkinManager: (() -> Void)?
    var onSkinsDirectoryChanged: (() -> Void)?
    var onRenameSkin: ((String) -> Void)?
    var onDeleteSkin: ((String) -> Void)?
    var onImportKeyboardSkin: (() -> Void)?
    var onApplyWindowLevel: (() -> Void)?
    var onApplyOBSMode: (() -> Void)?
    var onAutoHideChanged: (() -> Void)?
    var getAutoStart: (() -> Bool)?
    var setAutoStart: ((Bool) -> Void)?
    var onLanguageChanged: (() -> Void)?
    var onHotkeysChanged: (() -> Void)?
    var onToolsEnabledChanged: (() -> Void)?
    var onToolPreferencesChanged: (() -> Void)?

    private var activeTab: Int = 0
    private var skinPopup: NSPopUpButton?
    private var skinsDirLabel: NSTextField?
    private var resetSkinsDirBtn: KuroThemedButton?
    private var kbPopup: NSPopUpButton?
    private var eyePopup: NSPopUpButton?
    private var tabletPopup: NSPopUpButton?
    private var trackpadPopup: NSPopUpButton?
    private var typingLimbPopup: NSPopUpButton?
    private var obsPopup: NSPopUpButton?
    private var langSeg: NSSegmentedControl?
    private var terminalPopup: NSPopUpButton?
    private var toolsEnabledSwitch: KuroSwitchControl?
    private var shortcutRecorders: [(id: String, view: ShortcutRecorderView, status: NSTextField)] = []
    private var selectedToolID: String?
    private var toolPickerIDs: [String] = []
    private var toolEnabledSwitch: KuroSwitchControl?
    private var screenshotIncludeKuroCatSwitch: KuroSwitchControl?
    private var showHiddenSwitch: KuroSwitchControl?
    private var iconSizeSeg: NSSegmentedControl?
    private var sortSeg: NSSegmentedControl?
    private var globalHotkeyRecorder: ShortcutRecorderView?
    private var hotkeyStatusLabel: NSTextField?
    private var quickCaptureRecorder: ShortcutRecorderView?
    private var quickCaptureStatusLabel: NSTextField?
    private var noteFontPopup: NSPopUpButton?
    private var noteFontSizeStepper: NSStepper?
    private var noteFontSizeLabel: NSTextField?
    private var noteMarkdownSwitch: KuroSwitchControl?
    private var copyPathRecorder: ModifierRecorderView?
    private var terminalModifierRecorder: ModifierRecorderView?
    private var imageModeControl: NSSegmentedControl?
    private var imageFormatPopup: NSPopUpButton?
    private var imageQualitySlider: NSSlider?
    private var imageQualityLabel: NSTextField?
    private var imageSuffixField: NSTextField?

    private var whiteOutlineSwitch: KuroSwitchControl?
    private var skinSwapSwitch: KuroSwitchControl?
    private var flipSwitch: KuroSwitchControl?
    private var angerSwitch: KuroSwitchControl?
    private var alwaysHuntSwitch: KuroSwitchControl?
    private var dragAnimSwitch: KuroSwitchControl?
    private var badgesSwitch: KuroSwitchControl?
    private var mouseBadgesSwitch: KuroSwitchControl?
    private var legendsSwitch: KuroSwitchControl?
    private var marqueeSwitch: KuroSwitchControl?
    private var marqueeModePopup: NSPopUpButton!
    private var keySoundPopup: NSPopUpButton?
    private var keySoundSlider: NSSlider?
    private var keySoundValLabel: NSTextField?
    private var purrPopup: NSPopUpButton?
    private var purrSlider: NSSlider?
    private var purrValLabel: NSTextField?
    private var levelKeyboardSwitch: KuroSwitchControl?
    private var fullscreenOverlaySwitch: KuroSwitchControl?
    private var clickThroughSwitch: KuroSwitchControl?
    private var autoHideSwitch: KuroSwitchControl?
    private var autoHeadphonesSwitch: KuroSwitchControl?
    private var obsHideSwitch: KuroSwitchControl?
    private var autoStartSwitch: KuroSwitchControl?
    private var hourlySwitch: KuroSwitchControl?

    private var rotSlider: NSSlider?
    private var rotValLabel: NSTextField?
    private var scaleSlider: NSSlider?
    private var scaleValLabel: NSTextField?

    private var skinIds: [String] = []
    private var kbIds: [String] = []

    init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 548),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = KuroUITheme.windowBg
        super.init(window: win)
        win.delegate = self
        win.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func tr(_ zh: String, _ en: String, _ ru: String) -> String {
        L(zh, en, ru)
    }

    func windowWillClose(_ notification: Notification) {
        // Never leave global hotkeys suspended when the settings window goes away.
        window?.makeFirstResponder(nil)
        HotKeyManager.shared.resume()
        // Drop the view hierarchy & backing layers when closed so idle memory stays near zero.
        clearControlRefs()
        window?.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        HotKeyManager.shared.resume()
    }

    private func clearControlRefs() {
        skinPopup = nil; skinsDirLabel = nil; resetSkinsDirBtn = nil
        kbPopup = nil; eyePopup = nil; tabletPopup = nil; trackpadPopup = nil; typingLimbPopup = nil
        obsPopup = nil; langSeg = nil
        terminalPopup = nil; toolsEnabledSwitch = nil; shortcutRecorders = []
        toolPickerIDs = []; toolEnabledSwitch = nil; showHiddenSwitch = nil
        iconSizeSeg = nil; sortSeg = nil
        globalHotkeyRecorder = nil; hotkeyStatusLabel = nil
        copyPathRecorder = nil; terminalModifierRecorder = nil
        imageModeControl = nil; imageFormatPopup = nil; imageQualitySlider = nil
        imageQualityLabel = nil; imageSuffixField = nil
        whiteOutlineSwitch = nil; flipSwitch = nil; angerSwitch = nil; dragAnimSwitch = nil
        skinSwapSwitch = nil
        badgesSwitch = nil; mouseBadgesSwitch = nil; legendsSwitch = nil; marqueeSwitch = nil
        marqueeModePopup = nil
        keySoundPopup = nil; keySoundSlider = nil; keySoundValLabel = nil
        purrPopup = nil; purrSlider = nil; purrValLabel = nil
        levelKeyboardSwitch = nil; fullscreenOverlaySwitch = nil; clickThroughSwitch = nil
        autoHideSwitch = nil; autoHeadphonesSwitch = nil; obsHideSwitch = nil
        autoStartSwitch = nil; hourlySwitch = nil
        rotSlider = nil; rotValLabel = nil; scaleSlider = nil; scaleValLabel = nil
    }

    func syncWindowLevel() {
        guard let window else { return }
        window.level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func present() {
        syncWindowLevel()
        rebuildUI()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func refresh() {
        guard window?.isVisible == true else { return }
        rebuildUI()
    }

    private func makeBtn(_ title: String, variant: KuroThemedButton.Variant, action: Selector, frame: NSRect, fontSize: CGFloat = 11.5) -> KuroThemedButton {
        let btn = KuroThemedButton(title: title, target: self, action: action)
        btn.isBordered = false
        btn.variant = variant
        btn.fontSize = fontSize
        btn.frame = frame
        return btn
    }

    private func rebuildUI() {
        window?.makeFirstResponder(nil)
        HotKeyManager.shared.resume()
        guard let win = window else { return }
        clearControlRefs()
        let s = CatSettings.shared
        win.title = tr("KuroCat 设置", "KuroCat Settings", "Настройки KuroCat")
        win.backgroundColor = KuroUITheme.windowBg

        let winW: CGFloat = 520
        let winH: CGFloat = 548
        let padX: CGFloat = 20
        let cardW: CGFloat = winW - padX * 2

        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.6.0"

        // MARK: Minimal Typographic Header (no logo, no bulky banner card)
        let titleLbl = NSTextField(labelWithString: tr("KuroCat 设置", "KuroCat Settings", "Настройки KuroCat"))
        titleLbl.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLbl.textColor = KuroUITheme.ink
        titleLbl.frame = NSRect(x: padX, y: 10, width: 260, height: 22)
        root.addSubview(titleLbl)

        let activeName = s.activeSkin.localizedName
        let customCount = SkinLibrary.shared.skins.count
        let subText = customCount > 0
            ? tr("当前皮肤：\(activeName) · 已导入 \(customCount) 款", "Active: \(activeName) · \(customCount) imported", "Текущий: \(activeName) · импортировано: \(customCount)")
            : tr("当前皮肤：\(activeName)", "Active: \(activeName)", "Текущий: \(activeName)")
        let subLbl = NSTextField(labelWithString: subText)
        subLbl.font = .systemFont(ofSize: 12)
        subLbl.textColor = KuroUITheme.secondaryInk
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: padX, y: 34, width: cardW - 70, height: 16)
        root.addSubview(subLbl)

        let verPill = KuroBadgePillView(
            frame: NSRect(x: winW - padX - 52, y: 12, width: 52, height: 20),
            text: "v\(ver)",
            bg: KuroUITheme.surfaceMuted,
            fg: KuroUITheme.secondaryInk
        )
        root.addSubview(verPill)

        // MARK: 3-Tab Minimal Segmented Switcher (no emoji)
        let tabBar = KuroTabBarView(frame: NSRect(x: padX, y: 62, width: cardW, height: 32))
        tabBar.titles = [
            tr("外观", "Appearance", "Внешний вид"),
            tr("互动", "Interaction", "Взаимодействие"),
            tr("系统", "System", "Система"),
            tr("工具", "Tools", "Инструменты")
        ]
        tabBar.selectedIndex = activeTab
        tabBar.onSelect = { [weak self] idx in
            self?.activeTab = idx
            self?.rebuildUI()
        }
        root.addSubview(tabBar)

        // MARK: Scrollable Body for Active Tab
        let bodyY: CGFloat = 106
        let bodyH: CGFloat = winH - bodyY - 56
        let scroll = NSScrollView(frame: NSRect(x: 0, y: bodyY, width: winW, height: bodyH))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: winW, height: bodyH))
        var y: CGFloat = 4
        let rowH: CGFloat = 41

        func addCard(rows: Int, builder: (NSView, CGFloat) -> Void) {
            let h = CGFloat(rows) * rowH + 6
            let card = SettingsCardView(frame: NSRect(x: padX, y: y, width: cardW, height: h))
            builder(card, rowH)
            doc.addSubview(card)
            y += h + 10
        }

        func addRowDivider(_ card: NSView, yPos: CGFloat) {
            let div = NSView(frame: NSRect(x: 16, y: yPos, width: cardW - 32, height: 1))
            div.wantsLayer = true
            div.layer?.backgroundColor = KuroUITheme.divider.cgColor
            card.addSubview(div)
        }

        func makeLabel(_ text: String, yPos: CGFloat, width: CGFloat = 260) -> NSTextField {
            let lbl = NSTextField(labelWithString: text)
            lbl.font = .systemFont(ofSize: 13, weight: .regular)
            lbl.textColor = KuroUITheme.ink
            lbl.frame = NSRect(x: 16, y: yPos + 11, width: width, height: 19)
            return lbl
        }

        func makeSwitch(_ on: Bool, action: Selector, yPos: CGFloat) -> KuroSwitchControl {
            let sw = KuroSwitchControl(isOn: on, target: self, action: action)
            sw.frame = NSRect(x: cardW - 16 - 36, y: yPos + (rowH - 20) * 0.5, width: 36, height: 20)
            return sw
        }

        if activeTab == 0 {
            addCard(rows: 9) { card, rh in
                // Row 0: Cat Skin + inline Rename / Delete (only when custom skin active)
                let hasCustomActive = !s.customSkin.isEmpty && SkinLibrary.shared.skin(id: s.customSkin) != nil
                card.addSubview(makeLabel(tr("猫咪皮肤", "Cat Skin", "Скин кота"), yPos: 3, width: 80))
                let popup = NSPopUpButton(frame: NSRect(x: 104, y: 9, width: hasCustomActive ? 248 : 360, height: 24), pullsDown: false)
                skinIds = []
                for coat in CatCoatTheme.allCases {
                    popup.addItem(withTitle: coat.localizedName)
                    skinIds.append("coat:\(coat.rawValue)")
                }
                for sk in SkinLibrary.shared.skins {
                    popup.addItem(withTitle: SkinLibrary.shared.displayName(for: sk))
                    skinIds.append("custom:\(sk.id)")
                }
                if !s.customSkin.isEmpty, let idx = skinIds.firstIndex(of: "custom:\(s.customSkin)") {
                    popup.selectItem(at: idx)
                } else if let idx = skinIds.firstIndex(of: "coat:\(s.coatTheme.rawValue)") {
                    popup.selectItem(at: idx)
                }
                popup.target = self
                popup.action = #selector(onSkinSelected)
                card.addSubview(popup)
                skinPopup = popup

                if hasCustomActive {
                    card.addSubview(makeBtn(tr("改名", "Rename", "Переименовать"), variant: .secondary, action: #selector(onTapRenameSkin), frame: NSRect(x: 358, y: 9, width: 50, height: 24)))
                    card.addSubview(makeBtn(tr("删除", "Delete", "Удалить"), variant: .danger, action: #selector(onTapDeleteSkin), frame: NSRect(x: 414, y: 9, width: 50, height: 24)))
                }
                addRowDivider(card, yPos: 3 + rh)

                // Row 1: Skins Folder path + Choose / Open / Reset
                let r1 = 3 + rh
                card.addSubview(makeLabel(tr("皮肤目录", "Skins Dir", "Папка"), yPos: r1, width: 80))
                let dirDisplay = (SkinLibrary.directory.path as NSString).abbreviatingWithTildeInPath
                let dirLbl = NSTextField(labelWithString: dirDisplay)
                dirLbl.font = .systemFont(ofSize: 11.5)
                dirLbl.textColor = KuroUITheme.secondaryInk
                dirLbl.lineBreakMode = .byTruncatingMiddle
                dirLbl.toolTip = SkinLibrary.directory.path
                dirLbl.frame = NSRect(x: 104, y: r1 + 12, width: 162, height: 17)
                card.addSubview(dirLbl)
                skinsDirLabel = dirLbl

                card.addSubview(makeBtn(tr("更改", "Choose", "Изменить"), variant: .secondary, action: #selector(onTapChooseSkinsDir), frame: NSRect(x: 272, y: r1 + 8, width: 56, height: 24)))
                card.addSubview(makeBtn(tr("打开", "Open", "Открыть"), variant: .secondary, action: #selector(onTapOpenSkinsDir), frame: NSRect(x: 334, y: r1 + 8, width: 56, height: 24)))
                let rstDirBtn = makeBtn(tr("默认", "Reset", "Сбросить"), variant: .secondary, action: #selector(onTapResetSkinsDir), frame: NSRect(x: 396, y: r1 + 8, width: 68, height: 24))
                rstDirBtn.isEnabled = SkinLibrary.isUsingCustomDirectory
                card.addSubview(rstDirBtn)
                resetSkinsDirBtn = rstDirBtn
                addRowDivider(card, yPos: r1 + rh)

                // Row 2: Keyboard Theme + Import
                let r2 = 3 + rh * 2
                card.addSubview(makeLabel(tr("键盘配色", "Keyboard", "Клавиатура"), yPos: r2, width: 80))
                let kbP = NSPopUpButton(frame: NSRect(x: 104, y: r2 + 8, width: 274, height: 24), pullsDown: false)
                kbIds = []
                KeyboardSkinLibrary.shared.reload()
                for kb in KeyboardTheme.allCases {
                    kbP.addItem(withTitle: kb.localizedName)
                    kbIds.append("theme:\(kb.rawValue)")
                }
                for kb in KeyboardSkinLibrary.shared.skins {
                    kbP.addItem(withTitle: kb.name)
                    kbIds.append("custom:\(kb.id)")
                }
                if !s.customKeyboard.isEmpty, let idx = kbIds.firstIndex(of: "custom:\(s.customKeyboard)") {
                    kbP.selectItem(at: idx)
                } else if let idx = kbIds.firstIndex(of: "theme:\(s.keyboardTheme.rawValue)") {
                    kbP.selectItem(at: idx)
                }
                kbP.target = self
                kbP.action = #selector(onKBSelected)
                card.addSubview(kbP)
                kbPopup = kbP
                card.addSubview(makeBtn(tr("导入…", "Import…", "Импорт…"), variant: .secondary, action: #selector(onTapImportKB), frame: NSRect(x: 386, y: r2 + 8, width: 78, height: 24)))
                addRowDivider(card, yPos: r2 + rh)

                // Row 3: Eye Color
                let r3 = 3 + rh * 3
                card.addSubview(makeLabel(tr("瞳色", "Eye Color", "Глаза"), yPos: r3, width: 80))
                let eyeP = NSPopUpButton(frame: NSRect(x: 104, y: r3 + 8, width: 360, height: 24), pullsDown: false)
                for eye in EyeColorTheme.allCases {
                    eyeP.addItem(withTitle: eye.localizedName)
                }
                if let idx = EyeColorTheme.allCases.firstIndex(of: s.eyeTheme) { eyeP.selectItem(at: idx) }
                eyeP.target = self
                eyeP.action = #selector(onEyeSelected)
                card.addSubview(eyeP)
                eyePopup = eyeP
                addRowDivider(card, yPos: r3 + rh)

                // Row 4: White Outline toggle
                let r4 = 3 + rh * 4
                card.addSubview(makeLabel(tr("白色外描边（贴纸风）", "White Sticker Outline", "Белая обводка (как у стикера)"), yPos: r4, width: 340))
                let outlineSw = makeSwitch(s.whiteOutline, action: #selector(onToggleWhiteOutline), yPos: r4)
                card.addSubview(outlineSw)
                whiteOutlineSwitch = outlineSw
                addRowDivider(card, yPos: r4 + rh)

                // Row 5: Horizontal Flip toggle
                let r5 = 3 + rh * 5
                card.addSubview(makeLabel(tr("水平镜像翻转", "Flip Horizontal", "Отразить по горизонтали"), yPos: r5, width: 340))
                let flipSw = makeSwitch(s.flipHorizontal, action: #selector(onToggleFlip), yPos: r5)
                card.addSubview(flipSw)
                flipSwitch = flipSw
                addRowDivider(card, yPos: r5 + rh)

                // Row 6: Rotation Angle slider (monochrome track fill matches theme)
                let r6 = 3 + rh * 6
                card.addSubview(makeLabel(tr("旋转角度", "Rotation", "Поворот"), yPos: r6, width: 80))
                let rSl = NSSlider(value: Double(s.rotationDeg), minValue: -180, maxValue: 180, target: self, action: #selector(onRotationChanged))
                rSl.trackFillColor = KuroUITheme.accent
                rSl.frame = NSRect(x: 104, y: r6 + 10, width: 226, height: 20)
                card.addSubview(rSl)
                rotSlider = rSl
                let rVal = NSTextField(labelWithString: "\(Int(s.rotationDeg.rounded()))°")
                rVal.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                rVal.textColor = KuroUITheme.secondaryInk
                rVal.alignment = .right
                rVal.frame = NSRect(x: 334, y: r6 + 11, width: 44, height: 18)
                card.addSubview(rVal)
                rotValLabel = rVal
                card.addSubview(makeBtn(tr("回正 0°", "Reset 0°", "На 0°"), variant: .secondary, action: #selector(onResetRotation), frame: NSRect(x: 386, y: r6 + 8, width: 78, height: 24)))
                addRowDivider(card, yPos: r6 + rh)

                // Row 7: Scale slider
                let r7 = 3 + rh * 7
                card.addSubview(makeLabel(tr("桌宠大小", "Scale", "Размер"), yPos: r7, width: 80))
                let sSl = NSSlider(value: Double(s.scale), minValue: 0.45, maxValue: 2.0, target: self, action: #selector(onScaleSliderChanged))
                sSl.trackFillColor = KuroUITheme.accent
                sSl.frame = NSRect(x: 104, y: r7 + 10, width: 226, height: 20)
                card.addSubview(sSl)
                scaleSlider = sSl
                let sVal = NSTextField(labelWithString: "\(Int((s.scale * 100).rounded()))%")
                sVal.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                sVal.textColor = KuroUITheme.secondaryInk
                sVal.alignment = .right
                sVal.frame = NSRect(x: 334, y: r7 + 11, width: 44, height: 18)
                card.addSubview(sVal)
                scaleValLabel = sVal
                card.addSubview(makeBtn(tr("重置位置", "Reset", "Сбросить"), variant: .secondary, action: #selector(onTapResetPose), frame: NSRect(x: 386, y: r7 + 8, width: 78, height: 24)))
                addRowDivider(card, yPos: r7 + rh)

                // Row 8: 换肤动画（新猫滑入 → 顶头 → 旧猫滑出）
                let r8 = 3 + rh * 8
                card.addSubview(makeLabel(tr("换肤动画（新猫滑入并顶头换位）", "Skin Swap Animation", "Анимация смены скина"), yPos: r8, width: 340))
                let swapSw = makeSwitch(s.skinSwapAnimation, action: #selector(onToggleSkinSwap), yPos: r8)
                card.addSubview(swapSw)
                skinSwapSwitch = swapSw
            }
        } else if activeTab == 1 {
            addCard(rows: 18) { card, rh in
                card.addSubview(makeLabel(tr("拎起拖拽动画", "Scruff-Drag Lift Animation", "Анимация «за шкирку» при перетаскивании"), yPos: 3, width: 360))
                let dragSw = makeSwitch(s.enableDragAnimation, action: #selector(onToggleDragAnim), yPos: 3)
                card.addSubview(dragSw); dragAnimSwitch = dragSw
                addRowDivider(card, yPos: 3 + rh)

                let r1 = 3 + rh
                card.addSubview(makeLabel(tr("打字过快时生气表情", "Angry Expression on Fast Typing", "Злая мордочка при быстром наборе"), yPos: r1, width: 360))
                let angerSw = makeSwitch(s.enableAnger, action: #selector(onToggleAnger), yPos: r1)
                card.addSubview(angerSw); angerSwitch = angerSw
                addRowDivider(card, yPos: r1 + rh)

                let r2 = 3 + rh * 2
                card.addSubview(makeLabel(tr("显示按键气泡", "Show Key Badges", "Показывать пузырьки клавиш"), yPos: r2, width: 360))
                let badgesSw = makeSwitch(s.showKeyBadges, action: #selector(onToggleBadges), yPos: r2)
                card.addSubview(badgesSw); badgesSwitch = badgesSw
                addRowDivider(card, yPos: r2 + rh)

                let r3 = 3 + rh * 3
                card.addSubview(makeLabel(tr("显示鼠标点击提示", "Show Mouse Click Badges", "Показывать подсказки кликов мыши"), yPos: r3, width: 360))
                let mBadgesSw = makeSwitch(s.showMouseBadges, action: #selector(onToggleMouseBadges), yPos: r3)
                card.addSubview(mBadgesSw); mouseBadgesSwitch = mBadgesSw
                addRowDivider(card, yPos: r3 + rh)

                let r4 = 3 + rh * 4
                card.addSubview(makeLabel(tr("多键打字方式", "Multi-Key Typing", "Набор несколькими клавишами"), yPos: r4, width: 120))
                let limbP = NSPopUpButton(frame: NSRect(x: 144, y: r4 + 8, width: 320, height: 24), pullsDown: false)
                limbP.addItems(withTitles: [
                    tr("后脚 + 尾巴（3键后脚 / 4键尾巴）", "Hind Foot + Tail (3-Key / 4-Key)", "Задняя лапа + хвост (3 клавиши / 4 клавиши)"),
                    tr("仅后脚打字", "3rd Hind Foot Only", "Только задняя лапа"),
                    tr("仅尾巴打字", "Tail Typing Only", "Только хвост"),
                    tr("仅两只前爪打字", "Two Front Paws Only", "Только две передние лапы")
                ])
                let limbIdx: Int = s.footEasterEgg ? (s.tailEasterEgg ? 0 : 1) : (s.tailEasterEgg ? 2 : 3)
                limbP.selectItem(at: limbIdx)
                limbP.target = self
                limbP.action = #selector(onTypingLimbSelected)
                card.addSubview(limbP); typingLimbPopup = limbP
                addRowDivider(card, yPos: r4 + rh)

                let r5 = 3 + rh * 5
                card.addSubview(makeLabel(tr("显示键盘字符", "Show Keycap Legends", "Показывать символы на клавишах"), yPos: r5, width: 360))
                let legSw = makeSwitch(s.showKeyLegends, action: #selector(onToggleLegends), yPos: r5)
                card.addSubview(legSw); legendsSwitch = legSw
                addRowDivider(card, yPos: r5 + rh)

                let r6 = 3 + rh * 6
                card.addSubview(makeLabel(tr("键盘跑马灯流光", "Keyboard RGB Marquee", "RGB-подсветка клавиатуры"), yPos: r6, width: 360))
                let marqSw = makeSwitch(s.keyboardMarquee, action: #selector(onToggleMarquee), yPos: r6)
                card.addSubview(marqSw); marqueeSwitch = marqSw
                addRowDivider(card, yPos: r6 + rh)

                let r7 = 3 + rh * 7
                card.addSubview(makeLabel(tr("跑马灯模式", "Marquee Mode", "Режим подсветки"), yPos: r7, width: 120))
                let mmP = NSPopUpButton(frame: NSRect(x: 144, y: r7 + 8, width: 320, height: 24), pullsDown: false)
                mmP.addItems(withTitles: Self.marqueeModeTitles())
                mmP.selectItem(at: KeyboardMarqueeMode.allCases.firstIndex(of: s.marqueeMode) ?? 0)
                mmP.target = self
                mmP.action = #selector(onMarqueeModeSelected)
                mmP.isEnabled = s.keyboardMarquee
                card.addSubview(mmP); marqueeModePopup = mmP
                addRowDivider(card, yPos: r7 + rh)

                let r8 = 3 + rh * 8
                card.addSubview(makeLabel(tr("键盘水平摆放", "Level Keyboard", "Ровная клавиатура"), yPos: r8, width: 360))
                let lvlSw = makeSwitch(s.levelKeyboard, action: #selector(onToggleLevelKeyboard), yPos: r8)
                card.addSubview(lvlSw); levelKeyboardSwitch = lvlSw
                addRowDivider(card, yPos: r8 + rh)

                let r9 = 3 + rh * 9
                card.addSubview(makeLabel(tr("数位板与触控笔", "Tablet & Stylus", "Планшет и стилус"), yPos: r9, width: 120))
                let tabP = NSPopUpButton(frame: NSRect(x: 144, y: r9 + 8, width: 320, height: 24), pullsDown: false)
                tabP.addItems(withTitles: [
                    tr("自动检测", "Auto-Detect", "Автоопределение"),
                    tr("始终显示数位板", "Always Show Tablet", "Всегда показывать планшет"),
                    tr("始终显示鼠标", "Always Show Mouse", "Всегда показывать мышь")
                ])
                tabP.selectItem(at: max(0, min(2, s.tabletMode)))
                tabP.target = self
                tabP.action = #selector(onTabletSelected)
                card.addSubview(tabP); tabletPopup = tabP
                addRowDivider(card, yPos: r9 + rh)

                let tpRow = r9 + rh
                card.addSubview(makeLabel(tr("触控板", "Trackpad", "Трекпад"), yPos: tpRow, width: 120))
                let padP = NSPopUpButton(frame: NSRect(x: 144, y: tpRow + 8, width: 320, height: 24), pullsDown: false)
                padP.addItems(withTitles: [
                    tr("自动检测", "Auto-Detect", "Автоопределение"),
                    tr("始终显示触控板", "Always Show Trackpad", "Всегда показывать трекпад"),
                    tr("始终显示鼠标", "Always Show Mouse", "Всегда показывать мышь")
                ])
                padP.selectItem(at: max(0, min(2, s.trackpadMode)))
                padP.target = self
                padP.action = #selector(onTrackpadSelected)
                card.addSubview(padP); trackpadPopup = padP
                addRowDivider(card, yPos: tpRow + rh)

                let r10 = tpRow + rh
                card.addSubview(makeLabel(tr("始终保持狩猎姿态", "Always Stay in Hunting Pose", "Всегда в охотничьей позе"), yPos: r10, width: 360))
                let huntSw = makeSwitch(s.alwaysHunt, action: #selector(onToggleAlwaysHunt), yPos: r10)
                card.addSubview(huntSw); alwaysHuntSwitch = huntSw
                addRowDivider(card, yPos: r10 + rh)

                let gamepadRow = r10 + rh
                card.addSubview(makeLabel(tr("手柄模式", "Gamepad Layout", "Геймпад"), yPos: gamepadRow, width: 120))
                let gamepad = NSPopUpButton(frame: NSRect(x: 144,y: gamepadRow+8,width: 320,height: 24))
                gamepad.addItems(withTitles: [
                    tr("自动询问", "Ask Automatically", "Спрашивать при подключении"), "Xbox", "PlayStation", "Nintendo Switch",
                    tr("关闭手柄模式", "Off", "Выключено")
                ])
                gamepad.selectItem(at:s.gamepadMode)
                gamepad.target = self
                gamepad.action = #selector(onGamepadModeSelected(_:))
                card.addSubview(gamepad)
                addRowDivider(card, yPos: gamepadRow + rh)

                // Optional mechanical keyboard sounds (off by default) + volume.
                let soundRow = gamepadRow + rh
                card.addSubview(makeLabel(tr("键盘音效", "Keyboard Sound", "Звук клавиатуры"), yPos: soundRow, width: 120))
                let soundP = NSPopUpButton(frame: NSRect(x: 144, y: soundRow + 8, width: 320, height: 24), pullsDown: false)
                soundP.addItems(withTitles: [
                    tr("关闭", "Off", "Выкл."),
                    tr("红轴（线性 · 沉稳）", "Linear (Red Switch)", "Линейные (красные)"),
                    tr("茶轴（段落 · 温润）", "Tactile (Brown Switch)", "Тактильные (коричневые)"),
                    tr("青轴（清脆 · 咔哒）", "Clicky (Blue Switch)", "Кликающие (синие)"),
                    tr("麻将音（厚润 · 咯哒）", "Mahjong (Marbly Thock)", "Маджонг (гулкий клик)")
                ])
                soundP.selectItem(at: max(0, min(4, s.keySoundProfile)))
                soundP.target = self
                soundP.action = #selector(onKeySoundSelected)
                card.addSubview(soundP); keySoundPopup = soundP
                addRowDivider(card, yPos: soundRow + rh)

                let volRow = soundRow + rh
                card.addSubview(makeLabel(tr("音效音量", "Sound Volume", "Громкость звука"), yPos: volRow, width: 120))
                let volSl = NSSlider(value: Double(s.keySoundVolume), minValue: 0, maxValue: 100,
                                     target: self, action: #selector(onKeySoundVolumeChanged))
                volSl.trackFillColor = KuroUITheme.accent
                volSl.frame = NSRect(x: 144, y: volRow + 10, width: 266, height: 20)
                volSl.isEnabled = s.keySoundProfile != 0
                card.addSubview(volSl); keySoundSlider = volSl
                let volVal = NSTextField(labelWithString: "\(s.keySoundVolume)%")
                volVal.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                volVal.textColor = KuroUITheme.secondaryInk
                volVal.alignment = .right
                volVal.frame = NSRect(x: 416, y: volRow + 11, width: 48, height: 18)
                card.addSubview(volVal); keySoundValLabel = volVal
                addRowDivider(card, yPos: volRow + rh)

                // Cozy cat purring sound (pet/sleep by default, or continuous white noise; stops on anger/dizzy).
                let purrRow = volRow + rh
                card.addSubview(makeLabel(tr("呼噜声", "Cat Purring", "Мурлыканье"), yPos: purrRow, width: 120))
                let purrP = NSPopUpButton(frame: NSRect(x: 144, y: purrRow + 8, width: 320, height: 24), pullsDown: false)
                purrP.addItems(withTitles: [
                    tr("关闭", "Off", "Выкл."),
                    tr("摸头与睡觉（默认）", "Pet & Sleep (Default)", "Поглаживание и сон"),
                    tr("常驻白噪音（生气/眩晕停止）", "Always White Noise", "Постоянное (белый шум)")
                ])
                purrP.selectItem(at: max(0, min(2, s.purrMode)))
                purrP.target = self
                purrP.action = #selector(onPurrSelected)
                card.addSubview(purrP); purrPopup = purrP
                addRowDivider(card, yPos: purrRow + rh)

                let pVolRow = purrRow + rh
                card.addSubview(makeLabel(tr("呼噜音量", "Purr Volume", "Громкость мурлыканья"), yPos: pVolRow, width: 120))
                let pVolSl = NSSlider(value: Double(s.purrVolume), minValue: 0, maxValue: 100,
                                      target: self, action: #selector(onPurrVolumeChanged))
                pVolSl.trackFillColor = KuroUITheme.accent
                pVolSl.frame = NSRect(x: 144, y: pVolRow + 10, width: 266, height: 20)
                pVolSl.isEnabled = s.purrMode != 0
                card.addSubview(pVolSl); purrSlider = pVolSl
                let pVolVal = NSTextField(labelWithString: "\(s.purrVolume)%")
                pVolVal.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                pVolVal.textColor = KuroUITheme.secondaryInk
                pVolVal.alignment = .right
                pVolVal.frame = NSRect(x: 416, y: pVolRow + 11, width: 48, height: 18)
                card.addSubview(pVolVal); purrValLabel = pVolVal
                addRowDivider(card, yPos: pVolRow + rh)

                let r11 = pVolRow + rh
                card.addSubview(makeLabel(tr("启用工具（悬停按钮与快捷键）", "Enable Tools (Hover Rail & Shortcuts)", "Включить инструменты (панель и сочетания)"), yPos: r11, width: 360))
                let toolsSw = makeSwitch(s.toolsEnabled, action: #selector(onToggleToolsEnabled), yPos: r11)
                card.addSubview(toolsSw); toolsEnabledSwitch = toolsSw
            }
        } else if activeTab == 2 {
            addCard(rows: 9) { card, rh in
                card.addSubview(makeLabel(tr("全屏应用上方置顶显示", "Always On Top Over Fullscreen", "Поверх полноэкранных приложений"), yPos: 3, width: 360))
                let fsSw = makeSwitch(s.fullScreenOverlay, action: #selector(onToggleFullscreenOverlay), yPos: 3)
                card.addSubview(fsSw); fullscreenOverlaySwitch = fsSw
                addRowDivider(card, yPos: 3 + rh)

                let r1 = 3 + rh
                card.addSubview(makeLabel(tr("完全鼠标穿透（按住 ⌥Option 拖动）", "Full Click-Through (Hold ⌥Option)", "Полностью пропускать клики (зажмите ⌥Option)"), yPos: r1, width: 360))
                let ctSw = makeSwitch(s.fullClickThrough, action: #selector(onToggleClickThrough), yPos: r1)
                card.addSubview(ctSw); clickThroughSwitch = ctSw
                addRowDivider(card, yPos: r1 + rh)

                let r2 = 3 + rh * 2
                card.addSubview(makeLabel(tr("全屏应用时自动隐藏", "Auto-Hide in Fullscreen Apps", "Скрывать в полноэкранных приложениях"), yPos: r2, width: 360))
                let ahSw = makeSwitch(s.autoHideFullscreen, action: #selector(onToggleAutoHide), yPos: r2)
                card.addSubview(ahSw); autoHideSwitch = ahSw
                addRowDivider(card, yPos: r2 + rh)

                let r3 = 3 + rh * 3
                card.addSubview(makeLabel(tr("OBS 直播捕获", "OBS Capture", "Захват в OBS"), yPos: r3, width: 120))
                let obsP = NSPopUpButton(frame: NSRect(x: 144, y: r3 + 8, width: 320, height: 24), pullsDown: false)
                obsP.addItems(withTitles: [
                    tr("关闭（正常悬浮）", "Off (Normal Overlay)", "Выкл. (обычное окно поверх)"),
                    tr("OBS 透明窗口捕获", "OBS Transparent Window", "OBS: прозрачное окно"),
                    tr("OBS 绿幕模式 (#00FF00)", "OBS Green Screen (#00FF00)", "OBS: хромакей (#00FF00)")
                ])
                obsP.selectItem(at: max(0, min(2, s.obsCaptureMode)))
                obsP.target = self
                obsP.action = #selector(onOBSSelected)
                card.addSubview(obsP); obsPopup = obsP
                addRowDivider(card, yPos: r3 + rh)

                let r4 = 3 + rh * 4
                card.addSubview(makeLabel(tr("OBS 后台捕获（隐藏桌面小猫）", "OBS Background Capture", "OBS: фоновый захват (кот на рабочем столе скрыт)"), yPos: r4, width: 360))
                let ohSw = makeSwitch(s.obsHideDesktop, action: #selector(onToggleOBSHide), yPos: r4)
                ohSw.isEnabled = (s.obsCaptureMode > 0)
                card.addSubview(ohSw); obsHideSwitch = ohSw
                addRowDivider(card, yPos: r4 + rh)

                let r5 = 3 + rh * 5
                card.addSubview(makeLabel(tr("开机自动启动", "Launch at Login", "Запускать при входе в систему"), yPos: r5, width: 360))
                let asSw = makeSwitch(getAutoStart?() ?? false, action: #selector(onToggleAutoStart), yPos: r5)
                card.addSubview(asSw); autoStartSwitch = asSw
                addRowDivider(card, yPos: r5 + rh)

                let r6 = 3 + rh * 6
                card.addSubview(makeLabel(tr("整点猫头报时", "Hourly Announcement", "Ежечасное оповещение"), yPos: r6, width: 360))
                let hrSw = makeSwitch(s.hourlyAnnouncement, action: #selector(onToggleHourlyAnnouncement), yPos: r6)
                card.addSubview(hrSw); hourlySwitch = hrSw
                addRowDivider(card, yPos: r6 + rh)

                let r7 = 3 + rh * 7
                card.addSubview(makeLabel(tr("听歌自动戴耳机", "Auto Headphones on Music", "Наушники, когда играет музыка"), yPos: r7, width: 360))
                let hpSw = makeSwitch(s.autoHeadphonesOnMusic, action: #selector(onToggleAutoHeadphones), yPos: r7)
                card.addSubview(hpSw); autoHeadphonesSwitch = hpSw
                addRowDivider(card, yPos: r7 + rh)

                let r8 = 3 + rh * 8
                card.addSubview(makeLabel("语言 / Language / Язык", yPos: r8, width: 180))
                let lgSeg = NSSegmentedControl(labels: ["简体中文", "English", "Русский"], trackingMode: .selectOne, target: self, action: #selector(onLangChanged))
                lgSeg.selectedSegment = AppLanguage.allCases.firstIndex(of: s.appLanguage) ?? 0
                lgSeg.frame = NSRect(x: cardW - 16 - 230, y: r8 + 8, width: 230, height: 24)
                card.addSubview(lgSeg); langSeg = lgSeg
            }
        } else {
            let tools = ToolRegistry.shared.tools
            if selectedToolID == nil || !tools.contains(where: { $0.id == selectedToolID }) {
                selectedToolID = tools.first?.id
            }

            if let selected = tools.first(where: { $0.id == selectedToolID }) {
                let preferences = ToolPreferences.shared
                let toolID = selected.id

                if tools.count > 1 {
                    toolPickerIDs = tools.map(\.id)
                    addCard(rows: 1) { card, _ in
                        card.addSubview(makeLabel(tr("工具", "Tool", "Инструмент"), yPos: 3, width: 120))
                        let picker = NSPopUpButton(frame: NSRect(x: 144, y: 11, width: 320, height: 24), pullsDown: false)
                        picker.addItems(withTitles: tools.map(\.title))
                        if let index = toolPickerIDs.firstIndex(of: toolID) {
                            picker.selectItem(at: index)
                        }
                        picker.target = self
                        picker.action = #selector(onToolSelected(_:))
                        card.addSubview(picker)
                    }
                }

                if let fileTool = selected as? FileMenuTool {
                    addCard(rows: 5) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(tr("启用", "Enable", "Включить"), yPos: r0, width: 120))
                        let enableSw = makeSwitch(!preferences.isHidden(toolID) && fileTool.isEnabled, action: #selector(onToggleToolEnabled), yPos: r0)
                        enableSw.isEnabled = fileTool.isEnabled
                        card.addSubview(enableSw); toolEnabledSwitch = enableSw
                        addRowDivider(card, yPos: r0 + rh)

                        let r1 = r0 + rh
                        card.addSubview(makeLabel(tr("显示隐藏文件", "Show Hidden Files", "Показывать скрытые файлы"), yPos: r1, width: 360))
                        let hiddenSw = makeSwitch(
                            preferences.showHidden(for: toolID, fallback: fileTool.options.showHidden),
                            action: #selector(onToggleShowHidden),
                            yPos: r1
                        )
                        card.addSubview(hiddenSw); showHiddenSwitch = hiddenSw
                        addRowDivider(card, yPos: r1 + rh)

                        let r2 = r1 + rh
                        card.addSubview(makeLabel(tr("图标大小", "Icon Size", "Размер значков"), yPos: r2, width: 120))
                        let iconSeg = NSSegmentedControl(
                            labels: [tr("小 (16 pt)", "Small (16 pt)", "Малый (16 pt)"), tr("大 (32 pt)", "Large (32 pt)", "Большой (32 pt)")],
                            trackingMode: .selectOne,
                            target: self,
                            action: #selector(onIconSizeChanged)
                        )
                        iconSeg.selectedSegment = preferences.iconSize >= 24 ? 1 : 0
                        iconSeg.frame = NSRect(x: 144, y: r2 + 8, width: 320, height: 24)
                        card.addSubview(iconSeg); iconSizeSeg = iconSeg
                        addRowDivider(card, yPos: r2 + rh)

                        let r3 = r2 + rh
                        card.addSubview(makeLabel(tr("排序", "Sort", "Сортировка"), yPos: r3, width: 120))
                        let sortControl = NSSegmentedControl(
                            labels: [tr("文件夹在前", "Folders First", "Папки сначала"), tr("文件夹在后", "Folders Last", "Папки в конце"), tr("仅按名称", "Name Only", "Только имя")],
                            trackingMode: .selectOne,
                            target: self,
                            action: #selector(onSortChanged)
                        )
                        switch fileTool.options.sort {
                        case .foldersFirst: sortControl.selectedSegment = 0
                        case .foldersLast: sortControl.selectedSegment = 1
                        case .name: sortControl.selectedSegment = 2
                        }
                        sortControl.frame = NSRect(x: 144, y: r3 + 8, width: 320, height: 24)
                        card.addSubview(sortControl); sortSeg = sortControl
                        addRowDivider(card, yPos: r3 + rh)

                        let r4 = r3 + rh
                        card.addSubview(makeLabel(tr("终端", "Terminal", "Терминал"), yPos: r4, width: 120))
                        let termP = NSPopUpButton(frame: NSRect(x: 144, y: r4 + 8, width: 320, height: 24), pullsDown: false)
                        termP.addItems(withTitles: ["Terminal", "iTerm", tr("自定义…", "Custom…", "Другой…")])
                        let termRaw = UserDefaults.standard.object(forKey: "KuroCat.TerminalApp") as? Int ?? 0
                        termP.selectItem(at: max(0, min(2, termRaw)))
                        termP.target = self
                        termP.action = #selector(onTerminalSelected(_:))
                        card.addSubview(termP); terminalPopup = termP
                    }

                    addCard(rows: 6) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(tr("显示菜单（全局快捷键）", "Show Menu (Global Shortcut)", "Показать меню (глобальное сочетание)"), yPos: r0, width: 200))
                        let recorder = ShortcutRecorderView(frame: NSRect(x: 220, y: r0 + 8, width: 150, height: 26))
                        recorder.combo = HotKeyStore.shared.binding(for: toolID)?.combo
                        card.addSubview(recorder); globalHotkeyRecorder = recorder
                        let reset = makeBtn(
                            tr("恢复默认", "Reset", "Сброс"),
                            variant: .secondary,
                            action: #selector(onRestoreDefaultHotkey),
                            frame: NSRect(x: 380, y: r0 + 8, width: 84, height: 26),
                            fontSize: 11
                        )
                        card.addSubview(reset)

                        let status = NSTextField(labelWithString: "")
                        status.font = .systemFont(ofSize: 10.5)
                        status.textColor = .secondaryLabelColor
                        status.lineBreakMode = .byTruncatingTail
                        status.frame = NSRect(x: 16, y: r0 + rh + 15, width: 448, height: 14)
                        card.addSubview(status); hotkeyStatusLabel = status
                        if let issue = HotKeyManager.shared.lastIssues[toolID] {
                            status.stringValue = hotKeyIssueText(issue)
                            status.textColor = .systemRed
                        } else {
                            status.stringValue = HotKeyStore.shared.binding(for: toolID) == nil
                                ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                                : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                        }
                        recorder.onRecordingChanged = { recording in
                            if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                        }
                        recorder.onChange = { [weak self, weak recorder, weak status] combo in
                            guard let self, let recorder, let status else { return }
                            self.applyShortcut(combo, toolID: toolID, recorder: recorder, status: status)
                        }
                        addRowDivider(card, yPos: r0 + rh)

                        let r2 = r0 + rh * 2
                        card.addSubview(makeLabel(tr("复制完整路径", "Copy Full Path", "Копировать полный путь"), yPos: r2, width: 200))
                        let copyRecorder = ModifierRecorderView(frame: NSRect(x: 220, y: r2 + 8, width: 150, height: 26))
                        copyRecorder.carbonModifiers = preferences.copyPathModifiers
                        copyRecorder.onChange = { [weak self] modifiers in self?.onCopyPathModifierChanged(modifiers) }
                        card.addSubview(copyRecorder); copyPathRecorder = copyRecorder
                        let copyHelp = NSTextField(labelWithString: tr(
                            "按住上述修饰键，左键点击菜单项即可复制其完整路径。",
                            "Hold the modifier above and left-click a menu item to copy its full path.",
                            "Удерживайте модификатор и щёлкните пункт, чтобы скопировать путь."
                        ))
                        copyHelp.font = .systemFont(ofSize: 10.5)
                        copyHelp.textColor = .secondaryLabelColor
                        copyHelp.lineBreakMode = .byTruncatingTail
                        copyHelp.frame = NSRect(x: 16, y: r2 + rh + 15, width: 448, height: 14)
                        card.addSubview(copyHelp)
                        addRowDivider(card, yPos: r2 + rh * 2)

                        let r4 = r0 + rh * 4
                        card.addSubview(makeLabel(tr("在终端中打开", "Open in Terminal", "Открыть в терминале"), yPos: r4, width: 200))
                        let terminalRecorder = ModifierRecorderView(frame: NSRect(x: 220, y: r4 + 8, width: 150, height: 26))
                        terminalRecorder.carbonModifiers = preferences.terminalModifiers
                        terminalRecorder.onChange = { [weak self] modifiers in self?.onTerminalModifierChanged(modifiers) }
                        card.addSubview(terminalRecorder); terminalModifierRecorder = terminalRecorder
                        let termHelp = NSTextField(labelWithString: tr(
                            "按住上述修饰键，左键点击菜单项即可用终端打开其目录。",
                            "Hold the modifier above and left-click a menu item to open its folder in the terminal.",
                            "Удерживайте модификатор и щёлкните пункт, чтобы открыть папку в терминале."
                        ))
                        termHelp.font = .systemFont(ofSize: 10.5)
                        termHelp.textColor = .secondaryLabelColor
                        termHelp.lineBreakMode = .byTruncatingTail
                        termHelp.frame = NSRect(x: 16, y: r4 + rh + 15, width: 448, height: 14)
                        card.addSubview(termHelp)
                    }
                } else if #available(macOS 15.0, *), let noteTool = selected as? StickyNotesTool {
                    let displayPrefs = StickyNotesDisplayPrefs.shared
                    addCard(rows: 5) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(tr("启用", "Enable", "Включить"), yPos: r0, width: 120))
                        let enableSw = makeSwitch(
                            !preferences.isHidden(toolID) && noteTool.isEnabled,
                            action: #selector(onToggleToolEnabled),
                            yPos: r0
                        )
                        enableSw.isEnabled = noteTool.isEnabled
                        card.addSubview(enableSw); toolEnabledSwitch = enableSw
                        addRowDivider(card, yPos: r0 + rh)

                        let r1 = r0 + rh
                        card.addSubview(makeLabel(tr("字体", "Note Font", "Шрифт заметок"), yPos: r1, width: 200))
                        let faces = StickyNotesInk.faces
                        let fontP = NSPopUpButton(frame: NSRect(x: 220, y: r1 + 8, width: 244, height: 24), pullsDown: false)
                        fontP.addItems(withTitles: faces.map(\.localizedName))
                        let currentFace = StickyNotesInk.face(for: displayPrefs.fontName)
                        fontP.selectItem(at: faces.firstIndex(of: currentFace) ?? 0)
                        fontP.target = self
                        fontP.action = #selector(onNoteFontChanged(_:))
                        card.addSubview(fontP); noteFontPopup = fontP
                        addRowDivider(card, yPos: r1 + rh)

                        let r2 = r1 + rh
                        card.addSubview(makeLabel(tr("字号", "Font Size", "Размер шрифта"), yPos: r2, width: 200))
                        let sizeLabel = NSTextField(labelWithString: String(
                            format: "%.1f pt", displayPrefs.fontSize
                        ))
                        sizeLabel.font = .systemFont(ofSize: 11.5)
                        sizeLabel.textColor = .secondaryLabelColor
                        sizeLabel.frame = NSRect(x: 220, y: r2 + 9, width: 62, height: 20)
                        card.addSubview(sizeLabel); noteFontSizeLabel = sizeLabel
                        let stepper = NSStepper(frame: NSRect(x: 286, y: r2 + 6, width: 19, height: 27))
                        stepper.minValue = Double(StickyNotesDisplayPrefs.minimumFontSize)
                        stepper.maxValue = Double(StickyNotesDisplayPrefs.maximumFontSize)
                        stepper.increment = Double(StickyNotesDisplayPrefs.fontStep)
                        stepper.doubleValue = Double(displayPrefs.fontSize)
                        stepper.target = self
                        stepper.action = #selector(onNoteFontSizeChanged(_:))
                        card.addSubview(stepper); noteFontSizeStepper = stepper
                        let sizeHint = NSTextField(labelWithString: tr(
                            "⌃= / ⌃- 在编辑区实时调整",
                            "⌃= / ⌃- adjusts while editing",
                            "⌃= / ⌃- меняет размер при правке"
                        ))
                        sizeHint.font = .systemFont(ofSize: 10.5)
                        sizeHint.textColor = .secondaryLabelColor
                        sizeHint.frame = NSRect(x: 314, y: r2 + 9, width: 150, height: 20)
                        card.addSubview(sizeHint)
                        addRowDivider(card, yPos: r2 + rh)

                        let r3 = r2 + rh
                        card.addSubview(makeLabel(tr("Markdown 排版", "Markdown Styling", "Стиль Markdown"), yPos: r3, width: 200))
                        let mdSwitch = makeSwitch(
                            displayPrefs.markdownEnabled,
                            action: #selector(onNoteMarkdownChanged),
                            yPos: r3
                        )
                        card.addSubview(mdSwitch); noteMarkdownSwitch = mdSwitch
                        addRowDivider(card, yPos: r3 + rh)

                        let r4 = r3 + rh
                        card.addSubview(makeLabel(tr("便签数据", "Notes Data", "Данные заметок"), yPos: r4, width: 120))
                        card.addSubview(makeBtn(
                            tr("打开文件夹", "Open Folder", "Открыть папку"),
                            variant: .secondary,
                            action: #selector(onOpenNotesFolder),
                            frame: NSRect(x: 140, y: r4 + 8, width: 100, height: 24),
                            fontSize: 10.5
                        ))
                        card.addSubview(makeBtn(
                            tr("全部便签与归档…", "All Notes & Archive…", "Все заметки и архив…"),
                            variant: .secondary,
                            action: #selector(onOpenNotesLibrary),
                            frame: NSRect(x: 246, y: r4 + 8, width: 122, height: 24),
                            fontSize: 10.5
                        ))
                        let unpin = makeBtn(
                            tr("取消全部钉住", "Unpin All", "Открепить все"),
                            variant: .secondary,
                            action: #selector(onUnpinAllNotes),
                            frame: NSRect(x: 374, y: r4 + 8, width: 90, height: 24),
                            fontSize: 10.5
                        )
                        unpin.isEnabled = noteTool.pinnedCount > 0
                        card.addSubview(unpin)
                        addRowDivider(card, yPos: r4 + rh)
                    }

                    addCard(rows: 3) { card, rh in
                        let r0: CGFloat = 3

                        // Row 1 — show the deck.
                        card.addSubview(makeLabel(tr("显示便签（全局快捷键）", "Show Notes (Global Shortcut)", "Показать заметки (глобальное сочетание)"), yPos: r0, width: 200))
                        let deckRecorder = ShortcutRecorderView(frame: NSRect(x: 220, y: r0 + 8, width: 150, height: 26))
                        deckRecorder.combo = HotKeyStore.shared.binding(for: toolID)?.combo
                        card.addSubview(deckRecorder); globalHotkeyRecorder = deckRecorder
                        card.addSubview(makeBtn(
                            tr("恢复默认", "Reset", "Сброс"),
                            variant: .secondary,
                            action: #selector(onRestoreDefaultHotkey),
                            frame: NSRect(x: 380, y: r0 + 8, width: 84, height: 26),
                            fontSize: 11
                        ))

                        // Row 2 — Quick Capture.
                        let r1 = r0 + rh
                        card.addSubview(makeLabel(tr("极速速记（全局快捷键）", "Quick Capture (Global Shortcut)", "Быстрая заметка (глобальное сочетание)"), yPos: r1, width: 200))
                        let quickID = StickyNotesHotKeys.quickCaptureBindingID(for: toolID)
                        let quickRecorder = ShortcutRecorderView(frame: NSRect(x: 220, y: r1 + 8, width: 150, height: 26))
                        quickRecorder.combo = HotKeyStore.shared.binding(for: quickID)?.combo
                        card.addSubview(quickRecorder); quickCaptureRecorder = quickRecorder
                        card.addSubview(makeBtn(
                            tr("恢复默认", "Reset", "Сброс"),
                            variant: .secondary,
                            action: #selector(onRestoreDefaultQuickCapture),
                            frame: NSRect(x: 380, y: r1 + 8, width: 84, height: 26),
                            fontSize: 11
                        ))

                        // Row 3 — status for both bindings.
                        let r2 = r1 + rh
                        let deckStatus = NSTextField(labelWithString: "")
                        deckStatus.font = .systemFont(ofSize: 10.5)
                        deckStatus.textColor = .secondaryLabelColor
                        deckStatus.lineBreakMode = .byTruncatingTail
                        deckStatus.frame = NSRect(x: 16, y: r2 + 8, width: 220, height: 14)
                        card.addSubview(deckStatus); hotkeyStatusLabel = deckStatus
                        if let issue = HotKeyManager.shared.lastIssues[toolID] {
                            deckStatus.stringValue = hotKeyIssueText(issue)
                            deckStatus.textColor = .systemRed
                        } else {
                            deckStatus.stringValue = HotKeyStore.shared.binding(for: toolID) == nil
                                ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                                : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                        }

                        let quickStatus = NSTextField(labelWithString: "")
                        quickStatus.font = .systemFont(ofSize: 10.5)
                        quickStatus.textColor = .secondaryLabelColor
                        quickStatus.lineBreakMode = .byTruncatingTail
                        quickStatus.frame = NSRect(x: 240, y: r2 + 8, width: 224, height: 14)
                        card.addSubview(quickStatus); quickCaptureStatusLabel = quickStatus
                        if let issue = HotKeyManager.shared.lastIssues[quickID] {
                            quickStatus.stringValue = hotKeyIssueText(issue)
                            quickStatus.textColor = .systemRed
                        } else {
                            quickStatus.stringValue = HotKeyStore.shared.binding(for: quickID) == nil
                                ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                                : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                        }

                        deckRecorder.onRecordingChanged = { recording in
                            if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                        }
                        deckRecorder.onChange = { [weak self, weak deckRecorder, weak deckStatus] combo in
                            guard let self, let deckRecorder, let deckStatus else { return }
                            self.applyShortcut(combo, toolID: toolID, recorder: deckRecorder, status: deckStatus)
                        }
                        quickRecorder.onRecordingChanged = { recording in
                            if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                        }
                        quickRecorder.onChange = { [weak self, weak quickRecorder, weak quickStatus] combo in
                            guard let self, let quickRecorder, let quickStatus else { return }
                            self.applyShortcut(combo, toolID: quickID, recorder: quickRecorder, status: quickStatus)
                        }
                    }
                } else if #available(macOS 14.0, *), let clipTool = selected as? ClipboardTool {
                    let pasteByDefault = preferences.pasteByDefault(
                        for: toolID,
                        fallback: clipTool.options.pasteByDefault
                    )
                    addCard(rows: 9) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(tr("启用", "Enable", "Включить"), yPos: r0, width: 120))
                        let enableSw = makeSwitch(
                            !preferences.isHidden(toolID) && clipTool.isEnabled,
                            action: #selector(onToggleToolEnabled),
                            yPos: r0
                        )
                        enableSw.isEnabled = clipTool.isEnabled
                        card.addSubview(enableSw); toolEnabledSwitch = enableSw
                        addRowDivider(card, yPos: r0 + rh)

                        let r1 = r0 + rh
                        card.addSubview(makeLabel(
                            tr("选中后自动粘贴", "Auto-Paste on Select", "Автовставка при выборе"),
                            yPos: r1,
                            width: 260
                        ))
                        let pasteSw = makeSwitch(
                            pasteByDefault,
                            action: #selector(onToggleClipboardAutoPaste(_:)),
                            yPos: r1
                        )
                        card.addSubview(pasteSw)
                        addRowDivider(card, yPos: r1 + rh)

                        let r2 = r1 + rh
                        if pasteByDefault {
                            if ClipboardAccessibility.isTrusted {
                                card.addSubview(makeLabel(
                                    tr("已获得辅助功能权限，选中后将自动粘贴。",
                                       "Accessibility is granted; selections paste automatically.",
                                       "Доступ разрешён: выбранное вставляется автоматически."),
                                    yPos: r2,
                                    width: 440
                                ))
                            } else {
                                card.addSubview(makeLabel(
                                    tr("未授予辅助功能权限，将仅复制到剪贴板。",
                                       "Accessibility is not granted; KuroCat will only copy.",
                                       "Нет доступа «Универсальный доступ»: только копирование."),
                                    yPos: r2,
                                    width: 300
                                ))
                                card.addSubview(makeBtn(
                                    tr("打开系统设置…", "Open System Settings…", "Открыть настройки…"),
                                    variant: .secondary,
                                    action: #selector(onOpenAccessibilitySettings),
                                    frame: NSRect(x: 324, y: r2 + 8, width: 140, height: 24),
                                    fontSize: 11
                                ))
                            }
                        } else {
                            card.addSubview(makeLabel(
                                tr("关闭时仅写回剪贴板，不会请求任何新权限。",
                                   "When off, KuroCat only copies and never asks for new permissions.",
                                   "Когда выключено, KuroCat только копирует и не запрашивает доступ."),
                                yPos: r2,
                                width: 440
                            ))
                        }
                        addRowDivider(card, yPos: r2 + rh)

                        let r3 = r2 + rh
                        card.addSubview(makeLabel(tr("历史上限", "History Limit", "Лимит истории"), yPos: r3, width: 120))
                        let limitP = NSPopUpButton(
                            frame: NSRect(x: 144, y: r3 + 8, width: 320, height: 24),
                            pullsDown: false
                        )
                        let limits = [50, 100, 200, 500]
                        let currentLimit = preferences.clipboardMaxItems(
                            for: toolID,
                            fallback: clipTool.options.maxItems
                        )
                        limitP.addItems(withTitles: limits.map(String.init))
                        if let index = limits.firstIndex(of: currentLimit) {
                            limitP.selectItem(at: index)
                        } else if let nearest = limits.enumerated().min(by: {
                            abs($0.element - currentLimit) < abs($1.element - currentLimit)
                        }) {
                            limitP.selectItem(at: nearest.offset)
                        }
                        limitP.target = self
                        limitP.action = #selector(onClipboardLimitChanged(_:))
                        card.addSubview(limitP)
                        addRowDivider(card, yPos: r3 + rh)

                        let r4 = r3 + rh
                        card.addSubview(makeLabel(tr("搜索模式", "Search Mode", "Режим поиска"), yPos: r4, width: 120))
                        let modeP = NSPopUpButton(
                            frame: NSRect(x: 144, y: r4 + 8, width: 320, height: 24),
                            pullsDown: false
                        )
                        modeP.addItems(withTitles: ClipboardSearchMode.allCases.map(\.localizedName))
                        modeP.selectItem(at: ClipboardSearchMode.allCases.firstIndex(
                            of: clipTool.effectiveSearchMode
                        ) ?? 0)
                        modeP.target = self
                        modeP.action = #selector(onClipboardSearchModeChanged(_:))
                        card.addSubview(modeP)
                        addRowDivider(card, yPos: r4 + rh)

                        let r5 = r4 + rh
                        card.addSubview(makeLabel(tr("剪贴板数据", "Clipboard Data", "Данные буфера"), yPos: r5, width: 120))
                        card.addSubview(makeBtn(
                            tr("打开文件夹", "Open Folder", "Открыть папку"),
                            variant: .secondary,
                            action: #selector(onOpenClipboardFolder),
                            frame: NSRect(x: 144, y: r5 + 8, width: 160, height: 24),
                            fontSize: 11
                        ))
                        card.addSubview(makeBtn(
                            tr("清空未置顶", "Clear Unpinned", "Очистить незакреплённое"),
                            variant: .secondary,
                            action: #selector(onClearClipboardUnpinned),
                            frame: NSRect(x: 312, y: r5 + 8, width: 152, height: 24),
                            fontSize: 11
                        ))
                        addRowDivider(card, yPos: r5 + rh)

                        let r6 = r5 + rh
                        card.addSubview(makeLabel(
                            tr("排序方式", "Sort By", "Сортировка"),
                            yPos: r6,
                            width: 120
                        ))
                        let sortP = NSPopUpButton(
                            frame: NSRect(x: 144, y: r6 + 8, width: 320, height: 24),
                            pullsDown: false
                        )
                        let sortModes = ClipboardSortMode.allCases
                        sortP.addItems(withTitles: [
                            tr("最近复制", "Last Copied", "Последнее копирование"),
                            tr("首次复制", "First Copied", "Первое копирование"),
                            tr("复制次数", "Most Copied", "Число копий")
                        ])
                        sortP.selectItem(at: sortModes.firstIndex(of: clipTool.effectiveSortBy) ?? 0)
                        sortP.target = self
                        sortP.action = #selector(onClipboardSortChanged(_:))
                        card.addSubview(sortP)
                        addRowDivider(card, yPos: r6 + rh)

                        let r7 = r6 + rh
                        card.addSubview(makeLabel(
                            tr("置顶位置", "Pin Position", "Позиция закреплённых"),
                            yPos: r7,
                            width: 120
                        ))
                        let pinP = NSPopUpButton(
                            frame: NSRect(x: 144, y: r7 + 8, width: 320, height: 24),
                            pullsDown: false
                        )
                        pinP.addItems(withTitles: [
                            tr("列表顶部", "Top of List", "Вверху списка"),
                            tr("列表底部", "Bottom of List", "Внизу списка")
                        ])
                        pinP.selectItem(at: clipTool.effectivePinTo == .bottom ? 1 : 0)
                        pinP.target = self
                        pinP.action = #selector(onClipboardPinToChanged(_:))
                        card.addSubview(pinP)
                        addRowDivider(card, yPos: r7 + rh)

                        let r8 = r7 + rh
                        card.addSubview(makeLabel(
                            tr("清空时不再提示", "Suppress Clear Alert", "Не спрашивать при очистке"),
                            yPos: r8,
                            width: 260
                        ))
                        card.addSubview(makeSwitch(
                            clipTool.effectiveSuppressClearAlert,
                            action: #selector(onClipboardSuppressClearChanged(_:)),
                            yPos: r8
                        ))
                    }

                    addCard(rows: 2) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(
                            tr("显示剪贴板（全局快捷键）", "Show Clipboard (Global Shortcut)", "Показать буфер (глобальное сочетание)"),
                            yPos: r0,
                            width: 260
                        ))
                        let recorder = ShortcutRecorderView(frame: NSRect(x: 270, y: r0 + 8, width: 100, height: 26))
                        recorder.combo = HotKeyStore.shared.binding(for: toolID)?.combo
                        card.addSubview(recorder); globalHotkeyRecorder = recorder
                        let reset = makeBtn(
                            tr("恢复 ⌃⇧V", "Reset ⌃⇧V", "Сброс ⌃⇧V"),
                            variant: .secondary,
                            action: #selector(onRestoreDefaultHotkey),
                            frame: NSRect(x: 380, y: r0 + 8, width: 84, height: 26),
                            fontSize: 11
                        )
                        card.addSubview(reset)

                        let status = NSTextField(labelWithString: "")
                        status.font = .systemFont(ofSize: 10.5)
                        status.textColor = .secondaryLabelColor
                        status.lineBreakMode = .byTruncatingTail
                        status.frame = NSRect(x: 16, y: r0 + rh + 15, width: 448, height: 14)
                        card.addSubview(status); hotkeyStatusLabel = status
                        if let issue = HotKeyManager.shared.lastIssues[toolID] {
                            status.stringValue = hotKeyIssueText(issue)
                            status.textColor = .systemRed
                        } else {
                            status.stringValue = HotKeyStore.shared.binding(for: toolID) == nil
                                ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                                : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                        }
                        recorder.onRecordingChanged = { recording in
                            if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                        }
                        recorder.onChange = { [weak self, weak recorder, weak status] combo in
                            guard let self, let recorder, let status else { return }
                            self.applyShortcut(combo, toolID: toolID, recorder: recorder, status: status)
                        }
                    }
                } else if #available(macOS 14.0, *),
                          let screenshot = selected as? ScreenshotTool {
                let preferences = ToolPreferences.shared
                let toolID = screenshot.id

                addCard(rows: 4) { card, rh in
                    let r0: CGFloat = 3
                    card.addSubview(makeLabel(tr("启用", "Enable", "Включить"), yPos: r0, width: 120))
                    let enableSw = makeSwitch(
                        !preferences.isHidden(toolID) && screenshot.isEnabled,
                        action: #selector(onToggleToolEnabled),
                        yPos: r0
                    )
                    enableSw.isEnabled = screenshot.isEnabled
                    card.addSubview(enableSw); toolEnabledSwitch = enableSw
                    addRowDivider(card, yPos: r0 + rh)

                    let r1 = r0 + rh
                    card.addSubview(makeLabel(tr("默认保存目录", "Save Folder", "Папка сохранения"), yPos: r1, width: 120))
                    let pathLabel = NSTextField(labelWithString: screenshot.effectiveSaveDirectory.path)
                    pathLabel.font = .systemFont(ofSize: 11)
                    pathLabel.lineBreakMode = .byTruncatingMiddle
                    pathLabel.frame = NSRect(x: 144, y: r1 + 11, width: 214, height: 16)
                    card.addSubview(pathLabel)
                    let choose = makeBtn(
                        tr("选择目录", "Choose…", "Выбрать…"),
                        variant: .secondary,
                        action: #selector(onScreenshotChooseDirectory),
                        frame: NSRect(x: 364, y: r1 + 6, width: 100, height: 26),
                        fontSize: 11
                    )
                    card.addSubview(choose)
                    addRowDivider(card, yPos: r1 + rh)

                    let r2 = r1 + rh
                    card.addSubview(makeLabel(tr("保存格式", "Format", "Формат"), yPos: r2, width: 120))
                    let formatSeg = NSSegmentedControl(
                        labels: ["PNG", "JPEG"],
                        trackingMode: .selectOne,
                        target: self,
                        action: #selector(onScreenshotFormatChanged(_:))
                    )
                    formatSeg.selectedSegment = screenshot.effectiveImageFormat == .jpeg ? 1 : 0
                    formatSeg.frame = NSRect(x: 144, y: r2 + 8, width: 200, height: 24)
                    card.addSubview(formatSeg)
                    addRowDivider(card, yPos: r2 + rh)

                    let r3 = r2 + rh
                    card.addSubview(makeLabel(tr("截图时包含桌宠", "Include Pet in Shot", "Включать питомца"), yPos: r3, width: 360))
                    let includeSw = makeSwitch(
                        screenshot.effectiveIncludeKuroCat,
                        action: #selector(onScreenshotIncludeKuroCat),
                        yPos: r3
                    )
                    card.addSubview(includeSw); screenshotIncludeKuroCatSwitch = includeSw
                }

                addCard(rows: 3) { card, rh in
                    let r0: CGFloat = 3
                    card.addSubview(makeLabel(tr("屏幕录制权限", "Screen Recording", "Запись экрана"), yPos: r0, width: 160))
                    if ScreenCaptureEngine.hasPermission() {
                        let ok = NSTextField(labelWithString: tr("已授权", "Authorized", "Разрешено"))
                        ok.font = .systemFont(ofSize: 12, weight: .semibold)
                        ok.textColor = .systemGreen
                        ok.frame = NSRect(x: 144, y: r0 + 11, width: 300, height: 16)
                        card.addSubview(ok)
                    } else {
                        let authorize = makeBtn(
                            tr("前往系统设置授权…", "Open Settings…", "Открыть настройки…"),
                            variant: .secondary,
                            action: #selector(onScreenshotPermission),
                            frame: NSRect(x: 144, y: r0 + 6, width: 180, height: 26),
                            fontSize: 11
                        )
                        card.addSubview(authorize)
                    }
                    addRowDivider(card, yPos: r0 + rh)

                    let r1 = r0 + rh
                    card.addSubview(makeLabel(tr("截图（全局快捷键）", "Screenshot (Global Shortcut)", "Снимок (глобальное сочетание)"), yPos: r1, width: 220))
                    let recorder = ShortcutRecorderView(frame: NSRect(x: 220, y: r1 + 8, width: 150, height: 26))
                    recorder.combo = HotKeyStore.shared.binding(for: toolID)?.combo
                    card.addSubview(recorder); globalHotkeyRecorder = recorder
                    let reset = makeBtn(
                        tr("恢复默认", "Reset", "Сброс"),
                        variant: .secondary,
                        action: #selector(onRestoreDefaultHotkey),
                        frame: NSRect(x: 380, y: r1 + 8, width: 84, height: 26),
                        fontSize: 11
                    )
                    card.addSubview(reset)
                    let status = NSTextField(labelWithString: "")
                    status.font = .systemFont(ofSize: 10.5)
                    status.textColor = .secondaryLabelColor
                    status.lineBreakMode = .byTruncatingTail
                    status.frame = NSRect(x: 16, y: r1 + rh + 15, width: 448, height: 14)
                    card.addSubview(status); hotkeyStatusLabel = status
                    if let issue = HotKeyManager.shared.lastIssues[toolID] {
                        status.stringValue = hotKeyIssueText(issue)
                        status.textColor = .systemRed
                    } else {
                        status.stringValue = HotKeyStore.shared.binding(for: toolID) == nil
                            ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                            : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                    }
                    recorder.onRecordingChanged = { recording in
                        if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                    }
                    recorder.onChange = { [weak self, weak recorder, weak status] combo in
                        guard let self, let recorder, let status else { return }
                        self.applyShortcut(combo, toolID: toolID, recorder: recorder, status: status)
                    }
                }
            } else {
#if arch(arm64) && KURO_HAS_IMAGE_CORE
                if let imageTool = selected as? ImageProcessorTool {
                    let toolID = imageTool.id
                    let currentMode = preferences.imageDefaultMode(
                        for: toolID,
                        fallback: imageTool.options.defaultMode
                    )
                    let currentFormat = preferences.imageDefaultFormat(
                        for: toolID,
                        fallback: imageTool.options.defaultFormat
                    )
                    let currentQuality = preferences.imageDefaultQuality(
                        for: toolID,
                        fallback: imageTool.options.defaultQuality
                    )
                    let currentSuffix = preferences.imageOutputSuffix(
                        for: toolID,
                        fallback: imageTool.options.outputSuffix
                    )

                    addCard(rows: 5) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(tr("启用", "Enable", "Включить"), yPos: r0, width: 120))
                        let enableSw = makeSwitch(
                            !preferences.isHidden(toolID) && imageTool.isEnabled,
                            action: #selector(onToggleToolEnabled),
                            yPos: r0
                        )
                        enableSw.isEnabled = imageTool.isEnabled
                        card.addSubview(enableSw); toolEnabledSwitch = enableSw
                        addRowDivider(card, yPos: r0 + rh)

                        let r1 = r0 + rh
                        card.addSubview(makeLabel(
                            tr("默认模式", "Default Mode", "Режим"),
                            yPos: r1,
                            width: 120
                        ))
                        let modeControl = NSSegmentedControl(
                            labels: [
                                tr("压缩", "Compress", "Сжать"),
                                tr("转格式", "Convert", "Конвертировать")
                            ],
                            trackingMode: .selectOne,
                            target: self,
                            action: #selector(onImageModeChanged(_:))
                        )
                        modeControl.selectedSegment = currentMode == .compress ? 0 : 1
                        modeControl.segmentStyle = .rounded
                        modeControl.controlSize = .small
                        modeControl.frame = NSRect(x: 144, y: r1 + 8, width: 200, height: 24)
                        card.addSubview(modeControl); imageModeControl = modeControl
                        addRowDivider(card, yPos: r1 + rh)

                        let r2 = r1 + rh
                        card.addSubview(makeLabel(
                            tr("转格式默认格式", "Convert Format", "Формат конвертации"),
                            yPos: r2,
                            width: 120
                        ))
                        let formatPopup = NSPopUpButton(
                            frame: NSRect(x: 144, y: r2 + 8, width: 320, height: 24),
                            pullsDown: false
                        )
                        let formats = ImageOutputFormat.conversionMenuOrder()
                        for format in formats {
                            formatPopup.addItem(withTitle: format.displayName)
                            formatPopup.lastItem?.representedObject = format.rawValue
                        }
                        formatPopup.selectItem(at: formats.firstIndex(of: currentFormat) ?? 0)
                        formatPopup.target = self
                        formatPopup.action = #selector(onImageFormatChanged(_:))
                        card.addSubview(formatPopup); imageFormatPopup = formatPopup
                        addRowDivider(card, yPos: r2 + rh)

                        let r3 = r2 + rh
                        card.addSubview(makeLabel(
                            tr("默认质量", "Default Quality", "Качество"),
                            yPos: r3,
                            width: 120
                        ))
                        let qualitySlider = NSSlider(
                            value: Double(currentQuality),
                            minValue: 1,
                            maxValue: 100,
                            target: self,
                            action: #selector(onImageQualityChanged(_:))
                        )
                        qualitySlider.trackFillColor = KuroUITheme.accent
                        qualitySlider.frame = NSRect(x: 144, y: r3 + 10, width: 260, height: 20)
                        card.addSubview(qualitySlider); imageQualitySlider = qualitySlider
                        let qualityLabel = NSTextField(labelWithString: "\(currentQuality)")
                        qualityLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                        qualityLabel.textColor = KuroUITheme.secondaryInk
                        qualityLabel.alignment = .right
                        qualityLabel.frame = NSRect(x: 414, y: r3 + 11, width: 50, height: 18)
                        card.addSubview(qualityLabel); imageQualityLabel = qualityLabel
                        addRowDivider(card, yPos: r3 + rh)

                        let r4 = r3 + rh
                        card.addSubview(makeLabel(
                            tr("默认导出后缀", "Default Suffix", "Суффикс"),
                            yPos: r4,
                            width: 120
                        ))
                        let suffixField = NSTextField(frame: NSRect(x: 144, y: r4 + 8, width: 320, height: 24))
                        suffixField.stringValue = currentSuffix
                        suffixField.font = .systemFont(ofSize: 12)
                        suffixField.target = self
                        suffixField.action = #selector(onImageSuffixChanged(_:))
                        (suffixField.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
                        card.addSubview(suffixField); imageSuffixField = suffixField
                    }

                    addCard(rows: 2) { card, rh in
                        let r0: CGFloat = 3
                        card.addSubview(makeLabel(
                            tr(
                                "打开图片处理（全局快捷键）",
                                "Open Image Processor (Global Shortcut)",
                                "Открыть обработку (глобальное сочетание)"
                            ),
                            yPos: r0,
                            width: 260
                        ))
                        let recorder = ShortcutRecorderView(frame: NSRect(x: 270, y: r0 + 8, width: 100, height: 26))
                        recorder.combo = HotKeyStore.shared.binding(for: toolID)?.combo
                        card.addSubview(recorder); globalHotkeyRecorder = recorder
                        card.addSubview(makeBtn(
                            tr("恢复默认", "Reset", "Сброс"),
                            variant: .secondary,
                            action: #selector(onRestoreDefaultHotkey),
                            frame: NSRect(x: 380, y: r0 + 8, width: 84, height: 26),
                            fontSize: 11
                        ))

                        let status = NSTextField(labelWithString: "")
                        status.font = .systemFont(ofSize: 10.5)
                        status.textColor = .secondaryLabelColor
                        status.lineBreakMode = .byTruncatingTail
                        status.frame = NSRect(x: 16, y: r0 + rh + 15, width: 448, height: 14)
                        card.addSubview(status); hotkeyStatusLabel = status
                        if let issue = HotKeyManager.shared.lastIssues[toolID] {
                            status.stringValue = hotKeyIssueText(issue)
                            status.textColor = .systemRed
                        } else {
                            status.stringValue = HotKeyStore.shared.binding(for: toolID) == nil
                                ? tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
                                : tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
                        }
                        recorder.onRecordingChanged = { recording in
                            if recording { HotKeyManager.shared.suspend() } else { HotKeyManager.shared.resume() }
                        }
                        recorder.onChange = { [weak self, weak recorder, weak status] combo in
                            guard let self, let recorder, let status else { return }
                            self.applyShortcut(combo, toolID: toolID, recorder: recorder, status: status)
                        }
                    }
                } else {
                    addCard(rows: 1) { card, _ in
                        card.addSubview(makeLabel(
                            tr("这个工具目前无法配置", "This tool has no settings", "У этого инструмента нет настроек"),
                            yPos: 3,
                            width: 400
                        ))
                    }
                }
#else
                addCard(rows: 1) { card, _ in
                    card.addSubview(makeLabel(
                        tr("这个工具目前无法配置", "This tool has no settings", "У этого инструмента нет настроек"),
                        yPos: 3,
                        width: 400
                    ))
                }
#endif
            }
            }
        }

        doc.frame = NSRect(x: 0, y: 0, width: winW, height: max(bodyH, y + 6))
        scroll.documentView = doc
        root.addSubview(scroll)

        // MARK: Clean Bottom Action Bar (no emoji)
        let footerLine = NSView(frame: NSRect(x: padX, y: winH - 50, width: cardW, height: 1))
        footerLine.wantsLayer = true
        footerLine.layer?.backgroundColor = KuroUITheme.divider.cgColor
        root.addSubview(footerLine)

        let batchBtnTitle = customCount > 0
            ? tr("批量删除皮肤 (\(customCount))", "Batch Delete (\(customCount))", "Удалить скины (\(customCount))")
            : tr("批量删除皮肤", "Batch Delete", "Удалить скины")
        let batchBtn = makeBtn(
            batchBtnTitle,
            variant: customCount > 0 ? .danger : .secondary,
            action: #selector(onTapSkinManager),
            frame: NSRect(x: padX, y: winH - 40, width: 148, height: 28),
            fontSize: 12
        )
        batchBtn.isEnabled = (customCount > 0)
        root.addSubview(batchBtn)

        let importFooterBtn = makeBtn(
            tr("导入皮肤…", "Import Skin…", "Импорт скина…"),
            variant: .primary,
            action: #selector(onTapDressingRoom),
            frame: NSRect(x: winW - padX - 128, y: winH - 40, width: 128, height: 28),
            fontSize: 12
        )
        root.addSubview(importFooterBtn)

        win.contentView = root
    }

    @objc private func onSkinSelected() {
        guard let popup = skinPopup else { return }
        let idx = popup.indexOfSelectedItem
        guard idx >= 0 && idx < skinIds.count else { return }
        let token = skinIds[idx]
        if token.hasPrefix("custom:") {
            CatSettings.shared.overrideSkinIris = false
            CatSettings.shared.customSkin = String(token.dropFirst(7))
        } else if token.hasPrefix("coat:"), let coat = CatCoatTheme(rawValue: String(token.dropFirst(5))) {
            CatSettings.shared.overrideSkinIris = false
            CatSettings.shared.customSkin = ""
            CatSettings.shared.coatTheme = coat
            switch coat {
            case .classicBlack: CatSettings.shared.eyeTheme = .neonChartreuse
            case .siamese: CatSettings.shared.eyeTheme = .siameseBlue
            case .shorthair: CatSettings.shared.eyeTheme = .softAmber
            case .orangeWhite: CatSettings.shared.eyeTheme = .referenceHazel
            }
            if let eIdx = EyeColorTheme.allCases.firstIndex(of: CatSettings.shared.eyeTheme) {
                eyePopup?.selectItem(at: eIdx)
            }
        }
        onSettingsChanged?()
        rebuildUI()
    }

    @objc private func onTapRenameSkin() {
        let id = CatSettings.shared.customSkin
        guard !id.isEmpty else { return }
        onRenameSkin?(id)
    }

    @objc private func onTapDeleteSkin() {
        let id = CatSettings.shared.customSkin
        guard !id.isEmpty else { return }
        onDeleteSkin?(id)
    }

    @objc private func onTapSkinManager() {
        onOpenSkinManager?()
    }

    @objc private func onKBSelected() {
        guard let popup = kbPopup else { return }
        let idx = popup.indexOfSelectedItem
        guard idx >= 0 && idx < kbIds.count else { return }
        let token = kbIds[idx]
        if token.hasPrefix("custom:") {
            CatSettings.shared.customKeyboard = String(token.dropFirst(7))
        } else if token.hasPrefix("theme:"), let kb = KeyboardTheme(rawValue: String(token.dropFirst(6))) {
            CatSettings.shared.customKeyboard = ""
            CatSettings.shared.keyboardTheme = kb
        }
        onSettingsChanged?()
    }

    @objc private func onEyeSelected() {
        guard let popup = eyePopup else { return }
        let idx = popup.indexOfSelectedItem
        guard idx >= 0 && idx < EyeColorTheme.allCases.count else { return }
        CatSettings.shared.overrideSkinIris = true
        CatSettings.shared.eyeTheme = EyeColorTheme.allCases[idx]
        onSettingsChanged?()
        rebuildUI()
    }

    @objc private func onToggleWhiteOutline() {
        CatSettings.shared.whiteOutline = (whiteOutlineSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleSkinSwap() {
        CatSettings.shared.skinSwapAnimation = (skinSwapSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleFlip() {
        CatSettings.shared.flipHorizontal = (flipSwitch?.isOn == true)
        UserDefaults.standard.synchronize()
        onSettingsChanged?()
    }

    @objc private func onRotationChanged() {
        guard let sl = rotSlider else { return }
        var deg = CGFloat(sl.doubleValue)
        for snap in [-180.0, -90.0, 0.0, 90.0, 180.0] as [CGFloat] {
            if abs(deg - snap) < 4.0 { deg = snap; break }
        }
        CatSettings.shared.rotationDeg = deg
        rotValLabel?.stringValue = "\(Int(deg.rounded()))°"
        onSettingsChanged?()
    }

    @objc private func onResetRotation() {
        CatSettings.shared.rotationDeg = 0
        rotSlider?.doubleValue = 0
        rotValLabel?.stringValue = "0°"
        UserDefaults.standard.synchronize()
        onSettingsChanged?()
    }

    @objc private func onScaleSliderChanged() {
        guard let sl = scaleSlider else { return }
        let sc = CGFloat(sl.doubleValue)
        scaleValLabel?.stringValue = "\(Int((sc * 100).rounded()))%"
        onScaleChanged?(sc)
    }

    @objc private func onTapResetPose() {
        CatSettings.shared.rotationDeg = 0
        CatSettings.shared.flipHorizontal = false
        UserDefaults.standard.synchronize()
        onResetPoseAndPosition?()
        rebuildUI()
    }

    @objc private func onTapDressingRoom() { onOpenDressingRoom?() }
    @objc private func onTapImportKB() { onImportKeyboardSkin?() }

    @objc private func onTapChooseSkinsDir() {
        guard let win = window else { return }
        let panel = NSOpenPanel()
        panel.title = tr("选择皮肤文件夹", "Choose Skins Folder", "Выбрать папку скинов")
        panel.prompt = tr("选择", "Choose", "Изменить")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = SkinLibrary.directory
        panel.beginSheetModal(for: win) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            CatSettings.shared.customSkinsDirectory = url.path
            SkinLibrary.shared.reload()
            self?.onSkinsDirectoryChanged?()
            self?.onSettingsChanged?()
            self?.rebuildUI()
        }
    }

    @objc private func onTapOpenSkinsDir() {
        let dir = SkinLibrary.directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func onTapResetSkinsDir() {
        CatSettings.shared.customSkinsDirectory = ""
        SkinLibrary.shared.reload()
        onSkinsDirectoryChanged?()
        onSettingsChanged?()
        rebuildUI()
    }

    @objc private func onToggleDragAnim() {
        CatSettings.shared.enableDragAnimation = (dragAnimSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleAnger() {
        CatSettings.shared.enableAnger = (angerSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleBadges() {
        CatSettings.shared.showKeyBadges = (badgesSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleMouseBadges() {
        CatSettings.shared.showMouseBadges = (mouseBadgesSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onTypingLimbSelected() {
        guard let popup = typingLimbPopup else { return }
        let idx = max(0, min(3, popup.indexOfSelectedItem))
        CatSettings.shared.footEasterEgg = (idx == 0 || idx == 1)
        CatSettings.shared.tailEasterEgg = (idx == 0 || idx == 2)
        onSettingsChanged?()
    }

    @objc private func onToggleLegends() {
        CatSettings.shared.showKeyLegends = (legendsSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onGamepadModeSelected(_ sender: NSPopUpButton) {
        CatSettings.shared.gamepadMode = sender.indexOfSelectedItem
        onSettingsChanged?()
    }

    @objc private func onToggleMarquee() {
        CatSettings.shared.keyboardMarquee = (marqueeSwitch?.isOn == true)
        marqueeModePopup?.isEnabled = CatSettings.shared.keyboardMarquee
        onSettingsChanged?()
    }

    @objc private func onKeySoundSelected() {
        let idx = max(0, min(4, keySoundPopup?.indexOfSelectedItem ?? 0))
        CatSettings.shared.keySoundProfile = idx
        keySoundSlider?.isEnabled = idx != 0
        KeySoundEngine.shared.configure(profile: idx, volume: CatSettings.shared.keySoundVolume)
        KeySoundEngine.shared.preview()
        onSettingsChanged?()
    }

    @objc private func onKeySoundVolumeChanged() {
        guard let sl = keySoundSlider else { return }
        let vol = Int(sl.doubleValue.rounded())
        CatSettings.shared.keySoundVolume = vol
        keySoundValLabel?.stringValue = "\(vol)%"
        KeySoundEngine.shared.configure(profile: CatSettings.shared.keySoundProfile, volume: vol)
        // Preview once the drag ends, not on every step.
        if NSApp.currentEvent?.type == .leftMouseUp { KeySoundEngine.shared.preview() }
    }

    @objc private func onPurrSelected() {
        let idx = max(0, min(2, purrPopup?.indexOfSelectedItem ?? 1))
        CatSettings.shared.purrMode = idx
        purrSlider?.isEnabled = idx != 0
        KeySoundEngine.shared.configurePurr(mode: idx, volume: CatSettings.shared.purrVolume)
        KeySoundEngine.shared.previewPurr()
        onSettingsChanged?()
    }

    @objc private func onPurrVolumeChanged() {
        guard let sl = purrSlider else { return }
        let vol = Int(sl.doubleValue.rounded())
        CatSettings.shared.purrVolume = vol
        purrValLabel?.stringValue = "\(vol)%"
        KeySoundEngine.shared.configurePurr(mode: CatSettings.shared.purrMode, volume: vol)
        if NSApp.currentEvent?.type == .leftMouseUp { KeySoundEngine.shared.previewPurr() }
    }

    @objc private func onMarqueeModeSelected() {
        let modes = KeyboardMarqueeMode.allCases
        let idx = max(0, min(modes.count - 1, marqueeModePopup.indexOfSelectedItem))
        CatSettings.shared.marqueeMode = modes[idx]
        onSettingsChanged?()
    }

    /// Titles for the marquee mode popup, in `KeyboardMarqueeMode.allCases` order.
    private static func marqueeModeTitles() -> [String] {
        let zh = ["循环播放全部（自动轮换）", "单向扫描（左 → 右，原版）", "循环环绕（无缝衔接）", "涟漪扩散（中心向两侧）"]
        let en = ["Cycle All (Auto-Rotate)", "Single Sweep (Left → Right)", "Loop Wrap (Seamless)", "Ripple (Centre → Edges)"]
        let ru = ["Все по кругу (автосмена)", "Одна волна (слева направо)", "Бесшовный цикл", "Рябь (от центра к краям)"]
        return KeyboardMarqueeMode.allCases.enumerated().map { i, _ in L(zh[i], en[i], ru[i]) }
    }

    @objc private func onToggleLevelKeyboard() {
        CatSettings.shared.levelKeyboard = (levelKeyboardSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onTabletSelected() {
        guard let popup = tabletPopup else { return }
        CatSettings.shared.tabletMode = max(0, min(2, popup.indexOfSelectedItem))
        onSettingsChanged?()
    }

    @objc private func onTrackpadSelected() {
        guard let popup = trackpadPopup else { return }
        CatSettings.shared.trackpadMode = max(0, min(2, popup.indexOfSelectedItem))
        onSettingsChanged?()
    }

    @objc private func onToggleFullscreenOverlay() {
        CatSettings.shared.fullScreenOverlay = (fullscreenOverlaySwitch?.isOn == true)
        onApplyWindowLevel?()
    }

    @objc private func onToggleClickThrough() {
        CatSettings.shared.fullClickThrough = (clickThroughSwitch?.isOn == true)
    }

    @objc private func onToggleAutoHide() {
        CatSettings.shared.autoHideFullscreen = (autoHideSwitch?.isOn == true)
        onAutoHideChanged?()
    }

    @objc private func onToggleAlwaysHunt() {
        CatSettings.shared.alwaysHunt = (alwaysHuntSwitch?.isOn == true)
        onSettingsChanged?()
    }

    @objc private func onToggleAutoHeadphones() {
        CatSettings.shared.autoHeadphonesOnMusic = (autoHeadphonesSwitch?.isOn == true)
    }

    @objc private func onOBSSelected() {
        guard let popup = obsPopup else { return }
        let mode = max(0, min(2, popup.indexOfSelectedItem))
        CatSettings.shared.obsCaptureMode = mode
        if mode == 0 {
            CatSettings.shared.obsHideDesktop = false
            obsHideSwitch?.isOn = false
        }
        obsHideSwitch?.isEnabled = (mode > 0)
        onApplyOBSMode?()
    }

    @objc private func onToggleOBSHide() {
        CatSettings.shared.obsHideDesktop = (obsHideSwitch?.isOn == true)
        onApplyOBSMode?()
    }

    @objc private func onToggleAutoStart() {
        setAutoStart?(autoStartSwitch?.isOn == true)
    }

    @objc private func onToggleHourlyAnnouncement() {
        CatSettings.shared.hourlyAnnouncement = (hourlySwitch?.isOn == true)
    }

    @objc private func onLangChanged() {
        guard let seg = langSeg else { return }
        let langs = AppLanguage.allCases
        CatSettings.shared.language = langs[min(max(seg.selectedSegment, 0), langs.count - 1)].rawValue
        onLanguageChanged?()
        rebuildUI()
    }

    func show(tab: Int, selectedToolID: String? = nil) {
        activeTab = max(0, min(3, tab))
        if let selectedToolID { self.selectedToolID = selectedToolID }
        present()
    }

    private var selectedTool: (any KuroTool)? {
        ToolRegistry.shared.tools.first { $0.id == selectedToolID }
    }

    private var selectedFileMenuTool: FileMenuTool? {
        selectedTool as? FileMenuTool
    }

    private func notifyToolPreferencesChanged() {
        onToolPreferencesChanged?()
    }

    @objc private func onToolSelected(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard toolPickerIDs.indices.contains(index) else { return }
        selectedToolID = toolPickerIDs[index]
        rebuildUI()
    }

    @objc private func onToggleToolEnabled() {
        guard let tool = selectedTool else { return }
        let hidden = !(toolEnabledSwitch?.isOn ?? false)
        ToolPreferences.shared.setHidden(hidden, for: tool.id)
        if hidden {
            // Any tool that owns auxiliary windows releases them on disable.
            tool.closeOwnedWindows()
        }
        if hidden, #available(macOS 15.0, *), let noteTool = tool as? StickyNotesTool {
            noteTool.flushAndCloseAll()
        }
        if hidden, #available(macOS 14.0, *), let clipTool = tool as? ClipboardTool {
            clipTool.flushAndClose()
        }
        notifyToolPreferencesChanged()
    }

    @objc private func onToggleClipboardAutoPaste(_ sender: KuroSwitchControl) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        let enabled = sender.isOn
        ToolPreferences.shared.setPasteByDefault(enabled, for: tool.id)
        if enabled && !ClipboardAccessibility.isTrusted {
            ClipboardAccessibility.promptIfNeeded()
        }
        notifyToolPreferencesChanged()
        rebuildUI()
    }

    @objc private func onOpenAccessibilitySettings() {
        guard #available(macOS 14.0, *) else { return }
        ClipboardAccessibility.openSettings()
    }

    @objc private func onClipboardLimitChanged(_ sender: NSPopUpButton) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        let limits = [50, 100, 200, 500]
        let index = min(max(sender.indexOfSelectedItem, 0), limits.count - 1)
        ToolPreferences.shared.setClipboardMaxItems(limits[index], for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onClipboardSearchModeChanged(_ sender: NSPopUpButton) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        let modes = ClipboardSearchMode.allCases
        let index = min(max(sender.indexOfSelectedItem, 0), modes.count - 1)
        ToolPreferences.shared.setClipboardSearchMode(modes[index].rawValue, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onClipboardSortChanged(_ sender: NSPopUpButton) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        let modes = ClipboardSortMode.allCases
        let index = min(max(sender.indexOfSelectedItem, 0), modes.count - 1)
        ToolPreferences.shared.setClipboardSortBy(modes[index].rawValue, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onClipboardPinToChanged(_ sender: NSPopUpButton) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        let positions = ClipboardPinPosition.allCases
        let index = min(max(sender.indexOfSelectedItem, 0), positions.count - 1)
        ToolPreferences.shared.setClipboardPinTo(positions[index].rawValue, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onClipboardSuppressClearChanged(_ sender: KuroSwitchControl) {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        ToolPreferences.shared.setClipboardSuppressClearAlert(sender.isOn, for: tool.id)
        tool.refreshClearAlertSuppression()
        notifyToolPreferencesChanged()
    }

    @objc private func onOpenClipboardFolder() {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        try? FileManager.default.createDirectory(
            at: tool.options.storageDir,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(tool.options.storageDir)
    }

    @objc private func onClearClipboardUnpinned() {
        guard #available(macOS 14.0, *), let tool = selectedTool as? ClipboardTool else { return }
        tool.clearUnpinnedHistory()
        rebuildUI()
    }

    @objc private func onNoteFontChanged(_ sender: NSPopUpButton) {
        guard #available(macOS 15.0, *) else { return }
        let faces = StickyNotesInk.faces
        guard !faces.isEmpty else { return }
        let index = min(max(sender.indexOfSelectedItem, 0), faces.count - 1)
        // Editing display prefs directly must not reload the tool registry —
        // a reload would close any open deck while the user is choosing a font.
        StickyNotesDisplayPrefs.shared.fontName = faces[index].bodyName
    }

    @objc private func onNoteFontSizeChanged(_ sender: NSStepper) {
        guard #available(macOS 15.0, *) else { return }
        let prefs = StickyNotesDisplayPrefs.shared
        prefs.fontSize = CGFloat(sender.doubleValue)
        noteFontSizeLabel?.stringValue = String(format: "%.1f pt", prefs.fontSize)
    }

    @objc private func onNoteMarkdownChanged() {
        guard #available(macOS 15.0, *) else { return }
        StickyNotesDisplayPrefs.shared.markdownEnabled = noteMarkdownSwitch?.isOn == true
    }

    @objc private func onOpenNotesLibrary() {
        guard #available(macOS 15.0, *),
              let tool = selectedTool as? StickyNotesTool else { return }
        tool.openLibrary(mode: .all)
    }

    @objc private func onRestoreDefaultQuickCapture() {
        guard #available(macOS 15.0, *),
              let tool = selectedTool as? StickyNotesTool else { return }
        restoreShortcut(
            KeyComboValidator.defaultQuickCaptureCombo,
            bindingID: StickyNotesHotKeys.quickCaptureBindingID(for: tool.id),
            recorder: quickCaptureRecorder,
            status: quickCaptureStatusLabel
        )
    }

    @objc private func onOpenNotesFolder() {
        guard #available(macOS 15.0, *), let tool = selectedTool as? StickyNotesTool else { return }
        try? FileManager.default.createDirectory(
            at: tool.options.storageDir,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(tool.options.storageDir)
    }

    @objc private func onUnpinAllNotes() {
        guard #available(macOS 15.0, *), let tool = selectedTool as? StickyNotesTool else { return }
        tool.unpinAll()
        rebuildUI()
    }

    @objc private func onToggleShowHidden() {
        guard let tool = selectedFileMenuTool else { return }
        ToolPreferences.shared.setShowHidden(showHiddenSwitch?.isOn == true, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onIconSizeChanged() {
        ToolPreferences.shared.setIconSize(iconSizeSeg?.selectedSegment == 1 ? 32 : 16)
        notifyToolPreferencesChanged()
    }

    @objc private func onSortChanged() {
        guard let tool = selectedFileMenuTool else { return }
        let mode: ToolSortMode
        switch sortSeg?.selectedSegment ?? 0 {
        case 1: mode = .foldersLast
        case 2: mode = .name
        default: mode = .foldersFirst
        }
        ToolPreferences.shared.setSort(mode, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onRestoreDefaultHotkey() {
        guard let tool = selectedTool else { return }
        let combo = defaultHotKeyCombo(for: tool)
        restoreShortcut(
            combo,
            bindingID: tool.id,
            recorder: globalHotkeyRecorder,
            status: hotkeyStatusLabel
        )
    }

    private func defaultHotKeyCombo(for tool: any KuroTool) -> KeyCombo {
        #if arch(arm64) && KURO_HAS_IMAGE_CORE
        if tool is ImageProcessorTool {
            return KeyComboValidator.defaultImageProcessorCombo
        }
        #endif
        if #available(macOS 14.0, *), tool is ClipboardTool {
            return KeyComboValidator.defaultClipboardCombo
        }
        if #available(macOS 15.0, *), tool is StickyNotesTool {
            return KeyComboValidator.defaultStickyNotesCombo
        }
        if #available(macOS 14.0, *), tool is ScreenshotTool {
            return KeyComboValidator.defaultScreenshotCombo
        }
        return KeyComboValidator.defaultCombo
    }

    /// Restore a binding, refusing when another tool (including another sticky
    /// notes Quick Capture binding) already owns the combo.
    private func restoreShortcut(
        _ combo: KeyCombo,
        bindingID: String,
        recorder: ShortcutRecorderView?,
        status: NSTextField?
    ) {
        var allIDs = Set(ToolRegistry.shared.tools.map(\.id))
        if #available(macOS 15.0, *) {
            for tool in ToolRegistry.shared.tools where tool is StickyNotesTool {
                allIDs.insert(StickyNotesHotKeys.quickCaptureBindingID(for: tool.id))
            }
        }
        let others = allIDs.subtracting([bindingID])
        if HotKeyStore.shared.owningID(of: combo, among: others) != nil {
            status?.stringValue = tr(
                "已被其他工具使用",
                "Used by another tool",
                "Занято другим инструментом"
            )
            status?.textColor = .systemRed
            NSSound.beep()
            return
        }

        HotKeyStore.shared.setBinding(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: bindingID
        )
        recorder?.combo = combo
        onHotkeysChanged?()
        if let issue = HotKeyManager.shared.lastIssues[bindingID] {
            status?.stringValue = hotKeyIssueText(issue)
            status?.textColor = .systemRed
        } else {
            status?.stringValue = tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
            status?.textColor = .secondaryLabelColor
        }
    }

    @objc private func onCopyPathModifierChanged(_ modifiers: UInt32) {
        let preferences = ToolPreferences.shared
        guard modifiers != preferences.terminalModifiers else {
            copyPathRecorder?.carbonModifiers = preferences.copyPathModifiers
            NSSound.beep()
            return
        }
        preferences.setCopyPathModifiers(modifiers)
        notifyToolPreferencesChanged()
    }

    @objc private func onTerminalModifierChanged(_ modifiers: UInt32) {
        let preferences = ToolPreferences.shared
        guard modifiers != preferences.copyPathModifiers else {
            terminalModifierRecorder?.carbonModifiers = preferences.terminalModifiers
            NSSound.beep()
            return
        }
        preferences.setTerminalModifiers(modifiers)
        notifyToolPreferencesChanged()
    }

    @objc private func onToggleToolsEnabled() {
        CatSettings.shared.toolsEnabled = (toolsEnabledSwitch?.isOn == true)
        onToolsEnabledChanged?()
    }

    @objc private func onScreenshotChooseDirectory() {
        guard let id = selectedToolID else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = ToolPreferences.shared.screenshotSaveDirectory(
            for: id,
            fallback: ScreenshotOptions.defaultSaveDirectory
        )
        if panel.runModal() == .OK, let url = panel.url {
            ToolPreferences.shared.setScreenshotSaveDirectory(url, for: id)
            notifyToolPreferencesChanged()
            rebuildUI()
        }
    }

    @objc private func onScreenshotFormatChanged(_ sender: NSSegmentedControl) {
        guard let id = selectedToolID else { return }
        let format: ScreenshotImageFormat = sender.selectedSegment == 1 ? .jpeg : .png
        ToolPreferences.shared.setScreenshotImageFormat(format, for: id)
        notifyToolPreferencesChanged()
    }

    @objc private func onScreenshotIncludeKuroCat() {
        guard let id = selectedToolID else { return }
        ToolPreferences.shared.setScreenshotIncludeKuroCat(
            screenshotIncludeKuroCatSwitch?.isOn ?? false,
            for: id
        )
        notifyToolPreferencesChanged()
    }

#if arch(arm64) && KURO_HAS_IMAGE_CORE
    @objc private func onImageModeChanged(_ sender: NSSegmentedControl) {
        guard let tool = selectedTool as? ImageProcessorTool else { return }
        let mode: ImageProcessorMode = sender.selectedSegment == 0 ? .compress : .convert
        ToolPreferences.shared.setImageDefaultMode(mode, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onImageFormatChanged(_ sender: NSPopUpButton) {
        guard let tool = selectedTool as? ImageProcessorTool,
              let raw = sender.selectedItem?.representedObject as? String,
              let format = ImageOutputFormat(rawValue: raw) else { return }
        ToolPreferences.shared.setImageDefaultFormat(format, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onImageQualityChanged(_ sender: NSSlider) {
        guard let tool = selectedTool as? ImageProcessorTool else { return }
        let quality = min(100, max(1, Int(sender.doubleValue.rounded())))
        sender.doubleValue = Double(quality)
        imageQualityLabel?.stringValue = "\(quality)"
        ToolPreferences.shared.setImageDefaultQuality(quality, for: tool.id)
        notifyToolPreferencesChanged()
    }

    @objc private func onImageSuffixChanged(_ sender: NSTextField) {
        guard let tool = selectedTool as? ImageProcessorTool else { return }
        let sanitized = ImageProcessorOptions.sanitizeSuffix(sender.stringValue)
        if sender.stringValue != sanitized {
            sender.stringValue = sanitized
        }
        ToolPreferences.shared.setImageOutputSuffix(sanitized, for: tool.id)
        notifyToolPreferencesChanged()
    }
#endif

    @objc private func onScreenshotPermission() {
        if #available(macOS 14.0, *) {
            _ = ScreenCaptureEngine.requestPermission()
            ScreenCaptureEngine.openPermissionSettings()
        }
    }

    @objc private func onTerminalSelected(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard index != 2 else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = false
            panel.allowedContentTypes = [.application]
            if panel.runModal() == .OK, let url = panel.url {
                UserDefaults.standard.set(url.path, forKey: "KuroCat.CustomTerminalPath")
                UserDefaults.standard.set(TerminalApp.custom.rawValue, forKey: "KuroCat.TerminalApp")
            } else {
                let previous = UserDefaults.standard.object(forKey: "KuroCat.TerminalApp") as? Int ?? 0
                sender.selectItem(at: max(0, min(2, previous)))
            }
            return
        }
        UserDefaults.standard.set(index, forKey: "KuroCat.TerminalApp")
    }

    @objc private func onClearShortcut(_ sender: NSButton) {
        guard shortcutRecorders.indices.contains(sender.tag) else { return }
        let entry = shortcutRecorders[sender.tag]
        HotKeyStore.shared.setBinding(nil, for: entry.id)
        entry.view.combo = nil
        entry.status.stringValue = ""
        onHotkeysChanged?()
    }

    private func applyShortcut(
        _ combo: KeyCombo?,
        toolID: String,
        recorder: ShortcutRecorderView,
        status: NSTextField
    ) {
        let old = HotKeyStore.shared.binding(for: toolID)
        guard let combo else {
            HotKeyStore.shared.setBinding(nil, for: toolID)
            status.stringValue = tr("未设置快捷键", "No shortcut set", "Сочетание не задано")
            status.textColor = .secondaryLabelColor
            onHotkeysChanged?()
            return
        }

        var allIDs = Set(ToolRegistry.shared.tools.map(\.id))
        if #available(macOS 15.0, *) {
            for tool in ToolRegistry.shared.tools where tool is StickyNotesTool {
                allIDs.insert(StickyNotesHotKeys.quickCaptureBindingID(for: tool.id))
            }
        }
        if let owner = HotKeyStore.shared.owningID(of: combo, among: allIDs), owner != toolID {
            status.stringValue = tr("已被其他工具使用", "Used by another tool", "Занято другим инструментом")
            status.textColor = .systemRed
            recorder.combo = old?.combo
            NSSound.beep()
            return
        }

        HotKeyStore.shared.setBinding(
            HotKeyBinding(
                keyCode: combo.keyCode,
                modifiers: combo.carbonModifiers,
                savedAt: Date().timeIntervalSince1970
            ),
            for: toolID
        )
        onHotkeysChanged?()

        if let issue = HotKeyManager.shared.lastIssues[toolID] {
            HotKeyStore.shared.setBinding(old, for: toolID)
            onHotkeysChanged?()
            recorder.combo = old?.combo
            status.stringValue = hotKeyIssueText(issue)
            status.textColor = .systemRed
            NSSound.beep()
        } else {
            recorder.combo = combo
            status.stringValue = tr("快捷键已生效", "Shortcut is active", "Сочетание активно")
            status.textColor = .secondaryLabelColor
        }
    }

    private func hotKeyIssueText(_ issue: HotKeyRegistrationIssue) -> String {
        switch issue {
        case .occupied:
            return tr("被其他应用占用", "In use by another app", "Занято другим приложением")
        case .invalid(.needsTwoModifiers):
            return tr("需要两个修饰键", "Need two modifiers", "Нужны два модификатора")
        case .invalid(.needsNonShiftModifier):
            return tr("不能只有 ⇧", "Shift alone is not enough", "Только ⇧ недостаточно")
        case .invalid(.reserved):
            return tr("系统保留组合", "Reserved by macOS", "Зарезервировано macOS")
        }
    }
}

// MARK: - Batch Delete Imported Skins Window (Lightweight Vector Checklist, Releases Views on Close)

private final class SkinSwatchDotView: NSView {
    private let coatColor: NSColor
    private let eyeColor: NSColor?
    override var isFlipped: Bool { true }

    init(frame: NSRect, coatColor: NSColor, eyeColor: NSColor?) {
        self.coatColor = coatColor
        self.eyeColor = eyeColor
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        coatColor.setFill()
        circle.fill()
        KuroUITheme.border.setStroke()
        circle.lineWidth = 1
        circle.stroke()
        if let eyeColor {
            let dot = NSBezierPath(ovalIn: NSRect(x: bounds.midX - 3, y: bounds.midY - 3, width: 6, height: 6))
            eyeColor.setFill()
            dot.fill()
        }
    }
}

private final class SkinBatchRowView: NSView {
    var onToggle: (() -> Void)?
    var isSelectedRow: Bool = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        onToggle?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        (isSelectedRow ? KuroUITheme.accentSoft : KuroUITheme.cardBg).setFill()
        path.fill()
        (isSelectedRow ? KuroUITheme.accent.withAlphaComponent(0.55) : KuroUITheme.border).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// Focused checklist window for batch-deleting `.kurocat` skins without holding thumbnail bitmaps in memory.
final class SkinBatchDeleteWindowController: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate {
    var onBatchDelete: (([String]) -> Bool)?

    private var selectedIds: Set<String> = []
    private var query: String = ""
    private var searchField: NSSearchField?
    private var listDoc: FlippedView?
    private var countLabel: NSTextField?
    private var deleteBtn: KuroThemedButton?

    init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = KuroUITheme.windowBg
        super.init(window: win)
        win.delegate = self
        win.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func tr(_ zh: String, _ en: String, _ ru: String) -> String {
        L(zh, en, ru)
    }

    func windowWillClose(_ notification: Notification) {
        selectedIds.removeAll()
        query = ""
        searchField = nil
        listDoc = nil
        countLabel = nil
        deleteBtn = nil
        window?.contentView = nil
    }

    func syncWindowLevel() {
        guard let window else { return }
        window.level = CatSettings.shared.fullScreenOverlay
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
            : .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func present() {
        syncWindowLevel()
        selectedIds.removeAll()
        query = ""
        rebuildUI()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func refresh() {
        guard window?.isVisible == true else { return }
        let validIds = Set(SkinLibrary.shared.skins.map { $0.id })
        selectedIds = selectedIds.intersection(validIds)
        rebuildListRows()
    }

    private func filteredSkins() -> [SkinSpec] {
        let all = SkinLibrary.shared.skins
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q)
                || $0.author.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        query = searchField?.stringValue ?? ""
        rebuildListRows()
    }

    private func makeBtn(_ title: String, variant: KuroThemedButton.Variant, action: Selector, frame: NSRect) -> KuroThemedButton {
        let btn = KuroThemedButton(title: title, target: self, action: action)
        btn.isBordered = false
        btn.variant = variant
        btn.fontSize = 11.5
        btn.frame = frame
        return btn
    }

    private func rebuildUI() {
        guard let win = window else { return }
        win.title = tr("批量删除皮肤", "Batch Delete Skins", "Удаление скинов")
        win.backgroundColor = KuroUITheme.windowBg

        let winW: CGFloat = 460
        let winH: CGFloat = 520
        let padX: CGFloat = 18
        let innerW = winW - padX * 2
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))

        let titleLbl = NSTextField(labelWithString: tr("批量管理与清理皮肤", "Batch Delete Imported Skins", "Управление импортированными скинами"))
        titleLbl.font = .systemFont(ofSize: 17, weight: .bold)
        titleLbl.textColor = KuroUITheme.ink
        titleLbl.frame = NSRect(x: padX, y: 12, width: innerW, height: 22)
        root.addSubview(titleLbl)

        let subLbl = NSTextField(labelWithString: tr("勾选不需要的 .kurocat 文件一次删除；内置 4 款猫咪不受影响", "Check unwanted .kurocat files to remove at once; built-in coats stay safe", "Отметьте ненужные файлы .kurocat, чтобы удалить их разом; встроенные окрасы не пострадают"))
        subLbl.font = .systemFont(ofSize: 11.5)
        subLbl.textColor = KuroUITheme.secondaryInk
        subLbl.frame = NSRect(x: padX, y: 36, width: innerW, height: 16)
        root.addSubview(subLbl)

        let sf = NSSearchField(frame: NSRect(x: padX, y: 60, width: innerW, height: 26))
        sf.placeholderString = tr("搜索皮肤名称或作者…", "Search name or author…", "Поиск по названию или автору…")
        sf.stringValue = query
        sf.delegate = self
        root.addSubview(sf)
        searchField = sf

        let barY: CGFloat = 94
        root.addSubview(makeBtn(tr("全选", "All", "Все"), variant: .secondary, action: #selector(onSelectAll), frame: NSRect(x: padX, y: barY, width: 54, height: 24)))
        root.addSubview(makeBtn(tr("清空", "None", "Ничего"), variant: .secondary, action: #selector(onSelectNone), frame: NSRect(x: padX + 60, y: barY, width: 54, height: 24)))
        root.addSubview(makeBtn(tr("反选", "Invert", "Инвертировать"), variant: .secondary, action: #selector(onInvertSelection), frame: NSRect(x: padX + 120, y: barY, width: 54, height: 24)))
        root.addSubview(makeBtn(tr("仅选未穿戴", "Unused Only", "Только неиспользуемые"), variant: .secondary, action: #selector(onSelectUnused), frame: NSRect(x: padX + 180, y: barY, width: 88, height: 24)))

        let cntLbl = NSTextField(labelWithString: "")
        cntLbl.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        cntLbl.textColor = KuroUITheme.secondaryInk
        cntLbl.alignment = .right
        cntLbl.frame = NSRect(x: winW - padX - 130, y: barY + 4, width: 130, height: 17)
        root.addSubview(cntLbl)
        countLabel = cntLbl

        let listY: CGFloat = 126
        let listH: CGFloat = winH - listY - 58
        let scroll = NSScrollView(frame: NSRect(x: padX, y: listY, width: innerW, height: listH))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: innerW, height: listH))
        scroll.documentView = doc
        listDoc = doc
        root.addSubview(scroll)

        let footDiv = NSView(frame: NSRect(x: padX, y: winH - 50, width: innerW, height: 1))
        footDiv.wantsLayer = true
        footDiv.layer?.backgroundColor = KuroUITheme.divider.cgColor
        root.addSubview(footDiv)

        root.addSubview(makeBtn(tr("关闭", "Close", "Закрыть"), variant: .secondary, action: #selector(onClose), frame: NSRect(x: padX, y: winH - 40, width: 84, height: 28)))
        let delBtn = makeBtn(tr("删除所选", "Delete Selected", "Удалить выбранные"), variant: .dangerSolid, action: #selector(onConfirmDelete), frame: NSRect(x: winW - padX - 148, y: winH - 40, width: 148, height: 28))
        root.addSubview(delBtn)
        deleteBtn = delBtn

        win.contentView = root
        rebuildListRows()
    }

    private func rebuildListRows() {
        guard let doc = listDoc else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }

        let skins = filteredSkins()
        let total = SkinLibrary.shared.skins.count
        let innerW = doc.frame.width
        let activeId = CatSettings.shared.customSkin

        if skins.isEmpty {
            let emptyMsg = total == 0
                ? tr("暂无已导入的自定义皮肤", "No imported custom skins yet", "Пока нет импортированных скинов")
                : tr("没有匹配当前搜索词的皮肤", "No skins match your search", "Ничего не найдено")
            let lbl = NSTextField(labelWithString: emptyMsg)
            lbl.alignment = .center
            lbl.font = .systemFont(ofSize: 13)
            lbl.textColor = KuroUITheme.secondaryInk
            lbl.frame = NSRect(x: 12, y: 90, width: innerW - 24, height: 22)
            doc.addSubview(lbl)
            doc.frame = NSRect(x: 0, y: 0, width: innerW, height: 220)
        } else {
            let rowH: CGFloat = 46
            let gap: CGFloat = 6
            for (idx, sk) in skins.enumerated() {
                let ry = CGFloat(idx) * (rowH + gap)
                let isSel = selectedIds.contains(sk.id)
                let row = SkinBatchRowView(frame: NSRect(x: 0, y: ry, width: innerW, height: rowH))
                row.isSelectedRow = isSel
                let skinId = sk.id
                row.onToggle = { [weak self] in
                    guard let self else { return }
                    if self.selectedIds.contains(skinId) {
                        self.selectedIds.remove(skinId)
                    } else {
                        self.selectedIds.insert(skinId)
                    }
                    self.rebuildListRows()
                }

                let check = NSButton(checkboxWithTitle: "", target: self, action: #selector(onRowCheck(_:)))
                check.state = isSel ? .on : .off
                check.identifier = NSUserInterfaceItemIdentifier(skinId)
                check.frame = NSRect(x: 10, y: 13, width: 20, height: 20)
                row.addSubview(check)

                let coatCol: NSColor
                if sk.renderStyle == .beagle {
                    coatCol = NSColor(srgbRed: 0.78, green: 0.56, blue: 0.37, alpha: 1)
                } else if sk.renderStyle == .douni {
                    coatCol = NSColor(srgbRed: 0.96, green: 0.95, blue: 0.93, alpha: 1)
                } else {
                    coatCol = sk.palette.body.srgbNS
                }
                let swatch = SkinSwatchDotView(frame: NSRect(x: 34, y: 14, width: 18, height: 18), coatColor: coatCol, eyeColor: sk.palette.iris?.srgbNS)
                row.addSubview(swatch)

                let isWearing = (sk.id == activeId)
                let nameText = SkinLibrary.shared.displayName(for: sk)
                let nameLbl = NSTextField(labelWithString: nameText)
                nameLbl.font = .systemFont(ofSize: 13, weight: .semibold)
                nameLbl.textColor = KuroUITheme.ink
                nameLbl.lineBreakMode = .byTruncatingTail
                nameLbl.frame = NSRect(x: 60, y: 6, width: innerW - (isWearing ? 128 : 74), height: 18)
                row.addSubview(nameLbl)

                if isWearing {
                    let pill = KuroBadgePillView(
                        frame: NSRect(x: innerW - 64, y: 7, width: 52, height: 17),
                        text: tr("正在穿", "Active", "Надет"),
                        bg: KuroUITheme.accent,
                        fg: KuroUITheme.accentForeground
                    )
                    row.addSubview(pill)
                }

                let styleTag: String = {
                    switch sk.renderStyle {
                    case .douni, .beagle: return tr("彩蛋款", "Easter Egg", "Пасхалка")
                    case .dazed: return tr("呆猫款", "Dazed", "Растерянный")
                    case .standard: return tr("标准款", "Custom", "Обычный")
                    }
                }()
                let authorPart = sk.author.isEmpty ? tr("无署名", "Anonymous", "Без автора") : sk.author
                let sub = NSTextField(labelWithString: "\(authorPart) · \(styleTag)")
                sub.font = .systemFont(ofSize: 11)
                sub.textColor = KuroUITheme.secondaryInk
                sub.lineBreakMode = .byTruncatingTail
                sub.frame = NSRect(x: 60, y: 25, width: innerW - 74, height: 15)
                row.addSubview(sub)

                doc.addSubview(row)
            }
            let totalH = CGFloat(skins.count) * (rowH + gap)
            doc.frame = NSRect(x: 0, y: 0, width: innerW, height: max(220, totalH))
        }

        let selCount = selectedIds.count
        countLabel?.stringValue = tr("已选 \(selCount) / \(total)", "\(selCount) / \(total) selected", "Выбрано: \(selCount) / \(total)")
        deleteBtn?.title = selCount > 0
            ? tr("删除所选 (\(selCount))", "Delete (\(selCount))", "Удалить (\(selCount))")
            : tr("删除所选", "Delete Selected", "Удалить выбранные")
        deleteBtn?.isEnabled = (selCount > 0)
    }

    @objc private func onRowCheck(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if sender.state == .on {
            selectedIds.insert(id)
        } else {
            selectedIds.remove(id)
        }
        rebuildListRows()
    }

    @objc private func onSelectAll() {
        for sk in filteredSkins() { selectedIds.insert(sk.id) }
        rebuildListRows()
    }

    @objc private func onSelectNone() {
        let visible = Set(filteredSkins().map { $0.id })
        selectedIds.subtract(visible)
        rebuildListRows()
    }

    @objc private func onInvertSelection() {
        for sk in filteredSkins() {
            if selectedIds.contains(sk.id) { selectedIds.remove(sk.id) } else { selectedIds.insert(sk.id) }
        }
        rebuildListRows()
    }

    @objc private func onSelectUnused() {
        let activeId = CatSettings.shared.customSkin
        for sk in filteredSkins() where sk.id != activeId {
            selectedIds.insert(sk.id)
        }
        selectedIds.remove(activeId)
        rebuildListRows()
    }

    @objc private func onClose() {
        window?.close()
    }

    @objc private func onConfirmDelete() {
        let ordered = SkinLibrary.shared.skins.map(\.id).filter { selectedIds.contains($0) }
        guard !ordered.isEmpty else { return }
        _ = onBatchDelete?(ordered)
    }
}

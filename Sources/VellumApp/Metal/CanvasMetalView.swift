#if canImport(SwiftUI) && canImport(UIKit) && canImport(Metal) && canImport(QuartzCore)
import Metal
import VellumCore
import QuartzCore
import SwiftUI
import UIKit

/// UIKit Metal canvas view handling 240Hz coalesced touches, Apple Pencil force/tilt/azimuth,
/// palm rejection, 2-finger pan/zoom/rotate, multi-touch undo/redo/clear/menu gestures,
/// long-press Eyedropper loupe, hold-to-QuickShape, and ColorDrop coordinate projection.
final class CanvasTouchView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    weak var store: StudioStore?
    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = CACurrentMediaTime()

    // Touch & gesture tracking
    private var activeTouches: [UITouch] = []
    private var drawingTouch: UITouch?
    private var interpolator: StrokeInterpolator?
    private var isDrawingStroke = false
    private var quickShapeFired = false
    private var quickShapeTimer: Timer?
    private var eyedropperTimer: Timer?
    private var isEyedropperActive = false
    private var strokeLastPoint: CGPoint = .zero
    private var initialTouchPoint: CGPoint = .zero

    // Selection, liquify, predicted touches & transform drag tracking
    private var selectionPoints: [CGPoint] = []
    private var prevLiquifyCanvasPt: CGPoint?
    private var predictedStamps: [BrushStamp] = []
    private var opacityScrubStartVal: Float = 1.0
    private var transformStartPoint: CGPoint = .zero
    private var transformStartState: LayerTransformState = .identity

    // Two-finger pan/zoom/rotate
    private var prevTwoFingerCenter: CGPoint?
    private var prevTwoFingerDist: CGFloat?
    private var prevTwoFingerAngle: CGFloat?
    private var gestureStartTime: CFTimeInterval = 0
    private var maxTouchCountInGesture = 0
    private var gestureMoved = false
    private var scrubReversals = 0
    private var lastScrubDir: CGFloat = 0
    private var lastScrubX: CGFloat = 0
    private var lastScrubY: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isMultipleTouchEnabled = true
        isOpaque = true
        backgroundColor = UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1.0)
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.presentsWithTransaction = false
    }

    func attach(store: StudioStore) {
        self.store = store
        metalLayer.device = store.engine.device
        updateDrawableSize()
        startDisplayLink()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateDrawableSize()
        if let store, !store.hasInitializedViewport, bounds.width > 10, bounds.height > 10 {
            store.viewportSize = bounds.size
            store.resetViewportToFit(viewSize: bounds.size)
        } else {
            store?.viewportSize = bounds.size
        }
    }

    private func updateDrawableSize() {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        metalLayer.contentsScale = scale
        let size = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(renderTick))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    deinit {
        displayLink?.invalidate()
        quickShapeTimer?.invalidate()
        eyedropperTimer?.invalidate()
    }

    @objc private func renderTick() {
        guard let store,
              store.engine.isReady,
              bounds.width > 1, bounds.height > 1,
              let drawable = metalLayer.nextDrawable() else { return }

        let isDark = traitCollection.userInterfaceStyle == .dark
        let backdrop = StudioTheme.canvasBackdropSIMD(isDark: isDark)
        let now = Float(CACurrentMediaTime() - startTime)
        store.engine.renderFrame(
            to: drawable,
            viewportSize: bounds.size,
            transform: store.viewportTransform,
            guides: store.guide,
            time: now,
            backdropColor: backdrop,
            predictedStamps: predictedStamps
        )
    }

    // MARK: - Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let store else { return }
        for t in touches where !activeTouches.contains(t) {
            activeTouches.append(t)
        }
        if activeTouches.count == touches.count {
            gestureStartTime = CACurrentMediaTime()
            maxTouchCountInGesture = activeTouches.count
            gestureMoved = false
            scrubReversals = 0
            lastScrubDir = 0
        } else {
            maxTouchCountInGesture = max(maxTouchCountInGesture, activeTouches.count)
        }

        // Dismiss open popovers when interacting with canvas
        if store.activePopover != .none && store.activePopover != .adjustments {
            store.activePopover = .none
            return
        }

        if activeTouches.count >= 2 {
            cancelTimers()
            if isDrawingStroke {
                finishCurrentStroke(cancelled: true)
            }
            if activeTouches.count == 2 {
                captureTwoFingerBaseline()
            } else if activeTouches.count == 3 {
                let p = activeTouches[0].location(in: self)
                lastScrubX = p.x
                lastScrubY = p.y
            }
            return
        }

        guard let touch = touches.first else { return }
        let isStylus = touch.type == .pencil
        // Palm rejection when Apple Pencil Only is enabled
        if store.preferences.applePencilOnly && !isStylus && store.activeTool != .eyedropper {
            return
        }

        let viewPt = touch.location(in: self)
        initialTouchPoint = viewPt
        strokeLastPoint = viewPt
        drawingTouch = touch

        // Full-Canvas Opacity Scrub gesture mode (Procreate 2-finger tap on layer!)
        if let scrubId = store.opacityScrubLayerId, let layer = store.layers.first(where: { $0.id == scrubId }) {
            opacityScrubStartVal = layer.opacity
            return
        }

        if store.activeTool == .eyedropper {
            beginEyedropper(at: viewPt)
            return
        }

        if store.activeTool == .liquify {
            prevLiquifyCanvasPt = toCanvasPoint(viewPt)
            return
        }

        if store.activeTool == .selection {
            let canvasPt = toCanvasPoint(viewPt)
            if store.selectionMode == .automatic {
                store.selectMagicWand(at: canvasPt)
                drawingTouch = nil
                return
            }
            selectionPoints = [canvasPt]
            return
        }

        if store.activeTool == .transform {
            transformStartPoint = viewPt
            transformStartState = store.transformState
            return
        }

        // Paint / Smudge / Erase
        guard let layer = store.activeLayer, !layer.isLocked else {
            store.showToast(isZH: "图层已锁定", en: "Layer Locked")
            return
        }

        // Start long-press eyedropper timer (only for finger when not moving)
        if !isStylus {
            scheduleEyedropperTimer(at: viewPt)
        }

        // Per-layer Drawing Assist: enable assisted axis/symmetry snapping only when guide enabled OR layer is assisted
        let editingMask = (store.editingMaskLayerId == layer.id && layer.hasMask)
        var effectiveGuide = store.guide
        if layer.isDrawingAssisted && store.guide.type != .none {
            effectiveGuide.isEnabled = true
            effectiveGuide.assistedDrawing = true
        } else if !store.guide.isEnabled {
            effectiveGuide.assistedDrawing = false
        }

        let preset = store.activeBrushPreset
        let interp = StrokeInterpolator(
            preset: preset,
            normalizedSize: store.activeBrushSize,
            normalizedOpacity: store.activeBrushOpacity,
            color: store.currentColor,
            secondaryColor: store.previousColor,
            canvasWidth: Float(store.spec.width),
            canvasHeight: Float(store.spec.height),
            guide: effectiveGuide
        )
        self.interpolator = interp
        self.isDrawingStroke = true
        self.quickShapeFired = false
        self.predictedStamps = []

        store.engine.beginStroke(layerId: layer.id, tool: store.activeTool, editingMask: editingMask)
        let sp = makeStrokePoint(from: touch)
        let stamps = interp.begin(at: sp)
        store.engine.renderStamps(stamps, tool: store.activeTool, layerId: layer.id, alphaLock: layer.isAlphaLocked, editingMask: editingMask)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let store else { return }

        if activeTouches.count == 2 {
            gestureMoved = true
            handleTwoFingerTransform()
            return
        }

        if activeTouches.count == 3 {
            gestureMoved = true
            handleThreeFingerScrubOrSwipe()
            return
        }

        guard let touch = drawingTouch, touches.contains(touch) else { return }
        let viewPt = touch.location(in: self)
        let movedDist = hypot(viewPt.x - initialTouchPoint.x, viewPt.y - initialTouchPoint.y)
        if movedDist > 10 {
            gestureMoved = true
            eyedropperTimer?.invalidate()
            eyedropperTimer = nil
        }

        // Handle full-canvas Opacity Scrub horizontal slide
        if let scrubId = store.opacityScrubLayerId {
            let delta = Float((viewPt.x - initialTouchPoint.x) / max(180, bounds.width * 0.65))
            let newOp = max(0.0, min(1.0, opacityScrubStartVal + delta))
            store.updateLayer(scrubId) { $0.opacity = newOp }
            return
        }

        if isEyedropperActive {
            updateEyedropper(at: viewPt)
            return
        }

        if store.activeTool == .liquify, let layer = store.activeLayer {
            let curPt = toCanvasPoint(viewPt)
            let prevPt = prevLiquifyCanvasPt ?? curPt
            store.engine.applyLiquifyStep(from: prevPt, to: curPt, settings: store.liquifySettings, layerId: layer.id)
            prevLiquifyCanvasPt = curPt
            return
        }

        if store.activeTool == .selection {
            let canvasPt = toCanvasPoint(viewPt)
            selectionPoints.append(canvasPt)
            if store.selectionMode != .freehand && store.selectionMode != .automatic {
                store.engine.setSelectionPath([selectionPoints.first!, canvasPt], mode: store.selectionMode, combineMode: store.selectionCombineMode)
            }
            return
        }

        if store.activeTool == .transform {
            handleTransformDrag(to: viewPt)
            return
        }

        guard isDrawingStroke, let layer = store.activeLayer, let interp = interpolator else { return }

        // If user moved significantly after QuickShape already snapped, ignore jitter
        let stepDist = hypot(viewPt.x - strokeLastPoint.x, viewPt.y - strokeLastPoint.y)
        if quickShapeFired {
            return
        }

        if stepDist < 3.0 {
            // Stationary hold while drawing triggers QuickShape
            if store.preferences.quickShapeEnabled && store.activeTool == .paint && quickShapeTimer == nil && interp.rawPoints.count >= 6 {
                scheduleQuickShapeTimer()
            }
        } else {
            quickShapeTimer?.invalidate()
            quickShapeTimer = nil
        }
        strokeLastPoint = viewPt

        let editingMask = (store.editingMaskLayerId == layer.id && layer.hasMask)
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        var allStamps: [BrushStamp] = []
        for ct in coalesced {
            allStamps.append(contentsOf: interp.append(makeStrokePoint(from: ct)))
        }
        if !allStamps.isEmpty {
            store.engine.renderStamps(allStamps, tool: store.activeTool, layerId: layer.id, alphaLock: layer.isAlphaLocked, editingMask: editingMask)
        }
        // Transient Apple Pencil predictedTouches overlay for zero-lag ink!
        if !editingMask && store.activeTool == .paint, let predicted = event?.predictedTouches(for: touch), !predicted.isEmpty {
            let predPts = predicted.map { makeStrokePoint(from: $0) }
            predictedStamps = interp.predictStamps(for: predPts)
        } else {
            predictedStamps = []
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchEnd(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchEnd(touches, cancelled: true)
    }

    private func handleTouchEnd(_ touches: Set<UITouch>, cancelled: Bool) {
        guard let store else { return }
        cancelTimers()

        for t in touches {
            activeTouches.removeAll { $0 === t }
        }

        // Handle full-canvas Opacity Scrub finish
        if store.opacityScrubLayerId != nil {
            drawingTouch = nil
            return
        }

        if isEyedropperActive {
            finishEyedropper()
            drawingTouch = nil
            return
        }

        if store.activeTool == .liquify {
            prevLiquifyCanvasPt = nil
            drawingTouch = nil
            return
        }

        if store.activeTool == .selection && !selectionPoints.isEmpty {
            store.engine.setSelectionPath(selectionPoints, mode: store.selectionMode, combineMode: store.selectionCombineMode)
            selectionPoints.removeAll()
            store.selectionUpdated()
            drawingTouch = nil
            return
        }

        if store.activeTool == .transform {
            drawingTouch = nil
            return
        }

        if let dt = drawingTouch, touches.contains(dt), isDrawingStroke {
            finishCurrentStroke(cancelled: cancelled)
            drawingTouch = nil
        }

        if activeTouches.isEmpty {
            let elapsed = CACurrentMediaTime() - gestureStartTime
            if !cancelled && !gestureMoved && elapsed < 0.30 {
                if maxTouchCountInGesture == 2 {
                    store.undo()
                } else if maxTouchCountInGesture == 3 {
                    store.redo()
                } else if maxTouchCountInGesture >= 4 {
                    store.activePopover = (store.activePopover == .quickMenu) ? .none : .quickMenu
                    Haptics.medium(store.preferences.hapticsEnabled)
                }
            }
            prevTwoFingerCenter = nil
            prevTwoFingerDist = nil
            prevTwoFingerAngle = nil
            maxTouchCountInGesture = 0
        }
    }

    private func finishCurrentStroke(cancelled: Bool) {
        predictedStamps = []
        guard let store, let layer = store.activeLayer else {
            isDrawingStroke = false
            interpolator = nil
            return
        }
        let editingMask = (store.editingMaskLayerId == layer.id && layer.hasMask)
        if !cancelled && !quickShapeFired, let interp = interpolator {
            let tail = interp.finish()
            if !tail.isEmpty {
                store.engine.renderStamps(tail, tool: store.activeTool, layerId: layer.id, alphaLock: layer.isAlphaLocked, editingMask: editingMask)
            }
        }
        if let record = store.engine.endStroke(layerId: layer.id) {
            if !cancelled {
                store.commitStrokeUndo(record, layerId: layer.id)
            } else if case let .layerPixels(_, before, _, _) = record {
                store.engine.restoreCompressed(before, toLayerId: layer.id)
            } else if case let .layerMaskPixels(_, before, _, _) = record {
                store.engine.restoreMaskCompressed(before, toLayerId: layer.id)
            }
        }
        isDrawingStroke = false
        quickShapeFired = false
        interpolator = nil
    }

    private func recordBefore(_ record: UndoRecord) -> Data {
        if case let .layerPixels(_, before, _, _) = record { return before }
        return Data()
    }

    // MARK: - Two/Three Finger Gestures

    private func captureTwoFingerBaseline() {
        guard activeTouches.count >= 2 else { return }
        let p0 = activeTouches[0].location(in: self)
        let p1 = activeTouches[1].location(in: self)
        prevTwoFingerCenter = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
        prevTwoFingerDist = max(1, hypot(p1.x - p0.x, p1.y - p0.y))
        prevTwoFingerAngle = atan2(p1.y - p0.y, p1.x - p0.x)
    }

    private func handleTwoFingerTransform() {
        guard let store, activeTouches.count >= 2 else { return }
        let p0 = activeTouches[0].location(in: self)
        let p1 = activeTouches[1].location(in: self)
        let center = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
        let dist = max(1, hypot(p1.x - p0.x, p1.y - p0.y))
        let angle = atan2(p1.y - p0.y, p1.x - p0.x)

        guard let prevCenter = prevTwoFingerCenter,
              let prevDist = prevTwoFingerDist,
              let prevAngle = prevTwoFingerAngle else {
            captureTwoFingerBaseline()
            return
        }

        let scaleDelta = dist / prevDist
        let angleDelta = angle - prevAngle
        let dx = center.x - prevCenter.x
        let dy = center.y - prevCenter.y

        // In Transform mode, 2-finger pinch & rotate transforms the active layer directly!
        if store.activeTool == .transform {
            var ltf = store.transformState
            ltf.scaleX = max(0.1, min(4.0, ltf.scaleX * Float(scaleDelta)))
            ltf.scaleY = max(0.1, min(4.0, ltf.scaleY * Float(scaleDelta)))
            ltf.rotationRad += Float(angleDelta)
            let zoom = max(0.05, store.viewportTransform.zoomScale)
            let rot = -store.viewportTransform.rotationRad
            ltf.translateX += Float((dx * cos(rot) - dy * sin(rot)) / zoom)
            ltf.translateY += Float((dx * sin(rot) + dy * cos(rot)) / zoom)
            store.updateTransform(ltf)
            prevTwoFingerCenter = center
            prevTwoFingerDist = dist
            prevTwoFingerAngle = angle
            return
        }

        // Quick pinch-in snap to fit screen
        if scaleDelta < 0.78 {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                store.resetViewportToFit(viewSize: bounds.size)
            }
            Haptics.light(store.preferences.hapticsEnabled)
            prevTwoFingerCenter = center
            prevTwoFingerDist = dist
            prevTwoFingerAngle = angle
            return
        }

        var tf = store.viewportTransform
        tf.zoomScale = max(0.15, min(28.0, tf.zoomScale * scaleDelta))
        tf.rotationRad += angleDelta
        tf.panOffset.width += dx
        tf.panOffset.height += dy

        // Gentle snap when very close to 0° rotation
        let mod = tf.rotationRad.truncatingRemainder(dividingBy: 2.0 * .pi)
        if abs(mod) < 0.03 {
            tf.rotationRad -= mod
        }

        store.viewportTransform = tf
        prevTwoFingerCenter = center
        prevTwoFingerDist = dist
        prevTwoFingerAngle = angle
    }

    private func handleThreeFingerScrubOrSwipe() {
        guard let store, let first = activeTouches.first else { return }
        let p = first.location(in: self)
        let dx = p.x - lastScrubX
        let dy = p.y - lastScrubY

        // Three-finger swipe down -> Quick Copy/Paste menu
        if dy > 70 && abs(dx) < 55 && store.activePopover != .quickCopyPaste {
            store.activePopover = .quickCopyPaste
            Haptics.medium(store.preferences.hapticsEnabled)
            lastScrubY = p.y
            return
        }

        // Three-finger horizontal scrub -> Clear Layer
        if abs(dx) > 22 {
            let dir: CGFloat = dx > 0 ? 1 : -1
            if lastScrubDir != 0 && dir != lastScrubDir {
                scrubReversals += 1
                if scrubReversals >= 3 {
                    scrubReversals = 0
                    store.clearActiveLayer()
                }
            }
            lastScrubDir = dir
            lastScrubX = p.x
        }
    }

    private func handleTransformDrag(to viewPt: CGPoint) {
        guard let store else { return }
        let dxView = viewPt.x - transformStartPoint.x
        let dyView = viewPt.y - transformStartPoint.y
        let scale = max(0.05, store.viewportTransform.zoomScale)
        let rot = -store.viewportTransform.rotationRad
        let dxC = (dxView * cos(rot) - dyView * sin(rot)) / scale
        let dyC = (dxView * sin(rot) + dyView * cos(rot)) / scale
        var tf = transformStartState
        tf.translateX += Float(dxC)
        tf.translateY += Float(dyC)
        store.updateTransform(tf)
    }

    // MARK: - Eyedropper & QuickShape Timers

    private func scheduleEyedropperTimer(at viewPt: CGPoint) {
        eyedropperTimer?.invalidate()
        let delay = TimeInterval(store?.preferences.eyedropperHoldDelay ?? 0.35)
        eyedropperTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, let store = self.store, !self.gestureMoved else { return }
                // Abort the tiny initial dot and switch seamlessly to eyedropper loupe
                if self.isDrawingStroke {
                    self.finishCurrentStroke(cancelled: true)
                }
                self.beginEyedropper(at: viewPt)
                Haptics.light(store.preferences.hapticsEnabled)
            }
        }
    }

    private func beginEyedropper(at viewPt: CGPoint) {
        isEyedropperActive = true
        updateEyedropper(at: viewPt)
    }

    private func updateEyedropper(at viewPt: CGPoint) {
        guard let store else { return }
        let canvasPt = toCanvasPoint(viewPt)
        let color = store.engine.sampleColor(at: canvasPt)
        store.eyedropperPoint = viewPt
        store.eyedropperSampledColor = color
        store.isShowingEyedropper = true
    }

    private func finishEyedropper() {
        guard let store else { return }
        if let sampled = store.eyedropperSampledColor {
            store.selectColor(sampled, pushRecent: true)
        }
        store.isShowingEyedropper = false
        isEyedropperActive = false
        // Full-Canvas Opacity Scrub gesture mode (Procreate 2-finger tap on layer!)
        if let scrubId = store.opacityScrubLayerId, let layer = store.layers.first(where: { $0.id == scrubId }) {
            opacityScrubStartVal = layer.opacity
            return
        }

        if store.activeTool == .eyedropper {
            store.activeTool = .paint
        }
    }

    private func scheduleQuickShapeTimer() {
        quickShapeTimer?.invalidate()
        quickShapeTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.tryQuickShapeSnap()
            }
        }
    }

    private func tryQuickShapeSnap() {
        guard let store, let interp = interpolator, let layer = store.activeLayer else { return }
        guard let shape = QuickShapeRecognizer.recognize(from: interp.rawPoints) else { return }
        quickShapeFired = true
        let pts = shape.generatePoints(avgForce: 0.75, avgAltitude: .pi / 2.0)
        let stamps = interp.generateStamps(for: pts, applySymmetry: true)
        store.engine.replaceActiveStrokeWithQuickShape(stamps: stamps, layerId: layer.id, alphaLock: layer.isAlphaLocked)
        Haptics.medium(store.preferences.hapticsEnabled)
        store.showToast(isZH: "快速形状：\(shape.labelZH)", en: "QuickShape: \(shape.labelEN)")
    }

    private func cancelTimers() {
        quickShapeTimer?.invalidate()
        quickShapeTimer = nil
        eyedropperTimer?.invalidate()
        eyedropperTimer = nil
    }

    private func toCanvasPoint(_ viewPt: CGPoint) -> CGPoint {
        guard let store else { return viewPt }
        return store.viewportTransform.canvasPoint(
            from: viewPt,
            viewSize: bounds.size,
            canvasSize: CGSize(width: store.spec.width, height: store.spec.height)
        )
    }

    private func makeStrokePoint(from touch: UITouch) -> StrokePoint {
        let viewPt = touch.location(in: self)
        let canvasPt = toCanvasPoint(viewPt)
        let isStylus = touch.type == .pencil
        let force: Float
        if isStylus && touch.maximumPossibleForce > 0 {
            force = Float(touch.force / touch.maximumPossibleForce)
        } else if touch.maximumPossibleForce > 0 && touch.force > 0 {
            force = Float(touch.force / touch.maximumPossibleForce)
        } else {
            force = 0.72
        }
        let alt = isStylus ? Float(touch.altitudeAngle) : Float.pi * 0.5
        let azi = isStylus ? Float(touch.azimuthAngle(in: self)) : 0
        return StrokePoint(
            x: Float(canvasPt.x),
            y: Float(canvasPt.y),
            force: force,
            altitude: alt,
            azimuth: azi,
            timestamp: touch.timestamp,
            isStylus: isStylus
        )
    }
}

struct CanvasMetalView: UIViewRepresentable {
    @ObservedObject var store: StudioStore

    func makeUIView(context: Context) -> CanvasTouchView {
        let view = CanvasTouchView(frame: .zero)
        view.attach(store: store)
        return view
    }

    func updateUIView(_ uiView: CanvasTouchView, context: Context) {
        uiView.store = store
    }

    static func dismantleUIView(_ uiView: CanvasTouchView, coordinator: ()) {
        uiView.stopDisplayLink()
    }
}
#endif

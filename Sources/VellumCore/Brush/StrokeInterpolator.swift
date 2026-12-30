import Foundation

/// Deterministic xorshift64 PRNG so brush scatter & jitter are fast and reproducible in tests.
public struct DeterministicRNG: Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func nextUInt64() -> UInt64 {
        var x = state
        x ^= x << 13
        x ^= x >> 7
        x ^= x << 17
        state = x
        return x
    }

    /// Returns a Float uniformly distributed in [-1, 1].
    public mutating func nextSignedUnit() -> Float {
        let v = Float(nextUInt64() & 0x00FF_FFFF) / Float(0x00FF_FFFF)
        return v * 2.0 - 1.0
    }

    /// Returns a Float uniformly distributed in [0, 1].
    public mutating func nextUnit() -> Float {
        Float(nextUInt64() & 0x00FF_FFFF) / Float(0x00FF_FFFF)
    }
}

/// Stateful stroke builder converting raw touch/Pencil samples into evenly spaced,
/// Motion-Filtered, StreamLine-smoothed, pressure-curved, velocity/tilt/taper/color-modulated,
/// multi-stamp & symmetry-expanded `BrushStamp`s.
public final class StrokeInterpolator {
    public var preset: BrushPreset
    public var normalizedSize: Float
    public var normalizedOpacity: Float
    public var color: RGBAColor
    public var secondaryColor: RGBAColor
    public var canvasWidth: Float
    public var canvasHeight: Float
    public var guide: DrawingGuideSettings

    private var smoothedPoint: StrokePoint?
    private var lastEmittedPoint: StrokePoint?
    private var residualDistance: Float = 0
    private var totalDistance: Float = 0
    private var stampCount: Int = 0
    private var rng: DeterministicRNG
    private var history: [StrokePoint] = []
    private var prevMidpoint: StrokePoint?
    private var lastControlPoint: StrokePoint?
    private var motionWindow: [StrokePoint] = []
    private var strokePointsRaw: [StrokePoint] = []
    private var assistAnchor: StrokePoint?
    private var lockedAssistAxis: (Float, Float)?
    private var smoothedForce: Float = 0.65
    private var smoothedVelocity: Float = 0.0 // px/sec

    public init(
        preset: BrushPreset,
        normalizedSize: Float,
        normalizedOpacity: Float,
        color: RGBAColor,
        secondaryColor: RGBAColor? = nil,
        canvasWidth: Float,
        canvasHeight: Float,
        guide: DrawingGuideSettings = DrawingGuideSettings(),
        seed: UInt64 = 0xCAFE_BABE_1234_5678
    ) {
        self.preset = preset
        self.normalizedSize = max(0, min(1, normalizedSize))
        self.normalizedOpacity = max(0, min(1, normalizedOpacity))
        self.color = color
        self.secondaryColor = secondaryColor ?? color
        self.canvasWidth = max(1, canvasWidth)
        self.canvasHeight = max(1, canvasHeight)
        self.guide = guide
        self.rng = DeterministicRNG(seed: seed)
    }

    public var rawPoints: [StrokePoint] { strokePointsRaw }

    public func reset(seed: UInt64? = nil) {
        smoothedPoint = nil
        lastEmittedPoint = nil
        residualDistance = 0
        totalDistance = 0
        stampCount = 0
        history.removeAll(keepingCapacity: true)
        prevMidpoint = nil
        lastControlPoint = nil
        motionWindow.removeAll(keepingCapacity: true)
        strokePointsRaw.removeAll(keepingCapacity: true)
        assistAnchor = nil
        lockedAssistAxis = nil
        smoothedForce = 0.65
        smoothedVelocity = 0.0
        if let seed {
            rng = DeterministicRNG(seed: seed)
        }
    }

    public func begin(at point: StrokePoint) -> [BrushStamp] {
        reset()
        strokePointsRaw.append(point)
        motionWindow.append(point)
        assistAnchor = point
        smoothedPoint = point
        lastEmittedPoint = point
        smoothedForce = point.force
        history.append(point)
        prevMidpoint = point
        lastControlPoint = point
        let taperScale = taperFactor(progress: 0.0, isStart: true)
        return emitSymmetryStamps(
            at: point,
            prevPoint: point,
            tangentAngle: preset.angle,
            taperScale: taperScale.radius,
            taperOpacityScale: taperScale.opacity
        )
    }

    public func append(_ raw: StrokePoint) -> [BrushStamp] {
        guard var currentSmoothed = smoothedPoint else {
            return begin(at: raw)
        }
        strokePointsRaw.append(raw)

        // 1. Optional Assisted Drawing snap for Grid 2D / Isometric
        let assisted = applyAssistedSnap(to: raw)

        // 2. Motion Filtering (rolling position average reduces hand tremor)
        let filtered = applyMotionFilter(to: assisted)

        // 3. Velocity estimation (px/sec)
        let dt = filtered.timestamp - currentSmoothed.timestamp
        let segDist = currentSmoothed.distance(to: filtered)
        if dt > 0.0005 && dt < 0.5 {
            let instantVel = segDist / Float(dt)
            smoothedVelocity = smoothedVelocity * 0.65 + instantVel * 0.35
        }

        // 4. Pressure smoothing
        let pAlpha = max(0.08, min(1.0, 1.0 - preset.pressureSmoothing * 0.85))
        smoothedForce = smoothedForce + (filtered.force - smoothedForce) * pAlpha

        // 5. StreamLine exponential position smoothing
        let alpha = max(0.08, min(1.0, 1.0 - preset.streamline * 0.88))
        let nextSmoothed = StrokePoint(
            x: currentSmoothed.x + (filtered.x - currentSmoothed.x) * alpha,
            y: currentSmoothed.y + (filtered.y - currentSmoothed.y) * alpha,
            force: smoothedForce,
            altitude: currentSmoothed.altitude + (filtered.altitude - currentSmoothed.altitude) * 0.45,
            azimuth: filtered.azimuth,
            timestamp: filtered.timestamp,
            isStylus: filtered.isStylus
        )
        currentSmoothed = nextSmoothed
        smoothedPoint = nextSmoothed
        history.append(nextSmoothed)
        if history.count > 4 {
            history.removeFirst()
        }

        guard let last = lastEmittedPoint else {
            lastEmittedPoint = nextSmoothed
            return []
        }

        // Zero-latency Quadratic Bézier midpoint curve smoothing (silky cursive feel!)
        var stamps: [BrushStamp] = []
        if let prevMid = prevMidpoint, let ctrl = lastControlPoint {
            let newMid = StrokePoint(
                x: (ctrl.x + nextSmoothed.x) * 0.5,
                y: (ctrl.y + nextSmoothed.y) * 0.5,
                force: (ctrl.force + nextSmoothed.force) * 0.5,
                altitude: (ctrl.altitude + nextSmoothed.altitude) * 0.5,
                azimuth: nextSmoothed.azimuth,
                timestamp: (ctrl.timestamp + nextSmoothed.timestamp) * 0.5,
                isStylus: nextSmoothed.isStylus
            )
            let approxLen = prevMid.distance(to: ctrl) + ctrl.distance(to: newMid)
            let steps = max(1, min(18, Int(ceil(approxLen / 2.5))))
            var prevSub = prevMid
            for i in 1...steps {
                let t = Float(i) / Float(steps)
                let sub = quadBezier(p0: prevMid, p1: ctrl, p2: newMid, t: t)
                stamps.append(contentsOf: emitSegment(from: prevSub, to: sub))
                prevSub = sub
            }
            prevMidpoint = newMid
            lastControlPoint = nextSmoothed
        } else {
            stamps.append(contentsOf: emitSegment(from: last, to: nextSmoothed))
            prevMidpoint = nextSmoothed
            lastControlPoint = nextSmoothed
        }
        return stamps
    }

    /// Generates transient non-mutating stamps for Apple Pencil `predictedTouches` zero-lag overlay.
    public func predictStamps(for predictedPoints: [StrokePoint]) -> [BrushStamp] {
        guard !predictedPoints.isEmpty, let start = lastEmittedPoint else { return [] }
        var output: [BrushStamp] = []
        let savedTotal = totalDistance
        let savedResidual = residualDistance
        let savedLast = lastEmittedPoint
        let savedCount = stampCount
        let savedRNG = rng
        defer {
            totalDistance = savedTotal
            residualDistance = savedResidual
            lastEmittedPoint = savedLast
            stampCount = savedCount
            rng = savedRNG
        }
        var prev = start
        for pt in predictedPoints.prefix(4) {
            output.append(contentsOf: emitSegment(from: prev, to: pt))
            prev = pt
        }
        return output
    }

    private func quadBezier(p0: StrokePoint, p1: StrokePoint, p2: StrokePoint, t: Float) -> StrokePoint {
        let mt: Float = 1.0 - t
        let a: Float = mt * mt
        let b: Float = 2.0 * mt * t
        let c: Float = t * t
        let x: Float = a * p0.x + b * p1.x + c * p2.x
        let y: Float = a * p0.y + b * p1.y + c * p2.y
        let f: Float = max(0.05, min(1.0, a * p0.force + b * p1.force + c * p2.force))
        let alt: Float = max(0.05, min(Float.pi * 0.5, a * p0.altitude + b * p1.altitude + c * p2.altitude))
        let ts: Double = Double(a) * p0.timestamp + Double(b) * p1.timestamp + Double(c) * p2.timestamp
        return StrokePoint(
            x: x,
            y: y,
            force: f,
            altitude: alt,
            azimuth: p2.azimuth,
            timestamp: ts,
            isStylus: p2.isStylus
        )
    }

    public func finish() -> [BrushStamp] {
        guard let last = lastEmittedPoint, let finalTarget = strokePointsRaw.last else {
            return []
        }
        let snapped = applyAssistedSnap(to: finalTarget)
        var stamps = emitSegment(from: last, to: snapped)
        if preset.taperEnd > 0.01 && totalDistance > 10 {
            let angle = atan2(snapped.y - last.y, snapped.x - last.x)
            let taper = taperFactor(progress: 0.0, isStart: false)
            stamps.append(contentsOf: emitSymmetryStamps(
                at: snapped,
                prevPoint: last,
                tangentAngle: angle,
                taperScale: taper.radius,
                taperOpacityScale: taper.opacity
            ))
        }
        return stamps
    }

    /// Generates clean stamps along a complete polyline (used by QuickShape & Brush Studio GPU preview).
    public func generateStamps(for points: [StrokePoint], applySymmetry: Bool = true) -> [BrushStamp] {
        guard let first = points.first else { return [] }
        let savedGuide = guide
        if !applySymmetry {
            guide.type = .none
            guide.isEnabled = false
        }
        defer { guide = savedGuide }

        reset(seed: 0x1337_C0DE_ABCD_0001)
        var output: [BrushStamp] = []
        let totalLen = polylineLength(points)
        let taperStartLen = max(0, totalLen * preset.taperStart * 0.45)
        let taperEndLen = max(0, totalLen * preset.taperEnd * 0.45)
        let baseSpacing = max(0.75, preset.diameterPx(for: normalizedSize) * max(0.02, preset.spacing))

        var accumulated: Float = 0
        var traveled: Float = 0
        var prevPt = first
        let startTaper = taperFactor(progress: 0.0, isStart: true)
        output.append(contentsOf: emitSymmetryStamps(
            at: first,
            prevPoint: first,
            tangentAngle: preset.angle,
            taperScale: taperStartLen > 1 ? startTaper.radius : 1.0,
            taperOpacityScale: taperStartLen > 1 ? startTaper.opacity : 1.0
        ))

        for i in 1..<points.count {
            let cur = points[i]
            let dx = cur.x - prevPt.x
            let dy = cur.y - prevPt.y
            let segLen = hypot(dx, dy)
            if segLen < 1e-4 { continue }
            let dt = cur.timestamp - prevPt.timestamp
            if dt > 0.0005 && dt < 0.5 {
                let vel = segLen / Float(dt)
                smoothedVelocity = smoothedVelocity * 0.65 + vel * 0.35
            }
            let tangent = atan2(dy, dx)
            var d = baseSpacing - accumulated
            while d <= segLen {
                let t = d / segLen
                let interp = StrokePoint(
                    x: prevPt.x + dx * t,
                    y: prevPt.y + dy * t,
                    force: prevPt.force + (cur.force - prevPt.force) * t,
                    altitude: prevPt.altitude + (cur.altitude - prevPt.altitude) * t,
                    azimuth: cur.azimuth,
                    timestamp: prevPt.timestamp + (cur.timestamp - prevPt.timestamp) * Double(t),
                    isStylus: cur.isStylus
                )
                let distAlong = traveled + d
                totalDistance = distAlong
                let sProg = taperStartLen > 1 ? min(1, distAlong / taperStartLen) : 1.0
                let eProg = taperEndLen > 1 ? min(1, (totalLen - distAlong) / taperEndLen) : 1.0
                let sTaper = taperFactor(progress: sProg, isStart: true)
                let eTaper = taperFactor(progress: eProg, isStart: false)
                output.append(contentsOf: emitSymmetryStamps(
                    at: interp,
                    prevPoint: prevPt,
                    tangentAngle: tangent,
                    taperScale: min(sTaper.radius, eTaper.radius),
                    taperOpacityScale: min(sTaper.opacity, eTaper.opacity)
                ))
                d += baseSpacing
            }
            accumulated = segLen - (d - baseSpacing)
            traveled += segLen
            prevPt = cur
        }
        return output
    }

    // MARK: - Helpers

    private func applyMotionFilter(to point: StrokePoint) -> StrokePoint {
        motionWindow.append(point)
        let windowSize = max(1, min(10, 1 + Int((preset.motionFiltering * 9.0).rounded())))
        while motionWindow.count > windowSize {
            motionWindow.removeFirst()
        }
        guard motionWindow.count > 1 else { return point }
        var sx: Float = 0
        var sy: Float = 0
        var sf: Float = 0
        let count = Float(motionWindow.count)
        for p in motionWindow {
            sx += p.x
            sy += p.y
            sf += p.force
        }
        return StrokePoint(
            x: sx / count,
            y: sy / count,
            force: sf / count,
            altitude: point.altitude,
            azimuth: point.azimuth,
            timestamp: point.timestamp,
            isStylus: point.isStylus
        )
    }

    private func taperFactor(progress: Float, isStart: Bool) -> (radius: Float, opacity: Float) {
        let enabled = isStart ? (preset.taperStart > 0.01) : (preset.taperEnd > 0.01)
        guard enabled else { return (1.0, 1.0) }
        let p = max(0, min(1, progress))
        let minRadius = max(0.10, 1.0 - preset.taperTipSharpness * 0.88)
        let radius = minRadius + (1.0 - minRadius) * p
        let opacity = (1.0 - preset.taperOpacity * 0.85) + (preset.taperOpacity * 0.85) * p
        return (radius, opacity)
    }

    private func applyAssistedSnap(to point: StrokePoint) -> StrokePoint {
        guard guide.isEnabled, guide.assistedDrawing, let anchor = assistAnchor else {
            return point
        }
        let dx = point.x - anchor.x
        let dy = point.y - anchor.y
        let dist = hypot(dx, dy)
        if dist < 6 { return point }

        let axes: [(Float, Float)]
        switch guide.type {
        case .grid2D:
            axes = [(1, 0), (0, 1)]
        case .isometric:
            let c = cos(Float.pi / 6.0)
            let s = sin(Float.pi / 6.0)
            axes = [(0, 1), (c, s), (c, -s)]
        case .perspective1Pt:
            let vpx = guide.vanishingPoint1X * canvasWidth
            let vpy = guide.vanishingPoint1Y * canvasHeight
            let vx = vpx - anchor.x
            let vy = vpy - anchor.y
            let vlen = max(1e-4, hypot(vx, vy))
            axes = [(1, 0), (0, 1), (vx / vlen, vy / vlen)]
        case .perspective2Pt:
            let v1x = guide.vanishingPoint1X * canvasWidth - anchor.x
            let v1y = guide.vanishingPoint1Y * canvasHeight - anchor.y
            let l1 = max(1e-4, hypot(v1x, v1y))
            let v2x = guide.vanishingPoint2X * canvasWidth - anchor.x
            let v2y = guide.vanishingPoint2Y * canvasHeight - anchor.y
            let l2 = max(1e-4, hypot(v2x, v2y))
            axes = [(0, 1), (v1x / l1, v1y / l1), (v2x / l2, v2y / l2)]
        default:
            return point
        }

        if lockedAssistAxis == nil {
            var bestAxis = axes[0]
            var bestProj: Float = -1
            for axis in axes {
                let p = abs(dx * axis.0 + dy * axis.1)
                if p > bestProj {
                    bestProj = p
                    bestAxis = axis
                }
            }
            lockedAssistAxis = bestAxis
        }

        guard let axis = lockedAssistAxis else { return point }
        let proj = dx * axis.0 + dy * axis.1
        return StrokePoint(
            x: anchor.x + axis.0 * proj,
            y: anchor.y + axis.1 * proj,
            force: point.force,
            altitude: point.altitude,
            azimuth: point.azimuth,
            timestamp: point.timestamp,
            isStylus: point.isStylus
        )
    }

    private func emitSegment(from start: StrokePoint, to end: StrokePoint) -> [BrushStamp] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let segLen = hypot(dx, dy)
        guard segLen > 1e-4 else { return [] }

        let tangent = atan2(dy, dx)
        let baseDiam = preset.diameterPx(for: normalizedSize)
        let pressureMid = preset.pressureCurve.evaluate((start.force + end.force) * 0.5)
        let effectiveDiam = max(1.5, baseDiam * lerp(1.0, 0.22 + 0.88 * pressureMid, preset.pressureSize))
        let spacingPx = max(0.75, effectiveDiam * max(0.02, preset.spacing))

        var output: [BrushStamp] = []
        var d = spacingPx - residualDistance
        var prev = lastEmittedPoint ?? start

        while d <= segLen {
            let t = max(0, min(1, d / segLen))
            let pt = StrokePoint(
                x: start.x + dx * t,
                y: start.y + dy * t,
                force: start.force + (end.force - start.force) * t,
                altitude: start.altitude + (end.altitude - start.altitude) * t,
                azimuth: end.azimuth,
                timestamp: start.timestamp + (end.timestamp - start.timestamp) * Double(t),
                isStylus: end.isStylus
            )
            totalDistance += spacingPx
            let taperLen = max(12.0, baseDiam * 2.2)
            let sProg = preset.taperStart > 0.01 ? min(1.0, totalDistance / (taperLen * preset.taperStart + 1.0)) : 1.0
            let sTaper = taperFactor(progress: sProg, isStart: true)
            output.append(contentsOf: emitSymmetryStamps(
                at: pt,
                prevPoint: prev,
                tangentAngle: tangent,
                taperScale: sTaper.radius,
                taperOpacityScale: sTaper.opacity
            ))
            prev = pt
            d += spacingPx
        }
        residualDistance = segLen - (d - spacingPx)
        lastEmittedPoint = end
        return output
    }

    private func emitSymmetryStamps(
        at point: StrokePoint,
        prevPoint: StrokePoint,
        tangentAngle: Float,
        taperScale: Float,
        taperOpacityScale: Float = 1.0
    ) -> [BrushStamp] {
        // Fall Off distance attenuation (stroke dries out over distance)
        var fallOffScale: Float = 1.0
        if preset.fallOff > 0.001 {
            let maxDist = max(80.0, (1.0 - min(0.95, preset.fallOff)) * 1800.0 + 120.0)
            fallOffScale = max(0.0, 1.0 - (totalDistance / maxDist))
            if fallOffScale < 0.005 {
                return []
            }
        }

        let baseDiam = preset.diameterPx(for: normalizedSize)
        let curvedPressure = preset.pressureCurve.evaluate(point.force)

        // Tilt shading gated by tiltThresholdDeg
        let altDeg = point.altitude * (180.0 / .pi)
        let threshold = max(10.0, min(85.0, preset.tiltThresholdDeg))
        let tiltFactor: Float
        if altDeg < threshold {
            tiltFactor = max(0, min(1, (threshold - altDeg) / threshold))
        } else {
            tiltFactor = 0
        }
        let tiltSizeBoost = 1.0 + tiltFactor * preset.tiltAngleFactor * 1.45
        let tiltOpacityScale = 1.0 - tiltFactor * preset.tiltOpacityFactor * 0.45
        let effectiveGrain = max(0.0, min(1.0, preset.grainStrength + tiltFactor * preset.tiltGrainFactor * 0.65))

        // Velocity dynamics (normalized speed roughly 0..1 over 0..2400 px/sec)
        let velNorm = max(0.0, min(1.0, smoothedVelocity / 2400.0))
        let velSizeScale = max(0.25, min(2.0, 1.0 + preset.velocitySize * velNorm * 0.72))
        let velOpacityScale = max(0.15, min(1.5, 1.0 + preset.velocityOpacity * velNorm * 0.72))

        // Flow & Pressure Flow
        let effectiveFlow = max(0.05, min(1.0, preset.flow * lerp(1.0, 0.25 + 0.75 * curvedPressure, preset.pressureFlow)))

        // Multi-stamp cluster count
        let baseCount = max(1, min(8, preset.stampCount))
        let countJitterDelta = preset.stampCountJitter > 0.01
            ? Int((rng.nextSignedUnit() * preset.stampCountJitter * Float(baseCount)).rounded())
            : 0
        let emitCount = max(1, min(10, baseCount + countJitterDelta))

        // Scale per-stamp alpha so dense overlapping stamps build up naturally while thin lines stay crisp
        let spacingCompensation: Float = preset.hardness < 0.45
            ? min(1.0, max(0.14, preset.spacing * 2.8))
            : 1.0

        var results: [BrushStamp] = []
        results.reserveCapacity(emitCount)

        for _ in 0..<emitCount {
            let sizeScale = lerp(1.0, 0.20 + 0.90 * curvedPressure, preset.pressureSize) * taperScale * tiltSizeBoost * velSizeScale
            let sizeRand = 1.0 + rng.nextSignedUnit() * preset.sizeJitter * 0.55
            let radius = max(0.75, baseDiam * 0.5 * sizeScale * max(0.18, sizeRand))

            let opacityPressure = lerp(1.0, 0.14 + 0.86 * curvedPressure, preset.pressureOpacity)
            let opacityRand = 1.0 + rng.nextSignedUnit() * preset.opacityJitter * 0.5
            let rawAlpha = color.a * normalizedOpacity * opacityPressure * tiltOpacityScale * velOpacityScale * taperOpacityScale * fallOffScale * effectiveFlow * max(0.1, opacityRand) * spacingCompensation
            let alpha = max(preset.minOpacity * 0.1, min(preset.maxOpacity, rawAlpha))

            // Color Dynamics: Secondary mix + Pressure shift + HSB jitter
            let baseMix = max(0, min(1, preset.secondaryColorMix + preset.colorPressureShift * curvedPressure))
            var stampRGB = baseMix > 0.001 ? color.lerp(to: secondaryColor, t: baseMix) : color
            if preset.hueJitter > 0.001 || preset.saturationJitter > 0.001 || preset.brightnessJitter > 0.001 {
                var hsb = stampRGB.hsb
                if preset.hueJitter > 0.001 {
                    hsb.h = (hsb.h + rng.nextSignedUnit() * preset.hueJitter * 0.5 + 1.0).truncatingRemainder(dividingBy: 1.0)
                }
                if preset.saturationJitter > 0.001 {
                    hsb.s = max(0, min(1, hsb.s + rng.nextSignedUnit() * preset.saturationJitter * 0.5))
                }
                if preset.brightnessJitter > 0.001 {
                    hsb.b = max(0, min(1, hsb.b + rng.nextSignedUnit() * preset.brightnessJitter * 0.5))
                }
                stampRGB = hsb.rgba
            }
            let stampColor = RGBAColor(r: stampRGB.r, g: stampRGB.g, b: stampRGB.b, a: alpha)

            // Rotation: base + stroke tangent / stylus azimuth + jitter
            var baseRotation = preset.angle
            if preset.followAzimuth && point.isStylus {
                baseRotation += point.azimuth
            } else if preset.rotateWithStroke {
                baseRotation += tangentAngle
            }
            if preset.rotationJitter > 0.001 {
                baseRotation += rng.nextSignedUnit() * preset.rotationJitter * .pi
            }

            // Scatter perpendicular to stroke tangent (plus small spread for multi-stamp clusters)
            var scatterX: Float = 0
            var scatterY: Float = 0
            let effectiveScatter = emitCount > 1 ? max(preset.scatter, 0.28) : preset.scatter
            if effectiveScatter > 0.001 {
                let perpAngle = tangentAngle + .pi * 0.5
                let mag = rng.nextSignedUnit() * effectiveScatter * radius
                let along = rng.nextSignedUnit() * effectiveScatter * radius * 0.35
                scatterX = cos(perpAngle) * mag + cos(tangentAngle) * along
                scatterY = sin(perpAngle) * mag + sin(tangentAngle) * along
            }

            let seed = rng.nextUnit() * 1000.0 + Float(stampCount) * 0.37
            stampCount += 1

            let baseX = point.x + scatterX
            let baseY = point.y + scatterY
            let transforms = symmetryPoints(
                x: baseX,
                y: baseY,
                prevX: prevPoint.x + scatterX,
                prevY: prevPoint.y + scatterY,
                rotation: baseRotation
            )
            for tf in transforms {
                results.append(BrushStamp(
                    x: tf.x,
                    y: tf.y,
                    radiusPx: radius,
                    rotationRad: tf.rot,
                    color: stampColor,
                    hardness: preset.hardness,
                    roundness: preset.roundness,
                    grainStrength: effectiveGrain,
                    tipShape: preset.tipShape,
                    grainSeed: seed,
                    wetMix: preset.wetMix,
                    prevX: tf.px,
                    prevY: tf.py,
                    grainScale: preset.grainScale,
                    grainContrast: preset.grainContrast,
                    grainPattern: preset.grainPattern,
                    grainMoving: preset.grainMoving,
                    edgeDarkening: preset.edgeDarkening,
                    flow: effectiveFlow
                ))
            }
        }
        return results
    }

    private func symmetryPoints(
        x: Float,
        y: Float,
        prevX: Float,
        prevY: Float,
        rotation: Float
    ) -> [(x: Float, y: Float, px: Float, py: Float, rot: Float)] {
        guard guide.isEnabled else {
            return [(x, y, prevX, prevY, rotation)]
        }
        let cx = canvasWidth * 0.5
        let cy = canvasHeight * 0.5
        switch guide.type {
        case .horizontalSymmetry:
            let mx = canvasWidth - x
            let mpx = canvasWidth - prevX
            return [
                (x, y, prevX, prevY, rotation),
                (mx, y, mpx, prevY, .pi - rotation),
            ]
        case .verticalSymmetry:
            let my = canvasHeight - y
            let mpy = canvasHeight - prevY
            return [
                (x, y, prevX, prevY, rotation),
                (x, my, prevX, mpy, -rotation),
            ]
        case .quadrantSymmetry:
            let mx = canvasWidth - x
            let my = canvasHeight - y
            let mpx = canvasWidth - prevX
            let mpy = canvasHeight - prevY
            return [
                (x, y, prevX, prevY, rotation),
                (mx, y, mpx, prevY, .pi - rotation),
                (x, my, prevX, mpy, -rotation),
                (mx, my, mpx, mpy, rotation + .pi),
            ]
        case .radialSymmetry:
            let count = max(3, min(16, guide.radialSegments))
            var result: [(Float, Float, Float, Float, Float)] = []
            result.reserveCapacity(count)
            let dx = x - cx
            let dy = y - cy
            let pdx = prevX - cx
            let pdy = prevY - cy
            for i in 0..<count {
                let ang = (Float(i) / Float(count)) * Float.pi * 2.0
                let ca = cos(ang)
                let sa = sin(ang)
                result.append((
                    cx + dx * ca - dy * sa,
                    cy + dx * sa + dy * ca,
                    cx + pdx * ca - pdy * sa,
                    cy + pdx * sa + pdy * ca,
                    rotation + ang
                ))
            }
            return result
        default:
            return [(x, y, prevX, prevY, rotation)]
        }
    }

    private func catmullRom(p0: StrokePoint, p1: StrokePoint, p2: StrokePoint, p3: StrokePoint, t: Float) -> StrokePoint {
        let t2 = t * t
        let t3 = t2 * t
        func interp(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
            0.5 * (
                (2.0 * b) +
                (-a + c) * t +
                (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 +
                (-a + 3.0 * b - 3.0 * c + d) * t3
            )
        }
        return StrokePoint(
            x: interp(p0.x, p1.x, p2.x, p3.x),
            y: interp(p0.y, p1.y, p2.y, p3.y),
            force: max(0.05, min(1.0, interp(p0.force, p1.force, p2.force, p3.force))),
            altitude: max(0.05, min(.pi / 2.0, interp(p0.altitude, p1.altitude, p2.altitude, p3.altitude))),
            azimuth: p2.azimuth,
            timestamp: p1.timestamp + (p2.timestamp - p1.timestamp) * Double(t),
            isStylus: p2.isStylus
        )
    }

    private func polylineLength(_ points: [StrokePoint]) -> Float {
        guard points.count > 1 else { return 0 }
        var total: Float = 0
        for i in 1..<points.count {
            total += points[i - 1].distance(to: points[i])
        }
        return total
    }

    private func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }
}

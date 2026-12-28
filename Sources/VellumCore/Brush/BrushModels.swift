import Foundation

/// Procedural tip shape identifier matching MSL shader `switch (tipShape)`.
public enum BrushTipShape: Int32, Codable, CaseIterable, Sendable {
    case round = 0
    case softAirbrush = 1
    case calligraphyOval = 2
    case pencilGrain = 3
    case inkTaper = 4
    case flatBristle = 5
    case watercolorBloom = 6
    case splatter = 7
    case halftone = 8
    case charcoalChalk = 9
    case markerChisel = 10
    case starlight = 11

    public var labelEN: String {
        switch self {
        case .round: return "Round"
        case .softAirbrush: return "Soft Airbrush"
        case .calligraphyOval: return "Calligraphy"
        case .pencilGrain: return "Pencil Grain"
        case .inkTaper: return "Ink Taper"
        case .flatBristle: return "Flat Bristle"
        case .watercolorBloom: return "Watercolor"
        case .splatter: return "Splatter"
        case .halftone: return "Halftone"
        case .charcoalChalk: return "Charcoal"
        case .markerChisel: return "Chisel Marker"
        case .starlight: return "Starlight"
        }
    }

    public var labelZH: String {
        switch self {
        case .round: return "圆头"
        case .softAirbrush: return "柔边喷枪"
        case .calligraphyOval: return "书法椭圆"
        case .pencilGrain: return "铅笔颗粒"
        case .inkTaper: return "钢笔勾线"
        case .flatBristle: return "排刷刷毛"
        case .watercolorBloom: return "水彩晕染"
        case .splatter: return "飞溅喷点"
        case .halftone: return "半调网点"
        case .charcoalChalk: return "炭笔粉笔"
        case .markerChisel: return "斜头马克"
        case .starlight: return "星光粒子"
        }
    }
}

/// Procedural grain pattern matching MSL `evaluateGrainPattern` values 0...6.
public enum BrushGrainPattern: Int32, Codable, CaseIterable, Sendable {
    case auto = 0
    case paperTooth = 1
    case canvasWeave = 2
    case fineNoise = 3
    case stipple = 4
    case watercolorFiber = 5
    case crosshatch = 6

    public var labelEN: String {
        switch self {
        case .auto: return "Auto"
        case .paperTooth: return "Paper Tooth"
        case .canvasWeave: return "Canvas Weave"
        case .fineNoise: return "Fine Noise"
        case .stipple: return "Stipple"
        case .watercolorFiber: return "Watercolor"
        case .crosshatch: return "Crosshatch"
        }
    }

    public var labelZH: String {
        switch self {
        case .auto: return "默认"
        case .paperTooth: return "纸张肌理"
        case .canvasWeave: return "画布编织"
        case .fineNoise: return "细微噪点"
        case .stipple: return "点彩颗粒"
        case .watercolorFiber: return "水彩纤维"
        case .crosshatch: return "交叉排线"
        }
    }
}

/// 2D control point in normalized [0, 1] x [0, 1] curve space.
public struct CurvePoint: Codable, Equatable, Hashable, Sendable {
    public var x: Float
    public var y: Float

    public init(x: Float, y: Float) {
        self.x = max(0, min(1, x))
        self.y = max(0, min(1, y))
    }
}

/// Monotone Fritsch-Carlson cubic Hermite pressure response curve with 4 control points.
public struct PressureCurve: Codable, Equatable, Hashable, Sendable {
    public var points: [CurvePoint]

    public init(points: [CurvePoint]) {
        let sorted = points.sorted { $0.x < $1.x }
        if sorted.count == 4 {
            var fixed = sorted
            fixed[0].x = 0
            fixed[3].x = 1
            for i in 1...2 {
                fixed[i].x = max(fixed[i - 1].x + 0.02, min(0.98, fixed[i].x))
            }
            self.points = fixed
        } else {
            self.points = Self.linear.points
        }
    }

    public static let linear = PressureCurve(points: [
        CurvePoint(x: 0.0, y: 0.0),
        CurvePoint(x: 0.33, y: 0.33),
        CurvePoint(x: 0.67, y: 0.67),
        CurvePoint(x: 1.0, y: 1.0),
    ])

    /// Light touch gives strong output (concave up).
    public static let softTouch = PressureCurve(points: [
        CurvePoint(x: 0.0, y: 0.0),
        CurvePoint(x: 0.28, y: 0.52),
        CurvePoint(x: 0.64, y: 0.84),
        CurvePoint(x: 1.0, y: 1.0),
    ])

    /// Requires firmer pressure to ramp up (concave down).
    public static let firmTouch = PressureCurve(points: [
        CurvePoint(x: 0.0, y: 0.0),
        CurvePoint(x: 0.38, y: 0.16),
        CurvePoint(x: 0.72, y: 0.48),
        CurvePoint(x: 1.0, y: 1.0),
    ])

    /// Gentle S-curve for controlled mid-range dynamics.
    public static let sCurve = PressureCurve(points: [
        CurvePoint(x: 0.0, y: 0.0),
        CurvePoint(x: 0.32, y: 0.14),
        CurvePoint(x: 0.68, y: 0.86),
        CurvePoint(x: 1.0, y: 1.0),
    ])

    /// Evaluates the monotone cubic Hermite spline at normalized input x in [0, 1].
    public func evaluate(_ rawX: Float) -> Float {
        let pts = points
        guard pts.count >= 2 else { return max(0, min(1, rawX)) }
        let x = max(0, min(1, rawX))
        if x <= pts[0].x { return pts[0].y }
        if x >= pts[pts.count - 1].x { return pts[pts.count - 1].y }

        let n = pts.count
        var secants = [Float](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = max(1e-5, pts[i + 1].x - pts[i].x)
            secants[i] = (pts[i + 1].y - pts[i].y) / dx
        }

        // Fritsch-Carlson tangents
        var tangents = [Float](repeating: 0, count: n)
        tangents[0] = secants[0]
        tangents[n - 1] = secants[n - 2]
        for i in 1..<(n - 1) {
            if secants[i - 1] * secants[i] <= 0 {
                tangents[i] = 0
            } else {
                tangents[i] = (secants[i - 1] + secants[i]) * 0.5
            }
        }
        // Enforce monotonicity
        for i in 0..<(n - 1) {
            if abs(secants[i]) < 1e-6 {
                tangents[i] = 0
                tangents[i + 1] = 0
            } else {
                let a = tangents[i] / secants[i]
                let b = tangents[i + 1] / secants[i]
                let s = a * a + b * b
                if s > 9.0 {
                    let tau = 3.0 / sqrt(s)
                    tangents[i] = tau * a * secants[i]
                    tangents[i + 1] = tau * b * secants[i]
                }
            }
        }

        // Find active segment
        var seg = 0
        for i in 0..<(n - 1) {
            if x >= pts[i].x && x <= pts[i + 1].x {
                seg = i
                break
            }
        }
        let p0 = pts[seg]
        let p1 = pts[seg + 1]
        let h = max(1e-5, p1.x - p0.x)
        let t = (x - p0.x) / h
        let t2 = t * t
        let t3 = t2 * t
        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2
        let y = h00 * p0.y + h10 * h * tangents[seg] + h01 * p1.y + h11 * h * tangents[seg + 1]
        return max(0, min(1, y))
    }
}

public enum BrushCategory: String, Codable, CaseIterable, Sendable {
    case sketching
    case inking
    case calligraphy
    case painting
    case airbrushing
    case textures

    public var titleEN: String {
        switch self {
        case .sketching: return "Sketching"
        case .inking: return "Inking"
        case .calligraphy: return "Calligraphy"
        case .painting: return "Painting"
        case .airbrushing: return "Airbrushing"
        case .textures: return "Textures"
        }
    }

    public var titleZH: String {
        switch self {
        case .sketching: return "素描"
        case .inking: return "勾线"
        case .calligraphy: return "书法"
        case .painting: return "绘画"
        case .airbrushing: return "喷枪"
        case .textures: return "纹理"
        }
    }

    public var systemImage: String {
        switch self {
        case .sketching: return "pencil.line"
        case .inking: return "pencil.tip"
        case .calligraphy: return "scribble.variable"
        case .painting: return "paintbrush.pointed.fill"
        case .airbrushing: return "wind"
        case .textures: return "sparkles"
        }
    }
}

public struct BrushPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var zhName: String
    public var category: BrushCategory
    public var tipShape: BrushTipShape

    // Stroke Path
    public var spacing: Float
    public var scatter: Float
    public var fallOff: Float
    public var stampCount: Int
    public var stampCountJitter: Float

    // Stabilization
    public var streamline: Float
    public var motionFiltering: Float
    public var pressureSmoothing: Float

    // Taper
    public var taperStart: Float
    public var taperEnd: Float
    public var taperTipSharpness: Float
    public var taperOpacity: Float

    // Shape
    public var hardness: Float
    public var roundness: Float
    public var angle: Float
    public var rotateWithStroke: Bool
    public var followAzimuth: Bool
    public var rotationJitter: Float

    // Grain
    public var grainStrength: Float
    public var grainPattern: BrushGrainPattern
    public var grainScale: Float
    public var grainContrast: Float
    public var grainMoving: Bool

    // Rendering
    public var flow: Float
    public var wetMix: Float
    public var edgeDarkening: Float

    // Color Dynamics
    public var hueJitter: Float
    public var saturationJitter: Float
    public var brightnessJitter: Float
    public var secondaryColorMix: Float
    public var colorPressureShift: Float

    // Dynamics
    public var sizeJitter: Float
    public var opacityJitter: Float
    /// Bipolar speed->size response in [-1, 1]. Negative thins fast strokes.
    public var velocitySize: Float
    /// Bipolar speed->opacity response in [-1, 1]. Negative fades fast strokes.
    public var velocityOpacity: Float

    // Apple Pencil
    public var pressureCurve: PressureCurve
    public var pressureSize: Float
    public var pressureOpacity: Float
    public var pressureFlow: Float
    public var tiltAngleFactor: Float
    public var tiltOpacityFactor: Float
    public var tiltGrainFactor: Float
    public var tiltThresholdDeg: Float

    // Properties
    public var minSizePx: Float
    public var maxSizePx: Float
    public var minOpacity: Float
    public var maxOpacity: Float
    public var defaultSize: Float
    public var defaultOpacity: Float
    public var isBuiltIn: Bool

    public init(
        id: String,
        name: String,
        zhName: String,
        category: BrushCategory,
        tipShape: BrushTipShape,
        spacing: Float = 0.08,
        hardness: Float = 0.85,
        roundness: Float = 1.0,
        angle: Float = 0.0,
        rotateWithStroke: Bool = false,
        followAzimuth: Bool = false,
        rotationJitter: Float = 0.0,
        streamline: Float = 0.25,
        motionFiltering: Float = 0.0,
        pressureSmoothing: Float = 0.35,
        pressureCurve: PressureCurve = .linear,
        pressureSize: Float = 0.75,
        pressureOpacity: Float = 0.25,
        pressureFlow: Float = 0.0,
        tiltAngleFactor: Float = 0.35,
        tiltOpacityFactor: Float = 0.35,
        tiltGrainFactor: Float = 0.25,
        tiltThresholdDeg: Float = 65.0,
        taperStart: Float = 0.15,
        taperEnd: Float = 0.15,
        taperTipSharpness: Float = 0.75,
        taperOpacity: Float = 0.25,
        scatter: Float = 0.0,
        fallOff: Float = 0.0,
        stampCount: Int = 1,
        stampCountJitter: Float = 0.0,
        sizeJitter: Float = 0.0,
        opacityJitter: Float = 0.0,
        velocitySize: Float = 0.0,
        velocityOpacity: Float = 0.0,
        grainStrength: Float = 0.0,
        grainPattern: BrushGrainPattern = .auto,
        grainScale: Float = 1.0,
        grainContrast: Float = 1.0,
        grainMoving: Bool = false,
        flow: Float = 1.0,
        wetMix: Float = 0.35,
        edgeDarkening: Float = 0.0,
        hueJitter: Float = 0.0,
        saturationJitter: Float = 0.0,
        brightnessJitter: Float = 0.0,
        secondaryColorMix: Float = 0.0,
        colorPressureShift: Float = 0.0,
        minSizePx: Float = 2.0,
        maxSizePx: Float = 180.0,
        minOpacity: Float = 0.01,
        maxOpacity: Float = 1.0,
        defaultSize: Float = 0.28,
        defaultOpacity: Float = 1.0,
        isBuiltIn: Bool = true
    ) {
        self.id = id
        self.name = name
        self.zhName = zhName
        self.category = category
        self.tipShape = tipShape
        self.spacing = spacing
        self.scatter = scatter
        self.fallOff = fallOff
        self.stampCount = max(1, min(8, stampCount))
        self.stampCountJitter = stampCountJitter
        self.streamline = streamline
        self.motionFiltering = motionFiltering
        self.pressureSmoothing = pressureSmoothing
        self.taperStart = taperStart
        self.taperEnd = taperEnd
        self.taperTipSharpness = taperTipSharpness
        self.taperOpacity = taperOpacity
        self.hardness = hardness
        self.roundness = roundness
        self.angle = angle
        self.rotateWithStroke = rotateWithStroke
        self.followAzimuth = followAzimuth
        self.rotationJitter = rotationJitter
        self.grainStrength = grainStrength
        self.grainPattern = grainPattern
        self.grainScale = max(0.25, min(4.0, grainScale))
        self.grainContrast = max(0.2, min(2.5, grainContrast))
        self.grainMoving = grainMoving
        self.flow = max(0.05, min(1.0, flow))
        self.wetMix = wetMix
        self.edgeDarkening = max(0.0, min(1.0, edgeDarkening))
        self.hueJitter = hueJitter
        self.saturationJitter = saturationJitter
        self.brightnessJitter = brightnessJitter
        self.secondaryColorMix = secondaryColorMix
        self.colorPressureShift = colorPressureShift
        self.sizeJitter = sizeJitter
        self.opacityJitter = opacityJitter
        self.velocitySize = max(-1.0, min(1.0, velocitySize))
        self.velocityOpacity = max(-1.0, min(1.0, velocityOpacity))
        self.pressureCurve = pressureCurve
        self.pressureSize = pressureSize
        self.pressureOpacity = pressureOpacity
        self.pressureFlow = pressureFlow
        self.tiltAngleFactor = tiltAngleFactor
        self.tiltOpacityFactor = tiltOpacityFactor
        self.tiltGrainFactor = tiltGrainFactor
        self.tiltThresholdDeg = max(10.0, min(85.0, tiltThresholdDeg))
        self.minSizePx = minSizePx
        self.maxSizePx = maxSizePx
        self.minOpacity = max(0.01, min(1.0, minOpacity))
        self.maxOpacity = max(self.minOpacity, min(1.0, maxOpacity))
        self.defaultSize = defaultSize
        self.defaultOpacity = defaultOpacity
        self.isBuiltIn = isBuiltIn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        zhName = try c.decodeIfPresent(String.self, forKey: .zhName) ?? name
        category = try c.decode(BrushCategory.self, forKey: .category)
        tipShape = try c.decode(BrushTipShape.self, forKey: .tipShape)

        spacing = try c.decodeIfPresent(Float.self, forKey: .spacing) ?? 0.08
        scatter = try c.decodeIfPresent(Float.self, forKey: .scatter) ?? 0.0
        fallOff = try c.decodeIfPresent(Float.self, forKey: .fallOff) ?? 0.0
        stampCount = max(1, min(8, try c.decodeIfPresent(Int.self, forKey: .stampCount) ?? 1))
        stampCountJitter = try c.decodeIfPresent(Float.self, forKey: .stampCountJitter) ?? 0.0

        streamline = try c.decodeIfPresent(Float.self, forKey: .streamline) ?? 0.25
        motionFiltering = try c.decodeIfPresent(Float.self, forKey: .motionFiltering) ?? 0.0
        pressureSmoothing = try c.decodeIfPresent(Float.self, forKey: .pressureSmoothing) ?? 0.35

        taperStart = try c.decodeIfPresent(Float.self, forKey: .taperStart) ?? 0.15
        taperEnd = try c.decodeIfPresent(Float.self, forKey: .taperEnd) ?? 0.15
        taperTipSharpness = try c.decodeIfPresent(Float.self, forKey: .taperTipSharpness) ?? 0.75
        taperOpacity = try c.decodeIfPresent(Float.self, forKey: .taperOpacity) ?? 0.25

        hardness = try c.decodeIfPresent(Float.self, forKey: .hardness) ?? 0.85
        roundness = try c.decodeIfPresent(Float.self, forKey: .roundness) ?? 1.0
        angle = try c.decodeIfPresent(Float.self, forKey: .angle) ?? 0.0
        rotateWithStroke = try c.decodeIfPresent(Bool.self, forKey: .rotateWithStroke) ?? false
        followAzimuth = try c.decodeIfPresent(Bool.self, forKey: .followAzimuth) ?? false
        rotationJitter = try c.decodeIfPresent(Float.self, forKey: .rotationJitter) ?? 0.0

        grainStrength = try c.decodeIfPresent(Float.self, forKey: .grainStrength) ?? 0.0
        grainPattern = try c.decodeIfPresent(BrushGrainPattern.self, forKey: .grainPattern) ?? .auto
        grainScale = max(0.25, min(4.0, try c.decodeIfPresent(Float.self, forKey: .grainScale) ?? 1.0))
        grainContrast = max(0.2, min(2.5, try c.decodeIfPresent(Float.self, forKey: .grainContrast) ?? 1.0))
        grainMoving = try c.decodeIfPresent(Bool.self, forKey: .grainMoving) ?? false

        flow = max(0.05, min(1.0, try c.decodeIfPresent(Float.self, forKey: .flow) ?? 1.0))
        wetMix = try c.decodeIfPresent(Float.self, forKey: .wetMix) ?? 0.35
        edgeDarkening = max(0.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .edgeDarkening) ?? 0.0))

        hueJitter = try c.decodeIfPresent(Float.self, forKey: .hueJitter) ?? 0.0
        saturationJitter = try c.decodeIfPresent(Float.self, forKey: .saturationJitter) ?? 0.0
        brightnessJitter = try c.decodeIfPresent(Float.self, forKey: .brightnessJitter) ?? 0.0
        secondaryColorMix = try c.decodeIfPresent(Float.self, forKey: .secondaryColorMix) ?? 0.0
        colorPressureShift = try c.decodeIfPresent(Float.self, forKey: .colorPressureShift) ?? 0.0

        sizeJitter = try c.decodeIfPresent(Float.self, forKey: .sizeJitter) ?? 0.0
        opacityJitter = try c.decodeIfPresent(Float.self, forKey: .opacityJitter) ?? 0.0
        velocitySize = max(-1.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .velocitySize) ?? 0.0))
        velocityOpacity = max(-1.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .velocityOpacity) ?? 0.0))

        pressureCurve = try c.decodeIfPresent(PressureCurve.self, forKey: .pressureCurve) ?? .linear
        pressureSize = try c.decodeIfPresent(Float.self, forKey: .pressureSize) ?? 0.75
        pressureOpacity = try c.decodeIfPresent(Float.self, forKey: .pressureOpacity) ?? 0.25
        pressureFlow = try c.decodeIfPresent(Float.self, forKey: .pressureFlow) ?? 0.0
        tiltAngleFactor = try c.decodeIfPresent(Float.self, forKey: .tiltAngleFactor) ?? 0.35
        tiltOpacityFactor = try c.decodeIfPresent(Float.self, forKey: .tiltOpacityFactor) ?? 0.35
        tiltGrainFactor = try c.decodeIfPresent(Float.self, forKey: .tiltGrainFactor) ?? 0.25
        tiltThresholdDeg = max(10.0, min(85.0, try c.decodeIfPresent(Float.self, forKey: .tiltThresholdDeg) ?? 65.0))

        minSizePx = try c.decodeIfPresent(Float.self, forKey: .minSizePx) ?? 2.0
        maxSizePx = try c.decodeIfPresent(Float.self, forKey: .maxSizePx) ?? 180.0
        minOpacity = max(0.01, min(1.0, try c.decodeIfPresent(Float.self, forKey: .minOpacity) ?? 0.01))
        maxOpacity = max(minOpacity, min(1.0, try c.decodeIfPresent(Float.self, forKey: .maxOpacity) ?? 1.0))
        defaultSize = try c.decodeIfPresent(Float.self, forKey: .defaultSize) ?? 0.28
        defaultOpacity = try c.decodeIfPresent(Float.self, forKey: .defaultOpacity) ?? 1.0
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? true
    }

    /// Exponentially mapped brush diameter in canvas pixels from slider [0, 1].
    public func diameterPx(for normalizedSize: Float) -> Float {
        let clamped = max(0, min(1, normalizedSize))
        let curved = pow(clamped, 1.85)
        return minSizePx + (maxSizePx - minSizePx) * curved
    }
}

/// Raw pointer/pencil sample point in canvas pixel coordinates.
public struct StrokePoint: Equatable, Sendable {
    public var x: Float
    public var y: Float
    /// Normalized pressure in [0.05, 1.0].
    public var force: Float
    /// Altitude angle in radians (pi/2 = perpendicular, 0 = flat).
    public var altitude: Float
    /// Azimuth angle in radians.
    public var azimuth: Float
    public var timestamp: TimeInterval
    public var isStylus: Bool

    public init(
        x: Float,
        y: Float,
        force: Float = 0.65,
        altitude: Float = .pi / 2.0,
        azimuth: Float = 0.0,
        timestamp: TimeInterval = 0.0,
        isStylus: Bool = false
    ) {
        self.x = x
        self.y = y
        self.force = max(0.05, min(1.0, force))
        self.altitude = max(0.05, min(.pi / 2.0, altitude))
        self.azimuth = azimuth
        self.timestamp = timestamp
        self.isStylus = isStylus
    }

    public func distance(to other: StrokePoint) -> Float {
        hypot(other.x - x, other.y - y)
    }
}

/// Domain stamp emitted by StrokeInterpolator.
public struct BrushStamp: Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var radiusPx: Float
    public var rotationRad: Float
    public var color: RGBAColor
    public var hardness: Float
    public var roundness: Float
    public var grainStrength: Float
    public var tipShape: BrushTipShape
    public var grainSeed: Float
    public var wetMix: Float
    public var prevX: Float
    public var prevY: Float
    public var grainScale: Float
    public var grainContrast: Float
    public var grainPattern: BrushGrainPattern
    public var grainMoving: Bool
    public var edgeDarkening: Float
    public var flow: Float

    public init(
        x: Float,
        y: Float,
        radiusPx: Float,
        rotationRad: Float,
        color: RGBAColor,
        hardness: Float,
        roundness: Float,
        grainStrength: Float,
        tipShape: BrushTipShape,
        grainSeed: Float,
        wetMix: Float,
        prevX: Float,
        prevY: Float,
        grainScale: Float = 1.0,
        grainContrast: Float = 1.0,
        grainPattern: BrushGrainPattern = .auto,
        grainMoving: Bool = false,
        edgeDarkening: Float = 0.0,
        flow: Float = 1.0
    ) {
        self.x = x
        self.y = y
        self.radiusPx = radiusPx
        self.rotationRad = rotationRad
        self.color = color
        self.hardness = hardness
        self.roundness = roundness
        self.grainStrength = grainStrength
        self.tipShape = tipShape
        self.grainSeed = grainSeed
        self.wetMix = wetMix
        self.prevX = prevX
        self.prevY = prevY
        self.grainScale = grainScale
        self.grainContrast = grainContrast
        self.grainPattern = grainPattern
        self.grainMoving = grainMoving
        self.edgeDarkening = edgeDarkening
        self.flow = flow
    }

    public var gpu: BrushStampGPU {
        BrushStampGPU(
            posRadiusAngle: SIMD4<Float>(x, y, radiusPx, rotationRad),
            color: SIMD4<Float>(color.r, color.g, color.b, color.a),
            params0: SIMD4<Float>(hardness, roundness, grainStrength, Float(tipShape.rawValue)),
            params1: SIMD4<Float>(grainSeed, wetMix, prevX, prevY),
            params2: SIMD4<Float>(grainScale, grainContrast, Float(grainPattern.rawValue), grainMoving ? 1.0 : 0.0),
            params3: SIMD4<Float>(edgeDarkening, flow, 0.0, 0.0)
        )
    }
}

/// Exact 96-byte GPU-aligned struct matching MSL `struct BrushStampGPU`.
/// Using exclusively SIMD4<Float> guarantees identical 16-byte alignment on Swift & Metal.
@frozen
public struct BrushStampGPU: Equatable, Sendable {
    public var posRadiusAngle: SIMD4<Float>  // (x, y, radiusPx, rotationRad)
    public var color: SIMD4<Float>           // (r, g, b, alpha)
    public var params0: SIMD4<Float>         // (hardness, roundness, grainStrength, tipShapeFloat)
    public var params1: SIMD4<Float>         // (grainSeed, wetMix, prevX, prevY)
    public var params2: SIMD4<Float>         // (grainScale, grainContrast, grainPatternFloat, grainMovingFloat)
    public var params3: SIMD4<Float>         // (edgeDarkening, flow, 0, 0)

    public init(
        posRadiusAngle: SIMD4<Float>,
        color: SIMD4<Float>,
        params0: SIMD4<Float>,
        params1: SIMD4<Float>,
        params2: SIMD4<Float>,
        params3: SIMD4<Float>
    ) {
        self.posRadiusAngle = posRadiusAngle
        self.color = color
        self.params0 = params0
        self.params1 = params1
        self.params2 = params2
        self.params3 = params3
    }
}

public enum BrushLibrary {
    /// 22 thoughtfully tuned Procreate-inspired brushes across 6 categories.
    public static let builtInPresets: [BrushPreset] = [
        // MARK: Sketching (4)
        BrushPreset(
            id: "sketch.6b_pencil",
            name: "6B Pencil",
            zhName: "6B 铅笔",
            category: .sketching,
            tipShape: .pencilGrain,
            spacing: 0.055,
            hardness: 0.72,
            roundness: 0.92,
            streamline: 0.14,
            pressureSmoothing: 0.30,
            pressureCurve: .softTouch,
            pressureSize: 0.55,
            pressureOpacity: 0.65,
            tiltAngleFactor: 0.85,
            tiltOpacityFactor: 0.38,
            tiltGrainFactor: 0.72,
            tiltThresholdDeg: 68,
            taperStart: 0.18,
            taperEnd: 0.18,
            taperTipSharpness: 0.65,
            grainStrength: 0.78,
            grainPattern: .paperTooth,
            grainScale: 1.15,
            grainContrast: 1.25,
            grainMoving: false,
            flow: 0.85,
            wetMix: 0.25,
            minSizePx: 2,
            maxSizePx: 85,
            defaultSize: 0.24,
            defaultOpacity: 0.90
        ),
        BrushPreset(
            id: "sketch.hb_pencil",
            name: "HB Pencil",
            zhName: "HB 铅笔",
            category: .sketching,
            tipShape: .pencilGrain,
            spacing: 0.05,
            hardness: 0.82,
            roundness: 0.95,
            streamline: 0.18,
            pressureSize: 0.40,
            pressureOpacity: 0.55,
            tiltAngleFactor: 0.70,
            tiltGrainFactor: 0.55,
            tiltThresholdDeg: 65,
            taperStart: 0.15,
            taperEnd: 0.15,
            grainStrength: 0.60,
            grainPattern: .paperTooth,
            grainScale: 1.35,
            grainContrast: 1.1,
            grainMoving: false,
            flow: 0.90,
            wetMix: 0.2,
            minSizePx: 1.5,
            maxSizePx: 50,
            defaultSize: 0.22,
            defaultOpacity: 0.82
        ),
        BrushPreset(
            id: "sketch.technical_pencil",
            name: "Technical Pencil",
            zhName: "绘图铅笔",
            category: .sketching,
            tipShape: .pencilGrain,
            spacing: 0.045,
            hardness: 0.92,
            roundness: 1.0,
            streamline: 0.30,
            motionFiltering: 0.15,
            pressureSize: 0.28,
            pressureOpacity: 0.42,
            tiltAngleFactor: 0.45,
            tiltGrainFactor: 0.35,
            taperStart: 0.08,
            taperEnd: 0.08,
            grainStrength: 0.38,
            grainPattern: .fineNoise,
            grainScale: 1.6,
            grainContrast: 1.0,
            grainMoving: false,
            flow: 0.95,
            wetMix: 0.15,
            minSizePx: 1,
            maxSizePx: 32,
            defaultSize: 0.22,
            defaultOpacity: 0.92
        ),
        BrushPreset(
            id: "sketch.charcoal_stick",
            name: "Charcoal Stick",
            zhName: "炭笔条",
            category: .sketching,
            tipShape: .charcoalChalk,
            spacing: 0.075,
            hardness: 0.45,
            roundness: 0.72,
            rotateWithStroke: true,
            rotationJitter: 0.12,
            streamline: 0.12,
            pressureSize: 0.70,
            pressureOpacity: 0.62,
            tiltAngleFactor: 0.92,
            tiltGrainFactor: 0.65,
            tiltThresholdDeg: 72,
            taperStart: 0.12,
            taperEnd: 0.12,
            scatter: 0.14,
            fallOff: 0.18,
            sizeJitter: 0.12,
            opacityJitter: 0.16,
            grainStrength: 0.92,
            grainPattern: .paperTooth,
            grainScale: 0.85,
            grainContrast: 1.55,
            grainMoving: false,
            flow: 0.78,
            wetMix: 0.42,
            minSizePx: 6,
            maxSizePx: 160,
            defaultSize: 0.36,
            defaultOpacity: 0.88
        ),

        // MARK: Inking (4)
        BrushPreset(
            id: "ink.studio_pen",
            name: "Studio Pen",
            zhName: "工作室钢笔",
            category: .inking,
            tipShape: .inkTaper,
            spacing: 0.035,
            hardness: 0.98,
            roundness: 1.0,
            streamline: 0.52,
            motionFiltering: 0.12,
            pressureSmoothing: 0.42,
            pressureSize: 0.85,
            pressureOpacity: 0.10,
            tiltAngleFactor: 0.12,
            taperStart: 0.30,
            taperEnd: 0.32,
            taperTipSharpness: 0.88,
            taperOpacity: 0.15,
            velocitySize: -0.30,
            grainStrength: 0.0,
            wetMix: 0.25,
            minSizePx: 1.5,
            maxSizePx: 75,
            defaultSize: 0.26,
            defaultOpacity: 1.0
        ),
        BrushPreset(
            id: "ink.technical_pen",
            name: "Technical Pen",
            zhName: "针管笔",
            category: .inking,
            tipShape: .round,
            spacing: 0.03,
            hardness: 0.99,
            roundness: 1.0,
            streamline: 0.58,
            motionFiltering: 0.20,
            pressureSize: 0.25,
            pressureOpacity: 0.05,
            tiltAngleFactor: 0.0,
            taperStart: 0.05,
            taperEnd: 0.05,
            taperTipSharpness: 0.50,
            grainStrength: 0.0,
            wetMix: 0.15,
            minSizePx: 1,
            maxSizePx: 48,
            defaultSize: 0.24,
            defaultOpacity: 1.0
        ),
        BrushPreset(
            id: "ink.syrup",
            name: "Syrup Ink",
            zhName: "糖浆墨笔",
            category: .inking,
            tipShape: .inkTaper,
            spacing: 0.03,
            hardness: 0.96,
            roundness: 0.92,
            streamline: 0.65,
            motionFiltering: 0.22,
            pressureSmoothing: 0.50,
            pressureCurve: .sCurve,
            pressureSize: 0.92,
            pressureOpacity: 0.08,
            tiltAngleFactor: 0.18,
            taperStart: 0.42,
            taperEnd: 0.42,
            taperTipSharpness: 0.92,
            velocitySize: -0.22,
            grainStrength: 0.05,
            wetMix: 0.30,
            minSizePx: 2,
            maxSizePx: 90,
            defaultSize: 0.30,
            defaultOpacity: 1.0
        ),
        BrushPreset(
            id: "ink.dry_ink",
            name: "Dry Ink",
            zhName: "干墨画笔",
            category: .inking,
            tipShape: .charcoalChalk,
            spacing: 0.06,
            hardness: 0.80,
            roundness: 0.85,
            rotateWithStroke: true,
            streamline: 0.32,
            pressureSize: 0.72,
            pressureOpacity: 0.25,
            tiltAngleFactor: 0.35,
            taperStart: 0.22,
            taperEnd: 0.24,
            fallOff: 0.22,
            sizeJitter: 0.08,
            grainStrength: 0.68,
            grainPattern: .crosshatch,
            grainScale: 1.4,
            grainContrast: 1.3,
            grainMoving: false,
            flow: 0.88,
            wetMix: 0.25,
            minSizePx: 2,
            maxSizePx: 95,
            defaultSize: 0.30,
            defaultOpacity: 0.96
        ),

        // MARK: Calligraphy (3)
        BrushPreset(
            id: "cal.monoline",
            name: "Monoline",
            zhName: "等宽单线笔",
            category: .calligraphy,
            tipShape: .round,
            spacing: 0.028,
            hardness: 1.0,
            roundness: 1.0,
            streamline: 0.76,
            motionFiltering: 0.25,
            pressureSize: 0.0,
            pressureOpacity: 0.0,
            tiltAngleFactor: 0.0,
            taperStart: 0.0,
            taperEnd: 0.0,
            grainStrength: 0.0,
            wetMix: 0.12,
            minSizePx: 2,
            maxSizePx: 90,
            defaultSize: 0.26,
            defaultOpacity: 1.0
        ),
        BrushPreset(
            id: "cal.script",
            name: "Brush Script",
            zhName: "书法毛笔",
            category: .calligraphy,
            tipShape: .calligraphyOval,
            spacing: 0.032,
            hardness: 0.96,
            roundness: 0.42,
            angle: .pi * 0.24,
            rotateWithStroke: false,
            followAzimuth: true,
            streamline: 0.68,
            motionFiltering: 0.18,
            pressureSmoothing: 0.45,
            pressureSize: 0.90,
            pressureOpacity: 0.12,
            tiltAngleFactor: 0.30,
            taperStart: 0.38,
            taperEnd: 0.40,
            taperTipSharpness: 0.90,
            velocitySize: -0.25,
            grainStrength: 0.05,
            wetMix: 0.25,
            minSizePx: 3,
            maxSizePx: 110,
            defaultSize: 0.32,
            defaultOpacity: 1.0
        ),
        BrushPreset(
            id: "cal.chisel_marker",
            name: "Chisel Marker",
            zhName: "斜头马克笔",
            category: .calligraphy,
            tipShape: .markerChisel,
            spacing: 0.038,
            hardness: 0.92,
            roundness: 0.32,
            angle: .pi * 0.22,
            rotateWithStroke: false,
            streamline: 0.48,
            pressureSize: 0.25,
            pressureOpacity: 0.15,
            tiltAngleFactor: 0.25,
            taperStart: 0.05,
            taperEnd: 0.05,
            grainStrength: 0.12,
            grainPattern: .fineNoise,
            flow: 0.72,
            wetMix: 0.30,
            edgeDarkening: 0.25,
            minSizePx: 6,
            maxSizePx: 140,
            defaultSize: 0.36,
            defaultOpacity: 0.85
        ),

        // MARK: Painting (4)
        BrushPreset(
            id: "paint.round_brush",
            name: "Round Brush",
            zhName: "圆头画笔",
            category: .painting,
            tipShape: .flatBristle,
            spacing: 0.06,
            hardness: 0.72,
            roundness: 0.90,
            rotateWithStroke: true,
            streamline: 0.28,
            pressureSize: 0.68,
            pressureOpacity: 0.35,
            pressureFlow: 0.25,
            tiltAngleFactor: 0.45,
            taperStart: 0.22,
            taperEnd: 0.24,
            grainStrength: 0.35,
            grainPattern: .canvasWeave,
            grainScale: 1.2,
            grainContrast: 1.05,
            grainMoving: false,
            flow: 0.82,
            wetMix: 0.62,
            secondaryColorMix: 0.08,
            minSizePx: 4,
            maxSizePx: 190,
            defaultSize: 0.38,
            defaultOpacity: 0.92
        ),
        BrushPreset(
            id: "paint.flat_bristle",
            name: "Flat Bristle",
            zhName: "扁平排刷",
            category: .painting,
            tipShape: .flatBristle,
            spacing: 0.055,
            hardness: 0.76,
            roundness: 0.38,
            rotateWithStroke: true,
            streamline: 0.22,
            pressureSize: 0.48,
            pressureOpacity: 0.40,
            tiltAngleFactor: 0.60,
            taperStart: 0.10,
            taperEnd: 0.12,
            stampCount: 2,
            grainStrength: 0.62,
            grainPattern: .canvasWeave,
            grainScale: 1.1,
            grainContrast: 1.25,
            grainMoving: true,
            flow: 0.80,
            wetMix: 0.72,
            minSizePx: 8,
            maxSizePx: 220,
            defaultSize: 0.42,
            defaultOpacity: 0.88
        ),
        BrushPreset(
            id: "paint.watercolor",
            name: "Watercolor Wash",
            zhName: "水彩晕染",
            category: .painting,
            tipShape: .watercolorBloom,
            spacing: 0.09,
            hardness: 0.35,
            roundness: 0.94,
            rotateWithStroke: true,
            rotationJitter: 0.35,
            streamline: 0.24,
            pressureSize: 0.60,
            pressureOpacity: 0.50,
            pressureFlow: 0.35,
            tiltAngleFactor: 0.50,
            taperStart: 0.12,
            taperEnd: 0.14,
            scatter: 0.08,
            sizeJitter: 0.10,
            opacityJitter: 0.14,
            grainStrength: 0.55,
            grainPattern: .watercolorFiber,
            grainScale: 0.95,
            grainContrast: 1.15,
            grainMoving: false,
            flow: 0.45,
            wetMix: 0.82,
            edgeDarkening: 0.72,
            hueJitter: 0.02,
            secondaryColorMix: 0.12,
            minSizePx: 10,
            maxSizePx: 260,
            defaultSize: 0.46,
            defaultOpacity: 0.58
        ),
        BrushPreset(
            id: "paint.oil_impasto",
            name: "Oil Impasto",
            zhName: "油画厚涂",
            category: .painting,
            tipShape: .flatBristle,
            spacing: 0.05,
            hardness: 0.86,
            roundness: 0.58,
            rotateWithStroke: true,
            streamline: 0.20,
            pressureSize: 0.55,
            pressureOpacity: 0.28,
            tiltAngleFactor: 0.55,
            taperStart: 0.08,
            taperEnd: 0.10,
            stampCount: 2,
            stampCountJitter: 0.25,
            grainStrength: 0.75,
            grainPattern: .canvasWeave,
            grainScale: 0.9,
            grainContrast: 1.45,
            grainMoving: false,
            flow: 0.92,
            wetMix: 0.78,
            edgeDarkening: 0.18,
            brightnessJitter: 0.08,
            secondaryColorMix: 0.14,
            colorPressureShift: 0.25,
            minSizePx: 8,
            maxSizePx: 210,
            defaultSize: 0.40,
            defaultOpacity: 0.96
        ),

        // MARK: Airbrushing (3)
        BrushPreset(
            id: "air.soft_brush",
            name: "Soft Airbrush",
            zhName: "柔边喷枪",
            category: .airbrushing,
            tipShape: .softAirbrush,
            spacing: 0.06,
            hardness: 0.08,
            roundness: 1.0,
            streamline: 0.22,
            pressureSize: 0.55,
            pressureOpacity: 0.68,
            pressureFlow: 0.45,
            tiltAngleFactor: 0.55,
            taperStart: 0.0,
            taperEnd: 0.0,
            grainStrength: 0.04,
            flow: 0.42,
            wetMix: 0.58,
            minSizePx: 8,
            maxSizePx: 320,
            defaultSize: 0.44,
            defaultOpacity: 0.55
        ),
        BrushPreset(
            id: "air.medium_brush",
            name: "Medium Airbrush",
            zhName: "中等喷枪",
            category: .airbrushing,
            tipShape: .softAirbrush,
            spacing: 0.055,
            hardness: 0.42,
            roundness: 1.0,
            streamline: 0.24,
            pressureSize: 0.50,
            pressureOpacity: 0.52,
            pressureFlow: 0.30,
            tiltAngleFactor: 0.40,
            taperStart: 0.0,
            taperEnd: 0.0,
            grainStrength: 0.02,
            flow: 0.60,
            wetMix: 0.48,
            minSizePx: 6,
            maxSizePx: 260,
            defaultSize: 0.36,
            defaultOpacity: 0.72
        ),
        BrushPreset(
            id: "air.hard_blend",
            name: "Hard Blend",
            zhName: "硬边柔涂",
            category: .airbrushing,
            tipShape: .round,
            spacing: 0.045,
            hardness: 0.74,
            roundness: 1.0,
            streamline: 0.26,
            pressureSize: 0.55,
            pressureOpacity: 0.58,
            tiltAngleFactor: 0.25,
            taperStart: 0.12,
            taperEnd: 0.12,
            grainStrength: 0.0,
            flow: 0.85,
            wetMix: 0.65,
            minSizePx: 4,
            maxSizePx: 220,
            defaultSize: 0.34,
            defaultOpacity: 0.84
        ),

        // MARK: Textures (4)
        BrushPreset(
            id: "tex.splatter",
            name: "Ink Splatter",
            zhName: "飞溅墨点",
            category: .textures,
            tipShape: .splatter,
            spacing: 0.28,
            hardness: 0.90,
            roundness: 1.0,
            rotateWithStroke: true,
            rotationJitter: 0.95,
            streamline: 0.05,
            pressureSize: 0.65,
            pressureOpacity: 0.35,
            tiltAngleFactor: 0.20,
            taperStart: 0.0,
            taperEnd: 0.0,
            scatter: 1.35,
            stampCount: 2,
            stampCountJitter: 0.45,
            sizeJitter: 0.58,
            opacityJitter: 0.35,
            grainStrength: 0.70,
            grainPattern: .stipple,
            grainMoving: true,
            wetMix: 0.20,
            minSizePx: 10,
            maxSizePx: 200,
            defaultSize: 0.40,
            defaultOpacity: 0.92
        ),
        BrushPreset(
            id: "tex.halftone",
            name: "Halftone Screen",
            zhName: "半调网点",
            category: .textures,
            tipShape: .halftone,
            spacing: 0.12,
            hardness: 0.95,
            roundness: 1.0,
            streamline: 0.20,
            pressureSize: 0.35,
            pressureOpacity: 0.45,
            tiltAngleFactor: 0.25,
            taperStart: 0.0,
            taperEnd: 0.0,
            grainStrength: 0.85,
            grainPattern: .auto,
            wetMix: 0.15,
            minSizePx: 12,
            maxSizePx: 260,
            defaultSize: 0.48,
            defaultOpacity: 0.90
        ),
        BrushPreset(
            id: "tex.chalk_grain",
            name: "Chalk Dust",
            zhName: "粉笔颗粒",
            category: .textures,
            tipShape: .charcoalChalk,
            spacing: 0.10,
            hardness: 0.60,
            roundness: 0.86,
            rotateWithStroke: true,
            rotationJitter: 0.30,
            streamline: 0.10,
            pressureSize: 0.55,
            pressureOpacity: 0.52,
            tiltAngleFactor: 0.75,
            tiltGrainFactor: 0.60,
            taperStart: 0.08,
            taperEnd: 0.08,
            scatter: 0.42,
            sizeJitter: 0.30,
            opacityJitter: 0.28,
            grainStrength: 0.95,
            grainPattern: .stipple,
            grainScale: 1.5,
            grainContrast: 1.6,
            grainMoving: false,
            flow: 0.78,
            wetMix: 0.32,
            minSizePx: 8,
            maxSizePx: 210,
            defaultSize: 0.42,
            defaultOpacity: 0.82
        ),
        BrushPreset(
            id: "tex.starlight",
            name: "Starlight Bokeh",
            zhName: "星光散景",
            category: .textures,
            tipShape: .starlight,
            spacing: 0.52,
            hardness: 0.68,
            roundness: 1.0,
            rotateWithStroke: false,
            rotationJitter: 0.85,
            streamline: 0.18,
            pressureSize: 0.70,
            pressureOpacity: 0.30,
            tiltAngleFactor: 0.0,
            taperStart: 0.0,
            taperEnd: 0.0,
            scatter: 1.65,
            stampCount: 2,
            stampCountJitter: 0.35,
            sizeJitter: 0.65,
            opacityJitter: 0.42,
            grainStrength: 0.20,
            wetMix: 0.10,
            hueJitter: 0.14,
            saturationJitter: 0.18,
            brightnessJitter: 0.16,
            minSizePx: 12,
            maxSizePx: 160,
            defaultSize: 0.44,
            defaultOpacity: 0.95
        ),
    ]

    public static func preset(withId id: String) -> BrushPreset? {
        builtInPresets.first { $0.id == id }
    }

    public static func presets(in category: BrushCategory) -> [BrushPreset] {
        builtInPresets.filter { $0.category == category }
    }
}

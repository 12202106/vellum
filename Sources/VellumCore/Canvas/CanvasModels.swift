import Foundation

public struct CanvasSpec: Codable, Equatable, Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var dpi: Int

    public init(width: Int, height: Int, dpi: Int = 300) {
        self.width = max(64, min(4096, width))
        self.height = max(64, min(4096, height))
        self.dpi = max(72, min(600, dpi))
    }

    public var aspectRatio: Float {
        Float(width) / Float(max(1, height))
    }

    public var pixelCount: Int {
        width * height
    }

    /// Dynamic layer budget approximating GPU memory safely on iPhone/iPad.
    public var maxRecommendedLayers: Int {
        let mbPerLayer = Float(pixelCount * 4) / (1024.0 * 1024.0)
        let budgetMB: Float = 320.0
        return max(8, min(64, Int(budgetMB / max(0.5, mbPerLayer))))
    }
}

public struct CanvasPreset: Identifiable, Hashable, Sendable {
    public var id: String
    public var nameEN: String
    public var nameZH: String
    public var spec: CanvasSpec

    public init(id: String, nameEN: String, nameZH: String, spec: CanvasSpec) {
        self.id = id
        self.nameEN = nameEN
        self.nameZH = nameZH
        self.spec = spec
    }

    public static let defaults: [CanvasPreset] = [
        CanvasPreset(id: "square_2048", nameEN: "Square", nameZH: "正方形", spec: CanvasSpec(width: 2048, height: 2048, dpi: 300)),
        CanvasPreset(id: "portrait", nameEN: "Portrait", nameZH: "竖版画布", spec: CanvasSpec(width: 1536, height: 2048, dpi: 300)),
        CanvasPreset(id: "landscape", nameEN: "Landscape", nameZH: "横版画布", spec: CanvasSpec(width: 2048, height: 1536, dpi: 300)),
        CanvasPreset(id: "screen", nameEN: "Screen Size", nameZH: "屏幕比例", spec: CanvasSpec(width: 1179, height: 2556, dpi: 326)),
        CanvasPreset(id: "4k", nameEN: "4K Cinema", nameZH: "4K 电影", spec: CanvasSpec(width: 3840, height: 2160, dpi: 300)),
        CanvasPreset(id: "sketch", nameEN: "Quick Sketch", nameZH: "快速草图", spec: CanvasSpec(width: 1024, height: 1024, dpi: 150)),
    ]
}

public enum InterfaceAppearance: String, Codable, CaseIterable, Sendable {
    case dark
    case light
    case system

    public func title(isZH: Bool) -> String {
        switch self {
        case .dark: return isZH ? "深色" : "Dark"
        case .light: return isZH ? "浅色" : "Light"
        case .system: return isZH ? "跟随系统" : "System"
        }
    }
}

public enum BlendModeCategory: String, Codable, CaseIterable, Sendable {
    case darken
    case lighten
    case contrast
    case difference
    case color

    public var titleEN: String {
        switch self {
        case .darken: return "Darken"
        case .lighten: return "Lighten"
        case .contrast: return "Contrast"
        case .difference: return "Difference"
        case .color: return "Color"
        }
    }

    public var titleZH: String {
        switch self {
        case .darken: return "变暗"
        case .lighten: return "变亮"
        case .contrast: return "对比"
        case .difference: return "差值"
        case .color: return "颜色"
        }
    }
}

/// 20 layer blend modes matching MSL `switch (blendMode)` values 0...19.
public enum BlendMode: Int32, Codable, CaseIterable, Sendable {
    case normal = 0
    case multiply = 1
    case screen = 2
    case overlay = 3
    case darken = 4
    case lighten = 5
    case colorDodge = 6
    case colorBurn = 7
    case softLight = 8
    case hardLight = 9
    case difference = 10
    case exclusion = 11
    case hue = 12
    case saturation = 13
    case linearBurn = 14
    case linearDodge = 15
    case color = 16
    case luminosity = 17
    case subtract = 18
    case divide = 19

    public var category: BlendModeCategory {
        switch self {
        case .multiply, .darken, .colorBurn, .linearBurn:
            return .darken
        case .lighten, .screen, .colorDodge, .linearDodge:
            return .lighten
        case .overlay, .softLight, .hardLight:
            return .contrast
        case .difference, .exclusion, .subtract, .divide:
            return .difference
        case .normal, .hue, .saturation, .color, .luminosity:
            return .color
        }
    }

    public static func modes(in category: BlendModeCategory) -> [BlendMode] {
        switch category {
        case .darken: return [.multiply, .colorBurn, .linearBurn, .darken]
        case .lighten: return [.lighten, .screen, .colorDodge, .linearDodge]
        case .contrast: return [.overlay, .softLight, .hardLight]
        case .difference: return [.difference, .exclusion, .subtract, .divide]
        case .color: return [.normal, .hue, .saturation, .color, .luminosity]
        }
    }

    public var badge: String {
        switch self {
        case .normal: return "N"
        case .multiply: return "M"
        case .screen: return "S"
        case .overlay: return "O"
        case .darken: return "Da"
        case .lighten: return "Li"
        case .colorDodge: return "CD"
        case .colorBurn: return "CB"
        case .softLight: return "SL"
        case .hardLight: return "HL"
        case .difference: return "Di"
        case .exclusion: return "Ex"
        case .hue: return "Hu"
        case .saturation: return "Sa"
        case .linearBurn: return "LB"
        case .linearDodge: return "Ad"
        case .color: return "Co"
        case .luminosity: return "Lu"
        case .subtract: return "Su"
        case .divide: return "Dv"
        }
    }

    public var titleEN: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .darken: return "Darken"
        case .lighten: return "Lighten"
        case .colorDodge: return "Color Dodge"
        case .colorBurn: return "Color Burn"
        case .softLight: return "Soft Light"
        case .hardLight: return "Hard Light"
        case .difference: return "Difference"
        case .exclusion: return "Exclusion"
        case .hue: return "Hue"
        case .saturation: return "Saturation"
        case .linearBurn: return "Linear Burn"
        case .linearDodge: return "Add"
        case .color: return "Color"
        case .luminosity: return "Luminosity"
        case .subtract: return "Subtract"
        case .divide: return "Divide"
        }
    }

    public var titleZH: String {
        switch self {
        case .normal: return "正常"
        case .multiply: return "正片叠底"
        case .screen: return "滤色"
        case .overlay: return "叠加"
        case .darken: return "变暗"
        case .lighten: return "变亮"
        case .colorDodge: return "颜色减淡"
        case .colorBurn: return "颜色加深"
        case .softLight: return "柔光"
        case .hardLight: return "强光"
        case .difference: return "差值"
        case .exclusion: return "排除"
        case .hue: return "色相"
        case .saturation: return "饱和度"
        case .linearBurn: return "线性加深"
        case .linearDodge: return "添加 (线性减淡)"
        case .color: return "颜色"
        case .luminosity: return "明度"
        case .subtract: return "减去"
        case .divide: return "划分"
        }
    }
}

public struct LayerGroup: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isVisible: Bool
    public var isExpanded: Bool
    public var opacity: Float
    public var isLocked: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        isVisible: Bool = true,
        isExpanded: Bool = true,
        opacity: Float = 1.0,
        isLocked: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.isExpanded = isExpanded
        self.opacity = max(0, min(1, opacity))
        self.isLocked = isLocked
    }
}

public struct LayerMetadata: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isVisible: Bool
    public var opacity: Float
    public var blendMode: BlendMode
    public var isAlphaLocked: Bool
    public var isClippingMask: Bool
    public var isLocked: Bool
    public var isReference: Bool
    public var hasMask: Bool
    public var maskEnabled: Bool
    public var isDrawingAssisted: Bool
    public var groupId: UUID?

    public init(
        id: UUID = UUID(),
        name: String,
        isVisible: Bool = true,
        opacity: Float = 1.0,
        blendMode: BlendMode = .normal,
        isAlphaLocked: Bool = false,
        isClippingMask: Bool = false,
        isLocked: Bool = false,
        isReference: Bool = false,
        hasMask: Bool = false,
        maskEnabled: Bool = true,
        isDrawingAssisted: Bool = false,
        groupId: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.opacity = max(0, min(1, opacity))
        self.blendMode = blendMode
        self.isAlphaLocked = isAlphaLocked
        self.isClippingMask = isClippingMask
        self.isLocked = isLocked
        self.isReference = isReference
        self.hasMask = hasMask
        self.maskEnabled = maskEnabled
        self.isDrawingAssisted = isDrawingAssisted
        self.groupId = groupId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        opacity = max(0, min(1, try c.decodeIfPresent(Float.self, forKey: .opacity) ?? 1.0))
        blendMode = try c.decodeIfPresent(BlendMode.self, forKey: .blendMode) ?? .normal
        isAlphaLocked = try c.decodeIfPresent(Bool.self, forKey: .isAlphaLocked) ?? false
        isClippingMask = try c.decodeIfPresent(Bool.self, forKey: .isClippingMask) ?? false
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        isReference = try c.decodeIfPresent(Bool.self, forKey: .isReference) ?? false
        hasMask = try c.decodeIfPresent(Bool.self, forKey: .hasMask) ?? false
        maskEnabled = try c.decodeIfPresent(Bool.self, forKey: .maskEnabled) ?? true
        isDrawingAssisted = try c.decodeIfPresent(Bool.self, forKey: .isDrawingAssisted) ?? false
        groupId = try c.decodeIfPresent(UUID.self, forKey: .groupId)
    }
}

public enum DrawingGuideType: Int32, Codable, CaseIterable, Sendable {
    case none = 0
    case grid2D = 1
    case isometric = 2
    case horizontalSymmetry = 3
    case verticalSymmetry = 4
    case quadrantSymmetry = 5
    case radialSymmetry = 6
    case perspective1Pt = 7
    case perspective2Pt = 8

    public var titleEN: String {
        switch self {
        case .none: return "None"
        case .grid2D: return "2D Grid"
        case .isometric: return "Isometric"
        case .horizontalSymmetry: return "Vertical Axis"
        case .verticalSymmetry: return "Horizontal Axis"
        case .quadrantSymmetry: return "Quadrant"
        case .radialSymmetry: return "Radial"
        case .perspective1Pt: return "1-Pt Persp."
        case .perspective2Pt: return "2-Pt Persp."
        }
    }

    public var titleZH: String {
        switch self {
        case .none: return "无"
        case .grid2D: return "2D 网格"
        case .isometric: return "等距网格"
        case .horizontalSymmetry: return "左右对称"
        case .verticalSymmetry: return "上下对称"
        case .quadrantSymmetry: return "四象限对称"
        case .radialSymmetry: return "径向对称"
        case .perspective1Pt: return "一点透视"
        case .perspective2Pt: return "两点透视"
        }
    }
}

public struct DrawingGuideSettings: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var type: DrawingGuideType
    public var assistedDrawing: Bool
    public var gridSize: Float
    public var radialSegments: Int
    public var opacity: Float
    public var color: RGBAColor
    public var vanishingPoint1X: Float
    public var vanishingPoint1Y: Float
    public var vanishingPoint2X: Float
    public var vanishingPoint2Y: Float
    public var lineThickness: Float

    public init(
        isEnabled: Bool = false,
        type: DrawingGuideType = .grid2D,
        assistedDrawing: Bool = true,
        gridSize: Float = 96.0,
        radialSegments: Int = 8,
        opacity: Float = 0.55,
        color: RGBAColor = RGBAColor(hex: "#0A84FF"),
        vanishingPoint1X: Float = 0.5,
        vanishingPoint1Y: Float = 0.45,
        vanishingPoint2X: Float = 0.85,
        vanishingPoint2Y: Float = 0.45,
        lineThickness: Float = 1.0
    ) {
        self.isEnabled = isEnabled
        self.type = type
        self.assistedDrawing = assistedDrawing
        self.gridSize = max(16, min(512, gridSize))
        self.radialSegments = max(3, min(16, radialSegments))
        self.opacity = max(0.05, min(1.0, opacity))
        self.color = color
        self.vanishingPoint1X = max(0.0, min(1.0, vanishingPoint1X))
        self.vanishingPoint1Y = max(0.0, min(1.0, vanishingPoint1Y))
        self.vanishingPoint2X = max(0.0, min(1.0, vanishingPoint2X))
        self.vanishingPoint2Y = max(0.0, min(1.0, vanishingPoint2Y))
        self.lineThickness = max(0.5, min(4.0, lineThickness))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        type = try c.decodeIfPresent(DrawingGuideType.self, forKey: .type) ?? .grid2D
        assistedDrawing = try c.decodeIfPresent(Bool.self, forKey: .assistedDrawing) ?? true
        gridSize = max(16, min(512, try c.decodeIfPresent(Float.self, forKey: .gridSize) ?? 96.0))
        radialSegments = max(3, min(16, try c.decodeIfPresent(Int.self, forKey: .radialSegments) ?? 8))
        opacity = max(0.05, min(1.0, try c.decodeIfPresent(Float.self, forKey: .opacity) ?? 0.55))
        color = try c.decodeIfPresent(RGBAColor.self, forKey: .color) ?? RGBAColor(hex: "#0A84FF")
        vanishingPoint1X = max(0.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .vanishingPoint1X) ?? 0.5))
        vanishingPoint1Y = max(0.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .vanishingPoint1Y) ?? 0.45))
        vanishingPoint2X = max(0.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .vanishingPoint2X) ?? 0.85))
        vanishingPoint2Y = max(0.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .vanishingPoint2Y) ?? 0.45))
        lineThickness = max(0.5, min(4.0, try c.decodeIfPresent(Float.self, forKey: .lineThickness) ?? 1.0))
    }
}

public enum ToolMode: String, Codable, CaseIterable, Sendable {
    case paint
    case smudge
    case erase
    case selection
    case transform
    case eyedropper
    case liquify
}

public enum SelectionMode: String, Codable, CaseIterable, Sendable {
    case freehand
    case rectangle
    case ellipse
    case automatic

    public var titleEN: String {
        switch self {
        case .freehand: return "Freehand"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .automatic: return "Automatic"
        }
    }

    public var titleZH: String {
        switch self {
        case .freehand: return "套索"
        case .rectangle: return "矩形"
        case .ellipse: return "椭圆"
        case .automatic: return "自动"
        }
    }
}

public enum SelectionCombineMode: String, Codable, CaseIterable, Sendable {
    case replace
    case add
    case subtract

    public var titleEN: String {
        switch self {
        case .replace: return "Replace"
        case .add: return "Add"
        case .subtract: return "Remove"
        }
    }

    public var titleZH: String {
        switch self {
        case .replace: return "替换"
        case .add: return "相加"
        case .subtract: return "减去"
        }
    }
}

public enum AdjustmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case hsb
    case colorBalance
    case curves
    case gradientMap
    case gaussianBlur
    case motionBlur
    case sharpen
    case noise
    case chromaticAberration
    case bloom

    public var id: String { rawValue }

    public var titleEN: String {
        switch self {
        case .hsb: return "Hue, Sat, Bright"
        case .colorBalance: return "Color Balance"
        case .curves: return "Curves"
        case .gradientMap: return "Gradient Map"
        case .gaussianBlur: return "Gaussian Blur"
        case .motionBlur: return "Motion Blur"
        case .sharpen: return "Sharpen"
        case .noise: return "Noise"
        case .chromaticAberration: return "Chromatic Aberration"
        case .bloom: return "Bloom"
        }
    }

    public var titleZH: String {
        switch self {
        case .hsb: return "色相 / 饱和度 / 亮度"
        case .colorBalance: return "色彩平衡"
        case .curves: return "曲线"
        case .gradientMap: return "渐变映射"
        case .gaussianBlur: return "高斯模糊"
        case .motionBlur: return "动态模糊"
        case .sharpen: return "锐化"
        case .noise: return "噪点"
        case .chromaticAberration: return "色差"
        case .bloom: return "泛光 (Bloom)"
        }
    }

    public var icon: String {
        switch self {
        case .hsb: return "circle.lefthalf.filled"
        case .colorBalance: return "slider.horizontal.3"
        case .curves: return "point.topleft.down.to.point.bottomright.curvepath"
        case .gradientMap: return "paintpalette"
        case .gaussianBlur: return "drop.halffull"
        case .motionBlur: return "wind"
        case .sharpen: return "triangle"
        case .noise: return "sparkles"
        case .chromaticAberration: return "prism"
        case .bloom: return "sun.max.fill"
        }
    }
}

public enum ColorBalanceTone: String, CaseIterable, Sendable {
    case shadows, midtones, highlights

    public var titleEN: String {
        switch self {
        case .shadows: return "Shadows"
        case .midtones: return "Midtones"
        case .highlights: return "Highlights"
        }
    }

    public var titleZH: String {
        switch self {
        case .shadows: return "阴影"
        case .midtones: return "中间调"
        case .highlights: return "高光"
        }
    }
}

public enum CurveChannel: String, CaseIterable, Sendable {
    case master, red, green, blue

    public var titleEN: String {
        switch self {
        case .master: return "All"
        case .red: return "R"
        case .green: return "G"
        case .blue: return "B"
        }
    }
}

public struct GradientMapPreset: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var nameEN: String
    public var nameZH: String
    public var stops: [RGBAColor]

    public init(id: String, nameEN: String, nameZH: String, stops: [RGBAColor]) {
        self.id = id
        self.nameEN = nameEN
        self.nameZH = nameZH
        self.stops = stops
    }

    public func sample(t: Float) -> RGBAColor {
        guard !stops.isEmpty else { return .black }
        guard stops.count > 1 else { return stops[0] }
        let clamped = max(0, min(1, t))
        let scaled = clamped * Float(stops.count - 1)
        let idx = min(stops.count - 2, Int(floor(scaled)))
        let localT = scaled - Float(idx)
        return stops[idx].lerp(to: stops[idx + 1], t: localT)
    }

    public static let defaults: [GradientMapPreset] = [
        GradientMapPreset(id: "gm.sunset", nameEN: "Sunset", nameZH: "落日熔金",
                          stops: [RGBAColor(hex: "#1B1230"), RGBAColor(hex: "#8F2D56"), RGBAColor(hex: "#F46036"), RGBAColor(hex: "#FFE066")]),
        GradientMapPreset(id: "gm.cyber", nameEN: "Cyber", nameZH: "赛博蓝粉",
                          stops: [RGBAColor(hex: "#08071A"), RGBAColor(hex: "#4C1D95"), RGBAColor(hex: "#EC4899"), RGBAColor(hex: "#22D3EE")]),
        GradientMapPreset(id: "gm.noir", nameEN: "Film Noir", nameZH: "黑白胶片",
                          stops: [RGBAColor(hex: "#0B0B0D"), RGBAColor(hex: "#44444C"), RGBAColor(hex: "#9E9EA8"), RGBAColor(hex: "#F5F5F7")]),
        GradientMapPreset(id: "gm.matcha", nameEN: "Matcha", nameZH: "森系抹茶",
                          stops: [RGBAColor(hex: "#14261C"), RGBAColor(hex: "#326247"), RGBAColor(hex: "#87B37A"), RGBAColor(hex: "#EAF2D7")]),
        GradientMapPreset(id: "gm.ocean", nameEN: "Deep Sea", nameZH: "深海冰蓝",
                          stops: [RGBAColor(hex: "#061826"), RGBAColor(hex: "#1B4965"), RGBAColor(hex: "#5FA8D3"), RGBAColor(hex: "#E6F4F9")]),
        GradientMapPreset(id: "gm.gold", nameEN: "Sepia Gold", nameZH: "复古暖金",
                          stops: [RGBAColor(hex: "#1F130B"), RGBAColor(hex: "#6B4226"), RGBAColor(hex: "#C68B59"), RGBAColor(hex: "#FBF0D9")]),
        GradientMapPreset(id: "gm.neon", nameEN: "Acid Heat", nameZH: "热成像",
                          stops: [RGBAColor(hex: "#0D0221"), RGBAColor(hex: "#6A00F4"), RGBAColor(hex: "#FF006E"), RGBAColor(hex: "#FFEA00")]),
        GradientMapPreset(id: "gm.sakura", nameEN: "Sakura", nameZH: "樱花物语",
                          stops: [RGBAColor(hex: "#2D1E2F"), RGBAColor(hex: "#9A4A6F"), RGBAColor(hex: "#F2A2B8"), RGBAColor(hex: "#FFF5F7")]),
    ]
}

public enum LiquifyMode: Int32, Codable, CaseIterable, Sendable {
    case push = 0
    case twirlRight = 1
    case twirlLeft = 2
    case pinch = 3
    case expand = 4
    case reconstruct = 5

    public var titleEN: String {
        switch self {
        case .push: return "Push"
        case .twirlRight: return "Twirl R"
        case .twirlLeft: return "Twirl L"
        case .pinch: return "Pinch"
        case .expand: return "Expand"
        case .reconstruct: return "Reconstruct"
        }
    }

    public var titleZH: String {
        switch self {
        case .push: return "推动"
        case .twirlRight: return "右旋"
        case .twirlLeft: return "左旋"
        case .pinch: return "收缩"
        case .expand: return "膨胀"
        case .reconstruct: return "重建"
        }
    }

    public var icon: String {
        switch self {
        case .push: return "hand.point.up.left"
        case .twirlRight: return "arrow.clockwise"
        case .twirlLeft: return "arrow.counterclockwise"
        case .pinch: return "arrow.down.right.and.arrow.up.left"
        case .expand: return "arrow.up.left.and.arrow.down.right"
        case .reconstruct: return "arrow.uturn.backward.circle"
        }
    }
}

public struct LiquifySettings: Equatable, Sendable {
    public var mode: LiquifyMode
    /// Radius in canvas pixels (normalized [0.05, 1.0] mapped to canvas size).
    public var size: Float
    public var pressure: Float
    public var distortion: Float

    public init(
        mode: LiquifyMode = .push,
        size: Float = 0.28,
        pressure: Float = 0.65,
        distortion: Float = 0.35
    ) {
        self.mode = mode
        self.size = max(0.05, min(1.0, size))
        self.pressure = max(0.05, min(1.0, pressure))
        self.distortion = max(0.0, min(1.0, distortion))
    }
}

public struct ColorAdjustmentParams: Equatable, Sendable {
    public var activeKind: AdjustmentKind
    /// Split-view before/after divider position in [0, 1] (1 = full adjusted).
    public var splitPreviewPosition: Float

    // HSB & Invert
    public var hueShift: Float
    public var saturation: Float
    public var brightness: Float
    public var invert: Bool

    // Color Balance (Shadows / Midtones / Highlights RGB offsets [-0.5, 0.5])
    public var shadowsRGB: SIMD3<Float>
    public var midtonesRGB: SIMD3<Float>
    public var highlightsRGB: SIMD3<Float>

    // Curves (4 channels)
    public var masterCurve: PressureCurve
    public var redCurve: PressureCurve
    public var greenCurve: PressureCurve
    public var blueCurve: PressureCurve

    // Gradient Map
    public var gradientPresetId: String?
    public var gradientIntensity: Float

    // Gaussian & Motion Blur
    public var blurRadius: Float
    public var motionBlurRadius: Float
    public var motionBlurAngleDeg: Float

    // FX
    public var sharpenAmount: Float
    public var noiseIntensity: Float
    public var noiseScale: Float
    public var noiseMonochrome: Bool
    public var chromaticShift: Float
    public var bloomThreshold: Float
    public var bloomIntensity: Float
    public var bloomRadius: Float

    public init(
        activeKind: AdjustmentKind = .hsb,
        splitPreviewPosition: Float = 1.0,
        hueShift: Float = 0,
        saturation: Float = 1,
        brightness: Float = 0,
        invert: Bool = false,
        shadowsRGB: SIMD3<Float> = .zero,
        midtonesRGB: SIMD3<Float> = .zero,
        highlightsRGB: SIMD3<Float> = .zero,
        masterCurve: PressureCurve = .linear,
        redCurve: PressureCurve = .linear,
        greenCurve: PressureCurve = .linear,
        blueCurve: PressureCurve = .linear,
        gradientPresetId: String? = nil,
        gradientIntensity: Float = 0.0,
        blurRadius: Float = 0,
        motionBlurRadius: Float = 0,
        motionBlurAngleDeg: Float = 0,
        sharpenAmount: Float = 0,
        noiseIntensity: Float = 0,
        noiseScale: Float = 1.0,
        noiseMonochrome: Bool = true,
        chromaticShift: Float = 0,
        bloomThreshold: Float = 0.65,
        bloomIntensity: Float = 0,
        bloomRadius: Float = 12
    ) {
        self.activeKind = activeKind
        self.splitPreviewPosition = max(0, min(1, splitPreviewPosition))
        self.hueShift = hueShift
        self.saturation = saturation
        self.brightness = brightness
        self.invert = invert
        self.shadowsRGB = shadowsRGB
        self.midtonesRGB = midtonesRGB
        self.highlightsRGB = highlightsRGB
        self.masterCurve = masterCurve
        self.redCurve = redCurve
        self.greenCurve = greenCurve
        self.blueCurve = blueCurve
        self.gradientPresetId = gradientPresetId
        self.gradientIntensity = gradientIntensity
        self.blurRadius = blurRadius
        self.motionBlurRadius = motionBlurRadius
        self.motionBlurAngleDeg = motionBlurAngleDeg
        self.sharpenAmount = sharpenAmount
        self.noiseIntensity = noiseIntensity
        self.noiseScale = noiseScale
        self.noiseMonochrome = noiseMonochrome
        self.chromaticShift = chromaticShift
        self.bloomThreshold = bloomThreshold
        self.bloomIntensity = bloomIntensity
        self.bloomRadius = bloomRadius
    }

    public var isCurvesIdentity: Bool {
        masterCurve == .linear && redCurve == .linear && greenCurve == .linear && blueCurve == .linear
    }

    public var isIdentity: Bool {
        abs(hueShift) < 1e-4 &&
        abs(saturation - 1) < 1e-4 &&
        abs(brightness) < 1e-4 &&
        !invert &&
        shadowsRGB == .zero &&
        midtonesRGB == .zero &&
        highlightsRGB == .zero &&
        isCurvesIdentity &&
        (gradientPresetId == nil || gradientIntensity < 0.01) &&
        blurRadius < 0.05 &&
        motionBlurRadius < 0.05 &&
        sharpenAmount < 0.01 &&
        noiseIntensity < 0.01 &&
        chromaticShift < 0.05 &&
        bloomIntensity < 0.01
    }

    /// Generates a 256×1 RGBA8 lookup table composing channel curves through the master curve.
    public func buildRGBA8LUT() -> [UInt8] {
        var out = [UInt8](repeating: 255, count: 256 * 4)
        for i in 0..<256 {
            let x = Float(i) / 255.0
            let rv = masterCurve.evaluate(redCurve.evaluate(x))
            let gv = masterCurve.evaluate(greenCurve.evaluate(x))
            let bv = masterCurve.evaluate(blueCurve.evaluate(x))
            out[i * 4 + 0] = UInt8(max(0, min(255, Int((rv * 255.0).rounded()))))
            out[i * 4 + 1] = UInt8(max(0, min(255, Int((gv * 255.0).rounded()))))
            out[i * 4 + 2] = UInt8(max(0, min(255, Int((bv * 255.0).rounded()))))
            out[i * 4 + 3] = 255
        }
        return out
    }
}

public enum TextFontFamily: String, Codable, CaseIterable, Sendable {
    case system
    case serif
    case rounded
    case mono

    public var label: String {
        switch self {
        case .system: return "Sans"
        case .serif: return "Serif"
        case .rounded: return "Round"
        case .mono: return "Mono"
        }
    }
}

public enum TextHorizontalAlign: Int, Codable, CaseIterable, Sendable {
    case left = 0
    case center = 1
    case right = 2
}

public struct TextToolConfig: Equatable, Sendable {
    public var text: String
    public var fontFamily: TextFontFamily
    public var isBold: Bool
    public var isItalic: Bool
    public var fontSize: Float
    public var tracking: Float
    public var alignment: TextHorizontalAlign
    public var hasOutline: Bool
    public var hasShadow: Bool
    public var normX: Float
    public var normY: Float

    public init(
        text: String = "Vellum",
        fontFamily: TextFontFamily = .system,
        isBold: Bool = true,
        isItalic: Bool = false,
        fontSize: Float = 120,
        tracking: Float = 0,
        alignment: TextHorizontalAlign = .center,
        hasOutline: Bool = false,
        hasShadow: Bool = false,
        normX: Float = 0.5,
        normY: Float = 0.5
    ) {
        self.text = text
        self.fontFamily = fontFamily
        self.isBold = isBold
        self.isItalic = isItalic
        self.fontSize = max(16, min(420, fontSize))
        self.tracking = max(-10, min(40, tracking))
        self.alignment = alignment
        self.hasOutline = hasOutline
        self.hasShadow = hasShadow
        self.normX = max(0.05, min(0.95, normX))
        self.normY = max(0.05, min(0.95, normY))
    }
}

public enum QuickMenuAction: String, CaseIterable, Identifiable, Sendable {
    case flipHorizontal
    case newLayer
    case clearLayer
    case mergeDown
    case toggleAlphaLock
    case fitCanvas

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .flipHorizontal: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .newLayer: return "plus.square.on.square"
        case .clearLayer: return "trash"
        case .mergeDown: return "square.stack.3d.down.right"
        case .toggleAlphaLock: return "checkerboard.rectangle"
        case .fitCanvas: return "arrow.up.left.and.down.right.magnifyingglass"
        }
    }

    public func title(isZH: Bool) -> String {
        switch self {
        case .flipHorizontal: return isZH ? "水平翻转" : "Flip H"
        case .newLayer: return isZH ? "新建图层" : "New Layer"
        case .clearLayer: return isZH ? "清空图层" : "Clear"
        case .mergeDown: return isZH ? "向下合并" : "Merge Down"
        case .toggleAlphaLock: return isZH ? "α 锁定" : "Alpha Lock"
        case .fitCanvas: return isZH ? "适配屏幕" : "Fit Screen"
        }
    }
}

public enum GallerySortOrder: String, CaseIterable, Sendable {
    case dateDescending
    case nameAscending
    case sizeDescending

    public func title(isZH: Bool) -> String {
        switch self {
        case .dateDescending: return isZH ? "按修改时间" : "Newest"
        case .nameAscending: return isZH ? "按名称" : "Name"
        case .sizeDescending: return isZH ? "按分辨率" : "Resolution"
        }
    }
}

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case zhHans
    case en
}

public struct StudioPreferences: Codable, Equatable, Sendable {
    public var applePencilOnly: Bool
    public var quickShapeEnabled: Bool
    public var leftHandedUI: Bool
    public var eyedropperHoldDelay: Float
    public var language: AppLanguage
    public var appearance: InterfaceAppearance
    public var hapticsEnabled: Bool
    public var showBrushCursor: Bool
    public var recordTimelapse: Bool
    public var pinnedBrushSizes: [Float]
    public var pinnedBrushOpacities: [Float]

    public init(
        applePencilOnly: Bool = false,
        quickShapeEnabled: Bool = true,
        leftHandedUI: Bool = false,
        eyedropperHoldDelay: Float = 0.35,
        language: AppLanguage = .system,
        appearance: InterfaceAppearance = .dark,
        hapticsEnabled: Bool = true,
        showBrushCursor: Bool = true,
        recordTimelapse: Bool = true,
        pinnedBrushSizes: [Float] = [],
        pinnedBrushOpacities: [Float] = []
    ) {
        self.applePencilOnly = applePencilOnly
        self.quickShapeEnabled = quickShapeEnabled
        self.leftHandedUI = leftHandedUI
        self.eyedropperHoldDelay = max(0.15, min(1.0, eyedropperHoldDelay))
        self.language = language
        self.appearance = appearance
        self.hapticsEnabled = hapticsEnabled
        self.showBrushCursor = showBrushCursor
        self.recordTimelapse = recordTimelapse
        self.pinnedBrushSizes = pinnedBrushSizes
        self.pinnedBrushOpacities = pinnedBrushOpacities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        applePencilOnly = try c.decodeIfPresent(Bool.self, forKey: .applePencilOnly) ?? false
        quickShapeEnabled = try c.decodeIfPresent(Bool.self, forKey: .quickShapeEnabled) ?? true
        leftHandedUI = try c.decodeIfPresent(Bool.self, forKey: .leftHandedUI) ?? false
        eyedropperHoldDelay = max(0.15, min(1.0, try c.decodeIfPresent(Float.self, forKey: .eyedropperHoldDelay) ?? 0.35))
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        appearance = try c.decodeIfPresent(InterfaceAppearance.self, forKey: .appearance) ?? .dark
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        showBrushCursor = try c.decodeIfPresent(Bool.self, forKey: .showBrushCursor) ?? true
        recordTimelapse = try c.decodeIfPresent(Bool.self, forKey: .recordTimelapse) ?? true
        pinnedBrushSizes = try c.decodeIfPresent([Float].self, forKey: .pinnedBrushSizes) ?? []
        pinnedBrushOpacities = try c.decodeIfPresent([Float].self, forKey: .pinnedBrushOpacities) ?? []
    }
}

public struct LayerTransformState: Equatable, Sendable {
    public var translateX: Float
    public var translateY: Float
    public var scaleX: Float
    public var scaleY: Float
    public var rotationRad: Float
    public var flipHorizontal: Bool
    public var flipVertical: Bool

    public init(
        translateX: Float = 0,
        translateY: Float = 0,
        scaleX: Float = 1,
        scaleY: Float = 1,
        rotationRad: Float = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false
    ) {
        self.translateX = translateX
        self.translateY = translateY
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.rotationRad = rotationRad
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
    }

    public var isIdentity: Bool {
        abs(translateX) < 0.01 &&
        abs(translateY) < 0.01 &&
        abs(scaleX - 1) < 1e-4 &&
        abs(scaleY - 1) < 1e-4 &&
        abs(rotationRad) < 1e-4 &&
        !flipHorizontal &&
        !flipVertical
    }

    public static let identity = LayerTransformState()
}

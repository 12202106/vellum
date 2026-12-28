import Foundation

/// Straight-alpha sRGB color in [0, 1] used across VellumCore.
public struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    public var r: Float
    public var g: Float
    public var b: Float
    public var a: Float

    public init(r: Float, g: Float, b: Float, a: Float = 1.0) {
        self.r = max(0, min(1, r))
        self.g = max(0, min(1, g))
        self.b = max(0, min(1, b))
        self.a = max(0, min(1, a))
    }

    public init(hex: String, alpha: Float = 1.0) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        switch cleaned.count {
        case 3:
            let r = Float((value >> 8) & 0xF) / 15.0
            let g = Float((value >> 4) & 0xF) / 15.0
            let b = Float(value & 0xF) / 15.0
            self.init(r: r, g: g, b: b, a: alpha)
        case 6:
            let r = Float((value >> 16) & 0xFF) / 255.0
            let g = Float((value >> 8) & 0xFF) / 255.0
            let b = Float(value & 0xFF) / 255.0
            self.init(r: r, g: g, b: b, a: alpha)
        case 8:
            let r = Float((value >> 24) & 0xFF) / 255.0
            let g = Float((value >> 16) & 0xFF) / 255.0
            let b = Float((value >> 8) & 0xFF) / 255.0
            let a = Float(value & 0xFF) / 255.0
            self.init(r: r, g: g, b: b, a: a)
        default:
            self.init(r: 0, g: 0, b: 0, a: alpha)
        }
    }

    public init(r8: UInt8, g8: UInt8, b8: UInt8, a8: UInt8 = 255) {
        self.init(
            r: Float(r8) / 255.0,
            g: Float(g8) / 255.0,
            b: Float(b8) / 255.0,
            a: Float(a8) / 255.0
        )
    }

    public var r8: UInt8 { UInt8(max(0, min(255, Int((r * 255.0).rounded())))) }
    public var g8: UInt8 { UInt8(max(0, min(255, Int((g * 255.0).rounded())))) }
    public var b8: UInt8 { UInt8(max(0, min(255, Int((b * 255.0).rounded())))) }
    public var a8: UInt8 { UInt8(max(0, min(255, Int((a * 255.0).rounded())))) }

    public var rgba8Bytes: (UInt8, UInt8, UInt8, UInt8) {
        (r8, g8, b8, a8)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", r8, g8, b8)
    }

    public var hexStringWithAlpha: String {
        String(format: "#%02X%02X%02X%02X", r8, g8, b8, a8)
    }

    public var luminance: Float {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public var premultiplied: RGBAColor {
        RGBAColor(r: r * a, g: g * a, b: b * a, a: a)
    }

    public func lerp(to other: RGBAColor, t: Float) -> RGBAColor {
        let u = max(0, min(1, t))
        return RGBAColor(
            r: r + (other.r - r) * u,
            g: g + (other.g - g) * u,
            b: b + (other.b - b) * u,
            a: a + (other.a - a) * u
        )
    }

    public func distance(to other: RGBAColor) -> Float {
        // Weighted Euclidean RGB + alpha distance normalized to [0, 1].
        let dr = r - other.r
        let dg = g - other.g
        let db = b - other.b
        let da = a - other.a
        let d2 = 0.299 * dr * dr + 0.587 * dg * dg + 0.114 * db * db + 0.5 * da * da
        return sqrt(max(0, d2) / 1.5)
    }

    public var hsb: HSBColor {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        var hue: Float = 0
        if delta > 1e-5 {
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = ((b - r) / delta) + 2
            } else {
                hue = ((r - g) / delta) + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        let sat = maxC > 1e-5 ? (delta / maxC) : 0
        return HSBColor(h: hue, s: sat, b: maxC, a: a)
    }

    public static let black = RGBAColor(r: 0, g: 0, b: 0, a: 1)
    public static let white = RGBAColor(r: 1, g: 1, b: 1, a: 1)
    public static let clear = RGBAColor(r: 0, g: 0, b: 0, a: 0)
    public static let studioBlue = RGBAColor(hex: "#0A84FF")
}

/// Hue-Saturation-Brightness color with h, s, b, a in [0, 1].
public struct HSBColor: Codable, Equatable, Hashable, Sendable {
    public var h: Float
    public var s: Float
    public var b: Float
    public var a: Float

    public init(h: Float, s: Float, b: Float, a: Float = 1.0) {
        var wrappedH = h.truncatingRemainder(dividingBy: 1.0)
        if wrappedH < 0 { wrappedH += 1.0 }
        self.h = wrappedH
        self.s = max(0, min(1, s))
        self.b = max(0, min(1, b))
        self.a = max(0, min(1, a))
    }

    public func shiftedHue(by degrees: Float) -> HSBColor {
        HSBColor(h: h + degrees / 360.0, s: s, b: b, a: a)
    }

    public var rgba: RGBAColor {
        if s <= 1e-5 {
            return RGBAColor(r: b, g: b, b: b, a: a)
        }
        let scaled = h * 6.0
        let sector = Int(floor(scaled)) % 6
        let f = scaled - floor(scaled)
        let p = b * (1 - s)
        let q = b * (1 - s * f)
        let t = b * (1 - s * (1 - f))
        switch sector {
        case 0: return RGBAColor(r: b, g: t, b: p, a: a)
        case 1: return RGBAColor(r: q, g: b, b: p, a: a)
        case 2: return RGBAColor(r: p, g: b, b: t, a: a)
        case 3: return RGBAColor(r: p, g: q, b: b, a: a)
        case 4: return RGBAColor(r: t, g: p, b: b, a: a)
        default: return RGBAColor(r: b, g: p, b: q, a: a)
        }
    }
}

public enum HarmonyMode: String, CaseIterable, Codable, Sendable {
    case complementary
    case splitComplementary
    case analogous
    case triadic
    case tetradic

    public var titleEN: String {
        switch self {
        case .complementary: return "Complementary"
        case .splitComplementary: return "Split Comp."
        case .analogous: return "Analogous"
        case .triadic: return "Triadic"
        case .tetradic: return "Tetradic"
        }
    }

    public var titleZH: String {
        switch self {
        case .complementary: return "互补色"
        case .splitComplementary: return "分裂互补"
        case .analogous: return "邻近色"
        case .triadic: return "三元色"
        case .tetradic: return "四元色"
        }
    }

    public func colors(from base: HSBColor) -> [HSBColor] {
        switch self {
        case .complementary:
            return [base, base.shiftedHue(by: 180)]
        case .splitComplementary:
            return [base, base.shiftedHue(by: 150), base.shiftedHue(by: 210)]
        case .analogous:
            return [base.shiftedHue(by: -30), base, base.shiftedHue(by: 30)]
        case .triadic:
            return [base, base.shiftedHue(by: 120), base.shiftedHue(by: 240)]
        case .tetradic:
            return [
                base,
                base.shiftedHue(by: 90),
                base.shiftedHue(by: 180),
                base.shiftedHue(by: 270),
            ]
        }
    }
}

public struct ColorPalette: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var zhName: String
    public var colors: [RGBAColor]
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        zhName: String,
        colors: [RGBAColor],
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.zhName = zhName
        self.colors = colors
        self.isBuiltIn = isBuiltIn
    }

    public static let builtIn: [ColorPalette] = [
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Studio Essentials",
            zhName: "工作室基础色",
            colors: [
                "#000000", "#1F2329", "#4A515C", "#7C8594", "#B8C0CC", "#FFFFFF",
                "#FF3B30", "#FF6B35", "#FF9F0A", "#FFD60A", "#30D158", "#00C7BE",
                "#32ADE6", "#0A84FF", "#5E5CE6", "#BF5AF2", "#FF375F", "#AC8E68",
                "#8E5A3C", "#5C3A21", "#D4A373", "#FAEDCD", "#264653", "#2A9D8F",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
            name: "Watercolor Pastels",
            zhName: "水彩柔和",
            colors: [
                "#FDE2E4", "#FAD2E1", "#E2ECE9", "#BEE1E6", "#F0EFEB", "#DFE7FD",
                "#CDDAFD", "#FFF1E6", "#F9DCC4", "#FEC89A", "#FFB5A7", "#FCD5CE",
                "#C7CEEA", "#B5EAD7", "#E2F0CB", "#FFDAC1", "#FF9AA2", "#A8DADC",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
            name: "Neon Cyber",
            zhName: "赛博霓虹",
            colors: [
                "#0B0C10", "#1B1F3B", "#2D00F7", "#6A00F4", "#8900F2", "#B100E8",
                "#E500A4", "#F20089", "#FF2E63", "#08D9D6", "#00F5D4", "#00BBF9",
                "#FEE440", "#F15BB5", "#9B5DE5", "#39FF14", "#FF6D00", "#EAEAEA",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!,
            name: "Earth & Ink",
            zhName: "大地与水墨",
            colors: [
                "#1A1817", "#2F2B28", "#4B443E", "#6B6158", "#8F8478", "#C6BDB2",
                "#EAE4DC", "#F5F1EB", "#3A4035", "#556052", "#7C8C77", "#A3B18A",
                "#582F0E", "#7F4F24", "#936639", "#A68A64", "#B6AD90", "#C2C5AA",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000005")!,
            name: "Portrait Skin",
            zhName: "人像肤色",
            colors: [
                "#FCE7D6", "#F7D4B8", "#F1C29E", "#E8AE84", "#DD9669", "#CC8154",
                "#B86B43", "#9F5736", "#844329", "#69311E", "#4E2417", "#361810",
                "#F2B5AE", "#DF8A84", "#C1666B", "#9A4A52", "#E2C3B3", "#B99184",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
        ColorPalette(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000006")!,
            name: "Manga Pop",
            zhName: "漫画波普",
            colors: [
                "#111111", "#FFFFFF", "#E63946", "#F77F00", "#FCBF49", "#EAE2B7",
                "#003049", "#1D3557", "#457B9D", "#A8DADC", "#2A9D8F", "#FF006E",
                "#8338EC", "#3A86FF", "#FB5607", "#FFBE0B", "#06D6A0", "#EF476F",
            ].map { RGBAColor(hex: $0) },
            isBuiltIn: true
        ),
    ]
}

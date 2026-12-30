import Foundation

/// Straight-alpha RGBA8 pixel buffer for CPU ColorDrop flood fill, reference blending, and testing.
public struct RGBA8Buffer: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8] // 4 bytes per pixel: R, G, B, A

    public init(width: Int, height: Int, fill: RGBAColor = .clear) {
        self.width = max(1, width)
        self.height = max(1, height)
        let (r, g, b, a) = fill.rgba8Bytes
        var buf = [UInt8](repeating: 0, count: self.width * self.height * 4)
        if r != 0 || g != 0 || b != 0 || a != 0 {
            var i = 0
            while i < buf.count {
                buf[i] = r
                buf[i + 1] = g
                buf[i + 2] = b
                buf[i + 3] = a
                i += 4
            }
        }
        self.pixels = buf
    }

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4, "Pixel buffer size mismatch")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public func color(atX x: Int, y: Int) -> RGBAColor {
        guard x >= 0, x < width, y >= 0, y < height else { return .clear }
        let idx = (y * width + x) * 4
        return RGBAColor(r8: pixels[idx], g8: pixels[idx + 1], b8: pixels[idx + 2], a8: pixels[idx + 3])
    }

    public mutating func setColor(_ color: RGBAColor, atX x: Int, y: Int) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        let idx = (y * width + x) * 4
        let (r, g, b, a) = color.rgba8Bytes
        pixels[idx] = r
        pixels[idx + 1] = g
        pixels[idx + 2] = b
        pixels[idx + 3] = a
    }

    /// Converts BGRA8 premultiplied buffer (Metal texture format) into straight RGBA8.
    public static func fromPremultipliedBGRA(width: Int, height: Int, bytes: [UInt8]) -> RGBA8Buffer {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        var i = 0
        while i + 3 < bytes.count {
            let b = bytes[i]
            let g = bytes[i + 1]
            let r = bytes[i + 2]
            let a = bytes[i + 3]
            if a == 0 {
                out[i] = 0; out[i + 1] = 0; out[i + 2] = 0; out[i + 3] = 0
            } else if a == 255 {
                out[i] = r; out[i + 1] = g; out[i + 2] = b; out[i + 3] = 255
            } else {
                let inv = 255.0 / Float(a)
                out[i] = UInt8(min(255, Int((Float(r) * inv).rounded())))
                out[i + 1] = UInt8(min(255, Int((Float(g) * inv).rounded())))
                out[i + 2] = UInt8(min(255, Int((Float(b) * inv).rounded())))
                out[i + 3] = a
            }
            i += 4
        }
        return RGBA8Buffer(width: width, height: height, pixels: out)
    }

    /// Converts straight RGBA8 into premultiplied BGRA8 (Metal texture format).
    public func toPremultipliedBGRA() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: pixels.count)
        var i = 0
        while i + 3 < pixels.count {
            let r = Float(pixels[i])
            let g = Float(pixels[i + 1])
            let b = Float(pixels[i + 2])
            let a = Float(pixels[i + 3]) / 255.0
            out[i] = UInt8(min(255, Int((b * a).rounded())))
            out[i + 1] = UInt8(min(255, Int((g * a).rounded())))
            out[i + 2] = UInt8(min(255, Int((r * a).rounded())))
            out[i + 3] = pixels[i + 3]
            i += 4
        }
        return out
    }
}

public enum PixelEngine {
    /// Iterative scanline flood fill supporting Reference Layer boundaries, threshold tolerance,
    /// Selection Mask clipping, and 1px edge bleed to eliminate anti-aliased fringes (Procreate ColorDrop).
    @discardableResult
    public static func floodFill(
        in target: inout RGBA8Buffer,
        referenceBuffer: RGBA8Buffer? = nil,
        seedX: Int,
        seedY: Int,
        fillColor: RGBAColor,
        tolerance: Float,
        selectionMask: [UInt8]? = nil,
        dilateEdge: Bool = true,
        alphaLock: Bool = false
    ) -> Int {
        let w = target.width
        let h = target.height
        guard seedX >= 0, seedX < w, seedY >= 0, seedY < h else { return 0 }
        let sampleBuf = referenceBuffer ?? target
        guard sampleBuf.width == w, sampleBuf.height == h else { return 0 }

        if let mask = selectionMask, mask.count == w * h, mask[seedY * w + seedX] < 128 {
            return 0
        }

        let seedColor = sampleBuf.color(atX: seedX, y: seedY)
        let tol = max(0.0, min(1.0, tolerance))
        // If filling same layer with nearly identical color and very low tolerance, skip work
        if referenceBuffer == nil && seedColor.distance(to: fillColor) < 0.005 && tol < 0.02 {
            return 0
        }

        var visited = [UInt8](repeating: 0, count: w * h)
        var filledMask = [UInt8](repeating: 0, count: w * h)
        var stack: [(Int, Int)] = [(seedX, seedY)]
        stack.reserveCapacity(1024)

        let (fr, fg, fb, fa) = fillColor.rgba8Bytes

        @inline(__always)
        func matches(_ x: Int, _ y: Int) -> Bool {
            let pIdx = y * w + x
            if visited[pIdx] != 0 { return false }
            if let mask = selectionMask, mask.count == w * h, mask[pIdx] < 128 {
                return false
            }
            let c = sampleBuf.color(atX: x, y: y)
            return c.distance(to: seedColor) <= tol + 0.002
        }

        var filledCount = 0
        while let (sx, sy) = stack.popLast() {
            let rowStart = sy * w
            if visited[rowStart + sx] != 0 { continue }
            var lx = sx
            while lx > 0 && matches(lx - 1, sy) {
                lx -= 1
            }
            var rx = sx
            while rx + 1 < w && matches(rx + 1, sy) {
                rx += 1
            }

            var pushAbove = false
            var pushBelow = false
            for x in lx...rx {
                let pIdx = rowStart + x
                visited[pIdx] = 1
                filledMask[pIdx] = 1
                let bIdx = pIdx * 4
                if alphaLock {
                    if target.pixels[bIdx + 3] > 0 {
                        target.pixels[bIdx] = fr
                        target.pixels[bIdx + 1] = fg
                        target.pixels[bIdx + 2] = fb
                    }
                } else {
                    target.pixels[bIdx] = fr
                    target.pixels[bIdx + 1] = fg
                    target.pixels[bIdx + 2] = fb
                    target.pixels[bIdx + 3] = fa
                }
                filledCount += 1

                if sy > 0 {
                    let upMatch = matches(x, sy - 1)
                    if upMatch && !pushAbove {
                        stack.append((x, sy - 1))
                        pushAbove = true
                    } else if !upMatch {
                        pushAbove = false
                    }
                }
                if sy + 1 < h {
                    let downMatch = matches(x, sy + 1)
                    if downMatch && !pushBelow {
                        stack.append((x, sy + 1))
                        pushBelow = true
                    } else if !downMatch {
                        pushBelow = false
                    }
                }
            }
        }

        // Optional 1-pixel edge bleed to cover soft anti-aliased outlines
        if dilateEdge && filledCount > 0 && !alphaLock {
            for y in 0..<h {
                for x in 0..<w {
                    let pIdx = y * w + x
                    if filledMask[pIdx] != 0 { continue }
                    if let mask = selectionMask, mask.count == w * h, mask[pIdx] < 128 { continue }
                    let hasNeighbor =
                        (x > 0 && filledMask[pIdx - 1] != 0) ||
                        (x + 1 < w && filledMask[pIdx + 1] != 0) ||
                        (y > 0 && filledMask[pIdx - w] != 0) ||
                        (y + 1 < h && filledMask[pIdx + w] != 0)
                    if hasNeighbor {
                        let refA = sampleBuf.color(atX: x, y: y).a
                        // Only bleed into semi-transparent or near-boundary pixels (never overwrite solid dark outlines!)
                        if refA < 0.85 {
                            let bIdx = pIdx * 4
                            target.pixels[bIdx] = fr
                            target.pixels[bIdx + 1] = fg
                            target.pixels[bIdx + 2] = fb
                            target.pixels[bIdx + 3] = max(target.pixels[bIdx + 3], fa)
                        }
                    }
                }
            }
        }
        return filledCount
    }

    /// Reference implementation of all 14 blend modes matching `MetalShaders.swift`.
    public static func blend(
        src: RGBAColor,
        dst: RGBAColor,
        mode: BlendMode,
        opacity: Float = 1.0,
        alphaLock: Bool = false,
        clipAlpha: Float? = nil
    ) -> RGBAColor {
        var sa = max(0, min(1, src.a * opacity))
        if let clip = clipAlpha {
            sa *= max(0, min(1, clip))
        }
        let da = max(0, min(1, dst.a))
        if sa <= 1e-6 { return dst }

        let br = blendRGB(
            sr: src.r, sg: src.g, sb: src.b,
            dr: dst.r, dg: dst.g, db: dst.b,
            mode: mode
        )

        if alphaLock {
            // Preserve destination alpha strictly; mix color where destination exists
            let outR = dst.r * (1 - sa) + br.0 * sa
            let outG = dst.g * (1 - sa) + br.1 * sa
            let outB = dst.b * (1 - sa) + br.2 * sa
            return RGBAColor(r: outR, g: outG, b: outB, a: da)
        }

        let outA = sa + da * (1 - sa)
        if outA <= 1e-6 { return .clear }

        // Porter-Duff source-over using blended color in overlap region
        let outR = (src.r * sa * (1 - da) + dst.r * da * (1 - sa) + br.0 * sa * da) / outA
        let outG = (src.g * sa * (1 - da) + dst.g * da * (1 - sa) + br.1 * sa * da) / outA
        let outB = (src.b * sa * (1 - da) + dst.b * da * (1 - sa) + br.2 * sa * da) / outA
        return RGBAColor(r: outR, g: outG, b: outB, a: outA)
    }

    private static func blendRGB(
        sr: Float, sg: Float, sb: Float,
        dr: Float, dg: Float, db: Float,
        mode: BlendMode
    ) -> (Float, Float, Float) {
        func softLight(_ s: Float, _ d: Float) -> Float {
            if s <= 0.5 {
                return d - (1 - 2 * s) * d * (1 - d)
            } else {
                let g = d <= 0.25 ? ((16 * d - 12) * d + 4) * d : sqrt(max(0, d))
                return d + (2 * s - 1) * (g - d)
            }
        }
        func overlay(_ s: Float, _ d: Float) -> Float {
            d < 0.5 ? (2 * s * d) : (1 - 2 * (1 - s) * (1 - d))
        }
        func colorDodge(_ s: Float, _ d: Float) -> Float {
            if s >= 0.999 { return 1 }
            return min(1, d / max(1e-4, 1 - s))
        }
        func colorBurn(_ s: Float, _ d: Float) -> Float {
            if s <= 0.001 { return 0 }
            return 1 - min(1, (1 - d) / max(1e-4, s))
        }

        switch mode {
        case .normal:
            return (sr, sg, sb)
        case .multiply:
            return (sr * dr, sg * dg, sb * db)
        case .screen:
            return (1 - (1 - sr) * (1 - dr), 1 - (1 - sg) * (1 - dg), 1 - (1 - sb) * (1 - db))
        case .overlay:
            return (overlay(sr, dr), overlay(sg, dg), overlay(sb, db))
        case .darken:
            return (min(sr, dr), min(sg, dg), min(sb, db))
        case .lighten:
            return (max(sr, dr), max(sg, dg), max(sb, db))
        case .colorDodge:
            return (colorDodge(sr, dr), colorDodge(sg, dg), colorDodge(sb, db))
        case .colorBurn:
            return (colorBurn(sr, dr), colorBurn(sg, dg), colorBurn(sb, db))
        case .softLight:
            return (softLight(sr, dr), softLight(sg, dg), softLight(sb, db))
        case .hardLight:
            return (overlay(dr, sr), overlay(dg, sg), overlay(db, sb))
        case .difference:
            return (abs(dr - sr), abs(dg - sg), abs(db - sb))
        case .exclusion:
            return (dr + sr - 2 * dr * sr, dg + sg - 2 * dg * sg, db + sb - 2 * db * sb)
        case .hue:
            let sHSB = RGBAColor(r: sr, g: sg, b: sb).hsb
            let dHSB = RGBAColor(r: dr, g: dg, b: db).hsb
            let res = HSBColor(h: sHSB.h, s: dHSB.s, b: dHSB.b).rgba
            return (res.r, res.g, res.b)
        case .saturation:
            let sHSB = RGBAColor(r: sr, g: sg, b: sb).hsb
            let dHSB = RGBAColor(r: dr, g: dg, b: db).hsb
            let res = HSBColor(h: dHSB.h, s: sHSB.s, b: dHSB.b).rgba
            return (res.r, res.g, res.b)
        case .linearBurn:
            return (max(0, dr + sr - 1), max(0, dg + sg - 1), max(0, db + sb - 1))
        case .linearDodge:
            return (min(1, dr + sr), min(1, dg + sg), min(1, db + sb))
        case .color:
            let sHSB = RGBAColor(r: sr, g: sg, b: sb).hsb
            let dLum = 0.2126 * dr + 0.7152 * dg + 0.0722 * db
            let res = HSBColor(h: sHSB.h, s: sHSB.s, b: min(1, max(0, dLum + 0.15))).rgba
            return (res.r, res.g, res.b)
        case .luminosity:
            let sLum = 0.2126 * sr + 0.7152 * sg + 0.0722 * sb
            let dHSB = RGBAColor(r: dr, g: dg, b: db).hsb
            let res = HSBColor(h: dHSB.h, s: dHSB.s, b: min(1, max(0, sLum))).rgba
            return (res.r, res.g, res.b)
        case .subtract:
            return (max(0, dr - sr), max(0, dg - sg), max(0, db - sb))
        case .divide:
            return (
                sr <= 0.001 ? 1.0 : min(1.0, dr / sr),
                sg <= 0.001 ? 1.0 : min(1.0, dg / sg),
                sb <= 0.001 ? 1.0 : min(1.0, db / sb)
            )
        }
    }

    // MARK: - Selection Mask Utilities (Magic Wand, Combine, Feather, Gradient LUT)

    /// Iterative scanline Magic Wand returning an R8 mask (0 or 255) for contiguous matching pixels.
    public static func magicWandMask(
        in buffer: RGBA8Buffer,
        seedX: Int,
        seedY: Int,
        tolerance: Float
    ) -> [UInt8] {
        let w = buffer.width
        let h = buffer.height
        var mask = [UInt8](repeating: 0, count: w * h)
        guard seedX >= 0, seedX < w, seedY >= 0, seedY < h else { return mask }

        let seedColor = buffer.color(atX: seedX, y: seedY)
        let tol = max(0.0, min(1.0, tolerance))
        var visited = [UInt8](repeating: 0, count: w * h)
        var stack: [(Int, Int)] = [(seedX, seedY)]
        stack.reserveCapacity(1024)

        @inline(__always)
        func matches(_ x: Int, _ y: Int) -> Bool {
            let idx = y * w + x
            if visited[idx] != 0 { return false }
            return buffer.color(atX: x, y: y).distance(to: seedColor) <= tol + 0.002
        }

        while let (sx, sy) = stack.popLast() {
            let row = sy * w
            if visited[row + sx] != 0 { continue }
            var lx = sx
            while lx > 0 && matches(lx - 1, sy) { lx -= 1 }
            var rx = sx
            while rx + 1 < w && matches(rx + 1, sy) { rx += 1 }

            var pushUp = false
            var pushDown = false
            for x in lx...rx {
                let idx = row + x
                visited[idx] = 1
                mask[idx] = 255
                if sy > 0 {
                    let m = matches(x, sy - 1)
                    if m && !pushUp { stack.append((x, sy - 1)); pushUp = true }
                    else if !m { pushUp = false }
                }
                if sy + 1 < h {
                    let m = matches(x, sy + 1)
                    if m && !pushDown { stack.append((x, sy + 1)); pushDown = true }
                    else if !m { pushDown = false }
                }
            }
        }
        return mask
    }

    public static func combineMasks(
        existing: [UInt8]?,
        incoming: [UInt8],
        mode: SelectionCombineMode
    ) -> [UInt8] {
        guard let existing, existing.count == incoming.count, mode != .replace else {
            return incoming
        }
        var out = existing
        switch mode {
        case .replace:
            return incoming
        case .add:
            for i in 0..<out.count {
                out[i] = max(out[i], incoming[i])
            }
        case .subtract:
            for i in 0..<out.count {
                out[i] = out[i] > incoming[i] ? (out[i] - incoming[i]) : 0
            }
        }
        return out
    }

    /// Fast separable 2-pass box blur softening R8 selection mask edges.
    public static func featherMask(_ mask: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        let r = max(0, min(32, radius))
        guard r > 0, width > 0, height > 0, mask.count == width * height else { return mask }
        var temp = [UInt8](repeating: 0, count: mask.count)
        var out = [UInt8](repeating: 0, count: mask.count)

        // Horizontal pass with running sum
        for y in 0..<height {
            let row = y * width
            var sum = 0
            var count = 0
            for x in 0...min(r, width - 1) {
                sum += Int(mask[row + x]); count += 1
            }
            for x in 0..<width {
                temp[row + x] = UInt8(sum / max(1, count))
                let addX = x + r + 1
                if addX < width { sum += Int(mask[row + addX]); count += 1 }
                let remX = x - r
                if remX >= 0 { sum -= Int(mask[row + remX]); count -= 1 }
            }
        }
        // Vertical pass with running sum
        for x in 0..<width {
            var sum = 0
            var count = 0
            for y in 0...min(r, height - 1) {
                sum += Int(temp[y * width + x]); count += 1
            }
            for y in 0..<height {
                out[y * width + x] = UInt8(sum / max(1, count))
                let addY = y + r + 1
                if addY < height { sum += Int(temp[addY * width + x]); count += 1 }
                let remY = y - r
                if remY >= 0 { sum -= Int(temp[remY * width + x]); count -= 1 }
            }
        }
        return out
    }

    /// Generates a 256×1 RGBA8 gradient lookup table for GPU Gradient Map shader.
    public static func buildGradientLUT(stops: [RGBAColor]) -> [UInt8] {
        let preset = GradientMapPreset(id: "lut", nameEN: "", nameZH: "", stops: stops)
        var lut = [UInt8](repeating: 255, count: 256 * 4)
        for i in 0..<256 {
            let c = preset.sample(t: Float(i) / 255.0)
            let (r8, g8, b8, a8) = c.rgba8Bytes
            lut[i * 4 + 0] = r8
            lut[i * 4 + 1] = g8
            lut[i * 4 + 2] = b8
            lut[i * 4 + 3] = a8
        }
        return lut
    }
}

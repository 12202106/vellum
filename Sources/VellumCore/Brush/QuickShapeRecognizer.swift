import Foundation

public struct Point2D: Equatable, Hashable, Sendable {
    public var x: Float
    public var y: Float

    public init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }

    public func distance(to other: Point2D) -> Float {
        hypot(other.x - x, other.y - y)
    }
}

public enum RecognizedShape: Equatable, Sendable {
    case line(start: Point2D, end: Point2D)
    case circle(center: Point2D, radius: Float)
    case ellipse(center: Point2D, rx: Float, ry: Float)
    case triangle(vertices: [Point2D])
    case rectangle(vertices: [Point2D])

    public var labelEN: String {
        switch self {
        case .line: return "Line"
        case .circle: return "Circle"
        case .ellipse: return "Ellipse"
        case .triangle: return "Triangle"
        case .rectangle: return "Rectangle"
        }
    }

    public var labelZH: String {
        switch self {
        case .line: return "直线"
        case .circle: return "圆形"
        case .ellipse: return "椭圆"
        case .triangle: return "三角形"
        case .rectangle: return "矩形"
        }
    }

    /// Generates clean interpolated stroke points so the active brush renders the snapped shape natively.
    public func generatePoints(avgForce: Float = 0.72, avgAltitude: Float = .pi / 2.0) -> [StrokePoint] {
        switch self {
        case let .line(start, end):
            let len = start.distance(to: end)
            let steps = max(8, Int(ceil(len / 4.0)))
            return (0...steps).map { i in
                let t = Float(i) / Float(steps)
                return StrokePoint(
                    x: start.x + (end.x - start.x) * t,
                    y: start.y + (end.y - start.y) * t,
                    force: avgForce,
                    altitude: avgAltitude
                )
            }
        case let .circle(center, radius):
            let circ = 2.0 * Float.pi * radius
            let steps = max(36, Int(ceil(circ / 4.0)))
            return (0...steps).map { i in
                let ang = (Float(i) / Float(steps)) * 2.0 * Float.pi
                return StrokePoint(
                    x: center.x + cos(ang) * radius,
                    y: center.y + sin(ang) * radius,
                    force: avgForce,
                    altitude: avgAltitude
                )
            }
        case let .ellipse(center, rx, ry):
            let approxCirc = 2.0 * Float.pi * sqrt((rx * rx + ry * ry) * 0.5)
            let steps = max(40, Int(ceil(approxCirc / 4.0)))
            return (0...steps).map { i in
                let ang = (Float(i) / Float(steps)) * 2.0 * Float.pi
                return StrokePoint(
                    x: center.x + cos(ang) * rx,
                    y: center.y + sin(ang) * ry,
                    force: avgForce,
                    altitude: avgAltitude
                )
            }
        case let .triangle(verts), let .rectangle(verts):
            guard verts.count >= 3 else { return [] }
            var pts: [StrokePoint] = []
            for i in 0..<verts.count {
                let a = verts[i]
                let b = verts[(i + 1) % verts.count]
                let len = a.distance(to: b)
                let steps = max(6, Int(ceil(len / 4.0)))
                for s in 0..<steps {
                    let t = Float(s) / Float(steps)
                    pts.append(StrokePoint(
                        x: a.x + (b.x - a.x) * t,
                        y: a.y + (b.y - a.y) * t,
                        force: avgForce,
                        altitude: avgAltitude
                    ))
                }
            }
            pts.append(StrokePoint(x: verts[0].x, y: verts[0].y, force: avgForce, altitude: avgAltitude))
            return pts
        }
    }
}

/// Procreate-style hold-to-snap QuickShape geometric recognizer.
public enum QuickShapeRecognizer {
    public static func recognize(from rawPoints: [StrokePoint]) -> RecognizedShape? {
        guard rawPoints.count >= 6 else { return nil }
        let pts = rawPoints.map { Point2D(x: $0.x, y: $0.y) }
        guard let first = pts.first, let last = pts.last else { return nil }

        let perimeter = polylineLength(pts)
        guard perimeter > 32 else { return nil }

        // 1. Straight Line test
        let chord = first.distance(to: last)
        if chord > perimeter * 0.80 && chord > 24 {
            let maxDev = pts.map { perpendicularDistance(point: $0, lineStart: first, lineEnd: last) }.max() ?? 0
            if maxDev / chord < 0.085 {
                return .line(start: first, end: last)
            }
        }

        // 2. Closed Shape tests
        let closeDist = first.distance(to: last)
        guard closeDist < perimeter * 0.25 else { return nil }

        var minX = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude
        var maxY = -Float.greatestFiniteMagnitude
        for p in pts {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        let width = maxX - minX
        let height = maxY - minY
        guard width > 18 && height > 18 else { return nil }

        let center = Point2D(x: (minX + maxX) * 0.5, y: (minY + maxY) * 0.5)
        let rx = width * 0.5
        let ry = height * 0.5

        // Compute normalized radial residuals for ellipse & circle
        let ellipseResiduals = pts.map { p -> Float in
            let nx = (p.x - center.x) / max(1e-4, rx)
            let ny = (p.y - center.y) / max(1e-4, ry)
            return abs(hypot(nx, ny) - 1.0)
        }
        let ellipseRMS = sqrt(ellipseResiduals.reduce(0) { $0 + $1 * $1 } / Float(ellipseResiduals.count))

        // Polygon corner simplification via Douglas-Peucker
        let simplified = simplifyClosedPolygon(pts, epsilon: perimeter * 0.055)

        // Circle check (aspect ratio near 1 and low radial error)
        let aspect = min(rx, ry) / max(rx, ry)
        if aspect > 0.80 && ellipseRMS < 0.11 {
            let avgR = (rx + ry) * 0.5
            return .circle(center: center, radius: avgR)
        }

        // Check if corners strongly match triangle / rectangle before falling back to ellipse
        if simplified.count == 3 {
            let polyErr = polygonFitError(pts: pts, vertices: simplified) / max(width, height)
            if polyErr < 0.075 {
                return .triangle(vertices: simplified)
            }
        } else if simplified.count == 4 {
            let polyErr = polygonFitError(pts: pts, vertices: simplified) / max(width, height)
            if polyErr < 0.068 {
                let rect = axisAlignedIfClose(simplified, minX: minX, maxX: maxX, minY: minY, maxY: maxY)
                return .rectangle(vertices: rect)
            }
        }

        // Ellipse fallback if curve fits smoothly
        if ellipseRMS < 0.135 {
            return .ellipse(center: center, rx: rx, ry: ry)
        }

        // Reject arbitrary squiggles
        return nil
    }

    // MARK: - Geometry helpers

    private static func polylineLength(_ pts: [Point2D]) -> Float {
        var total: Float = 0
        for i in 1..<pts.count {
            total += pts[i - 1].distance(to: pts[i])
        }
        return total
    }

    private static func perpendicularDistance(point p: Point2D, lineStart a: Point2D, lineEnd b: Point2D) -> Float {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = hypot(dx, dy)
        if len < 1e-5 { return p.distance(to: a) }
        return abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / len
    }

    private static func douglasPeucker(_ pts: [Point2D], epsilon: Float) -> [Point2D] {
        guard pts.count > 2 else { return pts }
        var maxDist: Float = 0
        var index = 0
        for i in 1..<(pts.count - 1) {
            let d = perpendicularDistance(point: pts[i], lineStart: pts.first!, lineEnd: pts.last!)
            if d > maxDist {
                maxDist = d
                index = i
            }
        }
        if maxDist > epsilon {
            let left = douglasPeucker(Array(pts[0...index]), epsilon: epsilon)
            let right = douglasPeucker(Array(pts[index..<pts.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        } else {
            return [pts.first!, pts.last!]
        }
    }

    private static func simplifyClosedPolygon(_ pts: [Point2D], epsilon: Float) -> [Point2D] {
        guard pts.count >= 4 else { return pts }
        // Split at farthest point from start for stable closed simplification
        let start = pts[0]
        var farIdx = 0
        var farDist: Float = -1
        for i in 1..<pts.count {
            let d = start.distance(to: pts[i])
            if d > farDist {
                farDist = d
                farIdx = i
            }
        }
        let firstHalf = douglasPeucker(Array(pts[0...farIdx]), epsilon: epsilon)
        let secondHalf = douglasPeucker(Array(pts[farIdx..<pts.count]) + [start], epsilon: epsilon)
        var verts = Array(firstHalf.dropLast()) + Array(secondHalf.dropLast())

        // Merge vertices that are very close together (noise near stroke closure)
        let minEdge = epsilon * 1.15
        var changed = true
        while changed && verts.count > 3 {
            changed = false
            for i in 0..<verts.count {
                let next = (i + 1) % verts.count
                if verts[i].distance(to: verts[next]) < minEdge {
                    verts.remove(at: next)
                    changed = true
                    break
                }
            }
        }
        return verts
    }

    private static func polygonFitError(pts: [Point2D], vertices: [Point2D]) -> Float {
        guard vertices.count >= 3 else { return .greatestFiniteMagnitude }
        var sumSq: Float = 0
        for p in pts {
            var best: Float = .greatestFiniteMagnitude
            for i in 0..<vertices.count {
                let a = vertices[i]
                let b = vertices[(i + 1) % vertices.count]
                let d = distanceToSegment(point: p, a: a, b: b)
                if d < best { best = d }
            }
            sumSq += best * best
        }
        return sqrt(sumSq / Float(pts.count))
    }

    private static func distanceToSegment(point p: Point2D, a: Point2D, b: Point2D) -> Float {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 1e-6 { return p.distance(to: a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    private static func axisAlignedIfClose(
        _ verts: [Point2D],
        minX: Float, maxX: Float, minY: Float, maxY: Float
    ) -> [Point2D] {
        // Snap nearly axis-aligned rectangles cleanly to 90° corners.
        let corners = [
            Point2D(x: minX, y: minY),
            Point2D(x: maxX, y: minY),
            Point2D(x: maxX, y: maxY),
            Point2D(x: minX, y: maxY),
        ]
        let diag = hypot(maxX - minX, maxY - minY)
        let allNear = verts.allSatisfy { v in
            corners.map { $0.distance(to: v) }.min()! < diag * 0.14
        }
        return allNear ? corners : verts
    }
}

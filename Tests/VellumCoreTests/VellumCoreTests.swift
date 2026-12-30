import Foundation
import XCTest
@testable import VellumCore

final class VellumCoreTests: XCTestCase {
    // MARK: - GPU Struct Alignment

    func testBrushStampGPUMemoryLayout() {
        XCTAssertEqual(MemoryLayout<BrushStampGPU>.stride, 96, "BrushStampGPU must match MSL 6x float4 (96 bytes)")
        XCTAssertEqual(MemoryLayout<BrushStampGPU>.alignment, 16, "BrushStampGPU must be 16-byte aligned")
    }

    // MARK: - Color Models

    func testRGBHexAndHSBRoundTrip() {
        let samples = ["#FF3B30", "#0A84FF", "#30D158", "#FFD60A", "#BF5AF2", "#FFFFFF", "#000000", "#7C8594"]
        for hex in samples {
            let color = RGBAColor(hex: hex)
            XCTAssertEqual(color.hexString, hex)
            let reconstructed = color.hsb.rgba
            XCTAssertEqual(color.r, reconstructed.r, accuracy: 0.01)
            XCTAssertEqual(color.g, reconstructed.g, accuracy: 0.01)
            XCTAssertEqual(color.b, reconstructed.b, accuracy: 0.01)
        }
    }

    func testColorHarmonyModes() {
        let base = HSBColor(h: 0.0, s: 0.85, b: 0.90)
        XCTAssertEqual(HarmonyMode.complementary.colors(from: base).count, 2)
        XCTAssertEqual(HarmonyMode.complementary.colors(from: base)[1].h, 0.5, accuracy: 0.001)
        XCTAssertEqual(HarmonyMode.splitComplementary.colors(from: base).count, 3)
        XCTAssertEqual(HarmonyMode.analogous.colors(from: base).count, 3)
        XCTAssertEqual(HarmonyMode.triadic.colors(from: base).count, 3)
        XCTAssertEqual(HarmonyMode.tetradic.colors(from: base).count, 4)
        XCTAssertGreaterThanOrEqual(ColorPalette.builtIn.count, 6)
    }

    // MARK: - Brush Library

    func testBuiltInBrushLibraryCompleteness() {
        let presets = BrushLibrary.builtInPresets
        XCTAssertGreaterThanOrEqual(presets.count, 20)
        for cat in BrushCategory.allCases {
            XCTAssertFalse(BrushLibrary.presets(in: cat).isEmpty, "Category \(cat) must not be empty")
        }
        let ids = Set(presets.map { $0.id })
        XCTAssertEqual(ids.count, presets.count, "Brush IDs must be unique")
        for p in presets {
            XCTAssertGreaterThan(p.spacing, 0)
            XCTAssertGreaterThan(p.maxSizePx, p.minSizePx)
            XCTAssertGreaterThanOrEqual(p.diameterPx(for: 1.0), p.diameterPx(for: 0.0))
        }
    }

    // MARK: - Stroke Interpolator & Symmetry

    func testStrokeInterpolatorSpacingAndPressure() {
        let preset = BrushLibrary.preset(withId: "ink.studio_pen")!
        let interp = StrokeInterpolator(
            preset: preset,
            normalizedSize: 0.4,
            normalizedOpacity: 1.0,
            color: RGBAColor(hex: "#FF0000"),
            canvasWidth: 1024,
            canvasHeight: 1024
        )
        var stamps = interp.begin(at: StrokePoint(x: 100, y: 100, force: 0.2))
        stamps += interp.append(StrokePoint(x: 200, y: 100, force: 0.6))
        stamps += interp.append(StrokePoint(x: 300, y: 100, force: 1.0))
        stamps += interp.finish()

        XCTAssertGreaterThan(stamps.count, 10)
        let firstR = stamps.first!.radiusPx
        let maxR = stamps.map { $0.radiusPx }.max()!
        XCTAssertGreaterThan(maxR, firstR, "Higher pressure should produce larger radius")
    }

    func testStrokeInterpolatorTiltShadingWidensStroke() {
        let preset = BrushLibrary.preset(withId: "sketch.6b_pencil")!
        let upright = StrokeInterpolator(
            preset: preset, normalizedSize: 0.5, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000
        )
        let tilted = StrokeInterpolator(
            preset: preset, normalizedSize: 0.5, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000
        )
        let sUp = upright.begin(at: StrokePoint(x: 500, y: 500, force: 0.7, altitude: .pi * 0.5))
        let sTilt = tilted.begin(at: StrokePoint(x: 500, y: 500, force: 0.7, altitude: 0.2))
        XCTAssertGreaterThan(sTilt[0].radiusPx, sUp[0].radiusPx * 1.4)
    }

    func testSymmetryExpansion() {
        let preset = BrushLibrary.preset(withId: "cal.monoline")!

        let hGuide = DrawingGuideSettings(isEnabled: true, type: .horizontalSymmetry)
        let hInterp = StrokeInterpolator(
            preset: preset, normalizedSize: 0.3, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000, guide: hGuide
        )
        let hs = hInterp.begin(at: StrokePoint(x: 200, y: 300))
        XCTAssertEqual(hs.count, 2)
        XCTAssertEqual(hs[1].x, 800, accuracy: 0.01)
        XCTAssertEqual(hs[1].y, 300, accuracy: 0.01)

        let qGuide = DrawingGuideSettings(isEnabled: true, type: .quadrantSymmetry)
        let qInterp = StrokeInterpolator(
            preset: preset, normalizedSize: 0.3, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000, guide: qGuide
        )
        XCTAssertEqual(qInterp.begin(at: StrokePoint(x: 200, y: 300)).count, 4)

        let rGuide = DrawingGuideSettings(isEnabled: true, type: .radialSymmetry, radialSegments: 6)
        let rInterp = StrokeInterpolator(
            preset: preset, normalizedSize: 0.3, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000, guide: rGuide
        )
        XCTAssertEqual(rInterp.begin(at: StrokePoint(x: 700, y: 500)).count, 6)
    }

    // MARK: - QuickShape Recognizer

    func testQuickShapeDetectsLine() {
        let pts = (0...20).map { i -> StrokePoint in
            let t = Float(i) / 20.0
            let wobble = sin(t * 9.0) * 1.5
            return StrokePoint(x: 100 + t * 400, y: 150 + t * 120 + wobble)
        }
        guard case .line = QuickShapeRecognizer.recognize(from: pts) else {
            return XCTFail("Expected straight line detection")
        }
    }

    func testQuickShapeDetectsCircle() {
        let pts = (0...40).map { i -> StrokePoint in
            let ang = (Float(i) / 40.0) * 2.0 * .pi
            let r: Float = 120 + sin(Float(i) * 2.1) * 3.0
            return StrokePoint(x: 300 + cos(ang) * r, y: 300 + sin(ang) * r)
        }
        guard case let .circle(center, radius) = QuickShapeRecognizer.recognize(from: pts) else {
            return XCTFail("Expected circle detection")
        }
        XCTAssertEqual(center.x, 300, accuracy: 8)
        XCTAssertEqual(center.y, 300, accuracy: 8)
        XCTAssertEqual(radius, 120, accuracy: 8)
    }

    func testQuickShapeDetectsRectangle() {
        var pts: [StrokePoint] = []
        let corners: [(Float, Float)] = [(100, 100), (400, 100), (400, 300), (100, 300), (102, 102)]
        for i in 0..<(corners.count - 1) {
            let a = corners[i]
            let b = corners[i + 1]
            for s in 0..<10 {
                let t = Float(s) / 10.0
                pts.append(StrokePoint(x: a.0 + (b.0 - a.0) * t, y: a.1 + (b.1 - a.1) * t))
            }
        }
        guard case let .rectangle(verts) = QuickShapeRecognizer.recognize(from: pts) else {
            return XCTFail("Expected rectangle detection")
        }
        XCTAssertEqual(verts.count, 4)
    }

    func testQuickShapeDetectsTriangle() {
        var pts: [StrokePoint] = []
        let corners: [(Float, Float)] = [(200, 80), (360, 320), (40, 320), (202, 82)]
        for i in 0..<(corners.count - 1) {
            let a = corners[i]
            let b = corners[i + 1]
            for s in 0..<12 {
                let t = Float(s) / 12.0
                pts.append(StrokePoint(x: a.0 + (b.0 - a.0) * t, y: a.1 + (b.1 - a.1) * t))
            }
        }
        guard case let .triangle(verts) = QuickShapeRecognizer.recognize(from: pts) else {
            return XCTFail("Expected triangle detection")
        }
        XCTAssertEqual(verts.count, 3)
    }

    func testQuickShapeRejectsSquiggle() {
        let pts = (0...40).map { i -> StrokePoint in
            let t = Float(i)
            return StrokePoint(x: 50 + t * 10, y: 200 + sin(t * 0.9) * 80)
        }
        XCTAssertNil(QuickShapeRecognizer.recognize(from: pts))
    }

    // MARK: - PixelEngine (ColorDrop & Blend Modes)

    func testColorDropFloodFillInsideClosedBoxAndReferenceLayer() {
        let w = 24, h = 24
        var outline = RGBA8Buffer(width: w, height: h, fill: .clear)
        // Draw solid black box border from (4,4) to (19,19)
        for x in 4...19 {
            outline.setColor(.black, atX: x, y: 4)
            outline.setColor(.black, atX: x, y: 19)
        }
        for y in 4...19 {
            outline.setColor(.black, atX: 4, y: y)
            outline.setColor(.black, atX: 19, y: y)
        }

        // Fill on a separate paint layer using outline as Reference Layer!
        var paintLayer = RGBA8Buffer(width: w, height: h, fill: .clear)
        let red = RGBAColor(r: 1, g: 0, b: 0, a: 1)
        let count = PixelEngine.floodFill(
            in: &paintLayer,
            referenceBuffer: outline,
            seedX: 12, seedY: 12,
            fillColor: red,
            tolerance: 0.1,
            dilateEdge: false
        )
        XCTAssertEqual(count, 14 * 14) // Interior 5...18 x 5...18
        XCTAssertEqual(paintLayer.color(atX: 12, y: 12).r8, 255)
        XCTAssertEqual(paintLayer.color(atX: 1, y: 1).a8, 0, "Outside the box must stay transparent")
    }

    func testBlendModesAndAlphaLock() {
        let dst = RGBAColor(r: 0.8, g: 0.4, b: 0.2, a: 1.0)
        let src = RGBAColor(r: 0.5, g: 0.5, b: 1.0, a: 1.0)

        let mult = PixelEngine.blend(src: src, dst: dst, mode: .multiply)
        XCTAssertEqual(mult.r, 0.4, accuracy: 0.01)
        XCTAssertEqual(mult.g, 0.2, accuracy: 0.01)
        XCTAssertEqual(mult.b, 0.2, accuracy: 0.01)

        let diff = PixelEngine.blend(src: src, dst: dst, mode: .difference)
        XCTAssertEqual(diff.r, 0.3, accuracy: 0.01)
        XCTAssertEqual(diff.g, 0.1, accuracy: 0.01)
        XCTAssertEqual(diff.b, 0.8, accuracy: 0.01)

        let transparent = RGBAColor.clear
        let locked = PixelEngine.blend(src: src, dst: transparent, mode: .normal, alphaLock: true)
        XCTAssertEqual(locked.a, 0.0, accuracy: 0.001)

        let clipped = PixelEngine.blend(src: src, dst: transparent, mode: .normal, clipAlpha: 0.0)
        XCTAssertEqual(clipped.a, 0.0, accuracy: 0.001)
    }

    // MARK: - UndoStack

    func testUndoStackPushUndoRedoAndBudgetEviction() {
        let stack = UndoStack(maxSteps: 3, maxBytes: 1000)
        let lid = UUID()
        func rec(_ byteCount: Int) -> UndoRecord {
            .layerPixels(
                layerId: lid,
                before: Data(repeating: 1, count: byteCount),
                after: Data(repeating: 2, count: byteCount),
                dirtyRect: DirtyRect(x: 0, y: 0, width: 10, height: 10)
            )
        }
        stack.push(rec(100))
        stack.push(rec(100))
        stack.push(rec(100))
        stack.push(rec(100))
        XCTAssertEqual(stack.undoCount, 3, "Max steps cap should evict oldest entry")

        XCTAssertNotNil(stack.undo())
        XCTAssertEqual(stack.undoCount, 2)
        XCTAssertEqual(stack.redoCount, 1)

        // New push clears redo branch
        stack.push(rec(100))
        XCTAssertEqual(stack.redoCount, 0)
        XCTAssertEqual(stack.undoCount, 3)
    }

    // MARK: - ProjectStorage

    func testProjectStorageCRUD() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VellumTest_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let storage = ProjectStorage(baseDirectory: tmp)
        let created = try storage.createArtwork(title: "Sunset", spec: CanvasSpec(width: 1024, height: 768))
        try storage.saveLayerData(Data([1, 2, 3, 4]), artworkId: created.id, layerId: created.layers[0].id)

        XCTAssertEqual(storage.listArtworks().count, 1)
        XCTAssertEqual(storage.loadLayerData(artworkId: created.id, layerId: created.layers[0].id), Data([1, 2, 3, 4]))

        let renamed = try storage.renameArtwork(id: created.id, newTitle: "Midnight")
        XCTAssertEqual(renamed.title, "Midnight")

        let dup = try storage.duplicateArtwork(id: created.id)
        XCTAssertNotEqual(dup.id, created.id)
        XCTAssertEqual(storage.listArtworks().count, 2)

        try storage.deleteArtwork(id: created.id)
        XCTAssertEqual(storage.listArtworks().count, 1)
    }

    // MARK: - Upgraded Brush Studio Dynamics

    func testPressureCurveEvaluationAndMonotonicity() {
        XCTAssertEqual(PressureCurve.linear.evaluate(0.0), 0.0, accuracy: 0.001)
        XCTAssertEqual(PressureCurve.linear.evaluate(0.5), 0.5, accuracy: 0.01)
        XCTAssertEqual(PressureCurve.linear.evaluate(1.0), 1.0, accuracy: 0.001)

        // Soft touch amplifies light pressure
        XCTAssertGreaterThan(PressureCurve.softTouch.evaluate(0.3), 0.45)
        // Firm touch dampens light pressure
        XCTAssertLessThan(PressureCurve.firmTouch.evaluate(0.3), 0.2)

        // Verify monotone non-decreasing across all presets
        for curve in [PressureCurve.linear, .softTouch, .firmTouch, .sCurve] {
            var prev: Float = -0.01
            for i in 0...40 {
                let y = curve.evaluate(Float(i) / 40.0)
                XCTAssertGreaterThanOrEqual(y, prev - 0.001)
                prev = y
            }
        }
    }

    func testColorDynamicsSecondaryMixAndHueJitter() {
        var preset = BrushLibrary.preset(withId: "paint.round_brush")!
        preset.secondaryColorMix = 1.0
        preset.hueJitter = 0.0
        preset.saturationJitter = 0.0
        preset.brightnessJitter = 0.0
        let interp = StrokeInterpolator(
            preset: preset,
            normalizedSize: 0.4,
            normalizedOpacity: 1.0,
            color: RGBAColor(r: 1, g: 0, b: 0),
            secondaryColor: RGBAColor(r: 0, g: 0, b: 1),
            canvasWidth: 1000,
            canvasHeight: 1000
        )
        let stamps = interp.begin(at: StrokePoint(x: 100, y: 100, force: 0.8))
        XCTAssertGreaterThan(stamps[0].color.b, 0.9, "secondaryColorMix = 1 should shift toward secondary color")
        XCTAssertLessThan(stamps[0].color.r, 0.1)

        preset.secondaryColorMix = 0.0
        preset.hueJitter = 0.6
        let jInterp = StrokeInterpolator(
            preset: preset,
            normalizedSize: 0.4,
            normalizedOpacity: 1.0,
            color: RGBAColor(hex: "#FF3B30"),
            canvasWidth: 1000,
            canvasHeight: 1000
        )
        var colors: [RGBAColor] = []
        colors += jInterp.begin(at: StrokePoint(x: 100, y: 100)).map { $0.color }
        colors += jInterp.append(StrokePoint(x: 300, y: 100)).map { $0.color }
        let uniqueHex = Set(colors.map { $0.hexString })
        XCTAssertGreaterThan(uniqueHex.count, 2, "hueJitter should produce varied hues along stroke")
    }

    func testFallOffDistanceDecay() {
        var preset = BrushLibrary.preset(withId: "cal.monoline")!
        preset.fallOff = 0.92 // Short stroke decay
        let interp = StrokeInterpolator(
            preset: preset,
            normalizedSize: 0.4,
            normalizedOpacity: 1.0,
            color: .black,
            canvasWidth: 2000,
            canvasHeight: 2000
        )
        let pts = (0...60).map { i in
            StrokePoint(x: Float(i) * 15.0, y: 200, force: 0.8, timestamp: Double(i) * 0.016)
        }
        let stamps = interp.generateStamps(for: pts, applySymmetry: false)
        XCTAssertGreaterThan(stamps.count, 5)
        XCTAssertGreaterThan(stamps.first!.color.a, stamps.last!.color.a, "Stroke opacity should decay with fallOff")
    }

    func testVelocityDynamicsAndMultiStampCluster() {
        var preset = BrushLibrary.preset(withId: "ink.studio_pen")!
        preset.velocitySize = -0.8 // Fast strokes get thinner
        preset.stampCount = 3
        preset.stampCountJitter = 0.0
        preset.taperStart = 0.0
        preset.taperEnd = 0.0
        let slow = StrokeInterpolator(
            preset: preset, normalizedSize: 0.5, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000
        )
        let fast = StrokeInterpolator(
            preset: preset, normalizedSize: 0.5, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000
        )
        let beginStamps = slow.begin(at: StrokePoint(x: 100, y: 100, force: 0.7, timestamp: 0))
        XCTAssertEqual(beginStamps.count, 3, "stampCount = 3 should emit 3 stamps per step")

        let slowPts = (0...10).map { i in StrokePoint(x: Float(i) * 20, y: 100, force: 0.7, timestamp: Double(i) * 0.25) }
        let fastPts = (0...10).map { i in StrokePoint(x: Float(i) * 20, y: 100, force: 0.7, timestamp: Double(i) * 0.01) }
        let sAvg = slow.generateStamps(for: slowPts).map { $0.radiusPx }.reduce(0, +) / Float(max(1, slow.generateStamps(for: slowPts).count))
        let fAvg = fast.generateStamps(for: fastPts).map { $0.radiusPx }.reduce(0, +) / Float(max(1, fast.generateStamps(for: fastPts).count))
        XCTAssertGreaterThan(sAvg, fAvg, "Negative velocitySize should thin faster strokes")
    }

    func testBrushPresetBackwardsCompatibleDecoding() throws {
        // Minimal legacy JSON missing all newly added fields
        let legacyJSON = """
        {
          "id": "custom.legacy",
          "name": "Legacy Brush",
          "category": "inking",
          "tipShape": 0
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(BrushPreset.self, from: legacyJSON)
        XCTAssertEqual(decoded.id, "custom.legacy")
        XCTAssertEqual(decoded.stampCount, 1)
        XCTAssertEqual(decoded.grainPattern, .auto)
        XCTAssertEqual(decoded.pressureCurve, .linear)
        XCTAssertEqual(decoded.flow, 1.0, accuracy: 0.001)
    }

    // MARK: - Expanded Studio-Wide Features

    func testAll18BlendModes() {
        XCTAssertEqual(BlendMode.allCases.count, 20)
        let dst = RGBAColor(r: 0.4, g: 0.4, b: 0.4, a: 1.0)
        let src = RGBAColor(r: 0.8, g: 0.3, b: 0.5, a: 1.0)

        let linBurn = PixelEngine.blend(src: src, dst: dst, mode: .linearBurn)
        XCTAssertEqual(linBurn.r, 0.2, accuracy: 0.01)
        XCTAssertEqual(linBurn.g, 0.0, accuracy: 0.01)

        let linDodge = PixelEngine.blend(src: src, dst: dst, mode: .linearDodge)
        XCTAssertEqual(linDodge.r, 1.0, accuracy: 0.01)
        XCTAssertEqual(linDodge.g, 0.7, accuracy: 0.01)

        let colorBlend = PixelEngine.blend(src: src, dst: dst, mode: .color)
        XCTAssertEqual(colorBlend.a, 1.0, accuracy: 0.001)

        let lumBlend = PixelEngine.blend(src: src, dst: dst, mode: .luminosity)
        XCTAssertEqual(lumBlend.a, 1.0, accuracy: 0.001)
    }

    func testMagicWandCombineFeatherAndGradientLUT() {
        var buf = RGBA8Buffer(width: 16, height: 16, fill: .white)
        // Paint a solid red square in [4...10, 4...10]
        for y in 4...10 {
            for x in 4...10 {
                buf.setColor(RGBAColor(r: 1, g: 0, b: 0), atX: x, y: y)
            }
        }
        let wand = PixelEngine.magicWandMask(in: buf, seedX: 7, seedY: 7, tolerance: 0.1)
        XCTAssertEqual(wand[7 * 16 + 7], 255)
        XCTAssertEqual(wand[1 * 16 + 1], 0)

        let extra = PixelEngine.magicWandMask(in: buf, seedX: 0, seedY: 0, tolerance: 0.1)
        let added = PixelEngine.combineMasks(existing: wand, incoming: extra, mode: .add)
        XCTAssertEqual(added[7 * 16 + 7], 255)
        XCTAssertEqual(added[0], 255)

        let subtracted = PixelEngine.combineMasks(existing: added, incoming: wand, mode: .subtract)
        XCTAssertEqual(subtracted[7 * 16 + 7], 0)
        XCTAssertEqual(subtracted[0], 255)

        let feathered = PixelEngine.featherMask(wand, width: 16, height: 16, radius: 2)
        XCTAssertGreaterThan(feathered[3 * 16 + 7], 0)
        XCTAssertLessThan(feathered[3 * 16 + 7], 255)

        let lut = PixelEngine.buildGradientLUT(stops: GradientMapPreset.defaults[0].stops)
        XCTAssertEqual(lut.count, 256 * 4)
    }

    func testCurvesLUTAndPerspectiveGuideSnapping() {
        var params = ColorAdjustmentParams()
        params.masterCurve = .softTouch
        let lut = params.buildRGBA8LUT()
        XCTAssertEqual(lut.count, 256 * 4)
        // SoftTouch boosts mid-tones above linear
        XCTAssertGreaterThan(lut[128 * 4], 128)

        let preset = BrushLibrary.preset(withId: "cal.monoline")!
        let pGuide = DrawingGuideSettings(
            isEnabled: true,
            type: .perspective1Pt,
            assistedDrawing: true,
            vanishingPoint1X: 0.5,
            vanishingPoint1Y: 0.5
        )
        let interp = StrokeInterpolator(
            preset: preset, normalizedSize: 0.3, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000, guide: pGuide
        )
        _ = interp.begin(at: StrokePoint(x: 200, y: 200))
        let snapped = interp.append(StrokePoint(x: 350, y: 345))
        XCTAssertFalse(snapped.isEmpty)
        // Snapped diagonal toward VP (500, 500) keeps x ≈ y
        XCTAssertEqual(snapped.last!.x, snapped.last!.y, accuracy: 8.0)
    }

    // MARK: - v0.2.0 Tests (20 Blend Modes, Groups, Masks, Appearance, Bezier & Predict)

    func testTwentyBlendModesAndCategories() {
        XCTAssertEqual(BlendMode.allCases.count, 20)
        var seen = Set<BlendMode>()
        for cat in BlendModeCategory.allCases {
            let modes = BlendMode.modes(in: cat)
            XCTAssertFalse(modes.isEmpty, "Category \(cat) must have modes")
            for m in modes {
                XCTAssertEqual(m.category, cat)
                seen.insert(m)
            }
        }
        XCTAssertEqual(seen.count, 20)

        let dst = RGBAColor(r: 0.8, g: 0.6, b: 0.4, a: 1.0)
        let src = RGBAColor(r: 0.3, g: 0.2, b: 0.5, a: 1.0)

        let sub = PixelEngine.blend(src: src, dst: dst, mode: .subtract)
        XCTAssertEqual(sub.r, 0.5, accuracy: 0.01)
        XCTAssertEqual(sub.g, 0.4, accuracy: 0.01)
        XCTAssertEqual(sub.b, 0.0, accuracy: 0.01)

        let div = PixelEngine.blend(src: src, dst: dst, mode: .divide)
        XCTAssertEqual(div.r, 1.0, accuracy: 0.01)
        XCTAssertEqual(div.g, 1.0, accuracy: 0.01)
        XCTAssertEqual(div.b, 0.8, accuracy: 0.01)
    }

    func testLayerMaskGroupAndAppearanceCodableBackwardsCompatibility() throws {
        // Legacy LayerMetadata JSON without v0.2.0 keys must decode cleanly
        let legacyLayerJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Layer 1",
          "isVisible": true,
          "opacity": 0.9,
          "blendMode": 0,
          "isAlphaLocked": false,
          "isClippingMask": false,
          "isReference": false,
          "isLocked": false
        }
        """.data(using: .utf8)!
        let decodedLayer = try JSONDecoder().decode(LayerMetadata.self, from: legacyLayerJSON)
        XCTAssertFalse(decodedLayer.hasMask)
        XCTAssertTrue(decodedLayer.maskEnabled)
        XCTAssertFalse(decodedLayer.isDrawingAssisted)
        XCTAssertNil(decodedLayer.groupId)

        // Legacy StudioPreferences JSON without appearance must default to .dark
        let legacyPrefsJSON = "{}".data(using: .utf8)!
        let decodedPrefs = try JSONDecoder().decode(StudioPreferences.self, from: legacyPrefsJSON)
        XCTAssertEqual(decodedPrefs.appearance, .dark)

        // Round-trip new LayerGroup & Mask fields
        let grp = LayerGroup(name: "Sketch Group", isVisible: true, isExpanded: false, opacity: 0.75, isLocked: true)
        var layer = LayerMetadata(name: "Ink")
        layer.hasMask = true
        layer.maskEnabled = false
        layer.isDrawingAssisted = true
        layer.groupId = grp.id

        let encoded = try JSONEncoder().encode(CanvasManifest(
            id: UUID(), title: "Test", spec: CanvasSpec(width: 512, height: 512),
            layers: [layer], groups: [grp]
        ))
        let decodedManifest = try JSONDecoder().decode(CanvasManifest.self, from: encoded)
        XCTAssertEqual(decodedManifest.groups.count, 1)
        XCTAssertEqual(decodedManifest.groups[0].name, "Sketch Group")
        XCTAssertEqual(decodedManifest.groups[0].opacity, 0.75, accuracy: 0.001)
        XCTAssertFalse(decodedManifest.groups[0].isExpanded)
        XCTAssertTrue(decodedManifest.layers[0].hasMask)
        XCTAssertFalse(decodedManifest.layers[0].maskEnabled)
        XCTAssertTrue(decodedManifest.layers[0].isDrawingAssisted)
        XCTAssertEqual(decodedManifest.layers[0].groupId, grp.id)
    }

    func testStrokeInterpolatorBezierAndPredictNonMutating() {
        let preset = BrushLibrary.preset(withId: "cal.monoline")!
        let interp = StrokeInterpolator(
            preset: preset, normalizedSize: 0.3, normalizedOpacity: 1.0,
            color: .black, canvasWidth: 1000, canvasHeight: 1000
        )
        _ = interp.begin(at: StrokePoint(x: 100, y: 100))
        _ = interp.append(StrokePoint(x: 140, y: 120))
        let rawCountBefore = interp.rawPoints.count

        let predicted = interp.predictStamps(for: [
            StrokePoint(x: 180, y: 160),
            StrokePoint(x: 220, y: 200),
        ])
        XCTAssertFalse(predicted.isEmpty, "Predicted stamps should be generated for transient ink")
        XCTAssertEqual(interp.rawPoints.count, rawCountBefore, "predictStamps must not mutate committed rawPoints")

        let tail = interp.append(StrokePoint(x: 180, y: 155))
        XCTAssertFalse(tail.isEmpty)
        let fin = interp.finish()
        XCTAssertGreaterThanOrEqual(fin.count, 0)
    }

    func testUndoStackLayerMaskByteAccounting() {
        let stack = UndoStack(maxSteps: 5, maxBytes: 500)
        let lid = UUID()
        stack.push(.layerMaskPixels(
            layerId: lid,
            before: Data(repeating: 255, count: 100),
            after: Data(repeating: 0, count: 100),
            dirtyRect: DirtyRect(x: 0, y: 0, width: 10, height: 10)
        ))
        XCTAssertTrue(stack.canUndo)
        XCTAssertFalse(stack.canRedo)
        _ = stack.undo()
        XCTAssertFalse(stack.canUndo)
        XCTAssertTrue(stack.canRedo)
    }
}

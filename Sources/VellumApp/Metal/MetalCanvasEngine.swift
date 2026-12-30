#if canImport(Metal) && canImport(UIKit) && canImport(QuartzCore)
import Compression
import CoreGraphics
import Foundation
import Metal
import VellumCore
import QuartzCore
import UIKit

/// Pan/zoom/rotation viewport state mapping canvas pixels to screen points.
struct CanvasViewportTransform: Equatable {
    var panOffset: CGSize = .zero   // in view points relative to center
    var zoomScale: CGFloat = 1.0    // view points per canvas pixel
    var rotationRad: CGFloat = 0.0

    func canvasPoint(from viewPoint: CGPoint, viewSize: CGSize, canvasSize: CGSize) -> CGPoint {
        let relX = viewPoint.x - viewSize.width * 0.5 - panOffset.width
        let relY = viewPoint.y - viewSize.height * 0.5 - panOffset.height
        let c = cos(-rotationRad)
        let s = sin(-rotationRad)
        let ux = relX * c - relY * s
        let uy = relX * s + relY * c
        let scale = max(0.01, zoomScale)
        return CGPoint(
            x: ux / scale + canvasSize.width * 0.5,
            y: uy / scale + canvasSize.height * 0.5
        )
    }

    func viewPoint(from canvasPoint: CGPoint, viewSize: CGSize, canvasSize: CGSize) -> CGPoint {
        let cx = (canvasPoint.x - canvasSize.width * 0.5) * zoomScale
        let cy = (canvasPoint.y - canvasSize.height * 0.5) * zoomScale
        let c = cos(rotationRad)
        let s = sin(rotationRad)
        return CGPoint(
            x: cx * c - cy * s + viewSize.width * 0.5 + panOffset.width,
            y: cx * s + cy * c + viewSize.height * 0.5 + panOffset.height
        )
    }

    static func fitTransform(canvasSize: CGSize, viewSize: CGSize, padding: CGFloat = 0.90) -> CanvasViewportTransform {
        guard canvasSize.width > 0, canvasSize.height > 0, viewSize.width > 0, viewSize.height > 0 else {
            return CanvasViewportTransform()
        }
        let sx = (viewSize.width * padding) / canvasSize.width
        let sy = (viewSize.height * padding) / canvasSize.height
        return CanvasViewportTransform(panOffset: .zero, zoomScale: min(sx, sy), rotationRad: 0)
    }
}

private struct CompositeUniformsCPU {
    var opacity: Float
    var blendMode: Int32
    var hasClipMask: Int32
    var hasLayerMask: Int32
}

private struct DisplayUniformsCPU {
    var viewportSize: SIMD2<Float>
    var canvasSize: SIMD2<Float>
    var panOffset: SIMD2<Float>
    var zoomScale: Float
    var rotationRad: Float
    var timeSec: Float
    var showSelection: Int32
    var guideEnabled: Int32
    var guideType: Int32
    var guideGridSize: Float
    var guideRadialSegments: Int32
    var guideOpacity: Float
    var guideLineThickness: Float
    var guideColor: SIMD4<Float>
    var bgColor: SIMD4<Float>
    var bgVisible: Int32
    var isPreviewTransform: Int32 = 0
    var vp1: SIMD2<Float>
    var vp2: SIMD2<Float>
    var pad1: SIMD2<Float> = .zero
    var backdropColor: SIMD4<Float>
}

private struct AdjustmentColorUniformsCPU {
    var hsbInvert: SIMD4<Float>
    var shadows: SIMD4<Float>
    var midtones: SIMD4<Float>
    var highlights: SIMD4<Float>
    var curvesGradSplit: SIMD4<Float>
}

private struct AdjustmentFXUniformsCPU {
    var motionBlur: SIMD4<Float>
    var sharpenNoise: SIMD4<Float>
    var chromaBloom: SIMD4<Float>
    var flags: SIMD4<Float>
}

private struct LiquifyUniformsCPU {
    var canvasPrev: SIMD4<Float>
    var curParams: SIMD4<Float>
    var strengths: SIMD4<Float>
}

private struct AdjustmentUniformsCPU {
    var hueShift: Float
    var saturation: Float
    var brightness: Float
    var invert: Int32
    var rgbBalance: SIMD3<Float>
    var blurRadius: Float
    var texelSize: SIMD2<Float>
    var pad0: SIMD2<Float> = .zero
}

private struct TransformUniformsCPU {
    var canvasSize: SIMD2<Float>
    var translate: SIMD2<Float>
    var scale: SIMD2<Float>
    var rotationRad: Float
    var flipX: Float
    var flipY: Float
    var pad0: Float = 0
    var pad1: SIMD2<Float> = .zero
}

/// Core Metal GPU rendering engine managing layer textures, brush pipelines, compositing,
/// adjustments, transforms, ColorDrop flood fill, Eyedropper readback, undo compression, and export.
@MainActor
final class MetalCanvasEngine {
    let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?

    // Render pipelines
    private var paintNormalPSO: MTLRenderPipelineState?
    private var paintAlphaLockPSO: MTLRenderPipelineState?
    private var eraserPSO: MTLRenderPipelineState?
    private var maskStampPSO: MTLRenderPipelineState?
    private var smudgeNormalPSO: MTLRenderPipelineState?
    private var smudgeAlphaLockPSO: MTLRenderPipelineState?
    private var compositePSO: MTLRenderPipelineState?
    private var displayPSO: MTLRenderPipelineState?
    private var downscalePSO: MTLRenderPipelineState?
    private var adjHSBPSO: MTLRenderPipelineState?
    private var adjColorPSO: MTLRenderPipelineState?
    private var adjFXPSO: MTLRenderPipelineState?
    private var adjBlurHPSO: MTLRenderPipelineState?
    private var adjBlurVPSO: MTLRenderPipelineState?
    private var liquifyPSO: MTLRenderPipelineState?
    private var transformPSO: MTLRenderPipelineState?

    // Textures
    private(set) var spec: CanvasSpec = CanvasSpec(width: 1024, height: 1024)
    private var layerTextures: [UUID: MTLTexture] = [:]
    private var layerMaskTextures: [UUID: MTLTexture] = [:]
    private var compositeA: MTLTexture?
    private var compositeB: MTLTexture?
    private var belowActiveTex: MTLTexture?
    private var aboveActiveTex: MTLTexture?
    private var preStrokeTex: MTLTexture?
    private var predictedTempTex: MTLTexture?
    private var thumbScratchTex: MTLTexture?
    private var scratchTex: MTLTexture?
    private var scratchTex2: MTLTexture?
    private var selectionTex: MTLTexture?
    private var curvesLUTTex: MTLTexture?
    private var gradientLUTTex: MTLTexture?
    private var liquifyOrigTex: MTLTexture?
    private var lastCompositeTex: MTLTexture?

    private(set) var hasActiveSelection: Bool = false
    private(set) var selectionMaskCPU: [UInt8]?
    private var activeStrokeLayerId: UUID?
    private var activeStrokeEditingMask: Bool = false
    private var activeStrokeTool: ToolMode = .paint
    private var activeStrokeCacheValid: Bool = false
    private var activeAdjustmentBackup: Data?
    private var activeAdjustmentLayerId: UUID?
    private var activeTransformBackup: Data?
    private var activeTransformLayerId: UUID?
    private var activeLiquifyBackup: Data?
    private var activeLiquifyLayerId: UUID?

    private var cachedBgColor: RGBAColor = .white
    private var cachedBgVisible: Bool = true
    private var cachedLayers: [LayerMetadata] = []
    private var cachedGroups: [LayerGroup] = []
    private var compositeDirty: Bool = true

    var isReady: Bool { device != nil && commandQueue != nil && displayPSO != nil }

    init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue() else {
            self.device = nil
            self.commandQueue = nil
            return
        }
        self.device = dev
        self.commandQueue = queue
        buildPipelines(device: dev)
    }

    private func buildPipelines(device: MTLDevice) {
        do {
            let library = try device.makeLibrary(source: MetalShaders.source, options: nil)
            guard
                let stampVert = library.makeFunction(name: "brushStampVertex"),
                let paintFrag = library.makeFunction(name: "brushStampFragment"),
                let eraseFrag = library.makeFunction(name: "eraserStampFragment"),
                let maskFrag = library.makeFunction(name: "maskStampFragment"),
                let smudgeFrag = library.makeFunction(name: "smudgeStampFragment"),
                let fullVert = library.makeFunction(name: "fullscreenVertex"),
                let compFrag = library.makeFunction(name: "layerCompositeFragment"),
                let dispFrag = library.makeFunction(name: "canvasDisplayFragment"),
                let thumbFrag = library.makeFunction(name: "downscaleThumbnailFragment"),
                let hsbFrag = library.makeFunction(name: "adjustmentHSBFragment"),
                let adjColorFrag = library.makeFunction(name: "adjustmentColorPipelineFragment"),
                let adjFXFrag = library.makeFunction(name: "adjustmentFXFragment"),
                let blurHFrag = library.makeFunction(name: "adjustmentBlurHFragment"),
                let blurVFrag = library.makeFunction(name: "adjustmentBlurVFragment"),
                let liquifyFrag = library.makeFunction(name: "liquifyWarpFragment"),
                let tfFrag = library.makeFunction(name: "transformLayerFragment")
            else {
                print("[Vellum] Missing shader function in compiled MSL library")
                return
            }

            paintNormalPSO = try makeStampPSO(device, vert: stampVert, frag: paintFrag, mode: .normal)
            paintAlphaLockPSO = try makeStampPSO(device, vert: stampVert, frag: paintFrag, mode: .alphaLock)
            eraserPSO = try makeStampPSO(device, vert: stampVert, frag: eraseFrag, mode: .erase)
            maskStampPSO = try makeStampPSO(device, vert: stampVert, frag: maskFrag, mode: .normal)
            smudgeNormalPSO = try makeStampPSO(device, vert: stampVert, frag: smudgeFrag, mode: .normal)
            smudgeAlphaLockPSO = try makeStampPSO(device, vert: stampVert, frag: smudgeFrag, mode: .alphaLock)

            compositePSO = try makeSimplePSO(device, vert: fullVert, frag: compFrag, format: .bgra8Unorm)
            displayPSO = try makeSimplePSO(device, vert: fullVert, frag: dispFrag, format: .bgra8Unorm)
            downscalePSO = try makeSimplePSO(device, vert: fullVert, frag: thumbFrag, format: .bgra8Unorm)
            adjHSBPSO = try makeSimplePSO(device, vert: fullVert, frag: hsbFrag, format: .bgra8Unorm)
            adjColorPSO = try makeSimplePSO(device, vert: fullVert, frag: adjColorFrag, format: .bgra8Unorm)
            adjFXPSO = try makeSimplePSO(device, vert: fullVert, frag: adjFXFrag, format: .bgra8Unorm)
            adjBlurHPSO = try makeSimplePSO(device, vert: fullVert, frag: blurHFrag, format: .bgra8Unorm)
            adjBlurVPSO = try makeSimplePSO(device, vert: fullVert, frag: blurVFrag, format: .bgra8Unorm)
            liquifyPSO = try makeSimplePSO(device, vert: fullVert, frag: liquifyFrag, format: .bgra8Unorm)
            transformPSO = try makeSimplePSO(device, vert: fullVert, frag: tfFrag, format: .bgra8Unorm)
        } catch {
            print("[Vellum] Metal shader compile failed: \(error)")
        }
    }

    private enum BlendPreset { case normal, alphaLock, erase }

    private func makeStampPSO(
        _ device: MTLDevice,
        vert: MTLFunction,
        frag: MTLFunction,
        mode: BlendPreset
    ) throws -> MTLRenderPipelineState {
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vert
        desc.fragmentFunction = frag
        let att = desc.colorAttachments[0]!
        att.pixelFormat = .bgra8Unorm
        att.isBlendingEnabled = true
        att.rgbBlendOperation = .add
        att.alphaBlendOperation = .add
        switch mode {
        case .normal:
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        case .alphaLock:
            att.sourceRGBBlendFactor = .destinationAlpha
            att.destinationRGBBlendFactor = .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .zero
            att.destinationAlphaBlendFactor = .one
        case .erase:
            att.sourceRGBBlendFactor = .zero
            att.destinationRGBBlendFactor = .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .zero
            att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    private func makeSimplePSO(
        _ device: MTLDevice,
        vert: MTLFunction,
        frag: MTLFunction,
        format: MTLPixelFormat
    ) throws -> MTLRenderPipelineState {
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vert
        desc.fragmentFunction = frag
        desc.colorAttachments[0].pixelFormat = format
        desc.colorAttachments[0].isBlendingEnabled = false
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    // MARK: - Texture Allocation

    private func makeTexture(width: Int, height: Int, format: MTLPixelFormat = .bgra8Unorm) -> MTLTexture? {
        guard let device else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format,
            width: max(1, width),
            height: max(1, height),
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        let tex = device.makeTexture(descriptor: desc)
        if let tex {
            clearTexture(tex)
        }
        return tex
    }

    private func clearTexture(_ texture: MTLTexture) {
        let bpp = texture.pixelFormat == .r8Unorm ? 1 : 4
        let zeros = [UInt8](repeating: 0, count: texture.width * texture.height * bpp)
        zeros.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, texture.width, texture.height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: texture.width * bpp
            )
        }
    }

    private func blitCopy(from src: MTLTexture, to dst: MTLTexture) {
        guard let queue = commandQueue,
              let cb = queue.makeCommandBuffer(),
              let blit = cb.makeBlitCommandEncoder() else { return }
        blit.copy(
            from: src, sourceSlice: 0, sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: min(src.width, dst.width), height: min(src.height, dst.height), depth: 1),
            to: dst, destinationSlice: 0, destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }

    // MARK: - Canvas Lifecycle

    func loadCanvas(
        spec: CanvasSpec,
        layers: [LayerMetadata],
        groups: [LayerGroup] = [],
        layerImages: [UUID: Data],
        maskImages: [UUID: Data] = [:],
        backgroundColor: RGBAColor,
        backgroundVisible: Bool
    ) {
        self.spec = spec
        self.cachedLayers = layers
        self.cachedGroups = groups
        self.cachedBgColor = backgroundColor
        self.cachedBgVisible = backgroundVisible
        self.layerTextures.removeAll()
        self.layerMaskTextures.removeAll()
        self.compositeA = makeTexture(width: spec.width, height: spec.height)
        self.compositeB = makeTexture(width: spec.width, height: spec.height)
        self.belowActiveTex = makeTexture(width: spec.width, height: spec.height)
        self.aboveActiveTex = makeTexture(width: spec.width, height: spec.height)
        self.preStrokeTex = makeTexture(width: spec.width, height: spec.height)
        self.predictedTempTex = makeTexture(width: spec.width, height: spec.height)
        self.thumbScratchTex = makeTexture(width: 128, height: 128)
        self.scratchTex = makeTexture(width: spec.width, height: spec.height)
        self.scratchTex2 = makeTexture(width: spec.width, height: spec.height)
        self.selectionTex = makeTexture(width: spec.width, height: spec.height, format: .r8Unorm)
        self.liquifyOrigTex = makeTexture(width: spec.width, height: spec.height)
        self.curvesLUTTex = makeLUTTexture()
        self.gradientLUTTex = makeLUTTexture()
        self.hasActiveSelection = false
        self.selectionMaskCPU = nil
        self.activeStrokeCacheValid = false
        self.lastCompositeTex = compositeA

        for layer in layers {
            guard let tex = makeTexture(width: spec.width, height: spec.height) else { continue }
            if let png = layerImages[layer.id], let img = UIImage(data: png) {
                uploadImage(img, into: tex)
            }
            layerTextures[layer.id] = tex
            if layer.hasMask, let maskTex = makeWhiteMaskTexture(width: spec.width, height: spec.height) {
                if let mPng = maskImages[layer.id], let mImg = UIImage(data: mPng) {
                    uploadImage(mImg, into: maskTex)
                }
                layerMaskTextures[layer.id] = maskTex
            }
        }
        compositeDirty = true
    }

    func updateMetadata(layers: [LayerMetadata], groups: [LayerGroup] = [], backgroundColor: RGBAColor, backgroundVisible: Bool) {
        self.cachedLayers = layers
        self.cachedGroups = groups
        self.cachedBgColor = backgroundColor
        self.cachedBgVisible = backgroundVisible
        self.activeStrokeCacheValid = false
        compositeDirty = true
    }

    func markCompositeDirty() {
        compositeDirty = true
    }

    private func makeWhiteMaskTexture(width: Int, height: Int) -> MTLTexture? {
        guard let tex = makeTexture(width: width, height: height) else { return nil }
        let white = [UInt8](repeating: 255, count: width * height * 4)
        writeBGRAPremultiplied(white, to: tex)
        return tex
    }

    func createLayerMask(layerId: UUID) {
        if let mask = makeWhiteMaskTexture(width: spec.width, height: spec.height) {
            layerMaskTextures[layerId] = mask
            activeStrokeCacheValid = false
            compositeDirty = true
        }
    }

    func deleteLayerMask(layerId: UUID) {
        layerMaskTextures.removeValue(forKey: layerId)
        activeStrokeCacheValid = false
        compositeDirty = true
    }

    func invertLayerMask(layerId: UUID) {
        guard let maskTex = layerMaskTextures[layerId] else { return }
        var bgra = readBGRAPremultiplied(from: maskTex)
        let count = spec.width * spec.height
        for i in 0..<count {
            let v = 255 &- bgra[i * 4]
            bgra[i * 4] = v; bgra[i * 4 + 1] = v; bgra[i * 4 + 2] = v; bgra[i * 4 + 3] = 255
        }
        writeBGRAPremultiplied(bgra, to: maskTex)
        compositeDirty = true
    }

    func clearLayerMask(layerId: UUID) {
        guard let maskTex = layerMaskTextures[layerId] else { return }
        let white = [UInt8](repeating: 255, count: spec.width * spec.height * 4)
        writeBGRAPremultiplied(white, to: maskTex)
        compositeDirty = true
    }

    func applyLayerMaskToLayer(layerId: UUID) -> (before: Data, after: Data)? {
        guard let layerTex = layerTextures[layerId],
              let maskTex = layerMaskTextures[layerId],
              let before = snapshotCompressed(layerId: layerId) else { return nil }
        var layerBGRA = readBGRAPremultiplied(from: layerTex)
        let maskBGRA = readBGRAPremultiplied(from: maskTex)
        let count = spec.width * spec.height
        for i in 0..<count {
            let m = Float(maskBGRA[i * 4]) / 255.0
            let idx = i * 4
            layerBGRA[idx] = UInt8(Float(layerBGRA[idx]) * m)
            layerBGRA[idx + 1] = UInt8(Float(layerBGRA[idx + 1]) * m)
            layerBGRA[idx + 2] = UInt8(Float(layerBGRA[idx + 2]) * m)
            layerBGRA[idx + 3] = UInt8(Float(layerBGRA[idx + 3]) * m)
        }
        writeBGRAPremultiplied(layerBGRA, to: layerTex)
        layerMaskTextures.removeValue(forKey: layerId)
        activeStrokeCacheValid = false
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: layerId) else { return nil }
        return (before, after)
    }

    func exportLayerMaskPNGData(layerId: UUID) -> Data? {
        guard let maskTex = layerMaskTextures[layerId] else { return nil }
        let bgra = readBGRAPremultiplied(from: maskTex)
        return makeUIImage(fromBGRA: bgra, width: maskTex.width, height: maskTex.height)?.pngData()
    }

    func makeMaskThumbnail(layerId: UUID) -> UIImage? {
        guard let maskTex = layerMaskTextures[layerId] else { return nil }
        return makeFastGPUThumbnail(from: maskTex)
    }

    func ensureLayerTexture(id: UUID) -> MTLTexture? {
        if let existing = layerTextures[id] { return existing }
        let tex = makeTexture(width: spec.width, height: spec.height)
        if let tex {
            layerTextures[id] = tex
        }
        return tex
    }

    func duplicateLayerTexture(from srcId: UUID, to dstId: UUID) {
        guard let src = layerTextures[srcId],
              let dst = ensureLayerTexture(id: dstId) else { return }
        blitCopy(from: src, to: dst)
        compositeDirty = true
    }

    func removeLayerTexture(id: UUID) {
        layerTextures.removeValue(forKey: id)
        compositeDirty = true
    }

    func clearLayer(id: UUID) -> (before: Data, after: Data)? {
        guard let tex = layerTextures[id],
              let before = snapshotCompressed(layerId: id) else { return nil }
        clearTexture(tex)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: id) else { return nil }
        return (before, after)
    }

    func fillLayer(id: UUID, color: RGBAColor, alphaLock: Bool) -> (before: Data, after: Data)? {
        guard let tex = layerTextures[id],
              let before = snapshotCompressed(layerId: id) else { return nil }
        var bgra = readBGRAPremultiplied(from: tex)
        let (r8, g8, b8, a8) = color.rgba8Bytes
        let af = Float(a8) / 255.0
        let pr = UInt8(min(255, Int((Float(r8) * af).rounded())))
        let pg = UInt8(min(255, Int((Float(g8) * af).rounded())))
        let pb = UInt8(min(255, Int((Float(b8) * af).rounded())))
        let mask = hasActiveSelection ? selectionMaskCPU : nil
        let pixelCount = spec.width * spec.height
        for i in 0..<pixelCount {
            if let mask, mask[i] < 128 { continue }
            let idx = i * 4
            if alphaLock {
                let da = bgra[idx + 3]
                if da > 0 {
                    let df = Float(da) / 255.0
                    bgra[idx] = UInt8(min(255, Int((Float(b8) * df).rounded())))
                    bgra[idx + 1] = UInt8(min(255, Int((Float(g8) * df).rounded())))
                    bgra[idx + 2] = UInt8(min(255, Int((Float(r8) * df).rounded())))
                }
            } else {
                bgra[idx] = pb
                bgra[idx + 1] = pg
                bgra[idx + 2] = pr
                bgra[idx + 3] = a8
            }
        }
        writeBGRAPremultiplied(bgra, to: tex)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: id) else { return nil }
        return (before, after)
    }

    func invertLayer(id: UUID) -> (before: Data, after: Data)? {
        guard let tex = layerTextures[id],
              let before = snapshotCompressed(layerId: id) else { return nil }
        var bgra = readBGRAPremultiplied(from: tex)
        let mask = hasActiveSelection ? selectionMaskCPU : nil
        let count = spec.width * spec.height
        for i in 0..<count {
            if let mask, mask[i] < 128 { continue }
            let idx = i * 4
            let a = bgra[idx + 3]
            if a == 0 { continue }
            bgra[idx] = a &- min(a, bgra[idx])
            bgra[idx + 1] = a &- min(a, bgra[idx + 1])
            bgra[idx + 2] = a &- min(a, bgra[idx + 2])
        }
        writeBGRAPremultiplied(bgra, to: tex)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: id) else { return nil }
        return (before, after)
    }

    func mergeLayer(topId: UUID, into bottomId: UUID, topMeta: LayerMetadata) -> (bottomBefore: Data, bottomAfter: Data)? {
        guard let topTex = layerTextures[topId],
              let bottomTex = layerTextures[bottomId],
              let scratch = scratchTex,
              let before = snapshotCompressed(layerId: bottomId),
              let pso = compositePSO,
              let queue = commandQueue,
              let cb = queue.makeCommandBuffer() else { return nil }

        // Composite bottomTex + topTex into scratch, then copy back to bottomTex
        encodeCompositePass(
            cb: cb, pso: pso,
            base: bottomTex, top: topTex,
            clipMask: topMeta.isClippingMask ? bottomTex : nil,
            dst: scratch,
            opacity: topMeta.opacity,
            blendMode: topMeta.blendMode.rawValue
        )
        cb.commit()
        cb.waitUntilCompleted()
        blitCopy(from: scratch, to: bottomTex)
        layerTextures.removeValue(forKey: topId)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: bottomId) else { return nil }
        return (before, after)
    }

    func flipAllLayers(horizontal: Bool, vertical: Bool) {
        guard horizontal || vertical else { return }
        for (_, tex) in layerTextures {
            var src = readBGRAPremultiplied(from: tex)
            var dst = [UInt8](repeating: 0, count: src.count)
            let w = spec.width
            let h = spec.height
            for y in 0..<h {
                let sy = vertical ? (h - 1 - y) : y
                for x in 0..<w {
                    let sx = horizontal ? (w - 1 - x) : x
                    let sIdx = (sy * w + sx) * 4
                    let dIdx = (y * w + x) * 4
                    dst[dIdx] = src[sIdx]
                    dst[dIdx + 1] = src[sIdx + 1]
                    dst[dIdx + 2] = src[sIdx + 2]
                    dst[dIdx + 3] = src[sIdx + 3]
                }
            }
            src.removeAll()
            writeBGRAPremultiplied(dst, to: tex)
        }
        compositeDirty = true
    }

    func insertImage(_ image: UIImage, intoLayerId id: UUID) -> (before: Data, after: Data)? {
        guard let tex = ensureLayerTexture(id: id),
              let before = snapshotCompressed(layerId: id) else { return nil }
        uploadImage(image, into: tex, aspectFit: true)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: id) else { return nil }
        return (before, after)
    }

    // MARK: - Zero-Stall 120Hz Live Stroke Rendering

    func beginStroke(layerId: UUID, tool: ToolMode, editingMask: Bool = false) {
        activeStrokeLayerId = layerId
        activeStrokeEditingMask = editingMask
        activeStrokeTool = tool
        let targetTex = editingMask ? layerMaskTextures[layerId] : layerTextures[layerId]
        guard let target = targetTex, let queue = commandQueue, let cb = queue.makeCommandBuffer() else { return }

        // Non-blocking GPU blit (< 0.05ms) into preStrokeTex (zero CPU stall!)
        if let pre = preStrokeTex, let blit = cb.makeBlitCommandEncoder() {
            blit.copy(
                from: target, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                to: pre, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            if tool == .smudge, let scratch = scratchTex {
                blit.copy(
                    from: target, sourceSlice: 0, sourceLevel: 0,
                    sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                    sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                    to: scratch, destinationSlice: 0, destinationLevel: 0,
                    destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                )
            }
            blit.endEncoding()
        }
        // Build 3-layer cache (belowActive / aboveActive) in the SAME non-blocking command buffer!
        encodeThreeLayerCache(cb: cb, activeLayerId: layerId)
        cb.commit()
    }

    func renderStamps(_ stamps: [BrushStamp], tool: ToolMode, layerId: UUID, alphaLock: Bool, editingMask: Bool = false) {
        guard !stamps.isEmpty,
              let device,
              let queue = commandQueue,
              let targetTex = editingMask ? layerMaskTextures[layerId] : layerTextures[layerId],
              let selTex = selectionTex else { return }

        let pso: MTLRenderPipelineState?
        if editingMask {
            pso = maskStampPSO
        } else {
            switch tool {
            case .paint:
                pso = alphaLock ? paintAlphaLockPSO : paintNormalPSO
            case .erase:
                pso = eraserPSO
            case .smudge:
                pso = alphaLock ? smudgeAlphaLockPSO : smudgeNormalPSO
            default:
                pso = nil
            }
        }
        guard let pipeline = pso else { return }

        let gpuStamps = stamps.map { $0.gpu }
        let byteLen = gpuStamps.count * MemoryLayout<BrushStampGPU>.stride
        guard let buffer = gpuStamps.withUnsafeBytes({ raw -> MTLBuffer? in
            guard let ptr = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: ptr, length: byteLen, options: .storageModeShared)
        }) else { return }

        guard let cb = queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = targetTex
        rpd.colorAttachments[0].loadAction = .load
        rpd.colorAttachments[0].storeAction = .store

        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pipeline)
            var canvasSize = SIMD2<Float>(Float(spec.width), Float(spec.height))
            var selEnabled: Float = hasActiveSelection ? 1.0 : 0.0
            enc.setVertexBuffer(buffer, offset: 0, index: 0)
            enc.setVertexBytes(&canvasSize, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            enc.setVertexBytes(&selEnabled, length: MemoryLayout<Float>.stride, index: 2)
            enc.setFragmentTexture(selTex, index: 0)
            if tool == .smudge && !editingMask, let scratch = scratchTex {
                enc.setFragmentTexture(scratch, index: 1)
            }
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuStamps.count)
            enc.endEncoding()
        }

        if tool == .smudge && !editingMask, let scratch = scratchTex, let blit = cb.makeBlitCommandEncoder() {
            blit.copy(
                from: targetTex, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                to: scratch, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            blit.endEncoding()
        }

        // ZERO waitUntilCompleted() — GPU renders at full 120Hz pipelined speed!
        cb.commit()
        compositeDirty = true
    }

    func endStroke(layerId: UUID) -> UndoRecord? {
        defer {
            activeStrokeLayerId = nil
            activeStrokeEditingMask = false
            activeStrokeCacheValid = false
        }
        guard activeStrokeLayerId == layerId, let pre = preStrokeTex else { return nil }
        let targetTex = activeStrokeEditingMask ? layerMaskTextures[layerId] : layerTextures[layerId]
        guard let target = targetTex else { return nil }

        // Ensure GPU finishes before reading undo snapshot bytes
        let beforeBytes = readBGRAPremultiplied(from: pre)
        let afterBytes = readBGRAPremultiplied(from: target)
        let before = compressData(beforeBytes) ?? Data()
        let after = compressData(afterBytes) ?? Data()
        let rect = DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        if activeStrokeEditingMask {
            return .layerMaskPixels(layerId: layerId, before: before, after: after, dirtyRect: rect)
        }
        return .layerPixels(layerId: layerId, before: before, after: after, dirtyRect: rect)
    }

    func restoreMaskCompressed(_ data: Data, toLayerId layerId: UUID) {
        guard let tex = layerMaskTextures[layerId] ?? makeWhiteMaskTexture(width: spec.width, height: spec.height),
              let raw = decompressData(data) else { return }
        layerMaskTextures[layerId] = tex
        writeBGRAPremultiplied(raw, to: tex)
        activeStrokeCacheValid = false
        compositeDirty = true
    }

    /// Replaces the in-progress raw stroke with a snapped QuickShape rendered with the active brush.
    func replaceActiveStrokeWithQuickShape(stamps: [BrushStamp], layerId: UUID, alphaLock: Bool) {
        guard activeStrokeLayerId == layerId,
              let pre = preStrokeTex,
              let target = activeStrokeEditingMask ? layerMaskTextures[layerId] : layerTextures[layerId] else { return }
        blitCopy(from: pre, to: target)
        renderStamps(stamps, tool: .paint, layerId: layerId, alphaLock: alphaLock, editingMask: activeStrokeEditingMask)
    }

    // MARK: - ColorDrop Flood Fill & Eyedropper

    func performColorDrop(
        at canvasPoint: CGPoint,
        color: RGBAColor,
        tolerance: Float,
        activeLayerId: UUID,
        referenceLayerId: UUID?,
        alphaLock: Bool
    ) -> UndoRecord? {
        let sx = Int(canvasPoint.x.rounded())
        let sy = Int(canvasPoint.y.rounded())
        guard sx >= 0, sx < spec.width, sy >= 0, sy < spec.height,
              let targetTex = layerTextures[activeLayerId],
              let before = snapshotCompressed(layerId: activeLayerId) else {
            return nil
        }

        let targetBGRA = readBGRAPremultiplied(from: targetTex)
        var targetRGBA = RGBA8Buffer.fromPremultipliedBGRA(width: spec.width, height: spec.height, bytes: targetBGRA)

        var refBuffer: RGBA8Buffer?
        if let refId = referenceLayerId, refId != activeLayerId, let refTex = layerTextures[refId] {
            let refBGRA = readBGRAPremultiplied(from: refTex)
            refBuffer = RGBA8Buffer.fromPremultipliedBGRA(width: spec.width, height: spec.height, bytes: refBGRA)
        }

        let filled = PixelEngine.floodFill(
            in: &targetRGBA,
            referenceBuffer: refBuffer,
            seedX: sx,
            seedY: sy,
            fillColor: color,
            tolerance: tolerance,
            selectionMask: hasActiveSelection ? selectionMaskCPU : nil,
            dilateEdge: true,
            alphaLock: alphaLock
        )
        guard filled > 0 else { return nil }

        writeBGRAPremultiplied(targetRGBA.toPremultipliedBGRA(), to: targetTex)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: activeLayerId) else { return nil }
        return .layerPixels(
            layerId: activeLayerId,
            before: before,
            after: after,
            dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        )
    }

    func sampleColor(at canvasPoint: CGPoint) -> RGBAColor {
        if compositeDirty {
            rebuildCompositeSync()
        }
        let x = max(0, min(spec.width - 1, Int(canvasPoint.x.rounded())))
        let y = max(0, min(spec.height - 1, Int(canvasPoint.y.rounded())))

        guard let comp = lastCompositeTex else { return cachedBgColor }
        var px: [UInt8] = [0, 0, 0, 0]
        comp.getBytes(
            &px,
            bytesPerRow: 4,
            from: MTLRegionMake2D(x, y, 1, 1),
            mipmapLevel: 0
        )
        let a = Float(px[3]) / 255.0
        var r = Float(px[2]) / 255.0
        var g = Float(px[1]) / 255.0
        var b = Float(px[0]) / 255.0
        // Composite over background color when visible
        if cachedBgVisible {
            let bg = cachedBgColor
            r = r + bg.r * bg.a * (1.0 - a)
            g = g + bg.g * bg.a * (1.0 - a)
            b = b + bg.b * bg.a * (1.0 - a)
            return RGBAColor(r: r, g: g, b: b, a: 1.0)
        } else if a > 1e-4 {
            return RGBAColor(r: r / a, g: g / a, b: b / a, a: a)
        }
        return .clear
    }

    // MARK: - Live Adjustments (GPU Filters)

    func beginAdjustment(layerId: UUID) {
        activeAdjustmentLayerId = layerId
        activeAdjustmentBackup = snapshotCompressed(layerId: layerId)
    }

    func previewAdjustment(_ params: ColorAdjustmentParams, layerId: UUID) {
        guard let targetTex = layerTextures[layerId],
              let backup = activeAdjustmentBackup,
              let scratch1 = scratchTex,
              let scratch2 = scratchTex2,
              let colorPSO = adjColorPSO,
              let fxPSO = adjFXPSO,
              let blurHPSO = adjBlurHPSO,
              let blurVPSO = adjBlurVPSO,
              let cLUT = curvesLUTTex,
              let gLUT = gradientLUTTex,
              let queue = commandQueue else { return }

        guard let raw = decompressData(backup) else { return }
        raw.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            scratch1.replace(
                region: MTLRegionMake2D(0, 0, spec.width, spec.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: spec.width * 4
            )
        }

        if params.isIdentity {
            blitCopy(from: scratch1, to: targetTex)
            compositeDirty = true
            return
        }

        let hasCurves = !params.isCurvesIdentity
        if hasCurves {
            uploadLUT(params.buildRGBA8LUT(), to: cLUT)
        }

        let activeGM = params.gradientPresetId.flatMap { id in GradientMapPreset.defaults.first { $0.id == id } }
        let gmIntensity = activeGM != nil ? params.gradientIntensity : 0.0
        if let gm = activeGM, gmIntensity > 0.005 {
            uploadLUT(PixelEngine.buildGradientLUT(stops: gm.stops), to: gLUT)
        }

        var colorU = AdjustmentColorUniformsCPU(
            hsbInvert: SIMD4<Float>(params.hueShift, params.saturation, params.brightness, params.invert ? 1.0 : 0.0),
            shadows: SIMD4<Float>(params.shadowsRGB.x, params.shadowsRGB.y, params.shadowsRGB.z, 0),
            midtones: SIMD4<Float>(params.midtonesRGB.x, params.midtonesRGB.y, params.midtonesRGB.z, 0),
            highlights: SIMD4<Float>(params.highlightsRGB.x, params.highlightsRGB.y, params.highlightsRGB.z, 0),
            curvesGradSplit: SIMD4<Float>(hasCurves ? 1.0 : 0.0, gmIntensity, params.splitPreviewPosition, 0)
        )

        var fxU = AdjustmentFXUniformsCPU(
            motionBlur: SIMD4<Float>(params.motionBlurRadius, params.motionBlurAngleDeg * .pi / 180.0, 1.0 / Float(spec.width), 1.0 / Float(spec.height)),
            sharpenNoise: SIMD4<Float>(params.sharpenAmount, params.noiseIntensity, params.noiseScale, params.noiseMonochrome ? 1.0 : 0.0),
            chromaBloom: SIMD4<Float>(params.chromaticShift, params.bloomThreshold, params.bloomIntensity, params.bloomRadius),
            flags: SIMD4<Float>(params.splitPreviewPosition, 0, 0, 0)
        )

        var blurU = AdjustmentUniformsCPU(
            hueShift: 0, saturation: 1, brightness: 0, invert: 0, rgbBalance: .zero,
            blurRadius: params.blurRadius,
            texelSize: SIMD2<Float>(1.0 / Float(spec.width), 1.0 / Float(spec.height))
        )

        guard let cb = queue.makeCommandBuffer() else { return }

        // Pass 1: HSB + Color Balance + Curves LUT + Gradient Map + Invert -> scratch2
        let rpd1 = MTLRenderPassDescriptor()
        rpd1.colorAttachments[0].texture = scratch2
        rpd1.colorAttachments[0].loadAction = .dontCare
        rpd1.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd1) {
            enc.setRenderPipelineState(colorPSO)
            enc.setFragmentTexture(scratch1, index: 0)
            enc.setFragmentTexture(cLUT, index: 1)
            enc.setFragmentTexture(gLUT, index: 2)
            enc.setFragmentBytes(&colorU, length: MemoryLayout<AdjustmentColorUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        // Pass 2: FX (Chromatic Aberration + Motion Blur + Sharpen + Bloom + Noise) -> scratch1
        let rpd2 = MTLRenderPassDescriptor()
        rpd2.colorAttachments[0].texture = scratch1
        rpd2.colorAttachments[0].loadAction = .dontCare
        rpd2.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd2) {
            enc.setRenderPipelineState(fxPSO)
            enc.setFragmentTexture(scratch2, index: 0)
            enc.setFragmentBytes(&fxU, length: MemoryLayout<AdjustmentFXUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        // Pass 3 & 4: Optional Separable Gaussian Blur -> targetTex
        if params.blurRadius > 0.05 {
            encodeFilterPass(cb: cb, pso: blurHPSO, src: scratch1, dst: scratch2, uniforms: &blurU)
            encodeFilterPass(cb: cb, pso: blurVPSO, src: scratch2, dst: targetTex, uniforms: &blurU)
        } else {
            if let blit = cb.makeBlitCommandEncoder() {
                blit.copy(
                    from: scratch1, sourceSlice: 0, sourceLevel: 0,
                    sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                    sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                    to: targetTex, destinationSlice: 0, destinationLevel: 0,
                    destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                )
                blit.endEncoding()
            }
        }
        cb.commit()
        cb.waitUntilCompleted()
        compositeDirty = true
    }

    private func makeLUTTexture() -> MTLTexture? {
        guard let device else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 256, height: 1, mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    private func uploadLUT(_ bytes: [UInt8], to tex: MTLTexture) {
        guard bytes.count == 256 * 4 else { return }
        bytes.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            tex.replace(region: MTLRegionMake2D(0, 0, 256, 1), mipmapLevel: 0, withBytes: ptr, bytesPerRow: 256 * 4)
        }
    }

    // MARK: - Interactive GPU Liquify

    func beginLiquify(layerId: UUID) {
        guard let tex = layerTextures[layerId], let orig = liquifyOrigTex else { return }
        activeLiquifyLayerId = layerId
        activeLiquifyBackup = snapshotCompressed(layerId: layerId)
        blitCopy(from: tex, to: orig)
    }

    func applyLiquifyStep(from prevPt: CGPoint, to curPt: CGPoint, settings: LiquifySettings, layerId: UUID) {
        guard let targetTex = layerTextures[layerId],
              let scratch = scratchTex,
              let orig = liquifyOrigTex,
              let pso = liquifyPSO,
              let queue = commandQueue else { return }

        let radiusPx = max(24.0, Float(min(spec.width, spec.height)) * settings.size * 0.42)
        var u = LiquifyUniformsCPU(
            canvasPrev: SIMD4<Float>(Float(spec.width), Float(spec.height), Float(prevPt.x), Float(prevPt.y)),
            curParams: SIMD4<Float>(Float(curPt.x), Float(curPt.y), radiusPx, Float(settings.mode.rawValue)),
            strengths: SIMD4<Float>(settings.pressure, settings.distortion, 0, 0)
        )

        guard let cb = queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = scratch
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(targetTex, index: 0)
            enc.setFragmentTexture(orig, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<LiquifyUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        if let blit = cb.makeBlitCommandEncoder() {
            blit.copy(
                from: scratch, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                to: targetTex, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            blit.endEncoding()
        }
        cb.commit()
        compositeDirty = true
    }

    func resetLiquifyPreview() {
        guard let lid = activeLiquifyLayerId, let backup = activeLiquifyBackup else { return }
        restoreCompressed(backup, toLayerId: lid)
    }

    func commitLiquify() -> UndoRecord? {
        guard let lid = activeLiquifyLayerId, let before = activeLiquifyBackup else { return nil }
        let after = snapshotCompressed(layerId: lid) ?? Data()
        activeLiquifyBackup = nil
        activeLiquifyLayerId = nil
        return .layerPixels(
            layerId: lid, before: before, after: after,
            dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        )
    }

    func cancelLiquify() {
        if let lid = activeLiquifyLayerId, let backup = activeLiquifyBackup {
            restoreCompressed(backup, toLayerId: lid)
        }
        activeLiquifyBackup = nil
        activeLiquifyLayerId = nil
    }

    func commitAdjustment() -> UndoRecord? {
        guard let layerId = activeAdjustmentLayerId,
              let before = activeAdjustmentBackup else { return nil }
        let after = snapshotCompressed(layerId: layerId) ?? Data()
        activeAdjustmentBackup = nil
        activeAdjustmentLayerId = nil
        return .layerPixels(
            layerId: layerId,
            before: before,
            after: after,
            dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        )
    }

    func cancelAdjustment() {
        if let layerId = activeAdjustmentLayerId, let backup = activeAdjustmentBackup {
            restoreCompressed(backup, toLayerId: layerId)
        }
        activeAdjustmentBackup = nil
        activeAdjustmentLayerId = nil
    }

    // MARK: - Live Layer Transform

    func beginTransform(layerId: UUID) {
        activeTransformLayerId = layerId
        activeTransformBackup = snapshotCompressed(layerId: layerId)
    }

    func previewTransform(_ tf: LayerTransformState, layerId: UUID) {
        guard let targetTex = layerTextures[layerId],
              let backup = activeTransformBackup,
              let scratch = scratchTex,
              let pso = transformPSO,
              let queue = commandQueue,
              let raw = decompressData(backup) else { return }

        raw.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            scratch.replace(
                region: MTLRegionMake2D(0, 0, spec.width, spec.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: spec.width * 4
            )
        }

        if tf.isIdentity {
            blitCopy(from: scratch, to: targetTex)
            compositeDirty = true
            return
        }

        var u = TransformUniformsCPU(
            canvasSize: SIMD2<Float>(Float(spec.width), Float(spec.height)),
            translate: SIMD2<Float>(tf.translateX, tf.translateY),
            scale: SIMD2<Float>(tf.scaleX, tf.scaleY),
            rotationRad: tf.rotationRad,
            flipX: tf.flipHorizontal ? -1.0 : 1.0,
            flipY: tf.flipVertical ? -1.0 : 1.0
        )

        guard let cb = queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = targetTex
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(scratch, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<TransformUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        compositeDirty = true
    }

    func commitTransform() -> UndoRecord? {
        guard let layerId = activeTransformLayerId,
              let before = activeTransformBackup else { return nil }
        let after = snapshotCompressed(layerId: layerId) ?? Data()
        activeTransformBackup = nil
        activeTransformLayerId = nil
        return .layerPixels(
            layerId: layerId,
            before: before,
            after: after,
            dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        )
    }

    func cancelTransform() {
        if let layerId = activeTransformLayerId, let backup = activeTransformBackup {
            restoreCompressed(backup, toLayerId: layerId)
        }
        activeTransformBackup = nil
        activeTransformLayerId = nil
    }

    // MARK: - Selection Mask

    func setSelectionPath(_ points: [CGPoint], mode: SelectionMode, combineMode: SelectionCombineMode = .replace) {
        guard points.count >= 2, let selTex = selectionTex else { return }
        if mode == .automatic { return }
        let w = spec.width
        let h = spec.height
        var incoming = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &incoming, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w,
            space: colorSpace, bitmapInfo: 0
        ) else { return }

        // Flip Y so CoreGraphics matches top-left Metal pixel coordinates
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(gray: 1.0, alpha: 1.0)

        switch mode {
        case .freehand:
            guard points.count >= 3 else { return }
            ctx.beginPath()
            ctx.move(to: points[0])
            for pt in points.dropFirst() {
                ctx.addLine(to: pt)
            }
            ctx.closePath()
            ctx.fillPath()
        case .rectangle:
            let p0 = points.first!
            let p1 = points.last!
            let rect = CGRect(
                x: min(p0.x, p1.x), y: min(p0.y, p1.y),
                width: abs(p1.x - p0.x), height: abs(p1.y - p0.y)
            )
            ctx.fill(rect)
        case .ellipse:
            let p0 = points.first!
            let p1 = points.last!
            let rect = CGRect(
                x: min(p0.x, p1.x), y: min(p0.y, p1.y),
                width: abs(p1.x - p0.x), height: abs(p1.y - p0.y)
            )
            ctx.fillEllipse(in: rect)
        case .automatic:
            return
        }

        let combined = PixelEngine.combineMasks(existing: selectionMaskCPU, incoming: incoming, mode: combineMode)
        uploadSelectionMask(combined, to: selTex)
    }

    func selectMagicWand(
        at canvasPoint: CGPoint,
        tolerance: Float,
        combineMode: SelectionCombineMode,
        activeLayerId: UUID,
        referenceLayerId: UUID?
    ) {
        guard let selTex = selectionTex else { return }
        let sampleId = referenceLayerId ?? activeLayerId
        guard let tex = layerTextures[sampleId] else { return }
        let bgra = readBGRAPremultiplied(from: tex)
        let rgba = RGBA8Buffer.fromPremultipliedBGRA(width: spec.width, height: spec.height, bytes: bgra)
        let incoming = PixelEngine.magicWandMask(
            in: rgba,
            seedX: Int(canvasPoint.x.rounded()),
            seedY: Int(canvasPoint.y.rounded()),
            tolerance: tolerance
        )
        let combined = PixelEngine.combineMasks(existing: selectionMaskCPU, incoming: incoming, mode: combineMode)
        uploadSelectionMask(combined, to: selTex)
    }

    func featherSelection(radius: Int) {
        guard let selTex = selectionTex, let mask = selectionMaskCPU, radius > 0 else { return }
        let feathered = PixelEngine.featherMask(mask, width: spec.width, height: spec.height, radius: radius)
        uploadSelectionMask(feathered, to: selTex)
    }

    func selectLayerOpaqueContents(layerId: UUID) {
        guard let selTex = selectionTex, let tex = layerTextures[layerId] else { return }
        let bgra = readBGRAPremultiplied(from: tex)
        let count = spec.width * spec.height
        var mask = [UInt8](repeating: 0, count: count)
        for i in 0..<count {
            mask[i] = bgra[i * 4 + 3]
        }
        uploadSelectionMask(mask, to: selTex)
    }

    func copySelectedPixelsToImage(layerId: UUID) -> UIImage? {
        guard let tex = layerTextures[layerId] else { return nil }
        var bgra = readBGRAPremultiplied(from: tex)
        if hasActiveSelection, let mask = selectionMaskCPU {
            let count = spec.width * spec.height
            for i in 0..<count {
                let m = Float(mask[i]) / 255.0
                if m < 0.005 {
                    bgra[i * 4] = 0; bgra[i * 4 + 1] = 0; bgra[i * 4 + 2] = 0; bgra[i * 4 + 3] = 0
                } else if m < 0.995 {
                    bgra[i * 4] = UInt8(Float(bgra[i * 4]) * m)
                    bgra[i * 4 + 1] = UInt8(Float(bgra[i * 4 + 1]) * m)
                    bgra[i * 4 + 2] = UInt8(Float(bgra[i * 4 + 2]) * m)
                    bgra[i * 4 + 3] = UInt8(Float(bgra[i * 4 + 3]) * m)
                }
            }
        }
        return makeUIImage(fromBGRA: bgra, width: spec.width, height: spec.height)
    }

    func clearSelectedPixels(layerId: UUID) -> UndoRecord? {
        guard hasActiveSelection, let mask = selectionMaskCPU,
              let tex = layerTextures[layerId],
              let before = snapshotCompressed(layerId: layerId) else { return nil }
        var bgra = readBGRAPremultiplied(from: tex)
        let count = spec.width * spec.height
        for i in 0..<count {
            let keep = 1.0 - (Float(mask[i]) / 255.0)
            if keep < 0.995 {
                bgra[i * 4] = UInt8(Float(bgra[i * 4]) * keep)
                bgra[i * 4 + 1] = UInt8(Float(bgra[i * 4 + 1]) * keep)
                bgra[i * 4 + 2] = UInt8(Float(bgra[i * 4 + 2]) * keep)
                bgra[i * 4 + 3] = UInt8(Float(bgra[i * 4 + 3]) * keep)
            }
        }
        writeBGRAPremultiplied(bgra, to: tex)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: layerId) else { return nil }
        return .layerPixels(layerId: layerId, before: before, after: after, dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height))
    }

    // MARK: - Text Rasterization & Canvas Resize

    func rasterizeText(_ config: TextToolConfig, color: RGBAColor, intoLayerId id: UUID) -> UndoRecord? {
        guard let tex = ensureLayerTexture(id: id),
              let before = snapshotCompressed(layerId: id) else { return nil }
        let w = spec.width
        let h = spec.height
        let size = CGSize(width: w, height: h)

        let font = Self.makeUIFont(config: config)
        let pStyle = NSMutableParagraphStyle()
        switch config.alignment {
        case .left: pStyle.alignment = .left
        case .center: pStyle.alignment = .center
        case .right: pStyle.alignment = .right
        }

        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color.uiColor,
            .paragraphStyle: pStyle,
            .kern: CGFloat(config.tracking),
        ]
        if config.hasOutline {
            attrs[.strokeColor] = color.luminance > 0.5 ? UIColor.black : UIColor.white
            attrs[.strokeWidth] = -4.0
        }
        if config.hasShadow {
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.55)
            shadow.shadowOffset = CGSize(width: 4, height: 6)
            shadow.shadowBlurRadius = 10
            attrs[.shadow] = shadow
        }

        let attrStr = NSAttributedString(string: config.text, attributes: attrs)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let maxW = CGFloat(w) * 0.90
            let bounds = attrStr.boundingRect(with: CGSize(width: maxW, height: CGFloat(h) * 0.9), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            let cx = CGFloat(config.normX) * CGFloat(w)
            let cy = CGFloat(config.normY) * CGFloat(h)
            let drawRect = CGRect(x: cx - bounds.width * 0.5, y: cy - bounds.height * 0.5, width: bounds.width + 8, height: bounds.height + 8)
            attrStr.draw(in: drawRect)
        }
        uploadImage(img, into: tex, aspectFit: false)
        compositeDirty = true
        guard let after = snapshotCompressed(layerId: id) else { return nil }
        return .layerPixels(layerId: id, before: before, after: after, dirtyRect: DirtyRect(x: 0, y: 0, width: w, height: h))
    }

    static func makeUIFont(config: TextToolConfig) -> UIFont {
        let base: UIFont
        switch config.fontFamily {
        case .system:
            base = .systemFont(ofSize: CGFloat(config.fontSize), weight: config.isBold ? .bold : .regular)
        case .serif:
            let desc = UIFont.systemFont(ofSize: CGFloat(config.fontSize), weight: config.isBold ? .bold : .regular).fontDescriptor.withDesign(.serif)
            base = desc.map { UIFont(descriptor: $0, size: CGFloat(config.fontSize)) } ?? .systemFont(ofSize: CGFloat(config.fontSize))
        case .rounded:
            let desc = UIFont.systemFont(ofSize: CGFloat(config.fontSize), weight: config.isBold ? .bold : .regular).fontDescriptor.withDesign(.rounded)
            base = desc.map { UIFont(descriptor: $0, size: CGFloat(config.fontSize)) } ?? .systemFont(ofSize: CGFloat(config.fontSize))
        case .mono:
            base = .monospacedSystemFont(ofSize: CGFloat(config.fontSize), weight: config.isBold ? .bold : .regular)
        }
        if config.isItalic, let ital = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            return UIFont(descriptor: ital, size: CGFloat(config.fontSize))
        }
        return base
    }

    func resizeCanvas(to newSpec: CanvasSpec, layers: [LayerMetadata], anchorX: Float = 0.5, anchorY: Float = 0.5) {
        let oldW = spec.width
        let oldH = spec.height
        let newW = newSpec.width
        let newH = newSpec.height
        let offsetX = Int((Float(newW - oldW) * anchorX).rounded())
        let offsetY = Int((Float(newH - oldH) * anchorY).rounded())

        var resizedBuffers: [UUID: [UInt8]] = [:]
        for layer in layers {
            guard let oldTex = layerTextures[layer.id] else { continue }
            let src = readBGRAPremultiplied(from: oldTex)
            var dst = [UInt8](repeating: 0, count: newW * newH * 4)
            let startY = max(0, offsetY)
            let endY = min(newH, oldH + offsetY)
            let startX = max(0, offsetX)
            let endX = min(newW, oldW + offsetX)
            if startY < endY && startX < endX {
                for y in startY..<endY {
                    let sy = y - offsetY
                    for x in startX..<endX {
                        let sx = x - offsetX
                        let sIdx = (sy * oldW + sx) * 4
                        let dIdx = (y * newW + x) * 4
                        dst[dIdx] = src[sIdx]
                        dst[dIdx + 1] = src[sIdx + 1]
                        dst[dIdx + 2] = src[sIdx + 2]
                        dst[dIdx + 3] = src[sIdx + 3]
                    }
                }
            }
            resizedBuffers[layer.id] = dst
        }

        self.spec = newSpec
        self.layerTextures.removeAll()
        self.compositeA = makeTexture(width: newW, height: newH)
        self.compositeB = makeTexture(width: newW, height: newH)
        self.scratchTex = makeTexture(width: newW, height: newH)
        self.scratchTex2 = makeTexture(width: newW, height: newH)
        self.liquifyOrigTex = makeTexture(width: newW, height: newH)
        self.selectionTex = makeTexture(width: newW, height: newH, format: .r8Unorm)
        self.hasActiveSelection = false
        self.selectionMaskCPU = nil
        self.lastCompositeTex = compositeA

        for layer in layers {
            if let tex = makeTexture(width: newW, height: newH) {
                if let buf = resizedBuffers[layer.id] {
                    writeBGRAPremultiplied(buf, to: tex)
                }
                layerTextures[layer.id] = tex
            }
        }
        compositeDirty = true
    }

    static func sampleImageColor(in image: UIImage, normalizedPoint: CGPoint) -> RGBAColor {
        guard let cg = image.cgImage else { return .black }
        let x = max(0, min(cg.width - 1, Int((normalizedPoint.x * CGFloat(cg.width)).rounded())))
        let y = max(0, min(cg.height - 1, Int((normalizedPoint.y * CGFloat(cg.height)).rounded())))
        var px: [UInt8] = [0, 0, 0, 0]
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: &px, width: 1, height: 1,
            bitsPerComponent: 8, bytesPerRow: 4,
            space: cs, bitmapInfo: info
        ) else { return .black }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        let a = Float(px[3]) / 255.0
        guard a > 0.01 else { return .clear }
        return RGBAColor(
            r: Float(px[0]) / 255.0 / a,
            g: Float(px[1]) / 255.0 / a,
            b: Float(px[2]) / 255.0 / a,
            a: a
        )
    }

    func invertSelection() {
        guard let selTex = selectionTex, var mask = selectionMaskCPU else { return }
        for i in 0..<mask.count {
            mask[i] = 255 &- mask[i]
        }
        uploadSelectionMask(mask, to: selTex)
    }

    func clearSelection() {
        hasActiveSelection = false
        selectionMaskCPU = nil
        if let selTex = selectionTex {
            clearTexture(selTex)
        }
    }

    private func uploadSelectionMask(_ mask: [UInt8], to selTex: MTLTexture) {
        self.selectionMaskCPU = mask
        self.hasActiveSelection = mask.contains { $0 > 127 }
        mask.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            selTex.replace(
                region: MTLRegionMake2D(0, 0, spec.width, spec.height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: spec.width
            )
        }
    }

    // MARK: - Single-CommandBuffer Zero-Stall Frame Rendering

    func renderFrame(
        to drawable: CAMetalDrawable,
        viewportSize: CGSize,
        transform: CanvasViewportTransform,
        guides: DrawingGuideSettings,
        time: Float,
        backdropColor: SIMD4<Float> = SIMD4<Float>(0.11, 0.11, 0.13, 1.0),
        predictedStamps: [BrushStamp] = []
    ) {
        guard let queue = commandQueue,
              let dispPSO = displayPSO,
              let compPSO = compositePSO,
              let cb = queue.makeCommandBuffer() else { return }

        let compTex: MTLTexture?
        if activeStrokeCacheValid,
           let activeId = activeStrokeLayerId,
           let below = belowActiveTex,
           let above = aboveActiveTex,
           let dstA = compositeA,
           let dstB = compositeB,
           let activeMeta = cachedLayers.first(where: { $0.id == activeId }),
           let activeTex = layerTextures[activeId] {
            // Fast O(1) 3-layer composite during active stroke!
            var layerToDraw = activeTex
            if !predictedStamps.isEmpty && !activeStrokeEditingMask && activeStrokeTool == .paint,
               let predTex = predictedTempTex,
               let device = device,
               let pso = activeMeta.isAlphaLocked ? paintAlphaLockPSO : paintNormalPSO,
               let selTex = selectionTex {
                if let blit = cb.makeBlitCommandEncoder() {
                    blit.copy(
                        from: activeTex, sourceSlice: 0, sourceLevel: 0,
                        sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                        sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                        to: predTex, destinationSlice: 0, destinationLevel: 0,
                        destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                    )
                    blit.endEncoding()
                }
                let gpuStamps = predictedStamps.map { $0.gpu }
                let byteLen = gpuStamps.count * MemoryLayout<BrushStampGPU>.stride
                if let buffer = gpuStamps.withUnsafeBytes({ raw -> MTLBuffer? in
                    guard let ptr = raw.baseAddress else { return nil }
                    return device.makeBuffer(bytes: ptr, length: byteLen, options: .storageModeShared)
                }) {
                    let pRPD = MTLRenderPassDescriptor()
                    pRPD.colorAttachments[0].texture = predTex
                    pRPD.colorAttachments[0].loadAction = .load
                    pRPD.colorAttachments[0].storeAction = .store
                    if let enc = cb.makeRenderCommandEncoder(descriptor: pRPD) {
                        enc.setRenderPipelineState(pso)
                        var cs = SIMD2<Float>(Float(spec.width), Float(spec.height))
                        var selE: Float = hasActiveSelection ? 1.0 : 0.0
                        enc.setVertexBuffer(buffer, offset: 0, index: 0)
                        enc.setVertexBytes(&cs, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
                        enc.setVertexBytes(&selE, length: MemoryLayout<Float>.stride, index: 2)
                        enc.setFragmentTexture(selTex, index: 0)
                        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuStamps.count)
                        enc.endEncoding()
                    }
                }
                layerToDraw = predTex
            }

            let maskTex = (activeMeta.hasMask && activeMeta.maskEnabled) ? layerMaskTextures[activeMeta.id] : nil
            let effOpacity = effectiveLayerOpacity(activeMeta)
            if activeMeta.isVisible {
                encodeCompositePass(
                    cb: cb, pso: compPSO,
                    base: below, top: layerToDraw, clipMask: nil, layerMask: maskTex, dst: dstA,
                    opacity: effOpacity, blendMode: activeMeta.blendMode.rawValue
                )
            } else {
                if let blit = cb.makeBlitCommandEncoder() {
                    blit.copy(from: below, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                              sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                              to: dstA, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
                    blit.endEncoding()
                }
            }
            encodeCompositePass(
                cb: cb, pso: compPSO,
                base: dstA, top: above, clipMask: nil, layerMask: nil, dst: dstB,
                opacity: 1.0, blendMode: BlendMode.normal.rawValue
            )
            compTex = dstB
            lastCompositeTex = dstB
            compositeDirty = false
        } else if compositeDirty {
            compTex = encodeFullComposite(cb: cb)
            lastCompositeTex = compTex
            compositeDirty = false
        } else {
            compTex = lastCompositeTex
        }

        guard let finalComp = compTex else {
            cb.commit()
            return
        }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(backdropColor.x), green: Double(backdropColor.y), blue: Double(backdropColor.z), alpha: 1.0
        )
        rpd.colorAttachments[0].storeAction = .store

        var u = DisplayUniformsCPU(
            viewportSize: SIMD2<Float>(Float(viewportSize.width), Float(viewportSize.height)),
            canvasSize: SIMD2<Float>(Float(spec.width), Float(spec.height)),
            panOffset: SIMD2<Float>(Float(transform.panOffset.width), Float(transform.panOffset.height)),
            zoomScale: Float(transform.zoomScale),
            rotationRad: Float(transform.rotationRad),
            timeSec: time,
            showSelection: hasActiveSelection ? 1 : 0,
            guideEnabled: guides.isEnabled ? 1 : 0,
            guideType: guides.type.rawValue,
            guideGridSize: guides.gridSize,
            guideRadialSegments: Int32(guides.radialSegments),
            guideOpacity: guides.opacity,
            guideLineThickness: guides.lineThickness,
            guideColor: SIMD4<Float>(guides.color.r, guides.color.g, guides.color.b, guides.color.a),
            bgColor: SIMD4<Float>(cachedBgColor.r, cachedBgColor.g, cachedBgColor.b, cachedBgColor.a),
            bgVisible: cachedBgVisible ? 1 : 0,
            vp1: SIMD2<Float>(guides.vanishingPoint1X, guides.vanishingPoint1Y),
            vp2: SIMD2<Float>(guides.vanishingPoint2X, guides.vanishingPoint2Y),
            backdropColor: backdropColor
        )

        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(dispPSO)
            enc.setFragmentTexture(finalComp, index: 0)
            enc.setFragmentTexture(selectionTex ?? finalComp, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<DisplayUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cb.present(drawable)
        cb.commit()
    }

    private func effectiveLayerOpacity(_ meta: LayerMetadata) -> Float {
        guard let gid = meta.groupId, let grp = cachedGroups.first(where: { $0.id == gid }) else {
            return meta.opacity
        }
        return grp.isVisible ? (meta.opacity * grp.opacity) : 0.0
    }

    private func isLayerEffectivelyVisible(_ meta: LayerMetadata) -> Bool {
        guard meta.isVisible else { return false }
        if let gid = meta.groupId, let grp = cachedGroups.first(where: { $0.id == gid }) {
            return grp.isVisible
        }
        return true
    }

    private func encodeThreeLayerCache(cb: MTLCommandBuffer, activeLayerId: UUID) {
        guard let pso = compositePSO,
              let below = belowActiveTex,
              let above = aboveActiveTex,
              let tmp = compositeA,
              let activeIdx = cachedLayers.firstIndex(where: { $0.id == activeLayerId }) else {
            activeStrokeCacheValid = false
            return
        }
        // Only use 3-layer cache if no clipping mask depends on active layer (keeps clipping exact!)
        let hasClipOnActive = cachedLayers.dropFirst(activeIdx + 1).contains { $0.isClippingMask }
        if cachedLayers[activeIdx].isClippingMask || hasClipOnActive {
            activeStrokeCacheValid = false
            return
        }

        // Clear below and above
        for t in [below, above] {
            let clr = MTLRenderPassDescriptor()
            clr.colorAttachments[0].texture = t
            clr.colorAttachments[0].loadAction = .clear
            clr.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            clr.colorAttachments[0].storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: clr) { enc.endEncoding() }
        }

        var src = below
        var dst = tmp
        var lastNonClip: MTLTexture?
        if activeIdx > 0 {
            for meta in cachedLayers[0..<activeIdx] {
                if !meta.isClippingMask { lastNonClip = layerTextures[meta.id] }
                guard isLayerEffectivelyVisible(meta), let topTex = layerTextures[meta.id] else { continue }
                let clipMask = meta.isClippingMask ? lastNonClip : nil
                let lMask = (meta.hasMask && meta.maskEnabled) ? layerMaskTextures[meta.id] : nil
                encodeCompositePass(
                    cb: cb, pso: pso, base: src, top: topTex, clipMask: clipMask, layerMask: lMask, dst: dst,
                    opacity: effectiveLayerOpacity(meta), blendMode: meta.blendMode.rawValue
                )
                swap(&src, &dst)
            }
            if src !== below, let blit = cb.makeBlitCommandEncoder() {
                blit.copy(from: src, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                          sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                          to: below, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
                blit.endEncoding()
            }
        }

        src = above
        dst = tmp
        lastNonClip = nil
        if activeIdx + 1 < cachedLayers.count {
            for meta in cachedLayers[(activeIdx + 1)...] {
                if !meta.isClippingMask { lastNonClip = layerTextures[meta.id] }
                guard isLayerEffectivelyVisible(meta), let topTex = layerTextures[meta.id] else { continue }
                let clipMask = meta.isClippingMask ? lastNonClip : nil
                let lMask = (meta.hasMask && meta.maskEnabled) ? layerMaskTextures[meta.id] : nil
                encodeCompositePass(
                    cb: cb, pso: pso, base: src, top: topTex, clipMask: clipMask, layerMask: lMask, dst: dst,
                    opacity: effectiveLayerOpacity(meta), blendMode: meta.blendMode.rawValue
                )
                swap(&src, &dst)
            }
            if src !== above, let blit = cb.makeBlitCommandEncoder() {
                blit.copy(from: src, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                          sourceSize: MTLSize(width: spec.width, height: spec.height, depth: 1),
                          to: above, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
                blit.endEncoding()
            }
        }
        activeStrokeCacheValid = true
    }

    private func encodeFullComposite(cb: MTLCommandBuffer) -> MTLTexture? {
        guard let pso = compositePSO,
              let texA = compositeA,
              let texB = compositeB else { return nil }

        let clearPass = MTLRenderPassDescriptor()
        clearPass.colorAttachments[0].texture = texA
        clearPass.colorAttachments[0].loadAction = .clear
        clearPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        clearPass.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: clearPass) {
            enc.endEncoding()
        }

        var src = texA
        var dst = texB
        var lastNonClippingTex: MTLTexture?

        for meta in cachedLayers {
            if !meta.isClippingMask {
                lastNonClippingTex = layerTextures[meta.id]
            }
            guard isLayerEffectivelyVisible(meta), let topTex = layerTextures[meta.id] else { continue }
            let clipMask = meta.isClippingMask ? lastNonClippingTex : nil
            let layerMask = (meta.hasMask && meta.maskEnabled) ? layerMaskTextures[meta.id] : nil
            encodeCompositePass(
                cb: cb, pso: pso,
                base: src, top: topTex, clipMask: clipMask, layerMask: layerMask, dst: dst,
                opacity: effectiveLayerOpacity(meta),
                blendMode: meta.blendMode.rawValue
            )
            swap(&src, &dst)
        }
        return src
    }

    private func ensureCompositeReady() -> MTLTexture? {
        if compositeDirty {
            rebuildCompositeSync()
        }
        return lastCompositeTex
    }

    private func rebuildCompositeSync() {
        guard let queue = commandQueue, let cb = queue.makeCommandBuffer() else { return }
        lastCompositeTex = encodeFullComposite(cb: cb)
        cb.commit()
        cb.waitUntilCompleted()
        compositeDirty = false
    }

    private func encodeCompositePass(
        cb: MTLCommandBuffer,
        pso: MTLRenderPipelineState,
        base: MTLTexture,
        top: MTLTexture,
        clipMask: MTLTexture?,
        layerMask: MTLTexture? = nil,
        dst: MTLTexture,
        opacity: Float,
        blendMode: Int32
    ) {
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = dst
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        var u = CompositeUniformsCPU(
            opacity: opacity,
            blendMode: blendMode,
            hasClipMask: clipMask != nil ? 1 : 0,
            hasLayerMask: layerMask != nil ? 1 : 0
        )
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(base, index: 0)
            enc.setFragmentTexture(top, index: 1)
            enc.setFragmentTexture(clipMask ?? top, index: 2)
            enc.setFragmentTexture(layerMask ?? top, index: 3)
            enc.setFragmentBytes(&u, length: MemoryLayout<CompositeUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
    }

    private func encodeFilterPass(
        cb: MTLCommandBuffer,
        pso: MTLRenderPipelineState,
        src: MTLTexture,
        dst: MTLTexture,
        uniforms: inout AdjustmentUniformsCPU
    ) {
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = dst
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(src, index: 0)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<AdjustmentUniformsCPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
    }

    // MARK: - Compression & Undo Snapshots

    func snapshotCompressed(layerId: UUID) -> Data? {
        guard let tex = layerTextures[layerId] else { return nil }
        let bytes = readBGRAPremultiplied(from: tex)
        return compressData(bytes)
    }

    func restoreCompressed(_ data: Data, toLayerId layerId: UUID) {
        guard let tex = ensureLayerTexture(id: layerId),
              let raw = decompressData(data) else { return }
        writeBGRAPremultiplied(raw, to: tex)
        compositeDirty = true
    }

    private func compressData(_ raw: [UInt8]) -> Data? {
        guard !raw.isEmpty else { return nil }
        let dstCapacity = raw.count + 65536
        var dst = [UInt8](repeating: 0, count: dstCapacity)
        let compressedSize = raw.withUnsafeBytes { srcBuf -> Int in
            guard let srcPtr = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_encode_buffer(
                &dst, dstCapacity,
                srcPtr, raw.count,
                nil,
                COMPRESSION_LZFSE
            )
        }
        if compressedSize > 0 {
            return Data(dst.prefix(compressedSize))
        }
        return Data(raw)
    }

    private func decompressData(_ data: Data) -> [UInt8]? {
        let expected = spec.width * spec.height * 4
        if data.count == expected {
            return [UInt8](data)
        }
        var dst = [UInt8](repeating: 0, count: expected)
        let decodedSize = data.withUnsafeBytes { srcBuf -> Int in
            guard let srcPtr = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_decode_buffer(
                &dst, expected,
                srcPtr, data.count,
                nil,
                COMPRESSION_LZFSE
            )
        }
        return decodedSize == expected ? dst : nil
    }

    // MARK: - CPU <-> GPU Pixel Transfer & Export

    private func readBGRAPremultiplied(from tex: MTLTexture) -> [UInt8] {
        let w = tex.width
        let h = tex.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&buf, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return buf
    }

    private func writeBGRAPremultiplied(_ bytes: [UInt8], to tex: MTLTexture) {
        bytes.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            tex.replace(
                region: MTLRegionMake2D(0, 0, tex.width, tex.height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: tex.width * 4
            )
        }
    }

    private func uploadImage(_ image: UIImage, into tex: MTLTexture, aspectFit: Bool = false) {
        guard let cg = image.cgImage else { return }
        let w = tex.width
        let h = tex.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: info
        ) else { return }

        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        if aspectFit {
            let iw = CGFloat(cg.width)
            let ih = CGFloat(cg.height)
            let scale = min(CGFloat(w) / max(1, iw), CGFloat(h) / max(1, ih))
            let dw = iw * scale
            let dh = ih * scale
            ctx.draw(cg, in: CGRect(x: (CGFloat(w) - dw) * 0.5, y: (CGFloat(h) - dh) * 0.5, width: dw, height: dh))
        } else {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        writeBGRAPremultiplied(pixels, to: tex)
    }

    private func makeUIImage(fromBGRA bytes: [UInt8], width: Int, height: Int, includeBackground: Bool = false) -> UIImage? {
        var finalBytes = bytes
        if includeBackground && cachedBgVisible {
            let br = Float(cachedBgColor.r8)
            let bg = Float(cachedBgColor.g8)
            let bb = Float(cachedBgColor.b8)
            let ba = cachedBgColor.a
            var i = 0
            while i + 3 < finalBytes.count {
                let fa = Float(finalBytes[i + 3]) / 255.0
                finalBytes[i] = UInt8(min(255, Int((Float(finalBytes[i]) + bb * ba * (1 - fa)).rounded())))
                finalBytes[i + 1] = UInt8(min(255, Int((Float(finalBytes[i + 1]) + bg * ba * (1 - fa)).rounded())))
                finalBytes[i + 2] = UInt8(min(255, Int((Float(finalBytes[i + 2]) + br * ba * (1 - fa)).rounded())))
                finalBytes[i + 3] = UInt8(min(255, Int(((fa + ba * (1 - fa)) * 255.0).rounded())))
                i += 4
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: Data(finalBytes) as CFData),
              let cg = CGImage(
                  width: width, height: height,
                  bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: cs,
                  bitmapInfo: CGBitmapInfo(rawValue: info),
                  provider: provider, decode: nil,
                  shouldInterpolate: true, intent: .defaultIntent
              ) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    func exportLayerPNGData(layerId: UUID) -> Data? {
        guard let tex = layerTextures[layerId] else { return nil }
        let bgra = readBGRAPremultiplied(from: tex)
        return makeUIImage(fromBGRA: bgra, width: tex.width, height: tex.height)?.pngData()
    }

    func exportFlattenedImage(includeBackground: Bool) -> UIImage? {
        guard let comp = ensureCompositeReady() else { return nil }
        let bgra = readBGRAPremultiplied(from: comp)
        return makeUIImage(fromBGRA: bgra, width: comp.width, height: comp.height, includeBackground: includeBackground)
    }

    func makeThumbnail(layerId: UUID, maxSize: CGFloat = 96) -> UIImage? {
        guard let tex = layerTextures[layerId] else { return nil }
        return makeFastGPUThumbnail(from: tex)
    }

    /// Ultra-fast 1-pass GPU downscale into 128×128 texture (~64 KB readback instead of 16 MB).
    private func makeFastGPUThumbnail(from srcTex: MTLTexture) -> UIImage? {
        guard let queue = commandQueue,
              let pso = downscalePSO,
              let dst = thumbScratchTex,
              let cb = queue.makeCommandBuffer() else { return nil }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = dst
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(srcTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        let bgra = readBGRAPremultiplied(from: dst)
        return makeUIImage(fromBGRA: bgra, width: dst.width, height: dst.height)
    }

    func makeCanvasThumbnail(maxDimension: CGFloat = 512) -> UIImage? {
        guard let full = exportFlattenedImage(includeBackground: true) else { return nil }
        return resizeImage(full, maxDimension: maxDimension)
    }

    private func resizeImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let sz = image.size
        let maxSide = max(sz.width, sz.height)
        guard maxSide > maxDimension else { return image }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: max(1, (sz.width * scale).rounded()), height: max(1, (sz.height * scale).rounded()))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
#endif

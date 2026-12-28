#if canImport(SwiftUI) && canImport(UIKit) && canImport(Metal) && canImport(QuartzCore)
import Metal
import VellumCore
import QuartzCore
import SwiftUI
import UIKit

/// Lightweight standalone Metal drawing pad inside Brush Studio.
/// Renders the EXACT GPU shader (`MetalShaders.source`) for both automatic demo strokes
/// and direct live Apple Pencil / finger sketching.
final class BrushPadMetalTouchView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private var stampPSO: MTLRenderPipelineState?
    private var displayPSO: MTLRenderPipelineState?
    private var padTex: MTLTexture?
    private var dummySelectionTex: MTLTexture?

    private let padWidth = 1024
    private let padHeight = 512

    var brush: BrushPreset = BrushLibrary.builtInPresets[0]
    var primaryColor: RGBAColor = .white
    var secondaryColor: RGBAColor = RGBAColor(hex: "#0A84FF")
    var previewSize: Float = 0.42
    var previewOpacity: Float = 1.0
    var isDarkPad: Bool = true
    var hasUserStrokes: Bool = false

    private var activeInterpolator: StrokeInterpolator?
    private var isDrawing = false
    private var lastDemoHash: Int = 0

    override init(frame: CGRect) {
        self.device = MTLCreateSystemDefaultDevice()
        self.commandQueue = self.device?.makeCommandQueue()
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        self.device = MTLCreateSystemDefaultDevice()
        self.commandQueue = self.device?.makeCommandQueue()
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isMultipleTouchEnabled = false
        isOpaque = true
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.device = device
        buildPipelines()
        allocateTextures()
        renderDemoStroke()
    }

    private func buildPipelines() {
        guard let device else { return }
        let extraShader = #"""

fragment float4 brushPadDisplayFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> padTex [[texture(0)]],
    constant float4 &bgColor [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 p = padTex.sample(s, in.uv);
    float3 rgb = p.rgb + bgColor.rgb * (1.0 - p.a);
    return float4(rgb, 1.0);
}
"""#
        do {
            let lib = try device.makeLibrary(source: MetalShaders.source + extraShader, options: nil)
            guard
                let stampVert = lib.makeFunction(name: "brushStampVertex"),
                let stampFrag = lib.makeFunction(name: "brushStampFragment"),
                let fullVert = lib.makeFunction(name: "fullscreenVertex"),
                let dispFrag = lib.makeFunction(name: "brushPadDisplayFragment")
            else { return }

            let sDesc = MTLRenderPipelineDescriptor()
            sDesc.vertexFunction = stampVert
            sDesc.fragmentFunction = stampFrag
            let att = sDesc.colorAttachments[0]!
            att.pixelFormat = .bgra8Unorm
            att.isBlendingEnabled = true
            att.rgbBlendOperation = .add
            att.alphaBlendOperation = .add
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            stampPSO = try device.makeRenderPipelineState(descriptor: sDesc)

            let dDesc = MTLRenderPipelineDescriptor()
            dDesc.vertexFunction = fullVert
            dDesc.fragmentFunction = dispFrag
            dDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            dDesc.colorAttachments[0].isBlendingEnabled = false
            displayPSO = try device.makeRenderPipelineState(descriptor: dDesc)
        } catch {
            print("[Vellum] BrushPad shader compile failed: \(error)")
        }
    }

    private func allocateTextures() {
        guard let device else { return }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: padWidth, height: padHeight, mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        padTex = device.makeTexture(descriptor: desc)

        let selDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false
        )
        selDesc.usage = [.shaderRead]
        selDesc.storageMode = .shared
        dummySelectionTex = device.makeTexture(descriptor: selDesc)
        var white: [UInt8] = [255]
        dummySelectionTex?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &white, bytesPerRow: 1)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? UIScreen.main.scale
        metalLayer.contentsScale = scale
        let size = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
        presentFrame()
    }

    func updateParameters(
        brush: BrushPreset,
        primaryColor: RGBAColor,
        secondaryColor: RGBAColor,
        previewSize: Float,
        previewOpacity: Float,
        isDarkPad: Bool,
        clearTrigger: Int,
        demoTrigger: Int,
        lastClear: inout Int,
        lastDemo: inout Int
    ) {
        self.brush = brush
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.previewSize = previewSize
        self.previewOpacity = previewOpacity
        let bgChanged = self.isDarkPad != isDarkPad
        self.isDarkPad = isDarkPad

        if clearTrigger != lastClear {
            lastClear = clearTrigger
            clearPad()
            return
        }
        if demoTrigger != lastDemo {
            lastDemo = demoTrigger
            hasUserStrokes = false
            renderDemoStroke()
            return
        }

        var hasher = Hasher()
        hasher.combine(brush)
        hasher.combine(primaryColor)
        hasher.combine(secondaryColor)
        hasher.combine(previewSize)
        hasher.combine(previewOpacity)
        let h = hasher.finalize()
        if h != lastDemoHash {
            lastDemoHash = h
            if !hasUserStrokes {
                renderDemoStroke()
            }
        } else if bgChanged {
            presentFrame()
        }
    }

    func clearPad() {
        hasUserStrokes = false
        clearTexture()
        presentFrame()
    }

    func renderDemoStroke() {
        clearTexture()
        let effectiveColor = isDarkPad && primaryColor.luminance < 0.08 ? RGBAColor.white :
            (!isDarkPad && primaryColor.luminance > 0.92 ? RGBAColor(hex: "#1C1C22") : primaryColor)
        let interp = StrokeInterpolator(
            preset: brush,
            normalizedSize: previewSize,
            normalizedOpacity: previewOpacity,
            color: effectiveColor,
            secondaryColor: secondaryColor,
            canvasWidth: Float(padWidth),
            canvasHeight: Float(padHeight)
        )

        var pts: [StrokePoint] = []
        let count = 90
        let w = Float(padWidth)
        let h = Float(padHeight)
        for i in 0..<count {
            let t = Float(i) / Float(count - 1)
            let x = w * (0.09 + t * 0.82)
            let y = h * (0.50 + sin(t * .pi * 2.15) * 0.28)
            // Ramp pressure gently from light -> heavy -> light to showcase pressure curve & taper
            let force = 0.14 + 0.84 * pow(sin(t * .pi), 0.72)
            // Simulate subtle tilt variation
            let alt = Float.pi * (0.28 + 0.22 * cos(t * .pi))
            let ts = Double(t) * 0.75
            pts.append(StrokePoint(x: x, y: y, force: force, altitude: alt, azimuth: 0.4, timestamp: ts, isStylus: true))
        }
        let stamps = interp.generateStamps(for: pts, applySymmetry: false)
        drawStamps(stamps)
        presentFrame()
    }

    // MARK: - Live Drawing on Pad

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if !hasUserStrokes {
            hasUserStrokes = true
            clearTexture()
        }
        let effectiveColor = isDarkPad && primaryColor.luminance < 0.08 ? RGBAColor.white :
            (!isDarkPad && primaryColor.luminance > 0.92 ? RGBAColor(hex: "#1C1C22") : primaryColor)
        let interp = StrokeInterpolator(
            preset: brush,
            normalizedSize: previewSize,
            normalizedOpacity: previewOpacity,
            color: effectiveColor,
            secondaryColor: secondaryColor,
            canvasWidth: Float(padWidth),
            canvasHeight: Float(padHeight)
        )
        activeInterpolator = interp
        isDrawing = true
        let stamps = interp.begin(at: makePoint(from: touch))
        drawStamps(stamps)
        presentFrame()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isDrawing, let touch = touches.first, let interp = activeInterpolator else { return }
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        var stamps: [BrushStamp] = []
        for ct in coalesced {
            stamps.append(contentsOf: interp.append(makePoint(from: ct)))
        }
        if !stamps.isEmpty {
            drawStamps(stamps)
            presentFrame()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch()
    }

    private func finishTouch() {
        guard isDrawing else { return }
        if let tail = activeInterpolator?.finish(), !tail.isEmpty {
            drawStamps(tail)
            presentFrame()
        }
        activeInterpolator = nil
        isDrawing = false
    }

    private func makePoint(from touch: UITouch) -> StrokePoint {
        let p = touch.location(in: self)
        let sx = Float(padWidth) / Float(max(1, bounds.width))
        let sy = Float(padHeight) / Float(max(1, bounds.height))
        let isStylus = touch.type == .pencil
        let force: Float
        if touch.maximumPossibleForce > 0 && touch.force > 0 {
            force = Float(touch.force / touch.maximumPossibleForce)
        } else {
            force = 0.72
        }
        let alt = isStylus ? Float(touch.altitudeAngle) : Float.pi * 0.5
        let azi = isStylus ? Float(touch.azimuthAngle(in: self)) : 0
        return StrokePoint(x: Float(p.x) * sx, y: Float(p.y) * sy, force: force, altitude: alt, azimuth: azi, timestamp: touch.timestamp, isStylus: isStylus)
    }

    // MARK: - Metal Rendering

    private func clearTexture() {
        guard let queue = commandQueue, let tex = padTex, let cb = queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
    }

    private func drawStamps(_ stamps: [BrushStamp]) {
        guard !stamps.isEmpty,
              let device, let queue = commandQueue, let tex = padTex,
              let pso = stampPSO, let selTex = dummySelectionTex else { return }

        let gpuStamps = stamps.map { $0.gpu }
        let byteLen = gpuStamps.count * MemoryLayout<BrushStampGPU>.stride
        guard let buffer = gpuStamps.withUnsafeBytes({ raw -> MTLBuffer? in
            guard let ptr = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: ptr, length: byteLen, options: .storageModeShared)
        }) else { return }

        guard let cb = queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex
        rpd.colorAttachments[0].loadAction = .load
        rpd.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            var canvasSize = SIMD2<Float>(Float(padWidth), Float(padHeight))
            var selEnabled: Float = 0.0
            enc.setVertexBuffer(buffer, offset: 0, index: 0)
            enc.setVertexBytes(&canvasSize, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            enc.setVertexBytes(&selEnabled, length: MemoryLayout<Float>.stride, index: 2)
            enc.setFragmentTexture(selTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuStamps.count)
            enc.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
    }

    private func presentFrame() {
        guard bounds.width > 1, bounds.height > 1,
              let queue = commandQueue, let tex = padTex,
              let pso = displayPSO, let drawable = metalLayer.nextDrawable(),
              let cb = queue.makeCommandBuffer() else { return }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .clear
        let bg = isDarkPad
            ? SIMD4<Float>(0.09, 0.09, 0.11, 1.0)
            : SIMD4<Float>(0.94, 0.94, 0.96, 1.0)
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: Double(bg.x), green: Double(bg.y), blue: Double(bg.z), alpha: 1.0)
        rpd.colorAttachments[0].storeAction = .store

        if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pso)
            enc.setFragmentTexture(tex, index: 0)
            var bgColor = bg
            enc.setFragmentBytes(&bgColor, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        cb.present(drawable)
        cb.commit()
    }
}

struct BrushPreviewMetalView: UIViewRepresentable {
    let brush: BrushPreset
    let primaryColor: RGBAColor
    let secondaryColor: RGBAColor
    let previewSize: Float
    let previewOpacity: Float
    let isDarkPad: Bool
    let clearTrigger: Int
    let demoTrigger: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastClear: Int = 0
        var lastDemo: Int = 0
    }

    func makeUIView(context: Context) -> BrushPadMetalTouchView {
        let view = BrushPadMetalTouchView(frame: .zero)
        view.updateParameters(
            brush: brush,
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            previewSize: previewSize,
            previewOpacity: previewOpacity,
            isDarkPad: isDarkPad,
            clearTrigger: clearTrigger,
            demoTrigger: demoTrigger,
            lastClear: &context.coordinator.lastClear,
            lastDemo: &context.coordinator.lastDemo
        )
        return view
    }

    func updateUIView(_ uiView: BrushPadMetalTouchView, context: Context) {
        uiView.updateParameters(
            brush: brush,
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            previewSize: previewSize,
            previewOpacity: previewOpacity,
            isDarkPad: isDarkPad,
            clearTrigger: clearTrigger,
            demoTrigger: demoTrigger,
            lastClear: &context.coordinator.lastClear,
            lastDemo: &context.coordinator.lastDemo
        )
    }
}
#endif

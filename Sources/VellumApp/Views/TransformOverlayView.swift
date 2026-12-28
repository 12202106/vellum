#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

/// Interactive bounding-box overlay with 8 corner/edge scale handles, rotation handle,
/// and golden magnetic snapping guides when Transform mode is active.
struct TransformOverlayView: View {
    @EnvironmentObject private var store: StudioStore
    let viewSize: CGSize

    @State private var dragStartTF: LayerTransformState?
    @State private var dragStartAngle: CGFloat?
    @State private var snapCenterX = false
    @State private var snapCenterY = false
    @State private var snapAngleDeg: Int?

    var body: some View {
        let tf = store.transformState
        let cw = CGFloat(store.spec.width)
        let ch = CGFloat(store.spec.height)
        let zoom = store.viewportTransform.zoomScale
        let canvasCenterCanvas = CGPoint(x: cw * 0.5 + CGFloat(tf.translateX), y: ch * 0.5 + CGFloat(tf.translateY))
        let screenCenter = store.viewportTransform.viewPoint(from: canvasCenterCanvas, viewSize: viewSize, canvasSize: CGSize(width: cw, height: ch))
        let boxW = max(36, cw * zoom * CGFloat(tf.scaleX))
        let boxH = max(36, ch * zoom * CGFloat(tf.scaleY))
        let totalAngle = Angle(radians: Double(store.viewportTransform.rotationRad) + Double(tf.rotationRad))

        ZStack {
            // Golden magnetic center snapping lines
            if snapCenterX {
                Rectangle()
                    .fill(Color.yellow)
                    .frame(width: 1.5, height: viewSize.height)
                    .position(x: viewSize.width * 0.5, y: viewSize.height * 0.5)
                    .allowsHitTesting(false)
            }
            if snapCenterY {
                Rectangle()
                    .fill(Color.yellow)
                    .frame(width: viewSize.width, height: 1.5)
                    .position(x: viewSize.width * 0.5, y: viewSize.height * 0.5)
                    .allowsHitTesting(false)
            }

            // Transformed bounding box + handles
            ZStack {
                Rectangle()
                    .stroke(StudioTheme.accent, style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                    .frame(width: boxW, height: boxH)

                // Top rotation stem + green handle
                Path { p in
                    p.move(to: CGPoint(x: 0, y: -boxH * 0.5))
                    p.addLine(to: CGPoint(x: 0, y: -boxH * 0.5 - 32))
                }
                .stroke(Color.green.opacity(0.85), lineWidth: 1.8)

                Circle()
                    .fill(Color.green)
                    .frame(width: 18, height: 18)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .offset(x: 0, y: -boxH * 0.5 - 32)
                    .gesture(
                        DragGesture(coordinateSpace: .named("StudioSpace"))
                            .onChanged { val in
                                let ang = atan2(val.location.y - screenCenter.y, val.location.x - screenCenter.x)
                                if dragStartTF == nil {
                                    dragStartTF = store.transformState
                                    dragStartAngle = ang
                                }
                                guard let startTF = dragStartTF, let sAng = dragStartAngle else { return }
                                var rawRad = startTF.rotationRad + Float(ang - sAng)
                                // Snap gently to 45° multiples
                                let deg = rawRad * 180.0 / .pi
                                let nearest = (deg / 45.0).rounded() * 45.0
                                if abs(deg - nearest) < 4.5 {
                                    rawRad = nearest * .pi / 180.0
                                    snapAngleDeg = Int(nearest)
                                } else {
                                    snapAngleDeg = nil
                                }
                                var next = startTF
                                next.rotationRad = rawRad
                                store.updateTransform(next)
                            }
                            .onEnded { _ in
                                dragStartTF = nil
                                dragStartAngle = nil
                                snapAngleDeg = nil
                            }
                    )

                // 4 Corner uniform scale handles
                cornerHandle(x: -boxW * 0.5, y: -boxH * 0.5)
                cornerHandle(x:  boxW * 0.5, y: -boxH * 0.5)
                cornerHandle(x: -boxW * 0.5, y:  boxH * 0.5)
                cornerHandle(x:  boxW * 0.5, y:  boxH * 0.5)

                // 4 Edge midpoint stretch handles
                edgeHandle(x: 0, y: -boxH * 0.5, horizontal: true)
                edgeHandle(x: 0, y:  boxH * 0.5, horizontal: true)
                edgeHandle(x: -boxW * 0.5, y: 0, horizontal: false)
                edgeHandle(x:  boxW * 0.5, y: 0, horizontal: false)
            }
            .rotationEffect(totalAngle)
            .position(screenCenter)
            .onChange(of: store.transformState.translateX) { val in
                snapCenterX = abs(val) < 12
            }
            .onChange(of: store.transformState.translateY) { val in
                snapCenterY = abs(val) < 12
            }

            if let deg = snapAngleDeg {
                Text("\(deg)°")
                    .font(.caption.monospacedDigit().bold())
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.yellow)
                    .clipShape(Capsule())
                    .position(x: screenCenter.x, y: max(80, screenCenter.y - boxH * 0.5 - 58))
                    .allowsHitTesting(false)
            }
        }
    }

    private func cornerHandle(x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(.white)
            .frame(width: 16, height: 16)
            .overlay(Circle().stroke(StudioTheme.accent, lineWidth: 2))
            .shadow(color: .black.opacity(0.45), radius: 3)
            .offset(x: x, y: y)
            .gesture(
                DragGesture()
                    .onChanged { g in
                        if dragStartTF == nil { dragStartTF = store.transformState }
                        guard let base = dragStartTF else { return }
                        let signX: CGFloat = x < 0 ? -1 : 1
                        let signY: CGFloat = y < 0 ? -1 : 1
                        let delta = (g.translation.width * signX + g.translation.height * signY) * 0.004
                        let newScale = max(0.15, min(4.0, base.scaleX + Float(delta)))
                        var next = base
                        next.scaleX = newScale
                        next.scaleY = newScale
                        store.updateTransform(next)
                    }
                    .onEnded { _ in dragStartTF = nil }
            )
    }

    private func edgeHandle(x: CGFloat, y: CGFloat, horizontal: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(.white)
            .frame(width: horizontal ? 20 : 8, height: horizontal ? 8 : 20)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(StudioTheme.accent, lineWidth: 1.5))
            .offset(x: x, y: y)
            .gesture(
                DragGesture()
                    .onChanged { g in
                        if dragStartTF == nil { dragStartTF = store.transformState }
                        guard let base = dragStartTF else { return }
                        var next = base
                        if horizontal {
                            let sign: CGFloat = y < 0 ? -1 : 1
                            next.scaleY = max(0.15, min(4.0, base.scaleY + Float(g.translation.height * sign * 0.005)))
                        } else {
                            let sign: CGFloat = x < 0 ? -1 : 1
                            next.scaleX = max(0.15, min(4.0, base.scaleX + Float(g.translation.width * sign * 0.005)))
                        }
                        store.updateTransform(next)
                    }
                    .onEnded { _ in dragStartTF = nil }
            )
    }
}
#endif

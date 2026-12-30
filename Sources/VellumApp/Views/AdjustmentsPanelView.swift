#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

struct AdjustmentsMenuPopover: View {
    @EnvironmentObject private var store: StudioStore
    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("调整与特效", "Adjustments", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().background(StudioTheme.subtleBorder)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(AdjustmentKind.allCases) { kind in
                        Button {
                            store.openAdjustment(kind)
                            Haptics.selection(store.preferences.hapticsEnabled)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: kind.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(StudioTheme.accent)
                                    .frame(width: 24)
                                Text(isZH ? kind.titleZH : kind.titleEN)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(StudioTheme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(StudioTheme.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(StudioTheme.cardSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    Divider().background(StudioTheme.subtleBorder).padding(.vertical, 4)

                    // Interactive GPU Liquify Warp
                    Button {
                        store.openLiquify()
                        Haptics.medium(store.preferences.hapticsEnabled)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.purple)
                                .frame(width: 24)
                            Text(L10n.t("液化变形 (Liquify)", "Liquify", isZH: isZH))
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(StudioTheme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(StudioTheme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(Color.purple.opacity(0.24))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(10)
            }
        }
    }
}

struct AdjustmentsBottomBar: View {
    @EnvironmentObject private var store: StudioStore
    @State private var cbTone: ColorBalanceTone = .midtones
    @State private var curveChannel: CurveChannel = .master

    private var isZH: Bool { store.isZH }
    private var kind: AdjustmentKind { store.adjustmentParams.activeKind }

    var body: some View {
        VStack(spacing: 10) {
            // Header with Split Preview toggle + Cancel / Apply
            HStack(spacing: 10) {
                Text(isZH ? kind.titleZH : kind.titleEN)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.textPrimary)
                    .lineLimit(1)

                Spacer()

                Button {
                    var p = store.adjustmentParams
                    p.splitPreviewPosition = p.splitPreviewPosition < 0.99 ? 1.0 : 0.5
                    store.updateAdjustments(p)
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(store.adjustmentParams.splitPreviewPosition < 0.99 ? .white : StudioTheme.textPrimary)
                        .padding(6)
                        .background(store.adjustmentParams.splitPreviewPosition < 0.99 ? StudioTheme.accent : StudioTheme.elevatedSurface)
                        .clipShape(Circle())
                }

                Button(L10n.t("取消", "Cancel", isZH: isZH)) { store.cancelAdjustments() }
                    .font(.subheadline)
                    .foregroundColor(StudioTheme.textSecondary)

                Button(L10n.t("应用", "Apply", isZH: isZH)) { store.commitAdjustments() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.accent)
            }

            if store.adjustmentParams.splitPreviewPosition < 0.99 {
                sliderRow(L10n.t("对比分割", "Split", isZH: isZH),
                          Binding(
                            get: { Double(store.adjustmentParams.splitPreviewPosition) },
                            set: { var p = store.adjustmentParams; p.splitPreviewPosition = Float($0); store.updateAdjustments(p) }
                          ), range: 0.05...0.95)
            }

            controlsForActiveKind
        }
        .padding(14)
        .frame(maxWidth: 440)
        .studioGlassRoundedRect(cornerRadius: 20)
        .padding(.horizontal, 14)
    }

    @ViewBuilder
    private var controlsForActiveKind: some View {
        switch kind {
        case .hsb:
            sliderRow(L10n.t("色相", "Hue", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.hueShift) },
                              set: { var p = store.adjustmentParams; p.hueShift = Float($0); store.updateAdjustments(p) }),
                      range: -0.5...0.5)
            sliderRow(L10n.t("饱和度", "Sat", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.saturation) },
                              set: { var p = store.adjustmentParams; p.saturation = Float($0); store.updateAdjustments(p) }),
                      range: 0...2.0)
            sliderRow(L10n.t("亮度", "Bright", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.brightness) },
                              set: { var p = store.adjustmentParams; p.brightness = Float($0); store.updateAdjustments(p) }),
                      range: -0.6...0.6)
            HStack {
                Spacer()
                Button {
                    var p = store.adjustmentParams; p.invert.toggle(); store.updateAdjustments(p)
                } label: {
                    Text(L10n.t("反相", "Invert", isZH: isZH))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(store.adjustmentParams.invert ? StudioTheme.accent : StudioTheme.elevatedSurface)
                        .foregroundColor(store.adjustmentParams.invert ? .white : StudioTheme.textPrimary)
                        .clipShape(Capsule())
                }
            }

        case .colorBalance:
            Picker("", selection: $cbTone) {
                ForEach(ColorBalanceTone.allCases, id: \.self) { t in
                    Text(isZH ? t.titleZH : t.titleEN).tag(t)
                }
            }
            .pickerStyle(.segmented)

            sliderRow(L10n.t("青 ↔ 红", "C ↔ R", isZH: isZH), balanceBinding(channel: 0), range: -0.45...0.45)
            sliderRow(L10n.t("洋红 ↔ 绿", "M ↔ G", isZH: isZH), balanceBinding(channel: 1), range: -0.45...0.45)
            sliderRow(L10n.t("黄 ↔ 蓝", "Y ↔ B", isZH: isZH), balanceBinding(channel: 2), range: -0.45...0.45)

        case .curves:
            HStack(spacing: 8) {
                ForEach(CurveChannel.allCases, id: \.self) { ch in
                    Button {
                        curveChannel = ch
                    } label: {
                        Text(ch.titleEN)
                            .font(.caption.weight(.bold))
                            .foregroundColor(curveChannel == ch ? .white : StudioTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(curveChannel == ch ? StudioTheme.accent : StudioTheme.elevatedSurface)
                            .clipShape(Capsule())
                    }
                }
                Button(L10n.t("重置", "Reset", isZH: isZH)) {
                    var p = store.adjustmentParams
                    p.masterCurve = .linear; p.redCurve = .linear; p.greenCurve = .linear; p.blueCurve = .linear
                    store.updateAdjustments(p)
                }
                .font(.caption)
                .foregroundColor(.orange)
            }
            AdjustmentCurveEditor(curve: curveBinding, tint: curveTint)
                .frame(height: 120)

        case .gradientMap:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(GradientMapPreset.defaults) { gm in
                        let active = store.adjustmentParams.gradientPresetId == gm.id
                        Button {
                            var p = store.adjustmentParams
                            p.gradientPresetId = gm.id
                            if p.gradientIntensity < 0.05 { p.gradientIntensity = 1.0 }
                            store.updateAdjustments(p)
                        } label: {
                            VStack(spacing: 3) {
                                LinearGradient(
                                    colors: gm.stops.map { $0.swiftUIColor },
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: 68, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? StudioTheme.accent : .clear, lineWidth: 2))
                                Text(isZH ? gm.nameZH : gm.nameEN)
                                    .font(.system(size: 10))
                                    .foregroundColor(active ? StudioTheme.textPrimary : StudioTheme.textSecondary)
                            }
                        }
                    }
                }
            }
            sliderRow(L10n.t("强度", "Intensity", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.gradientIntensity) },
                              set: { var p = store.adjustmentParams; p.gradientIntensity = Float($0); store.updateAdjustments(p) }),
                      range: 0...1.0)

        case .gaussianBlur:
            sliderRow(L10n.t("模糊半径", "Blur", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.blurRadius) },
                              set: { var p = store.adjustmentParams; p.blurRadius = Float($0); store.updateAdjustments(p) }),
                      range: 0...40)

        case .motionBlur:
            sliderRow(L10n.t("距离", "Amount", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.motionBlurRadius) },
                              set: { var p = store.adjustmentParams; p.motionBlurRadius = Float($0); store.updateAdjustments(p) }),
                      range: 0...60)
            sliderRow(L10n.t("角度", "Angle", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.motionBlurAngleDeg) },
                              set: { var p = store.adjustmentParams; p.motionBlurAngleDeg = Float($0); store.updateAdjustments(p) }),
                      range: 0...180)

        case .sharpen:
            sliderRow(L10n.t("锐化强度", "Sharpen", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.sharpenAmount) },
                              set: { var p = store.adjustmentParams; p.sharpenAmount = Float($0); store.updateAdjustments(p) }),
                      range: 0...1.0)

        case .noise:
            sliderRow(L10n.t("噪点强度", "Amount", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.noiseIntensity) },
                              set: { var p = store.adjustmentParams; p.noiseIntensity = Float($0); store.updateAdjustments(p) }),
                      range: 0...1.0)
            sliderRow(L10n.t("颗粒缩放", "Scale", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.noiseScale) },
                              set: { var p = store.adjustmentParams; p.noiseScale = Float($0); store.updateAdjustments(p) }),
                      range: 0.3...4.0)
            Toggle(L10n.t("黑白单色噪点", "Monochrome", isZH: isZH),
                   isOn: Binding(get: { store.adjustmentParams.noiseMonochrome },
                                 set: { var p = store.adjustmentParams; p.noiseMonochrome = $0; store.updateAdjustments(p) }))
                .font(.caption)
                .foregroundColor(StudioTheme.textPrimary)
                .tint(StudioTheme.accent)

        case .chromaticAberration:
            sliderRow(L10n.t("偏移强度", "Shift", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.chromaticShift) },
                              set: { var p = store.adjustmentParams; p.chromaticShift = Float($0); store.updateAdjustments(p) }),
                      range: 0...10)

        case .bloom:
            sliderRow(L10n.t("阈值", "Threshold", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.bloomThreshold) },
                              set: { var p = store.adjustmentParams; p.bloomThreshold = Float($0); store.updateAdjustments(p) }),
                      range: 0.1...0.95)
            sliderRow(L10n.t("光晕强度", "Intensity", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.bloomIntensity) },
                              set: { var p = store.adjustmentParams; p.bloomIntensity = Float($0); store.updateAdjustments(p) }),
                      range: 0...1.5)
            sliderRow(L10n.t("扩散半径", "Radius", isZH: isZH),
                      Binding(get: { Double(store.adjustmentParams.bloomRadius) },
                              set: { var p = store.adjustmentParams; p.bloomRadius = Float($0); store.updateAdjustments(p) }),
                      range: 2...36)
        }
    }

    private func balanceBinding(channel: Int) -> Binding<Double> {
        Binding(
            get: {
                let v: SIMD3<Float>
                switch cbTone {
                case .shadows: v = store.adjustmentParams.shadowsRGB
                case .midtones: v = store.adjustmentParams.midtonesRGB
                case .highlights: v = store.adjustmentParams.highlightsRGB
                }
                return Double(channel == 0 ? v.x : (channel == 1 ? v.y : v.z))
            },
            set: { newVal in
                var p = store.adjustmentParams
                let f = Float(newVal)
                switch cbTone {
                case .shadows:
                    if channel == 0 { p.shadowsRGB.x = f } else if channel == 1 { p.shadowsRGB.y = f } else { p.shadowsRGB.z = f }
                case .midtones:
                    if channel == 0 { p.midtonesRGB.x = f } else if channel == 1 { p.midtonesRGB.y = f } else { p.midtonesRGB.z = f }
                case .highlights:
                    if channel == 0 { p.highlightsRGB.x = f } else if channel == 1 { p.highlightsRGB.y = f } else { p.highlightsRGB.z = f }
                }
                store.updateAdjustments(p)
            }
        )
    }

    private var curveBinding: Binding<PressureCurve> {
        Binding(
            get: {
                switch curveChannel {
                case .master: return store.adjustmentParams.masterCurve
                case .red: return store.adjustmentParams.redCurve
                case .green: return store.adjustmentParams.greenCurve
                case .blue: return store.adjustmentParams.blueCurve
                }
            },
            set: { newCurve in
                var p = store.adjustmentParams
                switch curveChannel {
                case .master: p.masterCurve = newCurve
                case .red: p.redCurve = newCurve
                case .green: p.greenCurve = newCurve
                case .blue: p.blueCurve = newCurve
                }
                store.updateAdjustments(p)
            }
        )
    }

    private var curveTint: Color {
        switch curveChannel {
        case .master: return StudioTheme.textPrimary
        case .red: return .red
        case .green: return .green
        case .blue: return StudioTheme.accent
        }
    }

    private func sliderRow(_ title: String, _ binding: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundColor(StudioTheme.textSecondary)
                .frame(width: 68, alignment: .leading)
            Slider(value: binding, in: range)
                .tint(StudioTheme.accent)
        }
    }
}

struct LiquifyBottomBar: View {
    @EnvironmentObject private var store: StudioStore
    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L10n.t("液化变形", "Liquify", isZH: isZH))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Button(L10n.t("重置", "Reset", isZH: isZH)) { store.resetLiquify() }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.orange)
                Button(L10n.t("取消", "Cancel", isZH: isZH)) { store.cancelLiquify() }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(StudioTheme.textSecondary)
                Button(L10n.t("完成", "Done", isZH: isZH)) { store.commitLiquify() }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(StudioTheme.accent)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LiquifyMode.allCases, id: \.self) { m in
                        let active = store.liquifySettings.mode == m
                        Button {
                            store.liquifySettings.mode = m
                            Haptics.selection(store.preferences.hapticsEnabled)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: m.icon).font(.caption2)
                                Text(isZH ? m.titleZH : m.titleEN).font(.caption2.weight(.semibold))
                            }
                            .foregroundColor(active ? .white : StudioTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(active ? StudioTheme.accent : StudioTheme.elevatedSurface)
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                lqSlider(L10n.t("大小", "Size", isZH: isZH), $store.liquifySettings.size, 0.05...1.0)
                lqSlider(L10n.t("压力", "Pressure", isZH: isZH), $store.liquifySettings.pressure, 0.05...1.0)
                lqSlider(L10n.t("扭曲", "Distort", isZH: isZH), $store.liquifySettings.distortion, 0.0...1.0)
            }
        }
        .padding(14)
        .frame(maxWidth: 460)
        .studioGlassRoundedRect(cornerRadius: 20)
        .padding(.horizontal, 14)
    }

    private func lqSlider(_ label: String, _ binding: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundColor(StudioTheme.textSecondary)
            Slider(value: Binding(get: { Double(binding.wrappedValue) }, set: { binding.wrappedValue = Float($0) }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
                .tint(StudioTheme.accent)
        }
    }
}

private struct AdjustmentCurveEditor: View {
    @Binding var curve: PressureCurve
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { path in
                    for i in 1..<4 {
                        path.move(to: CGPoint(x: w * CGFloat(i) / 4, y: 0))
                        path.addLine(to: CGPoint(x: w * CGFloat(i) / 4, y: h))
                        path.move(to: CGPoint(x: 0, y: h * CGFloat(i) / 4))
                        path.addLine(to: CGPoint(x: w, y: h * CGFloat(i) / 4))
                    }
                }
                .stroke(Color.white.opacity(0.1), lineWidth: 1)

                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: w, y: 0))
                }
                .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                Path { path in
                    for i in 0...50 {
                        let x = Float(i) / 50
                        let y = curve.evaluate(x)
                        let pt = CGPoint(x: CGFloat(x) * w, y: CGFloat(1 - y) * h)
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                }
                .stroke(tint, lineWidth: 2.2)

                ForEach(0..<curve.points.count, id: \.self) { idx in
                    let p = curve.points[idx]
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(tint, lineWidth: 2))
                        .position(x: CGFloat(p.x) * w, y: CGFloat(1 - p.y) * h)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { g in
                                    var pts = curve.points
                                    let ny = Float(max(0, min(1, 1.0 - g.location.y / max(1, h))))
                                    if idx == 0 {
                                        pts[0] = CurvePoint(x: 0, y: ny)
                                    } else if idx == pts.count - 1 {
                                        pts[idx] = CurvePoint(x: 1, y: ny)
                                    } else {
                                        let minX = pts[idx - 1].x + 0.04
                                        let maxX = pts[idx + 1].x - 0.04
                                        let nx = Float(max(Double(minX), min(Double(maxX), g.location.x / max(1, w))))
                                        pts[idx] = CurvePoint(x: nx, y: ny)
                                    }
                                    curve = PressureCurve(points: pts)
                                }
                        )
                }
            }
            .background(Color.black.opacity(0.28))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}
#endif

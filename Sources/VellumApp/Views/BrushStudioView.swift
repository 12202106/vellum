#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

enum BrushStudioSection: String, CaseIterable, Identifiable {
    case strokePath
    case stabilization
    case taper
    case shape
    case grain
    case rendering
    case colorDynamics
    case dynamics
    case applePencil
    case properties

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .strokePath: return "scribble"
        case .stabilization: return "waveform.path"
        case .taper: return "arrowtriangle.right.and.line.vertical.and.arrowtriangle.left"
        case .shape: return "circle.hexagongrid"
        case .grain: return "square.grid.3x3.fill"
        case .rendering: return "drop.fill"
        case .colorDynamics: return "paintpalette.fill"
        case .dynamics: return "speedometer"
        case .applePencil: return "pencil.tip"
        case .properties: return "slider.horizontal.3"
        }
    }

    func title(isZH: Bool) -> String {
        switch self {
        case .strokePath: return isZH ? "笔触路径" : "Stroke Path"
        case .stabilization: return isZH ? "防抖稳定" : "Stabilization"
        case .taper: return isZH ? "锥度" : "Taper"
        case .shape: return isZH ? "形状" : "Shape"
        case .grain: return isZH ? "颗粒" : "Grain"
        case .rendering: return isZH ? "渲染" : "Rendering"
        case .colorDynamics: return isZH ? "色彩动态" : "Color Dynamics"
        case .dynamics: return isZH ? "动态" : "Dynamics"
        case .applePencil: return isZH ? "压感与倾斜" : "Apple Pencil"
        case .properties: return isZH ? "属性" : "Properties"
        }
    }
}

struct BrushStudioView: View {
    @EnvironmentObject private var store: StudioStore
    @State var brush: BrushPreset
    let isZH: Bool
    let onSave: (BrushPreset) -> Void
    let onDelete: ((String) -> Void)?
    let onDuplicate: (BrushPreset) -> BrushPreset

    @Environment(\.dismiss) private var dismiss
    @State private var section: BrushStudioSection = .strokePath
    @State private var previewSize: Float = 0.45
    @State private var previewOpacity: Float = 1.0
    @State private var isDarkPad: Bool = true
    @State private var clearTrigger: Int = 0
    @State private var demoTrigger: Int = 0

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isWide = geo.size.width > 680
                if isWide {
                    HStack(spacing: 0) {
                        controlsPane
                            .frame(width: min(410, geo.size.width * 0.48))
                        Divider().background(StudioTheme.subtleBorder)
                        drawingPadPane
                    }
                } else {
                    VStack(spacing: 0) {
                        drawingPadPane
                            .frame(height: min(230, geo.size.height * 0.30))
                        Divider().background(StudioTheme.subtleBorder)
                        controlsPane
                    }
                }
            }
            .background(StudioTheme.panelSurface.ignoresSafeArea())
            .navigationTitle(isZH ? brush.zhName : brush.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel", isZH: isZH)) { dismiss() }
                        .foregroundColor(StudioTheme.textSecondary)
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if let defaultPreset = BrushLibrary.preset(withId: brush.id) {
                        Button(L10n.t("重置", "Reset", isZH: isZH)) {
                            brush = defaultPreset
                            demoTrigger += 1
                        }
                        .foregroundColor(.orange)
                    }
                    Button(L10n.t("完成", "Done", isZH: isZH)) {
                        onSave(brush)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(StudioTheme.accent)
                }
            }
        }
        .onAppear {
            previewSize = max(0.25, min(0.75, brush.defaultSize))
            previewOpacity = max(0.35, brush.defaultOpacity)
        }
    }

    // MARK: - Interactive Metal Drawing Pad

    private var drawingPadPane: some View {
        VStack(spacing: 0) {
            // Pad toolbar
            HStack(spacing: 12) {
                Text(L10n.t("实时试画板", "Drawing Pad", isZH: isZH))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(StudioTheme.textSecondary)

                Spacer()

                Circle()
                    .fill(store.currentColor.swiftUIColor)
                    .frame(width: 18, height: 18)
                    .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 1))

                Button {
                    isDarkPad.toggle()
                } label: {
                    Image(systemName: isDarkPad ? "sun.max.fill" : "moon.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(6)
                        .background(StudioTheme.cardSurface)
                        .clipShape(Circle())
                }

                Button {
                    demoTrigger += 1
                } label: {
                    Label(L10n.t("示例", "Demo", isZH: isZH), systemImage: "scribble.variable")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(StudioTheme.cardSurface)
                        .clipShape(Capsule())
                }

                Button {
                    clearTrigger += 1
                } label: {
                    Label(L10n.t("清空", "Clear", isZH: isZH), systemImage: "trash")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(StudioTheme.cardSurface)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(StudioTheme.railSurface)

            BrushPreviewMetalView(
                brush: brush,
                primaryColor: store.currentColor,
                secondaryColor: store.previousColor,
                previewSize: previewSize,
                previewOpacity: previewOpacity,
                isDarkPad: isDarkPad,
                clearTrigger: clearTrigger,
                demoTrigger: demoTrigger
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Compact test Size & Opacity sliders
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Text(L10n.t("大小", "Size", isZH: isZH))
                        .font(.caption2)
                        .foregroundColor(StudioTheme.textSecondary)
                    Slider(value: Binding(get: { Double(previewSize) }, set: { previewSize = Float($0) }), in: 0.05...1.0)
                        .tint(StudioTheme.accent)
                }
                HStack(spacing: 6) {
                    Text(L10n.t("不透明", "Opacity", isZH: isZH))
                        .font(.caption2)
                        .foregroundColor(StudioTheme.textSecondary)
                    Slider(value: Binding(get: { Double(previewOpacity) }, set: { previewOpacity = Float($0) }), in: 0.1...1.0)
                        .tint(StudioTheme.textPrimary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(StudioTheme.railSurface)
        }
    }

    // MARK: - Controls Split Pane

    private var controlsPane: some View {
        HStack(spacing: 0) {
            // Left section navigation rail
            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(BrushStudioSection.allCases) { s in
                        let active = section == s
                        Button {
                            section = s
                            Haptics.selection(store.preferences.hapticsEnabled)
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: s.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(s.title(isZH: isZH))
                                    .font(.system(size: 10, weight: active ? .bold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .foregroundColor(active ? StudioTheme.accent : StudioTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 4)
                            .background(active ? StudioTheme.accent.opacity(0.18) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding(6)
            }
            .frame(width: 82)
            .background(StudioTheme.railSurface)

            Divider().background(StudioTheme.subtleBorder)

            // Right section sliders
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(section.title(isZH: isZH))
                        .font(.title3.bold())
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(.bottom, 2)

                    sectionContent
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .strokePath:
            pctSlider(L10n.t("间距", "Spacing", isZH: isZH), $brush.spacing, 0.02...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("抖动散布", "Scatter", isZH: isZH), $brush.scatter, 0...2.2, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("衰减 (干枯)", "Fall Off", isZH: isZH), $brush.fallOff, 0...0.95, format: { $0 < 0.01 ? L10n.t("无", "None", isZH: isZH) : "\(Int($0 * 100))%" })
            groupCard {
                Stepper(
                    "\(L10n.t("多重笔印数", "Count", isZH: isZH)): \(brush.stampCount)",
                    value: $brush.stampCount,
                    in: 1...8
                )
                .font(.subheadline.weight(.medium))
                .foregroundColor(StudioTheme.textPrimary)
            }
            pctSlider(L10n.t("数量抖动", "Count Jitter", isZH: isZH), $brush.stampCountJitter, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .stabilization:
            pctSlider(L10n.t("流线防抖 (StreamLine)", "StreamLine", isZH: isZH), $brush.streamline, 0...0.92, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("运动滤波", "Motion Filtering", isZH: isZH), $brush.motionFiltering, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("压感平滑", "Pressure Smoothing", isZH: isZH), $brush.pressureSmoothing, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .taper:
            TaperProfileView(
                start: brush.taperStart,
                end: brush.taperEnd,
                sharpness: brush.taperTipSharpness,
                opacityFade: brush.taperOpacity
            )
            .frame(height: 68)
            .padding(10)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            pctSlider(L10n.t("起笔锥度", "Start Taper", isZH: isZH), $brush.taperStart, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("收笔锥度", "End Taper", isZH: isZH), $brush.taperEnd, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("笔锋尖锐度", "Tip Sharpness", isZH: isZH), $brush.taperTipSharpness, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("锥度淡出", "Taper Opacity", isZH: isZH), $brush.taperOpacity, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .shape:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(BrushTipShape.allCases, id: \.self) { shape in
                    let active = brush.tipShape == shape
                    Button {
                        brush.tipShape = shape
                        Haptics.selection(store.preferences.hapticsEnabled)
                    } label: {
                        VStack(spacing: 5) {
                            TipShapeIcon(shape: shape)
                                .frame(width: 28, height: 28)
                            Text(isZH ? shape.labelZH : shape.labelEN)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(active ? .white : StudioTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(active ? StudioTheme.accent : StudioTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: 1))
                    }
                }
            }

            pctSlider(L10n.t("硬度", "Hardness", isZH: isZH), $brush.hardness, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("圆度", "Roundness", isZH: isZH), $brush.roundness, 0.15...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("角度", "Angle", isZH: isZH), $brush.angle, -.pi...Float.pi, format: { "\(Int(($0 * 180 / .pi).rounded()))°" })
            pctSlider(L10n.t("旋转抖动", "Rotation Jitter", isZH: isZH), $brush.rotationJitter, 0...1.0, format: { "\(Int($0 * 100))%" })
            groupCard {
                Toggle(L10n.t("随笔触方向旋转", "Follow Stroke Direction", isZH: isZH), isOn: $brush.rotateWithStroke)
                    .font(.subheadline)
                    .foregroundColor(StudioTheme.textPrimary)
                    .tint(StudioTheme.accent)
            }
            groupCard {
                Toggle(L10n.t("跟随 Apple Pencil 方位角", "Azimuth (Pencil Direction)", isZH: isZH), isOn: $brush.followAzimuth)
                    .font(.subheadline)
                    .foregroundColor(StudioTheme.textPrimary)
                    .tint(StudioTheme.accent)
            }

        case .grain:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(BrushGrainPattern.allCases, id: \.self) { pat in
                    let active = brush.grainPattern == pat
                    Button {
                        brush.grainPattern = pat
                        Haptics.selection(store.preferences.hapticsEnabled)
                    } label: {
                        Text(isZH ? pat.labelZH : pat.labelEN)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(active ? .white : StudioTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(active ? StudioTheme.accent : StudioTheme.cardSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            Picker("", selection: $brush.grainMoving) {
                Text(L10n.t("纹理固定 (纸面)", "Texturized", isZH: isZH)).tag(false)
                Text(L10n.t("随笔移动", "Moving", isZH: isZH)).tag(true)
            }
            .pickerStyle(.segmented)

            pctSlider(L10n.t("颗粒强度", "Grain Strength", isZH: isZH), $brush.grainStrength, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("纹理缩放", "Scale", isZH: isZH), $brush.grainScale, 0.25...4.0, format: { String(format: "%.2f×", $0) })
            pctSlider(L10n.t("对比度", "Contrast", isZH: isZH), $brush.grainContrast, 0.2...2.5, format: { String(format: "%.2f×", $0) })

        case .rendering:
            pctSlider(L10n.t("流量 (Flow)", "Flow", isZH: isZH), $brush.flow, 0.05...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("湿混涂抹 (Wet Mix)", "Wet Mix", isZH: isZH), $brush.wetMix, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("水彩边缘加深", "Edge Darkening", isZH: isZH), $brush.edgeDarkening, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .colorDynamics:
            HStack(spacing: 4) {
                ForEach(0..<8, id: \.self) { i in
                    let t = Float(i) / 7.0
                    let mixAmt = max(0, min(1, brush.secondaryColorMix + brush.colorPressureShift * t))
                    let hsb = store.currentColor.lerp(to: store.previousColor, t: mixAmt).hsb
                    let shifted = HSBColor(
                        h: hsb.h + (t - 0.5) * brush.hueJitter,
                        s: hsb.s + (t - 0.5) * brush.saturationJitter * 0.6,
                        b: hsb.b + (t - 0.5) * brush.brightnessJitter * 0.6
                    ).rgba
                    RoundedRectangle(cornerRadius: 6)
                        .fill(shifted.swiftUIColor)
                        .frame(height: 28)
                }
            }
            pctSlider(L10n.t("色相抖动", "Hue Jitter", isZH: isZH), $brush.hueJitter, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("饱和度抖动", "Saturation Jitter", isZH: isZH), $brush.saturationJitter, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("明度抖动", "Brightness Jitter", isZH: isZH), $brush.brightnessJitter, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("混入次要色", "Secondary Color Mix", isZH: isZH), $brush.secondaryColorMix, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("压感色偏", "Pressure Color Shift", isZH: isZH), $brush.colorPressureShift, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .dynamics:
            bipolarSlider(L10n.t("速度 → 大小", "Speed → Size", isZH: isZH), $brush.velocitySize)
            bipolarSlider(L10n.t("速度 → 不透明度", "Speed → Opacity", isZH: isZH), $brush.velocityOpacity)
            pctSlider(L10n.t("大小抖动", "Size Jitter", isZH: isZH), $brush.sizeJitter, 0...0.8, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("不透明度抖动", "Opacity Jitter", isZH: isZH), $brush.opacityJitter, 0...0.8, format: { "\(Int($0 * 100))%" })

        case .applePencil:
            VStack(spacing: 8) {
                HStack {
                    Text(L10n.t("压感响应曲线", "Pressure Curve", isZH: isZH))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                    Spacer()
                }
                PressureCurveEditor(curve: $brush.pressureCurve)
                    .frame(height: 150)
                HStack(spacing: 6) {
                    curvePresetBtn(L10n.t("线性", "Linear", isZH: isZH), .linear)
                    curvePresetBtn(L10n.t("轻压", "Soft", isZH: isZH), .softTouch)
                    curvePresetBtn(L10n.t("重压", "Firm", isZH: isZH), .firmTouch)
                    curvePresetBtn("S", .sCurve)
                }
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            pctSlider(L10n.t("压感 → 大小", "Pressure → Size", isZH: isZH), $brush.pressureSize, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("压感 → 不透明度", "Pressure → Opacity", isZH: isZH), $brush.pressureOpacity, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("压感 → 流量", "Pressure → Flow", isZH: isZH), $brush.pressureFlow, 0...1.0, format: { "\(Int($0 * 100))%" })

            Divider().background(StudioTheme.subtleBorder)

            pctSlider(L10n.t("倾斜触发角度", "Tilt Angle Threshold", isZH: isZH), $brush.tiltThresholdDeg, 10...85, format: { "\(Int($0))°" })
            pctSlider(L10n.t("侧锋 → 大小", "Tilt → Size", isZH: isZH), $brush.tiltAngleFactor, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("侧锋 → 不透明度", "Tilt → Opacity", isZH: isZH), $brush.tiltOpacityFactor, 0...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("侧锋 → 颗粒感", "Tilt → Grain", isZH: isZH), $brush.tiltGrainFactor, 0...1.0, format: { "\(Int($0 * 100))%" })

        case .properties:
            groupCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("英文名称", "Name (EN)", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary)
                    TextField("Brush Name", text: $brush.name)
                        .foregroundColor(StudioTheme.textPrimary)
                    Divider().background(StudioTheme.subtleBorder)
                    Text(L10n.t("中文名称", "Name (ZH)", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary)
                    TextField("画笔名称", text: $brush.zhName)
                        .foregroundColor(StudioTheme.textPrimary)
                    Divider().background(StudioTheme.subtleBorder)
                    Picker(L10n.t("分类", "Category", isZH: isZH), selection: $brush.category) {
                        ForEach(BrushCategory.allCases, id: \.self) { cat in
                            Text(isZH ? cat.titleZH : cat.titleEN).tag(cat)
                        }
                    }
                    .tint(StudioTheme.accent)
                }
            }

            pctSlider(L10n.t("最小尺寸", "Min Size", isZH: isZH), $brush.minSizePx, 1...60, format: { "\(Int($0)) px" })
            pctSlider(L10n.t("最大尺寸", "Max Size", isZH: isZH), $brush.maxSizePx, 20...400, format: { "\(Int($0)) px" })
            pctSlider(L10n.t("最小不透明度", "Min Opacity", isZH: isZH), $brush.minOpacity, 0.01...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("最大不透明度", "Max Opacity", isZH: isZH), $brush.maxOpacity, 0.05...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("默认大小", "Default Size", isZH: isZH), $brush.defaultSize, 0.05...1.0, format: { "\(Int($0 * 100))%" })
            pctSlider(L10n.t("默认不透明度", "Default Opacity", isZH: isZH), $brush.defaultOpacity, 0.05...1.0, format: { "\(Int($0 * 100))%" })

            HStack(spacing: 10) {
                Button {
                    let copy = onDuplicate(brush)
                    brush = copy
                } label: {
                    Label(L10n.t("创建副本", "Duplicate", isZH: isZH), systemImage: "plus.square.on.square")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(StudioTheme.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if !brush.isBuiltIn, let onDelete {
                    Button(role: .destructive) {
                        onDelete(brush.id)
                        dismiss()
                    } label: {
                        Label(L10n.t("删除", "Delete", isZH: isZH), systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.red.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func pctSlider(
        _ title: String,
        _ binding: Binding<Float>,
        _ range: ClosedRange<Float>,
        format: @escaping (Float) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Text(format(binding.wrappedValue))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundColor(StudioTheme.accent)
            }
            Slider(
                value: Binding(
                    get: { Double(binding.wrappedValue) },
                    set: { binding.wrappedValue = Float($0) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .tint(StudioTheme.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(StudioTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func bipolarSlider(_ title: String, _ binding: Binding<Float>) -> some View {
        pctSlider(title, binding, -1.0...1.0) { val in
            let pct = Int((val * 100).rounded())
            return pct > 0 ? "+\(pct)%" : "\(pct)%"
        }
    }

    private func groupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func curvePresetBtn(_ label: String, _ preset: PressureCurve) -> some View {
        Button {
            brush.pressureCurve = preset
        } label: {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundColor(brush.pressureCurve == preset ? .black : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(brush.pressureCurve == preset ? Color.white : StudioTheme.elevatedSurface)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Interactive 4-point Pressure Curve Editor

private struct PressureCurveEditor: View {
    @Binding var curve: PressureCurve
    @State private var draggingIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // Background grid
                Path { path in
                    for i in 1..<4 {
                        let gx = w * CGFloat(i) / 4
                        let gy = h * CGFloat(i) / 4
                        path.move(to: CGPoint(x: gx, y: 0))
                        path.addLine(to: CGPoint(x: gx, y: h))
                        path.move(to: CGPoint(x: 0, y: gy))
                        path.addLine(to: CGPoint(x: w, y: gy))
                    }
                }
                .stroke(Color.white.opacity(0.10), lineWidth: 1)

                // Diagonal linear guide
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: w, y: 0))
                }
                .stroke(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Smooth monotone curve
                Path { path in
                    let samples = 64
                    for i in 0...samples {
                        let x = Float(i) / Float(samples)
                        let y = curve.evaluate(x)
                        let pt = CGPoint(x: CGFloat(x) * w, y: CGFloat(1 - y) * h)
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                }
                .stroke(StudioTheme.accent, lineWidth: 2.5)

                // Draggable control nodes
                ForEach(0..<curve.points.count, id: \.self) { idx in
                    let p = curve.points[idx]
                    Circle()
                        .fill(draggingIndex == idx ? StudioTheme.accent : Color.white)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.45), radius: 3)
                        .position(x: CGFloat(p.x) * w, y: CGFloat(1 - p.y) * h)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { g in
                                    draggingIndex = idx
                                    var pts = curve.points
                                    let ny = Float(max(0, min(1, 1.0 - g.location.y / max(1, h))))
                                    if idx == 0 {
                                        pts[idx] = CurvePoint(x: 0, y: ny)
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
                                .onEnded { _ in draggingIndex = nil }
                        )
                }
            }
            .background(Color.black.opacity(0.25))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

// MARK: - Live Taper Profile Visualizer

private struct TaperProfileView: View {
    let start: Float
    let end: Float
    let sharpness: Float
    let opacityFade: Float

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let cy = h * 0.5
            let maxHalf = h * 0.36
            let minHalf = max(2.0, maxHalf * CGFloat(1.0 - sharpness * 0.88))
            let startW = w * CGFloat(start * 0.45)
            let endW = w * CGFloat(end * 0.45)

            let segs = 60
            for i in 0..<segs {
                let x = (CGFloat(i) / CGFloat(segs - 1)) * w
                let sProg = startW > 1 ? min(1, x / startW) : 1
                let eProg = endW > 1 ? min(1, (w - x) / endW) : 1
                let t = min(sProg, eProg)
                let half = minHalf + (maxHalf - minHalf) * t
                let op = Double((1 - opacityFade * 0.85) + (opacityFade * 0.85) * Float(t))
                let rect = CGRect(x: x - 2, y: cy - half, width: max(3, w / CGFloat(segs) + 1), height: half * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(StudioTheme.accent.opacity(op)))
            }
        }
    }
}

private struct TipShapeIcon: View {
    let shape: BrushTipShape

    var body: some View {
        switch shape {
        case .round:
            Circle().fill(.white)
        case .softAirbrush:
            Circle().fill(RadialGradient(colors: [.white, .clear], center: .center, startRadius: 0, endRadius: 14))
        case .calligraphyOval:
            Capsule().fill(.white).frame(width: 24, height: 10).rotationEffect(.degrees(-35))
        case .pencilGrain:
            Image(systemName: "pencil").font(.title3)
        case .inkTaper:
            Image(systemName: "pencil.tip").font(.title3)
        case .flatBristle:
            Rectangle().fill(.white).frame(width: 22, height: 10)
        case .watercolorBloom:
            Circle().stroke(.white, lineWidth: 3).background(Circle().fill(.white.opacity(0.4)))
        case .splatter:
            Image(systemName: "drop.fill").font(.body)
        case .halftone:
            Image(systemName: "circle.grid.3x3.fill").font(.body)
        case .charcoalChalk:
            RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.8)).frame(width: 22, height: 12)
        case .markerChisel:
            RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 22, height: 10).rotationEffect(.degrees(-25))
        case .starlight:
            Image(systemName: "sparkles").font(.title3)
        }
    }
}
#endif

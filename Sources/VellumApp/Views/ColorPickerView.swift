#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

enum ColorPickerTab: String, CaseIterable {
    case disc, classic, harmony, value, palettes

    func label(isZH: Bool) -> String {
        switch self {
        case .disc: return isZH ? "色轮" : "Disc"
        case .classic: return isZH ? "经典" : "Classic"
        case .harmony: return isZH ? "调和" : "Harmony"
        case .value: return isZH ? "数值" : "Value"
        case .palettes: return isZH ? "色板" : "Palettes"
        }
    }
}

struct ColorPickerView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var tab: ColorPickerTab = .disc
    @State private var hsb: HSBColor = HSBColor(h: 0.58, s: 0.9, b: 1.0)
    @State private var harmonyMode: HarmonyMode = .complementary
    @State private var hexInput: String = "#0A84FF"
    @State private var showNewPaletteAlert = false
    @State private var newPaletteName = ""

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 10) {
            // Header: title + dual Current/Previous swatch
            HStack {
                Text(L10n.t("颜色", "Color", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(store.previousColor.swiftUIColor)
                        .frame(width: 28, height: 26)
                        .onTapGesture {
                            store.swapWithPreviousColor()
                            syncFromStore()
                        }
                    Rectangle()
                        .fill(store.currentColor.swiftUIColor)
                        .frame(width: 28, height: 26)
                }
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            // Active tab content
            Group {
                switch tab {
                case .disc:
                    discView
                case .classic:
                    classicView
                case .harmony:
                    harmonyView
                case .value:
                    valueView
                case .palettes:
                    palettesView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)

            // Recent colors strip
            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.t("历史颜色", "History", isZH: isZH))
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(StudioTheme.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(store.recentColors.enumerated()), id: \.offset) { _, c in
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(c.swiftUIColor)
                                .frame(width: 24, height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 0.7))
                                .onTapGesture {
                                    store.selectColor(c, pushRecent: false)
                                    syncFromStore()
                                }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)

            // Bottom 5-tab bar
            HStack(spacing: 2) {
                ForEach(ColorPickerTab.allCases, id: \.self) { t in
                    Button {
                        tab = t
                    } label: {
                        Text(t.label(isZH: isZH))
                            .font(.caption2.weight(tab == t ? .bold : .medium))
                            .foregroundColor(tab == t ? StudioTheme.accent : StudioTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
            .background(Color.black.opacity(0.25))
        }
        .onAppear { syncFromStore() }
        .alert(L10n.t("新建色板", "New Palette", isZH: isZH), isPresented: $showNewPaletteAlert) {
            TextField(L10n.t("色板名称", "Palette Name", isZH: isZH), text: $newPaletteName)
            Button(L10n.t("取消", "Cancel", isZH: isZH), role: .cancel) {}
            Button(L10n.t("创建", "Create", isZH: isZH)) {
                store.createPalette(name: newPaletteName)
                newPaletteName = ""
            }
        }
    }

    // MARK: - Disc Tab

    private var discView: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let outerR = size * 0.48
                let ringWidth: CGFloat = 24
                let innerR = outerR - ringWidth - 10
                let sqSide = innerR * 1.38

                ZStack {
                    // Hue ring
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                gradient: Gradient(colors: (0...12).map {
                                    Color(hue: Double($0) / 12.0, saturation: 1, brightness: 1)
                                }),
                                center: .center
                            ),
                            lineWidth: ringWidth
                        )
                        .frame(width: outerR * 2, height: outerR * 2)
                        .contentShape(Circle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let dx = value.location.x - center.x
                                    let dy = value.location.y - center.y
                                    let dist = hypot(dx, dy)
                                    if dist >= innerR - 4 {
                                        var ang = atan2(dy, dx) / (2 * .pi)
                                        if ang < 0 { ang += 1 }
                                        hsb.h = Float(ang)
                                        commitHSB()
                                    }
                                }
                        )

                    // Hue indicator knob
                    let knobR = outerR - ringWidth * 0.5
                    let knobAng = CGFloat(hsb.h) * 2 * .pi
                    Circle()
                        .fill(Color(hue: Double(hsb.h), saturation: 1, brightness: 1))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        .position(
                            x: center.x + cos(knobAng) * knobR,
                            y: center.y + sin(knobAng) * knobR
                        )
                        .allowsHitTesting(false)

                    // Saturation / Brightness Square inside ring
                    SVSquareView(hsb: $hsb, onChange: commitHSB)
                        .frame(width: sqSide, height: sqSide)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 1))
                        .position(center)
                }
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }

    // MARK: - Classic Tab

    private var classicView: some View {
        VStack(spacing: 12) {
            SVSquareView(hsb: $hsb, onChange: commitHSB)
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 1))

            gradientSlider(
                label: "H",
                value: Binding(get: { Double(hsb.h) }, set: { hsb.h = Float($0); commitHSB() }),
                colors: (0...6).map { Color(hue: Double($0) / 6.0, saturation: 1, brightness: 1) }
            )
            gradientSlider(
                label: "S",
                value: Binding(get: { Double(hsb.s) }, set: { hsb.s = Float($0); commitHSB() }),
                colors: [
                    Color(hue: Double(hsb.h), saturation: 0, brightness: Double(hsb.b)),
                    Color(hue: Double(hsb.h), saturation: 1, brightness: Double(hsb.b)),
                ]
            )
            gradientSlider(
                label: "B",
                value: Binding(get: { Double(hsb.b) }, set: { hsb.b = Float($0); commitHSB() }),
                colors: [
                    .black,
                    Color(hue: Double(hsb.h), saturation: Double(hsb.s), brightness: 1),
                ]
            )
        }
    }

    // MARK: - Harmony Tab (Interactive Circular Color Wheel)

    private var harmonyView: some View {
        let harmonized = harmonyMode.colors(from: hsb)
        return VStack(spacing: 10) {
            Picker("Harmony", selection: $harmonyMode) {
                ForEach(HarmonyMode.allCases, id: \.self) { m in
                    Text(isZH ? m.titleZH : m.titleEN).tag(m)
                }
            }
            .pickerStyle(.menu)
            .tint(StudioTheme.accent)

            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let wheelR = size * 0.45

                ZStack {
                    // Radial Hue + Saturation wheel
                    Circle()
                        .fill(
                            AngularGradient(
                                gradient: Gradient(colors: (0...12).map {
                                    Color(hue: Double($0) / 12.0, saturation: 1, brightness: Double(max(0.25, hsb.b)))
                                }),
                                center: .center
                            )
                        )
                        .overlay(
                            Circle().fill(
                                RadialGradient(
                                    colors: [Color(white: Double(max(0.25, hsb.b))), .clear],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: wheelR
                                )
                            )
                        )
                        .frame(width: wheelR * 2, height: wheelR * 2)
                        .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
                        .contentShape(Circle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let dx = value.location.x - center.x
                                    let dy = value.location.y - center.y
                                    let dist = min(wheelR, hypot(dx, dy))
                                    var ang = atan2(dy, dx) / (2 * .pi)
                                    if ang < 0 { ang += 1 }
                                    hsb.h = Float(ang)
                                    hsb.s = Float(dist / max(1, wheelR))
                                    commitHSB()
                                }
                        )

                    // Geometric connecting lines between harmony nodes
                    if harmonized.count >= 2 {
                        Path { path in
                            for (idx, hc) in harmonized.enumerated() {
                                let a = CGFloat(hc.h) * 2 * .pi
                                let r = CGFloat(hc.s) * wheelR
                                let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
                                if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                            }
                            if harmonized.count > 2 { path.closeSubpath() }
                        }
                        .stroke(Color.white.opacity(0.72), lineWidth: 1.5)
                        .allowsHitTesting(false)
                    }

                    // Harmony nodes
                    ForEach(Array(harmonized.enumerated()), id: \.offset) { idx, hc in
                        let a = CGFloat(hc.h) * 2 * .pi
                        let r = CGFloat(hc.s) * wheelR
                        Circle()
                            .fill(hc.rgba.swiftUIColor)
                            .frame(width: idx == 0 ? 22 : 16, height: idx == 0 ? 22 : 16)
                            .overlay(Circle().stroke(.white, lineWidth: idx == 0 ? 2.5 : 1.5))
                            .shadow(color: .black.opacity(0.45), radius: 3)
                            .position(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
                            .onTapGesture {
                                if idx != 0 {
                                    hsb = hc
                                    commitHSB()
                                }
                            }
                    }
                }
            }
            .frame(height: 185)

            HStack(spacing: 6) {
                ForEach(Array(harmonized.enumerated()), id: \.offset) { _, hc in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hc.rgba.swiftUIColor)
                        .frame(height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                        .onTapGesture {
                            hsb = hc
                            commitHSB()
                        }
                }
            }

            gradientSlider(
                label: "B",
                value: Binding(get: { Double(hsb.b) }, set: { hsb.b = Float($0); commitHSB() }),
                colors: [.black, Color(hue: Double(hsb.h), saturation: Double(hsb.s), brightness: 1)]
            )
        }
    }

    // MARK: - Value Tab

    private var valueView: some View {
        let rgb = hsb.rgba
        return ScrollView {
            VStack(spacing: 10) {
                HStack {
                    Text("Hex")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Spacer()
                    TextField("#0A84FF", text: $hexInput)
                        .font(.subheadline.monospaced())
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(StudioTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .frame(width: 120)
                        .onSubmit {
                            let c = RGBAColor(hex: hexInput, alpha: hsb.a)
                            hsb = c.hsb
                            commitHSB()
                        }
                }

                valueSlider("H", value: Double(hsb.h) * 360, range: 0...360, unit: "°") { hsb.h = Float($0 / 360); commitHSB() }
                valueSlider("S", value: Double(hsb.s) * 100, range: 0...100, unit: "%") { hsb.s = Float($0 / 100); commitHSB() }
                valueSlider("B", value: Double(hsb.b) * 100, range: 0...100, unit: "%") { hsb.b = Float($0 / 100); commitHSB() }
                Divider().background(StudioTheme.subtleBorder)
                valueSlider("R", value: Double(rgb.r) * 255, range: 0...255, unit: "") {
                    var c = hsb.rgba; c.r = Float($0 / 255); hsb = c.hsb; commitHSB()
                }
                valueSlider("G", value: Double(rgb.g) * 255, range: 0...255, unit: "") {
                    var c = hsb.rgba; c.g = Float($0 / 255); hsb = c.hsb; commitHSB()
                }
                valueSlider("B", value: Double(rgb.b) * 255, range: 0...255, unit: "") {
                    var c = hsb.rgba; c.b = Float($0 / 255); hsb = c.hsb; commitHSB()
                }
            }
        }
    }

    // MARK: - Palettes Tab

    private var palettesView: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Button {
                        showNewPaletteAlert = true
                    } label: {
                        Label(L10n.t("新建色板", "New Palette", isZH: isZH), systemImage: "plus.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(StudioTheme.accent)
                    }
                    Spacer()
                    Button {
                        store.addColorToActivePalette(store.currentColor)
                    } label: {
                        Label(L10n.t("保存当前色", "Add Swatch", isZH: isZH), systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white.opacity(0.9))
                    }
                }

                ForEach(store.palettes) { palette in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(isZH ? palette.zhName : palette.name)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(palette.id == store.activePaletteId ? StudioTheme.accent : .white)
                            Spacer()
                            if palette.id == store.activePaletteId {
                                Text(L10n.t("默认", "Active", isZH: isZH))
                                    .font(.caption2)
                                    .foregroundColor(StudioTheme.accent)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.activePaletteId = palette.id }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                            ForEach(Array(palette.colors.enumerated()), id: \.offset) { _, c in
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(c.swiftUIColor)
                                    .frame(height: 28)
                                    .onTapGesture {
                                        store.selectColor(c, pushRecent: true)
                                        syncFromStore()
                                    }
                                    .contextMenu {
                                        if !palette.isBuiltIn {
                                            Button(role: .destructive) {
                                                store.removeColorFromPalette(paletteId: palette.id, color: c)
                                            } label: {
                                                Label(L10n.t("删除色块", "Remove Swatch", isZH: isZH), systemImage: "trash")
                                            }
                                        }
                                    }
                            }
                        }
                    }
                    .padding(10)
                    .background(StudioTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    // MARK: - Helpers

    private func gradientSlider(label: String, value: Binding<Double>, colors: [Color]) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundColor(StudioTheme.textSecondary)
                .frame(width: 16)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    LinearGradient(gradient: Gradient(colors: colors), startPoint: .leading, endPoint: .trailing)
                        .frame(height: 18)
                        .clipShape(Capsule())
                    Circle()
                        .fill(.white)
                        .frame(width: 22, height: 22)
                        .shadow(color: .black.opacity(0.45), radius: 3)
                        .offset(x: max(0, min(w - 22, CGFloat(value.wrappedValue) * (w - 22))))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            value.wrappedValue = Double(max(0, min(1, g.location.x / max(1, w))))
                        }
                )
            }
            .frame(height: 22)
        }
    }

    private func valueSlider(_ label: String, value: Double, range: ClosedRange<Double>, unit: String, onChange: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.caption.bold()).foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Text("\(Int(value.rounded()))\(unit)").font(.caption.monospacedDigit()).foregroundColor(.white)
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range)
                .tint(StudioTheme.accent)
        }
    }

    private func commitHSB() {
        let rgb = hsb.rgba
        hexInput = rgb.hexString
        store.selectColor(rgb, pushRecent: true)
    }

    private func syncFromStore() {
        hsb = store.currentColor.hsb
        hexInput = store.currentColor.hexString
    }
}

private struct SVSquareView: View {
    @Binding var hsb: HSBColor
    let onChange: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [.white, Color(hue: Double(hsb.h), saturation: 1, brightness: 1)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                LinearGradient(
                    colors: [.clear, .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Circle()
                    .stroke(.white, lineWidth: 2.5)
                    .background(Circle().fill(hsb.rgba.swiftUIColor))
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.5), radius: 3)
                    .position(
                        x: CGFloat(hsb.s) * w,
                        y: CGFloat(1.0 - hsb.b) * h
                    )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        hsb.s = Float(max(0, min(1, g.location.x / max(1, w))))
                        hsb.b = Float(max(0, min(1, 1.0 - g.location.y / max(1, h))))
                        onChange()
                    }
            )
        }
    }
}
#endif

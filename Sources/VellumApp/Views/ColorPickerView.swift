#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit
import VellumCore

enum ColorPickerTab: String, CaseIterable {
    case disc, classic, harmony, value, palettes

    func label(isZH: Bool) -> String {
        switch self {
        case .disc: return isZH ? "色盘" : "Disc"
        case .classic: return isZH ? "经典" : "Classic"
        case .harmony: return isZH ? "调和" : "Harmony"
        case .value: return isZH ? "数值" : "Value"
        case .palettes: return isZH ? "色板" : "Palettes"
        }
    }

    var icon: String {
        switch self {
        case .disc: return "circle.circle"
        case .classic: return "slider.horizontal.below.square.filled.and.square"
        case .harmony: return "triangle.circle"
        case .value: return "number.square"
        case .palettes: return "square.grid.3x3.fill"
        }
    }
}

/// Bespoke Procreate-style Color Studio (zero stock SwiftUI Slider / Picker controls).
struct ColorPickerView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var tab: ColorPickerTab = .disc
    @State private var hsb: HSBColor = HSBColor(h: 0.58, s: 0.9, b: 1.0)
    @State private var harmonyMode: HarmonyMode = .complementary
    @State private var hexInput: String = "#0A84FF"
    @State private var discZoomed = false
    @State private var showNewPaletteAlert = false
    @State private var newPaletteName = ""

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 8) {
            // Top bar: Title | Detach handle pill | Active/Secondary split capsule
            HStack(spacing: 8) {
                Text(L10n.t("颜色", "Colors", isZH: isZH))
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(StudioTheme.textPrimary)

                Spacer()

                // Procreate top drag pill -> Detach to Floating Color Companion
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        store.isFloatingColorCompanion = true
                        store.activePopover = .none
                    }
                    Haptics.light(store.preferences.hapticsEnabled)
                } label: {
                    Capsule()
                        .fill(StudioTheme.textSecondary.opacity(0.45))
                        .frame(width: 42, height: 5)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                }
                .accessibilityLabel(L10n.t("分离为悬浮调色盘", "Detach Color Companion", isZH: isZH))

                Spacer()

                // Side-by-side Active (right) & Secondary (left) split pill
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(store.previousColor.swiftUIColor)
                        .frame(width: 30, height: 26)
                        .onTapGesture {
                            store.swapWithPreviousColor()
                            syncFromStore()
                        }
                    Rectangle()
                        .fill(store.currentColor.swiftUIColor)
                        .frame(width: 30, height: 26)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(StudioTheme.subtleBorder, lineWidth: 1))
                .shadow(color: StudioTheme.shadowColor.opacity(0.35), radius: 3, y: 1)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            // Active tab body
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

            // Shared History + Active Palette strip (on Disc/Classic/Harmony/Value)
            if tab != .palettes {
                historyAndActivePaletteStrip
                    .padding(.horizontal, 12)
            }

            // Bottom 5-Tab Procreate icon + label bar
            HStack(spacing: 2) {
                ForEach(ColorPickerTab.allCases, id: \.self) { t in
                    let active = tab == t
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) { tab = t }
                        Haptics.selection(store.preferences.hapticsEnabled)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: t.icon)
                                .font(.system(size: 13, weight: active ? .bold : .medium))
                            Text(t.label(isZH: isZH))
                                .font(.system(size: 10, weight: active ? .bold : .medium))
                        }
                        .foregroundColor(active ? StudioTheme.accent : StudioTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(active ? StudioTheme.accent.opacity(0.12) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(StudioTheme.railSurface)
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

    // MARK: - Disc Tab (Concentric Circular Saturation-Brightness Disc inside Hue Ring)

    private var discView: some View {
        ZStack(alignment: .topTrailing) {
            ConcentricColorDiscView(hsb: $hsb, isZoomed: discZoomed, onChange: commitHSB)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 2)

            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { discZoomed.toggle() }
            } label: {
                Image(systemName: discZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundColor(StudioTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(StudioTheme.cardSurface)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(StudioTheme.subtleBorder, lineWidth: 0.7))
            }
            .padding(4)
        }
    }

    // MARK: - Classic Tab (Custom Gradient Pill Sliders)

    private var classicView: some View {
        VStack(spacing: 11) {
            CustomSVFieldView(hsb: $hsb, onChange: commitHSB)
                .frame(maxHeight: 162)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(StudioTheme.subtleBorder, lineWidth: 1))

            ProcreateGradientSlider(
                label: "H",
                valueText: "\(Int((hsb.h * 360).rounded()))°",
                value: Binding(get: { hsb.h }, set: { hsb.h = $0; commitHSB() }),
                colors: (0...8).map { Color(hue: Double($0) / 8.0, saturation: 1, brightness: 1) }
            )
            ProcreateGradientSlider(
                label: "S",
                valueText: "\(Int((hsb.s * 100).rounded()))%",
                value: Binding(get: { hsb.s }, set: { hsb.s = $0; commitHSB() }),
                colors: [
                    Color(hue: Double(hsb.h), saturation: 0, brightness: Double(max(0.08, hsb.b))),
                    Color(hue: Double(hsb.h), saturation: 1, brightness: Double(max(0.08, hsb.b))),
                ]
            )
            ProcreateGradientSlider(
                label: "B",
                valueText: "\(Int((hsb.b * 100).rounded()))%",
                value: Binding(get: { hsb.b }, set: { hsb.b = $0; commitHSB() }),
                colors: [
                    .black,
                    Color(hue: Double(hsb.h), saturation: Double(hsb.s), brightness: 1),
                ]
            )
        }
    }

    // MARK: - Harmony Tab (Custom Mode Strip + Circular Wheel)

    private var harmonyView: some View {
        let harmonized = harmonyMode.colors(from: hsb)
        return VStack(spacing: 8) {
            // Custom pill switcher (zero stock Picker!)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(HarmonyMode.allCases, id: \.self) { m in
                        let active = harmonyMode == m
                        Button {
                            harmonyMode = m
                            Haptics.selection(store.preferences.hapticsEnabled)
                        } label: {
                            Text(isZH ? m.titleZH : m.titleEN)
                                .font(.system(size: 11, weight: active ? .bold : .medium))
                                .foregroundColor(active ? .white : StudioTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(active ? StudioTheme.accent : StudioTheme.elevatedSurface)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let wheelR = size * 0.46

                ZStack {
                    if let img = DiscImageCache.harmonyWheel(brightness: max(0.25, hsb.b)) {
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: wheelR * 2, height: wheelR * 2)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(StudioTheme.subtleBorder, lineWidth: 1))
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
                    }

                    // Connecting lines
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
                        .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                        .shadow(color: .black.opacity(0.35), radius: 2)
                        .allowsHitTesting(false)
                    }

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
                                if idx != 0 { hsb = hc; commitHSB() }
                            }
                    }
                }
            }
            .frame(maxHeight: 170)

            ProcreateGradientSlider(
                label: "B",
                valueText: "\(Int((hsb.b * 100).rounded()))%",
                value: Binding(get: { hsb.b }, set: { hsb.b = $0; commitHSB() }),
                colors: [.black, Color(hue: Double(hsb.h), saturation: Double(hsb.s), brightness: 1)]
            )
        }
    }

    // MARK: - Value Tab (Bespoke HSB + RGB + Hex Gradient Sliders)

    private var valueView: some View {
        let rgb = hsb.rgba
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 9) {
                HStack {
                    Text(L10n.t("十六进制", "Hexadecimal", isZH: isZH))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(StudioTheme.textSecondary)
                    Spacer()
                    TextField("#0A84FF", text: $hexInput)
                        .font(.caption.monospaced().weight(.bold))
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(StudioTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(StudioTheme.subtleBorder, lineWidth: 0.8))
                        .frame(width: 96)
                        .onSubmit {
                            hsb = RGBAColor(hex: hexInput, alpha: hsb.a).hsb
                            commitHSB()
                        }
                }

                ProcreateGradientSlider(
                    label: "H", valueText: "\(Int((hsb.h * 360).rounded()))°",
                    value: Binding(get: { hsb.h }, set: { hsb.h = $0; commitHSB() }),
                    colors: (0...6).map { Color(hue: Double($0) / 6.0, saturation: 1, brightness: 1) }
                )
                ProcreateGradientSlider(
                    label: "S", valueText: "\(Int((hsb.s * 100).rounded()))%",
                    value: Binding(get: { hsb.s }, set: { hsb.s = $0; commitHSB() }),
                    colors: [Color(hue: Double(hsb.h), saturation: 0, brightness: Double(hsb.b)),
                             Color(hue: Double(hsb.h), saturation: 1, brightness: Double(hsb.b))]
                )
                ProcreateGradientSlider(
                    label: "B", valueText: "\(Int((hsb.b * 100).rounded()))%",
                    value: Binding(get: { hsb.b }, set: { hsb.b = $0; commitHSB() }),
                    colors: [.black, Color(hue: Double(hsb.h), saturation: Double(hsb.s), brightness: 1)]
                )

                Divider().background(StudioTheme.subtleBorder).padding(.vertical, 2)

                ProcreateGradientSlider(
                    label: "R", valueText: "\(Int((rgb.r * 255).rounded()))",
                    value: Binding(get: { rgb.r }, set: { var c = hsb.rgba; c.r = $0; hsb = c.hsb; commitHSB() }),
                    colors: [RGBAColor(r: 0, g: rgb.g, b: rgb.b).swiftUIColor, RGBAColor(r: 1, g: rgb.g, b: rgb.b).swiftUIColor]
                )
                ProcreateGradientSlider(
                    label: "G", valueText: "\(Int((rgb.g * 255).rounded()))",
                    value: Binding(get: { rgb.g }, set: { var c = hsb.rgba; c.g = $0; hsb = c.hsb; commitHSB() }),
                    colors: [RGBAColor(r: rgb.r, g: 0, b: rgb.b).swiftUIColor, RGBAColor(r: rgb.r, g: 1, b: rgb.b).swiftUIColor]
                )
                ProcreateGradientSlider(
                    label: "B", valueText: "\(Int((rgb.b * 255).rounded()))",
                    value: Binding(get: { rgb.b }, set: { var c = hsb.rgba; c.b = $0; hsb = c.hsb; commitHSB() }),
                    colors: [RGBAColor(r: rgb.r, g: rgb.g, b: 0).swiftUIColor, RGBAColor(r: rgb.r, g: rgb.g, b: 1).swiftUIColor]
                )
            }
        }
    }

    // MARK: - Palettes Tab (10-Column Procreate 30-Swatch Cards)

    private var palettesView: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 10) {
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
                        Label(L10n.t("存入当前色", "Save Swatch", isZH: isZH), systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(StudioTheme.textPrimary)
                    }
                }

                ForEach(store.palettes) { palette in
                    let isDefault = palette.id == store.activePaletteId
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(isZH ? palette.zhName : palette.name)
                                .font(.caption.weight(.bold))
                                .foregroundColor(isDefault ? StudioTheme.accent : StudioTheme.textPrimary)
                            Spacer()
                            Button {
                                store.activePaletteId = palette.id
                                Haptics.selection(store.preferences.hapticsEnabled)
                            } label: {
                                Text(isDefault ? L10n.t("默认", "Default", isZH: isZH) : L10n.t("设为默认", "Set Default", isZH: isZH))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(isDefault ? .white : StudioTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(isDefault ? StudioTheme.accent : StudioTheme.elevatedSurface)
                                    .clipShape(Capsule())
                            }
                        }

                        // 10-column tight Procreate swatch grid (up to 30 slots)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 10), spacing: 2) {
                            ForEach(0..<30, id: \.self) { slot in
                                if slot < palette.colors.count {
                                    let c = palette.colors[slot]
                                    swatchCell(color: c, paletteId: palette.id, removable: !palette.isBuiltIn)
                                } else {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(StudioTheme.railSurface)
                                        .frame(height: 22)
                                        .onTapGesture {
                                            store.activePaletteId = palette.id
                                            store.addColorToActivePalette(store.currentColor)
                                            Haptics.light(store.preferences.hapticsEnabled)
                                        }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(StudioTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(isDefault ? StudioTheme.accent.opacity(0.45) : StudioTheme.subtleBorder, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Shared 10-Slot History + Pinned Active Palette Strip

    private var historyAndActivePaletteStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.t("历史记录", "History", isZH: isZH))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                if !store.recentColors.isEmpty {
                    Button(L10n.t("清空", "Clear", isZH: isZH)) {
                        store.clearColorHistory()
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(StudioTheme.textSecondary)
                }
            }
            // 10-slot rounded history strip
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { idx in
                    if idx < store.recentColors.count {
                        let c = store.recentColors[idx]
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(c.swiftUIColor)
                            .frame(height: 22)
                            .frame(maxWidth: .infinity)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(StudioTheme.subtleBorder, lineWidth: 0.6))
                            .onTapGesture {
                                store.selectColor(c, pushRecent: false)
                                syncFromStore()
                            }
                    } else {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(StudioTheme.railSurface)
                            .frame(height: 22)
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            // Pinned Active Palette quick grid (10 × 2 with drag SwatchDrop!)
            if let active = store.palettes.first(where: { $0.id == store.activePaletteId }) {
                Text(isZH ? active.zhName : active.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(StudioTheme.textSecondary)
                    .padding(.top, 2)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 10), spacing: 2) {
                    ForEach(0..<min(20, max(10, active.colors.count)), id: \.self) { idx in
                        if idx < active.colors.count {
                            swatchCell(color: active.colors[idx], paletteId: active.id, removable: false)
                        } else {
                            RoundedRectangle(cornerRadius: 3).fill(StudioTheme.railSurface).frame(height: 20)
                        }
                    }
                }
            }
        }
    }

    private func swatchCell(color: RGBAColor, paletteId: UUID, removable: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(color.swiftUIColor)
            .frame(height: 21)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(StudioTheme.subtleBorder, lineWidth: 0.4))
            .onTapGesture {
                store.selectColor(color, pushRecent: true)
                syncFromStore()
            }
            // SwatchDrop directly onto canvas!
            .gesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .named("StudioSpace"))
                    .onChanged { val in
                        if !store.isDraggingColorDrop {
                            store.selectColor(color, pushRecent: true)
                            store.isDraggingColorDrop = true
                            Haptics.light(store.preferences.hapticsEnabled)
                        }
                        store.colorDropDragPoint = val.location
                    }
                    .onEnded { val in
                        store.isDraggingColorDrop = false
                        store.activePopover = .none
                        store.dropColor(atScreenPoint: val.location)
                    }
            )
            .contextMenu {
                if removable {
                    Button(role: .destructive) {
                        store.removeColorFromPalette(paletteId: paletteId, color: color)
                    } label: {
                        Label(L10n.t("删除色块", "Remove Swatch", isZH: isZH), systemImage: "trash")
                    }
                }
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

// MARK: - Detachable Floating Color Companion Window

struct FloatingColorCompanionView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var hsb: HSBColor = HSBColor(h: 0.58, s: 0.9, b: 1.0)
    @State private var offset: CGSize = CGSize(width: 90, height: -90)
    @State private var dragStart: CGSize = .zero

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(StudioTheme.textSecondary.opacity(0.45))
                    .frame(width: 34, height: 4)
                    .padding(.vertical, 4)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.isFloatingColorCompanion = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(StudioTheme.textSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { g in
                        if dragStart == .zero { dragStart = offset }
                        offset = CGSize(width: dragStart.width + g.translation.width,
                                        height: dragStart.height + g.translation.height)
                    }
                    .onEnded { _ in dragStart = .zero }
            )

            ConcentricColorDiscView(hsb: $hsb, isZoomed: false) {
                store.selectColor(hsb.rgba, pushRecent: true)
            }
            .frame(width: 176, height: 176)
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .studioGlassRoundedRect(cornerRadius: 22)
        .offset(offset)
        .onAppear { hsb = store.currentColor.hsb }
        .onChange(of: store.currentColor) { newC in
            hsb = newC.hsb
        }
    }
}

// MARK: - True Concentric Circular Saturation-Brightness Disc inside Hue Ring

private struct ConcentricColorDiscView: View {
    @Binding var hsb: HSBColor
    let isZoomed: Bool
    let onChange: () -> Void
    @State private var dragMode: Int = 0 // 0 = idle, 1 = hue ring, 2 = inner disc

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            let outerR = size * 0.48
            let ringWidth: CGFloat = max(20, size * 0.115)
            let innerR = max(36, outerR - ringWidth - 8)
            let hueKnobR = outerR - ringWidth * 0.5
            let hueAng = CGFloat(hsb.h) * 2.0 * .pi

            ZStack {
                // Outer smooth Hue Ring
                if !isZoomed {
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
                        .shadow(color: StudioTheme.shadowColor.opacity(0.35), radius: 6)

                    // Luminous Hue knob reticle
                    Circle()
                        .fill(Color(hue: Double(hsb.h), saturation: 1, brightness: 1))
                        .frame(width: ringWidth - 2, height: ringWidth - 2)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        .shadow(color: .black.opacity(0.35), radius: 4)
                        .position(
                            x: center.x + cos(hueAng) * hueKnobR,
                            y: center.y + sin(hueAng) * hueKnobR
                        )
                        .allowsHitTesting(false)
                }

                // True CIRCULAR inner Saturation-Brightness Disc (zero square edges!)
                let discR = isZoomed ? outerR : innerR
                if let img = DiscImageCache.svDisc(hue: hsb.h) {
                    Image(uiImage: img)
                        .resizable()
                        .frame(width: discR * 2, height: discR * 2)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(StudioTheme.subtleBorder, lineWidth: 0.8))
                        .shadow(color: StudioTheme.shadowColor.opacity(0.3), radius: 5)
                        .position(center)
                        .allowsHitTesting(false)
                }

                // Inner reticle mapped accurately onto circular disc
                let innerPos = discPoint(s: hsb.s, b: hsb.b, radius: discR)
                Circle()
                    .fill(hsb.rgba.swiftUIColor)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                    .overlay(Circle().stroke(Color.black.opacity(0.28), lineWidth: 1).padding(2.5))
                    .shadow(color: .black.opacity(0.45), radius: 4)
                    .position(x: center.x + innerPos.x, y: center.y + innerPos.y)
                    .allowsHitTesting(false)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.location.x - center.x
                        let dy = value.location.y - center.y
                        let dist = hypot(dx, dy)
                        let discR = isZoomed ? outerR : innerR

                        if dragMode == 0 {
                            dragMode = (!isZoomed && dist >= innerR + 2) ? 1 : 2
                        }

                        if dragMode == 1 {
                            var ang = atan2(dy, dx) / (2 * .pi)
                            if ang < 0 { ang += 1 }
                            hsb.h = Float(ang)
                            onChange()
                        } else {
                            let sb = sbFromDisc(dx: dx, dy: dy, radius: discR)
                            hsb.s = sb.s
                            hsb.b = sb.b
                            onChange()
                        }
                    }
                    .onEnded { _ in dragMode = 0 }
            )
            // Double-tap snaps cleanly to pure white / black / saturated edge (Procreate feel!)
            .onTapGesture(count: 2) {
                if hsb.s < 0.15 && hsb.b > 0.85 {
                    hsb.s = 0; hsb.b = 0 // Black
                } else if hsb.b < 0.15 {
                    hsb.s = 1; hsb.b = 1 // Pure saturated
                } else {
                    hsb.s = 0; hsb.b = 1 // Pure white
                }
                onChange()
            }
        }
    }

    // Map (s, b) inside a circular disc using polar-warped square mapping so corners stay reachable & smooth!
    private func discPoint(s: Float, b: Float, radius: CGFloat) -> CGPoint {
        let u = CGFloat(s) * 2.0 - 1.0
        let v = CGFloat(1.0 - b) * 2.0 - 1.0
        // Elliptical grid mapping (square -> unit circle)
        let cx = u * sqrt(max(0, 1.0 - (v * v) * 0.5))
        let cy = v * sqrt(max(0, 1.0 - (u * u) * 0.5))
        return CGPoint(x: cx * radius, y: cy * radius)
    }

    private func sbFromDisc(dx: CGFloat, dy: CGFloat, radius: CGFloat) -> (s: Float, b: Float) {
        let r = max(1, radius)
        var x = dx / r
        var y = dy / r
        let len = hypot(x, y)
        if len > 1.0 { x /= len; y /= len }
        // Inverse elliptical grid mapping (circle -> square)
        let t1 = 2.0 + x * x - y * y + 2.0 * sqrt(2.0) * x
        let t2 = 2.0 + x * x - y * y - 2.0 * sqrt(2.0) * x
        let u = 0.5 * sqrt(max(0, t1)) - 0.5 * sqrt(max(0, t2))
        let s1 = 2.0 - x * x + y * y + 2.0 * sqrt(2.0) * y
        let s2 = 2.0 - x * x + y * y - 2.0 * sqrt(2.0) * y
        let v = 0.5 * sqrt(max(0, s1)) - 0.5 * sqrt(max(0, s2))
        let sat = max(0, min(1, Float((u + 1.0) * 0.5)))
        let bri = max(0, min(1, Float(1.0 - (v + 1.0) * 0.5)))
        return (sat, bri)
    }
}

// MARK: - Bespoke Wide Procreate Gradient Pill Slider

struct ProcreateGradientSlider: View {
    let label: String
    let valueText: String
    @Binding var value: Float
    let colors: [Color]

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(StudioTheme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(StudioTheme.cardSurface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(StudioTheme.subtleBorder, lineWidth: 0.6))
            }

            GeometryReader { geo in
                let w = geo.size.width
                let thumbD: CGFloat = 24
                let travel = max(1, w - thumbD)
                ZStack(alignment: .leading) {
                    LinearGradient(gradient: Gradient(colors: colors), startPoint: .leading, endPoint: .trailing)
                        .frame(height: 22)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(StudioTheme.subtleBorder, lineWidth: 0.7))

                    Circle()
                        .fill(Color.clear)
                        .frame(width: thumbD, height: thumbD)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        .overlay(Circle().stroke(Color.black.opacity(0.28), lineWidth: 1).padding(2))
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .offset(x: CGFloat(max(0, min(1, value))) * travel)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            value = Float(max(0, min(1, (g.location.x - thumbD * 0.5) / travel)))
                        }
                )
            }
            .frame(height: 24)
        }
    }
}

private struct CustomSVFieldView: View {
    @Binding var hsb: HSBColor
    let onChange: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [.white, Color(hue: Double(hsb.h), saturation: 1, brightness: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(hsb.rgba.swiftUIColor)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                    .overlay(Circle().stroke(Color.black.opacity(0.3), lineWidth: 1).padding(2.5))
                    .shadow(color: .black.opacity(0.45), radius: 4)
                    .position(x: CGFloat(hsb.s) * w, y: CGFloat(1.0 - hsb.b) * h)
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

// MARK: - Cached High-Speed Bitmap Generator for True Circular Disc & Harmony Wheel

@MainActor
private enum DiscImageCache {
    private static var lastHueBucket: Int = -1
    private static var cachedSVDisc: UIImage?
    private static var lastHarmonyBri: Int = -1
    private static var cachedHarmony: UIImage?

    static func svDisc(hue: Float) -> UIImage? {
        let bucket = Int((hue * 360.0).rounded()) % 360
        if bucket == lastHueBucket, let img = cachedSVDisc {
            return img
        }
        let size = 192
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let r = Float(size) * 0.5
        let hNorm = Float(bucket) / 360.0
        for py in 0..<size {
            let y = (Float(py) + 0.5 - r) / r
            for px in 0..<size {
                let x = (Float(px) + 0.5 - r) / r
                let len = hypot(x, y)
                if len > 1.02 { continue }
                let cx = len > 1 ? x / len : x
                let cy = len > 1 ? y / len : y
                let t1 = 2.0 + cx * cx - cy * cy + 2.0 * sqrt(2.0) * cx
                let t2 = 2.0 + cx * cx - cy * cy - 2.0 * sqrt(2.0) * cx
                let u = 0.5 * sqrt(max(0, t1)) - 0.5 * sqrt(max(0, t2))
                let s1 = 2.0 - cx * cx + cy * cy + 2.0 * sqrt(2.0) * cy
                let s2 = 2.0 - cx * cx + cy * cy - 2.0 * sqrt(2.0) * cy
                let v = 0.5 * sqrt(max(0, s1)) - 0.5 * sqrt(max(0, s2))
                let sat = max(0, min(1, (u + 1.0) * 0.5))
                let bri = max(0, min(1, 1.0 - (v + 1.0) * 0.5))
                let rgb = HSBColor(h: hNorm, s: sat, b: bri).rgba
                let alpha = len > 0.99 ? max(0, min(1, (1.02 - len) / 0.03)) : 1.0
                let idx = (py * size + px) * 4
                pixels[idx] = UInt8(rgb.r * alpha * 255)
                pixels[idx + 1] = UInt8(rgb.g * alpha * 255)
                pixels[idx + 2] = UInt8(rgb.b * alpha * 255)
                pixels[idx + 3] = UInt8(alpha * 255)
            }
        }
        let img = makeCGImage(pixels: pixels, size: size)
        lastHueBucket = bucket
        cachedSVDisc = img
        return img
    }

    static func harmonyWheel(brightness: Float) -> UIImage? {
        let bucket = Int((brightness * 100).rounded())
        if bucket == lastHarmonyBri, let img = cachedHarmony {
            return img
        }
        let size = 192
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let r = Float(size) * 0.5
        let bri = Float(bucket) / 100.0
        for py in 0..<size {
            let y = (Float(py) + 0.5 - r) / r
            for px in 0..<size {
                let x = (Float(px) + 0.5 - r) / r
                let len = hypot(x, y)
                if len > 1.02 { continue }
                var ang = atan2(y, x) / (2.0 * Float.pi)
                if ang < 0 { ang += 1.0 }
                let rgb = HSBColor(h: ang, s: min(1, len), b: bri).rgba
                let alpha = len > 0.99 ? max(0, min(1, (1.02 - len) / 0.03)) : 1.0
                let idx = (py * size + px) * 4
                pixels[idx] = UInt8(rgb.r * alpha * 255)
                pixels[idx + 1] = UInt8(rgb.g * alpha * 255)
                pixels[idx + 2] = UInt8(rgb.b * alpha * 255)
                pixels[idx + 3] = UInt8(alpha * 255)
            }
        }
        let img = makeCGImage(pixels: pixels, size: size)
        lastHarmonyBri = bucket
        cachedHarmony = img
        return img
    }

    private static func makeCGImage(pixels: [UInt8], size: Int) -> UIImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                  width: size, height: size,
                  bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: size * 4, space: cs,
                  bitmapInfo: CGBitmapInfo(rawValue: info),
                  provider: provider, decode: nil,
                  shouldInterpolate: true, intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg)
    }
}
#endif

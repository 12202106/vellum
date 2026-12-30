#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

struct BrushLibraryView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var selectedCategory: BrushCategory = .inking
    @State private var editingBrush: BrushPreset?

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(L10n.t("画笔库", "Brush Library", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Button {
                    let copy = store.duplicateBrush(store.activeBrushPreset)
                    editingBrush = copy
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().background(StudioTheme.subtleBorder)

            HStack(spacing: 0) {
                // Category rail
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(BrushCategory.allCases, id: \.self) { cat in
                            let selected = cat == selectedCategory
                            Button {
                                selectedCategory = cat
                                Haptics.selection(store.preferences.hapticsEnabled)
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: cat.systemImage)
                                        .font(.system(size: 16))
                                    Text(isZH ? cat.titleZH : cat.titleEN)
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                }
                                .foregroundColor(selected ? StudioTheme.accent : StudioTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(selected ? StudioTheme.accent.opacity(0.18) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(width: 82)
                .background(StudioTheme.railSurface)

                Divider().background(StudioTheme.subtleBorder)

                // Preset list with enhanced procedural stroke previews
                ScrollView {
                    VStack(spacing: 8) {
                        let list = store.brushPresets.filter { $0.category == selectedCategory }
                        ForEach(list) { preset in
                            let isActive = preset.id == store.activeBrushId
                            let isModified = store.isBrushModified(preset)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(isZH ? preset.zhName : preset.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(isActive ? .white : StudioTheme.textPrimary)
                                        .lineLimit(1)
                                    if isModified {
                                        Circle()
                                            .fill(isActive ? Color.white : StudioTheme.accent)
                                            .frame(width: 6, height: 6)
                                    } else if !preset.isBuiltIn {
                                        Text(L10n.t("自定", "Custom", isZH: isZH))
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(isActive ? .white : StudioTheme.accent)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.white.opacity(isActive ? 0.22 : 0.10))
                                            .clipShape(Capsule())
                                    }
                                    Spacer()
                                    Button {
                                        editingBrush = preset
                                    } label: {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(isActive ? .white : StudioTheme.textSecondary)
                                            .padding(5)
                                    }
                                }
                                BrushStrokePreview(preset: preset, color: isActive ? .white : StudioTheme.textPrimary.opacity(0.84))
                                    .frame(height: 30)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(isActive ? StudioTheme.accent.opacity(0.82) : StudioTheme.cardSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                // Procreate behavior: tapping the active brush opens Brush Studio directly
                                if isActive {
                                    editingBrush = preset
                                } else {
                                    store.selectBrush(preset)
                                }
                            }
                            .contextMenu {
                                Button {
                                    editingBrush = preset
                                } label: {
                                    Label(L10n.t("在画笔工作室中编辑", "Edit in Brush Studio", isZH: isZH), systemImage: "slider.horizontal.3")
                                }
                                Button {
                                    let copy = store.duplicateBrush(preset)
                                    editingBrush = copy
                                } label: {
                                    Label(L10n.t("复制画笔", "Duplicate Brush", isZH: isZH), systemImage: "plus.square.on.square")
                                }
                                if isModified {
                                    Button {
                                        store.resetBrushToDefault(id: preset.id)
                                    } label: {
                                        Label(L10n.t("重置为默认", "Reset to Default", isZH: isZH), systemImage: "arrow.counterclockwise")
                                    }
                                }
                                if !preset.isBuiltIn {
                                    Divider()
                                    Button(role: .destructive) {
                                        store.deleteCustomBrush(id: preset.id)
                                    } label: {
                                        Label(L10n.t("删除画笔", "Delete Brush", isZH: isZH), systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
        .onAppear {
            selectedCategory = store.activeBrushPreset.category
        }
        .fullScreenCover(item: $editingBrush) { brush in
            BrushStudioView(
                brush: brush,
                isZH: isZH,
                onSave: { updated in store.updateBrush(updated) },
                onDelete: { id in store.deleteCustomBrush(id: id) },
                onDuplicate: { src in store.duplicateBrush(src) }
            )
            .environmentObject(store)
        }
    }
}

private struct BrushStrokePreview: View {
    let preset: BrushPreset
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let stepCount = max(14, min(64, Int(56.0 / max(0.35, min(2.0, preset.spacing * 8.0)))))
            for i in 0..<stepCount {
                let t = CGFloat(i) / CGFloat(max(1, stepCount - 1))
                let x = 8 + t * (w - 16)
                let y = h * 0.5 + sin(t * .pi * 2.0) * (h * 0.24)
                let sProg = preset.taperStart > 0.01 ? min(1, t / CGFloat(max(0.05, preset.taperStart * 0.5))) : 1
                let eProg = preset.taperEnd > 0.01 ? min(1, (1 - t) / CGFloat(max(0.05, preset.taperEnd * 0.5))) : 1
                let taper = min(sProg, eProg)
                let pressureWave = sin(t * .pi)
                let baseR = CGFloat(max(2.0, min(11.0, preset.diameterPx(for: preset.defaultSize) * 0.14)))
                let minTip = CGFloat(1.0 - preset.taperTipSharpness * 0.72)
                let r = max(0.9, baseR * (minTip + (1 - minTip) * taper) * (1.0 - CGFloat(preset.pressureSize) * 0.45 + CGFloat(preset.pressureSize) * 0.45 * pressureWave))
                let fallOff: Float = preset.fallOff > 0.01 ? max(0.08, 1.0 - Float(t) * preset.fallOff * 0.95) : 1.0
                let alpha = Double(max(0.18, min(1.0, preset.defaultOpacity * preset.flow * fallOff * (0.55 + 0.45 * Float(pressureWave)))))

                let scatterAmt = CGFloat(preset.scatter) * 4.5
                let jitterY = scatterAmt > 0.2 ? sin(CGFloat(i) * 3.7) * scatterAmt : 0
                let ry = r * CGFloat(max(0.28, preset.roundness))
                let rect = CGRect(x: x - r, y: y + jitterY - ry, width: r * 2, height: ry * 2)

                let dotColor: Color
                if preset.hueJitter > 0.02 {
                    dotColor = Color(hue: Double((t * CGFloat(preset.hueJitter) * 2.5).truncatingRemainder(dividingBy: 1.0)), saturation: 0.75, brightness: 1.0).opacity(alpha)
                } else {
                    dotColor = color.opacity(alpha)
                }

                if preset.hardness < 0.45 {
                    ctx.fill(Path(ellipseIn: rect.insetBy(dx: -1, dy: -1)), with: .color(dotColor.opacity(0.32)))
                    ctx.fill(Path(ellipseIn: rect.insetBy(dx: 1, dy: 1)), with: .color(dotColor.opacity(0.75)))
                } else {
                    ctx.fill(Path(ellipseIn: rect), with: .color(dotColor))
                }
            }
        }
    }
}
#endif

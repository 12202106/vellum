#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

struct LayersPopoverView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var expandedBlendLayerId: UUID?
    @State private var optionsLayer: LayerMetadata?
    @State private var renameTarget: LayerMetadata?
    @State private var renameText = ""
    @State private var showBgColorPicker = false

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(L10n.t("图层", "Layers", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(.white)
                Text("(\(store.layers.count)/\(store.spec.maxRecommendedLayers))")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Button {
                    store.addLayer()
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().background(StudioTheme.subtleBorder)

            // Layer list (top-to-bottom visually)
            List {
                ForEach(Array(store.layers.reversed())) { layer in
                    layerRow(layer)
                        .listRowInsets(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.deleteLayer(id: layer.id)
                            } label: {
                                Label(L10n.t("删除", "Delete", isZH: isZH), systemImage: "trash")
                            }
                            Button {
                                store.duplicateLayer(id: layer.id)
                            } label: {
                                Label(L10n.t("复制", "Duplicate", isZH: isZH), systemImage: "plus.square.on.square")
                            }
                            .tint(StudioTheme.accent)
                            Button {
                                store.updateLayer(layer.id) { $0.isLocked.toggle() }
                            } label: {
                                Label(layer.isLocked ? L10n.t("解锁", "Unlock", isZH: isZH) : L10n.t("锁定", "Lock", isZH: isZH),
                                      systemImage: layer.isLocked ? "lock.open" : "lock")
                            }
                            .tint(.orange)
                        }
                }
                .onMove { source, dest in
                    store.moveLayers(from: source, to: dest)
                }

                // Background Color row
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(store.backgroundColor.swiftUIColor)
                        .frame(width: 44, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 1))
                        .opacity(store.backgroundVisible ? 1 : 0.35)
                    Text(L10n.t("背景色", "Background Color", isZH: isZH))
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        store.toggleBackgroundVisibility()
                    } label: {
                        Image(systemName: store.backgroundVisible ? "checkmark.square.fill" : "square")
                            .font(.title3)
                            .foregroundColor(store.backgroundVisible ? StudioTheme.accent : .white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(StudioTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { showBgColorPicker = true }
                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 10, trailing: 8))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .sheet(item: $optionsLayer) { layer in
            LayerOptionsSheet(
                layer: layer,
                canMergeDown: (store.layers.firstIndex(where: { $0.id == layer.id }) ?? 0) > 0,
                isZH: isZH,
                onRename: {
                    optionsLayer = nil
                    renameTarget = layer
                    renameText = layer.name
                }
            )
            .environmentObject(store)
        }
        .sheet(isPresented: $showBgColorPicker) {
            BackgroundColorSheet(isZH: isZH)
                .environmentObject(store)
        }
        .alert(L10n.t("重命名图层", "Rename Layer", isZH: isZH), isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField(L10n.t("图层名称", "Layer Name", isZH: isZH), text: $renameText)
            Button(L10n.t("取消", "Cancel", isZH: isZH), role: .cancel) { renameTarget = nil }
            Button(L10n.t("保存", "Save", isZH: isZH)) {
                if let target = renameTarget {
                    store.updateLayer(target.id) { $0.name = renameText.isEmpty ? $0.name : renameText }
                }
                renameTarget = nil
            }
        }
    }

    private func layerRow(_ layer: LayerMetadata) -> some View {
        let isActive = layer.id == store.activeLayerId
        let isExpanded = expandedBlendLayerId == layer.id

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                if layer.isClippingMask {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption.bold())
                        .foregroundColor(StudioTheme.accent)
                }

                // Live layer thumbnail with crisp checkerboard transparency backdrop
                ZStack {
                    CheckerboardThumbnail()
                    if let thumb = store.layerThumbnails[layer.id] {
                        Image(uiImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                }
                .frame(width: 46, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(layer.isAlphaLocked ? Color.cyan : Color.white.opacity(0.2), lineWidth: layer.isAlphaLocked ? 1.5 : 0.8)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(layer.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if layer.isLocked {
                            Image(systemName: "lock.fill").font(.system(size: 9)).foregroundColor(.orange)
                        }
                        if layer.isAlphaLocked {
                            Text(L10n.t("阿尔法锁定", "Alpha Lock", isZH: isZH))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.cyan)
                        }
                        if layer.isReference {
                            Text(L10n.t("参考", "Ref", isZH: isZH))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.yellow)
                        }
                        if layer.isClippingMask {
                            Text(L10n.t("剪辑", "Clip", isZH: isZH))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(StudioTheme.accent)
                        }
                    }
                }

                Spacer()

                // Blend mode badge (taps to expand opacity + blend mode picker)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expandedBlendLayerId = isExpanded ? nil : layer.id
                    }
                } label: {
                    Text(layer.blendMode.badge)
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundColor(isActive ? .white : StudioTheme.textSecondary)
                        .frame(minWidth: 26, minHeight: 24)
                        .padding(.horizontal, 4)
                        .background(Color.white.opacity(isExpanded ? 0.25 : 0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                // Visibility checkbox
                Button {
                    store.updateLayer(layer.id) { $0.isVisible.toggle() }
                } label: {
                    Image(systemName: layer.isVisible ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundColor(layer.isVisible ? (isActive ? .white : StudioTheme.accent) : .white.opacity(0.35))
                }
                .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isActive {
                    optionsLayer = layer
                } else {
                    store.activeLayerId = layer.id
                    Haptics.selection(store.preferences.hapticsEnabled)
                }
            }

            // Expandable opacity & 14-mode blend picker
            if isExpanded {
                VStack(spacing: 8) {
                    HStack {
                        Text(L10n.t("不透明度", "Opacity", isZH: isZH))
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()
                        Text("\(Int((layer.opacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(layer.opacity) },
                            set: { val in store.updateLayer(layer.id) { $0.opacity = Float(val) } }
                        ),
                        in: 0...1
                    )
                    .tint(.white)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(BlendMode.allCases, id: \.self) { mode in
                                Button {
                                    store.updateLayer(layer.id) { $0.blendMode = mode }
                                } label: {
                                    Text(isZH ? mode.titleZH : mode.titleEN)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(layer.blendMode == mode ? .black : .white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(layer.blendMode == mode ? Color.white : Color.white.opacity(0.14))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isActive ? StudioTheme.accent.opacity(0.75) : StudioTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct LayerOptionsSheet: View {
    @EnvironmentObject private var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    let layer: LayerMetadata
    let canMergeDown: Bool
    let isZH: Bool
    let onRename: () -> Void

    private var currentLayer: LayerMetadata {
        store.layers.first { $0.id == layer.id } ?? layer
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { onRename() } label: {
                        Label(L10n.t("重命名", "Rename", isZH: isZH), systemImage: "pencil")
                    }
                    Button {
                        store.selectLayerContents(id: layer.id)
                        dismiss()
                    } label: {
                        Label(L10n.t("选择图层内容", "Select Contents", isZH: isZH), systemImage: "lasso")
                    }
                    Button {
                        store.clearActiveLayer()
                        dismiss()
                    } label: {
                        Label(L10n.t("清空图层", "Clear", isZH: isZH), systemImage: "xmark.square")
                    }
                    Button {
                        store.fillLayer(id: layer.id)
                        dismiss()
                    } label: {
                        Label(L10n.t("填充当前颜色", "Fill Layer", isZH: isZH), systemImage: "drop.fill")
                    }
                    Button {
                        store.invertLayer(id: layer.id)
                        dismiss()
                    } label: {
                        Label(L10n.t("反相", "Invert", isZH: isZH), systemImage: "circle.lefthalf.filled")
                    }
                }

                Section {
                    Toggle(L10n.t("阿尔法锁定", "Alpha Lock", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isAlphaLocked },
                        set: { val in store.updateLayer(layer.id) { $0.isAlphaLocked = val } }
                    ))
                    Toggle(L10n.t("剪辑蒙版", "Clipping Mask", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isClippingMask },
                        set: { val in store.updateLayer(layer.id) { $0.isClippingMask = val } }
                    ))
                    Toggle(L10n.t("参考图层 (ColorDrop)", "Reference Layer", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isReference },
                        set: { val in store.updateLayer(layer.id) { $0.isReference = val } }
                    ))
                    Toggle(L10n.t("锁定图层", "Lock", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isLocked },
                        set: { val in store.updateLayer(layer.id) { $0.isLocked = val } }
                    ))
                }

                Section {
                    if canMergeDown {
                        Button {
                            store.mergeDown(id: layer.id)
                            dismiss()
                        } label: {
                            Label(L10n.t("向下合并", "Merge Down", isZH: isZH), systemImage: "square.stack.3d.down.right")
                        }
                    }
                    Button {
                        store.flattenAllLayers()
                        dismiss()
                    } label: {
                        Label(L10n.t("拼合所有图层", "Flatten All", isZH: isZH), systemImage: "rectangle.stack.fill")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(StudioTheme.panelSurface)
            .navigationTitle(currentLayer.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("完成", "Done", isZH: isZH)) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}

private struct BackgroundColorSheet: View {
    @EnvironmentObject private var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    let isZH: Bool

    private let swatches = [
        "#FFFFFF", "#F7F4EE", "#EAE4DC", "#C6BDB2", "#7C8594", "#2F343D",
        "#141622", "#000000", "#FFE5EC", "#E2ECE9", "#DFE7FD", "#FFF1E6",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(store.backgroundColor.swiftUIColor)
                    .frame(height: 90)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 1))
                    .padding(.horizontal)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(swatches, id: \.self) { hex in
                        Circle()
                            .fill(RGBAColor(hex: hex).swiftUIColor)
                            .frame(height: 52)
                            .overlay(
                                Circle().stroke(
                                    store.backgroundColor.hexString == hex ? StudioTheme.accent : Color.white.opacity(0.25),
                                    lineWidth: store.backgroundColor.hexString == hex ? 3 : 1
                                )
                            )
                            .onTapGesture {
                                store.setBackgroundColor(RGBAColor(hex: hex))
                            }
                    }
                }
                .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 16)
            .background(StudioTheme.panelSurface)
            .navigationTitle(L10n.t("背景颜色", "Background Color", isZH: isZH))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("完成", "Done", isZH: isZH)) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }
}

private struct CheckerboardThumbnail: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 6
            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.78)))
            for r in 0..<rows {
                for c in 0..<cols where (r + c) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)),
                             with: .color(Color(white: 0.62)))
                }
            }
        }
    }
}
#endif

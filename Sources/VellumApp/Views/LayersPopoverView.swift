#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import VellumCore

struct LayersPopoverView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var expandedBlendLayerId: UUID?
    @State private var selectedBlendCat: BlendModeCategory = .darken
    @State private var optionsLayer: LayerMetadata?
    @State private var renameTarget: LayerMetadata?
    @State private var renameGroupTarget: LayerGroup?
    @State private var renameText = ""
    @State private var showBgColorPicker = false

    private var isZH: Bool { store.isZH }

    private enum LayerListItem: Identifiable {
        case groupHeader(LayerGroup)
        case mask(LayerMetadata, indented: Bool)
        case layer(LayerMetadata, indented: Bool)

        var id: String {
            switch self {
            case .groupHeader(let g): return "grp-\(g.id.uuidString)"
            case .mask(let l, _): return "msk-\(l.id.uuidString)"
            case .layer(let l, _): return "lyr-\(l.id.uuidString)"
            }
        }
    }

    private var displayItems: [LayerListItem] {
        var result: [LayerListItem] = []
        var renderedGroups = Set<UUID>()
        for layer in store.layers.reversed() {
            if let gid = layer.groupId, let grp = store.groups.first(where: { $0.id == gid }) {
                if !renderedGroups.contains(gid) {
                    renderedGroups.insert(gid)
                    result.append(.groupHeader(grp))
                }
                if grp.isExpanded {
                    if layer.hasMask {
                        result.append(.mask(layer, indented: true))
                    }
                    result.append(.layer(layer, indented: true))
                }
            } else {
                if layer.hasMask {
                    result.append(.mask(layer, indented: false))
                }
                result.append(.layer(layer, indented: false))
            }
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Text(L10n.t("图层", "Layers", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(StudioTheme.textPrimary)
                Text("(\(store.layers.count)/\(store.spec.maxRecommendedLayers))")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                if store.selectedLayerIds.count >= 2 {
                    Button {
                        store.groupSelectedLayers()
                    } label: {
                        Text(L10n.t("成组", "Group", isZH: isZH))
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(StudioTheme.accent)
                            .clipShape(Capsule())
                    }
                }
                Button {
                    store.addLayer()
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if store.soloSavedVisibility != nil {
                HStack {
                    Image(systemName: "eye.fill").font(.caption2).foregroundColor(.yellow)
                    Text(L10n.t("独显模式 · 长按勾选恢复", "Solo Active · Hold checkbox to restore", isZH: isZH))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(StudioTheme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.yellow.opacity(0.20))
            }

            Divider().background(StudioTheme.subtleBorder)

            // Layers & collapsible Groups list (top-to-bottom visually)
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(displayItems) { item in
                        switch item {
                        case .groupHeader(let grp):
                            groupHeaderRow(grp)
                        case .mask(let layer, let indented):
                            maskSubRow(for: layer, indented: indented)
                        case .layer(let layer, let indented):
                            layerRow(layer, indented: indented)
                        }
                    }

                    // Background Color row
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(store.backgroundColor.swiftUIColor)
                            .frame(width: 44, height: 32)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(StudioTheme.subtleBorder, lineWidth: 1))
                            .opacity(store.backgroundVisible ? 1 : 0.35)
                        Text(L10n.t("背景色", "Background Color", isZH: isZH))
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(StudioTheme.textPrimary)
                        Spacer()
                        Button {
                            store.toggleBackgroundVisibility()
                        } label: {
                            Image(systemName: store.backgroundVisible ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundColor(store.backgroundVisible ? StudioTheme.accent : StudioTheme.textSecondary.opacity(0.5))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(StudioTheme.subtleBorder, lineWidth: 0.7))
                    .padding(.top, 4)
                    .onTapGesture { showBgColorPicker = true }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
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
        .alert(L10n.t("重命名", "Rename", isZH: isZH), isPresented: Binding(
            get: { renameTarget != nil || renameGroupTarget != nil },
            set: { if !$0 { renameTarget = nil; renameGroupTarget = nil } }
        )) {
            TextField(L10n.t("名称", "Name", isZH: isZH), text: $renameText)
            Button(L10n.t("取消", "Cancel", isZH: isZH), role: .cancel) {
                renameTarget = nil; renameGroupTarget = nil
            }
            Button(L10n.t("保存", "Save", isZH: isZH)) {
                if let target = renameTarget {
                    store.updateLayer(target.id) { $0.name = renameText.isEmpty ? $0.name : renameText }
                } else if let gTarget = renameGroupTarget, let idx = store.groups.firstIndex(where: { $0.id == gTarget.id }) {
                    store.groups[idx].name = renameText.isEmpty ? store.groups[idx].name : renameText
                }
                renameTarget = nil; renameGroupTarget = nil
            }
        }
    }

    // MARK: - Group Header Row

    private func groupHeaderRow(_ group: LayerGroup) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { store.toggleGroupExpanded(group.id) }
            } label: {
                Image(systemName: group.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.bold())
                    .foregroundColor(StudioTheme.textSecondary)
                    .frame(width: 18)
            }
            Image(systemName: group.isExpanded ? "folder.fill" : "folder")
                .font(.subheadline)
                .foregroundColor(StudioTheme.accent)
            Text(group.name)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(StudioTheme.textPrimary)
                .lineLimit(1)
            if group.isLocked {
                Image(systemName: "lock.fill").font(.caption2).foregroundColor(.orange)
            }
            Spacer()
            Menu {
                Button {
                    renameGroupTarget = group; renameText = group.name
                } label: { Label(L10n.t("重命名组", "Rename Group", isZH: isZH), systemImage: "pencil") }
                Button {
                    store.toggleGroupLocked(group.id)
                } label: { Label(group.isLocked ? L10n.t("解锁组", "Unlock Group", isZH: isZH) : L10n.t("锁定组", "Lock Group", isZH: isZH), systemImage: "lock") }
                Button {
                    store.flattenGroup(group.id)
                } label: { Label(L10n.t("拼合组", "Flatten Group", isZH: isZH), systemImage: "rectangle.stack.fill") }
                Button {
                    store.deleteGroup(group.id, keepLayers: true)
                } label: { Label(L10n.t("解散组", "Ungroup", isZH: isZH), systemImage: "folder.badge.minus") }
                Divider()
                Button(role: .destructive) {
                    store.deleteGroup(group.id, keepLayers: false)
                } label: { Label(L10n.t("删除组及图层", "Delete Group", isZH: isZH), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.subheadline)
                    .foregroundColor(StudioTheme.textSecondary)
            }
            Button {
                store.toggleGroupVisible(group.id)
            } label: {
                Image(systemName: group.isVisible ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundColor(group.isVisible ? StudioTheme.accent : StudioTheme.textSecondary.opacity(0.45))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(StudioTheme.elevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Attached Non-Destructive Layer Mask Sub-Row

    private func maskSubRow(for layer: LayerMetadata, indented: Bool) -> some View {
        let isEditingMask = (store.editingMaskLayerId == layer.id && store.activeLayerId == layer.id)
        return HStack(spacing: 8) {
            Spacer().frame(width: indented ? 30 : 14)
            Image(systemName: "arrow.turn.down.right")
                .font(.caption2.bold())
                .foregroundColor(StudioTheme.textSecondary)
            ZStack {
                Color.white
                if let thumb = store.maskThumbnails[layer.id] {
                    Image(uiImage: thumb).resizable().aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: 40, height: 26)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(isEditingMask ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: isEditingMask ? 1.5 : 0.8))

            Text(L10n.t("图层蒙版", "Layer Mask", isZH: isZH))
                .font(.caption.weight(.semibold))
                .foregroundColor(isEditingMask ? .white : StudioTheme.textPrimary)
            Spacer()
            Menu {
                Button { store.invertMask(on: layer.id) } label: { Label(L10n.t("反相蒙版", "Invert Mask", isZH: isZH), systemImage: "circle.lefthalf.filled") }
                Button { store.clearMask(on: layer.id) } label: { Label(L10n.t("清空 (全白)", "Clear Mask", isZH: isZH), systemImage: "square.fill") }
                Button { store.applyMask(on: layer.id) } label: { Label(L10n.t("应用到图层", "Apply Mask", isZH: isZH), systemImage: "checkmark.seal") }
                Divider()
                Button(role: .destructive) { store.deleteMask(from: layer.id) } label: { Label(L10n.t("删除蒙版", "Delete Mask", isZH: isZH), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.caption).foregroundColor(isEditingMask ? .white : StudioTheme.textSecondary)
            }
            Button {
                store.updateLayer(layer.id) { $0.maskEnabled.toggle() }
            } label: {
                Image(systemName: layer.maskEnabled ? "checkmark.square.fill" : "square")
                    .font(.subheadline)
                    .foregroundColor(layer.maskEnabled ? (isEditingMask ? .white : StudioTheme.accent) : StudioTheme.textSecondary.opacity(0.45))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isEditingMask ? StudioTheme.accent.opacity(0.82) : StudioTheme.cardSurface.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture {
            store.activeLayerId = layer.id
            store.editingMaskLayerId = layer.id
            Haptics.selection(store.preferences.hapticsEnabled)
        }
    }

    // MARK: - Layer Row

    private func layerRow(_ layer: LayerMetadata, indented: Bool) -> some View {
        let isActive = (layer.id == store.activeLayerId && store.editingMaskLayerId != layer.id)
        let isMulti = store.selectedLayerIds.contains(layer.id)
        let isExpanded = expandedBlendLayerId == layer.id
        let primaryText = isActive ? Color.white : StudioTheme.textPrimary
        let secondaryText = isActive ? Color.white.opacity(0.80) : StudioTheme.textSecondary

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                if indented { Spacer().frame(width: 12) }
                if layer.isClippingMask {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption.bold())
                        .foregroundColor(isActive ? .white : StudioTheme.accent)
                }

                // Live GPU-downscaled thumbnail on crisp checkerboard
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
                        .stroke(layer.isAlphaLocked ? Color.cyan : StudioTheme.subtleBorder, lineWidth: layer.isAlphaLocked ? 1.8 : 0.8)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(layer.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if layer.isLocked {
                            Image(systemName: "lock.fill").font(.system(size: 9)).foregroundColor(.orange)
                        }
                        if layer.isAlphaLocked {
                            Text(L10n.t("α锁", "Alpha", isZH: isZH)).font(.system(size: 9, weight: .bold)).foregroundColor(isActive ? .white : .cyan)
                        }
                        if layer.isDrawingAssisted {
                            Text(L10n.t("辅助", "Assisted", isZH: isZH)).font(.system(size: 9, weight: .bold)).foregroundColor(isActive ? .white : .green)
                        }
                        if layer.isReference {
                            Text(L10n.t("参考", "Ref", isZH: isZH)).font(.system(size: 9, weight: .bold)).foregroundColor(.yellow)
                        }
                        if layer.isClippingMask {
                            Text(L10n.t("剪辑", "Clip", isZH: isZH)).font(.system(size: 9, weight: .bold)).foregroundColor(isActive ? .white : StudioTheme.accent)
                        }
                    }
                }

                Spacer()

                // Blend mode badge -> expands 5-category 20-mode picker & opacity
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isExpanded {
                            expandedBlendLayerId = nil
                        } else {
                            expandedBlendLayerId = layer.id
                            selectedBlendCat = layer.blendMode.category
                        }
                    }
                } label: {
                    Text(layer.blendMode.badge)
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundColor(primaryText)
                        .frame(minWidth: 26, minHeight: 24)
                        .padding(.horizontal, 4)
                        .background(isActive ? Color.white.opacity(0.24) : StudioTheme.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                // Visibility checkbox (Long-press to Solo Layer!)
                Image(systemName: layer.isVisible ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundColor(layer.isVisible ? (isActive ? .white : StudioTheme.accent) : secondaryText.opacity(0.5))
                    .onTapGesture {
                        store.updateLayer(layer.id) { $0.isVisible.toggle() }
                    }
                    .onLongPressGesture(minimumDuration: 0.4) {
                        store.toggleSoloLayer(id: layer.id)
                    }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                store.editingMaskLayerId = nil
                if isActive {
                    optionsLayer = layer
                } else {
                    store.activeLayerId = layer.id
                    Haptics.selection(store.preferences.hapticsEnabled)
                }
            }
            .contextMenu {
                Button {
                    optionsLayer = layer
                } label: { Label(L10n.t("图层选项...", "Layer Options...", isZH: isZH), systemImage: "slider.horizontal.3") }
                Button {
                    if isMulti { store.selectedLayerIds.remove(layer.id) } else { store.selectedLayerIds.insert(layer.id) }
                } label: { Label(isMulti ? L10n.t("取消多选", "Deselect", isZH: isZH) : L10n.t("加入多选(成组)", "Select for Group", isZH: isZH), systemImage: "checkmark.circle") }
                Button { store.duplicateLayer(id: layer.id) } label: { Label(L10n.t("复制", "Duplicate", isZH: isZH), systemImage: "plus.square.on.square") }
                Button { store.updateLayer(layer.id) { $0.isLocked.toggle() } } label: { Label(layer.isLocked ? L10n.t("解锁", "Unlock", isZH: isZH) : L10n.t("锁定", "Lock", isZH: isZH), systemImage: "lock") }
                Divider()
                Button(role: .destructive) { store.deleteLayer(id: layer.id) } label: { Label(L10n.t("删除", "Delete", isZH: isZH), systemImage: "trash") }
            }

            // Expandable 5-Category 20 Blend Modes + Opacity + Full-Canvas Scrub trigger
            if isExpanded {
                VStack(spacing: 8) {
                    HStack {
                        Text(L10n.t("不透明度", "Opacity", isZH: isZH)).font(.caption).foregroundColor(primaryText)
                        Spacer()
                        Text("\(Int((layer.opacity * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundColor(primaryText)
                        Button {
                            store.opacityScrubLayerId = layer.id
                            store.activePopover = .none
                            store.showToast(isZH: "在画布左右滑动调不透明度", en: "Slide canvas L/R for opacity")
                        } label: {
                            Image(systemName: "hand.draw")
                                .font(.caption2)
                                .foregroundColor(primaryText)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(Color.white.opacity(isActive ? 0.22 : 0.08))
                                .clipShape(Capsule())
                        }
                    }

                    ProcreateGradientSlider(
                        label: "",
                        valueText: "\(Int((layer.opacity * 100).rounded()))%",
                        value: Binding(
                            get: { layer.opacity },
                            set: { val in store.updateLayer(layer.id) { $0.opacity = val } }
                        ),
                        colors: [Color.clear, isActive ? .white : StudioTheme.accent]
                    )

                    // 5 Procreate Blend Mode Categories
                    HStack(spacing: 4) {
                        ForEach(BlendModeCategory.allCases, id: \.self) { cat in
                            let sel = selectedBlendCat == cat
                            Button { selectedBlendCat = cat } label: {
                                Text(isZH ? cat.titleZH : cat.titleEN)
                                    .font(.system(size: 10, weight: sel ? .bold : .medium))
                                    .foregroundColor(sel ? .black : primaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                    .background(sel ? Color.white : (isActive ? Color.white.opacity(0.18) : StudioTheme.elevatedSurface))
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    // Modes in selected category
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(BlendMode.modes(in: selectedBlendCat), id: \.self) { mode in
                                Button {
                                    store.updateLayer(layer.id) { $0.blendMode = mode }
                                } label: {
                                    Text(isZH ? mode.titleZH : mode.titleEN)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(layer.blendMode == mode ? .black : primaryText)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(layer.blendMode == mode ? Color.white : (isActive ? Color.white.opacity(0.20) : StudioTheme.elevatedSurface))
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
        .background(isActive ? StudioTheme.accent.opacity(0.86) : (isMulti ? StudioTheme.accent.opacity(0.25) : StudioTheme.cardSurface))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(isMulti ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: isMulti ? 1.5 : 0.7))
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
                    Button { onRename() } label: { Label(L10n.t("重命名", "Rename", isZH: isZH), systemImage: "pencil") }
                    Button { store.selectLayerContents(id: layer.id); dismiss() } label: { Label(L10n.t("选择", "Select Contents", isZH: isZH), systemImage: "lasso") }
                    Button { store.activeLayerId = layer.id; store.copyActiveLayer(); dismiss() } label: { Label(L10n.t("拷贝", "Copy", isZH: isZH), systemImage: "doc.on.doc") }
                    Button { store.fillLayer(id: layer.id); dismiss() } label: { Label(L10n.t("填充图层", "Fill Layer", isZH: isZH), systemImage: "drop.fill") }
                    Button { store.clearActiveLayer(); dismiss() } label: { Label(L10n.t("清除", "Clear", isZH: isZH), systemImage: "xmark.square") }
                    Button { store.invertLayer(id: layer.id); dismiss() } label: { Label(L10n.t("反相", "Invert", isZH: isZH), systemImage: "circle.lefthalf.filled") }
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
                    Toggle(L10n.t("绘图辅助", "Drawing Assist", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isDrawingAssisted },
                        set: { val in store.updateLayer(layer.id) { $0.isDrawingAssisted = val } }
                    ))
                    Toggle(L10n.t("参考图层 (ColorDrop)", "Reference", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isReference },
                        set: { val in store.updateLayer(layer.id) { $0.isReference = val } }
                    ))
                    Toggle(L10n.t("锁定图层", "Lock", isZH: isZH), isOn: Binding(
                        get: { currentLayer.isLocked },
                        set: { val in store.updateLayer(layer.id) { $0.isLocked = val } }
                    ))
                    if currentLayer.hasMask {
                        Button(role: .destructive) { store.deleteMask(from: layer.id); dismiss() } label: {
                            Label(L10n.t("删除蒙版", "Delete Mask", isZH: isZH), systemImage: "circle.lefthalf.filled.slash")
                        }
                    } else {
                        Button { store.addMask(to: layer.id); dismiss() } label: {
                            Label(L10n.t("添加蒙版", "Mask", isZH: isZH), systemImage: "rectangle.inset.filled")
                        }
                    }
                }

                Section {
                    if canMergeDown {
                        Button { store.combineDownIntoGroup(id: layer.id); dismiss() } label: {
                            Label(L10n.t("向下组合 (成组)", "Combine Down", isZH: isZH), systemImage: "folder.badge.plus")
                        }
                        Button { store.mergeDown(id: layer.id); dismiss() } label: {
                            Label(L10n.t("向下合并", "Merge Down", isZH: isZH), systemImage: "square.stack.3d.down.right")
                        }
                    }
                    Button { store.flattenAllLayers(); dismiss() } label: {
                        Label(L10n.t("拼合全部", "Flatten", isZH: isZH), systemImage: "rectangle.stack.fill")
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
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(StudioTheme.subtleBorder, lineWidth: 1))
                    .padding(.horizontal)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(swatches, id: \.self) { hex in
                        Circle()
                            .fill(RGBAColor(hex: hex).swiftUIColor)
                            .frame(height: 52)
                            .overlay(
                                Circle().stroke(
                                    store.backgroundColor.hexString == hex ? StudioTheme.accent : StudioTheme.subtleBorder,
                                    lineWidth: store.backgroundColor.hexString == hex ? 3 : 1
                                )
                            )
                            .onTapGesture { store.setBackgroundColor(RGBAColor(hex: hex)) }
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

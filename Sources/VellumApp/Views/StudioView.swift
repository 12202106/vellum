#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI
import UIKit

struct StudioView: View {
    @EnvironmentObject private var galleryStore: GalleryStore
    @EnvironmentObject private var store: StudioStore
    let onBackToGallery: () -> Void

    @State private var showPhotoPicker = false
    @State private var exportItems: [Any]?
    @State private var showShareSheet = false

    private var isZH: Bool { store.isZH }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Full-bleed Metal GPU Canvas
                CanvasMetalView(store: store)
                    .ignoresSafeArea()

                // Interactive Transform Bounding Box + Golden Snapping Guides
                if store.activeTool == .transform {
                    TransformOverlayView(viewSize: geo.size)
                }

                // Floating Reference Companion PiP Window
                if store.isShowingReferenceWindow {
                    ReferenceWindowView()
                }

                // Detached Floating Color Companion (Procreate-style)
                if store.isFloatingColorCompanion {
                    FloatingColorCompanionView()
                }

                // Dismiss backdrop when a popover is open
                if store.activePopover != .none && store.activePopover != .adjustments && store.activePopover != .drawingGuideEditor && store.activePopover != .timelapse && store.activePopover != .textTool && store.activePopover != .quickMenu {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { store.activePopover = .none }
                }

                // Top floating toolbar
                VStack(spacing: 8) {
                    topBar(safeTop: geo.safeAreaInsets.top)
                        .padding(.horizontal, 12)
                        .padding(.top, max(8, geo.safeAreaInsets.top > 0 ? 4 : 10))
                    if let scrubId = store.opacityScrubLayerId,
                       let scrubLayer = store.layers.first(where: { $0.id == scrubId }) {
                        opacityScrubBanner(layer: scrubLayer)
                    }
                    Spacer()
                }

                // Vertical Brush Size / Eyedropper / Opacity / Undo / Redo Sidebar
                HStack {
                    if !store.preferences.leftHandedUI {
                        sidebar
                            .padding(.leading, 10)
                        Spacer()
                    } else {
                        Spacer()
                        sidebar
                            .padding(.trailing, 10)
                    }
                }

                // Contextual bottom bars
                VStack {
                    Spacer()
                    if store.colorDropPendingPoint != nil {
                        colorDropThresholdBar
                            .padding(.bottom, max(16, geo.safeAreaInsets.bottom + 8))
                    } else if store.activePopover == .adjustments {
                        AdjustmentsBottomBar()
                            .padding(.bottom, max(16, geo.safeAreaInsets.bottom + 8))
                    } else if store.activeTool == .liquify {
                        LiquifyBottomBar()
                            .padding(.bottom, max(16, geo.safeAreaInsets.bottom + 8))
                    } else if store.activeTool == .selection {
                        selectionBar
                            .padding(.bottom, max(16, geo.safeAreaInsets.bottom + 8))
                    } else if store.activeTool == .transform {
                        transformBar
                            .padding(.bottom, max(16, geo.safeAreaInsets.bottom + 8))
                    }
                }

                // Zoom / Rotation Status Pill (tap to snap back to Fit & 0°)
                let fitZoom = CanvasViewportTransform.fitTransform(
                    canvasSize: CGSize(width: store.spec.width, height: store.spec.height),
                    viewSize: geo.size
                ).zoomScale
                let relZoomPct = Int(((store.viewportTransform.zoomScale / max(0.01, fitZoom)) * 100).rounded())
                let rotDeg = Int((store.viewportTransform.rotationRad * 180 / .pi).rounded()) % 360
                if abs(relZoomPct - 100) > 4 || abs(rotDeg) > 1 {
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    store.resetViewportToFit(viewSize: geo.size)
                                }
                                Haptics.light(store.preferences.hapticsEnabled)
                            } label: {
                                Text(abs(rotDeg) > 1 ? "\(relZoomPct)% · \(rotDeg)°" : "\(relZoomPct)%")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundColor(StudioTheme.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .studioGlassCapsule()
                            }
                            .padding(.trailing, 14)
                            .padding(.top, max(56, geo.safeAreaInsets.top + 48))
                        }
                        Spacer()
                    }
                }

                // Popovers anchored smoothly in studio overlay
                popoverLayer(geo: geo)

                // Live Eyedropper Loupe
                if store.isShowingEyedropper, let sampled = store.eyedropperSampledColor {
                    EyedropperLoupeView(
                        sampled: sampled,
                        previous: store.currentColor
                    )
                    .position(
                        x: min(max(52, store.eyedropperPoint.x), geo.size.width - 52),
                        y: max(68, store.eyedropperPoint.y - 74)
                    )
                    .allowsHitTesting(false)
                }

                // ColorDrop drag orb
                if store.isDraggingColorDrop {
                    Circle()
                        .fill(store.currentColor.swiftUIColor)
                        .frame(width: 44, height: 44)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                        .position(store.colorDropDragPoint)
                        .allowsHitTesting(false)
                }

                // Live proportional brush size ring while dragging Size slider
                if store.isAdjustingBrushSize {
                    let diamPts = max(6, min(geo.size.width * 0.75, CGFloat(store.activeBrushPreset.diameterPx(for: store.activeBrushSize)) * store.viewportTransform.zoomScale))
                    ZStack {
                        Circle()
                            .stroke(Color.black.opacity(0.55), lineWidth: 3)
                        Circle()
                            .stroke(Color.white.opacity(0.95), lineWidth: 1.5)
                    }
                    .frame(width: diamPts, height: diamPts)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // Floating Size / Opacity numeric capsule + quick Pin memory chips while dragging sidebar sliders
                if let hud = store.hudValueLabel {
                    VStack(spacing: 8) {
                        Text(hud)
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundColor(StudioTheme.textPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .studioGlassCapsule()

                        if store.isAdjustingBrushSize || store.isAdjustingBrushOpacity {
                            let isSize = store.isAdjustingBrushSize
                            let currentVal = isSize ? store.activeBrushSize : store.activeBrushOpacity
                            let pins = isSize ? store.preferences.pinnedBrushSizes : store.preferences.pinnedBrushOpacities
                            HStack(spacing: 6) {
                                Button {
                                    if isSize { store.togglePinBrushSize(currentVal) }
                                    else { store.togglePinBrushOpacity(currentVal) }
                                } label: {
                                    let pinned = pins.contains { abs($0 - currentVal) < 0.03 }
                                    Label(
                                        pinned ? L10n.t("取消标记", "Unpin", isZH: isZH) : L10n.t("标记当前", "Pin", isZH: isZH),
                                        systemImage: pinned ? "pin.slash.fill" : "pin.fill"
                                    )
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(pinned ? Color.orange.opacity(0.85) : StudioTheme.accent.opacity(0.85))
                                    .clipShape(Capsule())
                                }
                                ForEach(Array(pins.enumerated()), id: \.offset) { _, p in
                                    Button {
                                        if isSize { store.activeBrushSize = p }
                                        else { store.activeBrushOpacity = p }
                                        Haptics.selection(store.preferences.hapticsEnabled)
                                    } label: {
                                        Text("\(Int((p * 100).rounded()))%")
                                            .font(.caption2.monospacedDigit().weight(.semibold))
                                            .foregroundColor(StudioTheme.textPrimary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(StudioTheme.elevatedSurface)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .studioGlassCapsule()
                        }
                    }
                    .offset(y: store.isAdjustingBrushSize ? -min(130, geo.size.height * 0.22) : 0)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                // Subtle HUD Toast
                if let toast = store.toastMessage {
                    VStack {
                        Text(toast)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(StudioTheme.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .studioGlassCapsule()
                            .padding(.top, max(62, geo.safeAreaInsets.top + 52))
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "StudioSpace")
        }
        .statusBarHidden(true)
        .sheet(isPresented: $showPhotoPicker) {
            PhotoLibraryPicker { image in
                store.insertPhoto(image)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let items = exportItems {
                ShareSheet(items: items)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { store.activePopover == .timelapse },
            set: { if !$0 { store.activePopover = .none } }
        )) {
            if let id = store.manifest?.id {
                TimelapsePlayerView(
                    frameURLs: galleryStore.storage.timelapseFrameURLs(for: id),
                    isZH: isZH
                )
            }
        }
    }

    // MARK: - Top Floating Toolbar

    private func topBar(safeTop: CGFloat) -> some View {
        HStack(spacing: 6) {
            StudioGlassGroup(spacing: 6) {
                HStack(spacing: 4) {
                    Button(action: onBackToGallery) {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.bold))
                            Text(L10n.t("画廊", "Gallery", isZH: isZH))
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundColor(StudioTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }

                    topIconButton("wrench.and.screwdriver", active: store.activePopover == .actions) {
                        togglePopover(.actions)
                    }
                    topIconButton("wand.and.stars", active: store.activePopover == .adjustments || store.activePopover == .adjustmentsMenu || store.activeTool == .liquify) {
                        if store.activePopover == .adjustments {
                            store.cancelAdjustments()
                        } else if store.activeTool == .liquify {
                            store.cancelLiquify()
                        } else {
                            togglePopover(.adjustmentsMenu)
                        }
                    }
                    topIconButton("lasso", active: store.activeTool == .selection) {
                        if store.activeTool == .selection {
                            store.activeTool = .paint
                        } else {
                            store.activeTool = .selection
                            store.activePopover = .none
                        }
                    }
                    topIconButton("arrow.up.left.and.arrow.down.right", active: store.activeTool == .transform) {
                        if store.activeTool == .transform {
                            store.commitTransform()
                        } else {
                            store.enterTransformMode()
                        }
                    }
                }
                .padding(.horizontal, 4)
                .studioGlassCapsule()
            }

            Spacer(minLength: 8)

            StudioGlassGroup(spacing: 6) {
                HStack(spacing: 4) {
                    topIconButton("paintbrush.pointed.fill", active: store.activeTool == .paint || store.activePopover == .brushes) {
                        if store.activeTool == .paint {
                            togglePopover(.brushes)
                        } else {
                            store.activeTool = .paint
                            store.activePopover = .none
                        }
                    }
                    topIconButton("hand.point.up.left.fill", active: store.activeTool == .smudge) {
                        if store.activeTool == .smudge {
                            togglePopover(.brushes)
                        } else {
                            store.activeTool = .smudge
                            store.activePopover = .none
                        }
                    }
                    topIconButton("eraser.fill", active: store.activeTool == .erase) {
                        if store.activeTool == .erase {
                            togglePopover(.brushes)
                        } else {
                            store.activeTool = .erase
                            store.activePopover = .none
                        }
                    }
                    topIconButton("square.3.layers.3d", active: store.activePopover == .layers) {
                        togglePopover(.layers)
                    }

                    // Draggable Color Circle for ColorDrop + Tap for Color Picker
                    colorWellButton
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 4)
                .studioGlassCapsule()
            }
        }
    }

    private func opacityScrubBanner(layer: LayerMetadata) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.draw")
                .font(.caption.weight(.bold))
                .foregroundColor(StudioTheme.accent)
            Text(layer.name)
                .font(.caption.weight(.semibold))
                .foregroundColor(StudioTheme.textPrimary)
                .lineLimit(1)
            Text("\(Int((layer.opacity * 100).rounded()))%")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundColor(StudioTheme.accent)
            Button {
                store.opacityScrubLayerId = nil
                Haptics.light(store.preferences.hapticsEnabled)
            } label: {
                Text(L10n.t("完成", "Done", isZH: isZH))
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(StudioTheme.accent)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .studioGlassCapsule()
    }

    private func topIconButton(_ systemName: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: {
            Haptics.selection(store.preferences.hapticsEnabled)
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(active ? StudioTheme.accent : StudioTheme.textPrimary.opacity(0.92))
                .frame(width: 34, height: 34)
                .background(active ? StudioTheme.accent.opacity(0.18) : Color.clear)
                .clipShape(Circle())
        }
    }

    private var colorWellButton: some View {
        Circle()
            .fill(store.currentColor.swiftUIColor)
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2))
            .shadow(color: store.currentColor.swiftUIColor.opacity(0.45), radius: 4)
            .contentShape(Circle())
            .onTapGesture {
                Haptics.selection(store.preferences.hapticsEnabled)
                togglePopover(.color)
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                store.swapWithPreviousColor()
                store.showToast(isZH: "已切换至上一颜色", en: "Swapped Previous Color")
            }
            .gesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .named("StudioSpace"))
                    .onChanged { value in
                        if !store.isDraggingColorDrop {
                            store.isDraggingColorDrop = true
                            store.activePopover = .none
                            Haptics.light(store.preferences.hapticsEnabled)
                        }
                        store.colorDropDragPoint = value.location
                    }
                    .onEnded { value in
                        store.isDraggingColorDrop = false
                        store.dropColor(atScreenPoint: value.location)
                    }
            )
    }

    // MARK: - Vertical Brush Size / Opacity Sidebar

    private var sidebar: some View {
        VStack(spacing: 12) {
            VerticalStudioSlider(
                value: Binding(
                    get: { store.activeBrushSize },
                    set: { val in
                        store.activeBrushSize = val
                        store.isAdjustingBrushSize = true
                        store.isAdjustingBrushOpacity = false
                        let px = Int(store.activeBrushPreset.diameterPx(for: val).rounded())
                        let pct = Int((val * 100).rounded())
                        store.hudValueLabel = "\(L10n.t("大小", "Size", isZH: isZH)): \(pct)% (\(px) px)"
                    }
                ),
                pinnedMarks: store.preferences.pinnedBrushSizes,
                onEnded: {
                    store.isAdjustingBrushSize = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        if !store.isAdjustingBrushSize && !store.isAdjustingBrushOpacity {
                            store.hudValueLabel = nil
                        }
                    }
                },
                tint: StudioTheme.accent
            )
            .frame(width: 28, height: 128)

            // Eyedropper / Modify square button
            Button {
                Haptics.selection(store.preferences.hapticsEnabled)
                store.activeTool = store.activeTool == .eyedropper ? .paint : .eyedropper
                store.showToast(
                    isZH: store.activeTool == .eyedropper ? "点击画布取色" : "返回画笔",
                    en: store.activeTool == .eyedropper ? "Tap canvas to sample color" : "Back to Brush"
                )
            } label: {
                Image(systemName: "eyedropper")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.activeTool == .eyedropper ? StudioTheme.accent : StudioTheme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(store.activeTool == .eyedropper ? StudioTheme.accent.opacity(0.25) : StudioTheme.elevatedSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VerticalStudioSlider(
                value: Binding(
                    get: { store.activeBrushOpacity },
                    set: { val in
                        store.activeBrushOpacity = val
                        store.isAdjustingBrushOpacity = true
                        store.isAdjustingBrushSize = false
                        let pct = Int((val * 100).rounded())
                        store.hudValueLabel = "\(L10n.t("不透明度", "Opacity", isZH: isZH)): \(pct)%"
                    }
                ),
                pinnedMarks: store.preferences.pinnedBrushOpacities,
                onEnded: {
                    store.isAdjustingBrushOpacity = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        if !store.isAdjustingBrushSize && !store.isAdjustingBrushOpacity {
                            store.hudValueLabel = nil
                        }
                    }
                },
                tint: StudioTheme.textPrimary
            )
            .frame(width: 28, height: 128)

            VStack(spacing: 4) {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        store.activePopover = (store.activePopover == .quickMenu) ? .none : .quickMenu
                    }
                    Haptics.light(store.preferences.hapticsEnabled)
                } label: {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(store.activePopover == .quickMenu ? StudioTheme.accent : StudioTheme.textPrimary.opacity(0.88))
                        .frame(width: 30, height: 30)
                }

                Button { store.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(store.canUndo ? StudioTheme.textPrimary : StudioTheme.textSecondary.opacity(0.4))
                        .frame(width: 30, height: 30)
                }
                .disabled(!store.canUndo)

                Button { store.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(store.canRedo ? StudioTheme.textPrimary : StudioTheme.textSecondary.opacity(0.4))
                        .frame(width: 30, height: 30)
                }
                .disabled(!store.canRedo)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .studioGlassCapsule()
    }

    // MARK: - Popovers

    @ViewBuilder
    private func popoverLayer(geo: GeometryProxy) -> some View {
        let maxW = min(380, geo.size.width - 28)
        let maxH = min(560, geo.size.height - 110)

        switch store.activePopover {
        case .brushes:
            VStack {
                HStack {
                    Spacer()
                    BrushLibraryView()
                        .frame(width: maxW, height: maxH)
                        .studioGlassRoundedRect(cornerRadius: 20)
                        .padding(.trailing, 12)
                        .padding(.top, 56)
                }
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))

        case .color:
            VStack {
                HStack {
                    Spacer()
                    ColorPickerView()
                        .frame(width: min(350, geo.size.width - 28), height: min(520, geo.size.height - 110))
                        .studioGlassRoundedRect(cornerRadius: 20)
                        .padding(.trailing, 12)
                        .padding(.top, 56)
                }
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))

        case .layers:
            VStack {
                HStack {
                    Spacer()
                    LayersPopoverView()
                        .frame(width: min(340, geo.size.width - 28), height: min(520, geo.size.height - 110))
                        .studioGlassRoundedRect(cornerRadius: 20)
                        .padding(.trailing, 12)
                        .padding(.top, 56)
                }
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))

        case .actions:
            VStack {
                HStack {
                    ActionsPopoverView(
                        onInsertPhoto: {
                            store.activePopover = .none
                            showPhotoPicker = true
                        },
                        onShareItems: { items in
                            exportItems = items
                            showShareSheet = true
                        },
                        onFitCanvas: {
                            store.resetViewportToFit(viewSize: geo.size)
                            store.activePopover = .none
                        }
                    )
                    .frame(width: min(340, geo.size.width - 28), height: min(500, geo.size.height - 110))
                    .studioGlassRoundedRect(cornerRadius: 20)
                    .padding(.leading, 12)
                    .padding(.top, 56)
                    Spacer()
                }
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))

        case .adjustmentsMenu:
            VStack {
                HStack {
                    AdjustmentsMenuPopover()
                        .frame(width: min(300, geo.size.width - 28), height: min(460, geo.size.height - 110))
                        .studioGlassRoundedRect(cornerRadius: 20)
                        .padding(.leading, 56)
                        .padding(.top, 56)
                    Spacer()
                }
                Spacer()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))

        case .textTool:
            TextToolOverlay(viewSize: geo.size)

        case .quickMenu:
            QuickMenuView()

        case .drawingGuideEditor:
            DrawingGuideEditorBar(isZH: isZH)
                .frame(maxWidth: min(440, geo.size.width - 24))
                .studioGlassRoundedRect(cornerRadius: 20)
                .padding(.horizontal, 12)

        case .quickCopyPaste:
            quickCopyPasteMenu
                .studioGlassRoundedRect(cornerRadius: 20)

        default:
            EmptyView()
        }
    }

    // MARK: - Contextual Bottom Bars

    private var colorDropThresholdBar: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L10n.t("色彩填充阈值", "ColorDrop Threshold", isZH: isZH))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Text("\(Int((store.colorDropThreshold * 100).rounded()))%")
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(StudioTheme.accent)
            }
            Slider(
                value: Binding(
                    get: { Double(store.colorDropThreshold) },
                    set: { store.updateColorDropThreshold(Float($0)) }
                ),
                in: 0.01...0.92
            )
            .tint(StudioTheme.accent)

            HStack(spacing: 16) {
                Button(L10n.t("取消", "Cancel", isZH: isZH)) {
                    store.cancelColorDrop()
                }
                .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Button(L10n.t("应用", "Apply", isZH: isZH)) {
                    store.commitColorDrop()
                }
                .fontWeight(.semibold)
                .foregroundColor(StudioTheme.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: 360)
        .studioGlassRoundedRect(cornerRadius: 20)
        .padding(.horizontal, 16)
    }

    private var adjustmentsBar: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L10n.t("色彩调整", "Adjustments", isZH: isZH))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Button {
                    var p = store.adjustmentParams
                    p.invert.toggle()
                    store.updateAdjustments(p)
                } label: {
                    Text(L10n.t("反相", "Invert", isZH: isZH))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(store.adjustmentParams.invert ? StudioTheme.accent : StudioTheme.elevatedSurface)
                        .foregroundColor(store.adjustmentParams.invert ? .white : StudioTheme.textPrimary)
                        .clipShape(Capsule())
                }
                Button(L10n.t("取消", "Cancel", isZH: isZH)) { store.cancelAdjustments() }
                    .font(.subheadline)
                    .foregroundColor(StudioTheme.textSecondary)
                Button(L10n.t("应用", "Apply", isZH: isZH)) { store.commitAdjustments() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.accent)
            }

            labeledSlider(L10n.t("色相", "Hue", isZH: isZH), value: Binding(
                get: { Double(store.adjustmentParams.hueShift) },
                set: { var p = store.adjustmentParams; p.hueShift = Float($0); store.updateAdjustments(p) }
            ), range: -0.5...0.5)

            labeledSlider(L10n.t("饱和度", "Sat", isZH: isZH), value: Binding(
                get: { Double(store.adjustmentParams.saturation) },
                set: { var p = store.adjustmentParams; p.saturation = Float($0); store.updateAdjustments(p) }
            ), range: 0...2.0)

            labeledSlider(L10n.t("亮度", "Bright", isZH: isZH), value: Binding(
                get: { Double(store.adjustmentParams.brightness) },
                set: { var p = store.adjustmentParams; p.brightness = Float($0); store.updateAdjustments(p) }
            ), range: -0.6...0.6)

            labeledSlider(L10n.t("高斯模糊", "Blur", isZH: isZH), value: Binding(
                get: { Double(store.adjustmentParams.blurRadius) },
                set: { var p = store.adjustmentParams; p.blurRadius = Float($0); store.updateAdjustments(p) }
            ), range: 0...36)
        }
        .padding(14)
        .frame(maxWidth: 420)
        .studioGlassRoundedRect(cornerRadius: 20)
        .padding(.horizontal, 14)
    }

    private var selectionBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(SelectionMode.allCases, id: \.self) { mode in
                    Button {
                        store.selectionMode = mode
                    } label: {
                        Text(isZH ? mode.titleZH : mode.titleEN)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(store.selectionMode == mode ? StudioTheme.accent : Color.clear)
                            .foregroundColor(store.selectionMode == mode ? .white : StudioTheme.textPrimary)
                            .clipShape(Capsule())
                    }
                }
                Divider().frame(height: 16)
                ForEach(SelectionCombineMode.allCases, id: \.self) { cm in
                    Button {
                        store.selectionCombineMode = cm
                    } label: {
                        Text(cm == .replace ? "=" : (cm == .add ? "+" : "−"))
                            .font(.caption.bold())
                            .frame(width: 24, height: 24)
                            .background(store.selectionCombineMode == cm ? StudioTheme.accent : StudioTheme.elevatedSurface)
                            .foregroundColor(store.selectionCombineMode == cm ? .white : StudioTheme.textPrimary)
                            .clipShape(Circle())
                    }
                }
            }

            if store.selectionMode == .automatic {
                HStack(spacing: 8) {
                    Text(L10n.t("容差", "Tolerance", isZH: isZH))
                        .font(.caption2).foregroundColor(StudioTheme.textSecondary)
                    Slider(value: Binding(get: { Double(store.magicWandTolerance) },
                                          set: { store.magicWandTolerance = Float($0) }), in: 0.02...0.85)
                        .tint(StudioTheme.accent)
                    Text("\(Int(store.magicWandTolerance * 100))%")
                        .font(.caption2.monospacedDigit()).foregroundColor(StudioTheme.textPrimary).frame(width: 34)
                }
            }

            HStack(spacing: 12) {
                Button(L10n.t("反选", "Invert", isZH: isZH)) { store.invertSelection() }
                Button(L10n.t("羽化", "Feather", isZH: isZH)) { store.applySelectionFeather(6); store.showToast(isZH: "已羽化边缘", en: "Feathered") }
                Button(L10n.t("拷贝层", "Copy Layer", isZH: isZH)) { store.copySelectionToNewLayer() }
                Button(L10n.t("填充", "Fill", isZH: isZH)) { store.fillSelection() }
                    .foregroundColor(StudioTheme.accent)
                Button(L10n.t("抠除", "Cut", isZH: isZH)) { store.clearSelectedPixels() }
                    .foregroundColor(.orange)
                Button(L10n.t("清除", "Clear", isZH: isZH)) { store.clearSelection() }
                    .foregroundColor(.red.opacity(0.9))
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(StudioTheme.textPrimary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 460)
        .studioGlassRoundedRect(cornerRadius: 18)
        .padding(.horizontal, 12)
    }

    private var transformBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text(L10n.t("拖拽移动图层", "Drag canvas to move layer", isZH: isZH))
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Button {
                    var tf = store.transformState
                    tf.flipHorizontal.toggle()
                    store.updateTransform(tf)
                } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                        .foregroundColor(StudioTheme.textPrimary)
                }
                Button {
                    var tf = store.transformState
                    tf.flipVertical.toggle()
                    store.updateTransform(tf)
                } label: {
                    Image(systemName: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                        .foregroundColor(StudioTheme.textPrimary)
                }
                Button(L10n.t("重置", "Reset", isZH: isZH)) {
                    store.updateTransform(.identity)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(StudioTheme.textSecondary)
                Button(L10n.t("取消", "Cancel", isZH: isZH)) { store.cancelTransform() }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red.opacity(0.9))
                Button(L10n.t("完成", "Done", isZH: isZH)) { store.commitTransform() }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(StudioTheme.accent)
            }
            labeledSlider(L10n.t("缩放", "Scale", isZH: isZH), value: Binding(
                get: { Double(store.transformState.scaleX) },
                set: {
                    var tf = store.transformState
                    tf.scaleX = Float($0)
                    tf.scaleY = Float($0)
                    store.updateTransform(tf)
                }
            ), range: 0.2...3.0)
            labeledSlider(L10n.t("旋转", "Rotate", isZH: isZH), value: Binding(
                get: { Double(store.transformState.rotationRad) },
                set: {
                    var tf = store.transformState
                    tf.rotationRad = Float($0)
                    store.updateTransform(tf)
                }
            ), range: -Double.pi...Double.pi)
        }
        .padding(14)
        .frame(maxWidth: 420)
        .studioGlassRoundedRect(cornerRadius: 20)
        .padding(.horizontal, 14)
    }

    private var quickCopyPasteMenu: some View {
        VStack(spacing: 12) {
            Text(L10n.t("拷贝与粘贴", "Copy & Paste", isZH: isZH))
                .font(.headline)
                .foregroundColor(StudioTheme.textPrimary)
            HStack(spacing: 16) {
                quickMenuButton("doc.on.doc", L10n.t("拷贝图层", "Copy Layer", isZH: isZH)) {
                    store.copyActiveLayer()
                    store.activePopover = .none
                }
                quickMenuButton("rectangle.on.rectangle", L10n.t("拷贝全部", "Copy All", isZH: isZH)) {
                    store.copyCanvas()
                    store.activePopover = .none
                }
                quickMenuButton("doc.on.clipboard", L10n.t("粘贴", "Paste", isZH: isZH)) {
                    store.pasteImage()
                    store.activePopover = .none
                }
                quickMenuButton("trash", L10n.t("清空", "Clear", isZH: isZH)) {
                    store.clearActiveLayer()
                    store.activePopover = .none
                }
            }
        }
        .padding(20)
    }

    private func quickMenuButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(StudioTheme.textPrimary)
                    .frame(width: 48, height: 48)
                    .background(StudioTheme.elevatedSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(label)
                    .font(.caption2)
                    .foregroundColor(StudioTheme.textPrimary.opacity(0.9))
            }
        }
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundColor(StudioTheme.textSecondary)
                .frame(width: 58, alignment: .leading)
            Slider(value: value, in: range)
                .tint(StudioTheme.accent)
        }
    }

    private func togglePopover(_ target: StudioPopover) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            store.activePopover = (store.activePopover == target) ? .none : target
        }
    }
}

private struct VerticalStudioSlider: View {
    @Binding var value: Float
    var pinnedMarks: [Float] = []
    let onEnded: () -> Void
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let fillH = CGFloat(max(0.05, min(1.0, value))) * h

            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(StudioTheme.subtleBorder.opacity(0.9))
                    .frame(width: 10)
                    .frame(maxWidth: .infinity)

                Capsule()
                    .fill(tint.opacity(0.85))
                    .frame(width: 10, height: fillH)
                    .frame(maxWidth: .infinity)

                // Pinned memory notches along track
                ForEach(Array(pinnedMarks.enumerated()), id: \.offset) { _, mark in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.orange)
                        .frame(width: 16, height: 2.5)
                        .offset(y: -CGFloat(max(0.02, min(0.98, mark))) * h + 1.25)
                }

                Circle()
                    .fill(.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.45), radius: 4)
                    .offset(y: -max(10, min(h - 10, fillH)) + 10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let frac = 1.0 - Float(gesture.location.y / max(1, h))
                        value = max(0.01, min(1.0, frac))
                    }
                    .onEnded { _ in onEnded() }
            )
        }
    }
}

private struct EyedropperLoupeView: View {
    let sampled: RGBAColor
    let previous: RGBAColor

    var body: some View {
        ZStack {
            Circle()
                .fill(previous.swiftUIColor)
            sampled.swiftUIColor
                .clipShape(HalfCircleTop())
            Circle()
                .stroke(.white, lineWidth: 3)
            Circle()
                .stroke(.black.opacity(0.5), lineWidth: 1)
                .padding(3)
        }
        .frame(width: 78, height: 78)
        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
    }
}

private struct HalfCircleTop: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.5))
    }
}
#endif

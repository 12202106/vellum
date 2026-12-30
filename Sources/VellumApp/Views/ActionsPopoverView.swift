#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI
import UIKit

struct ActionsPopoverView: View {
    @EnvironmentObject private var store: StudioStore
    let onInsertPhoto: () -> Void
    let onShareItems: ([Any]) -> Void
    let onFitCanvas: () -> Void
    @State private var showResizeSheet = false

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("操作", "Actions", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            // Icon Tab Strip
            HStack(spacing: 2) {
                tabButton(.add, "plus.circle", L10n.t("添加", "Add", isZH: isZH))
                tabButton(.canvas, "wrench", L10n.t("画布", "Canvas", isZH: isZH))
                tabButton(.share, "square.and.arrow.up", L10n.t("分享", "Share", isZH: isZH))
                tabButton(.video, "play.rectangle", L10n.t("视频", "Video", isZH: isZH))
                tabButton(.prefs, "gearshape", L10n.t("偏好", "Prefs", isZH: isZH))
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)

            Divider().background(StudioTheme.subtleBorder)

            ScrollView {
                VStack(spacing: 8) {
                    switch store.actionsTab {
                    case .add:
                        addSection
                    case .canvas:
                        canvasSection
                    case .share:
                        shareSection
                    case .video:
                        videoSection
                    case .prefs:
                        prefsSection
                    }
                }
                .padding(12)
            }
        }
        .sheet(isPresented: $showResizeSheet) {
            CropResizeSheet(isZH: isZH)
                .environmentObject(store)
        }
    }

    private func tabButton(_ tab: ActionsTab, _ icon: String, _ label: String) -> some View {
        let active = store.actionsTab == tab
        return Button {
            store.actionsTab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(active ? StudioTheme.accent : StudioTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(active ? StudioTheme.accent.opacity(0.16) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var addSection: some View {
        Group {
            actionRow("photo.on.rectangle.angled", L10n.t("插入照片", "Insert a Photo", isZH: isZH), action: onInsertPhoto)
            actionRow("textformat", L10n.t("添加文字", "Add Text", isZH: isZH)) {
                store.openTextTool()
            }
            actionRow("doc.on.doc", L10n.t("拷贝画布", "Copy Canvas", isZH: isZH)) {
                store.copyCanvas()
                store.activePopover = .none
            }
            actionRow("doc.on.clipboard", L10n.t("粘贴", "Paste", isZH: isZH)) {
                store.pasteImage()
                store.activePopover = .none
            }
        }
    }

    private var canvasSection: some View {
        Group {
            HStack {
                Image(systemName: "grid")
                    .foregroundColor(StudioTheme.accent)
                    .frame(width: 24)
                Text(L10n.t("绘图指引", "Drawing Guide", isZH: isZH))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.guide.isEnabled },
                    set: { val in
                        var g = store.guide
                        g.isEnabled = val
                        if val && g.type == .none { g.type = .grid2D }
                        store.updateGuide(g)
                    }
                ))
                .labelsHidden()
                .tint(StudioTheme.accent)
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            actionRow("slider.horizontal.3", L10n.t("编辑绘图指引 / 透视对称", "Edit Drawing Guide / Perspective", isZH: isZH)) {
                store.activePopover = .drawingGuideEditor
            }
            actionRow("crop", L10n.t("裁剪并调整画布大小", "Crop & Resize Canvas", isZH: isZH)) {
                showResizeSheet = true
            }
            HStack {
                Image(systemName: "pip")
                    .foregroundColor(StudioTheme.accent)
                    .frame(width: 24)
                Text(L10n.t("参考浮窗", "Reference Window", isZH: isZH))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Toggle("", isOn: $store.isShowingReferenceWindow)
                    .labelsHidden()
                    .tint(StudioTheme.accent)
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            actionRow("arrow.left.and.right.righttriangle.left.righttriangle.right", L10n.t("水平翻转画布", "Flip Canvas Horizontally", isZH: isZH)) {
                store.flipCanvas(horizontal: true, vertical: false)
                store.activePopover = .none
            }
            actionRow("arrow.up.and.down.righttriangle.up.righttriangle.down", L10n.t("垂直翻转画布", "Flip Canvas Vertically", isZH: isZH)) {
                store.flipCanvas(horizontal: false, vertical: true)
                store.activePopover = .none
            }
            actionRow("arrow.up.left.and.down.right.magnifyingglass", L10n.t("适配屏幕视图", "Fit Canvas to Screen", isZH: isZH), action: onFitCanvas)

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("画布信息", "Canvas Information", isZH: isZH))
                    .font(.caption.bold())
                    .foregroundColor(StudioTheme.textSecondary)
                Text("\(store.spec.width) × \(store.spec.height) px · \(store.spec.dpi) DPI")
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(StudioTheme.textPrimary)
                Text("\(L10n.t("图层", "Layers", isZH: isZH)): \(store.layers.count) / \(store.spec.maxRecommendedLayers)")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private var shareSection: some View {
        Group {
            actionRow("photo", L10n.t("导出 PNG", "Export PNG", isZH: isZH)) {
                if let img = store.engine.exportFlattenedImage(includeBackground: true),
                   let data = img.pngData(),
                   let url = ExportHelper.writeTempFile(data: data, filename: "\(safeFileName()).png") {
                    store.activePopover = .none
                    onShareItems([url])
                }
            }
            actionRow("checkerboard.rectangle", L10n.t("导出透明 PNG", "Export Transparent PNG", isZH: isZH)) {
                if let img = store.engine.exportFlattenedImage(includeBackground: false),
                   let data = img.pngData(),
                   let url = ExportHelper.writeTempFile(data: data, filename: "\(safeFileName())_transparent.png") {
                    store.activePopover = .none
                    onShareItems([url])
                }
            }
            actionRow("doc.richtext", L10n.t("导出 JPEG", "Export JPEG", isZH: isZH)) {
                if let img = store.engine.exportFlattenedImage(includeBackground: true),
                   let data = img.jpegData(compressionQuality: 0.92),
                   let url = ExportHelper.writeTempFile(data: data, filename: "\(safeFileName()).jpg") {
                    store.activePopover = .none
                    onShareItems([url])
                }
            }
            actionRow("square.and.arrow.down", L10n.t("保存到相册", "Save to Photos", isZH: isZH)) {
                if let img = store.engine.exportFlattenedImage(includeBackground: true) {
                    ExportHelper.saveImageToPhotos(img) { ok in
                        store.showToast(
                            isZH: ok ? "已保存到相册" : "无相册写入权限",
                            en: ok ? "Saved to Photos" : "Photo Permission Denied"
                        )
                    }
                    store.activePopover = .none
                }
            }
        }
    }

    private var videoSection: some View {
        Group {
            HStack {
                Image(systemName: "record.circle")
                    .foregroundColor(.red)
                    .frame(width: 24)
                Text(L10n.t("缩时回放录制", "Time-Lapse Recording", isZH: isZH))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.preferences.recordTimelapse },
                    set: { store.preferences.recordTimelapse = $0; store.savePreferences() }
                ))
                .labelsHidden()
                .tint(StudioTheme.accent)
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            actionRow("play.fill", L10n.t("缩时回放", "Time-Lapse Replay", isZH: isZH)) {
                store.activePopover = .timelapse
            }
        }
    }

    private var prefsSection: some View {
        Group {
            prefToggle("pencil.tip", L10n.t("仅限 Apple Pencil 绘画", "Apple Pencil Only", isZH: isZH),
                       Binding(get: { store.preferences.applePencilOnly },
                               set: { store.preferences.applePencilOnly = $0; store.savePreferences() }))
            prefToggle("wand.and.rays", L10n.t("停顿自动规整形状 (QuickShape)", "QuickShape Hold-to-Snap", isZH: isZH),
                       Binding(get: { store.preferences.quickShapeEnabled },
                               set: { store.preferences.quickShapeEnabled = $0; store.savePreferences() }))
            prefToggle("hand.draw", L10n.t("惯用左手界面", "Right-hand Interface", isZH: isZH),
                       Binding(get: { store.preferences.leftHandedUI },
                               set: { store.preferences.leftHandedUI = $0; store.savePreferences() }))
            prefToggle("iphone.radiowaves.left.and.right", L10n.t("触感反馈", "Haptics", isZH: isZH),
                       Binding(get: { store.preferences.hapticsEnabled },
                               set: { store.preferences.hapticsEnabled = $0; store.savePreferences() }))

            // Interface Appearance (Light / Dark / System — Procreate Light Interface!)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.lefthalf.filled")
                        .foregroundColor(StudioTheme.accent)
                        .frame(width: 24)
                    Text(L10n.t("界面外观", "Appearance", isZH: isZH))
                        .font(.subheadline)
                        .foregroundColor(StudioTheme.textPrimary)
                }
                HStack(spacing: 6) {
                    ForEach(InterfaceAppearance.allCases, id: \.self) { app in
                        let sel = store.preferences.appearance == app
                        Button {
                            store.setAppearance(app)
                        } label: {
                            Text(app.title(isZH: isZH))
                                .font(.caption.weight(.semibold))
                                .foregroundColor(sel ? .white : StudioTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(sel ? StudioTheme.accent : StudioTheme.elevatedSurface)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack {
                Text(L10n.t("语言", "Language", isZH: isZH))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Picker("", selection: Binding(
                    get: { store.preferences.language },
                    set: { store.preferences.language = $0; store.savePreferences() }
                )) {
                    Text(L10n.t("跟随系统", "System", isZH: isZH)).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.zhHans)
                    Text("English").tag(AppLanguage.en)
                }
                .tint(StudioTheme.accent)
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func prefToggle(_ icon: String, _ title: String, _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(StudioTheme.accent)
                .frame(width: 24)
            Text(title)
                .font(.subheadline)
                .foregroundColor(StudioTheme.textPrimary)
            Spacer()
            Toggle("", isOn: binding)
                .labelsHidden()
                .tint(StudioTheme.accent)
        }
        .padding(12)
        .background(StudioTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func actionRow(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundColor(StudioTheme.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
            }
            .padding(12)
            .background(StudioTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func safeFileName() -> String {
        let base = store.manifest?.title ?? "Vellum"
        let cleaned = base.replacingOccurrences(of: " ", with: "_")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).inverted)
            .joined()
        return cleaned.isEmpty ? "Vellum" : cleaned
    }
}

struct DrawingGuideEditorBar: View {
    @EnvironmentObject private var store: StudioStore
    let isZH: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(L10n.t("绘图指引与对称", "Drawing Guide & Symmetry", isZH: isZH))
                    .font(.headline)
                    .foregroundColor(StudioTheme.textPrimary)
                Spacer()
                Button(L10n.t("完成", "Done", isZH: isZH)) {
                    store.activePopover = .none
                }
                .fontWeight(.semibold)
                .foregroundColor(StudioTheme.accent)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DrawingGuideType.allCases, id: \.self) { t in
                        let selected = store.guide.type == t
                        Button {
                            var g = store.guide
                            g.type = t
                            g.isEnabled = (t != .none)
                            store.updateGuide(g)
                        } label: {
                            Text(isZH ? t.titleZH : t.titleEN)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(selected ? .white : StudioTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selected ? StudioTheme.accent : StudioTheme.cardSurface)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            if store.guide.type == .grid2D || store.guide.type == .isometric {
                Toggle(L10n.t("辅助绘图（自动吸附轴向）", "Assisted Drawing (Axis Snap)", isZH: isZH), isOn: Binding(
                    get: { store.guide.assistedDrawing },
                    set: { var g = store.guide; g.assistedDrawing = $0; store.updateGuide(g) }
                ))
                .font(.caption)
                .foregroundColor(StudioTheme.textPrimary)
                .tint(StudioTheme.accent)

                HStack {
                    Text(L10n.t("网格尺寸", "Grid Size", isZH: isZH))
                        .font(.caption)
                        .foregroundColor(StudioTheme.textSecondary)
                    Slider(value: Binding(
                        get: { Double(store.guide.gridSize) },
                        set: { var g = store.guide; g.gridSize = Float($0); store.updateGuide(g) }
                    ), in: 24...280)
                    .tint(StudioTheme.accent)
                    Text("\(Int(store.guide.gridSize)) px")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(StudioTheme.textPrimary)
                        .frame(width: 48)
                }
            } else if store.guide.type == .radialSymmetry {
                Stepper(
                    "\(L10n.t("径向分片", "Radial Segments", isZH: isZH)): \(store.guide.radialSegments)",
                    value: Binding(
                        get: { store.guide.radialSegments },
                        set: { var g = store.guide; g.radialSegments = $0; store.updateGuide(g) }
                    ),
                    in: 3...16
                )
                .font(.caption)
                .foregroundColor(StudioTheme.textPrimary)
            } else if store.guide.type == .perspective1Pt || store.guide.type == .perspective2Pt {
                Toggle(L10n.t("辅助绘图（吸附透视线）", "Assisted Drawing (Perspective Snap)", isZH: isZH), isOn: Binding(
                    get: { store.guide.assistedDrawing },
                    set: { var g = store.guide; g.assistedDrawing = $0; store.updateGuide(g) }
                ))
                .font(.caption)
                .foregroundColor(StudioTheme.textPrimary)
                .tint(StudioTheme.accent)

                HStack {
                    Text(L10n.t("灭点 1", "VP 1", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 44)
                    Slider(value: Binding(get: { Double(store.guide.vanishingPoint1X) },
                                          set: { var g = store.guide; g.vanishingPoint1X = Float($0); store.updateGuide(g) }), in: 0.05...0.95)
                        .tint(StudioTheme.accent)
                }
                HStack {
                    Text(L10n.t("视平线", "Horizon", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 44)
                    Slider(value: Binding(get: { Double(store.guide.vanishingPoint1Y) },
                                          set: { var g = store.guide; g.vanishingPoint1Y = Float($0); g.vanishingPoint2Y = Float($0); store.updateGuide(g) }), in: 0.1...0.9)
                        .tint(StudioTheme.accent)
                }
                if store.guide.type == .perspective2Pt {
                    HStack {
                        Text(L10n.t("灭点 2", "VP 2", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 44)
                        Slider(value: Binding(get: { Double(store.guide.vanishingPoint2X) },
                                              set: { var g = store.guide; g.vanishingPoint2X = Float($0); store.updateGuide(g) }), in: 0.05...0.95)
                            .tint(StudioTheme.accent)
                    }
                }
            }

            HStack {
                Text(L10n.t("线宽", "Thickness", isZH: isZH))
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Slider(value: Binding(
                    get: { Double(store.guide.lineThickness) },
                    set: { var g = store.guide; g.lineThickness = Float($0); store.updateGuide(g) }
                ), in: 0.5...3.5)
                .tint(StudioTheme.accent)
            }

            HStack(spacing: 10) {
                Text(L10n.t("颜色", "Color", isZH: isZH)).font(.caption).foregroundColor(StudioTheme.textSecondary)
                ForEach(["#0A84FF", "#FF375F", "#30D158", "#FFD60A", "#FFFFFF", "#000000"], id: \.self) { hex in
                    Circle()
                        .fill(RGBAColor(hex: hex).swiftUIColor)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(store.guide.color.hexString == hex ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: store.guide.color.hexString == hex ? 2.5 : 1))
                        .onTapGesture {
                            var g = store.guide
                            g.color = RGBAColor(hex: hex)
                            store.updateGuide(g)
                        }
                }
                Spacer()
            }

            HStack {
                Text(L10n.t("指引不透明度", "Opacity", isZH: isZH))
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Slider(value: Binding(
                    get: { Double(store.guide.opacity) },
                    set: { var g = store.guide; g.opacity = Float($0); store.updateGuide(g) }
                ), in: 0.1...1.0)
                .tint(StudioTheme.accent)
            }
        }
        .padding(16)
    }
}

private struct CropResizeSheet: View {
    @EnvironmentObject private var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    let isZH: Bool

    @State private var widthText = ""
    @State private var heightText = ""
    @State private var anchorX: Float = 0.5
    @State private var anchorY: Float = 0.5

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("当前尺寸", "Current Size", isZH: isZH)) {
                    Text("\(store.spec.width) × \(store.spec.height) px")
                        .foregroundColor(StudioTheme.textPrimary)
                }
                Section(L10n.t("新尺寸 (64 - 4096)", "New Size (64 - 4096)", isZH: isZH)) {
                    HStack {
                        Text(L10n.t("宽度 (px)", "Width (px)", isZH: isZH))
                        Spacer()
                        TextField("\(store.spec.width)", text: $widthText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }
                    HStack {
                        Text(L10n.t("高度 (px)", "Height (px)", isZH: isZH))
                        Spacer()
                        TextField("\(store.spec.height)", text: $heightText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }
                    HStack(spacing: 8) {
                        Button("1024²") { widthText = "1024"; heightText = "1024" }
                        Button("2048²") { widthText = "2048"; heightText = "2048" }
                        Button("16:9") { widthText = "2560"; heightText = "1440" }
                        Button("4:3") { widthText = "2048"; heightText = "1536" }
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
                Section(L10n.t("对齐锚点", "Anchor", isZH: isZH)) {
                    Picker("", selection: $anchorX) {
                        Text(L10n.t("左", "Left", isZH: isZH)).tag(Float(0.0))
                        Text(L10n.t("中", "Center", isZH: isZH)).tag(Float(0.5))
                        Text(L10n.t("右", "Right", isZH: isZH)).tag(Float(1.0))
                    }
                    .pickerStyle(.segmented)
                    Picker("", selection: $anchorY) {
                        Text(L10n.t("上", "Top", isZH: isZH)).tag(Float(0.0))
                        Text(L10n.t("中", "Center", isZH: isZH)).tag(Float(0.5))
                        Text(L10n.t("下", "Bottom", isZH: isZH)).tag(Float(1.0))
                    }
                    .pickerStyle(.segmented)
                }
            }
            .scrollContentBackground(.hidden)
            .background(StudioTheme.panelSurface)
            .navigationTitle(L10n.t("裁剪与调整尺寸", "Crop & Resize", isZH: isZH))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel", isZH: isZH)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("应用", "Apply", isZH: isZH)) {
                        let w = Int(widthText) ?? store.spec.width
                        let h = Int(heightText) ?? store.spec.height
                        store.resizeCanvas(to: CanvasSpec(width: w, height: h, dpi: store.spec.dpi), anchorX: anchorX, anchorY: anchorY)
                        store.activePopover = .none
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                widthText = "\(store.spec.width)"
                heightText = "\(store.spec.height)"
            }
        }
        .presentationDetents([.medium])
    }
}
#endif

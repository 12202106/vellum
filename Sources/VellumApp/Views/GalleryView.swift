#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI
import UIKit

struct GalleryView: View {
    @EnvironmentObject private var galleryStore: GalleryStore
    @EnvironmentObject private var studioStore: StudioStore

    @State private var showNewCanvasSheet = false
    @State private var showPhotoPicker = false
    @State private var renameTarget: ArtworkDocument?
    @State private var renameText = ""
    @State private var exportItems: [Any]?
    @State private var showShareSheet = false
    @State private var searchText = ""
    @State private var sortOrder: GallerySortOrder = .dateDescending

    private var isZH: Bool { studioStore.isZH }

    private var filteredArtworks: [ArtworkDocument] {
        let base = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? galleryStore.artworks
            : galleryStore.artworks.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        switch sortOrder {
        case .dateDescending:
            return base.sorted { $0.modifiedAt > $1.modifiedAt }
        case .nameAscending:
            return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .sizeDescending:
            return base.sorted { $0.spec.pixelCount > $1.spec.pixelCount }
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 158, maximum: 240), spacing: 20)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                StudioTheme.galleryBackground.ignoresSafeArea()

                if filteredArtworks.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(filteredArtworks) { doc in
                                ArtworkCard(
                                    doc: doc,
                                    isSelected: galleryStore.selectedIds.contains(doc.id),
                                    isSelectionMode: galleryStore.isSelectionMode,
                                    isZH: isZH
                                )
                                .onTapGesture {
                                    if galleryStore.isSelectionMode {
                                        toggleSelection(doc.id)
                                    } else {
                                        withAnimation(.easeInOut(duration: 0.22)) {
                                            galleryStore.openArtwork(doc)
                                        }
                                    }
                                }
                                .contextMenu {
                                    Button {
                                        galleryStore.openArtwork(doc)
                                    } label: {
                                        Label(L10n.t("打开", "Open", isZH: isZH), systemImage: "paintbrush.pointed")
                                    }
                                    Button {
                                        renameTarget = doc
                                        renameText = doc.title
                                    } label: {
                                        Label(L10n.t("重命名", "Rename", isZH: isZH), systemImage: "pencil")
                                    }
                                    Button {
                                        galleryStore.duplicateArtwork(doc)
                                    } label: {
                                        Label(L10n.t("复制", "Duplicate", isZH: isZH), systemImage: "plus.square.on.square")
                                    }
                                    Button {
                                        if let data = try? Data(contentsOf: doc.thumbnailURL),
                                           let img = UIImage(data: data) {
                                            exportItems = [img]
                                            showShareSheet = true
                                        }
                                    } label: {
                                        Label(L10n.t("分享预览图", "Share Preview", isZH: isZH), systemImage: "square.and.arrow.up")
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        galleryStore.deleteArtwork(doc)
                                    } label: {
                                        Label(L10n.t("删除", "Delete", isZH: isZH), systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 100)
                    }
                }
            }
            .navigationTitle("Vellum")
            .searchable(text: $searchText, prompt: L10n.t("搜索画作...", "Search artworks...", isZH: isZH))
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if galleryStore.isSelectionMode {
                        Button(L10n.t("复制", "Duplicate", isZH: isZH)) {
                            galleryStore.duplicateSelected()
                        }
                        .disabled(galleryStore.selectedIds.isEmpty)

                        Button(role: .destructive) {
                            galleryStore.deleteSelected()
                        } label: {
                            Text(L10n.t("删除", "Delete", isZH: isZH))
                                .foregroundColor(galleryStore.selectedIds.isEmpty ? .gray : .red)
                        }
                        .disabled(galleryStore.selectedIds.isEmpty)

                        Button(L10n.t("完成", "Done", isZH: isZH)) {
                            galleryStore.isSelectionMode = false
                            galleryStore.selectedIds.removeAll()
                        }
                    } else {
                        Button {
                            let next: InterfaceAppearance = (studioStore.preferences.appearance == .light) ? .dark : .light
                            studioStore.setAppearance(next)
                        } label: {
                            Image(systemName: studioStore.preferences.appearance == .light ? "moon.fill" : "sun.max.fill")
                        }
                        Menu {
                            ForEach(GallerySortOrder.allCases, id: \.self) { order in
                                Button {
                                    sortOrder = order
                                } label: {
                                    HStack {
                                        Text(order.title(isZH: isZH))
                                        if sortOrder == order {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        Button(L10n.t("选择", "Select", isZH: isZH)) {
                            galleryStore.isSelectionMode = true
                        }
                        Button {
                            showPhotoPicker = true
                        } label: {
                            Label(L10n.t("照片", "Photo", isZH: isZH), systemImage: "photo.on.rectangle.angled")
                        }
                        Button {
                            showNewCanvasSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.title3.weight(.semibold))
                        }
                    }
                }
            }
            .sheet(isPresented: $showNewCanvasSheet) {
                NewCanvasSheet(isZH: isZH) { title, spec, bg in
                    galleryStore.createArtwork(title: title, spec: spec, backgroundColor: bg)
                    showNewCanvasSheet = false
                }
            }
            .sheet(isPresented: $showPhotoPicker) {
                PhotoLibraryPicker { image in
                    galleryStore.createArtworkFromImage(image, title: L10n.t("导入照片", "Imported Photo", isZH: isZH))
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let items = exportItems {
                    ShareSheet(items: items)
                }
            }
            .alert(L10n.t("重命名画作", "Rename Artwork", isZH: isZH), isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField(L10n.t("画作名称", "Title", isZH: isZH), text: $renameText)
                Button(L10n.t("取消", "Cancel", isZH: isZH), role: .cancel) { renameTarget = nil }
                Button(L10n.t("保存", "Save", isZH: isZH)) {
                    if let doc = renameTarget {
                        galleryStore.renameArtwork(doc, to: renameText)
                    }
                    renameTarget = nil
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "paintbrush.pointed.fill")
                .font(.system(size: 56))
                .foregroundColor(StudioTheme.accent.opacity(0.85))
            Text(L10n.t("画廊为空", "Your Gallery is Empty", isZH: isZH))
                .font(.title2.bold())
                .foregroundColor(StudioTheme.textPrimary)
            Text(L10n.t("点击右上角 + 创建新画布，或导入一张照片开始创作。", "Tap + to create a new canvas or import a photo to start painting.", isZH: isZH))
                .font(.subheadline)
                .foregroundColor(StudioTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button {
                showNewCanvasSheet = true
            } label: {
                Text(L10n.t("新建画布", "New Canvas", isZH: isZH))
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(StudioTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .padding(.top, 6)
        }
    }

    private func toggleSelection(_ id: UUID) {
        if galleryStore.selectedIds.contains(id) {
            galleryStore.selectedIds.remove(id)
        } else {
            galleryStore.selectedIds.insert(id)
        }
    }
}

private struct ArtworkCard: View {
    let doc: ArtworkDocument
    let isSelected: Bool
    let isSelectionMode: Bool
    let isZH: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                if let data = try? Data(contentsOf: doc.thumbnailURL),
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(StudioTheme.cardSurface)
                        .frame(height: 160)
                        .overlay(
                            Image(systemName: "photo")
                                .font(.largeTitle)
                                .foregroundColor(StudioTheme.textSecondary.opacity(0.45))
                        )
                }

                if isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(isSelected ? StudioTheme.accent : .white.opacity(0.75))
                        .padding(8)
                        .background(Color.black.opacity(0.35).clipShape(Circle()))
                        .padding(6)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: isSelected ? 2.5 : 1)
            )

            VStack(spacing: 2) {
                Text(doc.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(StudioTheme.textPrimary)
                    .lineLimit(1)
                Text("\(doc.spec.width) × \(doc.spec.height) px · \(doc.layerCount) \(L10n.t("层", "L", isZH: isZH))")
                    .font(.caption2)
                    .foregroundColor(StudioTheme.textSecondary)
            }
        }
    }
}

private struct NewCanvasSheet: View {
    let isZH: Bool
    let onCreate: (String, CanvasSpec, RGBAColor) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var selectedPreset: CanvasPreset = CanvasPreset.defaults[0]
    @State private var customMode = false
    @State private var customWidth = "2048"
    @State private var customHeight = "2048"
    @State private var bgHex = "#FFFFFF"

    private let bgSwatches = ["#FFFFFF", "#F5F1EB", "#141622", "#000000", "#264653", "#FCE7D6"]

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("画布名称", "Title", isZH: isZH)) {
                    TextField(L10n.t("未命名画作", "Untitled Artwork", isZH: isZH), text: $title)
                }

                Section(L10n.t("预设尺寸", "Presets", isZH: isZH)) {
                    ForEach(CanvasPreset.defaults) { preset in
                        Button {
                            customMode = false
                            selectedPreset = preset
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isZH ? preset.nameZH : preset.nameEN)
                                        .foregroundColor(StudioTheme.textPrimary)
                                    Text("\(preset.spec.width) × \(preset.spec.height) px · \(preset.spec.dpi) DPI · \(L10n.t("最多", "Max", isZH: isZH)) \(preset.spec.maxRecommendedLayers) \(L10n.t("图层", "Layers", isZH: isZH))")
                                        .font(.caption)
                                        .foregroundColor(StudioTheme.textSecondary)
                                }
                                Spacer()
                                if !customMode && selectedPreset.id == preset.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(StudioTheme.accent)
                                }
                            }
                        }
                    }

                    Toggle(L10n.t("自定义尺寸", "Custom Size", isZH: isZH), isOn: $customMode)
                    if customMode {
                        HStack {
                            Text(L10n.t("宽 (px)", "Width (px)", isZH: isZH))
                            Spacer()
                            TextField("2048", text: $customWidth)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                        HStack {
                            Text(L10n.t("高 (px)", "Height (px)", isZH: isZH))
                            Spacer()
                            TextField("2048", text: $customHeight)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                    }
                }

                Section(L10n.t("背景色", "Background Color", isZH: isZH)) {
                    HStack(spacing: 14) {
                        ForEach(bgSwatches, id: \.self) { hex in
                            Circle()
                                .fill(RGBAColor(hex: hex).swiftUIColor)
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle().stroke(bgHex == hex ? StudioTheme.accent : StudioTheme.subtleBorder, lineWidth: bgHex == hex ? 3 : 1)
                                )
                                .onTapGesture { bgHex = hex }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollContentBackground(.hidden)
            .background(StudioTheme.panelSurface)
            .navigationTitle(L10n.t("新建画布", "New Canvas", isZH: isZH))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel", isZH: isZH)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("创建", "Create", isZH: isZH)) {
                        let spec: CanvasSpec
                        if customMode {
                            let w = Int(customWidth) ?? 2048
                            let h = Int(customHeight) ?? 2048
                            spec = CanvasSpec(width: w, height: h, dpi: 300)
                        } else {
                            spec = selectedPreset.spec
                        }
                        onCreate(title, spec, RGBAColor(hex: bgHex))
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
#endif

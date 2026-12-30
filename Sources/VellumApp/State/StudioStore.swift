#if canImport(SwiftUI) && canImport(UIKit)
import Foundation
import VellumCore
import SwiftUI
import UIKit

enum StudioPopover: Equatable {
    case none
    case actions
    case adjustmentsMenu
    case adjustments
    case brushes
    case layers
    case color
    case quickCopyPaste
    case quickMenu
    case textTool
    case timelapse
    case drawingGuideEditor
}

enum ActionsTab: String, CaseIterable {
    case add, canvas, share, video, prefs
}

@MainActor
final class StudioStore: ObservableObject {
    let engine = MetalCanvasEngine()
    let undoStack = UndoStack(maxSteps: 50, maxBytes: 128 * 1024 * 1024)

    // Active artwork
    @Published var manifest: CanvasManifest?
    @Published var spec: CanvasSpec = CanvasSpec(width: 2048, height: 2048)
    @Published var layers: [LayerMetadata] = []
    @Published var groups: [LayerGroup] = []
    @Published var activeLayerId: UUID?
    @Published var editingMaskLayerId: UUID?
    @Published var selectedLayerIds: Set<UUID> = []
    @Published var soloSavedVisibility: [UUID: Bool]?
    @Published var opacityScrubLayerId: UUID?
    @Published var layerThumbnails: [UUID: UIImage] = [:]
    @Published var maskThumbnails: [UUID: UIImage] = [:]
    @Published var backgroundColor: RGBAColor = .white
    @Published var backgroundVisible: Bool = true
    @Published var guide: DrawingGuideSettings = DrawingGuideSettings()
    @Published var isFloatingColorCompanion = false
    private var thumbnailRefreshTask: Task<Void, Never>?

    // Tools & independent per-tool brush presets (just like Procreate!)
    @Published var activeTool: ToolMode = .paint
    @Published var brushPresets: [BrushPreset] = BrushLibrary.builtInPresets
    @Published var paintBrushId: String = "ink.studio_pen"
    @Published var smudgeBrushId: String = "paint.round_brush"
    @Published var eraseBrushId: String = "air.hard_blend"
    @Published var paintSize: Float = 0.28
    @Published var paintOpacity: Float = 1.0
    @Published var smudgeSize: Float = 0.38
    @Published var smudgeOpacity: Float = 0.72
    @Published var eraseSize: Float = 0.34
    @Published var eraseOpacity: Float = 1.0

    // Colors & palettes
    @Published var currentColor: RGBAColor = RGBAColor(hex: "#0A84FF")
    @Published var previousColor: RGBAColor = RGBAColor(hex: "#000000")
    @Published var recentColors: [RGBAColor] = [
        RGBAColor(hex: "#0A84FF"), RGBAColor(hex: "#FF375F"),
        RGBAColor(hex: "#FFD60A"), RGBAColor(hex: "#30D158"),
        RGBAColor(hex: "#BF5AF2"), RGBAColor(hex: "#FFFFFF"),
        RGBAColor(hex: "#000000"),
    ]
    @Published var palettes: [ColorPalette] = ColorPalette.builtIn
    @Published var activePaletteId: UUID = ColorPalette.builtIn[0].id

    // Viewport & UI overlays
    @Published var viewportTransform = CanvasViewportTransform()
    @Published var viewportSize: CGSize = CGSize(width: 390, height: 844)
    var hasInitializedViewport = false

    @Published var activePopover: StudioPopover = .none
    @Published var actionsTab: ActionsTab = .canvas
    @Published var selectionMode: SelectionMode = .freehand
    @Published var selectionCombineMode: SelectionCombineMode = .replace
    @Published var magicWandTolerance: Float = 0.16
    @Published var selectionFeatherRadius: Int = 0
    @Published var hasActiveSelection = false
    @Published var adjustmentParams = ColorAdjustmentParams()
    @Published var liquifySettings = LiquifySettings()
    @Published var transformState = LayerTransformState.identity
    @Published var textConfig = TextToolConfig()

    // Floating Reference Companion Window
    @Published var isShowingReferenceWindow = false
    @Published var referenceCanvasThumbnail: UIImage?
    @Published var referencePhoto: UIImage?

    // Undo / Redo state
    @Published var canUndo = false
    @Published var canRedo = false

    // Eyedropper & ColorDrop
    @Published var isShowingEyedropper = false
    @Published var eyedropperPoint: CGPoint = .zero
    @Published var eyedropperSampledColor: RGBAColor?
    @Published var isDraggingColorDrop = false
    @Published var colorDropDragPoint: CGPoint = .zero
    @Published var colorDropPendingPoint: CGPoint?
    @Published var colorDropThreshold: Float = 0.16
    private var colorDropPreUndoSnapshot: Data?
    private var colorDropLayerId: UUID?

    // Sidebar HUD indicator
    @Published var hudValueLabel: String?
    @Published var isAdjustingBrushSize = false
    @Published var isAdjustingBrushOpacity = false

    // Toast
    @Published var toastMessage: String?
    private var toastTask: Task<Void, Never>?

    // Clipboard
    @Published var clipboardImage: UIImage?

    // Preferences
    @Published var preferences: StudioPreferences = StudioPreferences()

    // Autosave
    private var dirtyLayerIds: Set<UUID> = []
    private var isManifestDirty = false
    private var autosaveTask: Task<Void, Never>?
    private weak var storageRef: ProjectStorage?
    private var timelapseIndex = 0
    private var strokeCounterSinceTimelapse = 0

    var isZH: Bool { L10n.resolveIsZH(preferences.language) }

    init() {
        loadPreferences()
        loadCustomPalettes()
        loadBrushes()
    }

    // MARK: - Computed Tool Accessors

    var activeLayer: LayerMetadata? {
        layers.first { $0.id == activeLayerId }
    }

    var activeBrushId: String {
        get {
            switch activeTool {
            case .smudge: return smudgeBrushId
            case .erase: return eraseBrushId
            default: return paintBrushId
            }
        }
        set {
            switch activeTool {
            case .smudge: smudgeBrushId = newValue
            case .erase: eraseBrushId = newValue
            default: paintBrushId = newValue
            }
        }
    }

    var activeBrushPreset: BrushPreset {
        brushPresets.first { $0.id == activeBrushId } ?? brushPresets[0]
    }

    var activeBrushSize: Float {
        get {
            switch activeTool {
            case .smudge: return smudgeSize
            case .erase: return eraseSize
            default: return paintSize
            }
        }
        set {
            let v = max(0, min(1, newValue))
            switch activeTool {
            case .smudge: smudgeSize = v
            case .erase: eraseSize = v
            default: paintSize = v
            }
        }
    }

    var activeBrushOpacity: Float {
        get {
            switch activeTool {
            case .smudge: return smudgeOpacity
            case .erase: return eraseOpacity
            default: return paintOpacity
            }
        }
        set {
            let v = max(0.01, min(1, newValue))
            switch activeTool {
            case .smudge: smudgeOpacity = v
            case .erase: eraseOpacity = v
            default: paintOpacity = v
            }
        }
    }

    // MARK: - Open / Save Canvas

    func load(manifest: CanvasManifest, storage: ProjectStorage) {
        self.storageRef = storage
        self.manifest = manifest
        self.spec = manifest.spec
        self.layers = manifest.layers
        self.groups = manifest.groups
        self.activeLayerId = manifest.layers.last?.id
        self.editingMaskLayerId = nil
        self.selectedLayerIds.removeAll()
        self.soloSavedVisibility = nil
        self.opacityScrubLayerId = nil
        self.backgroundColor = manifest.backgroundColor
        self.backgroundVisible = manifest.backgroundVisible
        self.guide = manifest.guide
        self.timelapseIndex = manifest.timelapseFrameCount
        self.strokeCounterSinceTimelapse = 0
        self.undoStack.clear()
        self.updateUndoFlags()
        self.activePopover = .none
        self.activeTool = .paint
        self.hasInitializedViewport = false
        self.dirtyLayerIds.removeAll()
        self.isManifestDirty = false
        self.adjustmentParams = ColorAdjustmentParams()
        self.transformState = .identity
        self.colorDropPendingPoint = nil

        var images: [UUID: Data] = [:]
        var masks: [UUID: Data] = [:]
        for layer in manifest.layers {
            if let data = storage.loadLayerData(artworkId: manifest.id, layerId: layer.id) {
                images[layer.id] = data
            }
            if layer.hasMask, let mData = storage.loadLayerMaskData(artworkId: manifest.id, layerId: layer.id) {
                masks[layer.id] = mData
            }
        }
        engine.loadCanvas(
            spec: manifest.spec,
            layers: manifest.layers,
            groups: manifest.groups,
            layerImages: images,
            maskImages: masks,
            backgroundColor: manifest.backgroundColor,
            backgroundVisible: manifest.backgroundVisible
        )
        refreshAllThumbnails()
        if viewportSize.width > 10 {
            resetViewportToFit(viewSize: viewportSize)
        }
    }

    func resetViewportToFit(viewSize: CGSize) {
        viewportTransform = CanvasViewportTransform.fitTransform(
            canvasSize: CGSize(width: spec.width, height: spec.height),
            viewSize: viewSize
        )
        hasInitializedViewport = true
    }

    func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.persistToDisk()
        }
    }

    func saveNowIfDirty(galleryStore: GalleryStore? = nil) {
        autosaveTask?.cancel()
        persistToDisk()
        galleryStore?.reload()
    }

    private func persistToDisk() {
        guard var m = manifest, let storage = storageRef else { return }
        guard isManifestDirty || !dirtyLayerIds.isEmpty else { return }

        m.layers = layers
        m.groups = groups
        m.backgroundColor = backgroundColor
        m.backgroundVisible = backgroundVisible
        m.guide = guide
        m.modifiedAt = Date()
        m.timelapseFrameCount = timelapseIndex
        manifest = m

        try? storage.saveManifest(m)
        for lid in dirtyLayerIds {
            if let png = engine.exportLayerPNGData(layerId: lid) {
                try? storage.saveLayerData(png, artworkId: m.id, layerId: lid)
            }
            if layers.first(where: { $0.id == lid })?.hasMask == true,
               let mPng = engine.exportLayerMaskPNGData(layerId: lid) {
                try? storage.saveLayerMaskData(mPng, artworkId: m.id, layerId: lid)
            }
        }
        storage.deleteUnusedLayerFiles(artworkId: m.id, activeLayerIds: Set(layers.map { $0.id }))

        if let thumb = engine.makeCanvasThumbnail(maxDimension: 512),
           let jpeg = thumb.jpegData(compressionQuality: 0.85) {
            try? storage.saveThumbnail(jpeg, for: m.id)
        }
        dirtyLayerIds.removeAll()
        isManifestDirty = false
    }

    private func captureTimelapseFrameIfNeeded() {
        guard preferences.recordTimelapse, let m = manifest, let storage = storageRef else { return }
        strokeCounterSinceTimelapse += 1
        guard strokeCounterSinceTimelapse >= 1 else { return }
        strokeCounterSinceTimelapse = 0
        if let thumb = engine.makeCanvasThumbnail(maxDimension: 640),
           let jpeg = thumb.jpegData(compressionQuality: 0.72) {
            try? storage.appendTimelapseFrame(jpeg, for: m.id, index: timelapseIndex)
            timelapseIndex += 1
            isManifestDirty = true
        }
    }

    // MARK: - Color Management

    func selectColor(_ color: RGBAColor, pushRecent: Bool = true) {
        if color != currentColor {
            previousColor = currentColor
            currentColor = color
        }
        if pushRecent {
            recentColors.removeAll { $0.hexString == color.hexString }
            recentColors.insert(color, at: 0)
            if recentColors.count > 10 {
                recentColors = Array(recentColors.prefix(10))
            }
        }
    }

    func swapWithPreviousColor() {
        let tmp = currentColor
        currentColor = previousColor
        previousColor = tmp
        Haptics.selection(preferences.hapticsEnabled)
    }

    func addColorToActivePalette(_ color: RGBAColor) {
        guard let idx = palettes.firstIndex(where: { $0.id == activePaletteId }) else { return }
        if !palettes[idx].colors.contains(color) {
            palettes[idx].colors.append(color)
            saveCustomPalettes()
        }
    }

    func createPalette(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "Custom Palette" : trimmed
        let p = ColorPalette(name: title, zhName: title, colors: [currentColor], isBuiltIn: false)
        palettes.append(p)
        activePaletteId = p.id
        saveCustomPalettes()
    }

    // MARK: - Brush Editing & Persistence

    private var brushesFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("Vellum_Brushes.json")
    }

    func selectBrush(_ preset: BrushPreset) {
        activeBrushId = preset.id
        Haptics.selection(preferences.hapticsEnabled)
    }

    func updateBrush(_ updated: BrushPreset) {
        guard let idx = brushPresets.firstIndex(where: { $0.id == updated.id }) else { return }
        brushPresets[idx] = updated
        saveBrushes()
    }

    func duplicateBrush(_ preset: BrushPreset) -> BrushPreset {
        var copy = preset
        copy.id = "custom.\(UUID().uuidString)"
        copy.name = preset.name + " Copy"
        copy.zhName = preset.zhName + " 副本"
        copy.isBuiltIn = false
        brushPresets.append(copy)
        activeBrushId = copy.id
        saveBrushes()
        return copy
    }

    func isBrushModified(_ preset: BrushPreset) -> Bool {
        guard let base = BrushLibrary.preset(withId: preset.id) else { return false }
        return base != preset
    }

    func resetBrushToDefault(id: String) {
        guard let base = BrushLibrary.preset(withId: id),
              let idx = brushPresets.firstIndex(where: { $0.id == id }) else { return }
        brushPresets[idx] = base
        saveBrushes()
        showToast(isZH: "已重置画笔", en: "Brush Reset")
    }

    func deleteCustomBrush(id: String) {
        guard let idx = brushPresets.firstIndex(where: { $0.id == id }),
              !brushPresets[idx].isBuiltIn else { return }
        brushPresets.remove(at: idx)
        if paintBrushId == id { paintBrushId = BrushLibrary.builtInPresets[4].id }
        if smudgeBrushId == id { smudgeBrushId = BrushLibrary.builtInPresets[11].id }
        if eraseBrushId == id { eraseBrushId = BrushLibrary.builtInPresets[17].id }
        saveBrushes()
        showToast(isZH: "已删除画笔", en: "Brush Deleted")
    }

    func saveBrushes() {
        // Persist only modified built-in presets and custom brushes
        let toSave = brushPresets.filter { preset in
            if !preset.isBuiltIn { return true }
            return isBrushModified(preset)
        }
        if let data = try? JSONEncoder().encode(toSave) {
            try? data.write(to: brushesFileURL, options: .atomic)
        }
    }

    private func loadBrushes() {
        var merged = BrushLibrary.builtInPresets
        if let data = try? Data(contentsOf: brushesFileURL),
           let saved = try? JSONDecoder().decode([BrushPreset].self, from: data) {
            for item in saved {
                if let idx = merged.firstIndex(where: { $0.id == item.id }) {
                    merged[idx] = item
                } else {
                    merged.append(item)
                }
            }
        }
        brushPresets = merged
    }

    func togglePinBrushSize(_ value: Float) {
        let clamped = max(0.01, min(1.0, value))
        if let idx = preferences.pinnedBrushSizes.firstIndex(where: { abs($0 - clamped) < 0.03 }) {
            preferences.pinnedBrushSizes.remove(at: idx)
        } else {
            if preferences.pinnedBrushSizes.count >= 4 {
                preferences.pinnedBrushSizes.removeFirst()
            }
            preferences.pinnedBrushSizes.append(clamped)
            preferences.pinnedBrushSizes.sort()
        }
        savePreferences()
        Haptics.light(preferences.hapticsEnabled)
    }

    func togglePinBrushOpacity(_ value: Float) {
        let clamped = max(0.01, min(1.0, value))
        if let idx = preferences.pinnedBrushOpacities.firstIndex(where: { abs($0 - clamped) < 0.03 }) {
            preferences.pinnedBrushOpacities.remove(at: idx)
        } else {
            if preferences.pinnedBrushOpacities.count >= 4 {
                preferences.pinnedBrushOpacities.removeFirst()
            }
            preferences.pinnedBrushOpacities.append(clamped)
            preferences.pinnedBrushOpacities.sort()
        }
        savePreferences()
        Haptics.light(preferences.hapticsEnabled)
    }

    // MARK: - Layer Operations

    func addLayer(name: String? = nil) {
        guard layers.count < spec.maxRecommendedLayers else {
            showToast(isZH: "已达图层上限 (\(spec.maxRecommendedLayers))", en: "Max layers reached (\(spec.maxRecommendedLayers))")
            return
        }
        let beforeLayers = layers
        let beforeActive = activeLayerId
        let newName = name ?? L10n.t("图层 \(layers.count + 1)", "Layer \(layers.count + 1)", isZH: isZH)
        let newLayer = LayerMetadata(name: newName)
        _ = engine.ensureLayerTexture(id: newLayer.id)

        if let curIdx = layers.firstIndex(where: { $0.id == activeLayerId }) {
            layers.insert(newLayer, at: curIdx + 1)
        } else {
            layers.append(newLayer)
        }
        activeLayerId = newLayer.id
        syncEngineMetadata()
        refreshThumbnail(for: newLayer.id)

        let snap = engine.snapshotCompressed(layerId: newLayer.id) ?? Data()
        undoStack.push(.layerStructure(
            beforeLayers: beforeLayers,
            afterLayers: layers,
            beforeSnapshots: [:],
            afterSnapshots: [newLayer.id: snap],
            activeLayerIdBefore: beforeActive,
            activeLayerIdAfter: activeLayerId
        ))
        updateUndoFlags()
        dirtyLayerIds.insert(newLayer.id)
        isManifestDirty = true
        scheduleAutosave()
        Haptics.light(preferences.hapticsEnabled)
    }

    func deleteLayer(id: UUID) {
        guard layers.count > 1, let idx = layers.firstIndex(where: { $0.id == id }) else {
            showToast(isZH: "至少需要保留一个图层", en: "Must keep at least one layer")
            return
        }
        let beforeLayers = layers
        let beforeActive = activeLayerId
        let beforeSnap = engine.snapshotCompressed(layerId: id) ?? Data()
        layers.remove(at: idx)
        engine.removeLayerTexture(id: id)
        layerThumbnails.removeValue(forKey: id)
        if activeLayerId == id {
            activeLayerId = layers[max(0, idx - 1)].id
        }
        syncEngineMetadata()
        undoStack.push(.layerStructure(
            beforeLayers: beforeLayers,
            afterLayers: layers,
            beforeSnapshots: [id: beforeSnap],
            afterSnapshots: [:],
            activeLayerIdBefore: beforeActive,
            activeLayerIdAfter: activeLayerId
        ))
        updateUndoFlags()
        isManifestDirty = true
        scheduleAutosave()
    }

    func duplicateLayer(id: UUID) {
        guard layers.count < spec.maxRecommendedLayers,
              let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        let beforeLayers = layers
        let beforeActive = activeLayerId
        var copy = layers[idx]
        copy.id = UUID()
        copy.name = copy.name + " Copy"
        engine.duplicateLayerTexture(from: id, to: copy.id)
        layers.insert(copy, at: idx + 1)
        activeLayerId = copy.id
        syncEngineMetadata()
        refreshThumbnail(for: copy.id)

        let snap = engine.snapshotCompressed(layerId: copy.id) ?? Data()
        undoStack.push(.layerStructure(
            beforeLayers: beforeLayers,
            afterLayers: layers,
            beforeSnapshots: [:],
            afterSnapshots: [copy.id: snap],
            activeLayerIdBefore: beforeActive,
            activeLayerIdAfter: activeLayerId
        ))
        updateUndoFlags()
        dirtyLayerIds.insert(copy.id)
        isManifestDirty = true
        scheduleAutosave()
    }

    func moveLayers(from source: IndexSet, to destination: Int) {
        // Note: UI displays layers top-to-bottom (reversed from engine bottom-to-top)
        var reversed = Array(layers.reversed())
        reversed.move(fromOffsets: source, toOffset: destination)
        layers = Array(reversed.reversed())
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
    }

    func updateLayer(_ id: UUID, _ transform: (inout LayerMetadata) -> Void) {
        guard let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        // If setting Reference, clear others
        var copy = layers[idx]
        transform(&copy)
        if copy.isReference && !layers[idx].isReference {
            for i in layers.indices { layers[i].isReference = false }
        }
        layers[idx] = copy
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
    }

    func clearActiveLayer() {
        guard let layer = activeLayer, !layer.isLocked else { return }
        if let result = engine.clearLayer(id: layer.id) {
            undoStack.push(.layerPixels(
                layerId: layer.id,
                before: result.before,
                after: result.after,
                dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
            ))
            updateUndoFlags()
            refreshThumbnail(for: layer.id)
            dirtyLayerIds.insert(layer.id)
            scheduleAutosave()
            Haptics.medium(preferences.hapticsEnabled)
            showToast(isZH: "已清空图层", en: "Layer Cleared")
        }
    }

    func fillLayer(id: UUID) {
        guard let layer = layers.first(where: { $0.id == id }), !layer.isLocked else { return }
        if let result = engine.fillLayer(id: id, color: currentColor, alphaLock: layer.isAlphaLocked) {
            undoStack.push(.layerPixels(
                layerId: id,
                before: result.before,
                after: result.after,
                dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
            ))
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
            Haptics.light(preferences.hapticsEnabled)
            showToast(isZH: "已填充图层", en: "Layer Filled")
        }
    }

    func invertLayer(id: UUID) {
        guard let layer = layers.first(where: { $0.id == id }), !layer.isLocked else { return }
        if let result = engine.invertLayer(id: id) {
            undoStack.push(.layerPixels(
                layerId: id,
                before: result.before,
                after: result.after,
                dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
            ))
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
            showToast(isZH: "已反相图层", en: "Layer Inverted")
        }
    }

    func mergeDown(id: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        let topMeta = layers[idx]
        let bottomMeta = layers[idx - 1]
        let beforeLayers = layers
        let beforeActive = activeLayerId
        let topSnap = engine.snapshotCompressed(layerId: topMeta.id) ?? Data()
        let bottomBefore = engine.snapshotCompressed(layerId: bottomMeta.id) ?? Data()

        guard let result = engine.mergeLayer(topId: topMeta.id, into: bottomMeta.id, topMeta: topMeta) else { return }
        layers.remove(at: idx)
        activeLayerId = bottomMeta.id
        layerThumbnails.removeValue(forKey: topMeta.id)
        syncEngineMetadata()
        refreshThumbnail(for: bottomMeta.id)

        undoStack.push(.layerStructure(
            beforeLayers: beforeLayers,
            afterLayers: layers,
            beforeSnapshots: [topMeta.id: topSnap, bottomMeta.id: bottomBefore],
            afterSnapshots: [bottomMeta.id: result.bottomAfter],
            activeLayerIdBefore: beforeActive,
            activeLayerIdAfter: activeLayerId
        ))
        updateUndoFlags()
        dirtyLayerIds.insert(bottomMeta.id)
        isManifestDirty = true
        scheduleAutosave()
        showToast(isZH: "已向下合并", en: "Merged Down")
    }

    func flattenAllLayers() {
        guard layers.count > 1 else { return }
        while layers.count > 1 {
            mergeDown(id: layers.last!.id)
        }
        showToast(isZH: "已拼合所有图层", en: "Layers Flattened")
    }

    func setBackgroundColor(_ color: RGBAColor) {
        let before = backgroundColor
        let bv = backgroundVisible
        backgroundColor = color
        backgroundVisible = true
        syncEngineMetadata()
        undoStack.push(.backgroundColor(before: before, after: color, beforeVisible: bv, afterVisible: true))
        updateUndoFlags()
        isManifestDirty = true
        scheduleAutosave()
    }

    func toggleBackgroundVisibility() {
        let before = backgroundColor
        let bv = backgroundVisible
        backgroundVisible.toggle()
        syncEngineMetadata()
        undoStack.push(.backgroundColor(before: before, after: backgroundColor, beforeVisible: bv, afterVisible: backgroundVisible))
        updateUndoFlags()
        isManifestDirty = true
        scheduleAutosave()
    }

    func insertPhoto(_ image: UIImage) {
        addLayer(name: L10n.t("导入图片", "Inserted Image", isZH: isZH))
        if let id = activeLayerId {
            _ = engine.insertImage(image, intoLayerId: id)
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
            showToast(isZH: "已插入图片", en: "Photo Inserted")
        }
    }

    func flipCanvas(horizontal: Bool, vertical: Bool) {
        engine.flipAllLayers(horizontal: horizontal, vertical: vertical)
        refreshAllThumbnails()
        for l in layers { dirtyLayerIds.insert(l.id) }
        scheduleAutosave()
        showToast(
            isZH: horizontal ? "已水平翻转画布" : "已垂直翻转画布",
            en: horizontal ? "Flipped Horizontally" : "Flipped Vertically"
        )
    }

    // MARK: - ColorDrop

    func dropColor(atScreenPoint pt: CGPoint) {
        guard let layer = activeLayer, !layer.isLocked else {
            showToast(isZH: "图层已锁定", en: "Layer Locked")
            return
        }
        let canvasPt = viewportTransform.canvasPoint(
            from: pt,
            viewSize: viewportSize,
            canvasSize: CGSize(width: spec.width, height: spec.height)
        )
        colorDropPendingPoint = canvasPt
        colorDropLayerId = layer.id
        colorDropPreUndoSnapshot = engine.snapshotCompressed(layerId: layer.id)
        colorDropThreshold = 0.16
        applyColorDropFill(threshold: colorDropThreshold, commitUndo: false)
        Haptics.medium(preferences.hapticsEnabled)
    }

    func updateColorDropThreshold(_ threshold: Float) {
        colorDropThreshold = max(0.01, min(0.95, threshold))
        applyColorDropFill(threshold: colorDropThreshold, commitUndo: false)
    }

    func commitColorDrop() {
        guard let lid = colorDropLayerId, let before = colorDropPreUndoSnapshot,
              let after = engine.snapshotCompressed(layerId: lid) else {
            colorDropPendingPoint = nil
            return
        }
        undoStack.push(.layerPixels(
            layerId: lid,
            before: before,
            after: after,
            dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
        ))
        updateUndoFlags()
        refreshThumbnail(for: lid)
        dirtyLayerIds.insert(lid)
        captureTimelapseFrameIfNeeded()
        scheduleAutosave()
        colorDropPendingPoint = nil
        colorDropPreUndoSnapshot = nil
        colorDropLayerId = nil
        showToast(isZH: "色彩填充完成", en: "ColorDrop Applied")
    }

    func cancelColorDrop() {
        if let lid = colorDropLayerId, let before = colorDropPreUndoSnapshot {
            engine.restoreCompressed(before, toLayerId: lid)
        }
        colorDropPendingPoint = nil
        colorDropPreUndoSnapshot = nil
        colorDropLayerId = nil
    }

    private func applyColorDropFill(threshold: Float, commitUndo: Bool) {
        guard let pt = colorDropPendingPoint,
              let lid = colorDropLayerId,
              let layer = layers.first(where: { $0.id == lid }) else { return }
        if let pre = colorDropPreUndoSnapshot {
            engine.restoreCompressed(pre, toLayerId: lid)
        }
        let refId = layers.first(where: { $0.isReference })?.id
        _ = engine.performColorDrop(
            at: pt,
            color: currentColor,
            tolerance: threshold,
            activeLayerId: lid,
            referenceLayerId: refId,
            alphaLock: layer.isAlphaLocked
        )
        refreshThumbnail(for: lid)
    }

    func clearColorHistory() {
        recentColors.removeAll()
        Haptics.light(preferences.hapticsEnabled)
    }

    func removeColorFromPalette(paletteId: UUID, color: RGBAColor) {
        guard let idx = palettes.firstIndex(where: { $0.id == paletteId && !$0.isBuiltIn }) else { return }
        palettes[idx].colors.removeAll { $0 == color }
        saveCustomPalettes()
    }

    // MARK: - Adjustments, Liquify & Transform

    func openAdjustment(_ kind: AdjustmentKind) {
        guard let layer = activeLayer, !layer.isLocked else {
            showToast(isZH: "图层已锁定", en: "Layer Locked")
            return
        }
        var p = ColorAdjustmentParams()
        p.activeKind = kind
        if kind == .gradientMap {
            p.gradientPresetId = GradientMapPreset.defaults[0].id
            p.gradientIntensity = 1.0
        }
        adjustmentParams = p
        engine.beginAdjustment(layerId: layer.id)
        if !p.isIdentity {
            engine.previewAdjustment(p, layerId: layer.id)
        }
        activePopover = .adjustments
    }

    func openLiquify() {
        guard let layer = activeLayer, !layer.isLocked else {
            showToast(isZH: "图层已锁定", en: "Layer Locked")
            return
        }
        engine.beginLiquify(layerId: layer.id)
        activeTool = .liquify
        activePopover = .none
    }

    func resetLiquify() {
        engine.resetLiquifyPreview()
        Haptics.light(preferences.hapticsEnabled)
    }

    func commitLiquify() {
        if let rec = engine.commitLiquify(), let id = activeLayerId {
            undoStack.push(rec)
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
        }
        activeTool = .paint
        showToast(isZH: "已应用液化", en: "Liquify Applied")
    }

    func cancelLiquify() {
        engine.cancelLiquify()
        activeTool = .paint
    }

    func openAdjustments() {
        openAdjustment(.hsb)
    }

    func updateAdjustments(_ params: ColorAdjustmentParams) {
        adjustmentParams = params
        if let id = activeLayerId {
            engine.previewAdjustment(params, layerId: id)
        }
    }

    func commitAdjustments() {
        if let rec = engine.commitAdjustment(), let id = activeLayerId {
            undoStack.push(rec)
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
        }
        activePopover = .none
    }

    func cancelAdjustments() {
        engine.cancelAdjustment()
        activePopover = .none
    }

    func enterTransformMode() {
        guard let layer = activeLayer, !layer.isLocked else { return }
        transformState = .identity
        engine.beginTransform(layerId: layer.id)
        activeTool = .transform
        activePopover = .none
    }

    func updateTransform(_ tf: LayerTransformState) {
        transformState = tf
        if let id = activeLayerId {
            engine.previewTransform(tf, layerId: id)
        }
    }

    func commitTransform() {
        if let rec = engine.commitTransform(), let id = activeLayerId {
            undoStack.push(rec)
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
        }
        activeTool = .paint
        transformState = .identity
    }

    func cancelTransform() {
        engine.cancelTransform()
        activeTool = .paint
        transformState = .identity
    }

    // MARK: - Selection Upgrades

    func selectMagicWand(at canvasPt: CGPoint) {
        guard let layer = activeLayer else { return }
        let refId = layers.first(where: { $0.isReference })?.id
        engine.selectMagicWand(
            at: canvasPt,
            tolerance: magicWandTolerance,
            combineMode: selectionCombineMode,
            activeLayerId: layer.id,
            referenceLayerId: refId
        )
        hasActiveSelection = engine.hasActiveSelection
        Haptics.light(preferences.hapticsEnabled)
    }

    func applySelectionFeather(_ radius: Int) {
        selectionFeatherRadius = radius
        if radius > 0 {
            engine.featherSelection(radius: radius)
        }
    }

    func selectLayerContents(id: UUID) {
        engine.selectLayerOpaqueContents(layerId: id)
        hasActiveSelection = engine.hasActiveSelection
        activeTool = .selection
        showToast(isZH: "已选择图层内容", en: "Layer Contents Selected")
    }

    func copySelectionToNewLayer() {
        guard let layer = activeLayer,
              let img = engine.copySelectedPixelsToImage(layerId: layer.id) else { return }
        insertPhoto(img)
        showToast(isZH: "已拷贝选区到新图层", en: "Copied to New Layer")
    }

    func clearSelectedPixels() {
        guard let layer = activeLayer, !layer.isLocked else { return }
        if let rec = engine.clearSelectedPixels(layerId: layer.id) {
            undoStack.push(rec)
            updateUndoFlags()
            refreshThumbnail(for: layer.id)
            dirtyLayerIds.insert(layer.id)
            scheduleAutosave()
            Haptics.light(preferences.hapticsEnabled)
            showToast(isZH: "已清除选区内容", en: "Selection Cleared")
        }
    }

    // MARK: - Text Tool

    func openTextTool() {
        textConfig = TextToolConfig(fontSize: Float(max(60, min(spec.width, spec.height)) / 10))
        activePopover = .textTool
    }

    func commitTextLayer() {
        let trimmed = textConfig.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            activePopover = .none
            return
        }
        addLayer(name: String(trimmed.prefix(18)))
        if let id = activeLayerId,
           let rec = engine.rasterizeText(textConfig, color: currentColor, intoLayerId: id) {
            undoStack.push(rec)
            updateUndoFlags()
            refreshThumbnail(for: id)
            dirtyLayerIds.insert(id)
            scheduleAutosave()
            showToast(isZH: "已添加文字图层", en: "Text Layer Added")
        }
        activePopover = .none
    }

    // MARK: - Crop & Resize Canvas

    func resizeCanvas(to newSpec: CanvasSpec, anchorX: Float = 0.5, anchorY: Float = 0.5) {
        engine.resizeCanvas(to: newSpec, layers: layers, anchorX: anchorX, anchorY: anchorY)
        spec = newSpec
        if var m = manifest {
            m.spec = newSpec
            manifest = m
        }
        undoStack.clear()
        updateUndoFlags()
        refreshAllThumbnails()
        for l in layers { dirtyLayerIds.insert(l.id) }
        isManifestDirty = true
        resetViewportToFit(viewSize: viewportSize)
        scheduleAutosave()
        showToast(isZH: "画布已调整为 \(newSpec.width)×\(newSpec.height)", en: "Resized to \(newSpec.width)×\(newSpec.height)")
    }

    // MARK: - QuickMenu

    func performQuickMenuAction(_ action: QuickMenuAction) {
        activePopover = .none
        Haptics.light(preferences.hapticsEnabled)
        switch action {
        case .flipHorizontal:
            flipCanvas(horizontal: true, vertical: false)
        case .newLayer:
            addLayer()
        case .clearLayer:
            clearActiveLayer()
        case .mergeDown:
            if let id = activeLayerId { mergeDown(id: id) }
        case .toggleAlphaLock:
            if let id = activeLayerId {
                updateLayer(id) { $0.isAlphaLocked.toggle() }
                let locked = activeLayer?.isAlphaLocked ?? false
                showToast(isZH: locked ? "已开启阿尔法锁定" : "已关闭阿尔法锁定", en: locked ? "Alpha Lock On" : "Alpha Lock Off")
            }
        case .fitCanvas:
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                resetViewportToFit(viewSize: viewportSize)
            }
        }
    }

    func refreshReferenceThumbnailIfOpen() {
        guard isShowingReferenceWindow else { return }
        referenceCanvasThumbnail = engine.makeCanvasThumbnail(maxDimension: 360)
    }

    // MARK: - Selection

    func selectionUpdated() {
        hasActiveSelection = engine.hasActiveSelection
    }

    func invertSelection() {
        engine.invertSelection()
        hasActiveSelection = engine.hasActiveSelection
        showToast(isZH: "已反选", en: "Selection Inverted")
    }

    func clearSelection() {
        engine.clearSelection()
        hasActiveSelection = false
        showToast(isZH: "已取消选区", en: "Selection Cleared")
    }

    func fillSelection() {
        guard let id = activeLayerId else { return }
        fillLayer(id: id)
    }

    // MARK: - Layer Masks & Groups (Procreate Handbook)

    func addMask(to layerId: UUID) {
        engine.createLayerMask(layerId: layerId)
        updateLayer(layerId) { $0.hasMask = true; $0.maskEnabled = true }
        activeLayerId = layerId
        editingMaskLayerId = layerId
        if let mThumb = engine.makeMaskThumbnail(layerId: layerId) {
            maskThumbnails[layerId] = mThumb
        }
        dirtyLayerIds.insert(layerId)
        scheduleAutosave()
        showToast(isZH: "已添加蒙版（黑隐藏/白显示）", en: "Mask Added (Black hides, White reveals)")
    }

    func deleteMask(from layerId: UUID) {
        engine.deleteLayerMask(layerId: layerId)
        updateLayer(layerId) { $0.hasMask = false; $0.maskEnabled = true }
        maskThumbnails.removeValue(forKey: layerId)
        if editingMaskLayerId == layerId { editingMaskLayerId = nil }
        isManifestDirty = true
        scheduleAutosave()
        showToast(isZH: "已删除蒙版", en: "Mask Deleted")
    }

    func invertMask(on layerId: UUID) {
        engine.invertLayerMask(layerId: layerId)
        if let mThumb = engine.makeMaskThumbnail(layerId: layerId) {
            maskThumbnails[layerId] = mThumb
        }
        dirtyLayerIds.insert(layerId)
        scheduleAutosave()
        showToast(isZH: "已反相蒙版", en: "Mask Inverted")
    }

    func clearMask(on layerId: UUID) {
        engine.clearLayerMask(layerId: layerId)
        if let mThumb = engine.makeMaskThumbnail(layerId: layerId) {
            maskThumbnails[layerId] = mThumb
        }
        dirtyLayerIds.insert(layerId)
        scheduleAutosave()
    }

    func applyMask(on layerId: UUID) {
        if let result = engine.applyLayerMaskToLayer(layerId: layerId) {
            undoStack.push(.layerPixels(
                layerId: layerId, before: result.before, after: result.after,
                dirtyRect: DirtyRect(x: 0, y: 0, width: spec.width, height: spec.height)
            ))
            updateUndoFlags()
            updateLayer(layerId) { $0.hasMask = false; $0.maskEnabled = true }
            maskThumbnails.removeValue(forKey: layerId)
            if editingMaskLayerId == layerId { editingMaskLayerId = nil }
            refreshThumbnail(for: layerId)
            dirtyLayerIds.insert(layerId)
            scheduleAutosave()
            showToast(isZH: "已应用蒙版", en: "Mask Applied")
        }
    }

    func combineDownIntoGroup(id: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        let top = layers[idx]
        let bottom = layers[idx - 1]
        if let existingGroupId = bottom.groupId {
            updateLayer(top.id) { $0.groupId = existingGroupId }
        } else {
            let group = LayerGroup(name: L10n.t("图层组 \(groups.count + 1)", "Group \(groups.count + 1)", isZH: isZH))
            groups.append(group)
            updateLayer(bottom.id) { $0.groupId = group.id }
            updateLayer(top.id) { $0.groupId = group.id }
        }
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
        showToast(isZH: "已组合为图层组", en: "Combined into Group")
    }

    func groupSelectedLayers() {
        guard selectedLayerIds.count >= 2 else { return }
        let group = LayerGroup(name: L10n.t("图层组 \(groups.count + 1)", "Group \(groups.count + 1)", isZH: isZH))
        groups.append(group)
        for i in layers.indices where selectedLayerIds.contains(layers[i].id) {
            layers[i].groupId = group.id
        }
        selectedLayerIds.removeAll()
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
        showToast(isZH: "已创建图层组", en: "Group Created")
    }

    func toggleGroupExpanded(_ groupId: UUID) {
        guard let idx = groups.firstIndex(where: { $0.id == groupId }) else { return }
        groups[idx].isExpanded.toggle()
        isManifestDirty = true
        scheduleAutosave()
    }

    func toggleGroupVisible(_ groupId: UUID) {
        guard let idx = groups.firstIndex(where: { $0.id == groupId }) else { return }
        groups[idx].isVisible.toggle()
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
    }

    func toggleGroupLocked(_ groupId: UUID) {
        guard let idx = groups.firstIndex(where: { $0.id == groupId }) else { return }
        let newLock = !groups[idx].isLocked
        groups[idx].isLocked = newLock
        for i in layers.indices where layers[i].groupId == groupId {
            layers[i].isLocked = newLock
        }
        isManifestDirty = true
        scheduleAutosave()
    }

    func deleteGroup(_ groupId: UUID, keepLayers: Bool = false) {
        if keepLayers {
            for i in layers.indices where layers[i].groupId == groupId {
                layers[i].groupId = nil
            }
        } else {
            let memberIds = layers.filter { $0.groupId == groupId }.map { $0.id }
            for mid in memberIds where layers.count > 1 {
                deleteLayer(id: mid)
            }
        }
        groups.removeAll { $0.id == groupId }
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
    }

    func flattenGroup(_ groupId: UUID) {
        let memberIds = layers.filter { $0.groupId == groupId }.map { $0.id }
        guard memberIds.count >= 2 else {
            deleteGroup(groupId, keepLayers: true)
            return
        }
        for mid in memberIds.dropFirst().reversed() {
            mergeDown(id: mid)
        }
        if let keepId = memberIds.first {
            updateLayer(keepId) { $0.groupId = nil }
        }
        groups.removeAll { $0.id == groupId }
        syncEngineMetadata()
        isManifestDirty = true
        scheduleAutosave()
        showToast(isZH: "已拼合图层组", en: "Group Flattened")
    }

    func toggleSoloLayer(id: UUID) {
        if let saved = soloSavedVisibility {
            // Restore all layers' visibility
            for i in layers.indices {
                layers[i].isVisible = saved[layers[i].id] ?? true
            }
            soloSavedVisibility = nil
            showToast(isZH: "已恢复所有图层", en: "Restored All Layers")
        } else {
            var map: [UUID: Bool] = [:]
            for l in layers { map[l.id] = l.isVisible }
            soloSavedVisibility = map
            for i in layers.indices {
                layers[i].isVisible = (layers[i].id == id)
            }
            showToast(isZH: "独显当前图层", en: "Solo Layer Active")
        }
        syncEngineMetadata()
        Haptics.medium(preferences.hapticsEnabled)
    }

    func setAppearance(_ pref: InterfaceAppearance) {
        preferences.appearance = pref
        savePreferences()
        Haptics.selection(preferences.hapticsEnabled)
    }

    // MARK: - Undo / Redo

    func commitStrokeUndo(_ record: UndoRecord, layerId: UUID) {
        undoStack.push(record)
        updateUndoFlags()
        dirtyLayerIds.insert(layerId)
        // Debounce GPU thumbnail + timelapse so rapid consecutive handwriting strokes have ZERO pause!
        thumbnailRefreshTask?.cancel()
        thumbnailRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.refreshThumbnail(for: layerId)
            if self.layers.first(where: { $0.id == layerId })?.hasMask == true,
               let mThumb = self.engine.makeMaskThumbnail(layerId: layerId) {
                self.maskThumbnails[layerId] = mThumb
            }
            self.captureTimelapseFrameIfNeeded()
        }
        scheduleAutosave()
    }

    func undo() {
        guard let record = undoStack.undo() else { return }
        applyUndoRecord(record, isRedo: false)
        updateUndoFlags()
        Haptics.light(preferences.hapticsEnabled)
        showToast(isZH: "撤销", en: "Undo")
    }

    func redo() {
        guard let record = undoStack.redo() else { return }
        applyUndoRecord(record, isRedo: true)
        updateUndoFlags()
        Haptics.light(preferences.hapticsEnabled)
        showToast(isZH: "重做", en: "Redo")
    }

    private func applyUndoRecord(_ record: UndoRecord, isRedo: Bool) {
        switch record {
        case let .layerPixels(layerId, before, after, _):
            engine.restoreCompressed(isRedo ? after : before, toLayerId: layerId)
            refreshThumbnail(for: layerId)
            dirtyLayerIds.insert(layerId)
        case let .layerMaskPixels(layerId, before, after, _):
            engine.restoreMaskCompressed(isRedo ? after : before, toLayerId: layerId)
            if let mThumb = engine.makeMaskThumbnail(layerId: layerId) {
                maskThumbnails[layerId] = mThumb
            }
            dirtyLayerIds.insert(layerId)
        case let .layerStructure(beforeLayers, afterLayers, beforeSnaps, afterSnaps, beforeActive, afterActive):
            layers = isRedo ? afterLayers : beforeLayers
            activeLayerId = isRedo ? afterActive : beforeActive
            let snaps = isRedo ? afterSnaps : beforeSnaps
            for (lid, data) in snaps where !data.isEmpty {
                engine.restoreCompressed(data, toLayerId: lid)
                refreshThumbnail(for: lid)
                dirtyLayerIds.insert(lid)
            }
            syncEngineMetadata()
            isManifestDirty = true
        case let .backgroundColor(before, after, bv, av):
            backgroundColor = isRedo ? after : before
            backgroundVisible = isRedo ? av : bv
            syncEngineMetadata()
            isManifestDirty = true
        }
        scheduleAutosave()
    }

    private func updateUndoFlags() {
        canUndo = undoStack.canUndo
        canRedo = undoStack.canRedo
    }

    // MARK: - Copy / Paste

    func copyCanvas() {
        if let img = engine.exportFlattenedImage(includeBackground: true) {
            clipboardImage = img
            UIPasteboard.general.image = img
            showToast(isZH: "已拷贝画布", en: "Canvas Copied")
        }
    }

    func copyActiveLayer() {
        if let id = activeLayerId, let data = engine.exportLayerPNGData(layerId: id), let img = UIImage(data: data) {
            clipboardImage = img
            UIPasteboard.general.image = img
            showToast(isZH: "已拷贝当前图层", en: "Layer Copied")
        }
    }

    func pasteImage() {
        if let img = UIPasteboard.general.image ?? clipboardImage {
            insertPhoto(img)
        } else {
            showToast(isZH: "剪贴板为空", en: "Clipboard Empty")
        }
    }

    // MARK: - Guides & Preferences

    func updateGuide(_ newGuide: DrawingGuideSettings) {
        guide = newGuide
        isManifestDirty = true
        scheduleAutosave()
    }

    func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: "Vellum.Preferences")
        }
    }

    private func loadPreferences() {
        if let data = UserDefaults.standard.data(forKey: "Vellum.Preferences"),
           let p = try? JSONDecoder().decode(StudioPreferences.self, from: data) {
            preferences = p
        }
    }

    private func saveCustomPalettes() {
        let custom = palettes.filter { !$0.isBuiltIn }
        if let data = try? JSONEncoder().encode(custom) {
            UserDefaults.standard.set(data, forKey: "Vellum.CustomPalettes")
        }
    }

    private func loadCustomPalettes() {
        if let data = UserDefaults.standard.data(forKey: "Vellum.CustomPalettes"),
           let custom = try? JSONDecoder().decode([ColorPalette].self, from: data) {
            palettes = ColorPalette.builtIn + custom
        }
    }

    // MARK: - Utilities

    private func syncEngineMetadata() {
        engine.updateMetadata(layers: layers, groups: groups, backgroundColor: backgroundColor, backgroundVisible: backgroundVisible)
    }

    func refreshThumbnail(for layerId: UUID) {
        if let img = engine.makeThumbnail(layerId: layerId, maxSize: 96) {
            layerThumbnails[layerId] = img
        }
        if layers.first(where: { $0.id == layerId })?.hasMask == true,
           let mImg = engine.makeMaskThumbnail(layerId: layerId) {
            maskThumbnails[layerId] = mImg
        }
        refreshReferenceThumbnailIfOpen()
    }

    func refreshAllThumbnails() {
        for layer in layers {
            refreshThumbnail(for: layer.id)
        }
    }

    func showToast(isZH zh: String, en: String) {
        let text = L10n.t(zh, en, isZH: isZH)
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) {
            toastMessage = text
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.22)) {
                self?.toastMessage = nil
            }
        }
    }
}
#endif

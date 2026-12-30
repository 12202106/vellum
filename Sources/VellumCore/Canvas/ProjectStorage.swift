import Foundation

public struct CanvasManifest: Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var spec: CanvasSpec
    public var layers: [LayerMetadata]
    public var groups: [LayerGroup]
    public var backgroundColor: RGBAColor
    public var backgroundVisible: Bool
    public var guide: DrawingGuideSettings
    public var createdAt: Date
    public var modifiedAt: Date
    public var timelapseFrameCount: Int

    public init(
        id: UUID = UUID(),
        title: String,
        spec: CanvasSpec,
        layers: [LayerMetadata],
        groups: [LayerGroup] = [],
        backgroundColor: RGBAColor = .white,
        backgroundVisible: Bool = true,
        guide: DrawingGuideSettings = DrawingGuideSettings(),
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        timelapseFrameCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.spec = spec
        self.layers = layers
        self.groups = groups
        self.backgroundColor = backgroundColor
        self.backgroundVisible = backgroundVisible
        self.guide = guide
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.timelapseFrameCount = timelapseFrameCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        spec = try c.decode(CanvasSpec.self, forKey: .spec)
        layers = try c.decode([LayerMetadata].self, forKey: .layers)
        groups = try c.decodeIfPresent([LayerGroup].self, forKey: .groups) ?? []
        backgroundColor = try c.decodeIfPresent(RGBAColor.self, forKey: .backgroundColor) ?? .white
        backgroundVisible = try c.decodeIfPresent(Bool.self, forKey: .backgroundVisible) ?? true
        guide = try c.decodeIfPresent(DrawingGuideSettings.self, forKey: .guide) ?? DrawingGuideSettings()
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? Date()
        timelapseFrameCount = try c.decodeIfPresent(Int.self, forKey: .timelapseFrameCount) ?? 0
    }
}

public struct ArtworkDocument: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var spec: CanvasSpec
    public var layerCount: Int
    public var modifiedAt: Date
    public var bundleURL: URL
    public var thumbnailURL: URL
    public var timelapseFrameCount: Int

    public init(manifest: CanvasManifest, bundleURL: URL) {
        self.id = manifest.id
        self.title = manifest.title
        self.spec = manifest.spec
        self.layerCount = manifest.layers.count
        self.modifiedAt = manifest.modifiedAt
        self.bundleURL = bundleURL
        self.thumbnailURL = bundleURL.appendingPathComponent("thumbnail.jpg")
        self.timelapseFrameCount = manifest.timelapseFrameCount
    }
}

/// Manages `.vellum` bundle persistence on disk.
/// Layout: `<baseDir>/Artworks/<UUID>.vellum/{manifest.json, layers/<layerId>.png, thumbnail.jpg, timelapse/frame_XXXXX.jpg}`
public final class ProjectStorage {
    public let baseDirectory: URL
    public let artworksDirectory: URL
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.artworksDirectory = baseDirectory.appendingPathComponent("Artworks", isDirectory: true)
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
        try? fileManager.createDirectory(at: artworksDirectory, withIntermediateDirectories: true)
    }

    public func bundleURL(for id: UUID) -> URL {
        artworksDirectory.appendingPathComponent("\(id.uuidString).vellum", isDirectory: true)
    }

    public func layersDirectory(for id: UUID) -> URL {
        bundleURL(for: id).appendingPathComponent("layers", isDirectory: true)
    }

    public func timelapseDirectory(for id: UUID) -> URL {
        bundleURL(for: id).appendingPathComponent("timelapse", isDirectory: true)
    }

    public func layerFileURL(artworkId: UUID, layerId: UUID) -> URL {
        layersDirectory(for: artworkId).appendingPathComponent("\(layerId.uuidString).png")
    }

    public func thumbnailURL(for id: UUID) -> URL {
        bundleURL(for: id).appendingPathComponent("thumbnail.jpg")
    }

    public func createArtwork(
        title: String,
        spec: CanvasSpec,
        backgroundColor: RGBAColor = .white,
        initialLayerName: String = "Layer 1"
    ) throws -> CanvasManifest {
        let manifest = CanvasManifest(
            title: title,
            spec: spec,
            layers: [LayerMetadata(name: initialLayerName)],
            backgroundColor: backgroundColor,
            backgroundVisible: true
        )
        try saveManifest(manifest)
        return manifest
    }

    public func saveManifest(_ manifest: CanvasManifest) throws {
        let dir = bundleURL(for: manifest.id)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: layersDirectory(for: manifest.id), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: timelapseDirectory(for: manifest.id), withIntermediateDirectories: true)
        let data = try encoder.encode(manifest)
        let url = dir.appendingPathComponent("manifest.json")
        try data.write(to: url, options: .atomic)
    }

    public func loadManifest(id: UUID) throws -> CanvasManifest {
        let url = bundleURL(for: id).appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: url)
        return try decoder.decode(CanvasManifest.self, from: data)
    }

    public func saveLayerData(_ data: Data, artworkId: UUID, layerId: UUID) throws {
        let dir = layersDirectory(for: artworkId)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: layerFileURL(artworkId: artworkId, layerId: layerId), options: .atomic)
    }

    public func loadLayerData(artworkId: UUID, layerId: UUID) -> Data? {
        try? Data(contentsOf: layerFileURL(artworkId: artworkId, layerId: layerId))
    }

    public func layerMaskFileURL(artworkId: UUID, layerId: UUID) -> URL {
        layersDirectory(for: artworkId).appendingPathComponent("\(layerId.uuidString)_mask.png")
    }

    public func saveLayerMaskData(_ data: Data, artworkId: UUID, layerId: UUID) throws {
        let dir = layersDirectory(for: artworkId)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: layerMaskFileURL(artworkId: artworkId, layerId: layerId), options: .atomic)
    }

    public func loadLayerMaskData(artworkId: UUID, layerId: UUID) -> Data? {
        try? Data(contentsOf: layerMaskFileURL(artworkId: artworkId, layerId: layerId))
    }

    public func deleteUnusedLayerFiles(artworkId: UUID, activeLayerIds: Set<UUID>) {
        let dir = layersDirectory(for: artworkId)
        guard let urls = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        var keepNames = Set(activeLayerIds.map { "\($0.uuidString).png" })
        for id in activeLayerIds {
            keepNames.insert("\(id.uuidString)_mask.png")
        }
        for url in urls where !keepNames.contains(url.lastPathComponent) {
            try? fileManager.removeItem(at: url)
        }
    }

    public func saveThumbnail(_ jpegData: Data, for id: UUID) throws {
        let dir = bundleURL(for: id)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try jpegData.write(to: thumbnailURL(for: id), options: .atomic)
    }

    public func appendTimelapseFrame(_ jpegData: Data, for id: UUID, index: Int) throws {
        let dir = timelapseDirectory(for: id)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(String(format: "frame_%05d.jpg", index))
        try jpegData.write(to: file, options: .atomic)
    }

    public func timelapseFrameURLs(for id: UUID) -> [URL] {
        let dir = timelapseDirectory(for: id)
        guard let urls = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return []
        }
        return urls
            .filter { $0.pathExtension.lowercased() == "jpg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public func listArtworks() -> [ArtworkDocument] {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: artworksDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        var docs: [ArtworkDocument] = []
        for url in entries where url.pathExtension == "vellum" {
            let manifestURL = url.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? decoder.decode(CanvasManifest.self, from: data) else {
                continue
            }
            docs.append(ArtworkDocument(manifest: manifest, bundleURL: url))
        }
        return docs.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    public func renameArtwork(id: UUID, newTitle: String) throws -> CanvasManifest {
        var manifest = try loadManifest(id: id)
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            manifest.title = trimmed
        }
        manifest.modifiedAt = Date()
        try saveManifest(manifest)
        return manifest
    }

    public func duplicateArtwork(id: UUID) throws -> CanvasManifest {
        let sourceURL = bundleURL(for: id)
        let sourceManifest = try loadManifest(id: id)
        let newID = UUID()
        let destURL = bundleURL(for: newID)
        try fileManager.copyItem(at: sourceURL, to: destURL)

        var newManifest = sourceManifest
        newManifest.id = newID
        newManifest.title = sourceManifest.title + " Copy"
        newManifest.createdAt = Date()
        newManifest.modifiedAt = Date()
        try saveManifest(newManifest)
        return newManifest
    }

    public func deleteArtwork(id: UUID) throws {
        let url = bundleURL(for: id)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }
}

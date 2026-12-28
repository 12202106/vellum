#if canImport(SwiftUI) && canImport(UIKit)
import CoreGraphics
import Foundation
import VellumCore
import SwiftUI
import UIKit

@MainActor
final class GalleryStore: ObservableObject {
    @Published var artworks: [ArtworkDocument] = []
    @Published var isLoading = false
    @Published var activeManifest: CanvasManifest?
    @Published var isSelectionMode = false
    @Published var selectedIds: Set<UUID> = []

    let storage: ProjectStorage

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.storage = ProjectStorage(baseDirectory: docs)
        reload()
        if artworks.isEmpty {
            seedWelcomeArtwork()
        }
    }

    func reload() {
        artworks = storage.listArtworks()
    }

    func openArtwork(_ doc: ArtworkDocument) {
        if let manifest = try? storage.loadManifest(id: doc.id) {
            activeManifest = manifest
        }
    }

    func closeArtwork() {
        activeManifest = nil
        reload()
    }

    func createArtwork(
        title: String,
        spec: CanvasSpec,
        backgroundColor: RGBAColor = .white,
        openImmediately: Bool = true
    ) {
        do {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "Untitled Artwork" : trimmed
            let manifest = try storage.createArtwork(
                title: name,
                spec: spec,
                backgroundColor: backgroundColor
            )
            // Generate initial solid preview thumbnail
            let thumb = renderSolidThumbnail(color: backgroundColor, spec: spec)
            if let jpeg = thumb.jpegData(compressionQuality: 0.85) {
                try? storage.saveThumbnail(jpeg, for: manifest.id)
            }
            reload()
            if openImmediately {
                activeManifest = manifest
            }
        } catch {
            print("[Vellum] Failed to create artwork: \(error)")
        }
    }

    func createArtworkFromImage(_ image: UIImage, title: String = "Imported Photo") {
        let maxSide: CGFloat = 2048
        let iw = max(64, image.size.width * image.scale)
        let ih = max(64, image.size.height * image.scale)
        let scale = min(1.0, maxSide / max(iw, ih))
        let w = max(64, Int((iw * scale).rounded()))
        let h = max(64, Int((ih * scale).rounded()))
        let spec = CanvasSpec(width: w, height: h, dpi: 300)

        do {
            let manifest = try storage.createArtwork(
                title: title,
                spec: spec,
                backgroundColor: .white,
                initialLayerName: "Imported Image"
            )
            if let layer = manifest.layers.first {
                let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
                let fitted = renderer.image { _ in
                    image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                if let png = fitted.pngData() {
                    try storage.saveLayerData(png, artworkId: manifest.id, layerId: layer.id)
                }
                let thumb = resize(fitted, maxDim: 512)
                if let jpeg = thumb.jpegData(compressionQuality: 0.85) {
                    try? storage.saveThumbnail(jpeg, for: manifest.id)
                }
            }
            reload()
            activeManifest = manifest
        } catch {
            print("[Vellum] Failed to import photo: \(error)")
        }
    }

    func duplicateArtwork(_ doc: ArtworkDocument) {
        _ = try? storage.duplicateArtwork(id: doc.id)
        reload()
    }

    func renameArtwork(_ doc: ArtworkDocument, to title: String) {
        _ = try? storage.renameArtwork(id: doc.id, newTitle: title)
        reload()
    }

    func deleteArtwork(_ doc: ArtworkDocument) {
        try? storage.deleteArtwork(id: doc.id)
        selectedIds.remove(doc.id)
        reload()
    }

    func deleteSelected() {
        for id in selectedIds {
            try? storage.deleteArtwork(id: id)
        }
        selectedIds.removeAll()
        isSelectionMode = false
        reload()
    }

    func duplicateSelected() {
        for id in selectedIds {
            _ = try? storage.duplicateArtwork(id: id)
        }
        selectedIds.removeAll()
        isSelectionMode = false
        reload()
    }

    private func seedWelcomeArtwork() {
        let spec = CanvasSpec(width: 1536, height: 1536, dpi: 300)
        let bg = RGBAColor(hex: "#141622")
        let skyLayer = LayerMetadata(name: "Aurora Gradient")
        let ribbonLayer = LayerMetadata(name: "Brushwork")
        let manifest = CanvasManifest(
            title: "Welcome Studio",
            spec: spec,
            layers: [skyLayer, ribbonLayer],
            backgroundColor: bg,
            backgroundVisible: true
        )
        do {
            try storage.saveManifest(manifest)
            let size = CGSize(width: spec.width, height: spec.height)

            // Layer 1: atmospheric radial glow
            let l1 = UIGraphicsImageRenderer(size: size).image { ctx in
                let cg = ctx.cgContext
                let colors = [
                    UIColor(red: 0.24, green: 0.14, blue: 0.56, alpha: 0.85).cgColor,
                    UIColor(red: 0.08, green: 0.45, blue: 0.68, alpha: 0.35).cgColor,
                    UIColor.clear.cgColor,
                ] as CFArray
                if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]) {
                    cg.drawRadialGradient(
                        grad,
                        startCenter: CGPoint(x: size.width * 0.42, y: size.height * 0.36),
                        startRadius: 20,
                        endCenter: CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                        endRadius: size.width * 0.68,
                        options: []
                    )
                }
            }

            // Layer 2: graceful luminous brushstroke ribbon
            let l2 = UIGraphicsImageRenderer(size: size).image { ctx in
                let cg = ctx.cgContext
                cg.setLineCap(.round)
                let steps = 220
                for i in 0..<steps {
                    let t = CGFloat(i) / CGFloat(steps - 1)
                    let ang = -0.35 * .pi + t * 1.85 * .pi
                    let rx: CGFloat = 430 - t * 90
                    let ry: CGFloat = 360 - t * 70
                    let x = size.width * 0.5 + cos(ang) * rx + sin(t * .pi * 2) * 65
                    let y = size.height * 0.5 + sin(ang) * ry - cos(t * .pi) * 35
                    let env = pow(sin(t * .pi), 0.7)
                    let r = 16 + env * 74
                    let col = UIColor(
                        hue: 0.52 + t * 0.40 > 1 ? (0.52 + t * 0.40 - 1) : (0.52 + t * 0.40),
                        saturation: 0.78,
                        brightness: 0.96,
                        alpha: 0.95
                    )
                    cg.setFillColor(col.cgColor)
                    cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
            }

            if let png1 = l1.pngData() {
                try storage.saveLayerData(png1, artworkId: manifest.id, layerId: skyLayer.id)
            }
            if let png2 = l2.pngData() {
                try storage.saveLayerData(png2, artworkId: manifest.id, layerId: ribbonLayer.id)
            }

            let thumb = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512)).image { ctx in
                bg.uiColor.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
                l1.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
                l2.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
            }
            if let jpeg = thumb.jpegData(compressionQuality: 0.88) {
                try storage.saveThumbnail(jpeg, for: manifest.id)
            }
            reload()
        } catch {
            print("[Vellum] Failed to seed welcome artwork: \(error)")
        }
    }

    private func renderSolidThumbnail(color: RGBAColor, spec: CanvasSpec) -> UIImage {
        let maxDim: CGFloat = 512
        let scale = maxDim / CGFloat(max(spec.width, spec.height))
        let size = CGSize(width: max(64, CGFloat(spec.width) * scale), height: max(64, CGFloat(spec.height) * scale))
        return UIGraphicsImageRenderer(size: size).image { ctx in
            color.uiColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func resize(_ image: UIImage, maxDim: CGFloat) -> UIImage {
        let sz = image.size
        let m = max(sz.width, sz.height)
        guard m > maxDim else { return image }
        let s = maxDim / m
        let ns = CGSize(width: max(1, sz.width * s), height: max(1, sz.height * s))
        return UIGraphicsImageRenderer(size: ns).image { _ in
            image.draw(in: CGRect(origin: .zero, size: ns))
        }
    }
}
#endif

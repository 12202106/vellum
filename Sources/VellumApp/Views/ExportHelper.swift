#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit

/// Pure-UIKit photo library picker (zero Photos/PhotosUI/AVFoundation link dependency).
struct PhotoLibraryPicker: UIViewControllerRepresentable {
    let onPicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PhotoLibraryPicker
        init(parent: PhotoLibraryPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage
            parent.dismiss()
            if let image {
                Task { @MainActor in
                    self.parent.onPicked(image)
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Share sheet wrapper exporting PNG, JPEG, or file URLs.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private final class PhotoSaveObserver: NSObject {
    @MainActor private static var retained: [PhotoSaveObserver] = []
    private let completion: @MainActor (Bool) -> Void

    @MainActor
    init(completion: @escaping @MainActor (Bool) -> Void) {
        self.completion = completion
        super.init()
        Self.retained.append(self)
    }

    @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer?) {
        let ok = (error == nil)
        Task { @MainActor in
            self.completion(ok)
            Self.retained.removeAll { $0 === self }
        }
    }
}

enum ExportHelper {
    @MainActor
    static func saveImageToPhotos(_ image: UIImage, completion: @escaping @MainActor (Bool) -> Void) {
        let observer = PhotoSaveObserver(completion: completion)
        UIImageWriteToSavedPhotosAlbum(
            image,
            observer,
            #selector(PhotoSaveObserver.image(_:didFinishSavingWithError:contextInfo:)),
            nil
        )
    }

    static func writeTempFile(data: Data, filename: String) -> URL? {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
#endif

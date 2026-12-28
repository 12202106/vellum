#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var galleryStore: GalleryStore
    @EnvironmentObject private var studioStore: StudioStore

    var body: some View {
        ZStack {
            if let manifest = galleryStore.activeManifest {
                StudioView(onBackToGallery: {
                    studioStore.saveNowIfDirty(galleryStore: galleryStore)
                    withAnimation(.easeInOut(duration: 0.24)) {
                        galleryStore.closeArtwork()
                    }
                })
                .transition(.opacity)
                .onAppear {
                    if studioStore.manifest?.id != manifest.id {
                        studioStore.load(manifest: manifest, storage: galleryStore.storage)
                    }
                }
            } else {
                GalleryView()
                    .transition(.opacity)
            }
        }
        .background(StudioTheme.galleryBackground.ignoresSafeArea())
    }
}
#endif

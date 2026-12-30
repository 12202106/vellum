#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI

@main
struct VellumApp: App {
    @StateObject private var galleryStore = GalleryStore()
    @StateObject private var studioStore = StudioStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(galleryStore)
                .environmentObject(studioStore)
                .preferredColorScheme(StudioTheme.preferredColorScheme(studioStore.preferences.appearance))
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background || newPhase == .inactive {
                        studioStore.saveNowIfDirty(galleryStore: galleryStore)
                    }
                }
        }
    }
}
#else
@main
enum VellumLinuxStub {
    static func main() {}
}
#endif

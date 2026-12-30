#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI
import UIKit

/// Floating draggable & resizable Reference Companion PiP window (Canvas overview / Photo reference with tap-to-eyedrop).
struct ReferenceWindowView: View {
    @EnvironmentObject private var store: StudioStore
    @State private var mode: Int = 0 // 0 = Canvas, 1 = Image
    @State private var offset: CGSize = CGSize(width: -90, height: -120)
    @State private var dragStartOffset: CGSize = .zero
    @State private var windowSize: CGSize = CGSize(width: 170, height: 190)
    @State private var resizeStartSize: CGSize = .zero
    @State private var showPhotoPicker = false
    @State private var sampledFlash: RGBAColor?

    private var isZH: Bool { store.isZH }

    var body: some View {
        VStack(spacing: 0) {
            // Draggable header bar
            HStack(spacing: 6) {
                Button {
                    mode = 0
                    store.refreshReferenceThumbnailIfOpen()
                } label: {
                    Text(L10n.t("画布", "Canvas", isZH: isZH))
                        .font(.system(size: 10, weight: mode == 0 ? .bold : .medium))
                        .foregroundColor(mode == 0 ? StudioTheme.accent : StudioTheme.textSecondary)
                }
                Button {
                    mode = 1
                } label: {
                    Text(L10n.t("照片", "Image", isZH: isZH))
                        .font(.system(size: 10, weight: mode == 1 ? .bold : .medium))
                        .foregroundColor(mode == 1 ? StudioTheme.accent : StudioTheme.textSecondary)
                }
                Spacer()
                Button {
                    store.isShowingReferenceWindow = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(StudioTheme.textSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(StudioTheme.railSurface)
            .gesture(
                DragGesture()
                    .onChanged { g in
                        if dragStartOffset == .zero { dragStartOffset = offset }
                        offset = CGSize(width: dragStartOffset.width + g.translation.width,
                                        height: dragStartOffset.height + g.translation.height)
                    }
                    .onEnded { _ in dragStartOffset = .zero }
            )

            // Content body
            ZStack(alignment: .bottomTrailing) {
                if mode == 0 {
                    if let img = store.referenceCanvasThumbnail {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(6)
                    } else {
                        Text(L10n.t("画布预览", "Canvas", isZH: isZH))
                            .font(.caption)
                            .foregroundColor(StudioTheme.textSecondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    if let photo = store.referencePhoto {
                        GeometryReader { geo in
                            Image(uiImage: photo)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .contentShape(Rectangle())
                                .onTapGesture { loc in
                                    let norm = CGPoint(x: max(0, min(1, loc.x / max(1, geo.size.width))),
                                                       y: max(0, min(1, loc.y / max(1, geo.size.height))))
                                    let color = MetalCanvasEngine.sampleImageColor(in: photo, normalizedPoint: norm)
                                    store.selectColor(color, pushRecent: true)
                                    sampledFlash = color
                                    Haptics.light(store.preferences.hapticsEnabled)
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 700_000_000)
                                        sampledFlash = nil
                                    }
                                }
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.title2)
                                .foregroundColor(StudioTheme.textSecondary)
                            Button(L10n.t("导入参考图", "Import Image", isZH: isZH)) {
                                showPhotoPicker = true
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundColor(StudioTheme.accent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                if let flash = sampledFlash {
                    Circle()
                        .fill(flash.swiftUIColor)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .allowsHitTesting(false)
                }

                // Corner resize grip
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(StudioTheme.textSecondary)
                    .padding(6)
                    .gesture(
                        DragGesture()
                            .onChanged { g in
                                if resizeStartSize == .zero { resizeStartSize = windowSize }
                                windowSize = CGSize(
                                    width: max(130, min(320, resizeStartSize.width + g.translation.width)),
                                    height: max(130, min(360, resizeStartSize.height + g.translation.height))
                                )
                            }
                            .onEnded { _ in resizeStartSize = .zero }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(StudioTheme.panelSurface.opacity(0.5))
        }
        .frame(width: windowSize.width, height: windowSize.height)
        .studioGlassRoundedRect(cornerRadius: 16)
        .offset(offset)
        .onAppear { store.refreshReferenceThumbnailIfOpen() }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoLibraryPicker { img in
                store.referencePhoto = img
            }
        }
    }
}
#endif

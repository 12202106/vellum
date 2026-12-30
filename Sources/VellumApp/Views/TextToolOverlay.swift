#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

/// Interactive Text Tool overlay with draggable canvas preview, font family, size, tracking,
/// bold/italic/align/outline/shadow, and full-res rasterization to a new layer.
struct TextToolOverlay: View {
    @EnvironmentObject private var store: StudioStore
    let viewSize: CGSize
    @State private var dragStartNorm: CGPoint?

    private var isZH: Bool { store.isZH }

    var body: some View {
        ZStack {
            // Live draggable text preview over canvas
            let screenPt = store.viewportTransform.viewPoint(
                from: CGPoint(x: CGFloat(store.textConfig.normX) * CGFloat(store.spec.width),
                              y: CGFloat(store.textConfig.normY) * CGFloat(store.spec.height)),
                viewSize: viewSize,
                canvasSize: CGSize(width: store.spec.width, height: store.spec.height)
            )
            let previewFontSize = max(14, CGFloat(store.textConfig.fontSize) * store.viewportTransform.zoomScale)

            Text(store.textConfig.text.isEmpty ? " " : store.textConfig.text)
                .font(Font(MetalCanvasEngine.makeUIFont(config: store.textConfig).withSize(previewFontSize)))
                .tracking(CGFloat(store.textConfig.tracking) * store.viewportTransform.zoomScale)
                .multilineTextAlignment(swiftUIAlign)
                .foregroundColor(store.currentColor.swiftUIColor)
                .shadow(color: store.textConfig.hasShadow ? .black.opacity(0.6) : .clear, radius: 6, x: 2, y: 3)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(StudioTheme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                )
                .position(screenPt)
                .gesture(
                    DragGesture()
                        .onChanged { g in
                            if dragStartNorm == nil {
                                dragStartNorm = CGPoint(x: CGFloat(store.textConfig.normX), y: CGFloat(store.textConfig.normY))
                            }
                            guard let start = dragStartNorm else { return }
                            let canvasW = max(1, CGFloat(store.spec.width) * store.viewportTransform.zoomScale)
                            let canvasH = max(1, CGFloat(store.spec.height) * store.viewportTransform.zoomScale)
                            store.textConfig.normX = Float(max(0.05, min(0.95, start.x + g.translation.width / canvasW)))
                            store.textConfig.normY = Float(max(0.05, min(0.95, start.y + g.translation.height / canvasH)))
                        }
                        .onEnded { _ in dragStartNorm = nil }
                )

            // Bottom editor card
            VStack {
                Spacer()
                VStack(spacing: 10) {
                    HStack {
                        Text(L10n.t("添加文字（可拖拽位置）", "Add Text (Drag to Place)", isZH: isZH))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(StudioTheme.textPrimary)
                        Spacer()
                        Button(L10n.t("取消", "Cancel", isZH: isZH)) {
                            store.activePopover = .none
                        }
                        .font(.subheadline)
                        .foregroundColor(StudioTheme.textSecondary)
                        Button(L10n.t("栅格化添加", "Apply", isZH: isZH)) {
                            store.commitTextLayer()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(StudioTheme.accent)
                    }

                    TextField(L10n.t("输入文字...", "Type text...", isZH: isZH), text: $store.textConfig.text)
                        .textFieldStyle(.roundedBorder)

                    // Font family chips + style toggles
                    HStack(spacing: 6) {
                        ForEach(TextFontFamily.allCases, id: \.self) { fam in
                            Button {
                                store.textConfig.fontFamily = fam
                            } label: {
                                Text(fam.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(store.textConfig.fontFamily == fam ? .white : StudioTheme.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(store.textConfig.fontFamily == fam ? StudioTheme.accent : StudioTheme.elevatedSurface)
                                    .clipShape(Capsule())
                            }
                        }
                        Spacer()
                        styleBtn("bold", active: store.textConfig.isBold) { store.textConfig.isBold.toggle() }
                        styleBtn("italic", active: store.textConfig.isItalic) { store.textConfig.isItalic.toggle() }
                        styleBtn("text.aligncenter", active: false) {
                            let next = (store.textConfig.alignment.rawValue + 1) % 3
                            store.textConfig.alignment = TextHorizontalAlign(rawValue: next) ?? .center
                        }
                        styleBtn("square.dashed", active: store.textConfig.hasOutline) { store.textConfig.hasOutline.toggle() }
                        styleBtn("shadow", active: store.textConfig.hasShadow) { store.textConfig.hasShadow.toggle() }
                    }

                    HStack(spacing: 12) {
                        VStack(spacing: 2) {
                            Text("\(L10n.t("字号", "Size", isZH: isZH)) \(Int(store.textConfig.fontSize))")
                                .font(.caption2).foregroundColor(StudioTheme.textSecondary)
                            Slider(value: Binding(get: { Double(store.textConfig.fontSize) }, set: { store.textConfig.fontSize = Float($0) }), in: 24...360)
                                .tint(StudioTheme.accent)
                        }
                        VStack(spacing: 2) {
                            Text("\(L10n.t("字距", "Track", isZH: isZH)) \(Int(store.textConfig.tracking))")
                                .font(.caption2).foregroundColor(StudioTheme.textSecondary)
                            Slider(value: Binding(get: { Double(store.textConfig.tracking) }, set: { store.textConfig.tracking = Float($0) }), in: -8...36)
                                .tint(StudioTheme.accent)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: 460)
                .studioGlassRoundedRect(cornerRadius: 20)
                .padding(.horizontal, 14)
                .padding(.bottom, 22)
            }
        }
    }

    private var swiftUIAlign: TextAlignment {
        switch store.textConfig.alignment {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func styleBtn(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundColor(active ? .white : StudioTheme.textPrimary)
                .frame(width: 28, height: 28)
                .background(active ? StudioTheme.accent : StudioTheme.elevatedSurface)
                .clipShape(Circle())
        }
    }
}
#endif

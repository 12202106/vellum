#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI
import UIKit

enum StudioTheme {
    static let galleryBackground = Color(red: 0.06, green: 0.06, blue: 0.075)
    static let canvasBackdrop = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let panelSurface = Color(red: 0.13, green: 0.13, blue: 0.16)
    static let cardSurface = Color(red: 0.17, green: 0.17, blue: 0.21)
    static let elevatedSurface = Color(red: 0.22, green: 0.22, blue: 0.27)
    static let accent = Color(red: 0.04, green: 0.52, blue: 1.0)
    static let subtleBorder = Color.white.opacity(0.11)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.64)
}

extension RGBAColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    var uiColor: UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    static func from(uiColor: UIColor) -> RGBAColor {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return RGBAColor(r: Float(r), g: Float(g), b: Float(b), a: Float(a))
        }
        var white: CGFloat = 0
        if uiColor.getWhite(&white, alpha: &a) {
            return RGBAColor(r: Float(white), g: Float(white), b: Float(white), a: Float(a))
        }
        return .black
    }
}

enum Haptics {
    @MainActor static func light(_ enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor static func medium(_ enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor static func success(_ enabled: Bool) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor static func selection(_ enabled: Bool) {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// Groups nearby iOS 26 Liquid Glass controls; no-op on iOS 16-18.
struct StudioGlassGroup<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func studioGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: Capsule())
        } else {
            self
                .background((tint ?? StudioTheme.panelSurface).opacity(0.88))
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(StudioTheme.subtleBorder, lineWidth: 0.75))
        }
    }

    @ViewBuilder
    func studioGlassCircle(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: Circle())
        } else {
            self
                .background((tint ?? StudioTheme.panelSurface).opacity(0.88))
                .background(.ultraThinMaterial)
                .clipShape(Circle())
                .overlay(Circle().stroke(StudioTheme.subtleBorder, lineWidth: 0.75))
        }
    }

    @ViewBuilder
    func studioGlassRoundedRect(cornerRadius: CGFloat = 18, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(
                Self.makeGlass(tint: tint, interactive: interactive),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            self
                .background((tint ?? StudioTheme.panelSurface).opacity(0.94))
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(StudioTheme.subtleBorder, lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
        }
    }

    @available(iOS 26.0, *)
    private static func makeGlass(tint: Color?, interactive: Bool) -> Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}
#endif

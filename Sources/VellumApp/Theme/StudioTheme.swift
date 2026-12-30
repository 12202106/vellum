#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit
import VellumCore

enum StudioTheme {
    // Adaptive dynamic colors matching Procreate Dark & Light Interface
    static let galleryBackground = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.06, green: 0.06, blue: 0.075, alpha: 1.0)
            : UIColor(red: 0.945, green: 0.945, blue: 0.96, alpha: 1.0)
    })

    static let canvasBackdrop = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1.0)
            : UIColor(red: 0.89, green: 0.89, blue: 0.915, alpha: 1.0)
    })

    static let panelSurface = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.13, green: 0.13, blue: 0.16, alpha: 1.0)
            : UIColor(red: 0.965, green: 0.965, blue: 0.978, alpha: 1.0)
    })

    static let cardSurface = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.175, green: 0.175, blue: 0.21, alpha: 1.0)
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92)
    })

    static let elevatedSurface = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.23, green: 0.23, blue: 0.28, alpha: 1.0)
            : UIColor(red: 0.91, green: 0.915, blue: 0.94, alpha: 1.0)
    })

    static let railSurface = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 0.0, alpha: 0.24)
            : UIColor(white: 0.0, alpha: 0.045)
    })

    static let accent = Color(red: 0.04, green: 0.52, blue: 1.0)

    static let subtleBorder = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.12)
            : UIColor(white: 0.0, alpha: 0.10)
    })

    static let textPrimary = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 0.98, alpha: 1.0)
            : UIColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1.0)
    })

    static let textSecondary = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.62)
            : UIColor(red: 0.10, green: 0.10, blue: 0.14, alpha: 0.56)
    })

    static let shadowColor = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 0.0, alpha: 0.48)
            : UIColor(white: 0.0, alpha: 0.16)
    })

    static let chromeTint = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.13, green: 0.13, blue: 0.16, alpha: 0.72)
            : UIColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 0.78)
    })

    static func preferredColorScheme(_ pref: InterfaceAppearance) -> ColorScheme? {
        switch pref {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    static func isDarkResolved(for pref: InterfaceAppearance, systemScheme: ColorScheme) -> Bool {
        switch pref {
        case .dark: return true
        case .light: return false
        case .system: return systemScheme == .dark
        }
    }

    static func canvasBackdropSIMD(isDark: Bool) -> SIMD4<Float> {
        isDark
            ? SIMD4<Float>(0.11, 0.11, 0.13, 1.0)
            : SIMD4<Float>(0.89, 0.89, 0.915, 1.0)
    }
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
                .background(tint ?? StudioTheme.chromeTint)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(StudioTheme.subtleBorder, lineWidth: 0.75))
                .shadow(color: StudioTheme.shadowColor.opacity(0.6), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func studioGlassCircle(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: Circle())
        } else {
            self
                .background(tint ?? StudioTheme.chromeTint)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
                .overlay(Circle().stroke(StudioTheme.subtleBorder, lineWidth: 0.75))
                .shadow(color: StudioTheme.shadowColor.opacity(0.6), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func studioGlassRoundedRect(cornerRadius: CGFloat = 20, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(
                Self.makeGlass(tint: tint, interactive: interactive),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            self
                .background(tint ?? StudioTheme.panelSurface.opacity(0.95))
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(StudioTheme.subtleBorder, lineWidth: 0.85)
                )
                .shadow(color: StudioTheme.shadowColor, radius: 22, y: 10)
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

#if canImport(SwiftUI) && canImport(UIKit)
import VellumCore
import SwiftUI

/// Procreate-style 6-slot radial hexagonal QuickMenu.
struct QuickMenuView: View {
    @EnvironmentObject private var store: StudioStore
    private var isZH: Bool { store.isZH }

    var body: some View {
        ZStack {
            // Subtle dim backdrop dismissing QuickMenu
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.activePopover = .none
                    }
                }

            ZStack {
                // Center dismiss hub
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.activePopover = .none
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3.weight(.bold))
                        .foregroundColor(StudioTheme.textPrimary)
                        .frame(width: 50, height: 50)
                        .studioGlassCircle()
                }

                // 6 Radial Slots
                ForEach(Array(QuickMenuAction.allCases.enumerated()), id: \.offset) { idx, action in
                    let angle = (Double(idx) / 6.0) * 2.0 * .pi - .pi * 0.5
                    let radius: CGFloat = 108
                    Button {
                        store.performQuickMenuAction(action)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: action.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(StudioTheme.textPrimary)
                            Text(action.title(isZH: isZH))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(StudioTheme.textPrimary.opacity(0.92))
                                .lineLimit(1)
                        }
                        .frame(width: 82, height: 58)
                        .studioGlassRoundedRect(cornerRadius: 16)
                    }
                    .offset(x: cos(angle) * radius, y: sin(angle) * radius)
                }
            }
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        }
    }
}
#endif

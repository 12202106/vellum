#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit

struct TimelapsePlayerView: View {
    let frameURLs: [URL]
    let isZH: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var index: Int = 0
    @State private var isPlaying: Bool = true
    @State private var speed: Double = 1.0
    @State private var timer: Timer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer()
                if frameURLs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "film")
                            .font(.system(size: 48))
                            .foregroundColor(StudioTheme.textSecondary)
                        Text(L10n.t("暂无缩时记录，继续绘画即可自动捕获。", "No time-lapse frames yet. Keep painting to record.", isZH: isZH))
                            .font(.subheadline)
                            .foregroundColor(StudioTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    if let data = try? Data(contentsOf: frameURLs[min(index, frameURLs.count - 1)]),
                       let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(color: .black.opacity(0.6), radius: 20)
                            .padding(.horizontal, 20)
                    }
                }
                Spacer()

                if !frameURLs.isEmpty {
                    VStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { Double(index) },
                                set: { index = Int($0.rounded()) }
                            ),
                            in: 0...Double(max(1, frameURLs.count - 1))
                        )
                        .tint(StudioTheme.accent)

                        HStack(spacing: 24) {
                            Button {
                                isPlaying.toggle()
                                restartTimer()
                            } label: {
                                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 40))
                                    .foregroundColor(.white)
                            }

                            Picker("Speed", selection: $speed) {
                                Text("1×").tag(1.0)
                                Text("2×").tag(2.0)
                                Text("4×").tag(4.0)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 140)
                            .onChange(of: speed) { _ in restartTimer() }

                            Text("\(index + 1)/\(frameURLs.count)")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(StudioTheme.textSecondary)
                        }
                    }
                    .padding(16)
                    .studioGlassRoundedRect(cornerRadius: 20)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
            .background(StudioTheme.galleryBackground.ignoresSafeArea())
            .navigationTitle(L10n.t("缩时回放", "Time-Lapse Replay", isZH: isZH))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("完成", "Done", isZH: isZH)) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { restartTimer() }
        .onDisappear { timer?.invalidate(); timer = nil }
    }

    private func restartTimer() {
        timer?.invalidate()
        guard isPlaying, frameURLs.count > 1 else { return }
        let interval = max(0.04, 0.22 / speed)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in
                index = (index + 1) % frameURLs.count
            }
        }
    }
}
#endif

#if os(iOS)
import SwiftUI

/// 切换音质：当前平台官方提供的音质档位。点一行就从当前位置
/// 切到该档位，只切官方音源，不碰第三方音源。
struct PlaybackSourcePicker: View {
    let track: Track

    @ObservedObject private var player = PlayerService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var officialTiers: [(quality: AudioQuality, servedQuality: AudioQuality)]?

    var body: some View {
        NavigationStack {
            List {
                Section("官方音源") {
                    if let officialTiers {
                        if officialTiers.isEmpty {
                            Text("当前平台没有官方音源。")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(officialTiers, id: \.quality) { tier in
                            Button {
                                choose(.official(tier.quality))
                            } label: {
                                HStack {
                                    Text(tier.servedQuality.displayName)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isCurrentOfficial(tier.quality) {
                                        badge("当前")
                                    }
                                }
                            }
                            .disabled(player.isSwitchingAudioQuality)
                        }
                    } else {
                        HStack {
                            ProgressView()
                            Text("正在探测官方音源…")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                if player.isSwitchingAudioQuality {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在切换音源…")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("切换音质")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                officialTiers = await probeOfficial()
            }
        }
        .sheetWallpaperBackground()
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.caption)
            .foregroundStyle(Theme.accentText)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Theme.accent.opacity(0.12), in: Capsule())
    }

    private func isCurrentOfficial(_ quality: AudioQuality) -> Bool {
        player.servedQuality == quality.rawValue
    }

    private func choose(_ choice: PlaybackSourceChoice) {
        guard player.currentTrack?.id == track.id else {
            dismiss()
            return
        }
        Task {
            if await player.switchSource(to: choice) { dismiss() }
        }
    }

    /// Every tier the track's own platform actually serves, highest
    /// first. The probe asks for the tier and takes only what the
    /// server returns — a tier that refuses simply is not offered.
    private func probeOfficial() async -> [(quality: AudioQuality, servedQuality: AudioQuality)] {
        await withTaskGroup(of: (AudioQuality, AudioQuality)?.self) { group in
            for quality in AudioQuality.allCases {
                group.addTask {
                    guard let stream = await PlayerService.officialStreamURL(track: track, quality: quality) else { return nil }
                    return (quality, stream.servedQuality ?? quality)
                }
            }
            var found: [(AudioQuality, AudioQuality)] = []
            for await item in group {
                if let item { found.append(item) }
            }
            return found.sorted { $0.0.rank > $1.0.rank }
        }
    }
}
#endif

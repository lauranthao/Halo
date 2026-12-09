#if os(iOS)
import SwiftUI

/// Song recognition page (microphone path).
///
/// Presented from the search page toolbar (waveform button). The store
/// does the work; this view only renders its phase. The result card
/// shows the afp match (title / artist / artwork); 播放 plays the
/// same song from HAo's catalog — the match already IS an HAo track,
/// so the button is there whenever a match is shown, and the
/// "曲库里暂时没有这首歌" line is only a defensive fallback.
struct SongRecognitionView: View {
    @StateObject private var store = SongRecognitionStore()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: Theme.Spacing.group)
            content
            Spacer(minLength: Theme.Spacing.group)
            actions
        }
        .padding(.horizontal, Theme.Layout.contentInset)
        .padding(.top, Theme.Layout.pageTopPadding)
        .padding(.bottom, Theme.Spacing.group)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Sheets had no wallpaper at all (2026-12-06 sheet-wallpaper
        // leg): the layer lives only on tab roots and pushed pages.
        .sheetWallpaperBackground()
        // Listening and then closing the sheet used to release the
        // store with a running AVAudioEngine + installed tap (2026-12-06
        // crash). Stop on disappear; cancel() is a no-op when idle or
        // when a result is already out, so finished results survive.
        .onDisappear { store.cancel() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("听歌识曲")
                .font(Theme.Typography.pageTitle)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .compatGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle:
            VStack(spacing: Theme.Spacing.group) {
                startButton
                Text("把手机靠近正在播放音乐的音源")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        case .requestingPermission:
            VStack(spacing: Theme.Spacing.group) {
                ProgressView()
                Text("正在请求麦克风权限…")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
        case .listening(let seconds):
            VStack(spacing: Theme.Spacing.group) {
                WaveformAnimation()
                Text("正在聆听… \(seconds)秒")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .matching:
            VStack(spacing: Theme.Spacing.group) {
                WaveformAnimation()
                Text("正在识别…")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
        case .matched:
            resultCard
        case .noMatch:
            VStack(spacing: Theme.Spacing.component) {
                Image(systemName: "waveform.slash")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("没有识别到这首歌")
                    .font(Theme.Typography.cardTitle)
                Text("换个更清楚的片段再试一次，或把手机靠近音源。")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        case .failed(let message, _):
            VStack(spacing: Theme.Spacing.component) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text(message)
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var startButton: some View {
        Button { store.start() } label: {
            ZStack {
                Circle()
                    .fill(Theme.accentText.opacity(0.12))
                    .frame(width: 120, height: 120)
                Image(systemName: "waveform")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("开始听歌识曲")
    }

    private var resultCard: some View {
        VStack(spacing: Theme.Spacing.group) {
            if let track = store.haoTrack {
                HStack(spacing: Theme.Spacing.component) {
                    AsyncImage(url: URL(string: track.album.picUrl ?? "")) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color.primary.opacity(0.08)
                        }
                    }
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text(track.name.isEmpty ? String(localized: "未知歌曲") : track.name)
                            .font(Theme.Typography.trackTitle)
                            .lineLimit(2)
                        Text(track.artistNames)
                            .font(Theme.Typography.artistName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(Theme.Spacing.component)
                .compatGlass(in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
            } else {
                Text("曲库里暂时没有这首歌")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch store.phase {
        case .idle:
            EmptyView()
        case .listening, .matching, .requestingPermission:
            Button("取消") { store.cancel() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        case .matched:
            VStack(spacing: Theme.Spacing.component) {
                if store.haoTrack != nil {
                    DetailPlayButton { store.playMatched() }
                }
                Button("再听一次") { store.reset(); store.start() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        case .noMatch:
            Button("再试一次") { store.reset(); store.start() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        case .failed(_, let opensSettings):
            VStack(spacing: Theme.Spacing.component) {
                if opensSettings {
                    Button("打开设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                Button("再试一次") { store.reset(); store.start() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
    }
}

/// Seven bars rising and falling out of phase — the listening
/// indicator. Pure shape + Theme accent, no image asset.
private struct WaveformAnimation: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05)) { timeline in
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.accentText)
                        .frame(width: 6, height: barHeight(index: index, date: timeline.date))
                }
            }
            .frame(height: 64)
        }
    }

    private func barHeight(index: Int, date: Date) -> CGFloat {
        let t = date.timeIntervalSinceReferenceDate
        let wave = sin(t * 4 + Double(index) * 0.9)
        return 16 + CGFloat((wave + 1) / 2) * 48
    }
}
#endif

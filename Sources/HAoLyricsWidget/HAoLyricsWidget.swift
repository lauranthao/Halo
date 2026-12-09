import ActivityKit
import SwiftUI
import WidgetKit

/// Lyrics Live Activity widget.
///
/// The widget extension target (HAoLyricsWidget, iOS 16.1+). It shares
/// only `HAoLyricsActivityAttributes.swift` with the app — no Theme,
/// no SettingsManager, no PlayerService here, so the UI is system
/// colors and standard type roles only.
///
/// Lock screen shows the cover, song, current lyric line and
/// progress; the Dynamic Island shows the line in the expanded
/// center, the next line under the title, the cover leading, and the
/// current line split across the two compact slots (2026-12-06, chen:
/// 灵动岛不显示歌词 — compact showed only icons before). No buttons:
/// Live Activity controls need AppIntents, which this leg does not
/// add — playback stays in the app and the lock screen.
@main
struct HAoLyricsWidgetBundle: WidgetBundle {
    var body: some Widget {
        HAoLyricsActivityWidget()
    }
}

@available(iOS 16.1, *)
struct HAoLyricsActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HAoLyricsActivityAttributes.self) { context in
            lockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    islandCover(context: context)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.lyricLine)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Text(context.state.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let nextLyric = context.state.nextLyric, !nextLyric.isEmpty {
                            Text(nextLyric)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        if context.state.duration > 0 {
                            ProgressView(value: context.state.progress,
                                         total: context.state.duration)
                        }
                    }
                }
            } compactLeading: {
                if context.state.compactText.isEmpty {
                    Image(systemName: "music.note")
                        .font(.caption)
                } else {
                    Text(compactParts(context: context).leading)
                        .font(.system(size: LyricsLiveActivityCompactLayout.textPointSize, weight: .semibold))
                        .lineLimit(1)
                }
            } compactTrailing: {
                if context.state.compactText.isEmpty {
                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption)
                } else {
                    Text(compactParts(context: context).trailing)
                        .font(.system(size: LyricsLiveActivityCompactLayout.textPointSize, weight: .semibold))
                        .lineLimit(1)
                }
            } minimal: {
                Image(systemName: "music.note")
                    .font(.caption)
            }
        }
    }

    /// The compact island's two lyric parts: the current line (or the
    /// song title when there is no lyric) split across the leading and
    /// trailing slots by measured width.
    private func compactParts(context: ActivityViewContext<HAoLyricsActivityAttributes>) -> (leading: String, trailing: String) {
        LyricsLiveActivityCompactLayout.visibleParts(
            text: context.state.compactText,
            pointSize: LyricsLiveActivityCompactLayout.textPointSize,
            scrollOffset: context.state.compactScrollOffset)
    }

    @ViewBuilder
    private func lockScreenView(context: ActivityViewContext<HAoLyricsActivityAttributes>) -> some View {
        HStack(spacing: 12) {
            islandCover(context: context)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(context.state.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(context.state.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !context.state.lyricLine.isEmpty {
                    Text(context.state.lyricLine)
                        .font(.body)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                }
                if context.state.duration > 0 {
                    ProgressView(value: context.state.progress,
                                 total: context.state.duration)
                }
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private func islandCover(context: ActivityViewContext<HAoLyricsActivityAttributes>) -> some View {
        if let data = context.state.artworkData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.secondary.opacity(0.2))
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

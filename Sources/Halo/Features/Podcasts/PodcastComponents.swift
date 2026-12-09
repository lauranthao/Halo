import SwiftUI

// MARK: - Podcast shared rows
//
// Built from the app's own pieces only: CoverCardBody for cards,
// CachedAsyncImage for artwork, Theme tokens for every size and font.
// No purple anywhere; the accent is the app-wide Theme.accent.

// MARK: Explore entry row

/// The podcast entry on the 精选 page (NetEase only): one row, no extra
/// fetch — the home page behind it carries the content.
struct PodcastExploreEntryRow: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.component) {
            Image(systemName: "mic.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.micro) {
                Text("播客")
                    .font(Theme.Typography.cardTitle)
                Text("精选电台 · 订阅收听")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(Theme.Spacing.component)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.detail, style: .continuous))
        .contentShape(.rect)
    }
}

// MARK: List rows

/// One podcast in a vertical list (category page, search results).
struct PodcastListRow: View {
    let podcast: Podcast

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: podcast.artworkURL, animated: false)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(podcast.name)
                    .font(Theme.Typography.cardTitle)
                    .lineLimit(2)
                if let subtitle = podcast.subtitle {
                    Text(subtitle)
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !metaText.isEmpty {
                    Text(metaText)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .contentShape(.rect)
    }

    private var metaText: String {
        var parts: [String] = []
        if podcast.programCount > 0 {
            parts.append(String(localized: "共 \(podcast.programCount) 期"))
        }
        if podcast.subscriberCount > 0 {
            parts.append(String(localized: "订阅 \(Formatters.playCount(podcast.subscriberCount))"))
        }
        return parts.joined(separator: " · ")
    }
}

/// One episode in a podcast's program list: the label navigates to the
/// episode page, the trailing button plays (or pauses) it in place.
struct PodcastProgramRow: View {
    let program: PodcastProgram
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            NavigationLink(value: Destination.podcastProgram(program)) {
                PodcastProgramRowLabel(program: program)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onPlay) {
                Image(systemName: isCurrent && isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 36, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(program.playbackTrack == nil)
            .accessibilityLabel(isCurrent && isPlaying ? "暂停节目" : "播放节目")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PodcastProgramRowLabel: View {
    let program: PodcastProgram

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: program.artworkURL, animated: false)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(program.name)
                    .font(Theme.Typography.trackTitle)
                    .lineLimit(2)
                HStack(spacing: Theme.Spacing.small) {
                    if let createTime = program.createTime {
                        Text(Formatters.date(fromMS: Int(createTime)))
                    }
                    if program.durationMS > 0 {
                        Text(PodcastFormatting.durationText(milliseconds: program.durationMS))
                    }
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                if program.listenerCount > 0 {
                    Text(String(localized: "播放 \(Formatters.playCount(program.listenerCount))"))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .contentShape(.rect)
    }
}

// MARK: Category tile

/// One category tile on the podcast home (artwork + name).
struct PodcastCategoryTile: View {
    let category: PodcastCategory

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: category.artworkURL, animated: false)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            Text(category.name)
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.control)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.detail, style: .continuous))
        .contentShape(.rect)
    }
}

// MARK: Search field

/// The in-page filter/search field (same shape as the artist page's
/// "搜索全部歌曲" field).
struct PodcastSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .font(Theme.Typography.body)
                .disableAutocorrection(true)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, Theme.Spacing.component)
        .padding(.vertical, Theme.Spacing.control)
        .background(.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
    }
}

// MARK: Pagination footer

/// "Loading more" spinner, or the error with a retry button, at the end
/// of a paged list.
struct PodcastPaginationFooter: View {
    let isLoading: Bool
    let failureMessage: String?
    let onRetry: () -> Void
    let onLoadMore: () async -> Void

    var body: some View {
        if let failureMessage {
            VStack(spacing: Theme.Spacing.small) {
                Text(failureMessage)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试", action: onRetry)
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.component)
        } else {
            HStack(spacing: Theme.Spacing.small) {
                ProgressView()
                Text("加载更多")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.component)
            .task {
                await onLoadMore()
            }
        }
    }
}

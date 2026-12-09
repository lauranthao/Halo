import SwiftUI
import Combine

/// The paged player: the now-playing page is one of
/// three swipeable pages — the artwork, the lyrics, the queue. The
/// immersive layout (the default player) derives this from its two
/// booleans (`showLyricsOnMobile` / `showQueueOnMobile`); the page is
/// the single value the selector and the swipe gesture share.
enum NowPlayingPage: String, CaseIterable {
    case artwork
    case lyrics
    case queue
}

#if os(iOS)
/// The page selector (`NowPlayingPageSelector`): a 50pt row —
/// lyrics button, floating-lyrics button, queue button — with the
/// selected page's button filled white. Tapping the selected page's
/// button returns to the artwork. The middle button is not a page: it
/// toggles the floating (PiP) lyrics overlay, and reads active while
/// it is on.
struct NowPlayingPageSelector: View {
    @Binding var page: NowPlayingPage
    @ObservedObject private var floatingLyrics = FloatingLyricsController.shared

    var body: some View {
        HStack {
            pageButton(
                page: .lyrics,
                systemImage: "quote.bubble",
                accessibilityLabel: "歌词"
            )

            Spacer()

            Button {
                FloatingLyricsController.shared.toggle()
            } label: {
                Image(systemName: floatingLyrics.isActive ? "pip.fill" : "pip")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(
                        floatingLyrics.isActive
                            ? .black.opacity(0.68)
                            : .white.opacity(0.72)
                    )
                    .background(
                        .white.opacity(floatingLyrics.isActive ? 0.68 : 0),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(floatingLyrics.isActive ? "关闭悬浮窗歌词" : "悬浮窗歌词")
            .accessibilityAddTraits(floatingLyrics.isActive ? .isSelected : [])

            Spacer()

            pageButton(
                page: .queue,
                systemImage: "list.bullet",
                accessibilityLabel: "播放队列"
            )
        }
        .padding(.horizontal, 32)
        .frame(height: 50)
    }

    private func pageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String
    ) -> some View {
        let isSelected = page == destination

        return Button {
            // Tapping the selected page's button returns to the artwork,
            // like the page selector's.
            page = isSelected ? .artwork : destination
        } label: {
            Image(systemName: systemImage)
                .symbolVariant(isSelected ? .fill : .none)
                .font(.title3)
                .frame(width: 44, height: 44)
                .foregroundStyle(
                    isSelected
                        ? .black.opacity(0.68)
                        : .white.opacity(0.72)
                )
                .background(
                    .white.opacity(isSelected ? 0.68 : 0),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The lyrics utility row (`NowPlayingLyricsUtilityControls`): the
/// 62pt row above the core controls, shown only on the lyrics page and
/// only when the lyrics actually carry translations or readings. Two
/// toggles — translation and reading (romaji) — both ride the settings
/// the lyrics lists already read.
struct NowPlayingLyricsUtilityControls: View {
    let hasTranslations: Bool
    let hasRomanizations: Bool

    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        HStack {
            if hasTranslations || hasRomanizations {
                if hasTranslations {
                    utilityButton(
                        title: "翻译",
                        isActive: settings.showLyricsTranslation
                    ) {
                        settings.showLyricsTranslation.toggle()
                    }
                }
                if hasRomanizations {
                    utilityButton(
                        title: "读音",
                        isActive: settings.lyricsAnnotation != .off
                    ) {
                        // Off ↔ romaji; furigana is picked in settings
                        // and tapping here turns it off.
                        settings.lyricsAnnotation =
                            settings.lyricsAnnotation == .off ? .romaji : .off
                    }
                }
            }

            Spacer()
        }
        .frame(height: 62, alignment: .top)
    }

    private func utilityButton(
        title: LocalizedStringKey,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typography.badge.weight(.semibold))
                .foregroundStyle(isActive ? .black.opacity(0.68) : .white.opacity(0.72))
                .padding(.horizontal, Theme.Spacing.small)
                .padding(.vertical, Theme.Spacing.tight)
                .background(
                    .white.opacity(isActive ? 0.68 : 0),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
#endif

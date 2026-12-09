import SwiftUI
import Combine

/// Phase 3 (0.2.0): the distance-graded lyric rows + the two iOS lyric
/// columns — moved verbatim out of `NowPlayingView.swift`. No behavior
/// change: the columns still read the shared `lyricsCursor` and the
/// parent-owned recenter nonce.

/// Blur gate for the lyric lists: every blurred row is its own offscreen
/// pass, and re-rendering them each frame through a transition stutters the
/// motion even with an idle main thread. Rows render sharp while the player
/// is zooming in or out, while the full-screen lyrics page is staging in or
/// out, or while the window is hidden; the blur eases back once the motion
/// settles (~0.7s, the zoom presentation's length).
@MainActor
final class LyricBlurGate: ObservableObject {
    static let shared = LyricBlurGate()
    @Published private(set) var suppressed = false

    private var transitioning = false
    private var windowActive = true
    private var settle: Task<Void, Never>?

    /// Call when a transition starts: player open/close, full-screen
    /// lyrics in/out. Blur stays off until the motion settles.
    func beginTransition() {
        transitioning = true
        refresh()
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self else { return }
            self.transitioning = false
            self.refresh()
        }
    }

    /// Call when the window's visibility changes.
    func setWindowActive(_ active: Bool) {
        windowActive = active
        refresh()
    }

    private func refresh() {
        let next = transitioning || !windowActive
        if next != suppressed { suppressed = next }
    }
}

/// The distance-graded lyric treatment, shared by every lyrics list: blur
/// and opacity are graded by the row's distance from the sung line, so far
/// lines dissolve instead of cutting off. Pure functions, so the desktop
/// panel can use the same curve with its own colours.
enum LyricRowTreatment {
    /// Blur reaches its limit three rows from the active line; opacity
    /// reaches its limit six rows out.
    static let maxDistance = 6

    static func clampedDistance(_ distance: Int?) -> Int? {
        distance.map { min(max($0, -maxDistance), maxDistance) }
    }

    /// `min(2.4, min(|distance|, 3) * 0.8)`: the sung line is sharp, three
    /// rows out the blur caps at 2.4 (round 3: down from 3.5). Zero while
    /// browsing, under Reduce Motion or increased contrast, while the gate
    /// is suppressing, or while no line is active (e.g. across a track
    /// change). The opacity curve below is unchanged.
    /// `appleMusicStyle` — the Apple Music motion profile
    /// (nonFocused 3, max 4): 1 row out blurs 3, 2+ rows blur 4. Only the
    /// Apple Music lyric style takes it; classic and the rest keep HAo's
    /// curve above.
    static func blur(
        distance: Int?, isBrowsing: Bool, reduceMotion: Bool,
        increasedContrast: Bool, gateSuppressed: Bool,
        appleMusicStyle: Bool = false
    ) -> CGFloat {
        guard let distance, distance != 0, !isBrowsing, !reduceMotion,
              !increasedContrast, !gateSuppressed else { return 0 }
        if appleMusicStyle {
            return abs(distance) == 1 ? 3 : 4
        }
        return min(2.4, CGFloat(min(abs(distance), 3)) * 0.8)
    }

    /// The sung line is 1; already-sung lines sit at 0.30; upcoming lines
    /// fade from 0.58 by 0.055 a row, floored at 0.30; browsing (or
    /// increased contrast) holds every line at 0.72. No active line yet —
    /// e.g. across a track change — reads as browsing.
    /// `appleMusicStyle` — the Apple Music lyric opacity with
    /// the default dimAmount 1.0, symmetric by row distance: 1 row 0.56,
    /// 2 rows 0.34, then 0.34 − 0.07 a row, floored at 0.12. Far lines
    /// dissolve much further than HAo's 0.30 floor. Only the Apple Music
    /// lyric style takes it; the profile's 0.35 / 0.175 text opacities
    /// belong to its focus-progress renderer, which HAo does not have,
    /// so the non-profile distance curve is the honest mapping.
    static func opacity(
        distance: Int?, isActive: Bool, isBrowsing: Bool, increasedContrast: Bool,
        appleMusicStyle: Bool = false
    ) -> Double {
        if isActive { return 1 }
        if isBrowsing || increasedContrast { return 0.72 }
        guard let distance else { return 0.72 }
        if appleMusicStyle {
            switch abs(distance) {
            case 1: return 0.56
            case 2: return 0.34
            default: return max(0.12, 0.34 - Double(abs(distance) - 2) * 0.07)
            }
        }
        return distance < 0 ? 0.30 : max(0.30, 0.58 - Double(abs(distance)) * 0.055)
    }

    /// Non-active rows rest at 0.98; the sung line (and every row while
    /// browsing) stays full size.
    static func scale(isActive: Bool, isBrowsing: Bool) -> CGFloat {
        (isActive || isBrowsing) ? 1 : 0.98
    }
}

/// One lyric row for every player lyrics list, with the distance-graded
/// treatment above. Equatable, so a line change re-renders only the rows
/// whose own visual inputs changed — never the whole column. The seek
/// closure is deliberately left out of the equality check.
struct DistanceLyricRow: View, Equatable {
    let line: LyricLine
    let isActive: Bool
    /// Signed rows from the active line (negative = already sung); nil
    /// while no line is active, e.g. across a track change.
    let distance: Int?
    let isBrowsing: Bool
    let mainActiveSize: CGFloat
    let mainInactiveSize: CGFloat
    let mainActiveWeight: Font.Weight
    let mainInactiveWeight: Font.Weight
    let subActiveSize: CGFloat
    let subInactiveSize: CGFloat
    let translationActiveSize: CGFloat
    let translationInactiveSize: CGFloat
    let rowSpacing: CGFloat
    let centered: Bool
    /// Inner padding of the row itself (the minimal mode's 12pt/4pt).
    var horizontalPadding: CGFloat = 0
    var verticalPadding: CGFloat = 0
    let seek: () -> Void

    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var player: PlayerService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject private var blurGate = LyricBlurGate.shared
    /// Lyric share: a long press on a line opens
    /// the share card; a tap still seeks.
    @State private var showLyricShare = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.line == rhs.line && lhs.isActive == rhs.isActive
            && lhs.visualDistance == rhs.visualDistance && lhs.isBrowsing == rhs.isBrowsing
            && lhs.mainActiveSize == rhs.mainActiveSize && lhs.mainInactiveSize == rhs.mainInactiveSize
            && lhs.mainActiveWeight == rhs.mainActiveWeight && lhs.mainInactiveWeight == rhs.mainInactiveWeight
            && lhs.subActiveSize == rhs.subActiveSize && lhs.subInactiveSize == rhs.subInactiveSize
            && lhs.translationActiveSize == rhs.translationActiveSize
            && lhs.translationInactiveSize == rhs.translationInactiveSize
            && lhs.rowSpacing == rhs.rowSpacing && lhs.centered == rhs.centered
            && lhs.horizontalPadding == rhs.horizontalPadding
            && lhs.verticalPadding == rhs.verticalPadding
    }

    private nonisolated var visualDistance: Int? {
        LyricRowTreatment.clampedDistance(distance)
    }

    private var rowBlur: CGFloat {
        LyricRowTreatment.blur(
            distance: visualDistance, isBrowsing: isBrowsing, reduceMotion: reduceMotion,
            increasedContrast: contrast == .increased, gateSuppressed: blurGate.suppressed,
            appleMusicStyle: settings.lyricStyle == .appleMusic
        )
    }

    private var rowOpacity: Double {
        LyricRowTreatment.opacity(
            distance: visualDistance, isActive: isActive, isBrowsing: isBrowsing,
            increasedContrast: contrast == .increased,
            appleMusicStyle: settings.lyricStyle == .appleMusic
        )
    }

    /// Apple Music-style motion (beaut 1 + opt 2): rows cascade in
    /// sequence — the delay grows with the distance from the sung line,
    /// so neighbours follow one after another instead of all at once.
    /// Other styles keep the plain spring.
    private var opacityAnimation: Animation? {
        guard !reduceMotion else { return nil }
        let delay = settings.lyricStyle == .appleMusic
            ? AppAnimation.stagger(for: abs(visualDistance ?? 0)) : 0
        return opacitySpring.delay(delay)
    }

    /// The active line's glow: stronger under the Apple Music-style motion.
    private var glowOpacity: Double { settings.lyricStyle == .appleMusic ? 0.22 : 0.14 }
    private var glowRadius: CGFloat { settings.lyricStyle == .appleMusic ? 16 : 12 }

    /// EVA layout (beaut 4): short lines sit indented, long lines full
    /// width, so the column staggers like EVA's long/short phrasing.
    /// Left-aligned lists only — centred rows keep their symmetry.
    private var evaIndent: CGFloat {
        (settings.lyricStyle == .eva && !centered && line.text.count < 8)
            ? Theme.Spacing.group : 0
    }

    /// The opacity spring. The interpolating spring needs iOS 17 / macOS 14;
    /// older systems fall back to the app spring.
    private var opacitySpring: Animation {
        if #available(iOS 17, macOS 14, *) {
            return .interpolatingSpring(mass: 1, stiffness: 100, damping: 18)
        }
        return AppAnimation.spring
    }

    var body: some View {
        // No Button here: a tap seeks, a long press shares the line.
        // A Button would fire its action on release after a long press
        // too, seeking away just as the share sheet opens.
        VStack(alignment: centered ? .center : .leading, spacing: rowSpacing) {
            if settings.lyricsAnnotation == .romaji, let romaji = line.romaji {
                Text(romaji)
                    .font(.system(size: isActive ? subActiveSize : subInactiveSize, weight: .medium))
                    .foregroundStyle(.white.opacity(isActive ? 0.75 : 0.45))
            }
            LyricMainText(
                line: line, isActive: isActive,
                size: isActive ? mainActiveSize : mainInactiveSize,
                weight: isActive ? mainActiveWeight : mainInactiveWeight,
                verbatim: settings.verbatimLyrics,
                // The row opacity below is the only dimming: the main
                // text renders at full strength and the curve dims it.
                inactiveOpacity: 1,
                alignment: centered ? .center : .left
            )
            if settings.showLyricsTranslation, let translation = line.translation {
                Text(translation)
                    .font(.system(size: isActive ? translationActiveSize : translationInactiveSize, weight: .medium))
                    .foregroundStyle(.white.opacity(isActive ? 0.75 : 0.45))
            }
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .padding(.leading, evaIndent)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .contentShape(Rectangle())
        .opacity(rowOpacity)
        .scaleEffect(LyricRowTreatment.scale(isActive: isActive, isBrowsing: isBrowsing),
                     anchor: centered ? .center : .leading)
        // A transparent shadow still costs an offscreen pass per visible
        // row, so the glow is only on the sung line.
        .shadow(color: .white.opacity(isActive ? glowOpacity : 0), radius: isActive ? glowRadius : 0)
        .animation(opacityAnimation, value: rowOpacity)
        .blur(radius: rowBlur)
        // Drop blur instantly when a transition starts; ease it back
        // afterwards.
        .animation(reduceMotion || blurGate.suppressed ? nil : .timingCurve(0.33, 0, 0.2, 0.1, duration: 0.12), value: rowBlur)
        .onTapGesture(perform: seek)
        .onLongPressGesture {
            guard player.currentTrack != nil else { return }
            showLyricShare = true
        }
        .sheet(isPresented: $showLyricShare) {
            if let track = player.currentTrack {
                LyricShareSheet(track: track, line: line)
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("歌词：\(line.text)"))
        .accessibilityHint("点按跳转到这句歌词，长按分享这句歌词")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: isBrowsing)
    }
}

/// The main lyric line. Renders karaoke-style per-character highlighting from
/// verbatim (`yrc`) timings, driven live by the player, when the line is active
/// and verbatim data exists; otherwise a plain line.
///
/// Whether the line carries furigana is `LyricText`'s decision; the wipe is
/// handed down as per-character opacity so it reads the same either way.
struct LyricMainText: View {
    let line: LyricLine
    let isActive: Bool
    let size: CGFloat
    let weight: Font.Weight
    let verbatim: Bool
    var inactiveOpacity: Double = 0.45
    var alignment: NSTextAlignment = .left

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var windowVisibility = MainWindowVisibility.shared

    /// Whether this line carries per-word timings: it is the line the
    /// karaoke overlay draws while it is sung, so its resting form must
    /// already be laid out — and lit — the same way.
    private var wordTimed: Bool {
        verbatim && !(line.words?.isEmpty ?? true)
    }

    /// The TextPV template the settings pick: all
    /// three are original designs.
    private var textPVTemplate: WordTimedLyricLine.Template {
        switch settings.textPVTemplate {
        case 1: return .stamp
        case 2: return .handwriting
        default: return .neon
        }
    }

    var body: some View {
        if settings.lyricStyle == .textPV, isActive, verbatim, let words = line.words, !words.isEmpty {
            // TextPV (beaut 2): the active line renders through the
            // word-timed host with the chosen original template.
            WordTimedLyricLine(
                line: line,
                words: words,
                size: size,
                weight: weight,
                alignment: alignment,
                playing: player.isPlaying && windowVisibility.isVisible,
                template: textPVTemplate
            )
        } else if settings.lyricRenderer == .melismaStyle, isActive, verbatim, let words = line.words, !words.isEmpty {
            // Melisma-style backend (opt 7): word-level SwiftUI rendering —
            // readable while paused, the sung word lifts.
            WordTimedLyricLine(
                line: line,
                words: words,
                size: size,
                weight: weight,
                alignment: alignment,
                playing: player.isPlaying && windowVisibility.isVisible,
                template: .melisma
            )
        } else if isActive, verbatim, let words = line.words, !words.isEmpty {
            // The sung line wipes on the native host (display link,
            // per-word): the SwiftUI TextRenderer karaoke was cut —
            // its API surface (TextProxy, customAttribute,
            // flattenedRuns) kept failing the build against the real
            // SDK, three rounds running. The wipe still runs; it just
            // lights word by word instead of character by character.
            KaraokeLyricLine(
                line: line,
                words: words,
                size: size,
                weight: weight,
                alignment: alignment,
                playing: player.isPlaying && windowVisibility.isVisible
            )
        } else {
            LyricText(
                line: line, size: size, weight: weight,
                // A word-timed line keeps one resting brightness whether or
                // not it is active: the karaoke wipe lights its letters
                // from the same dim floor (0.28 in `alphas(for:at:)`), so
                // the row must not jump brighter the moment it activates.
                // Only a line that never wipes goes fully bright when active.
                color: .white.opacity(isActive && !wordTimed ? 1 : (wordTimed ? min(inactiveOpacity, 0.28) : inactiveOpacity)),
                alignment: alignment,
                coreTextLayout: wordTimed
            )
        }
    }

    /// One opacity per character of `line.text`: sung characters are bright,
    /// the current one fades in, unsung stay dim. A word's time is shared by
    /// its letters; punctuation and spaces take none and light up with the
    /// character before them (or the first one, when they open the line).
    /// `unsung` is the dim floor: 0.28 for the native host, 0.34 for the
    /// SwiftUI renderer (round 3).
    static func alphas(for line: LyricLine, words: [LyricWord], at time: TimeInterval, unsung: Double = 0.28) -> [Double] {
        var out: [Double] = []
        for word in words {
            let chars = Array(word.text)
            guard !chars.isEmpty else { continue }
            let letters = chars.indices.filter { chars[$0].isLetter || chars[$0].isNumber }
            let slots = letters.isEmpty ? Array(chars.indices) : letters
            // A token the service timed at nothing still ramps, over 50 ms.
            let per = max(word.duration, 0.05) / Double(slots.count)
            var lit: [Int: Double] = [:]
            for (slot, index) in slots.enumerated() {
                let frac = min(max((time - (word.start + per * Double(slot))) / per, 0), 1)
                lit[index] = unsung + (1 - unsung) * frac
            }
            let opening = lit[slots[0]] ?? unsung
            for index in chars.indices {
                out.append(lit[index] ?? out.last ?? opening)
            }
        }
        // The words' text joined is the line's text; should they ever differ,
        // keep one opacity per character of the line.
        let joined = words.map(\.text).joined()
        guard joined.count != line.text.count else { return out }
        let leading = joined.count - joined.drop(while: \.isWhitespace).count
        return Array(out.dropFirst(leading).prefix(line.text.count))
    }
}

/// A prelude/interlude row inside a lyric list:
/// three dots that fill as the gap passes + 前奏/间奏 + the gap length,
/// ticking down once a second while playback is inside the gap. Outside
/// the gap it reads as a quiet marker of the pause to come.
struct LyricInterludeRow: View {
    let interlude: LyricInterlude
    /// The lyric column's alignment: leading for the reading lists, center
    /// for the landscape karaoke column.
    var centered: Bool = false

    @EnvironmentObject private var player: PlayerService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { _ in
            let now = player.lyricPlaybackTime
            let isCurrent = now >= interlude.start && now < interlude.end
            let remaining = max(0, interlude.end - now)
            // Dots fill left to right as the gap passes.
            let progress = isCurrent
                ? min(max((now - interlude.start) / interlude.duration, 0), 1) : 0
            HStack(spacing: Theme.Spacing.tight) {
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { dot in
                        Circle()
                            .frame(width: 5, height: 5)
                            .foregroundStyle(.white.opacity(
                                progress > Double(dot) / 3 ? (isCurrent ? 0.9 : 0.5) : 0.3))
                    }
                }
                Text(interlude.isPrelude ? "前奏" : "间奏")
                Text(isCurrent ? "\(Int(ceil(remaining)))s" : "\(Int(interlude.duration))s")
                    .monospacedDigit()
            }
            .font(Theme.Typography.caption.weight(.medium))
            .foregroundStyle(.white.opacity(isCurrent ? 0.8 : 0.4))
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        }
    }
}

/// Three synced lyric lines (previous / current / next) filling the gap
/// between the track meta and the transport controls on compact layouts.
/// Tapping opens the full lyrics page.
struct MiniLyricsView: View {
    let onOpen: () -> Void

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var lyricsCursor = PlayerService.shared.lyricsCursor

    private var lines: (previous: LyricLine?, current: LyricLine?, next: LyricLine?) {
        guard let lyrics = player.lyrics, !lyrics.isEmpty else { return (nil, nil, nil) }
        guard let index = lyricsCursor.activeIndex else {
            return (nil, nil, lyrics.lines.first)
        }
        let all = lyrics.lines
        return (
            index > 0 ? all[index - 1] : nil,
            all[index],
            index + 1 < all.count ? all[index + 1] : nil
        )
    }

    var body: some View {
        let (previous, current, next) = lines
        Group {
            if current != nil || next != nil {
                VStack(spacing: 14) {
                    line(previous, emphasized: false)
                    line(current, emphasized: true)
                    line(next, emphasized: false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .animation(AppAnimation.spring, value: current?.id)
            } else {
                Color.clear
            }
        }
    }

    @ViewBuilder
    private func line(_ line: LyricLine?, emphasized: Bool) -> some View {
        Text(line?.text.isEmpty == false ? line!.text : " ")
            .font(emphasized ? .system(size: 17, weight: .semibold) : .system(size: 14, weight: .regular))
            .foregroundStyle(.white.opacity(emphasized ? 1 : 0.45))
            .lineLimit(1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Spacing.group)
            .id(line?.id)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

#if os(iOS)
struct IOSImmersiveLyricsColumn: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var lyricsCursor = PlayerService.shared.lyricsCursor
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Full-screen lyrics openings, counted by the parent. The column is
    /// pre-mounted behind the artwork, so its `onAppear` runs at
    /// player-open, not lyrics-open; this is the re-centre signal.
    let recenterNonce: Int

    @State private var activeIndex: Int?
    /// The line the list has already scrolled to; see `NowPlayingView`.
    @State private var followedIndex: Int?
    @State private var isUserScrolling = false
    /// The delayed second re-centre attempt after a lyrics opening;
    /// cancelled when a newer opening (or a track change) supersedes it.
    @State private var recenterTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let lyrics = player.lyrics, !lyrics.isEmpty {
                ScrollViewReader { proxy in
                    // Same inset rule as every other lyrics list: half the
                    // viewport above and below the lines.
                    GeometryReader { geo in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: settings.lyricStyle == .appleMusic ? 25 : 32) {
                                Color.clear.frame(height: geo.size.height / 2)
                                ForEach(lyrics.lines) { line in
                                    Group {
                                        if let interlude = lyrics.interludeBefore(lineAt: line.id) {
                                            LyricInterludeRow(interlude: interlude)
                                        }
                                        lyricLine(
                                            line,
                                            isActive: line.id == activeIndex,
                                            distance: activeIndex.map { line.id - $0 }
                                        )
                                    }
                                    .id(line.id)
                                }
                                Color.clear.frame(height: geo.size.height / 2)
                            }
                            // 24pt, like the classic list: with the pager's
                            // 32pt inset the lyric text lands on the same
                            // 56pt line in every compact mode.
                            .padding(.horizontal, Theme.Spacing.group)
                        }
                        // Round 3: 28pt top / 56pt bottom fade, computed
                        // from the viewport height (was a 12%/15% mask).
                        .mask(lyricFadeMask(height: geo.size.height))
                    }
                    .accessibilityIdentifier("syncedLyricsScroll")
                    .onChange(of: lyricsCursor.activeIndex) { index in
                        guard index != activeIndex else { return }
                        activeIndex = index
                        guard !isUserScrolling, let index else { return }
                        // Already following this line: restarting the scroll
                        // would yank a scroll already under way back to its
                        // start. A jump of more than one line is a seek or a
                        // line tap — snap straight there instead of animating
                        // across the gap.
                        guard index != followedIndex else { return }
                        let jump = followedIndex.map { abs(index - $0) > 1 } ?? true
                        followedIndex = index
                        if jump {
                            proxy.scrollTo(index, anchor: .center)
                        } else {
                            scrollLyricsTo(proxy, index, reduceMotion: reduceMotion)
                        }
                    }
                    .onAppear {
                        adoptCursor(proxy: proxy)
                    }
                    .onChange(of: recenterNonce) { nonce in
                        guard nonce != 0 else { return }
                        recenterToCursor(proxy: proxy)
                    }
                    .onChange(of: player.currentTrack?.id) { _ in
                        activeIndex = nil
                        followedIndex = nil
                        recenterTask?.cancel()
                    }
                    .lyricsScrollTracking(isUserScrolling: $isUserScrolling) {
                        guard let activeIndex else { return }
                        scrollLyricsTo(proxy, activeIndex, reduceMotion: reduceMotion)
                    }
                }
            } else if player.lyrics?.isInstrumental == true {
                VStack(spacing: Theme.Spacing.small) {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("纯音乐，请欣赏")
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if player.lyrics == nil {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    SkeletonView().frame(height: 30)
                    SkeletonView().frame(width: 260, height: 30)
                    SkeletonView().frame(width: 180, height: 30)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.group)
            } else {
                // No lyrics matched this song: show nothing.
                EmptyView()
            }
        }
    }

    /// Jump straight to the line the song is on. Used when the view appears,
    /// where waiting for the next line change would leave the lyrics parked at
    /// the top. Scrolling is deferred a turn: the list has not laid out yet
    /// while `onAppear` runs, and `scrollTo` on an unlaid list does nothing.
    private func adoptCursor(proxy: ScrollViewProxy) {
        let index = lyricsCursor.activeIndex
        activeIndex = index
        followedIndex = index
        guard let index else { return }
        DispatchQueue.main.async {
            scrollLyricsTo(proxy, index, reduceMotion: reduceMotion)
        }
    }

    /// Re-centre on the sung line when the full-screen lyrics page opens.
    /// The first attempt runs at once (the list is already laid out — it
    /// was pre-mounted behind the artwork); the second lands ~0.5 s
    /// later, after the staged open motion settles, in case the first
    /// fired before layout settled. Both stand down while the user is
    /// scrolling by hand, so the 3 s hold keeps working untouched.
    private func recenterToCursor(proxy: ScrollViewProxy) {
        guard !isUserScrolling else { return }
        adoptCursor(proxy: proxy)
        recenterTask?.cancel()
        recenterTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            guard !isUserScrolling else { return }
            adoptCursor(proxy: proxy)
        }
    }

    private func lyricLine(_ line: LyricLine, isActive: Bool, distance: Int?) -> some View {
        // Skyline style (beaut 3) scales the lyric sizes up; other styles
        // keep the sizes the column passes in.
        // 动效歌词样式（默认开启）：
        // 动效歌词样式主行 36pt 粗体、唱与未唱同字号（原来 28 半粗 / 22 常规）。
        let isAppleMusicStyle = settings.lyricStyle == .appleMusic
        let sizes = settings.lyricStyle.mainSizes(
            active: isAppleMusicStyle ? 36 : Theme.Typography.lyricMainActiveSize,
            inactive: isAppleMusicStyle ? 36 : Theme.Typography.lyricMainInactiveSize)
        return DistanceLyricRow(
            line: line, isActive: isActive, distance: distance, isBrowsing: isUserScrolling,
            mainActiveSize: sizes.active,
            mainInactiveSize: sizes.inactive,
            mainActiveWeight: isAppleMusicStyle ? .bold : Theme.Typography.lyricMainActiveWeight,
            mainInactiveWeight: isAppleMusicStyle ? .bold : Theme.Typography.lyricMainInactiveWeight,
            subActiveSize: 17, subInactiveSize: 15,
            translationActiveSize: 17, translationInactiveSize: 15,
            rowSpacing: Theme.Spacing.tight, centered: false
        ) {
            player.seek(to: line.time)
        }
        .equatable()
    }
}

struct IOSMinimalLyricsColumn: View {
    @EnvironmentObject private var player: PlayerService
    // The cursor ticks every 0.2 s with a 0.2 s lead; the published clock
    // only moves ~0.5 s at a time, so deriving the line from the clock
    // lagged the sung line by up to half a second.
    @ObservedObject private var lyricsCursor = PlayerService.shared.lyricsCursor
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Full-screen lyrics openings, counted by the parent. The column is
    /// pre-mounted behind the artwork, so its `onAppear` runs at
    /// player-open, not lyrics-open; this is the re-centre signal.
    let recenterNonce: Int
    let onClose: () -> Void

    @State private var activeIndex: Int?
    /// The line the list has already scrolled to; see `NowPlayingView`.
    @State private var followedIndex: Int?
    @State private var isUserScrolling = false
    /// The delayed second re-centre attempt after a lyrics opening;
    /// cancelled when a newer opening (or a track change) supersedes it.
    @State private var recenterTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let lyrics = player.lyrics, !lyrics.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 10) {
                                Color.clear.frame(height: geometry.size.height / 2)
                                ForEach(lyrics.lines) { line in
                                    Group {
                                        if let interlude = lyrics.interludeBefore(lineAt: line.id) {
                                            LyricInterludeRow(interlude: interlude)
                                        }
                                        lyricLine(
                                            line,
                                            isActive: line.id == activeIndex,
                                            distance: activeIndex.map { line.id - $0 }
                                        )
                                    }
                                    .id(line.id)
                                }
                                Color.clear.frame(height: geometry.size.height / 2)
                            }
                            // 12pt here + 12pt on each row = 24pt, like the
                            // classic list: with the pager's 32pt inset the
                            // lyric text lands on the same 56pt line.
                            .padding(.horizontal, 12)
                        }
                        // Round 3: 28pt top / 56pt bottom fade, computed
                        // from the viewport height (was a 12%/15% mask).
                        .mask(lyricFadeMask(height: geometry.size.height))
                        .contentShape(Rectangle())
                        .onTapGesture(perform: closeLyrics)
                        .accessibilityIdentifier("syncedLyricsScroll")
                        .onAppear {
                            adoptCursor(proxy: proxy)
                        }
                        .onChange(of: lyricsCursor.activeIndex) { index in
                            guard index != activeIndex else { return }
                            activeIndex = index
                            guard !isUserScrolling, let index else { return }
                            // Already following this line: restarting the scroll
                            // would yank a scroll already under way back to its
                            // start. A jump of more than one line is a seek or a
                            // line tap — snap straight there instead of animating
                            // across the gap.
                            guard index != followedIndex else { return }
                            let jump = followedIndex.map { abs(index - $0) > 1 } ?? true
                            followedIndex = index
                            if jump {
                                proxy.scrollTo(index, anchor: .center)
                            } else {
                                scrollLyricsTo(proxy, index, reduceMotion: reduceMotion)
                            }
                        }
                        .onChange(of: recenterNonce) { nonce in
                            guard nonce != 0 else { return }
                            recenterToCursor(proxy: proxy)
                        }
                        .onChange(of: player.currentTrack?.id) { _ in
                            activeIndex = nil
                            followedIndex = nil
                            recenterTask?.cancel()
                        }
                        .lyricsScrollTracking(isUserScrolling: $isUserScrolling) {
                            guard let activeIndex else { return }
                            scrollLyricsTo(proxy, activeIndex, reduceMotion: reduceMotion)
                        }
                    }
                } else if player.lyrics?.isInstrumental == true {
                    VStack(spacing: Theme.Spacing.small) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(.white.opacity(0.6))
                        Text("纯音乐，请欣赏")
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: closeLyrics)
                } else if player.lyrics == nil {
                    VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                        SkeletonView().frame(height: 20)
                        SkeletonView().frame(width: 220, height: 20)
                        SkeletonView().frame(width: 160, height: 20)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Spacing.group)
                } else {
                    // No lyrics matched this song: show nothing.
                    EmptyView()
                }
            }
        }
    }

    /// Jump straight to the line the song is on. Used when the view appears,
    /// where waiting for the next line change would leave the lyrics parked at
    /// the top. Scrolling is deferred a turn: the list has not laid out yet
    /// while `onAppear` runs, and `scrollTo` on an unlaid list does nothing.
    private func adoptCursor(proxy: ScrollViewProxy) {
        let index = lyricsCursor.activeIndex
        activeIndex = index
        followedIndex = index
        guard let index else { return }
        Task { @MainActor in
            await Task.yield()
            scrollLyricsTo(proxy, index, reduceMotion: reduceMotion)
        }
    }

    /// Re-centre on the sung line when the full-screen lyrics page opens.
    /// The first attempt runs at once (the list is already laid out — it
    /// was pre-mounted behind the artwork); the second lands ~0.5 s
    /// later, after the staged open motion settles, in case the first
    /// fired before layout settled. Both stand down while the user is
    /// scrolling by hand, so the 3 s hold keeps working untouched.
    private func recenterToCursor(proxy: ScrollViewProxy) {
        guard !isUserScrolling else { return }
        adoptCursor(proxy: proxy)
        recenterTask?.cancel()
        recenterTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            guard !isUserScrolling else { return }
            adoptCursor(proxy: proxy)
        }
    }

    private func closeLyrics() {
        onClose()
    }

    private func lyricLine(
        _ line: LyricLine,
        isActive: Bool,
        distance: Int?
    ) -> some View {
        // Skyline style (beaut 3) scales the lyric sizes up; other styles
        // keep the sizes the column passes in.
        let sizes = settings.lyricStyle.mainSizes(active: 20, inactive: 17)
        return DistanceLyricRow(
            line: line, isActive: isActive, distance: distance, isBrowsing: isUserScrolling,
            mainActiveSize: sizes.active, mainInactiveSize: sizes.inactive,
            mainActiveWeight: .semibold, mainInactiveWeight: .medium,
            subActiveSize: 15, subInactiveSize: 13,
            translationActiveSize: 15, translationInactiveSize: 13,
            rowSpacing: Theme.Spacing.tight, centered: false,
            horizontalPadding: Theme.Spacing.control, verticalPadding: Theme.Spacing.tight
        ) {
            player.seek(to: line.time)
        }
        .equatable()
    }
}

/// Follow-scroll for every lyrics list: animated under the app spring,
/// an instant jump when Reduce Motion is on. One helper so the three
/// columns (classic, immersive, minimal) cannot drift apart.
func scrollLyricsTo(_ proxy: ScrollViewProxy, _ index: Int, reduceMotion: Bool) {
    if reduceMotion {
        proxy.scrollTo(index, anchor: .center)
    } else {
        withAnimation(AppAnimation.spring) {
            proxy.scrollTo(index, anchor: .center)
        }
    }
}

/// Top 28pt / bottom 56pt fade for a lyrics list of the given height.
/// The stops are computed from the height, so the fade stays 28/56pt
/// on every screen instead of drifting with the viewport (the old
/// 12%/15% mask was ~60/75pt on a tall phone).
func lyricFadeMask(height: CGFloat) -> LinearGradient {
    let top = min(28 / max(height, 1), 0.45)
    let bottom = max(1 - 56 / max(height, 1), 0.55)
    return LinearGradient(
        stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: top),
            .init(color: .black, location: bottom),
            .init(color: .clear, location: 1),
        ],
        startPoint: .top, endPoint: .bottom
    )
}

#endif

import SwiftUI
import Combine
#if os(iOS)
import UIKit
#endif

/// Phase 3 (0.2.0): the player cover + its tap behavior — moved out of
/// `NowPlayingView.swift` (`artworkView` / `artworkSurface` became
/// `NowPlayingArtworkView`; the cover itself is still resolved by the
/// caller). No behavior change: the view owns no artwork state, so the
/// hold-last-cover no-flash design is untouched.
/// `NowPlayingArtworkStore` was checked and NOT reused: it only covers
/// the macOS path; iOS keeps its own `loadedArtwork` / `lastArtworkImage`.
struct NowPlayingArtworkView: View {
    var size: CGFloat
    /// 封面圆角一律 12（原来是 Theme.Radius.detail = 16）。
    var cornerRadius: CGFloat = Theme.Radius.large
    var image: PlatformImage?
    var displayedTrackID: Int?
    var isPlaying: Bool
    var onTapArtwork: (() -> Void)? = nil
    var onOpenDestination: (Destination) -> Void
    /// 横屏 classic 封面是另一套数——暂停缩放 0.9、阴影播放 0.32/24/12、
    /// 暂停 0.18/14/7。默认是竖屏的值（暂停 0.74、阴影播放 0.34/26/15、
    /// 暂停 0.18/14/8），只有横屏 classic 的调用点传横屏值；竖屏/紧凑/沉浸不动。
    var pausedScale: CGFloat = 0.74
    var playingShadowOpacity: Double = 0.34
    var playingShadowRadius: CGFloat = 26
    var playingShadowY: CGFloat = 15
    var pausedShadowOpacity: Double = 0.18
    var pausedShadowRadius: CGFloat = 14
    var pausedShadowY: CGFloat = 8

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        #if os(iOS)
        // Bug 8（左边缘滑出跳队尾）：裸 SwiftUI DragGesture 只要拖够 24pt
        // 就认，不管拖的方向——从左边缘斜着滑出（想退出播放器）也会被当成
        // 右滑切歌；当时在第一首且循环开着，previous() 按 previousIndex
        // 直接绕到队尾，即将播放就空了。封面滑动是 UIKit pan，只有速度
        // 基本横向时才开始（gestureRecognizerShouldBegin），退出/返回式
        // 拖动永远变不成切歌；飞出动画里 isSettling 挡重入，一次滑动最多
        // 切一首（NowPlayingArtworkSwipe.swift），点按仍是那一个动作
        //（专辑 / 歌词 / 无）。
        NowPlayingArtworkSwipe(
            cardWidth: size,
            canGoPrevious: canGoPrevious,
            onOpen: tapAction,
            onPrevious: { player.previous() },
            onNext: { player.next() }
        ) {
            artworkSurface(size: size, cornerRadius: cornerRadius)
        }
        .accessibilityLabel(tapAccessibilityLabel ?? "封面")
        #else
        Group {
            if settings.openAlbumOnArtworkClick,
               let album = player.currentTrack?.album, album.id != 0, !album.name.isEmpty {
                Button {
                    onOpenDestination(.album(album.id, nil))
                } label: {
                    artworkSurface(size: size, cornerRadius: cornerRadius)
                }
                .buttonStyle(.plain)
                .noFocusRing()
                .accessibilityLabel("打开专辑：\(album.name)")
            } else if let onTapArtwork {
                artworkSurface(size: size, cornerRadius: cornerRadius)
                    .onTapGesture(perform: onTapArtwork)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("显示歌词")
            } else {
                artworkSurface(size: size, cornerRadius: cornerRadius)
            }
        }
        // Swipe the artwork to skip (Phase 10, NowPlayingArtworkSwipe):
        // left = next, right = previous. On the shared component, so the
        // portrait, landscape and compact layouts all get it. Tap still
        // opens lyrics / the album — the drag only claims a touch that
        // actually moves (24pt), and only a deliberate horizontal swipe
        // commits: past min(110, 30% of the cover), or a same-direction
        // fling whose predicted end passes 55% of the cover. A right swipe
        // does nothing when there is no previous song (the predicted end
        // is SwiftUI's `predictedEndTranslation`, standing in for the
        // UIKit velocity projection `dx + vx * 0.2`).
        .gesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onEnded { value in
                    guard player.currentTrack != nil else { return }
                    let translation = value.translation
                    guard abs(translation.width) > abs(translation.height) * 1.5 else { return }
                    let dx = translation.width
                    let projected = value.predictedEndTranslation.width
                    let threshold = min(110, size * 0.3)
                    let commits = dx != 0
                        && (abs(dx) > threshold || (abs(projected) > size * 0.55 && (projected < 0) == (dx < 0)))
                    let direction: CGFloat = dx < 0 ? -1 : 1
                    guard commits, direction < 0 || canGoPrevious else { return }
                    if direction < 0 {
                        player.next()
                    } else {
                        player.previous()
                    }
                    #if os(iOS)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    #endif
                }
        )
        #endif
    }

    /// The one tap the cover does on iOS: open the album when the setting
    /// says so, otherwise the lyrics toggle the caller passed, otherwise
    /// nothing. The macOS branches above are the same decision in Button /
    /// onTapGesture shape.
    private var tapAction: (() -> Void)? {
        if settings.openAlbumOnArtworkClick,
           let album = player.currentTrack?.album, album.id != 0, !album.name.isEmpty {
            return { [onOpenDestination] in onOpenDestination(.album(album.id, nil)) }
        }
        return onTapArtwork
    }

    private var tapAccessibilityLabel: String? {
        if settings.openAlbumOnArtworkClick,
           let album = player.currentTrack?.album, album.id != 0, !album.name.isEmpty {
            return "打开专辑：\(album.name)"
        }
        if onTapArtwork != nil { return "显示歌词" }
        return nil
    }

    /// Whether a right swipe has a previous song to go to
    /// (`PlaybackQueuePlan.previousIndex`): not FM, and either an earlier
    /// row exists or list-repeat can wrap to the tail.
    private var canGoPrevious: Bool {
        PlaybackQueuePlan.previousIndex(
            queueCount: player.activeQueue.count,
            currentIndex: player.currentIndex,
            isFM: player.isFMMode,
            repeatMode: player.repeatMode
        ) != nil
    }

    private func artworkSurface(size: CGFloat, cornerRadius: CGFloat = Theme.Radius.detail) -> some View {
        ZStack {
            Rectangle()
                .fill(.white.opacity(0.08))
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                )
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    // The cover crossfades on `displayedTrackID`,
                    // which only advances when the new cover has arrived
                    // (see `applyArtwork`): the old cover holds until
                    // then instead of flashing the placeholder.
                    .id(displayedTrackID)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        // 竖屏默认值：播放时黑 0.34 /
        // 半径 26 / y 15，暂停时黑 0.18 / 半径 14 / y 8；横屏 classic 传
        // LandscapeView 的 0.32/24/12 与 0.18/14/7（原来是不分状态的
        // Theme.Shadow.card：0.15 / 12 / 4）。
        .shadow(
            color: .black.opacity(isPlaying ? playingShadowOpacity : pausedShadowOpacity),
            radius: isPlaying ? playingShadowRadius : pausedShadowRadius,
            y: isPlaying ? playingShadowY : pausedShadowY
        )
        .animation(AppAnimation.quick, value: image != nil)
        .animation(reduceMotion ? nil : AppAnimation.quick, value: displayedTrackID)
        // 竖屏默认值：暂停时封面缩到 0.74；
        // 横屏 classic 是 LandscapeView 的 0.9（原来是 0.95）。
        .scaleEffect(isPlaying ? 1 : pausedScale)
        .animation(reduceMotion ? nil : AppAnimation.spring, value: isPlaying)
        .modifier(PlayingArtworkBounce(isPlaying: isPlaying, enabled: size >= 120))
    }
}

/// 播放开始时封面先胀到 1.055 再弹回 1（easeOut 0.17 秒、停 170 毫秒、spring 0.42 秒
/// bounce 0.24）。只在播放 + 未减弱动效时跑；暂停的 0.74 缩放仍由 artworkSurface 自己管，
/// 两处 scaleEffect 相乘，和尺寸缩放 × 弹跳缩放同一结构。
struct PlayingArtworkBounce: ViewModifier {
    let isPlaying: Bool
    let enabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounceScale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(bounceScale)
            .task(id: isPlaying) {
                await animateBounce(whenPlaying: isPlaying)
            }
    }

    private func animateBounce(whenPlaying: Bool) async {
        bounceScale = 1
        guard enabled, whenPlaying, !reduceMotion else { return }

        await Task.yield()
        withAnimation(.easeOut(duration: 0.17)) {
            bounceScale = 1.055
        }

        do {
            try await Task.sleep(for: .milliseconds(170))
        } catch {
            return
        }

        withAnimation(.spring(duration: 0.42, bounce: 0.24)) {
            bounceScale = 1
        }
    }
}

#if os(iOS)
enum ImmersiveArtworkTransition {
    /// The one cover↔lyrics motion: the shared spring.
    static let animation = AppAnimation.spring
    static let compactArtworkDimension: CGFloat = 72
    static let compactHeaderSpacing: CGFloat = 12
    static let expandedMetadataOffset = -(
        compactArtworkDimension + compactHeaderSpacing
    )
}

enum ImmersiveArtworkFrame: Hashable {
    case compact
    case expanded
}

struct ImmersiveArtworkFramePreferenceKey: PreferenceKey {
    static var defaultValue: [ImmersiveArtworkFrame: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [ImmersiveArtworkFrame: Anchor<CGRect>],
        nextValue: () -> [ImmersiveArtworkFrame: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

#endif

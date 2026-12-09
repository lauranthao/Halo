import AVKit
import SwiftUI
import Combine
#if os(iOS)
import MediaPlayer
#endif

/// Phase 3 (0.2.0): transport + secondary controls — moved out of
/// `NowPlayingView.swift` (`controls()` became `NowPlayingControlsView`;
/// `circleButton` became `NowPlayingCircleButton`, shared with the
/// landscape utility row). No behavior change: the controls read the
/// single `PlayerService` / `MusicAccountManager` from the environment;
/// no playback state was duplicated.
/// `ScrubberLane` (in `PlayerBar`) was checked and NOT reused: it is the
/// macOS bar's scrubber; the player keeps its own white-on-dark
/// `NowPlayingScrubber`.
struct NowPlayingControlsView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: MusicAccountManager

    var body: some View {
        VStack(spacing: Theme.Spacing.component) {
            transportRow
            #if os(iOS)
            // Phase 2: volume is back on the now-playing page (chen
            // 2026-12-03, per the task book) — under the transport,
            // where Apple Music puts it.
            NowPlayingVolumeRow()
            #endif
        }
    }

    /// The transport row (shuffle / prev / play / next / AirPlay /
    /// repeat), kept as its own view so the volume row below it stays a
    /// separate concern.
    private var transportRow: some View {
        // Equal-width slots so the row always fits the screen: fixed-size
        // buttons in a plain HStack summed wider than a phone (≈430pt with
        // the like button on macOS), overflowing the layout and shoving the
        // overlays and metadata off the right edge. `maxWidth: .infinity`
        // per control makes the row scale to any width instead.
        HStack(spacing: 0) {
            #if os(macOS)
            // The like slot stays even when the track is briefly unavailable:
            // adding or removing it re-divides the equal-width row, which made
            // every other control jump sideways during a track change.
            // macOS-only: on iOS the like lives in the title row
            // (trackMetaView), so the transport keeps shuffle / prev / play /
            // next / AirPlay / repeat.
            Group {
                if let track = player.currentTrack {
                    let liked = account.isLiked(track.id)
                    NowPlayingCircleButton(
                        icon: liked ? "heart.fill" : "heart",
                        size: 22, tint: liked ? Theme.accentText : nil, press: .standard
                    ) {
                        Task { await account.toggleLike(trackID: track.id) }
                    }
                    .accessibilityLabel(liked ? "取消喜欢" : "喜欢")
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .frame(maxWidth: .infinity)
            #endif

            if player.isFMMode {
                NowPlayingCircleButton(icon: "trash", size: 18, diameter: 48, press: .standard) {
                    player.fmTrash()
                }
                .accessibilityLabel("不喜欢")
                .frame(maxWidth: .infinity)
            } else {
                // All three queue orders on the one button; the cycle skips
                // AutoMix wherever it could do nothing (AutoMix off, order
                // off), so this row keeps its present width and its two-state
                // behaviour there — as it does on iOS, which has no AutoMix at
                // all. Only the three values below differ per platform.
                NowPlayingCircleButton(
                    icon: queueOrderIcon, size: 18, diameter: 48,
                    tint: queueOrderIsActive ? Theme.accentText : nil, press: .standard,
                    action: cycleQueueOrder
                )
                #if os(macOS)
                .accessibilityLabel(player.queueOrder.controlHelp)
                #else
                .accessibilityLabel("随机播放")
                .accessibilityAddTraits(player.shuffleEnabled ? .isSelected : [])
                #endif
                .frame(maxWidth: .infinity)
                NowPlayingCircleButton(icon: "backward.fill", size: 30, diameter: 72, press: .skip) {
                    player.previous()
                }
                .accessibilityLabel("上一首")
                .frame(maxWidth: .infinity)
            }

            playPauseButton()
                .frame(maxWidth: .infinity)

            NowPlayingCircleButton(icon: "forward.fill", size: 30, diameter: 72, press: .skip) {
                player.next()
            }
            .accessibilityLabel("下一首")
            .frame(maxWidth: .infinity)

            RoutePickerButton(diameter: 48, glyphSize: 20)
                .frame(maxWidth: .infinity)

            if player.isFMMode {
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 44)
                    .frame(maxWidth: .infinity)
            } else {
                NowPlayingCircleButton(
                    icon: player.repeatMode == .one ? "repeat.1" : "repeat",
                    size: 18, diameter: 48,
                    tint: player.repeatMode != .off ? Theme.accentText : nil, press: .standard
                ) {
                    player.cycleRepeatMode()
                }
                .accessibilityLabel("循环播放")
                .accessibilityValue(repeatModeAccessibilityValue)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("nowPlayingTransport")
    }

    /// The one transport's play/pause: a bare white triangle, no circle,
    /// matching `CompactTransportControls` (44pt glyph, 80pt target).
    /// Round 3: the glyph morphs play↔pause on iOS 17+ (opacity
    /// crossfade below), and the press is the transport style.
    private func playPauseButton(diameter: CGFloat = 80, glyphSize: CGFloat = 44) -> some View {
        Button {
            player.togglePlayPause()
        } label: {
            if isShowingResolveSpinner(player) {
                ResolveSpinner(diameter: diameter)
            } else {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: glyphSize, weight: .bold))
                    .foregroundStyle(.white)
                    .modifier(PlayPauseSymbolEffect())
                    .frame(width: diameter, height: diameter)
            }
        }
        .buttonStyle(TransportPressButtonStyle())
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    private var queueOrderIcon: String {
        #if os(macOS)
        player.queueOrder.symbolName
        #else
        "shuffle"
        #endif
    }

    /// Spoken state of the repeat button, which cycles three modes.
    private var repeatModeAccessibilityValue: Text {
        switch player.repeatMode {
        case .off: return Text("不循环")
        case .all: return Text("列表循环")
        case .one: return Text("单曲循环")
        }
    }

    private var queueOrderIsActive: Bool {
        #if os(macOS)
        player.queueOrder != .listed
        #else
        player.shuffleEnabled
        #endif
    }

    private func cycleQueueOrder() {
        #if os(macOS)
        player.cycleQueueOrder()
        #else
        player.toggleShuffle()
        #endif
    }
}

#if os(iOS)
/// Phase 2 (0.3.0): the player volume row — speaker icons around the
/// SYSTEM volume slider. It used to bind a SwiftUI Slider to
/// `player.volume` (AVPlayer, player-local), which only scaled the
/// app's own output: the hardware buttons and Control Center moved a
/// different volume, so the row never felt like the phone's volume
/// (2026-12-06, chen: 播放页音量为什么不是真实的手机音量 — 是弄不了
/// 吗: 能弄). `MPVolumeView` is the only public API that moves the
/// device volume; its slider tracks the system level live (hardware
/// buttons included) and dragging it changes the real volume without
/// the system HUD. The route button is hidden — AirPlay lives in the
/// transport row's own button. iOS only: the macOS player keeps its
/// own volume handling. The page is forced dark, so the row is
/// white-on-dark like the rest of the transport.
struct NowPlayingVolumeRow: View {
    /// The volume control carries the AirPlay route picker at the
    /// row's end: the paged player puts it here so the old
    /// secondary row (lyrics / AirPlay / queue) can become the page
    /// selector. Classic keeps it off — its transport row already has
    /// the route button.
    var showsAirPlay: Bool = false

    var body: some View {
        // Volume control:
        // 10pt spacing, caption-sized speaker icons, the slider stretched
        // to fill at a fixed 32pt height with layout priority, the bare
        // route picker at the end, the whole row white at 0.62.
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.caption2)
                .accessibilityHidden(true)
            SystemVolumeSlider()
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .layoutPriority(1)
                .accessibilityLabel("音量")
            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
                .accessibilityHidden(true)
            if showsAirPlay {
                VolumeRoutePicker()
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white.opacity(0.62))
    }
}

/// The bare system route picker (`AudioRoutePicker`) that ends the volume
/// row — no circle background
/// (that belongs to the transport row's `RoutePickerButton`), white
/// glyph, pink while routed elsewhere. Kept private here so the shared
/// `RoutePickerButton` (transport row, player bar, landscape utility
/// row) keeps its own styling untouched.
private struct VolumeRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = .systemPink
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// MPVolumeView leaves side insets
/// around its slider; the subclass makes the slider span the full bounds.
private final class AlignedSystemVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        bounds
    }
}

/// `MPVolumeView` in SwiftUI: no route button, white slider to match
/// the forced-dark player page. The slider is MPVolumeView's own
/// UISlider subview — tint it directly (minimum/maximum track +
/// thumb); the view keeps the slider's value in sync with the system
/// volume itself, including hardware-button changes.
///
/// Sizing is fixed (`SystemVolumeSlider`): MPVolumeView has no useful
/// intrinsic size, so without an
/// explicit frame + `sizeThatFits` SwiftUI lays the row out at whatever
/// height the speaker icons happen to give it and the thumb clips (the
/// classic row has no 44pt AirPlay button to stretch it). The 200x32
/// starting frame and the proposal-driven `sizeThatFits` pin the slider
/// to a 32pt-tall row; the view-level `tintColor = .white` is the
/// styling, and `styleSlider` keeps HAo's explicit maximum-track
/// (white 0.3, matching the scrubber's 0.25 track) so the unfilled
/// part stays dim on the dark page instead of the system default grey.
private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = AlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 32)
        )
        view.backgroundColor = .clear
        view.showsVolumeSlider = true
        view.showsRouteButton = false
        view.tintColor = .white
        styleSlider(in: view)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        view.showsVolumeSlider = true
        view.showsRouteButton = false
        view.tintColor = .white
        styleSlider(in: view)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: MPVolumeView,
        context: Context
    ) -> CGSize? {
        CGSize(
            width: proposal.width ?? 200,
            height: proposal.height ?? 32
        )
    }

    private func styleSlider(in view: MPVolumeView) {
        guard let slider = view.subviews.first(where: { $0 is UISlider }) as? UISlider else { return }
        slider.minimumTrackTintColor = .white
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.3)
        slider.thumbTintColor = .white
    }
}
#endif

/// B2: whether the play/pause slot should show a resolving spinner —
/// the URL is still resolving while the player already claims to be
/// playing, so a pause glyph would promise sound over silence. iOS
/// only: the macOS service has no resolve flag.
/// @MainActor: PlayerService is MainActor-isolated; a file-private free
/// function is a nonisolated context and cannot read its properties
/// (Bitrise #83: main actor-isolated property cannot be referenced
/// from a nonisolated context).
@MainActor
private func isShowingResolveSpinner(_ player: PlayerService) -> Bool {
    #if os(iOS)
    player.isResolving && player.isPlaying
    #else
    false
    #endif
}

/// B2: the resolving spinner — a white circular indicator in the
/// play/pause slot.
private struct ResolveSpinner: View {
    var diameter: CGFloat = 80

    var body: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(.white)
            .controlSize(.large)
            .frame(width: diameter, height: diameter)
    }
}

/// The round transport button (classic / compact / minimal rows and the
/// landscape utility row): a 44pt+ hit target with the round-3 press
/// feedback (`TransportPressButtonStyle`).
struct NowPlayingCircleButton: View {
    var icon: String
    var size: CGFloat
    var diameter: CGFloat = 44
    var tint: Color? = nil
    var press: TransportPress = .legacy
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint ?? .white.opacity(0.8))
                .frame(width: diameter, height: diameter)
        }
        .buttonStyle(TransportPressButtonStyle(variant: press))
    }
}

#if os(iOS)
/// Which press treatment a transport-row button gets. `.legacy`
/// reproduces the old `.pressable` exactly (scale 0.90 / opacity 0.70,
/// quick) for the buttons this leg does not own; `.standard` /
/// `.skip` are the round-3 transport values.
enum TransportPress {
    case legacy
    case standard
    case skip
}

/// Round-3 press feedback for the three transport rows (classic,
/// compact, minimal): press shrinks to 0.92 and fades to 0.62; the
/// press-in spring answers in 0.23s, the release spring in 0.22s with
/// a bouncy damping so the button springs back on tap. Prev/next
/// (`.skip`) shrink further to 0.84 and bloom a white ring around the
/// glyph while pressed.
struct TransportPressButtonStyle: ButtonStyle {
    var variant: TransportPress = .standard

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        let scale: CGFloat = {
            switch variant {
            case .legacy: return isPressed ? 0.90 : 1
            case .standard: return isPressed ? 0.92 : 1
            case .skip: return isPressed ? 0.84 : 1
            }
        }()
        let opacity: Double = {
            switch variant {
            case .legacy: return isPressed ? 0.7 : 1
            case .standard, .skip: return isPressed ? 0.62 : 1
            }
        }()
        configuration.label
            .scaleEffect(scale)
            .opacity(opacity)
            .overlay {
                if variant == .skip {
                    Circle()
                        .stroke(.white.opacity(isPressed ? 0.55 : 0), lineWidth: 1.5)
                        .frame(width: 56, height: 56)
                        .scaleEffect(isPressed ? 1.18 : 0.9)
                }
            }
            .animation(pressAnimation(isPressed: isPressed), value: isPressed)
    }

    private func pressAnimation(isPressed: Bool) -> Animation {
        if variant == .legacy { return AppAnimation.quick }
        if isPressed {
            return .spring(response: 0.23, dampingFraction: 1)
        }
        return .spring(response: 0.22, dampingFraction: 0.55)
    }
}

/// Play/pause morph: on iOS 17+ the glyph deforms from play to pause
/// (and back) instead of crossfading; below iOS 17 / macOS 14 the
/// existing opacity crossfade stays. `symbolEffect` has no earlier
/// deployment, so the gate is load-bearing — do not drop it.
struct PlayPauseSymbolEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17, macOS 14, *) {
            content.contentTransition(.symbolEffect(.replace))
        } else {
            content.contentTransition(.opacity)
        }
    }
}

/// End-of-track haptic for the scrubber: one light impact when a drag
/// reaches either end. `sensoryFeedback` is iOS 17+ / macOS 14+; older
/// systems keep the overshoot spring-back with no haptic.
struct ScrubEndFeedback: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        if #available(iOS 17, macOS 14, *) {
            content.sensoryFeedback(.impact(weight: .light), trigger: trigger)
        } else {
            content
        }
    }
}

struct CompactTransportControls: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        // Round 3: each button carries its own press style (prev/next
        // bloom a white ring, play/pause morphs on iOS 17+) instead of
        // the shared `.pressable` — this row is also the vinyl and
        // minimal transport, so the treatment rides along there.
        HStack(spacing: 0) {
            Button(action: player.isFMMode ? player.fmTrash : player.previous) {
                Image(systemName: player.isFMMode ? "trash" : "backward.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
            .buttonStyle(TransportPressButtonStyle(variant: .skip))
            .accessibilityLabel(player.isFMMode ? "不喜欢" : "上一首")

            Button(action: player.togglePlayPause) {
                if isShowingResolveSpinner(player) {
                    ResolveSpinner(diameter: 80)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 44, weight: .bold))
                        .modifier(PlayPauseSymbolEffect())
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
            .buttonStyle(TransportPressButtonStyle())
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

            Button(action: player.next) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
            .buttonStyle(TransportPressButtonStyle(variant: .skip))
            .accessibilityLabel("下一首")
        }
        .foregroundStyle(.white)
    }
}

struct MinimalTransportControls: View {
    @EnvironmentObject private var player: PlayerService
    let backdrop: ArtworkColors
    @Binding var showQueue: Bool
    let onOpenDestination: (Destination) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            }
            .accessibilityLabel("播放列表")
            .accessibilityIdentifier("immersivePlaylistButton")

            // The one transport: bare triangles, no circles.
            CompactTransportControls()

            playbackModeButton
                .frame(width: 44)
        }
        .foregroundStyle(.white)
        .buttonStyle(.pressable)
        .sheet(isPresented: $showQueue) {
            queueSheet
                .modifier(OfflinePlaybackAlert(player: player, onDownloads: {
                    showQueue = false
                    onOpenDestination(.downloaded)
                }, enabled: showQueue && player.showNowPlaying))
                .modifier(MeteredDownloadAlert(enabled: showQueue && player.showNowPlaying))
        }
    }

    @ViewBuilder
    private var queueSheet: some View {
        if #available(iOS 16.4, *) {
            IOSPlaybackQueueView(backdrop: backdrop)
                .presentationDetents([.fraction(0.5)])
                .presentationBackgroundInteraction(.enabled)
        } else {
            IOSPlaybackQueueView(backdrop: backdrop)
                .presentationDetents([.fraction(0.5)])
        }
    }

    @ViewBuilder
    private var playbackModeButton: some View {
        if player.isFMMode {
            Color.clear
                .frame(width: 44, height: 44)
        } else {
            Button(action: player.cyclePlaybackMode) {
                Image(systemName: playbackModeIcon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(playbackModeTint)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            // Round 3: the mode toggle keeps its tint-as-selected-state
            // and gains the transport press feedback (was `.plain`, i.e.
            // no feedback at all).
            .buttonStyle(TransportPressButtonStyle())
            .accessibilityLabel(playbackModeLabel)
        }
    }

    private var playbackModeIcon: String {
        if player.shuffleEnabled { return "shuffle" }
        switch player.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private var playbackModeTint: Color {
        (player.shuffleEnabled || player.repeatMode != .off)
            ? Theme.accent
            : .white.opacity(0.88)
    }

    private var playbackModeLabel: LocalizedStringKey {
        if player.shuffleEnabled { return "随机播放" }
        switch player.repeatMode {
        case .off: return "顺序播放"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }
}

#endif

struct NowPlayingScrubber: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var clock = PlayerService.shared.clock

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragProgress: Double = 0
    /// Visual overshoot past either end while dragging, capped at 18pt;
    /// springs back to the end on release. The seek value itself stays
    /// clamped to the track.
    @State private var overshoot: CGFloat = 0
    /// Whether the drag is currently sitting on an end, so the end
    /// haptic fires once per arrival instead of every frame.
    @State private var atEnd = false
    /// Increments each time a drag arrives at an end; drives the
    /// (iOS 17+ only) haptic.
    @State private var endFeedbackTrigger = 0

    private var fraction: Double {
        guard player.duration > 0 else { return 0 }
        let value = isDragging ? dragProgress : clock.progress
        return min(max(value / player.duration, 0), 1)
    }

    /// Bar thickness: a 7pt hairline at rest, 13pt while scrubbing.
    private var barHeight: CGFloat { isDragging ? 13 : 7 }

    var body: some View {
        VStack(spacing: Theme.Spacing.tight) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.25))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(.white.opacity(isDragging ? 1.0 : 0.62))
                        .frame(width: max(barHeight, width * fraction + max(overshoot, 0)), height: barHeight)
                    Circle()
                        .fill(.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .offset(x: width * fraction - thumbDiameter / 2 + overshoot)
                        .opacity(isHovering || isDragging ? 1 : 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard player.duration > 0 else { return }
                            isDragging = true
                            player.isScrubbing = true
                            let rawX = value.location.x
                            let clamped = min(max(rawX / width, 0), 1)
                            dragProgress = clamped * player.duration
                            // Past either end the bar stretches with the
                            // finger, damped, up to 18pt — never further.
                            if rawX < 0 {
                                overshoot = max(rawX * 0.25, -18)
                            } else if rawX > width {
                                overshoot = min((rawX - width) * 0.25, 18)
                            } else {
                                overshoot = 0
                            }
                            let reachedEnd = clamped == 0 || clamped == 1
                            if reachedEnd, !atEnd {
                                endFeedbackTrigger += 1
                            }
                            atEnd = reachedEnd
                        }
                        .onEnded { _ in
                            isDragging = false
                            // R4: clear the scrub flag BEFORE seeking —
                            // seek(to:) skips persistState while scrubbing,
                            // so the drag-end seek must run after the flag
                            // clears or the final position is never saved.
                            player.isScrubbing = false
                            player.seek(to: dragProgress)
                            atEnd = false
                            // Spring the overshoot back to the end.
                            withAnimation(AppAnimation.spring) {
                                overshoot = 0
                            }
                        }
                )
                .animation(AppAnimation.spring, value: isDragging)
            }
            .frame(height: 14)
            .onHover { hovering in
                withAnimation(AppAnimation.quick) { isHovering = hovering }
            }

            HStack {
                Text(Formatters.duration(isDragging ? dragProgress : clock.progress))
                Spacer()
                // Apple Music shows the time left on the right, not the
                // total: the remaining time, with a minus sign, tracking
                // the drag position while scrubbing.
                Text(remainingLabel)
            }
            .font(Theme.Typography.badge.monospacedDigit())
            // While dragging the times brighten and drop 4pt.
            .foregroundStyle(.white.opacity(isDragging ? 1 : 0.7))
            .offset(y: isDragging ? 4 : 0)
            .animation(AppAnimation.spring, value: isDragging)
        }
        // The whole bar widens 1.025x while dragging.
        .scaleEffect(x: isDragging ? 1.025 : 1, y: 1)
        .animation(AppAnimation.spring, value: isDragging)
        .modifier(ScrubEndFeedback(trigger: endFeedbackTrigger))
    }

    /// The time left ("-1:23"): the total minus the shown position (the
    /// drag position while scrubbing), never below zero; no minus sign
    /// when there is no track.
    private var remainingLabel: String {
        let shown = isDragging ? dragProgress : clock.progress
        guard player.duration > 0 else { return Formatters.duration(0) }
        return "-" + Formatters.duration(max(0, player.duration - shown))
    }

    private var thumbDiameter: CGFloat {
        isDragging ? 14 : (isHovering ? 12 : 11)
    }
}

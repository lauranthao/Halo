import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// Full-screen cover anchor, published by the player page's classic and
/// immersive covers: the morph card draws the shared-element cover at
/// this frame while the card is still growing.
struct PlayerCoverAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Morph progress (0 = mini bar, 1 = full-screen page) handed down to
/// the mini bar so it fades out as the card grows from it.
private struct MiniPlayerMorphProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var miniPlayerMorphProgress: CGFloat {
        get { self[MiniPlayerMorphProgressKey.self] }
        set { self[MiniPlayerMorphProgressKey.self] = newValue }
    }
}

/// Whether the player card morph is in progress (0 < progress < 1):
/// while true, the in-place cover hides and only the overlay cover
/// shows, so a paused cover never visibly scales from the overlay's
/// 0.8 rest to the in-place cover's 0.95 during the crossfade.
private struct IsPlayerMorphingKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var isPlayerMorphing: Bool {
        get { self[IsPlayerMorphingKey.self] }
        set { self[IsPlayerMorphingKey.self] = newValue }
    }
}

/// Smoothstep used by the morph fades: eases a 0…1 progress into a
/// 0…1 opacity with zero slope at both ends.
private func morphSmoothstep(_ x: CGFloat) -> CGFloat {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}

public struct IOSMainWindow: View {
    @StateObject private var player = PlayerService.shared
    @StateObject private var account = AccountStore.shared
    @StateObject private var settings = SettingsManager.shared
    /// Batch leg A, items 20/21: the home-customization store — the tab
    /// bar below reads its visible order, and the onboarding below reads
    /// `settings.hasSeenOnboarding`.
    @StateObject private var customization = HomeCustomizationStore.shared
    @StateObject private var toasts = ToastCenter.shared
    @StateObject private var updater = IOSUpdater.shared
    @StateObject private var artworkStore = NowPlayingArtworkStore()
    @StateObject private var wallpaperLoader = WallpaperImageLoader.shared
    @Namespace private var nowPlayingTransition
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// iPhone held sideways: the portrait chrome gives way to the Cover
    /// Flow layer (Phase 9, N11). The overlay covers the tab bar and
    /// mini player, so both are also hidden outright below.
    private var isPhoneLandscape: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && verticalSizeClass == .compact
    }

    /// The app's intended scheme, read on this ancestor so the search-active
    /// tab environment can't invert it (#31).
    private var resolvedColorScheme: ColorScheme {
        settings.appearance.colorScheme ?? systemColorScheme
    }

    @State private var selectedTab: IOSTab = .home

    /// Toasts sit below the page-title zone: the old 12pt top offset put
    /// the pill over the large title ("下午好" / the player song title).
    /// The title row is ~56pt under a ~59pt Dynamic Island safe area,
    /// so 120pt clears it on notched phones and still sits below the
    /// title on home-button phones (20pt safe area).
    private static let toastTopOffset: CGFloat = 120

    /// Card-morph state (iOS 16/17 phones only): the player page grows
    /// from the mini bar instead of sliding up in a system cover.
    /// `morphVisible` mounts the card; `morphProgress` runs 0 (mini bar)
    /// to 1 (full-screen page).
    @State private var morphVisible = false
    @State private var morphProgress: CGFloat = 0

    /// Tabs that have been mounted at least once. On iOS 26 and below the
    /// custom tab interface used to mount all five pages at launch, so
    /// every page's `.task` fired its network loads at once. A tab is
    /// only built the first time it is selected; after that it stays
    /// mounted, so its state (scroll position, loaded content) survives
    /// tab switches exactly as before.
    @State private var mountedTabs: Set<IOSTab> = [.home]

    /// Returning from the lock screen every few minutes must not rescan

    /// every download and playlist each time.

    @State private var lastForegroundRefresh: Date?
    @State private var showLogin = false
    @State private var showSettings = false
    @State private var showDisclaimerGate = false
    /// Batch leg A, item 19: first-launch onboarding. Set only once the
    /// disclaimer gate is out of the way (see the launch task and the
    /// disclaimer's onAgree below) — two full-screen covers cannot
    /// present at once, and the disclaimer always goes first.
    @State private var showOnboarding = false
    @AppStorage(Disclaimer.acceptedVersionKey) private var acceptedDisclaimer = 0
    @State private var homePath: [Destination] = []
    @State private var explorePath: [Destination] = []
    @State private var fmPath: [Destination] = []
    @State private var searchPath: [Destination] = []
    @State private var libraryPath: [Destination] = []
    @State private var iPadPath: [Destination] = []

    public init() {}

    public var body: some View {
        UpstreamGate { gatedBody }
            .tint(Theme.accentText)
            .preferredColorScheme(settings.appearance.colorScheme)
    }

    private var gatedBody: some View {
        presentationRoot
            // Batch leg A item 6 — floating lyrics (PiP): the source view
            // lives at the app root so the window survives tab switches
            // and the player page; 96×32, hit-testing off, never visible
            // (the display layer paints the frames; the view itself is
            // a black 96×32 box behind the content).
            .background(alignment: .topLeading) {
                FloatingLyricsPictureInPictureSource(controller: .shared)
                    .frame(width: FloatingLyricsPictureInPictureSource.sourceSize.width,
                           height: FloatingLyricsPictureInPictureSource.sourceSize.height)
                    .allowsHitTesting(false)
            }
            .modifier(OfflinePlaybackAlert(player: player, onDownloads: { openDestination(.downloaded) }, enabled: !player.showNowPlaying))
            .modifier(MeteredDownloadAlert(enabled: !player.showNowPlaying))
            .environmentObject(player)
            .environmentObject(account)
            .environmentObject(settings)
            .environmentObject(toasts)
            .environmentObject(artworkStore)
            .tint(Theme.accentText)
            .preferredColorScheme(settings.appearance.colorScheme)
            .environment(\.openLogin, { showLogin = true })
            .environment(\.presentSettingsSheet, { showSettings = true })
            .environment(\.openDestination, openDestination)
            .environment(\.replaceDestination, replaceDestination)
            .modifier(PlaybackLifecycle())
            .modifier(ScreenAwake(enabled: settings.keepNowPlayingAwake && player.showNowPlaying))
            .task {
                // The launch load counts as a refresh: start() restores the
                // download catalog and bootstrap() ends in a full library
                // refresh, so stamp the throttle here — otherwise the first
                // .active change after launch rescans downloads and
                // playlists a second time within seconds.
                lastForegroundRefresh = Date()
                wallpaperLoader.refresh()
                // start() and bootstrap() run in parallel: neither depends
                // on the other (bootstrap never touches the download
                // restore; start() is re-entrant through its restoration
                // guard), and the old serial order only lengthened the
                // time until 首页 / 我的 data was ready — the first frame
                // was never blocked by either. Both are @MainActor, so
                // the overlap happens at their I/O suspension points
                // (disk restore vs cookie / profile / library fetches).
                async let downloadStart: Void = DownloadManager.shared.start()
                async let accountBootstrap: Void = account.bootstrap()
                await downloadStart
                await accountBootstrap
                if acceptedDisclaimer < Disclaimer.version {
                    showDisclaimerGate = true
                } else if !settings.hasSeenOnboarding {
                    // Disclaimer already accepted (a returning install
                    // that never saw the onboarding): show it now. On a
                    // fresh install the disclaimer goes first and its
                    // onAgree below shows the onboarding after.
                    showOnboarding = true
                }
                // A hidden tab can never be the launch tab: if the user
                // hid 推荐 earlier, start on the first visible tab and
                // mount it, so the custom tab interface has a page.
                if !customization.isTabVisible(key: selectedTab.key) {
                    selectedTab = customization.firstVisibleTab
                }
                mountedTabs.insert(selectedTab)
                if settings.autoCheckUpdates, DistributionChannel.current.allowsSelfUpdate {
                    IOSUpdater.shared.check(interactive: false)
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background {
                    // PlaybackStateStorage.save() only schedules a write
                    // 150ms out, so a kill inside that window loses the
                    // newest state. Checkpoint first — PlaybackLifecycle
                    // already does this on every phase change, but modifier
                    // order does not guarantee it runs before this handler —
                    // then flush the pending write synchronously. This is a
                    // background/termination path only, never the persist hot
                    // path, so the 150ms coalescing window stays intact.
                    player.checkpointPlayback()
                    PlaybackStateStorage.flush()
                    // Shake-to-rotate stops in the background: no motion
                    // sampling while the app isn't visible.
                    ShakeToRotate.shared.stop()
                    return
                }
                guard phase == .active else { return }
                if settings.shakeToRotate { ShakeToRotate.shared.start() }
                if let last = lastForegroundRefresh, Date().timeIntervalSince(last) < 300 { return }
                lastForegroundRefresh = Date()
                Task {
                    await DownloadManager.shared.refreshLibrary()
                    // Second LocalMusicStore refresh point (the first is
                    // LocalMusicView.onAppear): files dropped into
                    // Documents/LocalMusic while the app was in the
                    // background appear without a restart. refresh() reuses
                    // loadIndex's reconcile logic — an in-progress import is
                    // never dropped and a half-imported file is skipped — so
                    // the call site just calls it, no second reconcile here.
                    LocalMusicStore.shared.refresh()
                    if DownloadManager.shared.network.connected { await account.refreshLibrary() }
                }
            }
            .onOpenURL { url in handleOpenURL(url) }
            .task(id: settings.showMainWindowAmbientBackground) {
                artworkStore.setArtworkNeeded(settings.showMainWindowAmbientBackground)
            }
            .task(id: settings.shakeToRotate) {
                if settings.shakeToRotate { ShakeToRotate.shared.start() } else { ShakeToRotate.shared.stop() }
            }
            .onChange(of: settings.wallpaperEnabled) { _ in wallpaperLoader.refresh() }
            .onChange(of: settings.wallpaperCurrent) { _ in wallpaperLoader.refresh() }
            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .fullScreenCover(isPresented: $showDisclaimerGate) {
                DisclaimerView(onAgree: {
                    acceptedDisclaimer = Disclaimer.version
                    showDisclaimerGate = false
                    // The disclaimer is done: first launch continues
                    // into the onboarding (item 19). It marks itself
                    // seen on finish/skip, so this fires at most once.
                    if !settings.hasSeenOnboarding {
                        showOnboarding = true
                    }
                })
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                // Same environment as the settings sheet: the login
                // panel inside needs the account and toast centres.
                OnboardingView(onDone: { showOnboarding = false })
                    .environmentObject(player)
                    .environmentObject(account)
                    .environmentObject(settings)
                    .environmentObject(toasts)
                    .environmentObject(artworkStore)
                    .tint(Theme.accentText)
                    .preferredColorScheme(settings.appearance.colorScheme)
                    .environment(\.openLogin, { showLogin = true })
                    .environment(\.openDestination, openDestination)
                    .environment(\.replaceDestination, replaceDestination)
            }
            // Presented here rather than from the Library tab or the iPad
            // sidebar: a sheet hosted inside the tab view is re-hosted when
            // the tabs update, which reset its navigation (#191 review).
            .sheet(isPresented: $showSettings) {
                // Outside the modifiers above, so hand the sheet the same
                // environment the rest of the app gets.
                SettingsSheet()
                .environmentObject(player)
                .environmentObject(account)
                .environmentObject(settings)
                .environmentObject(toasts)
                .environmentObject(artworkStore)
                .tint(Theme.accentText)
                .preferredColorScheme(settings.appearance.colorScheme)
                .environment(\.openLogin, { showLogin = true })
                .environment(\.openDestination, openDestination)
                .environment(\.replaceDestination, replaceDestination)
            }
            .sheet(isPresented: $showLogin) {
                AccountLoginSheet(provider: account.provider)
                    .environmentObject(account)
                    .environmentObject(toasts)
            }
            .overlay(alignment: .top) {
                VStack(spacing: Theme.Spacing.small) {
                    if let toast = toasts.current {
                        ToastView(toast: toast)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if !player.hasCurrentTrack {
                        PlaybackHandoffBanner()
                    }
                }
                .padding(.top, Self.toastTopOffset)
            }
            .animation(AppAnimation.spring, value: toasts.current)
            .animation(AppAnimation.spring, value: player.hasCurrentTrack)
    }

    @ViewBuilder
    private var presentationRoot: some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            if #available(iOS 18.0, *) {
                zoomNowPlayingRoot
            } else {
                // iOS 16/17 has no zoom transition, so the page grows
                // from the mini bar as a card instead of sliding up in a
                // system cover: a system cover's own slide used to stop
                // part way on iOS 17, leaving the page stuck short of the
                // top (#213), and its opaque background hides the tabs
                // the card grows out of. Without the zoom there is no
                // system swipe to close it, so the page keeps its own
                // pull-down.
                legacyMorphNowPlayingRoot
            }
        } else {
            systemNowPlayingRoot(usesSystemInteractiveDismissal: true)
        }
    }

    /// iOS 16/17 phone player: a card that grows from the mini player bar
    /// into the full-screen page. The background tabs dim (0.32), shrink
    /// to 0.935 and round to 40; the card itself rounds 15 → 44 (18 on
    /// wide screens) as it rises from the bar's rect.
    private var legacyMorphNowPlayingRoot: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                appContent
                    .environment(\.miniPlayerMorphProgress, morphPhase)
                    .overlay {
                        Color.black
                            .opacity(reduceMotion ? 0 : 0.32 * morphPhase)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    .mask {
                        RoundedRectangle(
                            cornerRadius: reduceMotion ? 0 : 40 * min(morphPhase * 4, 1),
                            style: .continuous
                        )
                        .ignoresSafeArea()
                    }
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.065 * morphPhase)
                    .background(Color.black.ignoresSafeArea())
                    .allowsHitTesting(!morphVisible)
                    .accessibilityHidden(morphVisible)
            }
            .overlayPreferenceValue(MiniPlayerSurfaceAnchorKey.self) { surfaceAnchor in
                if morphVisible {
                    morphCard(proxy: proxy, surfaceAnchor: surfaceAnchor)
                }
            }
            .onChange(of: player.showNowPlaying) { presented in
                handleMorphPresentationChange(presented)
            }
        }
    }

    /// The morphing card itself: full-screen page content inside a
    /// rounded rect that rises from the mini bar's rect. The page content
    /// fades in over the first stretch of the morph; the card itself
    /// fades in over the first tenth so it never pops.
    private func morphCard(proxy: GeometryProxy, surfaceAnchor: Anchor<CGRect>?) -> some View {
        let full = CGRect(origin: .zero, size: proxy.size)
        let mini = surfaceAnchor.map { proxy[$0] }
            ?? CGRect(
                x: 12,
                y: full.height - proxy.safeAreaInsets.bottom - 62,
                width: max(0, full.width - 24),
                height: 56
            )
        let phase = morphPhase
        let cardY = reduceMotion ? 0 : (1 - phase) * mini.minY
        let endRadius: CGFloat = full.width >= 700 ? 18 : 44
        let radius = reduceMotion ? 0 : 15 + (endRadius - 15) * min(phase / 0.3, 1)
        return ZStack {
            Color.black
            nowPlayingPresentation(usesSystemInteractiveDismissal: false)
                .opacity(morphContentOpacity(phase: phase))
                .overlayPreferenceValue(PlayerCoverAnchorKey.self) { coverAnchor in
                    morphCoverOverlay(anchor: coverAnchor, phase: phase)
                }
        }
        .environment(\.isPlayerMorphing, morphVisible && morphPhase < 1 && !reduceMotion)
        .frame(width: full.width, height: full.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(reduceMotion ? 0 : 0.28 * phase), radius: 18, y: -2)
        .offset(y: cardY)
        .opacity(morphCardOpacity(phase: phase))
        .allowsHitTesting(phase > 0)
    }

    /// Shared-element cover: drawn at the full-screen cover's anchor
    /// frame while the card is still growing, so the cover flies up from
    /// the mini bar instead of materialising with the page. Paused it
    /// rests at 0.8 and springs back to full size on play. It crossfades
    /// to the in-place cover as the page finishes fading in.
    @ViewBuilder
    private func morphCoverOverlay(anchor: Anchor<CGRect>?, phase: CGFloat) -> some View {
        if !reduceMotion, let anchor {
            GeometryReader { geo in
                let frame = geo[anchor]
                let radius: CGFloat = frame.width <= 64 ? 8 : 19
                let resting = player.isPlaying
                let scale: CGFloat = resting ? 1 : 0.8
                ZStack {
                    // R5: same 1024px cover as the lock screen and the full
                    // player, so this morph cover shares one download.
                    CachedAsyncImage(url: player.currentTrack?.album.picUrl?.resizedImageURL(1024))
                        .id(player.currentTrack?.id)
                        .transition(.opacity)
                }
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(resting ? 0.36 : 0.22), radius: resting ? 24 : 12, y: resting ? 14 : 6)
                .scaleEffect(scale)
                .animation(player.isPlaying ? .spring(duration: 0.62, bounce: 0.34) : .spring(duration: 0.55, bounce: 0), value: player.isPlaying)
                .position(x: frame.midX, y: frame.midY)
                .animation(.easeInOut(duration: 0.28), value: player.currentTrack?.id)
                .opacity(1 - morphSmoothstep((phase - 0.30) / 0.12))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Drives the morph from `showNowPlaying`: opening mounts the card
    /// and springs progress to 1; closing springs it back to 0 and
    /// unmounts the card once the spring has settled, so an invisible
    /// card never sits on top of the mini bar. Reopening mid-close
    /// continues from the current progress instead of snapping back.
    private func handleMorphPresentationChange(_ presented: Bool) {
        if presented {
            morphVisible = true
            withAnimation(morphSettleAnimation) {
                morphProgress = 1
            }
        } else {
            withAnimation(morphSettleAnimation) {
                morphProgress = 0
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                if morphProgress == 0 {
                    morphVisible = false
                }
            }
        }
    }

    private var morphPhase: CGFloat {
        min(max(morphProgress, 0), 1)
    }

    /// Settle spring for the card morph; a plain fade under Reduce Motion.
    private var morphSettleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.48, bounce: 0.06)
    }

    private func morphCardOpacity(phase: CGFloat) -> CGFloat {
        reduceMotion ? morphSmoothstep(phase) : morphSmoothstep(phase / 0.1)
    }

    private func morphContentOpacity(phase: CGFloat) -> CGFloat {
        reduceMotion ? morphSmoothstep(phase) : morphSmoothstep((phase - 0.06) / 0.36)
    }

    private func systemNowPlayingRoot(usesSystemInteractiveDismissal: Bool) -> some View {
        appContent
            .fullScreenCover(isPresented: $player.showNowPlaying) {
                systemNowPlayingPresentation(
                    usesSystemInteractiveDismissal: usesSystemInteractiveDismissal
                )
            }
    }

    @available(iOS 18.0, *)
    private var zoomNowPlayingRoot: some View {
        appContent
            .fullScreenCover(isPresented: $player.showNowPlaying) {
                systemNowPlayingPresentation(usesSystemInteractiveDismissal: true)
                    .navigationTransition(
                        .zoom(
                            sourceID: NowPlayingTransitionID.surface,
                            in: nowPlayingTransition
                        )
                    )
            }
    }

    @ViewBuilder
    private func systemNowPlayingPresentation(usesSystemInteractiveDismissal: Bool) -> some View {
        // A clear cover background sends iOS 17 into an endless layout pass
        // over the page: the cover never comes up and the app freezes at
        // full CPU (#213, reproduced on the iOS 17.5 simulator). Earlier
        // systems keep the cover's own background.
        if #available(iOS 18.0, *) {
            nowPlayingPresentation(usesSystemInteractiveDismissal: usesSystemInteractiveDismissal)
                .presentationBackground(.clear)
        } else {
            nowPlayingPresentation(usesSystemInteractiveDismissal: usesSystemInteractiveDismissal)
        }
    }

    @ViewBuilder
    private var appContent: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            MainWindow(path: $iPadPath)
                // Wallpaper is a background layer only: it never joins the
                // layout, so it cannot move the sidebar or any content.
                .background { WallpaperBackgroundView(image: wallpaperLoader.image) }
        } else {
            tabInterface
                // Batch leg A, item 21: hiding the selected tab in the
                // customization sheet reselects the first visible tab,
                // so the tab bar never points at a tab that is gone.
                .onChange(of: customization.visibleTabsOrdered) { tabs in
                    if !tabs.contains(selectedTab) {
                        selectedTab = tabs.first ?? .home
                    }
                }
                // Same layer, behind the tabs: the glass tab bar and mini
                // player stay exactly where they are with it on or off.
                .background { WallpaperBackgroundView(image: wallpaperLoader.image) }
                .overlay {
                    if settings.showMainWindowAmbientBackground {
                        MainWindowAmbientBackground(
                            colors: artworkStore.colors,
                            intensity: settings.mainWindowAmbientBackgroundIntensity
                        )
                        .ignoresSafeArea()
                    }
                }
                // Landscape Cover Flow (Phase 9, N11; 2026-12-06): the view
                // is mounted whenever the stack's
                // top page has a row — portrait and landscape — and the
                // row itself gates on the laid-out size. Mounting it only
                // in landscape rebuilt the row at every rotation, so a
                // queue that landed while portrait never reached the row.
                // The push runs on the same 0.38s curve as a page push.
                .overlay {
                    let path = binding(for: selectedTab)
                    Group {
                        if let page = PhoneCoverFlow.Page(tab: selectedTab, path: path.wrappedValue) {
                            PhoneCoverFlow(
                                page: page,
                                previous: path.wrappedValue.isEmpty ? nil
                                    : PhoneCoverFlow.Page(tab: selectedTab, path: Array(path.wrappedValue.dropLast())),
                                onBack: path.wrappedValue.isEmpty ? nil : { _ = path.wrappedValue.popLast() },
                                current: coverFlowShortcut(path: path.wrappedValue),
                                onShortcut: applyShortcut,
                                onLeaveShortcut: applyShortcut,
                                pageAfter: coverFlowPage(after:),
                                selectedTab: selectedTab,
                                path: path,
                                openDestination: openDestination)
                                .transition(coverFlowTransition)
                        }
                    }
                    // Cover Flow is pushed over ordinary pages as it comes and goes, as the pages below are.
                    .animation(reduceMotion ? Animation.easeInOut(duration: 0.25)
                                : Animation.timingCurve(0.32, 0.72, 0, 1,
                                                       duration: CoverFlowFlip.Timing.slide),
                               value: PhoneCoverFlow.Page(tab: selectedTab, path: path.wrappedValue) != nil)
                }
        }
    }

    private func nowPlayingPresentation(usesSystemInteractiveDismissal: Bool) -> some View {
        // The cover animates its own way out; a SwiftUI animation would only
        // be layered on top of it.
        IOSNowPlayingPresentation(
            isPresented: $player.showNowPlaying,
            mode: settings.nowPlayingMode,
            usesSystemInteractiveDismissal: usesSystemInteractiveDismissal,
            dismissAnimation: nil
        ) {
            NowPlayingView(onOpenDestination: openDestination)
                .environmentObject(player)
                .environmentObject(account)
                .environmentObject(settings)
        }
        .modifier(NowPlayingLoginPresenter())
        // A fullScreenCover sits above the root toast overlay, so re-host the
        // same ToastCenter on the page (#182).
        .overlay(alignment: .top) {
            if let toast = toasts.current {
                ToastView(toast: toast)
                    .padding(.top, Self.toastTopOffset)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.spring, value: toasts.current)
        .environmentObject(toasts)
    }

    @ViewBuilder
    private var tabInterface: some View {
        if #available(iOS 26.0, *) {
            iOS26TabInterface
        } else {
            customTabInterface
        }
    }

    /// Attach the bottom mini-player accessory only when something is playing.
    /// Leaving the modifier on with empty content still renders an empty,
    /// translucent accessory platter above the tab bar when idle (#35), so we
    /// apply it conditionally.
    @available(iOS 26.0, *)
    private var iOS26TabInterface: some View {
        iOS26TabView
            .tabBarMinimizeBehavior(.onScrollDown)
            // Landscape Cover Flow owns the bottom edge (Phase 9, N11):
            // the system tab bar and the mini-player accessory go away
            // with it — the chrome bar carries its own mini player.
            .toolbarVisibility(isPhoneLandscape ? .hidden : .visible, for: .tabBar)
            // Apply the accessory through a ViewModifier so the TabView keeps a
            // single identity across the hasCurrentTrack toggle. An if/else here
            // churns the TabView identity, which detaches the accessory's
            // matchedTransitionSource and makes the now-playing zoom anchor at
            // the screen centre (#57); not applying it when idle keeps the empty
            // accessory platter gone (#35).
            .modifier(MiniPlayerAccessoryModifier(
                isActive: player.hasCurrentTrack && !isPhoneLandscape,
                transitionNamespace: nowPlayingTransition,
                colorScheme: resolvedColorScheme
            ))
            .animation(AppAnimation.spring, value: player.hasCurrentTrack)
            .animation(Animation.timingCurve(0.32, 0.72, 0, 1,
                                             duration: CoverFlowFlip.Timing.slide),
                       value: isPhoneLandscape)
    }

    @available(iOS 26.0, *)
    private var iOS26TabView: some View {
        TabView(selection: $selectedTab) {
            ForEach(customization.visibleTabsOrdered, id: \.self) { tab in
                // Only the two Tab forms proven in build 21 (commit
                // 2082b7b, 560 tests) are used here: title+systemImage+
                // value for plain tabs, value+role+label for search.
                // Tab(title, systemImage:, value:, role:) does NOT
                // exist in this SDK — it failed builds #26 and #29.
                // Do not reintroduce it, and do not move the Tab
                // construction back into a helper returning `some View`
                // (the iOS26Tab helper, removed 2026-12-06, build #29).
                if tab == .search {
                    Tab(value: tab, role: .search) {
                        tabStack(tab) { tabContent(tab) }
                    } label: {
                        Label(tab.titleString, systemImage: tab.icon)
                    }
                } else {
                    Tab(tab.titleString, systemImage: tab.icon, value: tab) {
                        tabStack(tab) { tabContent(tab) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: IOSTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .explore: ExploreView()
        case .fm: FMView()
        case .search: SearchView(query: "")
        case .library: IOSLibraryView(showLogin: $showLogin)
        }
    }

    private var customTabInterface: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                // Lazy mount: only the selected tab, plus any tab visited
                // before, is in the hierarchy. A tab's `.task` modifiers
                // therefore only fire once the user actually opens it —
                // launch no longer fires Home + Explore + FM + Search +
                // 我的 loads simultaneously. iOS 26 uses the system
                // TabView's own lazy loading and is untouched.
                if mountedTabs.contains(.home) {
                    page(.home) { tabStack(.home) { HomeView() } }
                }
                if mountedTabs.contains(.explore) {
                    page(.explore) { tabStack(.explore) { ExploreView() } }
                }
                if mountedTabs.contains(.fm) {
                    page(.fm) { tabStack(.fm) { FMView() } }
                }
                if mountedTabs.contains(.search) {
                    page(.search) { tabStack(.search) { SearchView(query: "") } }
                }
                if mountedTabs.contains(.library) {
                    page(.library) { tabStack(.library) { IOSLibraryView(showLogin: $showLogin) } }
                }
            }
            .onChange(of: selectedTab) { tab in
                mountedTabs.insert(tab)
            }

            // A material fade sits between the pages and the floating chrome:
            // section titles and playlist rows used to scroll straight into
            // the gap under the bar, where they read as clipped text
            // (review 2026-12-05). Material, not a scheme-colored wash, so it
            // also works over a wallpaper photo.
            if !isPhoneLandscape {
                BottomChromeScrim()
                    .frame(height: Theme.Layout.FloatingChrome.fullChromeClearance + 24)
                    .ignoresSafeArea(edges: .bottom)
            }

            // In landscape the Cover Flow overlay owns the bottom edge
            // (Phase 9, N11): the floating chrome goes away with it.
            if !isPhoneLandscape {
                VStack(spacing: Theme.Layout.FloatingChrome.barSpacing) {
                    if player.hasCurrentTrack {
                        IOSMiniPlayerBar(presentation: .legacyOverlay)
                            .nowPlayingTransitionSource(in: nowPlayingTransition)
                            .padding(.horizontal, Theme.Spacing.control)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    GlassTabBar(items: tabItems, selection: $selectedTab) { tab in
                        popToRoot(tab)
                    }
                }
                .padding(.bottom, Theme.Layout.FloatingChrome.bottomMargin)
            }
        }
        .animation(AppAnimation.spring, value: player.hasCurrentTrack)
    }

    private func popToRoot(_ tab: IOSTab) {
        switch tab {
        case .home: homePath = []
        case .explore: explorePath = []
        case .fm: fmPath = []
        case .search: searchPath = []
        case .library: libraryPath = []
        }
    }

    private func openDestination(_ destination: Destination) {
        player.showNowPlaying = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            iPadPath.appendIfNotCurrent(destination)
            return
        }

        let path = binding(for: selectedTab)
        var destinations = path.wrappedValue
        destinations.appendIfNotCurrent(destination)
        path.wrappedValue = destinations
    }

    /// A landscape shortcut to a library page (Phase 9, N11): selects
    /// 我的 first, then appends — one call, so the page never lands on
    /// the tab the shortcut was tapped from.
    private func openLibraryDestination(_ destination: Destination) {
        player.showNowPlaying = false
        selectedTab = .library
        libraryPath.appendIfNotCurrent(destination)
    }

    /// Landscape-shortcut helpers (2026-12-06): the shortcut
    /// matching what Cover Flow shows, the row a shortcut would lead
    /// to, and what applying one does. The tab interface has no
    /// slide/pager machinery, so the plain navigation runs and the
    /// row's own flip choreography covers the push; the tab shortcuts
    /// behave the same way as applying a shortcut from the row.
    private func coverFlowShortcut(path: [Destination]) -> LandscapeShortcut? {
        guard let last = path.last else { return .tab(selectedTab) }
        guard selectedTab == .library, path.count == 1 else { return nil }
        let shortcut = LandscapeShortcut.destination(last)
        return LandscapeChromeBar.trailing.contains(shortcut) ? shortcut : nil
    }

    /// The Cover Flow row a shortcut would lead to, as `applyShortcut` leaves the paths.
    private func coverFlowPage(after shortcut: LandscapeShortcut) -> PhoneCoverFlow.Page? {
        switch shortcut {
        case .tab(let tab):
            let poppedToRoot = tab == .library || tab == selectedTab
            return PhoneCoverFlow.Page(tab: tab, path: poppedToRoot ? [] : binding(for: tab).wrappedValue)
        case .destination(let destination):
            return PhoneCoverFlow.Page(tab: .library, path: [destination])
        }
    }

    private func applyShortcut(_ shortcut: LandscapeShortcut) {
        switch shortcut {
        case .tab(let tab):
            if tab == .library || selectedTab == tab { popToRoot(tab) }
            selectedTab = tab
        case .destination(let destination):
            if destination == .cloud && !account.hasAuthCookie {
                showLogin = true
                return
            }
            openLibraryDestination(destination)
        }
    }

    /// Landscape Cover Flow comes in from the side the next page does, and leaves towards
    /// the other. The bar above it stays put.
    private var coverFlowTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        // Coming in, and going back to an ordinary page, Cover Flow pushes its own picture
        // with Core Animation (`PhoneCoverFlow.enter`, `PhoneCoverFlow.exit`).
        return .asymmetric(
            insertion: .identity,
            removal: .modifier(active: CoverFlowPush(phase: 1, leaving: true), identity: CoverFlowPush(phase: 0, leaving: true)))
    }

    /// Platform switching (Phase 4, N7): swaps the top destination
    /// for the same page on another platform, without adding a
    /// history entry. Back returns to where the listener came from,
    /// not to the same page on the old platform. Appends when the
    /// stack is empty.
    private func replaceDestination(_ destination: Destination) {
        player.showNowPlaying = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            if iPadPath.isEmpty {
                iPadPath.append(destination)
            } else {
                iPadPath[iPadPath.count - 1] = destination
            }
            return
        }

        let path = binding(for: selectedTab)
        var destinations = path.wrappedValue
        if destinations.isEmpty {
            destinations.append(destination)
        } else {
            destinations[destinations.count - 1] = destination
        }
        path.wrappedValue = destinations
    }

    /// Open-In (Files / Mail / WeChat "Open in Halo"): the incoming
    /// URL is security-scoped and its access only lasts for this launch,
    /// so it must be imported into the sandboxed LocalMusic library —
    /// never played straight from the scoped URL. `importFiles` does the
    /// scoped access and the import itself; the outer start/stop here
    /// keeps the
    /// permission alive for the whole batch. This is the app's only
    /// `.onOpenURL` (Info.plist already declares the audio document types).
    private func handleOpenURL(_ url: URL) {
        selectedTab = .library
        openDestination(.localMusic)
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let report = await LocalMusicStore.shared.importFiles([url])
            reportOpenURLImport(report)
        }
    }

    /// Same wording as LocalMusicView.reportImport, kept in sync by hand:
    /// that function is private to the local-music page.
    private func reportOpenURLImport(_ report: ImportResult) {
        var parts: [String] = []
        if report.imported > 0 {
            parts.append("已导入 \(report.imported) 首")
        }
        if report.duplicates > 0 {
            parts.append("\(report.duplicates) 首已存在")
        }
        if !report.unsupported.isEmpty {
            parts.append("不支持：\(report.unsupported.joined(separator: "、"))")
        }
        if !report.unreadable.isEmpty {
            parts.append("无法读取：\(report.unreadable.joined(separator: "、"))")
        }
        ToastCenter.shared.show(parts.isEmpty ? String(localized: "没有导入任何歌曲") : parts.joined(separator: "；"))
    }

    @ViewBuilder
    private func tabStack<Content: View>(
        _ tab: IOSTab,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        NavigationStack(path: binding(for: tab)) {
            // The wallpaper lives inside the stack's content, not just at
            // the window level: the iOS 26 TabView / NavigationStack paints
            // its own system background behind the pages, which hid the
            // window-level layer entirely (chen 2026-11-26). A background
            // modifier on the content sits above that paint, so the photo
            // shows through every tab page. It is a background only — it
            // never joins the layout, so it cannot move content, the mini
            // player, or the tab bar. Pushed detail pages keep the system
            // background (their own views, not this root content).
            content()
                .appDestinations()
                .background {
                    WallpaperBackgroundView(image: wallpaperLoader.image)
                }
        }
        .publishesWindowHorizontalInsets()
    }

    @ViewBuilder
    private func page<Content: View>(
        _ tab: IOSTab,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        content()
            // Tells the page whether its tab is selected: opacity-0 pages
            // stay mounted, so onAppear/onDisappear cannot tell HomeView
            // the tab is hidden — it uses this to skip the 最近播放
            // network refresh while behind another tab.
            .environment(\.isSelectedTab, selectedTab == tab)
            .opacity(selectedTab == tab ? 1 : 0)
            .allowsHitTesting(selectedTab == tab)
            .zIndex(selectedTab == tab ? 1 : 0)
    }

    private func binding(for tab: IOSTab) -> Binding<[Destination]> {
        switch tab {
        case .home: return $homePath
        case .explore: return $explorePath
        case .fm: return $fmPath
        case .search: return $searchPath
        case .library: return $libraryPath
        }
    }
}

enum IOSTab: Hashable {
    case home, explore, fm, search, library
}

extension IOSMainWindow {
    /// Batch leg A, item 21: the custom tab bar's items, in the user's
    /// order and without hidden tabs. Shipped order is 推荐 / 精选 /
    /// 漫游 / 搜索 / 我的 (chen: don't change the menu bar); one FM icon
    /// on both tab implementations: wave.3.right.circle.
    var tabItems: [GlassTabBar.Item] {
        customization.visibleTabsOrdered.map {
            .init(tab: $0, title: $0.title, icon: $0.icon)
        }
    }
}

/// The soft material wash under the floating tab bar and mini player.
///
/// It is a fade of `.ultraThinMaterial`, not a scheme-colored gradient: a
/// white/black wash would show as a band over a wallpaper photo, while
/// material adapts to whatever is beneath it and to the color scheme.
private struct BottomChromeScrim: View {
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.55), location: 0.45),
                        .init(color: .black, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

#endif

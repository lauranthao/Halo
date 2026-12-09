import SwiftUI

enum AudioQuality: String, CaseIterable, Identifiable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return String(localized: "标准")
        case .higher: return String(localized: "较高")
        case .exhigh: return String(localized: "极高")
        case .lossless: return String(localized: "无损")
        case .hires: return "Hi-Res"
        }
    }

    var badge: String {
        switch self {
        case .standard: return String(localized: "标准")
        case .higher: return String(localized: "较高")
        case .exhigh: return String(localized: "极高")
        case .lossless: return String(localized: "无损")
        case .hires: return String(localized: "高解析")
        }
    }

    /// The tier's position in the quality order, standard first. The
    /// source pickers rank measured tiers by this, never by a label.
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension AudioQuality: Comparable {
    static func < (lhs: AudioQuality, rhs: AudioQuality) -> Bool { lhs.rank < rhs.rank }
}

enum DownloadQuality: String, CaseIterable, Identifiable {
    case followPlayback
    case standard
    case higher
    case lossless
    case hires

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .followPlayback: return String(localized: "跟随播放音质")
        case .standard: return AudioQuality.standard.displayName
        case .higher: return AudioQuality.higher.displayName
        case .lossless: return AudioQuality.lossless.displayName
        case .hires: return AudioQuality.hires.displayName
        }
    }

    /// The fixed tier this case downloads at, or nil when the download
    /// follows the playback quality. There is deliberately no `exhigh`
    /// case: the download ceiling is Hi-Res, and a fixed extreme-high
    /// choice would need a sixth case (see `preferredDownloadQuality`).
    var fixedQuality: AudioQuality? {
        switch self {
        case .followPlayback: return nil
        case .standard: return .standard
        case .higher: return .higher
        case .lossless: return .lossless
        case .hires: return .hires
        }
    }

    /// The tiers a one-off download choice can pick: every case except
    /// "follow playback", which is a setting, not a tier to download at.
    static var fixedChoices: [DownloadQuality] { allCases.filter { $0 != .followPlayback } }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case auto, light, dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return String(localized: "跟随系统")
        case .light: return String(localized: "浅色")
        case .dark: return String(localized: "深色")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// What to show above Japanese lyrics.
enum LyricsAnnotation: String, CaseIterable, Identifiable {
    case off
    case romaji
    case furigana

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return String(localized: "关闭")
        case .romaji: return String(localized: "罗马音")
        case .furigana: return String(localized: "汉字读音")
        }
    }
}

/// Lyric presentation style (batch leg A, 2026-12-06). All five are our
/// own implementations: the TextPV templates are original designs; the
/// Apple Music motion is our own spring/stagger curve.
enum LyricStyle: String, CaseIterable, Identifiable {
    /// The distance-graded list as shipped.
    case classic
    /// Staggered rows + glow (Apple Music-style motion).
    case appleMusic
    /// Big per-character typeset lyrics (own templates).
    case textPV
    /// Staggered long/short-line layout (EVA-style).
    case eva
    /// Full-screen oversized lyrics (skyline-style).
    case skyline

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return String(localized: "经典")
        case .appleMusic: return String(localized: "动效歌词")
        case .textPV: return String(localized: "文字 PV")
        case .eva: return String(localized: "EVA 排版")
        case .skyline: return String(localized: "天际大字")
        }
    }
}

/// Lyric rendering backend (batch leg A opt 7). `native` is the display-link
/// karaoke wipe as shipped; `melismaStyle` is our in-house word-level
/// renderer with word-level behaviours (word highlight, readable while
/// paused, tap-to-jump with row follow). No
/// external package is vendored — the project has no SPM setup, so the
/// backend is built in rather than fetched at build time.
enum LyricRenderer: String, CaseIterable, Identifiable {
    case native
    case melismaStyle

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .native: return String(localized: "原生")
        case .melismaStyle: return String(localized: "逐字渲染")
        }
    }
}

/// Player backdrop render quality (batch leg A opt 1). `auto` follows the
/// device state: low-power mode or a serious/critical thermal state drops
/// the render to `low` until conditions ease.
enum BackdropQuality: String, CaseIterable, Identifiable {
    case auto
    case high
    case standard
    case low

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return String(localized: "自动")
        case .high: return String(localized: "高")
        case .standard: return String(localized: "标准")
        case .low: return String(localized: "低")
        }
    }
}

public enum NowPlayingMode: String, CaseIterable, Identifiable {
    case vinyl
    case classic
    case immersive
    case minimal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vinyl: return String(localized: "黑胶模式")
        case .classic: return String(localized: "经典模式")
        case .immersive: return String(localized: "沉浸模式")
        case .minimal: return String(localized: "简洁模式")
        }
    }
}

/// Layout used by the full-width now-playing page — iPhone landscape and
/// iPad — where `NowPlayingMode`'s compact layouts no longer apply. Kept
/// separate so a phone in portrait can stay on 黑胶 while landscape opens on
/// a lyrics-first page.
public enum LandscapeNowPlayingStyle: String, CaseIterable, Identifiable {
    /// Artwork and transport on the left, lyrics on the right (the original
    /// full-width page).
    case classic
    /// Lyrics fill the page, with a small header and a floating transport
    /// capsule at the bottom.
    case immersive

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: return String(localized: "经典双栏")
        case .immersive: return String(localized: "沉浸歌词")
        }
    }
}

@MainActor
final class SettingsManager: ObservableObject {
    static let shared = SettingsManager()

    /// Internal rather than private: `AudioCache` reads its own limit straight
    /// from `UserDefaults` before any settings object exists, and must spell
    /// the key the same way.
    enum Keys {
        static let quality = "settings.audioQuality"
        static let downloadQuality = "settings.downloadQuality"
        static let appearance = "settings.appearance"
        static let nowPlayingMode = "settings.nowPlayingMode"
        static let rememberedNowPlayingPage = "settings.rememberedNowPlayingPage"
        static let landscapeNowPlayingStyle = "settings.landscapeNowPlayingStyle"
        static let visualizerEnabled = "settings.visualizerEnabled"
        static let visualizerMode = "settings.visualizerMode"
        static let visualizerPosition = "settings.visualizerPosition"
        static let smartPlaylistSort = "settings.smartPlaylistSort"
        static let openAlbumOnArtworkClick = "settings.openAlbumOnArtworkClick"
        static let swipeToComments = "settings.swipeToComments"
        static let showTranslation = "settings.showLyricsTranslation"
        static let showRomaji = "settings.showLyricsRomaji"  // migrated to `annotation`
        static let annotation = "settings.lyricsAnnotation"
        static let verbatimLyrics = "settings.verbatimLyrics"
        // Batch leg A (2026-12-06): lyric offset/style/renderer, backdrop
        // quality, auto-cache threshold, similar autoplay, Live Activity /
        // floating / notification lyrics, AirPlay latency compensation,
        // measured-bitrate quality, onboarding seen flag.
        static let lyricOffsetMs = "settings.lyricOffsetMs"
        static let lyricStyle = "settings.lyricStyle"
        static let textPVTemplate = "settings.textPVTemplate"
        static let lyricRenderer = "settings.lyricRenderer"
        static let backdropQuality = "settings.backdropQuality"
        static let autoCachePlayThreshold = "settings.autoCachePlayThreshold"
        static let similarAutoplay = "settings.similarAutoplay"
        static let liveActivityLyrics = "settings.liveActivityLyrics"
        static let floatingLyrics = "settings.floatingLyrics"
        static let notificationLyrics = "settings.notificationLyrics"
        static let airPlayLyricLatency = "settings.airPlayLyricLatency"
        static let smartQualityMeasured = "settings.smartQualityMeasured"
        static let hasSeenOnboarding = "settings.hasSeenOnboarding"
        static let fmMode = "settings.fmMode"
        static let neteaseEAPIKey = "settings.neteaseEAPIKey"
        static let qishuiSignURL = "settings.qishuiSignURL"
        static let qishuiSignToken = "settings.qishuiSignToken"
        static let autoPreferSource = "settings.autoPreferSource"
        static let autoCheckUpdates = "settings.autoCheckUpdates"
        static let desktopLyrics = "settings.showDesktopLyrics"
        #if os(macOS)
        static let menuBarPlayer = "settings.showMenuBarPlayer"
        static let automix = "settings.automixEnabled"
        static let automixTransitions = "settings.automixTransitions"
        static let automixOrder = "settings.automixOrder"
        static let automixStems = "settings.automixStems"
        static let loudnessCompensation = "settings.loudnessCompensation"
        static let audioCacheLimit = "settings.audioCacheLimit"
        static let outputDevice = "settings.outputDeviceUID"
        #endif
        static let desktopLyricsCentered = "settings.desktopLyricsCentered"
        static let mainWindowAmbientBackground = "settings.showMainWindowAmbientBackground"
        static let mainWindowAmbientBackgroundIntensity = "settings.mainWindowAmbientBackgroundIntensity"
        static let wallpaperEnabled = "settings.wallpaperEnabled"
        static let wallpaperCurrent = "settings.wallpaperCurrent"
        static let wallpaperBlur = "settings.wallpaperBlur"
        static let customAccentColor = "settings.customAccentColor"
        static let enableAudioCache = "settings.enableAudioCache"
        static let audioCacheSizeMB = "settings.audioCacheSizeMB"
        static let audioCacheAutomatic = "settings.audioCacheAutomatic"
        #if os(iOS)
        static let soundEffectPreset = "settings.soundEffectPreset"
        static let customEqualizerGains = "settings.customEqualizerGains"
        static let mixWithOtherApps = "settings.mixWithOtherApps"
        static let keepNowPlayingAwake = "settings.keepNowPlayingAwake"
        static let shakeToRotate = "settings.shakeToRotate"
        #endif
    }

    @Published var audioQuality: AudioQuality {
        didSet { UserDefaults.standard.set(audioQuality.rawValue, forKey: Keys.quality) }
    }

    /// Which tier a download asks for. `followPlayback` tracks the
    /// playback quality, capped at Hi-Res (the download ceiling — a
    /// Master tier is never offered for downloads).
    @Published var downloadQuality: DownloadQuality {
        didSet { UserDefaults.standard.set(downloadQuality.rawValue, forKey: Keys.downloadQuality) }
    }

    /// The tier a plain download tap (or a bulk download) actually
    /// requests: the fixed choice, or the playback quality capped at
    /// Hi-Res when following. The cap is explicit even though the
    /// playback quality tops out at Hi-Res today, so a future tier
    /// above it cannot leak into downloads.
    var preferredDownloadQuality: AudioQuality {
        guard let fixed = downloadQuality.fixedQuality else {
            let rank = AudioQuality.allCases.map(\.rawValue)
            guard let playback = rank.firstIndex(of: audioQuality.rawValue),
                  let ceiling = rank.firstIndex(of: AudioQuality.hires.rawValue) else { return audioQuality }
            return AudioQuality(rawValue: rank[min(playback, ceiling)]) ?? audioQuality
        }
        return fixed
    }

    /// Whether the player automatically offers a strictly better
    /// custom source while a song plays below Hi-Res (Phase 7, N15).
    /// Off by default: the listener opts in. Downloaded songs are
    /// never switched, whatever this is set to.
    @Published var autoPreferSource: Bool {
        didSet { UserDefaults.standard.set(autoPreferSource, forKey: Keys.autoPreferSource) }
    }

    static let audioCacheSizeRangeMB = 100...10_000
    static let audioCacheSizeStepMB = 100

    /// Use locally stored audio files before resolving a remote source and
    /// retain completed remote playback for future requests.
    @Published var enableAudioCache: Bool {
        didSet { UserDefaults.standard.set(enableAudioCache, forKey: Keys.enableAudioCache) }
    }

    /// Size the song cache from the device's free space instead of
    /// `audioCacheSizeMB`; see `AutomaticCacheLimit`.
    @Published var audioCacheAutomatic: Bool {
        didSet { UserDefaults.standard.set(audioCacheAutomatic, forKey: Keys.audioCacheAutomatic) }
    }

    static func normalizedAudioCacheSizeMB(_ value: Int) -> Int {
        let boundedValue = min(
            max(value, audioCacheSizeRangeMB.lowerBound),
            audioCacheSizeRangeMB.upperBound
        )
        let distanceFromLowerBound = boundedValue - audioCacheSizeRangeMB.lowerBound
        return audioCacheSizeRangeMB.lowerBound
            + Int((Double(distanceFromLowerBound) / Double(audioCacheSizeStepMB)).rounded())
                * audioCacheSizeStepMB
    }

    @Published var audioCacheSizeMB: Int {
        didSet {
            let normalizedValue = Self.normalizedAudioCacheSizeMB(audioCacheSizeMB)
            guard normalizedValue == audioCacheSizeMB else {
                audioCacheSizeMB = normalizedValue
                return
            }
            UserDefaults.standard.set(audioCacheSizeMB, forKey: Keys.audioCacheSizeMB)
        }
    }

    @Published var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// Custom accent color as a "RRGGBB" hex string, or nil for the default
    /// red (chen 2026-12-02: 设置 → 外观 → 强调色). Changing it re-tints
    /// the whole app at once — Theme.accent reads it live, and this object
    /// re-renders the root when it changes.
    @Published var customAccentHex: String? {
        didSet {
            if let customAccentHex {
                UserDefaults.standard.set(customAccentHex, forKey: Keys.customAccentColor)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.customAccentColor)
            }
        }
    }

    /// Whether a custom accent is stored. Theme.accentDeep / accentGradient
    /// keep their exact default values while this is false.
    var hasCustomAccent: Bool { customAccentHex != nil }

    /// The stored custom accent hex, readable from nonisolated contexts:
    /// Theme's static accessors cannot touch this @MainActor class's
    /// instance state (Bitrise primary #74: "main actor-isolated property
    /// can't be used from a nonisolated context"). UserDefaults is
    /// thread-safe, and the @Published property above is the reactive copy
    /// — both read the same key, so they never disagree.
    nonisolated static var storedCustomAccentHex: String? {
        UserDefaults.standard.string(forKey: Keys.customAccentColor)
    }

    /// Nonisolated mirror of `hasCustomAccent`, for Theme's static accessors.
    nonisolated static var hasStoredCustomAccent: Bool { storedCustomAccentHex != nil }

    /// Nonisolated mirrors of the three user-supplied service keys, for
    /// static request/signing code that cannot touch this @MainActor
    /// class's instance state (same pattern as `storedCustomAccentHex`):
    /// UserDefaults is thread-safe, and the @Published properties are
    /// the reactive copies — both read the same keys, so they never
    /// disagree. The Settings UI keeps reading the @Published copies.
    nonisolated static var storedNeteaseEAPIKey: String {
        UserDefaults.standard.string(forKey: Keys.neteaseEAPIKey) ?? ""
    }
    nonisolated static var storedQishuiSignURL: String {
        UserDefaults.standard.string(forKey: Keys.qishuiSignURL) ?? ""
    }
    nonisolated static var storedQishuiSignToken: String {
        UserDefaults.standard.string(forKey: Keys.qishuiSignToken) ?? ""
    }

    /// The resolved accent color: the custom one, or the default red.
    var accentColor: Color { Theme.resolveAccent(customHex: customAccentHex) }

    @Published var nowPlayingMode: NowPlayingMode {
        didSet { UserDefaults.standard.set(nowPlayingMode.rawValue, forKey: Keys.nowPlayingMode) }
    }

    /// The paged player (2026-12-06): the last now-playing page
    /// (artwork / lyrics / queue), restored when the player reopens.
    @Published var rememberedNowPlayingPage: NowPlayingPage {
        didSet { UserDefaults.standard.set(rememberedNowPlayingPage.rawValue, forKey: Keys.rememberedNowPlayingPage) }
    }

    @Published var landscapeNowPlayingStyle: LandscapeNowPlayingStyle {
        didSet {
            UserDefaults.standard.set(
                landscapeNowPlayingStyle.rawValue, forKey: Keys.landscapeNowPlayingStyle
            )
        }
    }

    /// Audio visualizer in the player. On by default so the feature is
    /// visible; turning it off removes the strip entirely (no gap, no tick,
    /// no CPU). Phase 4 (0.2.0).
    @Published var visualizerEnabled: Bool {
        didSet { UserDefaults.standard.set(visualizerEnabled, forKey: Keys.visualizerEnabled) }
    }

    @Published var visualizerMode: VisualizerMode {
        didSet { UserDefaults.standard.set(visualizerMode.rawValue, forKey: Keys.visualizerMode) }
    }

    /// Where the visualizer strip sits in the player (Phase 7, 0.2.0).
    /// `.belowTitle` is the Phase 4 placement; `.bottom` moves it to the
    /// foot of the player column, below the transport.
    @Published var visualizerPosition: VisualizerPosition {
        didSet { UserDefaults.standard.set(visualizerPosition.rawValue, forKey: Keys.visualizerPosition) }
    }

    /// Order of the smart-playlist list (Phase 7, 0.2.0). `.created` is
    /// the save order — the Phase 5 behaviour, and the default.
    @Published var smartPlaylistSort: SmartPlaylistSortOrder {
        didSet { UserDefaults.standard.set(smartPlaylistSort.rawValue, forKey: Keys.smartPlaylistSort) }
    }

    @Published var openAlbumOnArtworkClick: Bool {
        didSet { UserDefaults.standard.set(openAlbumOnArtworkClick, forKey: Keys.openAlbumOnArtworkClick) }
    }

    /// On iPhone, swipe left from the now-playing lyrics to the song's
    /// comments. Off keeps the lyrics alone; 查看评论 in the menu still
    /// opens them (#225).
    @Published var swipeToComments: Bool {
        didSet { UserDefaults.standard.set(swipeToComments, forKey: Keys.swipeToComments) }
    }

    @Published var showLyricsTranslation: Bool {
        didSet { UserDefaults.standard.set(showLyricsTranslation, forKey: Keys.showTranslation) }
    }

    /// Check for updates on launch. When off, no update sheet appears
    /// automatically; the user can still check manually (#42).
    @Published var autoCheckUpdates: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates)
            #if os(macOS)
            UpdaterManager.shared.setAutomaticChecks(autoCheckUpdates)
            #endif
        }
    }

    /// Reading shown for Japanese lyrics: a romaji line above, furigana over
    /// the kanji, or nothing.
    @Published var lyricsAnnotation: LyricsAnnotation {
        didSet { UserDefaults.standard.set(lyricsAnnotation.rawValue, forKey: Keys.annotation) }
    }

    /// Karaoke-style word-by-word highlighting: the service's own timing when the
    /// song has verbatim (yrc) lyrics, else the line's time spread across its
    /// characters.
    @Published var verbatimLyrics: Bool {
        didSet { UserDefaults.standard.set(verbatimLyrics, forKey: Keys.verbatimLyrics) }
    }

    // MARK: - Batch leg A (2026-12-06)

    /// Lyric calibration in milliseconds (item 14): positive shows the
    /// lyrics sooner (for slow Bluetooth/AirPlay output), negative later.
    /// Range -1000...1000, step 50. Applied to the lyric cursor and the
    /// karaoke wipe, never to the audio itself.
    static let lyricOffsetRangeMs = -1000...1000
    static let lyricOffsetStepMs = 50
    @Published var lyricOffsetMs: Int {
        didSet { UserDefaults.standard.set(lyricOffsetMs, forKey: Keys.lyricOffsetMs) }
    }

    /// Lyric presentation style (beaut 1/2/3/4): classic, Apple Music-style
    /// motion, TextPV, EVA layout, or skyline oversized text.
    @Published var lyricStyle: LyricStyle {
        didSet { UserDefaults.standard.set(lyricStyle.rawValue, forKey: Keys.lyricStyle) }
    }

    /// TextPV template (beaut 2): 0 neon, 1 stamp, 2 handwriting. All three
    /// are original designs.
    static let textPVTemplateNames = ["霓虹", "印章", "手写"]
    @Published var textPVTemplate: Int {
        didSet { UserDefaults.standard.set(textPVTemplate, forKey: Keys.textPVTemplate) }
    }

    /// Lyric rendering backend (opt 7): the native display-link wipe, or
    /// the in-house word-level renderer (Melisma-style behaviours).
    @Published var lyricRenderer: LyricRenderer {
        didSet { UserDefaults.standard.set(lyricRenderer.rawValue, forKey: Keys.lyricRenderer) }
    }

    /// Player backdrop render quality (opt 1). `auto` drops to low on
    /// low-power mode or a serious/critical thermal state.
    @Published var backdropQuality: BackdropQuality {
        didSet { UserDefaults.standard.set(backdropQuality.rawValue, forKey: Keys.backdropQuality) }
    }

    /// Auto-cache rule (opt 5): a track played this many times is cached
    /// for offline listening (Wi-Fi only, never a download). 0 disables it.
    @Published var autoCachePlayThreshold: Int {
        didSet { UserDefaults.standard.set(autoCachePlayThreshold, forKey: Keys.autoCachePlayThreshold) }
    }

    /// Play similar songs when the queue runs out (item 13). Off by
    /// default, and never while 心动模式 is on (see `similarAutoplayAllowed`).
    @Published var similarAutoplay: Bool {
        didSet { UserDefaults.standard.set(similarAutoplay, forKey: Keys.similarAutoplay) }
    }

    /// Live Activity / Dynamic Island lyrics (item 5). iOS 16.2+ only;
    /// the start/update path is version-gated, so the switch is inert
    /// on 16.0.
    @Published var liveActivityLyrics: Bool {
        didSet { UserDefaults.standard.set(liveActivityLyrics, forKey: Keys.liveActivityLyrics) }
    }

    /// Floating (picture-in-picture) lyrics window (item 6). iOS only.
    @Published var floatingLyrics: Bool {
        didSet { UserDefaults.standard.set(floatingLyrics, forKey: Keys.floatingLyrics) }
    }

    /// Current lyric line as a notification while playing in the
    /// background (item 7).
    @Published var notificationLyrics: Bool {
        didSet { UserDefaults.standard.set(notificationLyrics, forKey: Keys.notificationLyrics) }
    }

    /// Shift the lyrics by the system's reported AirPlay output latency
    /// (opt 3). On by default; only applies while the route is AirPlay.
    @Published var airPlayLyricLatency: Bool {
        didSet { UserDefaults.standard.set(airPlayLyricLatency, forKey: Keys.airPlayLyricLatency) }
    }

    /// Prefer the measured bitrate over the server's tier label when
    /// choosing quality (opt 6). On by default: a measured value is
    /// ground truth, a label is a claim.
    @Published var smartQualityMeasured: Bool {
        didSet { UserDefaults.standard.set(smartQualityMeasured, forKey: Keys.smartQualityMeasured) }
    }

    /// First-launch onboarding has been shown (item 19).
    @Published var hasSeenOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasSeenOnboarding, forKey: Keys.hasSeenOnboarding) }
    }

    /// The NetEase EAPI key, supplied by the user (Settings → NetEase
    /// EAPI key). The app ships no key of its own: EAPI requests
    /// (login, playback URLs, account data) cannot be signed without
    /// one, so NetEase features stay off until the user fills it in.
    @Published var neteaseEAPIKey: String {
        didSet { UserDefaults.standard.set(neteaseEAPIKey, forKey: Keys.neteaseEAPIKey) }
    }

    /// The Qishui signing service, supplied by the user (Settings →
    /// Qishui signing service). The app ships no signing service of its
    /// own: Qishui search / playback / favorites cannot be signed
    /// without one, so Qishui stays off until the user fills in a
    /// service URL and token.
    @Published var qishuiSignURL: String {
        didSet { UserDefaults.standard.set(qishuiSignURL, forKey: Keys.qishuiSignURL) }
    }
    @Published var qishuiSignToken: String {
        didSet { UserDefaults.standard.set(qishuiSignToken, forKey: Keys.qishuiSignToken) }
    }

    /// Floating desktop lyrics window (LyricsX-style).
    @Published var showDesktopLyrics: Bool {
        didSet { UserDefaults.standard.set(showDesktopLyrics, forKey: Keys.desktopLyrics) }
    }
    #if os(macOS)

    /// The AutoMix master switch. Off means no per-track analysis at all, and
    /// every sub-setting below is inert. Opt-in: AutoMix costs CPU (analysis),
    /// sometimes network (the order's candidates) and sometimes GPU (stems),
    /// so it does not turn itself on. macOS-only for now (spec §7).
    @Published var automixEnabled: Bool {
        didSet { UserDefaults.standard.set(automixEnabled, forKey: Keys.automix) }
    }

    /// Beat-matched / crossfaded hand-overs between queue tracks. Off still
    /// gives gapless playback, and off is *only* a statement about the seam:
    /// analysis still runs when another sub-setting below wants it.
    @Published var automixTransitionsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(automixTransitionsEnabled,
                                      forKey: Keys.automixTransitions)
        }
    }

    /// The `.autoMix` queue order — reorder the queue by how well the seams
    /// come out. It scores candidates, which means downloading tracks the
    /// listener has not asked for yet, so it is off by default even under an
    /// AutoMix that is on.
    @Published var automixOrderEnabled: Bool {
        didSet { UserDefaults.standard.set(automixOrderEnabled, forKey: Keys.automixOrder) }
    }

    /// Let a hand-over separate stems on the GPU. Real money in heat and
    /// battery, and it needs a model on disk, so it is opt-in on top of
    /// opt-in; without it every gesture plays its whole-mix form.
    @Published var automixStemsEnabled: Bool {
        didSet { UserDefaults.standard.set(automixStemsEnabled, forKey: Keys.automixStems) }
    }

    /// Even out mastering loudness differences between songs, so the next
    /// track does not arrive several dB louder. Needs AutoMix's per-track
    /// analysis, so it is inert while AutoMix is off.
    @Published var loudnessCompensationEnabled: Bool {
        didSet {
            UserDefaults.standard.set(loudnessCompensationEnabled,
                                      forKey: Keys.loudnessCompensation)
        }
    }

    /// Audio cache LRU limit in bytes; 0 = unlimited. AudioCache reads the
    /// same defaults key at startup and receives changes from here.
    @Published var audioCacheLimit: Int64 {
        didSet {
            UserDefaults.standard.set(audioCacheLimit, forKey: Keys.audioCacheLimit)
            Task { await EngineAudioCache.shared.setLimitBytes(audioCacheLimit) }
        }
    }

    /// CoreAudio UID of the chosen output device; "" follows the system
    /// default. UID rather than the numeric AudioDeviceID, which is not
    /// stable across launches. Written by `AudioOutputController`.
    @Published var outputDeviceUID: String {
        didSet { UserDefaults.standard.set(outputDeviceUID, forKey: Keys.outputDevice) }
    }
    #endif

    /// Lock the desktop-lyrics capsule to the horizontal centre of the screen
    /// instead of the free-drag position (#48).
    @Published var desktopLyricsCentered: Bool {
        didSet { UserDefaults.standard.set(desktopLyricsCentered, forKey: Keys.desktopLyricsCentered) }
    }

    static let mainWindowAmbientBackgroundIntensityRange = 0.5...1.5

    #if os(macOS)
    /// Default song-cache ceiling, shared with `AudioCache` so the two cannot
    /// disagree about what "unset" means.
    nonisolated static let defaultAudioCacheLimit: Int64 = 2_147_483_648  // 2 GB
    #endif

    /// Artwork-tinted overlay on the main app interface.
    @Published var showMainWindowAmbientBackground: Bool {
        didSet {
            UserDefaults.standard.set(
                showMainWindowAmbientBackground,
                forKey: Keys.mainWindowAmbientBackground
            )
        }
    }

    /// Multiplier applied to the main interface's artwork tint.
    @Published var mainWindowAmbientBackgroundIntensity: Double {
        didSet {
            UserDefaults.standard.set(
                mainWindowAmbientBackgroundIntensity,
                forKey: Keys.mainWindowAmbientBackgroundIntensity
            )
        }
    }

    /// User-chosen app background photo. The file lives under
    /// `Documents/wallpapers/` (see `WallpaperStore`); only its relative
    /// name is stored here, so a container move never orphans it.
    @Published var wallpaperEnabled: Bool {
        didSet { UserDefaults.standard.set(wallpaperEnabled, forKey: Keys.wallpaperEnabled) }
    }

    /// Relative name (`wallpapers/<uuid>.<ext>`) of the current wallpaper,
    /// or "" when none was ever picked.
    @Published var wallpaperCurrent: String {
        didSet { UserDefaults.standard.set(wallpaperCurrent, forKey: Keys.wallpaperCurrent) }
    }

    nonisolated static let wallpaperBlurRange: ClosedRange<Double> = 0...30
    /// Default blur radius: 0 keeps existing wallpapers looking exactly as
    /// they did before the setting existed — a photo that was sharp stays
    /// sharp on upgrade (coordinator decision 2026-12-05; the brief's draft
    /// default of 12 would have blurred every existing wallpaper at once).
    /// The slider is there for users who want blur; 0 turns it off.
    nonisolated static let defaultWallpaperBlur: Double = 0

    /// Blur radius applied to the wallpaper photo (0…30).
    @Published var wallpaperBlur: Double {
        didSet {
            guard wallpaperBlur != oldValue else { return }
            UserDefaults.standard.set(wallpaperBlur, forKey: Keys.wallpaperBlur)
        }
    }

    #if os(iOS)
    /// Play alongside other apps' audio instead of taking over the output.
    /// Off keeps the long-form session: this app owns playback, and the lock
    /// screen, Control Center and CarPlay show the song.
    @Published var mixWithOtherApps: Bool {
        didSet { UserDefaults.standard.set(mixWithOtherApps, forKey: Keys.mixWithOtherApps) }
    }

    /// Keep the screen awake while the now-playing page is open.
    @Published var keepNowPlayingAwake: Bool {
        didSet { UserDefaults.standard.set(keepNowPlayingAwake, forKey: Keys.keepNowPlayingAwake) }
    }

    /// Shake to rotate (Phase 10, N12): shaking the phone toggles
    /// portrait / landscape, even with the orientation lock on. Off by
    /// default — enabling it takes over the shake gesture, so the system
    /// shake-to-undo stops working while it is on.
    @Published var shakeToRotate: Bool {
        didSet { UserDefaults.standard.set(shakeToRotate, forKey: Keys.shakeToRotate) }
    }

    @Published var soundEffectPreset: SoundEffectPreset {
        didSet {
            UserDefaults.standard.set(soundEffectPreset.rawValue, forKey: Keys.soundEffectPreset)
            publishSoundEffectParameters()
        }
    }

    @Published private(set) var customEqualizerGains: [Float] {
        didSet {
            let normalized = EqualizerConfiguration(gains: customEqualizerGains).gains
            guard normalized == customEqualizerGains else {
                customEqualizerGains = normalized
                return
            }
            UserDefaults.standard.set(
                normalized.map(Double.init), forKey: Keys.customEqualizerGains)
            if soundEffectPreset == .custom { publishSoundEffectParameters() }
        }
    }

    var customEqualizerConfiguration: EqualizerConfiguration {
        EqualizerConfiguration(gains: customEqualizerGains)
    }

    var isCustomEqualizerEnabled: Bool {
        soundEffectPreset == .custom
    }

    func selectSoundEffect(_ preset: SoundEffectPreset) {
        soundEffectPreset = preset
    }

    func setCustomEqualizerEnabled(_ isEnabled: Bool) {
        if isEnabled {
            soundEffectPreset = .custom
        } else if soundEffectPreset == .custom {
            soundEffectPreset = .original
        }
    }

    func updateCustomEqualizerGain(at index: Int, to value: Float) {
        guard customEqualizerGains.indices.contains(index) else { return }
        var gains = customEqualizerGains
        gains[index] = min(
            max(value, EqualizerConfiguration.gainRange.lowerBound),
            EqualizerConfiguration.gainRange.upperBound)
        customEqualizerGains = gains
        if soundEffectPreset != .custom { soundEffectPreset = .custom }
    }

    func resetCustomEqualizer() {
        customEqualizerGains = EqualizerConfiguration.flat.gains
        if soundEffectPreset != .custom { soundEffectPreset = .custom }
    }

    private func publishSoundEffectParameters() {
        SoundEffectParameterStore.publish(SoundEffectParameters(
            preset: soundEffectPreset,
            custom: customEqualizerConfiguration))
    }
    #endif

    private init() {
        let defaults = UserDefaults.standard
        audioQuality = defaults.string(forKey: Keys.quality).flatMap(AudioQuality.init) ?? .exhigh
        downloadQuality = defaults.string(forKey: Keys.downloadQuality).flatMap(DownloadQuality.init) ?? .followPlayback
        enableAudioCache = defaults.object(forKey: Keys.enableAudioCache) as? Bool ?? true
        // A size somebody chose stays chosen; the untouched default becomes automatic.
        audioCacheAutomatic = defaults.object(forKey: Keys.audioCacheAutomatic) as? Bool
            ?? (defaults.object(forKey: Keys.audioCacheSizeMB) as? Int).map { $0 == AudioCache.defaultMaximumSizeMB } ?? true
        let storedAudioCacheSizeMB = defaults.object(forKey: Keys.audioCacheSizeMB) as? Int
            ?? AudioCache.defaultMaximumSizeMB
        let normalizedAudioCacheSizeMB = Self.normalizedAudioCacheSizeMB(storedAudioCacheSizeMB)
        audioCacheSizeMB = normalizedAudioCacheSizeMB
        defaults.set(normalizedAudioCacheSizeMB, forKey: Keys.audioCacheSizeMB)
        appearance = defaults.string(forKey: Keys.appearance).flatMap(AppAppearance.init) ?? .auto
        customAccentHex = defaults.string(forKey: Keys.customAccentColor)
        nowPlayingMode = defaults.string(forKey: Keys.nowPlayingMode).flatMap(NowPlayingMode.init) ?? .immersive
        rememberedNowPlayingPage = defaults.string(forKey: Keys.rememberedNowPlayingPage).flatMap(NowPlayingPage.init) ?? .artwork
        landscapeNowPlayingStyle = defaults.string(forKey: Keys.landscapeNowPlayingStyle)
            .flatMap(LandscapeNowPlayingStyle.init) ?? .classic
        visualizerEnabled = defaults.object(forKey: Keys.visualizerEnabled) as? Bool ?? true
        visualizerMode = defaults.string(forKey: Keys.visualizerMode)
            .flatMap(VisualizerMode.init) ?? .spectrum
        visualizerPosition = defaults.string(forKey: Keys.visualizerPosition)
            .flatMap(VisualizerPosition.init) ?? .belowTitle
        smartPlaylistSort = defaults.string(forKey: Keys.smartPlaylistSort)
            .flatMap(SmartPlaylistSortOrder.init) ?? .created
        openAlbumOnArtworkClick = defaults.object(forKey: Keys.openAlbumOnArtworkClick) as? Bool ?? true
        swipeToComments = defaults.object(forKey: Keys.swipeToComments) as? Bool ?? true
        showLyricsTranslation = defaults.object(forKey: Keys.showTranslation) as? Bool ?? true
        // Carry over the old on/off romaji toggle for anyone who had it on.
        lyricsAnnotation = defaults.string(forKey: Keys.annotation).flatMap(LyricsAnnotation.init)
            ?? (defaults.bool(forKey: Keys.showRomaji) ? .romaji : .off)
        verbatimLyrics = defaults.object(forKey: Keys.verbatimLyrics) as? Bool ?? true
        // Batch leg A (2026-12-06).
        let storedLyricOffsetMs = defaults.object(forKey: Keys.lyricOffsetMs) as? Int ?? 0
        lyricOffsetMs = min(max(storedLyricOffsetMs, Self.lyricOffsetRangeMs.lowerBound),
                            Self.lyricOffsetRangeMs.upperBound)
        lyricStyle = defaults.string(forKey: Keys.lyricStyle).flatMap(LyricStyle.init) ?? .classic
        let storedTextPVTemplate = defaults.object(forKey: Keys.textPVTemplate) as? Int ?? 0
        textPVTemplate = min(max(storedTextPVTemplate, 0), Self.textPVTemplateNames.count - 1)
        lyricRenderer = defaults.string(forKey: Keys.lyricRenderer).flatMap(LyricRenderer.init) ?? .native
        backdropQuality = defaults.string(forKey: Keys.backdropQuality).flatMap(BackdropQuality.init) ?? .auto
        autoCachePlayThreshold = defaults.object(forKey: Keys.autoCachePlayThreshold) as? Int ?? 3
        similarAutoplay = defaults.object(forKey: Keys.similarAutoplay) as? Bool ?? false
        // 锁屏/灵动岛歌词默认开（2026-12-06，chen 实测不显示：默认关等于功能不存在，
        // 开关藏在设置里他不会去找；显式关过的用户仍保持关）。
        liveActivityLyrics = defaults.object(forKey: Keys.liveActivityLyrics) as? Bool ?? true
        floatingLyrics = defaults.object(forKey: Keys.floatingLyrics) as? Bool ?? false
        notificationLyrics = defaults.object(forKey: Keys.notificationLyrics) as? Bool ?? false
        airPlayLyricLatency = defaults.object(forKey: Keys.airPlayLyricLatency) as? Bool ?? true
        smartQualityMeasured = defaults.object(forKey: Keys.smartQualityMeasured) as? Bool ?? true
        hasSeenOnboarding = defaults.object(forKey: Keys.hasSeenOnboarding) as? Bool ?? false
        neteaseEAPIKey = defaults.string(forKey: Keys.neteaseEAPIKey) ?? ""
        qishuiSignURL = defaults.string(forKey: Keys.qishuiSignURL) ?? ""
        qishuiSignToken = defaults.string(forKey: Keys.qishuiSignToken) ?? ""
        autoPreferSource = defaults.object(forKey: Keys.autoPreferSource) as? Bool ?? false
        autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true
        showDesktopLyrics = defaults.object(forKey: Keys.desktopLyrics) as? Bool ?? false
        #if os(macOS)
        automixEnabled = defaults.object(forKey: Keys.automix) as? Bool ?? false
        automixTransitionsEnabled =
            defaults.object(forKey: Keys.automixTransitions) as? Bool ?? true
        automixOrderEnabled = defaults.object(forKey: Keys.automixOrder) as? Bool ?? false
        automixStemsEnabled = defaults.object(forKey: Keys.automixStems) as? Bool ?? false
        loudnessCompensationEnabled =
            defaults.object(forKey: Keys.loudnessCompensation) as? Bool ?? true
        audioCacheLimit = (defaults.object(forKey: Keys.audioCacheLimit) as? Int64)
            ?? Self.defaultAudioCacheLimit
        outputDeviceUID = defaults.string(forKey: Keys.outputDevice) ?? ""
        #endif
        desktopLyricsCentered = defaults.object(forKey: Keys.desktopLyricsCentered) as? Bool ?? false
        showMainWindowAmbientBackground = defaults.object(
            forKey: Keys.mainWindowAmbientBackground
        ) as? Bool ?? false
        let storedAmbientBackgroundIntensity = defaults.object(
            forKey: Keys.mainWindowAmbientBackgroundIntensity
        ) as? Double ?? 1
        mainWindowAmbientBackgroundIntensity = min(
            max(storedAmbientBackgroundIntensity, Self.mainWindowAmbientBackgroundIntensityRange.lowerBound),
            Self.mainWindowAmbientBackgroundIntensityRange.upperBound
        )
        wallpaperEnabled = defaults.object(forKey: Keys.wallpaperEnabled) as? Bool ?? false
        wallpaperCurrent = defaults.string(forKey: Keys.wallpaperCurrent) ?? ""
        let storedWallpaperBlur = defaults.object(forKey: Keys.wallpaperBlur) as? Double
            ?? Self.defaultWallpaperBlur
        wallpaperBlur = min(
            max(storedWallpaperBlur, Self.wallpaperBlurRange.lowerBound),
            Self.wallpaperBlurRange.upperBound
        )
        #if os(iOS)
        mixWithOtherApps = defaults.bool(forKey: Keys.mixWithOtherApps)
        keepNowPlayingAwake = defaults.bool(forKey: Keys.keepNowPlayingAwake)
        shakeToRotate = defaults.bool(forKey: Keys.shakeToRotate)
        soundEffectPreset = SoundEffectPreferences.preset(
            from: defaults, key: Keys.soundEffectPreset)
        customEqualizerGains = SoundEffectPreferences.customConfiguration(
            from: defaults, key: Keys.customEqualizerGains).gains
        publishSoundEffectParameters()
        #endif
    }
}

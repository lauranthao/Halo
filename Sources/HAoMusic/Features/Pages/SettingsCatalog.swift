import SwiftUI

/// The settings directory (catalog home, chen 2026-12-06):
/// the settings home is a directory — an account section on top, then
/// one grouped card per route group, each row a link to its sub-page —
/// instead of the one long Form it used to be. The rows that lived in
/// that Form all moved into the sub-pages below, verbatim; nothing was
/// added and nothing was removed.
///
/// Own data and search matching (titles, subtitles and keywords are
/// HAo's own; the grouping follows the catalog routes). Search
/// matches whole words against title + subtitle + keywords, like
/// the catalog filter.
enum SettingsCatalog {
    /// Groups with their items filtered to the query; an empty query
    /// returns every group. Platform-gated rows (iOS-only) are already
    /// dropped by `groups`.
    static func filteredGroups(matching query: String) -> [SettingsCatalogGroup] {
        let words = searchWords(query)
        guard !words.isEmpty else { return groups }
        return groups.compactMap { group in
            let items = group.items.filter { $0.matches(words) }
            guard !items.isEmpty else { return nil }
            return SettingsCatalogGroup(title: group.title, items: items)
        }
    }

    /// Whether the account section stays visible for this query: always
    /// on an empty query; otherwise only when the query names accounts
    /// ("账号", "登录", "平台" ...).
    static func matchesAccount(_ query: String) -> Bool {
        let words = searchWords(query)
        guard !words.isEmpty else { return true }
        let haystack = accountKeywords.joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }

    static let accountKeywords = ["账号", "登录", "平台", "account", "login"]

    private static func searchWords(_ query: String) -> [String] {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    /// All groups, with iOS-only rows dropped on macOS (their pages
    /// have no macOS content — an empty sub-page would be a dead end).
    static var groups: [SettingsCatalogGroup] {
        allGroups.map { group in
            SettingsCatalogGroup(
                title: group.title,
                items: group.items.filter { item in
                    #if os(macOS)
                    return !item.iosOnly
                    #else
                    return true
                    #endif
                })
        }
        .filter { !$0.items.isEmpty }
    }

    /// The full directory. Subtitles name what each page holds, so the
    /// home reads as a table of contents; keywords are the setting
    /// names inside, so search finds a row by its content.
    static var allGroups: [SettingsCatalogGroup] {
        // The tab-layout row is iOS-only, and #if cannot appear inside
        // an array literal, so the 界面 items are assembled first.
        var interfaceItems: [SettingsCatalogItem] = [
            SettingsCatalogItem(
                route: .general, icon: "gearshape", title: "通用",
                subtitle: "主题、强调色、壁纸、同步",
                keywords: ["主题", "强调色", "图标", "壁纸", "环境色", "同步", "菜单栏", "快捷键"]),
        ]
        #if os(iOS)
        interfaceItems.insert(
            SettingsCatalogItem(
                route: .customizeHome, icon: "rectangle.3.group", title: "标签栏",
                subtitle: "自定义首页、标签栏、音乐库",
                keywords: ["自定义首页", "标签栏", "音乐库", "推荐栏目"]),
            at: 0)
        #endif
        return [
            SettingsCatalogGroup(title: "播放器", items: [
                SettingsCatalogItem(
                    route: .playback, icon: "waveform", title: "播放",
                    subtitle: "音质、音效、播放行为",
                    keywords: ["音质", "音效", "常亮", "摇一摇", "优选", "续播", "码率", "自动续播", "实测码率"]),
                SettingsCatalogItem(
                    route: .playerAppearance, icon: "paintbrush", title: "播放器外观",
                    subtitle: "播放页模式、可视化、背景画质",
                    keywords: ["播放页模式", "横屏", "可视化", "背景画质", "封面", "专辑"]),
                SettingsCatalogItem(
                    route: .lyrics, icon: "quote.bubble", title: "歌词",
                    subtitle: "翻译、逐字、风格、提前量",
                    keywords: ["翻译", "逐字", "读音", "风格", "渲染", "提前量", "AirPlay", "评论", "文字 PV"]),
            ]),
            SettingsCatalogGroup(title: "系统歌词", items: [
                SettingsCatalogItem(
                    route: .systemPlayback, icon: "lock.display", title: "系统播放",
                    subtitle: "锁屏与灵动岛、通知歌词",
                    keywords: ["锁屏", "灵动岛", "通知", "桌面歌词"]),
                SettingsCatalogItem(
                    route: .floatingLyrics, icon: "pip", title: "悬浮歌词",
                    subtitle: "画中画悬浮歌词",
                    keywords: ["悬浮", "画中画"],
                    iosOnly: true),
            ]),
            SettingsCatalogGroup(title: "内容与存储", items: [
                SettingsCatalogItem(
                    route: .contentFeatures, icon: "switch.2", title: "功能开关",
                    subtitle: "与其他应用同时播放",
                    keywords: ["同时播放", "混音", "后台"],
                    iosOnly: true),
                SettingsCatalogItem(
                    route: .content, icon: "rectangle.stack", title: "内容",
                    subtitle: "智能歌单排序",
                    keywords: ["智能歌单", "排序"]),
                SettingsCatalogItem(
                    route: .storageSettings, icon: "internaldrive", title: "存储",
                    subtitle: "存储空间、自动缓存",
                    keywords: ["存储空间", "缓存", "下载"]),
            ]),
            SettingsCatalogGroup(title: "界面", items: interfaceItems),
            SettingsCatalogGroup(title: "关于", items: [
                SettingsCatalogItem(
                    route: .about, icon: "info.circle", title: "关于",
                    subtitle: "版本、更新、开源许可",
                    keywords: ["版本", "更新", "许可", "免责声明", "官网"]),
            ]),
        ]
    }
}

struct SettingsCatalogGroup: Identifiable {
    let title: String
    let items: [SettingsCatalogItem]

    var id: String { title }
}

struct SettingsCatalogItem: Identifiable {
    let route: SettingsView.SettingsPage
    let icon: String
    let title: String
    let subtitle: String
    let keywords: [String]
    /// Hidden on macOS: the page has no macOS content, so the row
    /// would open an empty page (a dead end).
    var iosOnly = false

    var id: SettingsView.SettingsPage { route }

    func matches(_ words: [String]) -> Bool {
        let haystack = ([title, subtitle] + keywords)
            .joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}

/// One directory row: tinted icon, title + subtitle. The chevron comes
/// from the NavigationLink in the Form — do not add another one here.
struct SettingsCatalogRow: View {
    let item: SettingsCatalogItem

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            Image(systemName: item.icon)
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.accentText)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(Theme.Typography.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(item.subtitle)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Sub-pages

/// Shared chrome for a catalog sub-page: grouped Form, transparent so
/// the settings sheet's wallpaper shows through (same rule as the
/// home), inline title. Every page below is one of these.
private struct SettingsSubPage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: () -> Content

    var body: some View {
        Form {
            content()
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// 播放：音质、音效与播放行为。Moved verbatim from the old long Form's
/// 播放设置 section (the simultaneous-playback toggle lives under
/// 功能开关 now — background mix lives with the feature switches).
struct SettingsPlaybackPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "播放") {
            Section {
                Picker("音质", selection: $settings.audioQuality) {
                    ForEach(AudioQuality.allCases) { quality in
                        Text(quality.displayName).tag(quality)
                    }
                }
                Text("无损与 Hi-Res 未开通时自动回落到可用音质")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #if os(iOS)
                NavigationLink(value: SettingsView.SettingsPage.soundEffects) {
                    HStack {
                        Text("音效")
                        Spacer()
                        Text(settings.soundEffectPreset.displayName)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityValue(settings.soundEffectPreset.displayName)
                .accessibilityIdentifier("settingsSoundEffectsButton")
                Toggle("播放页常亮", isOn: $settings.keepNowPlayingAwake)
                Toggle("摇一摇切换横竖屏", isOn: $settings.shakeToRotate)
                Text("开启后系统的摇一摇撤销将不可用")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                Toggle("播放时自动优选", isOn: $settings.autoPreferSource)
                Text("低于 Hi-Res 时自动切换到更高音质的自定义音源")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                // Batch leg A item 13 相似歌曲自动播放：default OFF; never
                // while 心动模式 / 私人漫游 / offline queue — the player
                // enforces that, this is only the switch.
                Toggle("播完自动续播相似歌曲", isOn: $settings.similarAutoplay)
                Text("心动模式、私人漫游、离线队列下不触发")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                // Batch leg A opt 6 智能音质选择：measured bitrate beats
                // the declared tier (see PlayerService.measuredQuality).
                Toggle("按实测码率显示音质", isOn: $settings.smartQualityMeasured)
                Text("按实际码率定档位，不轻信平台标注")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
            .listRowBackground(Color.clear)
            #if os(macOS)
            AutoMixSettingsSection()
            #endif
        }
    }
}

/// 播放器外观：播放页模式、可视化、背景画质。The 播放页 section and
/// the player backdrop-quality picker (formerly in 背景）.
struct SettingsPlayerAppearancePage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "播放器外观") {
            Section("播放页") {
                #if os(macOS)
                // macOS only renders two now-playing layouts — 黑胶 and the
                // regular page; the iOS 沉浸/简洁 options all fall back to the
                // regular page here, so offering four was misleading (#105).
                // Map any non-vinyl value onto 经典模式 so a stored default (e.g.
                // 沉浸模式) still shows a valid selection.
                Picker("播放页模式", selection: Binding(
                    get: { settings.nowPlayingMode == .vinyl ? .vinyl : .classic },
                    set: { settings.nowPlayingMode = $0 }
                )) {
                    Text(NowPlayingMode.vinyl.displayName).tag(NowPlayingMode.vinyl)
                    Text(NowPlayingMode.classic.displayName).tag(NowPlayingMode.classic)
                }
                #else
                Picker("播放页模式", selection: $settings.nowPlayingMode) {
                    ForEach(NowPlayingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("横屏播放页样式", selection: $settings.landscapeNowPlayingStyle) {
                    ForEach(LandscapeNowPlayingStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                #endif
                // Audio visualizer (Phase 4, 0.2.0; regrouped Phase 7).
                Toggle("显示可视化", isOn: $settings.visualizerEnabled)
                Picker("可视化模式", selection: $settings.visualizerMode) {
                    ForEach(VisualizerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .disabled(!settings.visualizerEnabled)
                Picker("可视化位置", selection: $settings.visualizerPosition) {
                    ForEach(VisualizerPosition.allCases) { position in
                        Text(position.displayName).tag(position)
                    }
                }
                .disabled(!settings.visualizerEnabled)
                Toggle("点击封面打开专辑", isOn: $settings.openAlbumOnArtworkClick)
            }
            .listRowBackground(Color.clear)
            Section("背景画质") {
                // Batch leg A opt 1 背景渲染画质：自动档跟随低电量 /
                // 发热状态降档（见 NowPlayingBackdropView）。
                Picker("播放器背景画质", selection: $settings.backdropQuality) {
                    ForEach(BackdropQuality.allCases) { quality in
                        Text(quality.displayName).tag(quality)
                    }
                }
                Text("自动：低电量或手机发热时自动降到低画质")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// 歌词：in-app lyric settings. The system-level lyric outputs
/// (lock screen, notifications, desktop, floating window) live under
/// 系统播放 / 悬浮歌词, not here.
struct SettingsLyricsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "歌词") {
            Section {
                #if os(iOS)
                Toggle("左滑歌词查看评论", isOn: $settings.swipeToComments)
                Text("关闭后仍可在播放页菜单中「查看评论」")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #endif
                Toggle("显示歌词翻译", isOn: $settings.showLyricsTranslation)
                Toggle("逐字歌词（卡拉OK）", isOn: $settings.verbatimLyrics)
                Picker("日文歌词读音", selection: $settings.lyricsAnnotation) {
                    ForEach(LyricsAnnotation.allCases) { annotation in
                        Text(annotation.displayName).tag(annotation)
                    }
                }
                // Batch leg A (2026-12-06): lyric style / renderer / offset.
                Picker("歌词风格", selection: $settings.lyricStyle) {
                    ForEach(LyricStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                if settings.lyricStyle == .textPV {
                    Picker("文字 PV 模板", selection: $settings.textPVTemplate) {
                        ForEach(SettingsManager.textPVTemplateNames.indices, id: \.self) { index in
                            Text(SettingsManager.textPVTemplateNames[index]).tag(index)
                        }
                    }
                }
                Picker("歌词渲染", selection: $settings.lyricRenderer) {
                    ForEach(LyricRenderer.allCases) { renderer in
                        Text(renderer.displayName).tag(renderer)
                    }
                }
                HStack {
                    Text("歌词提前量")
                    Spacer()
                    Text(lyricOffsetLabel)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Stepper("歌词提前量", value: $settings.lyricOffsetMs,
                        in: SettingsManager.lyricOffsetRangeMs,
                        step: SettingsManager.lyricOffsetStepMs)
                    .labelsHidden()
                Text("蓝牙耳机、AirPlay 延迟大时管用")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #if os(iOS)
                // Batch leg A opt 3 AirPlay 歌词延迟自动对齐。
                Toggle("AirPlay 时按输出延迟对齐歌词", isOn: $settings.airPlayLyricLatency)
                #endif
            }
            .listRowBackground(Color.clear)
        }
    }

    /// Lyric offset label (batch leg A item 14): "关闭" / "提前 200ms" / "延后 150ms".
    private var lyricOffsetLabel: String {
        let ms = settings.lyricOffsetMs
        if ms == 0 { return "关闭" }
        return ms > 0 ? "提前 \(ms)ms" : "延后 \(-ms)ms"
    }
}

/// 系统播放：lyrics the system shows outside the app — lock screen /
/// Dynamic Island, notification banner, desktop lyrics on macOS.
struct SettingsSystemPlaybackPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "系统播放") {
            Section {
                #if os(iOS)
                // Batch leg A item 5 实时活动 / 灵动岛歌词（iOS 16.2+；
                // 16.1 及以下不显示这个开关，不留点了没反应的死控件）。
                if #available(iOS 16.2, *) {
                    Toggle("锁屏与灵动岛显示歌词", isOn: $settings.liveActivityLyrics)
                }
                // Batch leg A item 7 通知歌词：打开时才请求通知权限，
                // 播放本身从不弹窗要权限。
                Toggle("通知栏显示当前歌词", isOn: $settings.notificationLyrics)
                    .onChange(of: settings.notificationLyrics) { newValue in
                        if newValue { LyricsNotificationController.shared.requestAuthorization() }
                    }
                #endif
                #if os(macOS)
                Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
                if settings.showDesktopLyrics {
                    Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered)
                }
                #endif
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// 悬浮歌词（画中画）：the floating-lyrics switch, iOS only. The
/// switch stays in sync with the real PiP state both ways (see
/// FloatingLyricsController's delegate callbacks).
struct SettingsFloatingLyricsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "悬浮歌词") {
            Section {
                #if os(iOS)
                Toggle("悬浮窗歌词（画中画）", isOn: $settings.floatingLyrics)
                    .onChange(of: settings.floatingLyrics) { newValue in
                        let controller = FloatingLyricsController.shared
                        if newValue, !controller.isActive { controller.toggle() }
                        else if !newValue, controller.isActive { controller.toggle() }
                    }
                Text("需正在播放")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// 功能开关：feature switches that are not playback, lyrics or
/// appearance. Today that is background mix (it lives with the
/// feature switches too): playing together with other apps.
struct SettingsContentFeaturesPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "功能开关") {
            Section {
                #if os(iOS)
                Toggle("允许与其他应用同时播放", isOn: $settings.mixWithOtherApps)
                Text("锁屏、控制中心与车载将不显示播放的歌曲")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// 内容：smart playlists.
struct SettingsContentPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "内容") {
            Section {
                Picker("智能歌单排序", selection: $settings.smartPlaylistSort) {
                    ForEach(SmartPlaylistSortOrder.allCases) { order in
                        Text(order.displayName).tag(order)
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// 存储：storage space and the play-count auto-cache.
struct SettingsStoragePage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsSubPage(title: "存储") {
            Section {
                NavigationLink(value: SettingsView.SettingsPage.storage) {
                    Label("存储空间", systemImage: "internaldrive")
                }
                // Batch leg A opt 5 按播放次数自动缓存：0 = 关闭。
                HStack {
                    Text("播放几次后自动缓存")
                    Spacer()
                    Text(autoCacheLabel)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Stepper("播放几次后自动缓存", value: $settings.autoCachePlayThreshold, in: 0...10, step: 1)
                    .labelsHidden()
                Text("Wi-Fi 下自动下载；0 为关闭。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
        }
    }

    /// Auto-cache threshold label (batch leg A opt 5): "关闭" / "3 次".
    private var autoCacheLabel: String {
        let threshold = settings.autoCachePlayThreshold
        return threshold == 0 ? "关闭" : "\(threshold) 次"
    }
}

/// 通用：appearance (theme, accent, app icon), background (ambient
/// colour, wallpaper) and iCloud sync — the app-level settings that
/// belong to no player or content page. The macOS menu-bar toggle and
/// shortcuts link live here too.
struct SettingsGeneralPage: View {
    @EnvironmentObject private var settings: SettingsManager
    #if os(macOS)
    @AppStorage(SettingsManager.Keys.menuBarPlayer) private var showMenuBarPlayer = false
    #endif

    var body: some View {
        SettingsSubPage(title: "通用") {
            Section("外观") {
                Picker("主题", selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                // 强调色 (chen 2026-12-02): the app's accent — play buttons,
                // selected states, highlights, progress. Default red; a custom
                // color re-tints the whole app at once. Destructive actions
                // stay red (Theme.destructive does not follow the accent).
                ColorPicker("强调色", selection: Binding(
                    get: { settings.accentColor },
                    set: { settings.customAccentHex = $0.toHexString() }
                ), supportsOpacity: false)
                HStack(spacing: 14) {
                    ForEach(Theme.accentPresets, id: \.hex) { preset in
                        Button {
                            settings.customAccentHex = preset.hex
                        } label: {
                            Circle()
                                .fill(Color(hex: preset.hex) ?? .clear)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle().stroke(Color.primary, lineWidth: 2)
                                        .opacity(
                                            (settings.customAccentHex?.uppercased() == preset.hex
                                                || (settings.customAccentHex == nil
                                                    && preset.hex == Theme.defaultAccentHex))
                                                ? 1 : 0
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.name)
                    }
                    if settings.hasCustomAccent {
                        Button("恢复默认") { settings.customAccentHex = nil }
                            .font(Theme.Typography.caption)
                    }
                }
                #if os(iOS)
                // App 图标 (chen 2026-12-04): six presets, A1 primary.
                AppIconPickerSection()
                    .listRowBackground(Color.clear)
                #endif
            }
            .listRowBackground(Color.clear)

            Section("背景") {
                Toggle("主界面环境色", isOn: $settings.showMainWindowAmbientBackground)
                if settings.showMainWindowAmbientBackground {
                    VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                        HStack {
                            Text("背景色强度")
                            Spacer()
                            Text("\(Int(settings.mainWindowAmbientBackgroundIntensity * 100))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: $settings.mainWindowAmbientBackgroundIntensity,
                            in: SettingsManager.mainWindowAmbientBackgroundIntensityRange,
                            step: 0.1
                        )
                        HStack {
                            Text("50%")
                            Spacer()
                            Text("150%")
                        }
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }
                }
                #if os(iOS)
                NavigationLink(value: SettingsView.SettingsPage.wallpaper) {
                    HStack {
                        Text("壁纸")
                        Spacer()
                        Text(wallpaperSummary)
                            .foregroundStyle(.secondary)
                    }
                }
                #endif
            }
            .listRowBackground(Color.clear)

            SyncSettingsSection()

            Section("服务密钥") {
                SecureField("网易 EAPI 密钥", text: $settings.neteaseEAPIKey)
                    .textContentType(.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Text("网易登录、播放地址与账号功能需要 EAPI 签名。本应用不自带密钥，不填则网易功能不可用。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                TextField("汽水签名服务地址", text: $settings.qishuiSignURL)
                    .textContentType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                SecureField("汽水签名 Token", text: $settings.qishuiSignToken)
                    .textContentType(.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Text("汽水搜索、播放与收藏需要签名服务。本应用不自带签名服务，不填则汽水功能不可用。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)

            #if os(macOS)
            Section {
                Toggle("在菜单栏显示", isOn: $showMenuBarPlayer)
                NavigationLink(value: SettingsView.SettingsPage.shortcuts) {
                    Label("快捷键", systemImage: "keyboard")
                }
            }
            #endif
        }
    }

    /// "已开启" / "已关闭" / "未设置" for the wallpaper row.
    private var wallpaperSummary: String {
        if settings.wallpaperEnabled { return "已开启" }
        return settings.wallpaperCurrent.isEmpty ? "未设置" : "已关闭"
    }
}

/// 关于：version, update checks, project links, licenses and the
/// disclaimer. Owns the disclaimer sheet state (it used to live on
/// the settings home).
struct SettingsAboutPage: View {
    @State private var showsDisclaimer = false

    var body: some View {
        SettingsSubPage(title: "关于") {
            AboutSections(
                info: HAoAboutInfo(version: appVersion, build: appBuild ?? "—"),
                showsDisclaimer: $showsDisclaimer
            )
        }
        .sheet(isPresented: $showsDisclaimer) { DisclaimerView().sheetWallpaperBackground() }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    private var appBuild: String? {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    }
}

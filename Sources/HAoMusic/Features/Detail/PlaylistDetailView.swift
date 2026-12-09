import SwiftUI

struct PlaylistDetailView: View {
    let playlistID: Int
    var isLikedList = false
    var recommendationContext: RecommendationContext?
    /// Which platform this playlist belongs to (Phase 5): nil = the
    /// current platform (every link that does not switch). A set provider
    /// scopes the detail + track loads to that platform, so a QQ playlist
    /// opened while the base is NetEase loads from QQ, not NetEase.
    var pageProvider: MusicProvider?

    @StateObject private var model: PlaylistContent
    @ObservedObject private var downloads = DownloadManager.shared
    /// The page provider's login id lives on the account manager (via
    /// AggregateMode), not on the base AccountStore — so the view
    /// observes it too: a late settle of a non-base login recomputes
    /// the body, the refresh key restarts the load under the settled
    /// scope, and the queue gate re-evaluates.
    @ObservedObject private var musicAccounts = MusicAccountManager.shared
    // This page only sends playback commands; individual rows observe playback.
    private let player = PlayerService.shared
    @EnvironmentObject private var account: AccountStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.openLogin) private var openLogin
    @State private var showFullDescription = false
    @State private var isSubscribing = false
    @State private var showDeleteConfirm = false
    /// 私信分享（batch 腿 B，功能第 4 项）：歌单发私信 / 转发到动态。
    @State private var showMessageShare = false
    /// Multi-select download (batch leg A item 17): the checkbox rows
    /// come from `TrackListView.selection`; entering or leaving clears
    /// the set, so a stale checked set never survives into the next entry.
    @State private var isSelecting = false
    @State private var selectedIDs: Set<Int> = []
    /// The detail load's refresh gate: a restart within 300s with the
    /// same key is a no-op.
    @State private var refreshGate = PanelRefreshGate()
    @Environment(\.dismiss) private var dismiss

    init(playlistID: Int, isLikedList: Bool = false, recommendationContext: RecommendationContext? = nil,
         pageProvider: MusicProvider? = nil) {
        self.playlistID = playlistID
        self.isLikedList = isLikedList
        self.recommendationContext = recommendationContext
        self.pageProvider = pageProvider
        if let pageProvider {
            _model = StateObject(wrappedValue: PlaylistContent(
                playlistID: playlistID,
                accountScope: { "\(pageProvider.rawValue):\(AggregateMode.shared.userID(of: pageProvider) ?? "guest")" },
                detailLoader: { id in
                    try await MusicProviderContext.scope(pageProvider) {
                        if id < 0 { return try await PlatformMusicAPI.shared.playlistDetail(id: id) }
                        return try await MusicAPI.playlistDetail(id: id)
                    }
                },
                tracksLoader: { ids in
                    try await MusicProviderContext.scope(pageProvider) {
                        try await MusicAPI.songDetails(ids: ids)
                    }
                }))
        } else {
            _model = StateObject(wrappedValue: PlaylistContent(playlistID: playlistID))
        }
    }

    private var isOwnPlaylist: Bool {
        model.detail?.creator?.userId == account.profile?.userId
    }

    private var isCompact: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .phone || horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    /// The in-list search is permanent on iOS (macOS keeps its search field
    /// in the action row).
    private var supportsPlaylistSearch: Bool {
        #if os(iOS)
        return model.detail != nil
        #else
        return false
        #endif
    }

    private var isSearching: Bool { TrackSearch.query(model.filter) != nil }

    var body: some View {
        TrackListScrollView(trackIDs: model.filteredTracks.map(\.id)) {
            headerContent
        } rows: { layout in
            trackList(model.filteredTracks, layout: layout)
                .padding(.horizontal, Theme.Layout.trackListInset)
        } footer: {
            // Same bottom breathing as the home page: a section gap
            // above the clearance spacer, contentInset − 8 below it.
            VStack(spacing: Theme.Layout.sectionSpacing) {
                if let detail = model.detail {
                    playlistStatus(detail)
                }
                if isSelecting {
                    // Room for the multi-select bar, so the last rows
                    // scroll clear of it (the clearance spacer below
                    // only covers the mini player / tab bar).
                    Color.clear.frame(height: TrackMultiSelectBar.reservedHeight)
                }
                PlayerClearanceSpacer()
            }
            .padding(.bottom, Theme.Layout.contentInset - 8)
        }
        .id("playlistTop")
        #if os(macOS)
        .navigationTitle(model.detail?.name ?? String(localized: "歌单"))
        #else
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        #endif
        // The trigger key carries the model's own scope: the gate key
        // alone can only block re-entry, it cannot trigger a load — so
        // when the account settles late, the key itself must change for
        // the task to re-run. The scope here is the page provider's own
        // (cross-platform pages load under the page account, not the base
        // account), and the refresh context carries the base scope too.
        .panelRefresh(key: "playlist:\(playlistID):\(model.currentScope ?? "pending"):\(account.libraryRevision):\(downloads.network.isKnown):\(downloads.network.connected)") {
            await loadPlaylist(force: $0)
        }
        .toolbar {
            if model.errorMessage != nil, downloads.network.connected, model.detail != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await loadPlaylist() } } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("重试")
                        .help("重试")
                }
            }
            if model.detail != nil, !model.tracks.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(isSelecting ? "完成" : "多选") { toggleSelectionMode() }
                        .accessibilityIdentifier("playlistMultiSelectButton")
                }
            }
        }
        .detailArtworkBackground(tintCoverURL)
        .trackMultiSelectBar(isSelecting: isSelecting, tracks: model.filteredTracks,
                             selectedIDs: $selectedIDs, owner: "playlist:\(playlistID)",
                             name: model.detail?.name ?? String(localized: "歌单")) {
            exitSelectionMode()
        }
        // Landscape Cover Flow (Phase 9, N11): the page's full track
        // list, in the order the page shows it — NOT the playable-only
        // queue. The playable filter drops every fee=1 song for a user
        // with no VIP, so a QQ/Kugou playlist of popular songs published
        // an empty queue and the flow never appeared. Tapping a cover
        // plays through the same resolution chain as tapping the row in
        // the portrait list (direct, then the unlock sources), so an
        // unplayable-here song behaves exactly like it does in the list.
        // The Play button and shuffle keep using `playable`.
        // The queue is only offered once the load's scope matches the
        // scope this model loads with: while the scopes differ the row
        // publishes an empty queue, and the settled reload publishes
        // the filled list, so the row is guaranteed a late publish
        // after the scope is stable. The scope compared against is the
        // model's own load scope — for a same-platform page it is the
        // base scope, so the NetEase behaviour is unchanged; for a
        // cross-platform page the load's account is the page provider,
        // and keying on the base account would keep the gate false
        // forever, so a successfully loaded playlist would publish an
        // empty queue. The portrait list itself is NOT gated — it keeps
        // its tracks on screen during the reload.
        .phoneCoverFlow(title: model.detail?.name ?? "", tracks: model.loadedScope == model.currentScope ? model.orderedTracks : [],
                        isLoading: model.isLoading, cover: model.detail?.coverImgUrl,
                        source: model.detail?.playSource ?? .playlist(playlistID),
                        context: .playlist(id: playlistID, name: model.detail?.name ?? ""))
    }

    /// Enters or leaves multi-select download (item 17); either way
    /// the checked set is cleared first.
    private func toggleSelectionMode() {
        withAnimation(AppAnimation.spring) {
            isSelecting.toggle()
            selectedIDs.removeAll()
        }
    }

    private func exitSelectionMode() {
        withAnimation(AppAnimation.spring) {
            isSelecting = false
            selectedIDs.removeAll()
        }
    }

    private func loadPlaylist(force: Bool = true) async {
        // The refresh gate: a restart within 300s with the same key is
        // a no-op, so a scope or network flap cannot restart a slow
        // platform's load from zero. The task path passes force: false
        // (via panelRefresh); retries pass the default true. The key
        // carries the playlist, the account scope, the library revision
        // and the offline flag, so library changes (subscribe / delete /
        // rename / like) change the key and the next trigger is not a
        // no-op. The offline flag is the same expression the old
        // allowNetwork used: unknown network counts as online.
        // The key's scope is the model's own load scope: for a
        // same-platform page it is the base scope, so nothing changes;
        // for a cross-platform page the load's account is the page
        // provider, and keying on the base account would let a fresh
        // success under one page account suppress a load under another.
        // Same identity fix as the phoneCoverFlow gate.
        let isOffline = downloads.network.isKnown && !downloads.network.connected
        let key = "\(playlistID):\(model.currentScope ?? "pending"):\(account.libraryRevision):\(isOffline)"
        guard let ticket = refreshGate.begin(key: key, lifetime: 300, force: force) else { return }
        let allowNetwork = !isOffline
        await model.load(allowNetwork: allowNetwork,
                         summary: account.userPlaylists.first { $0.id == playlistID })
        refreshGate.finish(ticket, success: allowNetwork && model.errorMessage == nil && model.detail != nil)
    }

    @ViewBuilder
    private var headerContent: some View {
        // Same identity fix as the phoneCoverFlow gate: the scope
        // compared against must be the model's own load scope, not the
        // base account's scope — on a cross-platform page the old test
        // was false forever, so a successfully loaded playlist showed
        // its loading state here instead of its header.
        if model.loadedScope == model.currentScope, let detail = model.detail {
            if isCompact {
                compactHeader(detail)
                    .padding(.top, Theme.Layout.pageTopPadding)
            } else {
                regularHeader(detail)
                    .padding(.horizontal, Theme.Layout.contentInset)
                    .padding(.top, Theme.Spacing.component)
            }

            #if os(iOS)
            if supportsPlaylistSearch && TrackSearch.query(model.filter) != nil {
                SongSearchSummary(
                    count: model.filteredTracks.count,
                    isSettled: !model.isLoadingMore && model.errorMessage == nil,
                    onClear: { model.filter = "" },
                    horizontalPadding: Theme.Layout.contentInset
                )
            }
            #endif
        } else if model.isLoading {
            if isCompact {
                PlaylistHeader(filter: $model.filter, placeholder: String(localized: "在歌单中搜索")) {
                    PlaylistDetailHero(coverURL: nil, title: "", subtitle: nil, avatarURL: nil,
                                       metadataText: nil, isLoading: true) { EmptyView() }
                }
                .padding(.top, Theme.Layout.pageTopPadding)
            } else {
                DetailWideHeader(coverURL: nil, isLoading: true, title: "") { EmptyView() }
                    .padding(.horizontal, Theme.Layout.contentInset)
                    .padding(.top, Theme.Spacing.component)
            }
        } else if let message = model.errorMessage {
            ErrorStateView(message: message) {
                Task { await loadPlaylist() }
            }
            .frame(minHeight: 400)
        } else {
            EmptyStateView(icon: "music.note.list", title: "无法载入歌单")
                .frame(minHeight: 400)
        }
    }

    private func trackList(_ tracks: [Track], layout: TrackListView.Layout = .stack) -> some View {
        TrackListView(
            tracks: tracks,
            privileges: model.privileges,
            source: model.detail?.playSource ?? .playlist(playlistID),
            context: model.detail.map { .playlist(id: playlistID, name: $0.name) },
            removableFromPlaylistID: isOwnPlaylist ? playlistID : nil,
            onRemoved: { track in Task { await model.remove(track) } },
            recommendationContext: recommendationContext,
            onRecommendationReplaced: { model.replaceRecommendation($0, with: $1) },
            selection: isSelecting ? $selectedIDs : nil,
            layout: layout,
            // A search result plays the whole playlist from that song.
            queue: model.orderedTracks
        )
    }

    /// One status line, whatever the state: loading, empty or partially
    /// loaded. The toolbar retry covers a failed load; there is no second
    /// status block.
    @ViewBuilder
    private func playlistStatus(_ detail: PlaylistDetail) -> some View {
        if model.isLoading || model.isLoadingMore {
            HStack {
                Spacer()
                ProgressView().controlSize(.small)
                Text(isSearching ? String(localized: "正在加载歌单，搜索结果会继续更新…")
                                 : String(localized: "正在加载歌单…"))
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, Theme.Spacing.control)
        } else if model.tracks.isEmpty {
            Text(detail.trackCount == 0 ? String(localized: "歌单暂无歌曲") : String(localized: "联网后载入歌曲"))
                .font(Theme.Typography.secondary)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Layout.emptyStateInset)
        } else if model.tracks.count < detail.trackCount {
            Text("已载入 \(model.tracks.count)/\(detail.trackCount) 首")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    /// The cover the page shows. The liked list's server cover is NetEase's
    /// white-heart art, so the page uses the first song's album cover
    /// instead (precedent: HomeViewModel.dailyFirstCover).
    private var heroCoverURL: String? {
        guard isLikedList, let first = playable.first?.album.picUrl else {
            return model.detail?.coverImgUrl
        }
        return first
    }

    /// The tint source (2026-12-06, chen: 歌单跟第一首封面颜色变):
    /// the first song's album cover. Falls back to the playlist cover
    /// when the first song has none — the same source
    /// DownloadedMusicView already tints from — and to no tint (the
    /// wallpaper shows) when there is no cover at all. The first song
    /// in playlist order, not the first playable one: the tint must
    /// not move when the unlock setting changes which songs are
    /// playable, and it must not move while the user searches.
    private var tintCoverURL: String? {
        if let first = model.orderedTracks.first?.album.picUrl, !first.isEmpty {
            return first
        }
        return model.detail?.coverImgUrl
    }

    // MARK: - Compact (Mobile) Header

    // Hero: search bar above a large centred cover, creator row,
    // counts, then the star / 播放 / more row.
    private func compactHeader(_ detail: PlaylistDetail) -> some View {
        PlaylistHeader(filter: $model.filter, placeholder: String(localized: "在歌单中搜索")) {
            PlaylistDetailHero(
                coverURL: heroCoverURL,
                title: isLikedList ? String(localized: "我喜欢的音乐") : detail.name,
                subtitle: creatorName(for: detail),
                avatarURL: detail.creator?.avatarUrl,
                metadataText: "\(detail.trackCount) 首歌曲 · \(Formatters.playCount(detail.playCount)) 次播放",
                provider: pageProvider ?? MusicProviderContext.shared.current,
                showsAvatar: detail.creator != nil
            ) {
                PlaylistPrimaryActions(
                    isSaved: detail.subscribed,
                    canSave: account.isLoggedIn && !isOwnPlaylist,
                    canPlay: !playable.isEmpty,
                    isSaving: isSubscribing,
                    onToggleSaved: { toggleSubscribe(detail) },
                    onPlayAll: {
                        player.play(tracks: playable, source: detail.playSource,
                                    context: model.detail.map { .playlist(id: playlistID, name: $0.name) })
                    },
                    onShuffle: { playShuffled() },
                    canShuffle: !playable.isEmpty,
                    shareText: detailShareText,
                    showsSaveButton: !isOwnPlaylist && account.isLoggedIn,
                    saveAccessibilityLabel: detail.subscribed ? String(localized: "取消收藏歌单") : String(localized: "收藏歌单")
                ) {
                    Menu {
                        if let description = detail.description, !description.isEmpty {
                            Button { showFullDescription = true } label: {
                                Label("歌单简介", systemImage: "text.alignleft")
                            }
                        }
                        if isLikedList {
                            Button(action: startHeartbeat) {
                                Label("心动模式", systemImage: "heart.circle")
                            }
                            .disabled(playable.isEmpty)
                        }
                        if isOwnPlaylist, !isLikedList {
                            Button("删除歌单", role: .destructive) { showDeleteConfirm = true }
                        }
                        Menu {
                            Picker("排序方式", selection: $model.sortOrder) {
                                ForEach(PlaylistTrackSort.allCases, id: \.self) { order in
                                    Text(LocalizedStringKey(order.rawValue)).tag(order)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        } label: {
                            Label("排序方式", systemImage: "arrow.up.arrow.down")
                        }
                        DownloadCollectionButton(tracks: model.tracks, owner: "playlist:\(playlistID)",
                                                 name: detail.name, enabled: model.canDownloadAll,
                                                 menuPresentation: true)
                        // 私信分享（batch 腿 B，功能第 4 项）：只对网易
                        // 歌单开放（平台歌单是负数 id，在网易侧无意义），
                        // 未登录时点它弹统一登录 sheet，绝不留死入口。
                        // 只在网易云平台下显示（2026-12-06，chen：其他
                        // 平台不要加私信选项）。
                        if MusicProviderContext.shared.current == .netease, playlistID > 0 {
                            Button {
                                if MusicClient.shared.isLoggedIn {
                                    showMessageShare = true
                                } else {
                                    openLogin()
                                }
                            } label: {
                                Label("发私信", systemImage: "bubble.left.and.bubble.right")
                            }
                        }
                    } label: {
                        PlaylistMoreLabel()
                    }
                    .accessibilityLabel("更多操作")
                }
            }
        }
        .sheet(isPresented: $showFullDescription) {
            NavigationStack {
                ScrollView {
                    Text(detail.description ?? "")
                        .font(Theme.Typography.secondary)
                        .padding(Theme.Spacing.section)
                }
                .navigationTitle("歌单简介")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("完成") { showFullDescription = false }
                    }
                }
            }
            // Sheets had no wallpaper at all (2026-12-06 sheet-wallpaper leg).
            .sheetWallpaperBackground()
        }
        .sheet(isPresented: $showMessageShare) {
            MessageShareSheet(resource: .playlist(
                id: playlistID,
                name: isLikedList ? String(localized: "我喜欢的音乐") : detail.name,
                coverURL: detail.coverImgUrl,
                creatorName: creatorName(for: detail)))
        }
        .alert("删除歌单", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) { deletePlaylist() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定要删除“\(detail.name)”吗？")
        }
    }

    /// Creator display name, or nil when the service gives no creator:
    /// the hero hides the subtitle row instead of inventing one (the old
    /// fallback claimed every creator-less playlist was "网易云音乐",
    /// which is wrong on QQ / 酷狗 / 汽水 / 波点).
    private func creatorName(for detail: PlaylistDetail) -> String? {
        guard let nickname = detail.creator?.nickname, !nickname.isEmpty else { return nil }
        return nickname
    }

    private func deletePlaylist() {
        Task {
            do {
                try await MusicAPI.deletePlaylist(id: playlistID)
                await account.refreshLibrary()
                ToastCenter.shared.show(String(localized: "歌单已删除"))
                dismiss()
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    // MARK: - Regular (Desktop / iPad) Header

    private func regularHeader(_ detail: PlaylistDetail) -> some View {
        DetailWideHeader(
            coverURL: heroCoverURL,
            eyebrow: String(localized: "歌单"),
            provider: pageProvider ?? MusicProviderContext.shared.current,
            title: detail.name,
            creatorName: creatorName(for: detail),
            creatorAvatarURL: detail.creator?.avatarUrl,
            metadataText: "\(detail.trackCount) 首 · \(Formatters.playCount(detail.playCount)) 次播放 · 更新于 \(Formatters.date(fromMS: detail.updateTime))",
            description: detail.description
        ) {
            actionRow(detail)
        }
    }

    private func actionRow(_ detail: PlaylistDetail) -> some View {
        HStack(spacing: Theme.Spacing.small) {
            DetailPlayButton(disabled: playable.isEmpty) {
                player.play(tracks: playable, source: detail.playSource,
                            context: .playlist(id: playlistID, name: detail.name))
            }

            DetailSecondaryButton(title: String(localized: "随机播放"), systemImage: "shuffle",
                                  disabled: playable.isEmpty) {
                playShuffled()
            }

            if isLikedList {
                DetailSecondaryButton(title: String(localized: "心动模式"), systemImage: "heart.circle") {
                    startHeartbeat()
                }
            } else if !isOwnPlaylist, account.isLoggedIn {
                DetailSecondaryButton(
                    title: detail.subscribed ? String(localized: "已收藏") : String(localized: "收藏"),
                    systemImage: detail.subscribed ? "checkmark" : "plus"
                ) {
                    toggleSubscribe(detail)
                }
            }

            downloadButton(detail)

            DetailShareButton(shareText: detailShareText)

            // 私信分享（batch 腿 B，功能第 4 项）：宽屏头部的同款
            // 入口，与窄屏头部更多菜单里的那一项是同一个 sheet。
            // 只在网易云平台下显示（2026-12-06，chen：其他平台不要加
            // 私信选项）。
            if MusicProviderContext.shared.current == .netease, playlistID > 0 {
                DetailSecondaryButton(title: String(localized: "发私信"), systemImage: "bubble.left.and.bubble.right") {
                    if MusicClient.shared.isLoggedIn {
                        showMessageShare = true
                    } else {
                        openLogin()
                    }
                }
            }

            #if os(macOS)
            Spacer()

            ListFilterField(placeholder: "搜索歌单内歌曲", text: $model.filter)
            #endif
        }
    }

    /// 随机播放：开随机队列（若未开），从一首随机歌起播，之后按随机
    /// 顺序走。只用 PlayerService 已有的 toggleShuffle / play，不碰 Core。
    private func playShuffled() {
        guard !playable.isEmpty else { return }
        if !player.shuffleEnabled { player.toggleShuffle() }
        player.play(tracks: playable, source: model.detail?.playSource ?? .playlist(playlistID),
                    startAt: playable.randomElement(),
                    context: model.detail.map { .playlist(id: playlistID, name: $0.name) })
    }

    /// 分享文案：真实标题、曲数、创作者（有才写）；链接只在网易
    /// 平台时附网易歌单页，其他平台的 id 在网易站上无对应页，不附。
    private var detailShareText: String {
        let title = isLikedList ? String(localized: "我喜欢的音乐") : (model.detail?.name ?? String(localized: "歌单"))
        var text = title
        if let detail = model.detail {
            text += " · \(detail.trackCount) 首歌曲"
            if let creator = creatorName(for: detail) { text += " · \(creator)" }
        }
        if account.provider == .netease, playlistID > 0,
           let url = Upstream.webURL("/#/playlist?id=\(playlistID)") {
            text += "\n\(url.absoluteString)"
        }
        return text
    }

    private var playable: [Track] {
        let tracks = model.orderedTracks
        return tracks.filter { track in
            downloads.offlineTracksByID[track.id] != nil || track.playability(privilege: model.privileges[track.id],
                           isLoggedIn: account.isLoggedIn,
                           vipType: account.vipType) == .playable
        }
    }

    private func startHeartbeat() {
        Task {
            guard let seed = playable.randomElement() else { return }
            do {
                let tracks = try await MusicAPI.intelligenceList(songID: seed.id, playlistID: playlistID)
                guard !tracks.isEmpty else {
                    ToastCenter.shared.show(String(localized: "心动模式暂时不可用"))
                    return
                }
                player.play(tracks: tracks, source: .playlist(playlistID), context: .heartbeat)
                ToastCenter.shared.show(String(localized: "已开启心动模式"))
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private func toggleSubscribe(_ detail: PlaylistDetail) {
        guard !isSubscribing else { return }
        isSubscribing = true
        Task {
            defer { isSubscribing = false }
            do {
                try await MusicAPI.subscribePlaylist(id: detail.id, subscribe: !detail.subscribed)
                model.detail?.subscribed.toggle()
                await account.refreshLibrary()
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private func downloadButton(_ detail: PlaylistDetail, compact: Bool = false) -> some View {
        DownloadCollectionButton(tracks: model.tracks, owner: "playlist:\(playlistID)", name: detail.name,
                                 enabled: model.canDownloadAll, compact: compact)
            .accessibilityHint("等待歌单完整加载后下载全部歌曲")
    }
}

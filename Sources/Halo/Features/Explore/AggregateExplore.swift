// AggregateExplore.swift — the aggregate explore page's model: merged
// categories from every browsing platform, per-category loading round by
// round from all its platforms at once, and the all-platform toplists shelf.
import Combine
import Foundation

/// One kind of playlist, gathered from every platform that offers it.
struct ExploreCategory: Identifiable, Equatable {
    struct Source: Hashable {
        let provider: MusicProvider
        let feed: ExploreFeed
    }

    let title: String
    var sources: [Source]
    var id: String { title }

    private static let neteaseStyles = [
        "华语", "流行", "摇滚", "民谣", "电子", "轻音乐", "说唱", "爵士", "古典",
        "影视原声", "ACG", "古风", "怀旧", "治愈", "放松", "伤感", "快乐",
        "学习", "工作", "运动", "驾车", "夜晚",
    ]

    /// Platforms name the same kind differently; the shelf uses one name for all.
    private static let aliases = [
        "国语": "华语", "电音": "电子", "嘻哈": "说唱", "动漫": "ACG", "老歌": "怀旧", "官方歌单": "官方",
    ]

    /// `qqCategories` come from the server; they join existing shelves or follow them.
    static func all(of providers: [MusicProvider], qqCategories: [QQMusicCatalogOption] = []) -> [ExploreCategory] {
        var result: [ExploreCategory] = []
        func add(_ title: String, _ provider: MusicProvider, _ feed: ExploreFeed) {
            let title = aliases[title] ?? title
            let source = Source(provider: provider, feed: feed)
            if let index = result.firstIndex(where: { $0.title == title }) {
                // Two of one platform's kinds may share a name here; the first one stands.
                if !result[index].sources.contains(where: { $0.provider == provider }) { result[index].sources.append(source) }
            } else {
                result.append(.init(title: title, sources: [source]))
            }
        }
        for provider in providers {
            add("推荐歌单", provider, provider == .kugou ? .kugou(.recommended) : .recommended)
        }
        if providers.contains(.netease) {
            add("热门歌单", .netease, .netease("全部"))
        }
        if providers.contains(.kugou) {
            add("热门歌单", .kugou, .kugou(.hottest))
        }
        if providers.contains(.netease) {
            add("精品歌单", .netease, .highQuality)
            add("官方", .netease, .netease("官方"))
        }
        if providers.contains(.kugou) {
            add("最新", .kugou, .kugou(.newest))
            add("热藏", .kugou, .kugou(.mostCollected))
            add("飙升", .kugou, .kugou(.rising))
        }
        if providers.contains(.netease) {
            for style in neteaseStyles { add(style, .netease, .netease(style)) }
        }
        if providers.contains(.bodian) {
            for category in BodianMusicAPI.playlistCategories { add(category.name, .bodian, .bodian(category.id)) }
        }
        if providers.contains(.qq) {
            for category in qqCategories { add(category.name, .qq, .qq(category.id)) }
        }
        return result.map { category in
            var category = category
            category.sources.sort { order(of: $0.provider, in: providers) < order(of: $1.provider, in: providers) }
            return category
        }
    }

    private static func order(of provider: MusicProvider, in providers: [MusicProvider]) -> Int {
        providers.firstIndex(of: provider) ?? providers.count
    }
}

/// Where one platform keeps one kind of playlist.
enum ExploreFeed: Hashable {
    /// The platform's recommended playlists (one-shot, limit 100).
    case recommended
    /// NetEase 精品歌单, paged by `before`.
    case highQuality
    /// A NetEase style category, paged by item offset.
    case netease(String)
    /// A QQ server category, paged by page number.
    case qq(Int)
    /// A Kugou sort (one-shot: the server always returns 40, no pages).
    case kugou(KugouMusicAPI.PlaylistSort)
    /// A Bodian category, paged by item offset.
    case bodian(Int)
}

/// Where a platform's next page starts.
struct ExploreCursor: Equatable {
    var offset = 0
    var before = 0
    var exposureIDs: [UInt64] = []
}

struct ExplorePage {
    var playlists: [PlaylistSummary]
    /// Nil after the last page.
    var next: ExploreCursor?
}

/// One category's playlists, page by page from all its platforms at once.
@MainActor
final class ExploreCategoryModel: ObservableObject {
    typealias Fetch = @MainActor (ExploreCategory.Source, ExploreCursor) async throws -> ExplorePage

    struct Item: Identifiable {
        let playlist: PlaylistSummary
        let provider: MusicProvider
        /// The numeric id alone collides across platforms — two
        /// different playlists, one per platform, can share it. The
        /// identity carries the provider, so both stay in the mix.
        var id: String { "\(provider.rawValue)-\(playlist.id)" }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var isLoading = false
    /// Whether the category has answered once, successfully or not.
    @Published private(set) var isSettled = false
    @Published private var states: [Key: State] = [:]

    private struct Key: Hashable {
        let source: ExploreCategory.Source
        let userID: String?
    }
    private struct State {
        var next: ExploreCursor? = .init()
        var error: String?
    }

    private var keys: [Key] = []
    /// Each round holds one page of every platform that still has one, so later
    /// pages never move the cards already shown.
    private var rounds: [[Key: [PlaylistSummary]]] = []
    private let gate = PanelRefreshGate()
    private var generation = UUID()
    private let fetch: Fetch

    init(fetch: @escaping Fetch = ExploreCategoryModel.request) { self.fetch = fetch }

    /// A shelf and the page behind its header share what is already loaded.
    private static var models: [String: ExploreCategoryModel] = [:]
    static func shared(_ title: String) -> ExploreCategoryModel {
        if let model = models[title] { return model }
        let model = ExploreCategoryModel()
        models[title] = model
        return model
    }

    private var eligible: [Key] { keys.filter { states[$0]?.next != nil && states[$0]?.error == nil } }
    private var failed: [Key] { keys.filter { states[$0]?.error != nil } }
    var hasMore: Bool { !eligible.isEmpty }
    /// A failed platform only interrupts once the others have nothing left.
    var errorMessage: String? { !isLoading && eligible.isEmpty ? failed.first.flatMap { states[$0]?.error } : nil }
    /// Not the shown count: a page of known playlists must still let the next one load.
    private(set) var revision = 0

    static func refreshKey(of category: ExploreCategory) -> String {
        category.sources.map { "\($0.provider.rawValue):\(AggregateMode.shared.userID(of: $0.provider) ?? "")" }
            .joined(separator: "|") + ":\(MusicProviderContext.shared.ticket)"
    }

    /// Not cancelled by the shelf that asked for it, which may scroll away.
    func refresh(_ category: ExploreCategory, force: Bool = false) async {
        await Task {
            let key = Self.refreshKey(of: category)
            guard let ticket = gate.begin(key: key, lifetime: 900, force: force) else { return }
            keys = category.sources.map { Key(source: $0, userID: AggregateMode.shared.userID(of: $0.provider)) }
            generation = UUID()
            states = Dictionary(uniqueKeysWithValues: keys.map { ($0, State()) })
            // The first cards stay until their platform answers again.
            // Keys carry the account id, so a settle (guest to account
            // id) changes every key — matching by source keeps the shown
            // cards under the new keys instead of flashing the shelf
            // back to its skeleton while the new round loads.
            let firstRound = rounds.first ?? [:]
            var kept: [Key: [PlaylistSummary]] = [:]
            for key in keys {
                if let oldKey = firstRound.keys.first(where: { $0.source == key.source }) {
                    kept[key] = firstRound[oldKey]
                }
            }
            rounds = [kept]
            mix()
            await run(keys, round: 0)
            gate.finish(ticket, success: failed.isEmpty)
        }.value
    }

    func loadMore() async {
        guard !isLoading else { return }
        let targets = eligible.isEmpty ? failed : eligible
        guard !targets.isEmpty else { return }
        rounds.append([:])
        await run(targets, round: rounds.count - 1)
    }

    private func run(_ targets: [Key], round: Int) async {
        let request = generation
        isLoading = true
        for key in targets { states[key]?.error = nil }
        await Task {
            await withTaskGroup(of: (Key, Result<ExplorePage, Error>).self) { group in
                for key in targets {
                    let cursor = states[key]?.next ?? .init()
                    let fetch = fetch
                    group.addTask { @MainActor in
                        do { return (key, .success(try await fetch(key.source, cursor))) }
                        catch { return (key, .failure(error)) }
                    }
                }
                for await (key, result) in group {
                    guard generation == request else { continue }
                    switch result {
                    case .success(let page):
                        rounds[round][key] = page.playlists
                        states[key]?.next = page.next
                        mix()
                    case .failure(let error):
                        states[key]?.error = error.localizedDescription
                    }
                }
            }
        }.value
        guard generation == request else { return }
        revision += 1
        isSettled = true
        isLoading = false
    }

    /// Platforms take turns, so each appears near the start.
    private func mix() {
        var seen = Set<String>()
        items = rounds.flatMap { round -> [Item] in
            let groups = keys.map { key in (round[key] ?? []).map { Item(playlist: $0, provider: key.source.provider) } }
            return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
                groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
            }
        }.filter { seen.insert($0.id).inserted }
    }

    static func request(_ source: ExploreCategory.Source, _ cursor: ExploreCursor) async throws -> ExplorePage {
        try await MusicProviderContext.scope(source.provider) {
            let api = PlatformMusicAPI.shared
            let size = 50
            var next = cursor
            next.offset += size
            switch source.feed {
            case .recommended where source.provider == .qishui:
                let page = try await api.qishuiFeaturedPlaylists(excluding: cursor.exposureIDs)
                var seen = Set(cursor.exposureIDs)
                let fresh = page.exposureIDs.filter { seen.insert($0).inserted }
                next.exposureIDs += fresh
                return .init(playlists: page.playlists, next: page.hasMore && !fresh.isEmpty ? next : nil)
            case .recommended:
                return .init(playlists: try await MusicAPI.personalizedPlaylists(limit: 100), next: nil)
            case .highQuality:
                let page = try await MusicAPI.highQualityPlaylists(before: cursor.before)
                next.before = page.lasttime ?? 0
                return .init(playlists: page.playlists, next: page.more == true && next.before != cursor.before ? next : nil)
            case .netease(let category):
                let page = try await MusicAPI.topPlaylists(category: category, limit: size, offset: cursor.offset)
                return .init(playlists: page.playlists, next: page.more == true && next.offset < 500 ? next : nil)
            case .qq(let id):
                // QQ counts pages.
                let page = try await api.qqCategoryPlaylists(id: id, page: cursor.offset)
                next.offset = cursor.offset + 1
                return .init(playlists: page.items, next: page.more && !page.items.isEmpty ? next : nil)
            case .kugou(let sort):
                // Kugou returns a fixed 40 with no next page.
                return .init(playlists: try await api.kugouSortedPlaylists(sort), next: nil)
            case .bodian(let id):
                let page = try await api.bodianCategoryPlaylists(id: id, limit: size, offset: cursor.offset)
                return .init(playlists: page.playlists, next: page.hasMore ? next : nil)
            }
        }
    }
}

/// One chart in the aggregate toplists shelf, tagged with its platform.
struct AggregateToplistItem: Identifiable {
    let provider: MusicProvider
    let toplist: ToplistItem
    var id: String { "\(provider.rawValue)-\(toplist.id)" }
}

/// The aggregate explore page's shared state: merged categories (QQ's
/// dynamic categories cached across syncs) and the all-platform charts.
@MainActor
final class AggregateExploreModel: ObservableObject {
    static let shared = AggregateExploreModel()

    @Published private(set) var categories: [ExploreCategory] = []
    @Published private(set) var qqCategoriesFailed = false
    @Published private(set) var toplists: [AggregateToplistItem] = []
    @Published private(set) var toplistsFailedProviders: Set<MusicProvider> = []
    @Published private(set) var toplistsLoading = false

    private var cachedQQOptions: [QQMusicCatalogOption] = []
    private let qqGate = PanelRefreshGate()
    private var toplistGates: [MusicProvider: PanelRefreshGate] = [:]
    private var toplistsByProvider: [MusicProvider: [ToplistItem]] = [:]

    /// Per-provider chart lists in the user's platform order, for the
    /// aggregate toplists page.
    var toplistsByProviderList: [(provider: MusicProvider, items: [ToplistItem])] {
        AggregateMode.shared.browsingProviders.compactMap { provider in
            toplistsByProvider[provider].map { (provider, $0) }
        }
    }

    /// Rebuilds the merged categories from the currently known providers
    /// and the cached QQ options. Fast: no network. QQ's dynamic
    /// categories refresh in the background (refreshQQCategories) and
    /// rebuild the shelves when they answer — the catalog load runs
    /// beside the toplists load, never in front of it: awaiting the
    /// QQ list here held the whole page (toplists + every shelf) behind
    /// one musicu call that occasionally hangs (timeout 20s).
    func sync() async {
        rebuildCategories()
        // Fire-and-forget: the 900s gate dedups concurrent refreshes.
        Task { await refreshQQCategories() }
    }

    /// QQ's dynamic categories, refreshed at most once per 3600s; between
    /// refreshes the last-known list is reused so a sync never drops QQ's
    /// categories. A fresh list rebuilds the shelves. Without the answer
    /// QQ still takes part in 「推荐歌单」; the next visit asks again.
    private func refreshQQCategories() async {
        guard AggregateMode.shared.browsingProviders.contains(.qq),
              let ticket = qqGate.begin(key: "qq", lifetime: 3600) else { return }
        await Task {
            let fresh = try? await MusicProviderContext.scope(.qq) { try await QQMusicAPI.shared.playlistCategories() }
            if let fresh, qqGate.accepts(ticket), fresh.map(\.id) != cachedQQOptions.map(\.id) {
                cachedQQOptions = fresh
                rebuildCategories()
            }
            qqGate.finish(ticket, success: fresh != nil)
            qqCategoriesFailed = fresh == nil && cachedQQOptions.isEmpty
        }.value
    }

    /// Merged categories from the current providers and cached QQ
    /// options. Category models live in ExploreCategoryModel.shared,
    /// keyed by title — a shelf and the page behind its header share
    /// what is already loaded.
    private func rebuildCategories() {
        let providers = AggregateMode.shared.browsingProviders
        categories = ExploreCategory.all(of: providers, qqCategories: cachedQQOptions)
    }

    /// Loads every browsing platform's charts in parallel, each behind
    /// its own 1800s gate. A provider whose gate blocks keeps its
    /// already-loaded charts; a provider that fails keeps its old charts
    /// and is recorded for the failure footnote. Not cancelled by the
    /// page that asked for it: the load runs in a detached task, so
    /// leaving the page mid-load doesn't throw its results away and
    /// force a full restart.
    func loadToplists(force: Bool = false) async {
        await Task {
            let providers = AggregateMode.shared.browsingProviders.filter { $0.supports(.toplists) }
            toplistsLoading = true
            defer { toplistsLoading = false }
            var tickets: [MusicProvider: PanelRefreshGate.Ticket] = [:]
            var gates: [MusicProvider: PanelRefreshGate] = [:]
            var jobs: [MusicProvider] = []
            for provider in providers {
                let gate = toplistGates[provider, default: PanelRefreshGate()]
                toplistGates[provider] = gate
                if let ticket = gate.begin(key: "toplists", lifetime: 1800, force: force) {
                    tickets[provider] = ticket
                    gates[provider] = gate
                    jobs.append(provider)
                }
            }
            guard !jobs.isEmpty else { return }
            // Progressive publish: each platform's charts are stored and
            // re-mixed + published the moment they arrive, so the shelf
            // fills in platform by platform instead of waiting for the
            // slowest one. A provider that fails keeps its old charts
            // and is recorded for the failure footnote.
            await withTaskGroup(of: (MusicProvider, Result<[ToplistItem], Error>).self) { group in
                for provider in jobs {
                    group.addTask {
                        do {
                            let items = try await MusicProviderContext.scope(provider) {
                                try await MusicAPI.toplists()
                            }
                            return (provider, .success(items))
                        } catch {
                            return (provider, .failure(error))
                        }
                    }
                }
                for await (provider, result) in group {
                    guard let ticket = tickets[provider], let gate = gates[provider] else { continue }
                    switch result {
                    case .success(let items):
                        gate.finish(ticket, success: true)
                        toplistsByProvider[provider] = items
                        toplistsFailedProviders.remove(provider)
                    case .failure(let error):
                        gate.finish(ticket, success: false)
                        if !(error is CancellationError) { toplistsFailedProviders.insert(provider) }
                    }
                    rebuildToplists()
                }
            }
        }.value
    }

    /// Pure: round-robin interleave of the per-provider chart lists, in
    /// the user's platform order.
    static func interleaveToplists(_ lists: [(provider: MusicProvider, items: [ToplistItem])])
        -> [AggregateToplistItem] {
        var mixed: [AggregateToplistItem] = []
        let maxCount = lists.map { $0.items.count }.max() ?? 0
        for index in 0..<maxCount {
            for (provider, items) in lists where items.indices.contains(index) {
                mixed.append(AggregateToplistItem(provider: provider, toplist: items[index]))
            }
        }
        return mixed
    }

    private func rebuildToplists() {
        let lists = AggregateMode.shared.browsingProviders.compactMap { provider in
            toplistsByProvider[provider].map { (provider, $0) }
        }
        toplists = Self.interleaveToplists(lists)
    }
}

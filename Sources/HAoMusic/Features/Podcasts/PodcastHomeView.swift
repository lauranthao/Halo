import SwiftUI

/// Podcast home: my subscriptions (local store, plus the server list
/// when signed in), featured + personalized picks, and the category
/// grid. No login needed for the picks and categories — the content
/// pool is NetEase, so the page itself only appears under the NetEase
/// provider (see the 精选 entry row).
struct PodcastHomeView: View {
    @StateObject private var subscriptions = PodcastSubscriptionStore.shared
    @EnvironmentObject private var account: AccountStore

    @State private var recommended: [Podcast] = []
    @State private var categories: [PodcastCategory] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Layout.sectionSpacing) {
                #if os(iOS)
                PageTitleHeader(title: "播客")
                    .padding(.horizontal, Theme.Layout.contentInset)
                    .padding(.top, Theme.Layout.pageTopPadding)
                #endif

                NavigationLink(value: Destination.podcastSearch) {
                    HStack(spacing: Theme.Spacing.control) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("搜索播客")
                            .font(Theme.Typography.body)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, Theme.Spacing.component)
                    .padding(.vertical, Theme.Spacing.control)
                    .background(.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Theme.Layout.contentInset)

                if isLoading, recommended.isEmpty, categories.isEmpty, subscriptions.subscriptions.isEmpty {
                    ProgressView()
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.Layout.sectionSpacing)
                } else if let errorMessage, recommended.isEmpty, categories.isEmpty {
                    HStack(spacing: Theme.Spacing.small) {
                        Text(errorMessage)
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.secondary)
                        Button("重试") { reloadToken += 1 }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, Theme.Layout.contentInset)
                } else {
                    if !subscriptions.subscriptions.isEmpty {
                        podcastStrip(title: "我的订阅", podcasts: subscriptions.subscriptions)
                    }
                    if !recommended.isEmpty {
                        podcastStrip(title: "精选推荐", podcasts: recommended)
                    }
                    if !categories.isEmpty {
                        categorySection
                    }
                    if recommended.isEmpty, categories.isEmpty, subscriptions.subscriptions.isEmpty {
                        EmptyStateView(icon: "waveform", title: "暂无播客")
                            .padding(.vertical, Theme.Layout.emptyStateVerticalPadding)
                    }
                }

                PlayerClearanceSpacer()
            }
        }
        .padding(.bottom, Theme.Layout.contentInset - 8)
        .task(id: reloadToken) {
            await load()
        }
        .refreshable {
            await load()
        }
    }

    private func podcastStrip(title: String, podcasts: [Podcast]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Layout.sectionHeaderSpacing) {
            SectionHeader(title: LocalizedStringKey(title), largeTitle: true)
                .padding(.horizontal, Theme.Layout.contentInset)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.Spacing.component) {
                    ForEach(podcasts) { podcast in
                        NavigationLink(value: Destination.podcast(podcast)) {
                            CoverCardBody(coverURL: podcast.artworkURL,
                                          title: podcast.name,
                                          subtitle: podcast.subtitle,
                                          playCount: podcast.playCount,
                                          size: Theme.Layout.cardSize)
                        }
                        .buttonStyle(.plain)
                        .frame(width: Theme.Layout.cardSize)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.sectionHeaderSpacing) {
            SectionHeader(title: "浏览分类", largeTitle: true)
                .padding(.horizontal, Theme.Layout.contentInset)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Layout.cardSize), spacing: Theme.Spacing.control)],
                      spacing: Theme.Spacing.control) {
                ForEach(categories) { category in
                    NavigationLink(value: Destination.podcastCategory(category)) {
                        PodcastCategoryTile(category: category)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        // The server subscription list, when signed in, merges into the
        // local store (union) — it never wipes a local-only subscription.
        if account.isLoggedIn, MusicProviderContext.shared.current == .netease {
            if let page = try? await MusicAPI.subscribedPodcasts(limit: 50) {
                subscriptions.mergeServerSubscriptions(page.podcasts)
            }
        }
        async let featured = try? await MusicAPI.featuredPodcasts()
        async let personalized = try? await MusicAPI.personalizedPodcasts(limit: 12)
        async let fetchedCategories = try? await MusicAPI.podcastCategories()
        let (featuredPodcasts, personalizedPodcasts, loadedCategories) = await (featured, personalized, fetchedCategories)
        guard !Task.isCancelled else { return }
        if let loadedCategories { categories = loadedCategories }
        let merged = PodcastPagination.appendingUnique(personalizedPodcasts ?? [], to: featuredPodcasts ?? [])
        if !merged.isEmpty {
            recommended = merged
        } else if recommended.isEmpty, categories.isEmpty {
            errorMessage = String(localized: "加载失败，请检查网络后重试")
        }
    }
}

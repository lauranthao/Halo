import SwiftUI

/// "查看评论" in a song's menus. Cloud uploads have no public thread.
struct SongCommentsMenuButton: View {
    let track: Track
    var showsIcons = false
    let action: () -> Void

    /// A track's own platform decides: platform tracks carry a hashed id
    /// that is always negative, so `track.id > 0` hid comments for every
    /// non-NetEase song. All five platforms serve comments; local songs
    /// and cloud uploads have no public thread.
    static func isAvailable(for track: Track) -> Bool {
        guard !track.isCloud, !LocalMusicStore.shared.isLocal(track.id) else { return false }
        return provider(for: track).supports(.comments)
    }

    /// The track's own platform, not the current account: a QQ song stays
    /// a QQ song even if the account was switched after it was queued.
    static func provider(for track: Track) -> MusicProvider {
        if let source = track.platformSong?.source, let provider = MusicProvider(rawValue: source.rawValue) {
            return provider
        }
        return MusicProviderContext.shared.current
    }

    var body: some View {
        if Self.isAvailable(for: track) {
            Button(action: action) {
                if showsIcons {
                    Label("查看评论", systemImage: "text.bubble")
                } else {
                    Text("查看评论")
                }
            }
        }
    }
}

/// A song's hot and latest comments, presented as a sheet on both platforms.
/// A DJ program uses the same sheet (2026-12-06 podcast leg): its audio
/// track is the program's playback track, and only the thread differs.
struct SongCommentsView: View {
    let track: Track

    @StateObject private var content: SongCommentsContent
    @ObservedObject private var toasts = ToastCenter.shared
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var detent: PresentationDetent = .medium
    #endif
    @State private var draft = ""
    @State private var isPosting = false
    @State private var showLogin = false
    @FocusState private var composerFocused: Bool

    init(track: Track) {
        self.track = track
        _content = StateObject(wrappedValue: SongCommentsContent(songID: track.id, provider: SongCommentsMenuButton.provider(for: track)))
    }

    /// A DJ program's comments (2026-12-06 podcast leg). `track` is the
    /// program's playback track — it supplies the header and the share
    /// card; the thread is the program's `A_DJ_1_` thread, not the
    /// track's song thread. The caller only offers this when the program
    /// has a playback track.
    init(program: PodcastProgram, track: Track) {
        self.track = track
        _content = StateObject(wrappedValue: SongCommentsContent(programID: program.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(.primary.opacity(0.08))
                .frame(height: 0.5)
            phaseContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The post composer (2026-12-06 podcast leg): NetEase threads
            // only. Songs on NetEase get it too — the view is shared and
            // the endpoint is the same one. The other platforms have no
            // known post endpoint, so their sheets keep list + like only.
            if content.provider == .netease {
                composer
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 520, maxWidth: 760, minHeight: 420, idealHeight: 640, maxHeight: 960)
        #else
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        #endif
        // Sheets had no wallpaper at all (2026-12-06 sheet-wallpaper
        // leg). The comment list inside is a ScrollView, transparent.
        .sheetWallpaperBackground()
        // A sheet covers the window's own toast overlay (#182); errors from a
        // like must still be seen here.
        .overlay(alignment: .top) {
            if showsToastHere, let toast = toasts.current {
                ToastView(toast: toast)
                    .padding(.top, Theme.Spacing.control)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.spring, value: toasts.current)
        .accessibilityIdentifier("songCommentsSheet")
        .task {
            if content.phase == .idle { await content.loadFirstPage() }
        }
        .sheet(isPresented: $showLogin) {
            UnifiedLoginSheet(initialProvider: .netease)
        }
    }

    /// On a medium-height iPhone sheet the window's toast is still in view above it.
    private var showsToastHere: Bool {
        #if os(iOS)
        return detent == .large
        #else
        return true
        #endif
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(96), animated: false)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.micro) {
                Text(track.name)
                    .font(Theme.Typography.cardTitle)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(.quaternary.opacity(0.6), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("关闭")
        }
        .padding(Theme.Spacing.component)
    }

    private var subtitle: String {
        var parts: [String] = []
        if !track.artistNames.isEmpty { parts.append(track.artistNames) }
        if content.phase == .loaded, content.total > 0 {
            parts.append(String(localized: "\(content.total) 条评论"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Composer

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPosting
    }

    private var composer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(.primary.opacity(0.08))
                .frame(height: 0.5)
            HStack(alignment: .bottom, spacing: Theme.Spacing.small) {
                TextField(String(localized: "写评论…"), text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(Theme.Typography.body)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit { send() }
                Button(action: send) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(canSend ? .white : .secondary)
                        .frame(width: 32, height: 32)
                        .background(canSend ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.quaternary.opacity(0.6)), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("发送评论")
            }
            .padding(.horizontal, Theme.Spacing.component)
            .padding(.vertical, Theme.Spacing.small)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isPosting else { return }
        // Posting needs a NetEase login (the endpoint is NetEase-only).
        // Logged out, the tap opens the login sheet; after logging in
        // the listener taps send again — no auto-post of the draft.
        guard ListenTogetherStore.isNetEaseLoggedIn else { showLogin = true; return }
        isPosting = true
        Task { @MainActor in
            do {
                try await content.post(content: text)
                draft = ""
                composerFocused = false
            } catch is CancellationError {
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
            isPosting = false
        }
    }

    // MARK: States

    private var phaseContent: some View {
        SongCommentsList(track: track, content: content)
    }
}

/// One song's comments with their loading, error and empty states: hot ones,
/// then the latest a page at a time. Shared by the comments sheet and the
/// iPhone now-playing page.
struct SongCommentsList: View {
    let track: Track
    @ObservedObject var content: SongCommentsContent
    /// Presents the share sheet for a comment. Without one the list presents
    /// it itself; the now-playing page passes its own, since a sheet raised
    /// from inside its pager closes again when the pages refresh.
    var onShare: ((SongComment) -> Void)? = nil
    @EnvironmentObject private var account: AccountStore
    @State private var sharedComment: SongComment?

    /// Comment likes are a NetEase-only operation: the other platforms
    /// serve comments but offer no like endpoint, so their rows hide the
    /// button instead of failing on tap.
    private var canLike: Bool {
        account.authenticatedAccountID != nil
            && SongCommentsMenuButton.provider(for: track).supports(.commentChanges)
    }

    var body: some View {
        phaseContent
            .sheet(item: $sharedComment) { comment in
                CommentShareSheet(track: track, comment: comment)
            }
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch content.phase {
        case .idle, .loading:
            commentSkeleton
        case .failed(let message):
            ErrorStateView(message: message) {
                Task { await content.retry() }
            }
        case .loaded:
            if content.isEmpty {
                EmptyStateView(icon: "text.bubble", title: "还没有评论")
            } else {
                commentList
            }
        }
    }

    private var commentSkeleton: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(alignment: .top, spacing: Theme.Spacing.control) {
                        Circle()
                            .fill(.quaternary.opacity(0.5))
                            .frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                            SkeletonView(cornerRadius: Theme.Radius.badge)
                                .frame(width: 96, height: 12)
                            SkeletonView(cornerRadius: Theme.Radius.badge)
                                .frame(width: 220, height: 12)
                            SkeletonView(cornerRadius: Theme.Radius.badge)
                                .frame(width: 160, height: 12)
                        }
                    }
                    .padding(.vertical, Theme.Spacing.small)
                }
            }
            .padding(.horizontal, Theme.Spacing.component)
            .padding(.bottom, Theme.Spacing.control)
        }
    }

    private var commentList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !content.hot.isEmpty {
                    sectionTitle("热门评论")
                    ForEach(content.hot) { comment in
                        row(comment)
                    }
                }
                if !content.latest.isEmpty {
                    sectionTitle("最新评论")
                    ForEach(content.latest) { comment in
                        row(comment)
                            .onAppear {
                                if comment.id == content.latest.last?.id {
                                    Task { await content.loadMore() }
                                }
                            }
                    }
                }
                footer
            }
            .padding(.horizontal, Theme.Spacing.component)
            .padding(.bottom, Theme.Spacing.control)
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typography.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, Theme.Spacing.component)
            .padding(.bottom, Theme.Spacing.micro)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ comment: SongComment) -> some View {
        SongCommentRow(
            comment: comment,
            canLike: canLike,
            isPending: content.pendingLikes.contains(comment.id),
            onLike: { toggleLike(comment) },
            onShare: { share(comment) }
        )
    }

    @ViewBuilder
    private var footer: some View {
        Group {
            if content.isLoadingMore {
                ProgressView()
                    .controlSize(.small)
                    .tint(.secondary)
            } else if let error = content.loadMoreError {
                VStack(spacing: Theme.Spacing.small) {
                    Text(error)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await content.retry() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if !content.hasMore, !content.latest.isEmpty {
                Text("没有更多评论了")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.component)
    }

    private func share(_ comment: SongComment) {
        if let onShare {
            onShare(comment)
        } else {
            sharedComment = comment
        }
    }

    private func toggleLike(_ comment: SongComment) {
        guard canLike else {
            ToastCenter.shared.show(String(localized: "登录后可点赞评论"))
            return
        }
        Task {
            do {
                try await content.toggleLike(commentID: comment.id)
            } catch is CancellationError {
                return
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }
}

private struct SongCommentRow: View {
    let comment: SongComment
    let canLike: Bool
    let isPending: Bool
    let onLike: () -> Void
    let onShare: () -> Void

    private static let nameFont = Theme.Typography.trackTitle
    private static let metaFont = Theme.Typography.caption
    private static let bodyFont = Theme.Typography.body
    private static let replyFont = Theme.Typography.secondary
    #if os(macOS)
    private static let avatarSize: CGFloat = 34
    #else
    private static let avatarSize: CGFloat = 36
    #endif

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: comment.avatarURL?.resizedImageURL(96), animated: false) {
                ZStack {
                    Circle().fill(.quaternary.opacity(0.5))
                    Image(systemName: "person.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Self.avatarSize, height: Self.avatarSize)
            .clipShape(Circle())
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                HStack(alignment: .top, spacing: Theme.Spacing.small) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.micro) {
                        Text(comment.nickname.isEmpty ? String(localized: "匿名用户") : comment.nickname)
                            .font(Self.nameFont)
                            .lineLimit(1)
                        if !metadata.isEmpty {
                            Text(metadata)
                                .font(Self.metaFont)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    likeButton
                }

                Text(comment.content)
                    .font(Self.bodyFont)
                    .foregroundStyle(.primary)
                    .textSelectionOnMac()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let reply = comment.reply {
                    Text(replyText(reply))
                        .font(Self.replyFont)
                        .foregroundStyle(.secondary)
                        .textSelectionOnMac()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.small)
                        .padding(.vertical, Theme.Spacing.small)
                        .background(.quaternary.opacity(0.45),
                                    in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                }
            }
        }
        .padding(.vertical, Theme.Spacing.small)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.primary.opacity(0.08))
                .frame(height: 0.5)
                .padding(.leading, Self.avatarSize + Theme.Spacing.control)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(action: onShare) {
                Label("分享评论", systemImage: "square.and.arrow.up")
            }
            Button {
                Platform.copyToPasteboard(string: comment.content)
                ToastCenter.shared.show(String(localized: "评论已复制"))
            } label: {
                Label("复制评论", systemImage: "doc.on.doc")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songCommentRow")
        .accessibilityAction(named: Text("分享评论"), onShare)
    }

    private var metadata: String {
        var parts: [String] = []
        if let time = comment.time {
            parts.append(time.formatted(.relative(presentation: .named)))
        }
        if let location = comment.ipLocation {
            parts.append(String(localized: "来自 \(location)"))
        }
        return parts.joined(separator: " · ")
    }

    private func replyText(_ reply: SongComment.Reply) -> String {
        if let content = reply.content {
            return String(localized: "回复 @\(reply.nickname)：\(content)")
        }
        return String(localized: "回复 @\(reply.nickname)")
    }

    private var likeButton: some View {
        Button(action: onLike) {
            HStack(spacing: Theme.Spacing.micro) {
                Image(systemName: comment.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                if comment.likedCount > 0 {
                    Text(Formatters.playCount(comment.likedCount))
                        .monospacedDigit()
                }
            }
            .font(Theme.Typography.badge)
            .foregroundStyle(comment.liked ? AnyShapeStyle(Theme.accentText) : AnyShapeStyle(.secondary))
            .padding(.vertical, Theme.Spacing.tight)
            .padding(.horizontal, Theme.Spacing.micro)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(!canLike || isPending)
        .opacity(canLike ? 1 : 0.7)
        .accessibilityLabel(comment.liked ? "取消点赞" : "点赞")
        .accessibilityValue(Text(verbatim: String(comment.likedCount)))
        .accessibilityIdentifier("songCommentLikeButton")
    }
}

private extension View {
    /// Selectable text on macOS. On iOS a long press on selectable text
    /// opens the text's own menu, which would hide the row's share and copy
    /// menu; 复制评论 there copies the comment instead.
    @ViewBuilder
    func textSelectionOnMac() -> some View {
        #if os(macOS)
        textSelection(.enabled)
        #else
        self
        #endif
    }
}

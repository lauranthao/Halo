// Library account header (Phase 8, I3; 2026-12-07 item 12 slimmed to
// a 100pt bare row).
// The "我的" header after Phase 5's multi-account state: the current
// account's avatar stack (tap or swipe cycles accounts, 14pt step /
// 0.12 scale per layer), a platform mark + name line, the nickname, and
// four icon-only glass shortcut circles (云盘 / 最近 / 下载 / 更多).
import SwiftUI

/// One signed-in account for the header: provider + display name +
/// avatar. Built from the aggregate set (Phase 5), so the stack can
/// hold more than one account.
struct LibraryAccountEntry: Identifiable {
    let provider: MusicProvider
    let nickname: String
    let avatarURL: URL?
    var id: MusicProvider { provider }

    /// Signed-in, enabled platforms in the user's order. The current
    /// provider's entry takes its nickname/avatar from the live
    /// AccountStore profile; the others read their saved MusicAccount.
    @MainActor static func entries() -> [LibraryAccountEntry] {
        let mode = AggregateMode.shared
        return mode.providers.compactMap { provider in
            if provider == AccountStore.shared.provider, let profile = AccountStore.shared.profile {
                return LibraryAccountEntry(provider: provider, nickname: profile.nickname, avatarURL: profile.avatarUrl.flatMap(URL.init(string:)))
            }
            guard let item = mode.account(of: provider) else { return nil }
            return LibraryAccountEntry(provider: provider, nickname: item.nickname, avatarURL: item.avatarURL.flatMap(URL.init(string:)))
        }
    }
}

struct LibraryAccountHeader: View {
    let entries: [LibraryAccountEntry]
    var onSelectProvider: (MusicProvider) -> Void
    var onOpenCloud: () -> Void
    var onOpenRecents: () -> Void
    var onOpenDownloads: () -> Void
    var onOpenSettings: () -> Void
    var onLogout: () -> Void

    @EnvironmentObject private var account: AccountStore
    @Environment(\.openDestination) private var openDestination

    private var current: LibraryAccountEntry? {
        entries.first { $0.provider == account.provider } ?? entries.first
    }
    /// The next accounts behind the current one in the stack, in cycle
    /// order (at most two) — the closest peek is the account a tap
    /// switches to, in depth order.
    private var behind: [LibraryAccountEntry] {
        guard let current, entries.count > 1 else { return [] }
        let index = entries.firstIndex { $0.provider == current.provider } ?? 0
        return (1...min(2, entries.count - 1)).map { entries[(index + $0) % entries.count] }
    }
    private var nextProvider: MusicProvider? {
        guard entries.count > 1, let current else { return nil }
        let index = entries.firstIndex { $0.provider == current.provider } ?? 0
        return entries[(index + 1) % entries.count].provider
    }
    private var previousProvider: MusicProvider? {
        guard entries.count > 1, let current else { return nil }
        let index = entries.firstIndex { $0.provider == current.provider } ?? 0
        return entries[(index + entries.count - 1) % entries.count].provider
    }
    /// Cloud drive exists only on NetEase / QQ / Kugou.
    private var cloudProviders: String {
        MusicProvider.allCases.filter { $0.supports(.cloud) }.map(\.shortName).joined(separator: "、")
    }
    private var currentSupportsCloud: Bool { current?.provider.supports(.cloud) ?? false }

    /// The 100pt bare row: the avatar stack's height is the row
    /// height — the platform line sits on the avatar's top edge and the
    /// shortcuts on its bottom edge. No glass card, no captions.
    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.component) {
            avatarStack
            VStack(alignment: .leading, spacing: 0) {
                platformLine
                Spacer(minLength: 2)
                if let current {
                    Text(current.nickname)
                        .font(Theme.Typography.detailTitle)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                shortcuts
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 100)
    }

    /// platformLine: 16pt platform mark + 13pt medium provider
    /// name, secondary. The red short-name pill is gone.
    private var platformLine: some View {
        let provider = current?.provider ?? account.provider
        return HStack(spacing: 6) {
            PlatformMark(provider: provider, size: 16)
            Text(provider.name)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .frame(height: 16)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var shortcuts: some View {
        // Equal gaps between the circles, so the row fills the column's width.
        HStack(spacing: 0) {
            // Static glass with a press scale, since interactive glass
            // keeps animating its touch response under the push on iOS 26.
            Button {
                if currentSupportsCloud { onOpenCloud() }
                else { ToastCenter.shared.show("云盘仅支持\(cloudProviders)") }
            } label: {
                LibraryShortcutCircle(icon: "icloud")
            }
            .buttonStyle(.pressable)
            .opacity(currentSupportsCloud ? 1 : 0.4)
            .accessibilityLabel("云盘")
            Spacer(minLength: 8)
            Button(action: onOpenRecents) {
                LibraryShortcutCircle(icon: "clock")
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("最近")
            Spacer(minLength: 8)
            Button(action: onOpenDownloads) {
                LibraryShortcutCircle(icon: "arrow.down")
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("下载")
            Spacer(minLength: 8)
            Menu {
                // 个人主页（batch 腿 A item 10）：只在网易登录时出现；
                // 头像点按已有“切换账号”手势，不挂在头像上。
                if account.isLoggedIn, current?.provider == .netease {
                    Button { openDestination(.userProfile) } label: {
                        Label("个人主页", systemImage: "person")
                    }
                }
                Button { onOpenSettings() } label: {
                    Label("账号管理", systemImage: "person.crop.circle")
                }
                if account.isLoggedIn {
                    Button(role: .destructive) { onLogout() } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            } label: {
                LibraryShortcutCircle(icon: "ellipsis", interactive: true)
            }
            .accessibilityLabel("更多操作")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    /// Current avatar in front at 100pt, the next accounts peeking out
    /// behind it to the right (14pt step, 0.12 scale per layer). Tap
    /// cycles to the next account; a horizontal
    /// swipe cycles either way. Switching goes through `manager.select`,
    /// the same path as the settings list.
    private var avatarStack: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(behind.enumerated()), id: \.element.id) { offset, entry in
                let depth = offset + 1
                avatarImage(for: entry, size: 100)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.background, lineWidth: 2))
                    .scaleEffect(1 - CGFloat(depth) * 0.12, anchor: .trailing)
                    .offset(x: CGFloat(depth) * 14)
                    .opacity(0.75 - Double(depth) * 0.15)
                    .zIndex(Double(entries.count - depth))
            }
            if let current {
                avatarImage(for: current, size: 100)
                    .clipShape(Circle())
                    .zIndex(Double(entries.count))
            }
        }
        .frame(width: 100 + CGFloat(behind.count) * 14, height: 100, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if let next = nextProvider { onSelectProvider(next) }
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    if value.translation.width < 0, let next = nextProvider { onSelectProvider(next) }
                    else if value.translation.width > 0, let previous = previousProvider { onSelectProvider(previous) }
                }
        )
        .accessibilityLabel(current.map { "\($0.nickname)，\($0.provider.name)" } ?? "账号")
        .accessibilityHint(entries.count > 1 ? "轻点切换账号" : "")
    }

    private func avatarImage(for entry: LibraryAccountEntry, size: CGFloat) -> some View {
        Group {
            if let avatarURL = entry.avatarURL {
                CachedAsyncImage(url: avatarURL.absoluteString.resizedImageURL(256))
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: size))
                    .foregroundStyle(.tertiary)
            }
        }
    }

}

/// One round icon-only shortcut.
private struct LibraryShortcutCircle: View {
    let icon: String
    /// Only the menu keeps the glass's own touch response; it opens in place.
    var interactive = false
    private let side: CGFloat = 48

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 20, weight: .semibold))
            .frame(width: side, height: side)
            #if os(macOS)
            .compatGlass(in: Circle())
            .contentShape(Rectangle())
            #else
            .compatGlass(interactive: interactive, in: Circle())
            .contentShape(Circle())
            #endif
    }
}

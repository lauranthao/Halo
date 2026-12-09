#if os(iOS)
import SwiftUI

/// Floating tab bar for iOS 16–25 (no native Liquid Glass), modelled on
/// Telegram's `TabBarComponent` / `LiquidLensView`:
///   • a full-height glass capsule (56pt content + 4pt inset = 64pt), near
///     full-width;
///   • a sliding selection **capsule that fills the bar height**, tinted the
///     way Telegram tints it — a faint darkening (black @ 7.5%) in light /
///     white @ 10% in dark, not a bright chip;
///   • items whose 23pt filled icon and 10pt semibold label share one colour:
///     black @ 80% unselected, accent when selected;
///   • **an interactive pill you can drag** across the tabs — the lens tracks
///     your finger and switches tabs live, then settles with a spring on
///     release; a plain tap slides it there instead.
struct GlassTabBar: View {
    struct Item: Identifiable {
        let tab: IOSTab
        let title: LocalizedStringKey
        let icon: String
        var id: IOSTab { tab }
    }

    let items: [Item]
    @Binding var selection: IOSTab
    var onReselect: (IOSTab) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme

    /// Finger x (in content space) while actively dragging the pill; nil at rest.
    @State private var dragX: CGFloat?
    @State private var isDragging = false

    private let innerInset: CGFloat = Theme.Spacing.tight
    private var contentHeight: CGFloat { Theme.Layout.FloatingChrome.tabBarHeight - 2 * innerInset }
    private let settle = AppAnimation.spring

    var body: some View {
        GeometryReader { geo in
            let count = max(items.count, 1)
            let cellW = geo.size.width / CGFloat(count)
            let selectedIndex = items.firstIndex { $0.tab == selection } ?? 0
            let restX = cellW * (CGFloat(selectedIndex) + 0.5)
            let pillX = isDragging
                ? min(max(dragX ?? restX, cellW / 2), geo.size.width - cellW / 2)
                : restX

            ZStack(alignment: .leading) {
                selectionPill
                    .frame(width: cellW - 8, height: contentHeight)
                    .position(x: pillX, y: geo.size.height / 2)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        itemLabel(item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(cellW: cellW, count: count))
        }
        .frame(height: contentHeight)
        .padding(innerInset)
        .compatGlass(in: Capsule())
        .overlay {
            Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
        }
        .clipShape(Capsule())
        .shadow(color: Theme.Shadow.card.color, radius: Theme.Shadow.card.radius, x: Theme.Shadow.card.x, y: Theme.Shadow.card.y)
        .padding(.horizontal, Theme.Spacing.control)
    }

    private func itemLabel(_ item: GlassTabBar.Item) -> some View {
        let isSelected = selection == item.tab
        return VStack(spacing: Theme.Spacing.micro) {
            Image(systemName: item.icon)
                .font(.system(size: Theme.Layout.FloatingChrome.tabBarIconSize, weight: .semibold))
                .symbolVariant(.fill)
            Text(item.title)
                .font(Theme.Typography.badge)
        }
        .foregroundStyle(isSelected
                         ? AnyShapeStyle(Theme.accentText)
                         : AnyShapeStyle(Color.primary.opacity(0.8)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // Taps were dead: the bar's only gesture is a DragGesture with
        // minimumDistance 8, whose onEnded never fires for a stationary
        // tap — so on iOS 16–25 (the custom tab bar path) no tab could
        // be selected by tapping at all, and the touch fell through to
        // the scroll content underneath. A tap selects the tab (or
        // re-selects it, popping to root); a drag still goes to the
        // bar's drag gesture, which fails the tap first.
        .onTapGesture {
            if item.tab == selection {
                onReselect(item.tab)
            } else {
                withAnimation(settle) { selection = item.tab }
            }
        }
    }

    /// The sliding indicator — a bar-height capsule with Telegram's faint tint.
    private var selectionPill: some View {
        Capsule(style: .continuous)
            .fill(colorScheme == .dark
                  ? Color.white.opacity(0.10)
                  : Color.black.opacity(0.075))
    }

    private func index(for x: CGFloat, cellW: CGFloat, count: Int) -> Int {
        min(max(Int(x / cellW), 0), count - 1)
    }

    /// Drag guard: minimumDistance 8 and a horizontal intent
    /// (abs(width) > abs(height)) before the pill lifts, and the tab only
    /// changes on release — never live while dragging, and never on a tap
    /// or a vertical scroll.
    private func dragGesture(cellW: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard isDragging
                        || (abs(value.translation.width) >= 8
                            && abs(value.translation.width) > abs(value.translation.height))
                else { return }
                isDragging = true
                dragX = value.location.x
            }
            .onEnded { value in
                let tab = items[index(for: value.location.x, cellW: cellW, count: count)].tab
                if isDragging {
                    withAnimation(settle) { selection = tab; dragX = nil }
                } else if tab == selection {
                    onReselect(tab)
                } else {
                    withAnimation(settle) { selection = tab }
                }
                isDragging = false
            }
    }
}
#endif

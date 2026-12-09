import SwiftUI

#if os(macOS)
import AppKit
#endif

/// Cover bleed lives ONLY behind the player and detail headers — never as
/// a whole-window tint. This view used to paint the now-playing artwork
/// colors across the entire main window; per the Phase 2b binding decision
/// it now renders nothing, so the window keeps its quiet neutral glass.
/// Kept as a type (with its overlay) so existing call sites keep compiling;
/// the tint itself is gone, along with its one-off .easeInOut(0.6) curves.
struct MainWindowAmbientBackground: View {
    let colors: ArtworkColors
    let intensity: Double

    var body: some View {
        EmptyView()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Geometry changes resize this overlay without invalidating MainWindow.
struct MainColumnAmbientOverlay: View {
    @ObservedObject var geometry: MainColumnGeometry
    let colors: ArtworkColors
    let intensity: Double

    var body: some View {
        if geometry.layout.width > 0 {
            MainWindowAmbientBackground(colors: colors, intensity: intensity)
                .frame(width: geometry.layout.width)
        }
    }
}

enum MainWindowAmbientOpacity {
    static func gradient(isDark: Bool, intensity: Double) -> Double {
        (isDark ? 0.14 : 0.08) * intensity
    }

    static func glow(isDark: Bool, intensity: Double) -> Double {
        (isDark ? 0.18 : 0.12) * intensity
    }
}

#if os(macOS)
/// What the main window's chrome needs from AppKit.
struct MainWindowChromeConfiguration: Equatable {
    /// The immersive now-playing page has taken the toolbar's items away.
    let toolbarItemsHidden: Bool
}

/// Keeps the main window's content running up under a transparent titlebar.
/// The sidebar panel reaches up under the window buttons and the page paints
/// its own backdrop, tint and title in the toolbar's band (`MacSidebarShell`),
/// so the titlebar itself must draw nothing.
@MainActor
final class MainWindowChromeController {
    private var configuration = MainWindowChromeConfiguration(toolbarItemsHidden: false)
    private var toolbarUpdateTask: Task<Void, Never>?
    private var isUpdatingLayout = false

    func configure(_ configuration: MainWindowChromeConfiguration, in window: NSWindow) {
        let toolbarItemsChanged = self.configuration != configuration
        self.configuration = configuration
        updateLayout(in: window)

        // SwiftUI can reset the window style after committing a toolbar
        // change. Reapply after that commit; a quick close/reopen cancels the
        // old request.
        if toolbarItemsChanged {
            toolbarUpdateTask?.cancel()
            toolbarUpdateTask = Task { @MainActor [weak self, weak window] in
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, let window else { return }
                self.updateLayout(in: window)
            }
        }
    }

    func updateLayout(in window: NSWindow) {
        // Changing styleMask can synchronously send windowDidResize back here.
        guard !isUpdatingLayout else { return }
        isUpdatingLayout = true
        defer { isUpdatingLayout = false }

        if !window.titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = true
        }
        guard !window.styleMask.contains(.fullSizeContentView) else { return }
        // Finish the new content geometry in the same transaction. A deferred
        // layout can leave the backdrop behind during zoom.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            window.styleMask.insert(.fullSizeContentView)
            window.contentView?.superview?.layoutSubtreeIfNeeded()
        }
    }
}
#endif

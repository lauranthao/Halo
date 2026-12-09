import SwiftUI
#if os(iOS)
import UIKit

/// Halo 的四个 logo 设计：光环渐变是主图标，极简金环 / 音符光环 / 声波光环
/// 是注册的备选图标（CFBundleAlternateIcons in Info.plist）。点选后调
/// `setAlternateIconName` 换桌面图标；iOS 会弹自己的确认框，这是系统行为，
/// 关不掉。运行时换图标只能用编译期注册好的这几个，照片库里现挑的图片做
/// 不了图标，所以这里没有“从相册选”这一项。
enum AppIconOption: String, CaseIterable, Identifiable {
    case gradient, minimal, note, waves

    var id: String { rawValue }

    /// Chinese display name in 设置.
    var displayName: String {
        switch self {
        case .gradient: return "光环渐变"
        case .minimal: return "极简金环"
        case .note: return "音符光环"
        case .waves: return "声波光环"
        }
    }

    /// The name passed to `setAlternateIconName`, or nil for the primary
    /// icon (gradient). Must match the CFBundleAlternateIcons keys in
    /// Info.plist exactly — one typo and the switch fails at runtime.
    var alternateIconName: String? {
        switch self {
        case .gradient: return nil
        case .minimal: return "AppIcon-Minimal"
        case .note: return "AppIcon-Note"
        case .waves: return "AppIcon-Waves"
        }
    }

    /// Asset-catalog preview image for the picker thumbnail and the
    /// in-app logo (AboutView). App icon sets themselves cannot be
    /// loaded with Image(named:), so each design has a 256px preview
    /// imageset: AppIconPreview-Gradient / -Minimal / -Note / -Waves.
    var previewImageName: String {
        switch self {
        case .gradient: return "AppIconPreview-Gradient"
        case .minimal: return "AppIconPreview-Minimal"
        case .note: return "AppIconPreview-Note"
        case .waves: return "AppIconPreview-Waves"
        }
    }

    /// Maps the system's current alternate icon name to an option.
    /// nil means the primary icon (gradient); an unknown name falls back
    /// to gradient so the picker never shows a state with nothing selected.
    static func option(forAlternateIconName name: String?) -> AppIconOption {
        guard let name else { return .gradient }
        return allCases.first { $0.alternateIconName == name } ?? .gradient
    }

    /// The option matching the icon iOS is currently showing.
    /// AboutView reads this so the in-app logo follows the desktop icon.
    static var current: AppIconOption {
        option(forAlternateIconName: UIApplication.shared.alternateIconName)
    }
}

/// The "App 图标" picker inside 设置 → 外观设置 (iOS only; macOS has no
/// alternate icons): four logo designs in a 2-column grid. Tapping one
/// calls `setAlternateIconName`; iOS shows its own confirmation alert,
/// which is system behaviour and cannot be suppressed. While a change is
/// in flight the grid is disabled so a second tap cannot race it. A failed
/// switch shows a Chinese alert instead of failing silently.
struct AppIconPickerSection: View {
    @State private var selected: AppIconOption = .current
    @State private var isChanging = false
    @State private var showsError = false

    private let columns = [
        GridItem(.flexible(), spacing: Theme.Spacing.small),
        GridItem(.flexible(), spacing: Theme.Spacing.small),
    ]

    var body: some View {
        HStack {
            Text("App 图标")
            Spacer()
            Text(selected.displayName)
                .foregroundStyle(.secondary)
        }
        LazyVGrid(columns: columns, spacing: Theme.Spacing.control) {
            ForEach(AppIconOption.allCases) { option in
                Button { changeIcon(to: option) } label: {
                    VStack(spacing: Theme.Spacing.tight) {
                        Image(option.previewImageName)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                                    .stroke(Color.primary, lineWidth: 2)
                                    .opacity(selected == option ? 1 : 0)
                            )
                            .overlay(alignment: .topTrailing) {
                                if selected == option {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.accent, Color(.systemBackground))
                                        .font(.system(size: 20))
                                        .padding(Theme.Spacing.tight)
                                }
                            }
                        Text(option.displayName)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(selected == option ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isChanging)
                .accessibilityLabel(option.displayName)
                .accessibilityValue(selected == option ? "当前图标" : "")
            }
        }
        .onAppear { selected = .current }
        .alert("换图标失败", isPresented: $showsError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("没换成，请再试一次。")
        }
    }

    private func changeIcon(to option: AppIconOption) {
        guard option != selected, !isChanging else { return }
        isChanging = true
        UIApplication.shared.setAlternateIconName(option.alternateIconName) { error in
            // The completion handler is not guaranteed to run on the main
            // thread; hop back before touching @State.
            DispatchQueue.main.async {
                isChanging = false
                if error == nil {
                    selected = option
                } else {
                    showsError = true
                }
            }
        }
    }
}
#endif

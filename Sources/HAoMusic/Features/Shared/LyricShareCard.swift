import SwiftUI
#if os(iOS)
import Photos
#endif

/// The picture a shared lyric line becomes: the line as a quote over the
/// song's artwork colours, and the song it was sung in. (Batch leg A
/// item 11; modelled on CommentShareCard — same card shape, same render
/// scale, same share + save path — so the two share cards cannot drift
/// apart.)
struct LyricShareCard: View {
    static let width: CGFloat = 360

    let track: Track
    let line: LyricLine
    let artwork: PlatformImage?
    let colors: ArtworkColors

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\u{201C}")
                .font(.system(size: 64, weight: .bold, design: .serif))
                .foregroundStyle(.white.opacity(0.32))
                .frame(height: 40, alignment: .top)
                .accessibilityHidden(true)

            Text(line.text)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            if let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }

            songPanel
                .padding(.top, 30)

            footer
                .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 22)
        .frame(width: Self.width, alignment: .leading)
        // The text makes the height fractional; the picture's last pixel row then
        // sat outside the background and came out as a white line. A whole number of
        // points leaves no partly covered row at any render scale.
        .lyricWholePointHeight()
        .background(backdrop)
        .environment(\.colorScheme, .dark)
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(
                colors: [colors.primary, colors.secondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let artwork {
                // A wash of the cover itself, far too soft to compete with the text.
                Image(platformImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 60)
                    .opacity(0.45)
            }
            LinearGradient(
                colors: [.black.opacity(0.12), .black.opacity(0.5)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
    }

    private var songPanel: some View {
        HStack(spacing: Theme.Spacing.control) {
            Group {
                if let artwork {
                    Image(platformImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Rectangle().fill(.white.opacity(0.12))
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(track.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if !track.artistNames.isEmpty {
                    Text(track.artistNames)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Radius.detail, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.detail, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        )
    }

    private var footer: some View {
        HStack {
            Text(Formatters.duration(line.time))
                .monospacedDigit()
            Spacer()
            Label {
                Text(verbatim: "Halo")
            } icon: {
                Image(systemName: "music.note")
            }
            .labelStyle(.titleAndIcon)
        }
        .font(Theme.Typography.badge)
        .foregroundStyle(.white.opacity(0.42))
    }
}

/// Previews the lyric line as a picture, and shares or saves it.
struct LyricShareSheet: View {
    let track: Track
    let line: LyricLine

    @Environment(\.dismiss) private var dismiss
    @State private var image: PlatformImage?
    @State private var saveState = SaveState.idle

    private enum SaveState: Equatable {
        case idle, saving, saved
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let image {
                    ScrollView {
                        Image(platformImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: LyricShareCard.width)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                            .padding(.horizontal, Theme.Layout.contentInset)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(Text("歌词卡片：\(line.text)"))
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            actions
        }
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 460, minHeight: 620, idealHeight: 720)
        #else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
        // Sheets had no wallpaper at all (2026-12-06 sheet-wallpaper
        // leg). The rendered card has its own background; the layer
        // shows around it.
        .sheetWallpaperBackground()
        .tint(Theme.accentText)
        .accessibilityIdentifier("lyricShareSheet")
        .task { await render() }
    }

    private var header: some View {
        HStack {
            Text("分享歌词")
                .font(.headline)
            Spacer()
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
        .padding(16)
    }

    @ViewBuilder
    private var actions: some View {
        if let image {
            let shared = Image(platformImage: image)
            VStack(spacing: Theme.Spacing.small) {
                HStack(spacing: Theme.Spacing.control) {
                    ShareLink(
                        item: shared,
                        preview: SharePreview(Text("\(track.name) 的歌词"), image: shared)
                    ) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    saveButton(image)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                if case .failed(let message) = saveState {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func saveButton(_ image: PlatformImage) -> some View {
        #if os(iOS)
        Button {
            Task { await save(image) }
        } label: {
            Group {
                switch saveState {
                case .saved:
                    Label("已保存", systemImage: "checkmark")
                case .saving:
                    ProgressView().controlSize(.small)
                default:
                    Label("保存", systemImage: "square.and.arrow.down")
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
        }
        .disabled(saveState == .saving || saveState == .saved)
        #else
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
            saveState = .saved
        } label: {
            Label(saveState == .saved ? "已拷贝" : "拷贝图片",
                  systemImage: saveState == .saved ? "checkmark" : "doc.on.doc")
                .frame(maxWidth: .infinity)
        }
        #endif
    }

    #if os(iOS)
    private func save(_ image: PlatformImage) async {
        saveState = .saving
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            saveState = .saved
        } catch {
            let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            saveState = .failed(status == .denied || status == .restricted
                ? String(localized: "没有相册权限，请在系统设置中允许 Halo 添加照片")
                : error.localizedDescription)
        }
    }
    #endif

    /// The artwork is fetched first: the renderer draws what it is
    /// given and does not wait for images to load.
    private func render() async {
        let artwork: PlatformImage?
        if let artworkURL = track.album.picUrl?.resizedImageURL(300) {
            artwork = await ImageCache.shared.image(for: artworkURL)
        } else {
            artwork = nil
        }
        guard !Task.isCancelled else { return }

        let colors = artwork.map {
            ArtworkPalette.extract(from: $0, cacheKey: track.album.picUrl ?? "")
        } ?? .fallback
        let card = LyricShareCard(
            track: track,
            line: line,
            artwork: artwork,
            colors: colors
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(width: LyricShareCard.width, height: nil)
        #if os(iOS)
        image = renderer.uiImage
        #else
        image = renderer.nsImage
        #endif
    }
}

/// Rounds its content's height up to a whole number of points, top-aligned.
/// (Same shape as CommentShareCard's whole-point layout; kept separate
/// because that one is file-private.)
private struct LyricWholePointHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(proposal)
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private extension View {
    func lyricWholePointHeight() -> some View {
        LyricWholePointHeight { self }
    }
}

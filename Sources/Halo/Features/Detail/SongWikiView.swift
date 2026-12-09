import SwiftUI

/// 歌曲百科（batch 腿 A item 9）。
///
/// 端点：网易 `/api/song/play/about/block/page`（eapi，songId）。响应是 blocks → creatives →
/// resources 三层，uiElement 里带标题/描述/图片；类型按 creativeType
/// 分：songtag/songbiztag 是标签组，songcomment 是引言，sheet 是属性行，
/// 其余按标题 + 正文渲染。未知 creativeType 不崩：有内容就按默认行
/// 显示，没内容就跳过。
///
/// 只对网易歌曲开放：Track.isNetEaseResolvable 为 false（QQ/酷狗/汽水/
/// 波点曲目）或 id <= 0 时不发请求，直接说明“百科仅支持网易歌曲”。
/// 端点调不通 / 返回空时显示空态或错误 + 重试，不编百科正文。
struct SongWikiView: View {
    let track: Track

    @StateObject private var model = SongWikiModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Layout.sectionSpacing) {
                #if os(iOS)
                PageTitleHeader(title: "歌曲百科")
                    .padding(.horizontal, Theme.Layout.contentInset)
                #endif
                songHeader
                    .padding(.horizontal, Theme.Layout.contentInset)
                switch model.state {
                case .loading:
                    SongRowsSkeleton(rows: 4)
                case .loaded(let sections):
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: Theme.Layout.sectionHeaderSpacing) {
                            SectionHeader(title: LocalizedStringKey(section.title), largeTitle: true)
                                .padding(.horizontal, Theme.Layout.contentInset)
                            VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                                ForEach(section.rows) { row in
                                    wikiRow(row)
                                }
                            }
                            .padding(.horizontal, Theme.Layout.contentInset)
                        }
                    }
                case .empty(let reason):
                    EmptyStateView(icon: "book", title: LocalizedStringKey(reason))
                        .frame(minHeight: 200)
                case .failed(let message):
                    ErrorStateView(message: message) { Task { await model.load(track: track) } }
                        .frame(minHeight: 200)
                }
                PlayerClearanceSpacer()
            }
            .padding(.top, Theme.Layout.pageTopPadding)
            .padding(.bottom, Theme.Layout.contentInset - 8)
        }
        #if os(macOS)
        .navigationTitle("歌曲百科")
        #endif
        // Sheets had no wallpaper at all (2026-12-06 sheet-wallpaper
        // leg). The content is a ScrollView, transparent by default.
        .sheetWallpaperBackground()
        .task { await model.load(track: track) }
    }

    private var songHeader: some View {
        HStack(spacing: Theme.Spacing.control) {
            CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(128))
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.standard, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.standard, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                )
            VStack(alignment: .leading, spacing: Theme.Spacing.micro) {
                Text(track.name)
                    .font(Theme.Typography.trackTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if !track.artistNames.isEmpty {
                    Text(track.artistNames)
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func wikiRow(_ row: SongWikiRow) -> some View {
        switch row {
        case .text(let title, let body):
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                Text(body)
                    .font(Theme.Typography.body)
                    .foregroundStyle(.primary)
            }
        case .tags(let title, let values):
            VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                if !title.isEmpty {
                    Text(title)
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                // Chips flow: wraps onto multiple lines, same capsule
                // metrics as the search history chips.
                TagFlowLayout(spacing: Theme.Spacing.control) {
                    ForEach(values, id: \.self) { value in
                        Text(value)
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, Theme.Spacing.component)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(.primary.opacity(0.06)))
                            .foregroundStyle(.primary)
                    }
                }
            }
        case .quote(let body, let attribution):
            HStack(alignment: .top, spacing: Theme.Spacing.control) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(body)
                        .font(Theme.Typography.body)
                        .foregroundStyle(.primary)
                    if let attribution, !attribution.isEmpty {
                        Text(attribution)
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// 一行百科内容：正文、标签组或引言。
enum SongWikiRow: Identifiable, Hashable {
    case text(title: String?, body: String)
    case tags(title: String, values: [String])
    case quote(body: String, attribution: String?)

    var id: String {
        switch self {
        case .text(let title, let body): return "text:\(title ?? ""):\(body)"
        case .tags(let title, let values): return "tags:\(title):\(values.joined(separator: ","))"
        case .quote(let body, let attribution): return "quote:\(body):\(attribution ?? "")"
        }
    }
}

struct SongWikiSection: Identifiable, Hashable {
    let id: String
    let title: String
    let rows: [SongWikiRow]
}

/// 标签 chips 的自动换行布局：系统没有现成的 flow layout，用
/// Layout 协议按行排（宽了就换行），行间距与列间距都用传入值。
private struct TagFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placements = layout(proposal: proposal, subviews: subviews).placements
        for (index, point) in placements.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  proposal: ProposedViewSize(subviews[index].sizeThatFits(.unspecified)))
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews)
        -> (size: CGSize, placements: [CGPoint]) {
        let width = proposal.width ?? .infinity
        var placements: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            placements.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), placements)
    }
}

@MainActor
final class SongWikiModel: ObservableObject {
    enum State {
        case loading
        case loaded([SongWikiSection])
        case empty(reason: String)
        case failed(String)
    }

    @Published private(set) var state: State = .loading

    func load(track: Track) async {
        state = .loading
        guard track.isNetEaseResolvable, track.id > 0 else {
            state = .empty(reason: "百科仅支持网易歌曲")
            return
        }
        do {
            let data = try await MusicClient.shared.eapi(
                "/song/play/about/block/page", ["songId": track.id])
            let resp = try MusicClient.shared.decoded(SongWikiResponse.self, from: data)
            guard let payload = resp.data else {
                state = .empty(reason: "暂无百科内容")
                return
            }
            let sections = SongWikiModel.sections(from: payload.blocks)
            state = sections.isEmpty ? .empty(reason: "暂无百科内容") : .loaded(sections)
        } catch {
            if !Task.isCancelled { state = .failed(error.localizedDescription) }
        }
    }

    /// blocks → 展示用的 sections：只留有内容的 creative，未知类型按
    /// 默认行处理。纯函数，可单测。
    nonisolated static func sections(from blocks: [SongWikiBlock]) -> [SongWikiSection] {
        var sections: [SongWikiSection] = []
        for (blockIndex, block) in blocks.enumerated() {
            var rows: [SongWikiRow] = []
            for creative in block.creatives {
                // `rows` here is the local array; the builder is
                // `SongWikiModel.rows(for:)` — qualify it, or the
                // local shadows the function (build #28).
                rows += Self.rows(for: creative)
            }
            guard !rows.isEmpty else { continue }
            let title = block.uiElement?.mainTitle?.title?.nonEmpty
                ?? block.creatives.first?.uiElement?.mainTitle?.title?.nonEmpty
                ?? "歌曲百科"
            sections.append(SongWikiSection(id: "\(block.code)-\(blockIndex)", title: title, rows: rows))
        }
        return sections
    }

    private nonisolated static func rows(for creative: SongWikiCreative) -> [SongWikiRow] {
        let type = creative.creativeType?.lowercased() ?? ""
        let title = creative.uiElement?.mainTitle?.title?.nonEmpty
        let bodyTexts = creative.uiElement?.bodyTexts ?? []
        switch type {
        case "songtag", "songbiztag":
            let values = unique(
                creative.resources.compactMap { $0.uiElement?.mainTitle?.title?.nonEmpty } + bodyTexts)
            guard !values.isEmpty else { return [] }
            return [.tags(title: title ?? "标签", values: values)]
        case "songcomment":
            return creative.resources.compactMap { resource in
                guard let body = resource.uiElement?.descriptions.first?.description?.nonEmpty
                        ?? resource.uiElement?.bodyTexts.first else { return nil }
                return .quote(body: body, attribution: resource.uiElement?.mainTitle?.title?.nonEmpty)
            }
        case "sheet":
            let value = creative.uiElement?.buttons.first?.text?.nonEmpty
                ?? (creative.resources.isEmpty ? nil : "共 \(creative.resources.count) 项")
            guard let value else { return [] }
            return [.text(title: title, body: value)]
        default:
            var rows: [SongWikiRow] = []
            if !bodyTexts.isEmpty {
                rows.append(.text(title: title, body: bodyTexts.joined(separator: "\n")))
            }
            for resource in creative.resources {
                guard let resourceTitle = resource.uiElement?.mainTitle?.title?.nonEmpty else { continue }
                let resourceBody = resource.uiElement?.bodyTexts.joined(separator: "\n") ?? ""
                rows.append(.text(title: resourceTitle, body: resourceBody))
            }
            return rows
        }
    }

    private nonisolated static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

// MARK: - 百科响应（只按实际返回的字段解，缺字段就按空处理）

private struct SongWikiResponse: Decodable {
    let code: Int?
    let data: SongWikiPayload?
    let message: String?

    private enum CodingKeys: String, CodingKey { case code, data, message, msg }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try? c.decode(Int.self, forKey: .code)
        data = try? c.decode(SongWikiPayload.self, forKey: .data)
        message = (try? c.decode(String.self, forKey: .message))
            ?? (try? c.decode(String.self, forKey: .msg))
    }
}

struct SongWikiPayload: Decodable {
    let blocks: [SongWikiBlock]

    private enum CodingKeys: String, CodingKey { case blocks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blocks = (try? c.decode([SongWikiBlock].self, forKey: .blocks)) ?? []
    }
}

struct SongWikiBlock: Decodable {
    let code: String
    let uiElement: SongWikiUIElement?
    let creatives: [SongWikiCreative]

    private enum CodingKeys: String, CodingKey { case code, uiElement, creatives }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? c.decode(String.self, forKey: .code)) ?? ""
        uiElement = try? c.decode(SongWikiUIElement.self, forKey: .uiElement)
        creatives = (try? c.decode([SongWikiCreative].self, forKey: .creatives)) ?? []
    }
}

struct SongWikiCreative: Decodable {
    let creativeType: String?
    let uiElement: SongWikiUIElement?
    let resources: [SongWikiResource]

    private enum CodingKeys: String, CodingKey { case creativeType, uiElement, resources }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        creativeType = try? c.decode(String.self, forKey: .creativeType)
        uiElement = try? c.decode(SongWikiUIElement.self, forKey: .uiElement)
        resources = (try? c.decode([SongWikiResource].self, forKey: .resources)) ?? []
    }
}

struct SongWikiResource: Decodable {
    let resourceType: String?
    let resourceID: String?
    let uiElement: SongWikiUIElement?

    private enum CodingKeys: String, CodingKey { case resourceType, resourceId, uiElement }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resourceType = try? c.decode(String.self, forKey: .resourceType)
        if let string = try? c.decode(String.self, forKey: .resourceId) {
            resourceID = string
        } else if let number = try? c.decode(Int64.self, forKey: .resourceId) {
            resourceID = String(number)
        } else {
            resourceID = nil
        }
        uiElement = try? c.decode(SongWikiUIElement.self, forKey: .uiElement)
    }
}

struct SongWikiUIElement: Decodable {
    let mainTitle: SongWikiTitle?
    let subTitles: [SongWikiTitle]
    let descriptions: [SongWikiDescription]
    let buttons: [SongWikiButton]

    private enum CodingKeys: String, CodingKey {
        case mainTitle, subTitle, subTitles, descriptions, buttons
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mainTitle = try? c.decode(SongWikiTitle.self, forKey: .mainTitle)
        var subs = (try? c.decode([SongWikiTitle].self, forKey: .subTitles)) ?? []
        if subs.isEmpty, let single = try? c.decode(SongWikiTitle.self, forKey: .subTitle) {
            subs = [single]
        }
        subTitles = subs
        descriptions = (try? c.decode([SongWikiDescription].self, forKey: .descriptions)) ?? []
        buttons = (try? c.decode([SongWikiButton].self, forKey: .buttons)) ?? []
    }

    /// 正文行：描述 + 副标题，去空去重。
    var bodyTexts: [String] {
        var seen = Set<String>()
        return (descriptions.compactMap(\.description?.nonEmpty)
                + subTitles.compactMap(\.title?.nonEmpty))
            .filter { seen.insert($0).inserted }
    }
}

struct SongWikiTitle: Decodable {
    let title: String?
}

struct SongWikiDescription: Decodable {
    let description: String?
}

struct SongWikiButton: Decodable {
    let text: String?
}

private extension String {
    /// 空白串按 nil 算（标题/正文去空用）。
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

import SwiftUI
import CoreModels
import ServerKit
import PersistenceKit
import PlayerUI

/// 影片/剧集详情页（参考 SenPlayer）：全屏背景图 + 元信息 + 版本选择 + 季/分集。
struct MediaDetailView: View {
    let config: ServerConfig
    @Environment(ServerManager.self) private var serverManager
    @Environment(\.dismiss) private var dismiss

    @State private var item: MediaItem
    // 电影：自身版本；剧集：当前所选分集的版本
    @State private var sources: [MediaSource] = []
    @State private var selectedSourceID: String?
    // 剧集
    @State private var seasons: [MediaItem] = []
    @State private var episodes: [MediaItem] = []
    @State private var selectedSeasonID: String?
    @State private var selectedEpisode: MediaItem?

    @State private var playingItem: PlayableItem?
    @State private var loadingPlay = false
    // 播放器关闭时实际在播的集（用于返回后精确定位，不依赖服务器传播）
    @State private var lastPlayedID: String?
    @State private var lastPlayedPos: TimeInterval = 0

    @State private var people: [Person] = []
    @State private var similar: [MediaItem] = []
    @State private var isFavorite = false

    private let focusEpisodeID: MediaID?
    private let focusSeasonID: MediaID?
    private let resumeOverride: TimeInterval?

    init(
        config: ServerConfig, item: MediaItem,
        focusEpisodeID: MediaID? = nil, focusSeasonID: MediaID? = nil, resumeOverride: TimeInterval? = nil
    ) {
        self.config = config
        _item = State(initialValue: item)
        self.focusEpisodeID = focusEpisodeID
        self.focusSeasonID = focusSeasonID
        self.resumeOverride = resumeOverride
    }

    private var isSeries: Bool { item.kind == .series }
    private var playTarget: MediaItem? { isSeries ? selectedEpisode : item }
    private var currentOverview: String? { (isSeries ? selectedEpisode?.overview : nil) ?? item.overview }
    private var selectedSource: MediaSource? {
        sources.first { $0.id == selectedSourceID } ?? sources.first
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    backdrop
                    VStack(alignment: .leading, spacing: 14) {
                        Text(item.title).font(.title.bold())
                        metaLine
                        playButton
                        actionRow
                        if let overview = currentOverview, !overview.isEmpty {
                            Text(overview).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if isSeries { seriesSection }
                        if !people.isEmpty { castSection }
                        if !similar.isEmpty { similarSection }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 32)
            }
            .ignoresSafeArea(edges: .top)

            backButton.padding(.leading, 12).padding(.top, 4)
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .navigationBarBackButtonHidden(true)
        .overlay { if loadingPlay { ProgressView().controlSize(.large) } }
        .task { await loadDetail() }
        .onChange(of: playingItem) { old, new in
            #if os(macOS)
            if let p = new, old == nil {
                PlayerWindowManager.shared.present(
                    title: windowTitle(p),
                    onClose: { playingItem = nil }
                ) { player(for: p) }
            }
            #endif
            if old != nil, new == nil { Task { await refreshAfterPlayback() } }
        }
        #if os(iOS)
        .fullScreenCover(item: $playingItem) { p in player(for: p) }
        #endif
    }

    #if os(macOS)
    /// 独立窗口标题：剧集 "剧名 SxxExx 集名"，电影为片名。
    private func windowTitle(_ p: PlayableItem) -> String {
        if isSeries, let ep = selectedEpisode {
            let s = ep.parentIndex.map { String(format: "S%02d", $0) } ?? ""
            let e = ep.index.map { String(format: "E%02d", $0) } ?? ""
            let se = (s + e)
            return [item.title, se, ep.title].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return p.title
    }
    #endif

    // MARK: 顶部

    private var backButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.left")
                .font(.headline).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(.black.opacity(0.35), in: Circle())
        }
    }

    private var backdrop: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 320)
            .overlay {
                AsyncImage(url: item.backdropURL ?? item.posterURL) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: Color.gray.opacity(0.2)
                    }
                }
            }
            .clipped()
            .overlay(
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            )
    }

    private var metaLine: some View {
        let video = selectedSource?.videoStream
        let specs: [String] = [
            playTarget?.duration.map(runtimeString),
            dateText,
            isSeries && !seasons.isEmpty ? "共\(seasons.count)季" : nil,
            video?.resolutionLabel,
            video?.videoRange,
            selectedSource?.sizeBytes.map { String(format: "%.2fG", Double($0) / 1_073_741_824) },
        ].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let r = item.rating, r > 0 {
                    Label(String(format: "%.1f", r), systemImage: "star.fill")
                        .font(.subheadline.bold()).foregroundStyle(.orange)
                }
                if let rating = item.officialRating, !rating.isEmpty {
                    Text(rating)
                        .font(.caption.bold()).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.6)))
                }
            }
            Text(specs.joined(separator: "  ·  "))
                .font(.subheadline).foregroundStyle(.secondary)
            if !item.genres.isEmpty {
                Text(item.genres.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var dateText: String? {
        let target = playTarget ?? item
        if let d = target.updateDate { return "更新于 " + Self.dateFormatter.string(from: d) }
        if let d = item.premiereDate { return Self.dateFormatter.string(from: d) }
        return item.year.map(String.init)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月d日"
        return f
    }()

    private var playButton: some View {
        let resume = playTarget?.resumePosition ?? 0
        let dur = playTarget?.duration ?? 0
        let frac = dur > 0 ? min(max(resume / dur, 0), 1) : 0
        let label = resume > 1 ? "播放  \(hms(resume))" : "播放"
        return Button { Task { await play() } } label: {
            ZStack(alignment: .leading) {
                // 续播进度：更亮的一段叠在强调色之上。
                GeometryReader { geo in
                    if frac > 0 {
                        Rectangle().fill(.white.opacity(0.22))
                            .frame(width: geo.size.width * frac)
                    }
                }
                Label(label, systemImage: "play.fill")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
            }
            .frame(height: 52)
            .background(
                LinearGradient(
                    colors: [Color.accentColor, Color.accentColor.opacity(0.8)],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .clipShape(Capsule())
            .contentShape(Capsule())
            .shadow(color: Color.accentColor.opacity(0.35), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .frame(maxWidth: 320, alignment: .leading)
        #endif
    }

    private func hms(_ t: TimeInterval) -> String {
        let total = Int(t); let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private var actionRow: some View {
        HStack(spacing: 28) {
            if !sources.isEmpty { versionMenu }
            actionIcon("checkmark.circle") { Task { try? await serverManager.server(for: config).markWatched(playTarget?.id ?? item.id) } }
            favoriteButton
            Spacer()
        }
        .padding(.top, 2)
    }

    private var versionMenu: some View {
        Menu {
            ForEach(sources) { source in
                Button { selectedSourceID = source.id } label: {
                    if source.id == selectedSource?.id { Label(versionLabel(source), systemImage: "checkmark") }
                    else { Text(versionLabel(source)) }
                }
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "film.stack").font(.title3)
                Text("版本").font(.caption2)
            }
        }
        .tint(.primary)
    }

    private var favoriteButton: some View {
        Button {
            let newValue = !isFavorite
            isFavorite = newValue   // 乐观更新
            Task { await serverManager.toggleFavorite(item, on: newValue, for: config) }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isFavorite ? "heart.fill" : "heart").font(.title3)
                    .foregroundStyle(isFavorite ? Color.red : Color.primary)
                Text("收藏").font(.caption2).foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }

    private func actionIcon(_ system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: system).font(.title3)
                Text(label(for: system)).font(.caption2)
            }
        }
        .buttonStyle(.plain)
        .tint(.primary)
    }

    private func label(for system: String) -> String {
        switch system {
        case "checkmark.circle": return "已看"
        case "heart": return "收藏"
        default: return ""
        }
    }

    // MARK: 剧集（季 + 分集）

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if seasons.count > 1 {
                    Menu {
                        ForEach(seasons) { s in
                            Button(s.title) { Task { await selectSeason(s.id) } }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(currentSeasonTitle).font(.headline)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                    }
                    .tint(.primary)
                } else {
                    Text(currentSeasonTitle).font(.headline)
                }
                Spacer()
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(episodes) { ep in
                            let selected = ep.id == selectedEpisode?.id
                            Button { Task { await playEpisode(ep) } } label: {
                                EpisodeCard(
                                    item: ep,
                                    isSelected: selected,
                                    // 选中集跟随版本菜单显示当前版本的分辨率/大小
                                    resolutionOverride: selected ? selectedSource?.videoStream?.resolutionLabel : nil,
                                    sizeOverride: selected ? selectedSource?.sizeBytes : nil
                                )
                            }
                            .buttonStyle(.plain)
                            .id(ep.id)
                        }
                    }
                }
                .onChange(of: selectedEpisode?.id) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .leading) } }
                }
            }
        }
        .padding(.top, 8)
    }

    private var currentSeasonTitle: String {
        seasons.first { $0.id.rawValue == selectedSeasonID }?.title ?? "剧集"
    }

    // MARK: 演职人员 / 相似作品

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("演职人员").font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(people) { person in PersonCard(person: person) }
                }
            }
        }
    }

    private var similarSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("相似作品").font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(similar) { sim in
                        NavigationLink {
                            MediaDetailView(config: config, item: sim)
                        } label: {
                            PosterCard(item: sim)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: 播放

    private func player(for p: PlayableItem) -> some View {
        let server = serverManager.server(for: config)
        let entries = isSeries ? episodeEntries : []
        let startIdx = isSeries ? (episodes.firstIndex { $0.id == selectedEpisode?.id } ?? 0) : 0
        return VideoPlayerView(
            item: p,
            videoInfo: videoInfoString(selectedSource),
            playlist: entries,
            startIndex: startIdx,
            resolve: isSeries ? { idx in await resolveEpisode(idx) } : nil,
            onProgress: { itemID, position, _ in
                Task { try? await server.reportProgress(MediaID(itemID), position: position, state: .playing) }
            },
            onStarted: { itemID in
                Task { await server.reportPlaybackStart(MediaID(itemID)) }
            },
            onStopped: { itemID, position in
                lastPlayedID = itemID
                lastPlayedPos = position
                // 乐观更新首页「继续观看」：服务器 Resume 列表往往还未反映最新进度。
                if var played = episodes.first(where: { $0.id.rawValue == itemID }) {
                    played.resumePosition = position
                    played.seriesID = played.seriesID ?? item.id
                    played.seriesName = played.seriesName ?? item.title
                    serverManager.applyOptimisticResume(played, for: config)
                } else if !isSeries {
                    var m = item
                    m.resumePosition = position
                    serverManager.applyOptimisticResume(m, for: config)
                }
                Task {
                    await server.reportPlaybackStopped(MediaID(itemID), position: position)
                    await serverManager.refreshResume(for: config)
                }
            }
        )
    }

    private var episodeEntries: [PlaylistEntry] {
        episodes.map { ep in
            PlaylistEntry(
                id: ep.id.rawValue,
                title: ep.index.map { "E\($0) · \(ep.title)" } ?? ep.title,
                detail: ep.duration.map(runtimeString) ?? "",
                thumbnailURL: ep.posterURL
            )
        }
    }

    private func resolveEpisode(_ idx: Int) async -> PlayableItem? {
        guard episodes.indices.contains(idx) else { return nil }
        let ep = episodes[idx]
        let server = serverManager.server(for: config)
        let src = (try? await server.detail(ep.id))?.sources.first
        let info = try? await server.streamInfo(for: ep.id, options: StreamOptions(mediaSourceID: src?.id))
        return info?.playableItem(id: ep.id, title: ep.title, startPosition: ep.resumePosition ?? 0)
    }

    private func videoInfoString(_ source: MediaSource?) -> String? {
        guard let v = source?.videoStream else { return nil }
        var parts = ["HW"]
        if let c = v.codec { parts.append(c.uppercased()) }
        if let r = v.resolutionLabel { parts.append(r) }
        if let f = v.frameRate { parts.append("\(Int(f.rounded()))FPS") }
        if let b = v.bitrate, b > 0 { parts.append("\(b / 1000)kbps") }
        return parts.joined(separator: " ")
    }

    private func play() async {
        guard let target = playTarget else { return }
        loadingPlay = true
        defer { loadingPlay = false }
        let server = serverManager.server(for: config)
        let options = StreamOptions(mediaSourceID: selectedSource?.id)
        guard let info = try? await server.streamInfo(for: target.id, options: options) else { return }
        let resume = target.resumePosition ?? {
            guard let f = target.watchedFraction, let d = target.duration, f < 0.95 else { return 0 }
            return f * d
        }()
        playingItem = info.playableItem(id: target.id, title: target.title, startPosition: resume)
    }

    private func playEpisode(_ ep: MediaItem) async {
        await selectEpisode(ep)
        await play()
    }

    // MARK: 加载

    private func loadDetail() async {
        let server = serverManager.server(for: config)
        if let detail = try? await server.detail(item.id) {
            var merged = detail.item
            if merged.posterURL == nil { merged.posterURL = item.posterURL }
            if merged.backdropURL == nil { merged.backdropURL = item.backdropURL }
            if merged.resumePosition == nil { merged.resumePosition = item.resumePosition }
            item = merged
            isFavorite = merged.isFavorite
            people = detail.people
            if !isSeries {
                sources = detail.sources
                selectedSourceID = detail.sources.first?.id
            }
        }
        if isSeries {
            seasons = (try? await server.seasons(of: item.id)) ?? []
            selectedSeasonID = focusSeasonID?.rawValue ?? seasons.first?.id.rawValue
            await loadEpisodes()
        }
        similar = (try? await server.similar(item.id)) ?? []
    }

    /// 播放结束返回后刷新续播位置（详情页播放按钮）。
    private func refreshAfterPlayback() async {
        try? await Task.sleep(for: .milliseconds(1200))   // 等服务器处理最终进度上报
        await serverManager.refreshResume(for: config)    // 刷新"继续观看"
        if isSeries {
            // 定位到关闭时实际在播的那一集（播放中可能已切集）。
            await loadEpisodes(targetID: lastPlayedID.map(MediaID.init), preferFocus: false)
            // 乐观更新续播位置：服务器可能还没处理 Stopped。
            if var ep = selectedEpisode, ep.id.rawValue == lastPlayedID,
               (ep.resumePosition ?? 0) < lastPlayedPos {
                ep.resumePosition = lastPlayedPos
                selectedEpisode = ep
            }
        } else {
            let server = serverManager.server(for: config)
            guard let d = try? await server.detail(item.id) else { return }
            var it = item
            it.resumePosition = d.item.resumePosition
            it.watchedFraction = d.item.watchedFraction
            item = it
        }
    }

    private func selectSeason(_ id: MediaID) async {
        selectedSeasonID = id.rawValue
        await loadEpisodes()
    }

    private func loadEpisodes(targetID: MediaID? = nil, preferFocus: Bool = true) async {
        guard let sid = selectedSeasonID else { return }
        let server = serverManager.server(for: config)
        let eps = (try? await server.episodes(of: item.id, seasonID: MediaID(sid))) ?? []
        episodes = eps
        // 定位：显式目标（刚播的集）> 聚焦集（继续观看进入）> 在看的集 > 第一个未看完 > 第一集
        let target = targetID.flatMap { id in eps.first { $0.id == id } }
            ?? (preferFocus ? focusEpisodeID.flatMap { fid in eps.first { $0.id == fid } } : nil)
            ?? eps.first { ($0.resumePosition ?? 0) > 0 }
            ?? eps.first { ($0.watchedFraction ?? 0) < 0.9 }
            ?? eps.first
        if let target { await selectEpisode(target) }
    }

    private func selectEpisode(_ ep: MediaItem) async {
        selectedEpisode = ep
        sources = []
        selectedSourceID = nil
        let server = serverManager.server(for: config)
        if let detail = try? await server.detail(ep.id) {
            var merged = detail.item
            if merged.posterURL == nil { merged.posterURL = ep.posterURL }
            if merged.resumePosition == nil { merged.resumePosition = ep.resumePosition }
            // 来自"继续观看"的定位集，用传入的精确续播位置。
            if ep.id == focusEpisodeID, let r = resumeOverride { merged.resumePosition = r }
            selectedEpisode = merged
            sources = detail.sources
            selectedSourceID = detail.sources.first?.id
        }
    }

    // MARK: 文案

    private func versionLabel(_ s: MediaSource) -> String {
        var parts: [String] = []
        if let r = s.videoStream?.resolutionLabel { parts.append(r) }
        if let b = s.videoStream?.bitrate, b > 0 { parts.append("\(b / 1_000_000)mbps") }
        if let size = s.sizeBytes { parts.append(String(format: "%.1fG", Double(size) / 1_073_741_824)) }
        return parts.isEmpty ? s.displayName : parts.joined(separator: " · ")
    }

    private func runtimeString(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        return m >= 60 ? "\(m / 60)小时\(m % 60)分" : "\(m)分钟"
    }
}

/// 分集卡片（横向）。
private struct EpisodeCard: View {
    let item: MediaItem
    let isSelected: Bool
    var resolutionOverride: String? = nil
    var sizeOverride: Int64? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: item.posterURL) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: ZStack { Color.gray.opacity(0.25); Image(systemName: "play.tv").foregroundStyle(.secondary) }
                }
            }
            .frame(width: 200, height: 112)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if let badge = mediaBadge {
                    Text(badge)
                        .font(.caption2.bold().monospacedDigit())
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2))

            Text(episodeTitle).font(.caption.bold()).lineLimit(1)
            Text(item.overview ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(width: 200, alignment: .leading)
    }

    private var episodeTitle: String {
        if let n = item.index { return "E\(n) · \(item.title)" }
        return item.title
    }

    /// 缩略图角标：分辨率 + 大小（选中集优先用当前版本的值）。
    private var mediaBadge: String? {
        var parts: [String] = []
        let resolution = resolutionOverride ?? item.resolution
        let size = sizeOverride ?? item.sizeBytes
        if let r = resolution, !r.isEmpty { parts.append(r) }
        if let s = size, s > 0 {
            let gb = Double(s) / 1_073_741_824
            parts.append(gb >= 1 ? String(format: "%.1fG", gb) : String(format: "%.0fM", Double(s) / 1_048_576))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// 演职人员卡片（圆形头像 + 姓名 + 角色）。
private struct PersonCard: View {
    let person: Person

    var body: some View {
        VStack(spacing: 6) {
            AsyncImage(url: person.imageURL) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: ZStack { Color.gray.opacity(0.25); Image(systemName: "person.fill").foregroundStyle(.secondary) }
                }
            }
            .frame(width: 76, height: 76)
            .clipShape(Circle())

            Text(person.name).font(.caption.bold()).lineLimit(1)
            Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 88)
    }

    private var subtitle: String {
        if let c = person.character, !c.isEmpty { return c }
        switch person.role {
        case .director: return "导演"
        case .writer: return "编剧"
        case .producer: return "制片"
        case .actor: return "演员"
        case .other: return ""
        }
    }
}

import SwiftUI
import CoreModels
import ServerKit
import PersistenceKit
import PlayerUI

/// 服务器首页：每个媒体库一行，横向展示前 20 部，可「查看全部」。
struct ServerBrowseView: View {
    let config: ServerConfig
    @Environment(ServerManager.self) private var serverManager
    @Environment(\.modelContext) private var modelContext

    @State private var libraries: [Library] = []
    @State private var pages: [String: ItemPage] = [:]
    @State private var loading = true
    @State private var error: String?

    private var resume: [MediaItem] { serverManager.resume[config.id] ?? [] }

    @State private var searchText = ""
    @State private var searchResults: [MediaItem] = []
    @State private var searching = false

    private let gridColumns = [GridItem(.adaptive(minimum: 110), spacing: 14)]

    var body: some View {
        ScrollView {
            if !searchText.isEmpty {
                searchResultsView
            } else if loading {
                ProgressView().padding(.top, 60)
            } else if let error {
                ContentUnavailableView("加载失败", systemImage: "wifi.exclamationmark", description: Text(error))
                    .padding(.top, 60)
            } else {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if !resume.isEmpty {
                        resumeSection
                    }
                    ForEach(libraries) { lib in
                        section(for: lib)
                    }
                }
                .padding(.vertical)
            }
        }
        .navigationTitle(config.displayName)
        .searchable(text: $searchText, prompt: "搜索影片 / 剧集")
        .refreshable { await reload() }
        .task { await load() }
        .task(id: searchText) { await runSearch() }
    }

    @ViewBuilder
    private var searchResultsView: some View {
        if searching {
            ProgressView().padding(.top, 60)
        } else if searchResults.isEmpty {
            ContentUnavailableView.search(text: searchText).padding(.top, 60)
        } else {
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
                ForEach(searchResults) { item in
                    NavigationLink {
                        MediaDetailView(config: config, item: item)
                    } label: {
                        PosterCard(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }

    private func runSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { searchResults = []; searching = false; return }
        searching = true
        try? await Task.sleep(for: .milliseconds(300))   // 防抖
        if Task.isCancelled { return }
        searchResults = (try? await serverManager.server(for: config).search(query)) ?? []
        searching = false
    }

    private var resumeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("继续观看").font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(resume) { item in
                        NavigationLink {
                            resumeDestination(item)
                        } label: {
                            ContinueWatchingCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    /// 继续观看：分集进入剧集详情并定位到该集 + 续播；其余进自身详情。
    @ViewBuilder
    private func resumeDestination(_ item: MediaItem) -> some View {
        if item.kind == .episode, let seriesID = item.seriesID {
            MediaDetailView(
                config: config,
                item: MediaItem(id: seriesID, title: item.title, kind: .series,
                                posterURL: item.posterURL, backdropURL: item.backdropURL),
                focusEpisodeID: item.id,
                focusSeasonID: item.seasonID,
                resumeOverride: item.resumePosition
            )
        } else {
            MediaDetailView(config: config, item: item)
        }
    }

    @ViewBuilder
    private func section(for lib: Library) -> some View {
        let page = pages[lib.id.rawValue]
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                ServerItemsView(config: config, library: lib)
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(lib.name).font(.title3.bold()).foregroundStyle(.primary)
                    Spacer()
                    if let total = page?.total {
                        Text("\(total)").foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(page?.items ?? []) { item in
                        NavigationLink {
                            MediaDetailView(config: config, item: item)
                        } label: {
                            PosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func load() async {
        // 命中缓存则秒开，不重新拉取库；继续观看由 serverManager.resume 驱动，单独刷新。
        if let cached = serverManager.browseData(for: config.id) {
            libraries = cached.libraries
            pages = cached.pages
            loading = false
            await serverManager.refreshResume(for: config)
            return
        }
        await reload()
    }

    private func reload() async {
        loading = libraries.isEmpty
        error = nil
        config.lastUsedAt = .now
        try? modelContext.save()
        let server = serverManager.server(for: config)
        do {
            let libs = try await server.libraries()
            await serverManager.refreshResume(for: config)
            var pg: [String: ItemPage] = [:]
            for lib in libs {
                pg[lib.id.rawValue] = try? await server.items(in: lib, startIndex: 0, limit: 20)
            }
            libraries = libs
            pages = pg
            loading = false
            serverManager.storeBrowseData(
                ServerBrowseData(libraries: libs, resume: [], pages: pg), for: config.id
            )
        } catch {
            self.error = "无法连接服务器，请检查网络或重新登录"
            loading = false
        }
    }
}

/// 某媒体库的全部条目（网格 + 分页加载）。
struct ServerItemsView: View {
    let config: ServerConfig
    let library: Library
    @Environment(ServerManager.self) private var serverManager

    @State private var items: [MediaItem] = []
    @State private var total = 0
    @State private var loading = true
    @State private var loadingMore = false

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 14)]

    var body: some View {
        ScrollView {
            if loading {
                ProgressView().padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(items) { item in
                        NavigationLink {
                            MediaDetailView(config: config, item: item)
                        } label: {
                            PosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                        .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
                    }
                }
                .padding()
                if loadingMore { ProgressView().padding() }
            }
        }
        .navigationTitle(library.name)
        .task { if items.isEmpty { await loadMore() } }
    }

    private func loadMore() async {
        guard !loadingMore, items.count == 0 || items.count < total else { return }
        loadingMore = true
        if let page = try? await serverManager.server(for: config)
            .items(in: library, startIndex: items.count, limit: 60) {
            items.append(contentsOf: page.items)
            total = page.total
        }
        loading = false
        loadingMore = false
    }
}

/// 继续观看横版卡片（缩略图 + 进度 + 剧名 + 季集）。
struct ContinueWatchingCard: View {
    let item: MediaItem

    private var fraction: Double {
        guard let pos = item.resumePosition, let dur = item.duration, dur > 0 else { return 0 }
        return min(max(pos / dur, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottom) {
                AsyncImage(url: item.backdropURL ?? item.posterURL) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: ZStack { Color.gray.opacity(0.25); Image(systemName: "film").foregroundStyle(.secondary) }
                    }
                }
                .frame(width: 220, height: 124)
                .clipped()

                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(radius: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let pos = item.resumePosition, let dur = item.duration, dur > 0 {
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            Text("\(timeString(pos)) / \(timeString(dur))")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.white)
                                .padding(6)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.white.opacity(0.3))
                                Rectangle().fill(.tint).frame(width: geo.size.width * fraction)
                            }
                        }
                        .frame(height: 3)
                    }
                }
            }
            .frame(width: 220, height: 124)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(item.seriesName ?? item.title).font(.subheadline).lineLimit(1)
            Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 220, alignment: .leading)
    }

    private var subtitle: String {
        if item.kind == .episode {
            let s = item.parentIndex.map { String(format: "S%02d", $0) }
            let e = item.index.map { String(format: "E%02d", $0) }
            return [s, e, item.title].compactMap { $0 }.joined(separator: " · ")
        }
        return item.year.map(String.init) ?? ""
    }

    private func timeString(_ t: TimeInterval) -> String {
        let total = Int(t); let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// 海报卡片（横向行 / 网格共用）。
struct PosterCard: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: item.posterURL) { phase in
                    switch phase {
                    case .success(let image): image.resizable().aspectRatio(contentMode: .fill)
                    default:
                        ZStack { Color.gray.opacity(0.25); Image(systemName: "film").foregroundStyle(.secondary) }
                    }
                }
                .frame(width: 110, height: 165)
                .clipped()

                if let r = item.rating, r > 0 {
                    Text(String(format: "%.1f", r))
                        .font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white).padding(4)
                }
                if let frac = item.watchedFraction, frac > 0, frac < 0.97 {
                    GeometryReader { geo in
                        Rectangle().fill(.tint)
                            .frame(width: geo.size.width * frac, height: 3)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(height: 3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // 固定高度的文字区，保证所有卡片等高对齐。
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.caption).lineLimit(1)
                Text(item.year.map(String.init) ?? " ").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 110, height: 34, alignment: .topLeading)
        }
        .frame(width: 110)
    }
}

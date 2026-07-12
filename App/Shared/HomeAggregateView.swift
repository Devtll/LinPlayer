import SwiftUI
import SwiftData
import CoreModels
import ServerKit
import PersistenceKit

/// 聚合首页：把所有已添加服务器的「继续观看」「最近添加」汇总到一处。
struct HomeAggregateView: View {
    @Environment(ServerManager.self) private var serverManager
    @Query(sort: [SortDescriptor(\ServerConfig.lastUsedAt, order: .reverse)])
    private var servers: [ServerConfig]

    @State private var latest: [UUID: [MediaItem]] = [:]
    @State private var loading = true

    /// 服务器条目配对（携带来源 config，便于跳转到对应服务器详情）。
    private struct Entry: Identifiable {
        let config: ServerConfig
        let item: MediaItem
        var id: String { "\(config.id.uuidString)#\(item.id.rawValue)" }
    }

    /// 跨服务器聚合的继续观看：统一按最后播放时间排序。
    private var resumeEntries: [Entry] {
        servers.flatMap { cfg in
            (serverManager.resume[cfg.id] ?? []).map { Entry(config: cfg, item: $0) }
        }
        .sorted { ($0.item.lastPlayedDate ?? .distantPast) > ($1.item.lastPlayedDate ?? .distantPast) }
    }

    private var latestEntries: [Entry] {
        servers.flatMap { cfg in
            (latest[cfg.id] ?? []).map { Entry(config: cfg, item: $0) }
        }
    }

    private var favoriteEntries: [Entry] {
        servers.flatMap { cfg in
            (serverManager.favorites[cfg.id] ?? []).map { Entry(config: cfg, item: $0) }
        }
    }

    var body: some View {
        ScrollView {
            if servers.isEmpty {
                ContentUnavailableView(
                    "还没有流媒体服务器",
                    systemImage: "rectangle.stack.badge.plus",
                    description: Text("在「资源库」里添加 Emby 或 Jellyfin 服务器后，这里会汇总你的继续观看与最近添加。")
                )
                .padding(.top, 80)
            } else if loading && resumeEntries.isEmpty && latestEntries.isEmpty {
                ProgressView().padding(.top, 80)
            } else {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if !resumeEntries.isEmpty {
                        row(title: "继续观看") {
                            ForEach(resumeEntries) { e in
                                NavigationLink { resumeDestination(e) } label: {
                                    ContinueWatchingCard(item: e.item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if !favoriteEntries.isEmpty {
                        row(title: "收藏", more: AnyView(FavoritesView())) {
                            ForEach(favoriteEntries) { e in
                                NavigationLink {
                                    MediaDetailView(config: e.config, item: e.item)
                                } label: {
                                    PosterCard(item: e.item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if !latestEntries.isEmpty {
                        row(title: "最近添加") {
                            ForEach(latestEntries) { e in
                                NavigationLink {
                                    MediaDetailView(config: e.config, item: e.item)
                                } label: {
                                    PosterCard(item: e.item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if resumeEntries.isEmpty && latestEntries.isEmpty && favoriteEntries.isEmpty && !loading {
                        ContentUnavailableView("暂无内容", systemImage: "play.rectangle")
                            .padding(.top, 60)
                    }
                }
                .padding(.vertical)
            }
        }
        .navigationTitle("首页")
        .refreshable { await reload() }
        .task { await load() }
    }

    @ViewBuilder
    private func row<Content: View>(
        title: String, more: AnyView? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title3.bold())
                Spacer()
                if let more {
                    NavigationLink { more } label: {
                        HStack(spacing: 2) {
                            Text("更多")
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) { content() }
                    .padding(.horizontal)
            }
        }
    }

    /// 继续观看：分集进剧集详情并定位该集 + 续播；其余进自身详情。
    @ViewBuilder
    private func resumeDestination(_ e: Entry) -> some View {
        let item = e.item
        if item.kind == .episode, let seriesID = item.seriesID {
            MediaDetailView(
                config: e.config,
                item: MediaItem(id: seriesID, title: item.title, kind: .series,
                                posterURL: item.posterURL, backdropURL: item.backdropURL),
                focusEpisodeID: item.id,
                focusSeasonID: item.seasonID,
                resumeOverride: item.resumePosition
            )
        } else {
            MediaDetailView(config: e.config, item: item)
        }
    }

    private func load() async {
        if !latest.isEmpty || !resumeEntries.isEmpty { loading = false }
        await reload()
    }

    private func reload() async {
        await withTaskGroup(of: (UUID, [MediaItem]).self) { group in
            for cfg in servers {
                let id = cfg.id
                let server = serverManager.server(for: cfg)
                // 继续观看 / 收藏走 serverManager 缓存，直接刷新。
                await serverManager.refreshResume(for: cfg)
                await serverManager.refreshFavorites(for: cfg)
                group.addTask {
                    let items = (try? await server.latestItems(limit: 20)) ?? []
                    return (id, items)
                }
            }
            for await (id, items) in group {
                if !items.isEmpty { latest[id] = items }
            }
        }
        loading = false
    }
}

import SwiftUI
import SwiftData
import CoreModels
import ServerKit
import PersistenceKit

/// 收藏总览：跨所有服务器聚合，按「电影 / 电视剧」分类展示。
struct FavoritesView: View {
    @Environment(ServerManager.self) private var serverManager
    @Query(sort: [SortDescriptor(\ServerConfig.lastUsedAt, order: .reverse)])
    private var servers: [ServerConfig]

    private enum Category: Hashable { case movie, series }
    @State private var category: Category = .movie
    @State private var loading = true

    private struct Entry: Identifiable {
        let config: ServerConfig
        let item: MediaItem
        var id: String { "\(config.id.uuidString)#\(item.id.rawValue)" }
    }

    private var allEntries: [Entry] {
        servers.flatMap { cfg in
            (serverManager.favorites[cfg.id] ?? []).map { Entry(config: cfg, item: $0) }
        }
    }
    private var movies: [Entry] { allEntries.filter { $0.item.kind == .movie } }
    private var series: [Entry] { allEntries.filter { $0.item.kind == .series } }
    private var shown: [Entry] { category == .movie ? movies : series }

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 16)]

    var body: some View {
        Group {
            if allEntries.isEmpty {
                if loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        "还没有收藏",
                        systemImage: "heart",
                        description: Text("在影片详情页点「收藏」，就会出现在这里。")
                    )
                }
            } else {
                content
            }
        }
        .navigationTitle("收藏")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await reload() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            picker
                .padding(.horizontal)
                .padding(.vertical, 10)
            ScrollView {
                if shown.isEmpty {
                    ContentUnavailableView(
                        category == .movie ? "没有收藏的电影" : "没有收藏的电视剧",
                        systemImage: category == .movie ? "film" : "tv"
                    )
                    .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(shown) { e in
                            NavigationLink {
                                MediaDetailView(config: e.config, item: e.item)
                            } label: {
                                PosterCard(item: e.item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private var picker: some View {
        Picker("分类", selection: $category.animation(.easeInOut(duration: 0.2))) {
            Text("电影 (\(movies.count))").tag(Category.movie)
            Text("电视剧 (\(series.count))").tag(Category.series)
        }
        .pickerStyle(.segmented)
    }

    private func load() async {
        // 默认落在有内容的分类上。
        if movies.isEmpty && !series.isEmpty { category = .series }
        await reload()
    }

    private func reload() async {
        await withTaskGroup(of: Void.self) { group in
            for cfg in servers {
                group.addTask { await serverManager.refreshFavorites(for: cfg) }
            }
        }
        loading = false
        if movies.isEmpty && !series.isEmpty { category = .series }
        else if series.isEmpty && !movies.isEmpty { category = .movie }
    }
}

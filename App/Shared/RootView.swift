import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import CoreModels
import PlayerUI
import PlaybackKit
import PersistenceKit

/// 本地文件页：最近播放列表 + 打开本地视频。作为资源库"本地文件"卡片的目的地。
struct LocalHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\PlaybackProgress.updatedAt, order: .reverse)])
    private var recents: [PlaybackProgress]

    @State private var playingItem: PlayableItem?
    @State private var showImporter = false

    var body: some View {
        Group {
            if recents.isEmpty {
                emptyState
            } else {
                recentList
            }
        }
        .navigationTitle("本地文件")
        .toolbar {
            Button { showImporter = true } label: { Label("打开视频", systemImage: "plus") }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie, .item],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first { open(url) }
        }
        #if os(macOS)
        .onChange(of: playingItem) { old, new in
            if let item = new, old == nil {
                PlayerWindowManager.shared.present(
                    title: item.title,
                    onClose: { playingItem = nil }
                ) { player(for: item) }
            }
        }
        #else
        .fullScreenCover(item: $playingItem) { item in
            player(for: item)
        }
        #endif
    }

    private var emptyState: some View {
        VStack(spacing: 24) {
            Image(systemName: "play.rectangle.on.rectangle.fill")
                .font(.system(size: 72)).foregroundStyle(.tint)
            Text("还没有播放记录").font(.title3.bold())
            Button { showImporter = true } label: {
                Label("打开视频", systemImage: "folder").padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recentList: some View {
        List {
            Section("最近播放") {
                ForEach(recents) { record in
                    Button { playRecent(record) } label: { RecentRow(record: record) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                ProgressStore(modelContext).delete(record)
                            } label: { Label("删除", systemImage: "trash") }
                        }
                }
            }
        }
    }

    private func player(for item: PlayableItem) -> some View {
        VideoPlayerView(item: item, onProgress: { id, position, duration in
            ProgressStore(modelContext).save(itemID: id, position: position, duration: duration)
        })
    }

    private func open(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        let store = ProgressStore(modelContext)
        let resume = store.resumePosition(for: url.path)
        store.recordOpen(
            itemID: url.path,
            title: url.deletingPathExtension().lastPathComponent,
            bookmarkData: SecurityScopedBookmark.create(url)
        )
        generateThumbnail(url: url, itemID: url.path, at: max(resume, 3))
        playingItem = PlayableItem(
            id: MediaID(url.path),
            title: url.deletingPathExtension().lastPathComponent,
            url: url, startPosition: resume
        )
    }

    private func playRecent(_ record: PlaybackProgress) {
        guard let data = record.bookmarkData, let url = SecurityScopedBookmark.resolve(data) else {
            ProgressStore(modelContext).delete(record); return
        }
        _ = url.startAccessingSecurityScopedResource()
        let resume = ProgressStore(modelContext).resumePosition(for: record.itemID)
        playingItem = PlayableItem(
            id: MediaID(record.itemID), title: record.title, url: url, startPosition: resume
        )
    }

    private func generateThumbnail(url: URL, itemID: String, at time: TimeInterval) {
        let provider = ThumbnailProvider(url: url)
        Task { @MainActor in
            guard let cg = await provider.image(at: time), let data = ImageData.jpeg(from: cg) else { return }
            ProgressStore(modelContext).saveThumbnail(itemID: itemID, data: data)
        }
    }
}

import Foundation
import Observation
import CoreModels
import ServerKit
import PersistenceKit

/// 服务器首页已加载的数据（用于缓存，避免每次重进都重新拉取）。
struct ServerBrowseData {
    var libraries: [Library]
    var resume: [MediaItem]
    var pages: [String: ItemPage]
}

/// 管理已连接的流媒体服务器实例（按配置缓存），并提供登录校验。
@MainActor
@Observable
final class ServerManager {
    @ObservationIgnored private var connected: [UUID: any MediaServer] = [:]
    @ObservationIgnored private var browseCache: [UUID: ServerBrowseData] = [:]

    /// 服务器原始的继续观看列表（未合并乐观项）。
    @ObservationIgnored private var serverResume: [UUID: [MediaItem]] = [:]
    /// 本地乐观续播项（最新在前）：服务器尚未反映最新进度时先行展示，待服务器追上自动清除。
    @ObservationIgnored private var optimisticResume: [UUID: [MediaItem]] = [:]

    /// 继续观看（可观察，播放结束后刷新即驱动 UI 更新）。
    var resume: [UUID: [MediaItem]] = [:]

    /// 收藏（可观察，按服务器配置分组）。
    var favorites: [UUID: [MediaItem]] = [:]

    init() {
        loadOptimistic()
    }

    func refreshFavorites(for config: ServerConfig) async {
        // 仅在请求成功时更新（成功返回空=清空；失败=保留旧值，避免闪烁）。
        guard let items = try? await server(for: config).favorites() else { return }
        favorites[config.id] = items
    }

    /// 收藏 / 取消收藏，乐观更新缓存后再上报服务器。
    func toggleFavorite(_ item: MediaItem, on isFavorite: Bool, for config: ServerConfig) async {
        var list = favorites[config.id] ?? []
        if isFavorite {
            if !list.contains(where: { $0.id == item.id }) {
                var it = item; it.isFavorite = true
                list.insert(it, at: 0)
            }
        } else {
            list.removeAll { $0.id == item.id }
        }
        favorites[config.id] = list
        try? await server(for: config).setFavorite(item.id, isFavorite)
        await refreshFavorites(for: config)
    }

    func refreshResume(for config: ServerConfig) async {
        // 仅在请求成功时更新（失败保留旧值，避免继续观看闪烁）。
        guard let items = try? await server(for: config).resumeItems() else { return }
        serverResume[config.id] = items
        // 乐观项清理：服务器已追上（>= 乐观位置，留 5s 容差）、写入超过 10 分钟（服务器久未反映
        // = 上报失败或已看完被移出）、或无时间戳的旧存量，全部清除，避免"幽灵"记录霸占列表。
        if var opts = optimisticResume[config.id] {
            opts.removeAll { o in
                if let srv = items.first(where: { $0.id.rawValue == o.id.rawValue }),
                   (srv.resumePosition ?? 0) + 5 >= (o.resumePosition ?? 0) { return true }
                guard let t = o.lastPlayedDate else { return true }   // 旧数据无时间戳 → 清
                return Date.now.timeIntervalSince(t) > 600
            }
            optimisticResume[config.id] = opts
            saveOptimistic()
        }
        rebuildResume(config.id)
    }

    /// 播放结束时乐观写入续播位置，立即驱动首页「继续观看」更新；
    /// 持久化以便杀进程后仍展示，之后 refreshResume 与服务器对账，服务器追上后自动让位。
    func applyOptimisticResume(_ item: MediaItem, for config: ServerConfig) {
        var item = item
        item.lastPlayedDate = .now   // 统一按最后播放时间排序
        var opts = optimisticResume[config.id] ?? []
        // 去重：同条目、同剧集只保留最新一项
        opts.removeAll { $0.id.rawValue == item.id.rawValue }
        if let s = item.seriesID?.rawValue {
            opts.removeAll { $0.seriesID?.rawValue == s }
        }
        opts.insert(item, at: 0)
        if opts.count > 30 { opts = Array(opts.prefix(30)) }
        optimisticResume[config.id] = opts
        saveOptimistic()
        rebuildResume(config.id)
    }

    /// 合并乐观项与服务器列表：不分来源，统一按最后播放时间排序；
    /// 同条目 / 同剧集只保留时间最新的一项（其它设备同步来的更新记录会正确排前）。
    private func rebuildResume(_ id: UUID) {
        func newer(_ a: MediaItem, _ b: MediaItem) -> MediaItem {
            (a.lastPlayedDate ?? .distantPast) >= (b.lastPlayedDate ?? .distantPast) ? a : b
        }
        // 同条目去重（乐观 vs 服务器取较新）
        var byItem: [String: MediaItem] = [:]
        for item in (optimisticResume[id] ?? []) + (serverResume[id] ?? []) {
            let key = item.id.rawValue
            byItem[key] = byItem[key].map { newer(item, $0) } ?? item
        }
        // 同剧集去重（只保留最新一集）
        var bySeries: [String: MediaItem] = [:]
        var singles: [MediaItem] = []
        for item in byItem.values {
            if let s = item.seriesID?.rawValue {
                bySeries[s] = bySeries[s].map { newer(item, $0) } ?? item
            } else {
                singles.append(item)
            }
        }
        resume[id] = (Array(bySeries.values) + singles).sorted {
            ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast)
        }
    }

    // MARK: 乐观续播持久化

    private static let optimisticKey = "optimisticResume.v1"

    private func saveOptimistic() {
        let keyed = Dictionary(uniqueKeysWithValues: optimisticResume.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(keyed) {
            UserDefaults.standard.set(data, forKey: Self.optimisticKey)
        }
    }

    private func loadOptimistic() {
        guard let data = UserDefaults.standard.data(forKey: Self.optimisticKey),
              let keyed = try? JSONDecoder().decode([String: [MediaItem]].self, from: data) else { return }
        for (k, v) in keyed {
            guard let id = UUID(uuidString: k) else { continue }
            optimisticResume[id] = v
            resume[id] = v   // 先以持久化项驱动首页，待 refreshResume 与服务器对账
        }
    }

    func browseData(for id: UUID) -> ServerBrowseData? { browseCache[id] }
    func storeBrowseData(_ data: ServerBrowseData, for id: UUID) { browseCache[id] = data }
    func invalidateBrowse(_ id: UUID) { browseCache[id] = nil }

    /// 取得（或恢复）某配置对应的服务器实例。
    func server(for config: ServerConfig) -> any MediaServer {
        if let existing = connected[config.id] { return existing }
        let server = MediaServerFactory.make(for: config.kind)
        if !config.accessToken.isEmpty, let base = config.baseURL {
            server.restore(session: ServerSession(
                kind: config.kind, baseURL: base,
                accessToken: config.accessToken, userID: config.userID
            ))
        }
        connected[config.id] = server
        return server
    }

    /// 测试连接并登录，返回会话（供添加/编辑保存）。
    func authenticate(
        kind: ServerKind, baseURL: URL, username: String, password: String
    ) async throws -> ServerSession {
        let server = MediaServerFactory.make(for: kind)
        let session = try await server.authenticate(ServerCredentials(
            kind: kind, baseURL: baseURL, username: username, password: password
        ))
        return session
    }

    func forget(_ config: ServerConfig) {
        connected[config.id] = nil
    }
}

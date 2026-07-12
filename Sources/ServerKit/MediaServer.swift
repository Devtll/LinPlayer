import Foundation
import CoreModels

/// 流媒体服务器统一抽象。Jellyfin / Emby / Plex 各自实现。
public protocol MediaServer: AnyObject {
    var kind: ServerKind { get }
    var session: ServerSession? { get }

    /// 登录并建立会话。
    func authenticate(_ credentials: ServerCredentials) async throws -> ServerSession

    /// 用已保存的会话（令牌 + 用户）恢复连接，免重新登录。
    func restore(session: ServerSession)

    /// 媒体库列表。
    func libraries() async throws -> [Library]

    /// 某个库内的条目（分页，含总数）。
    func items(in library: Library, startIndex: Int, limit: Int) async throws -> ItemPage

    /// 继续观看（未看完）的条目。
    func resumeItems() async throws -> [MediaItem]

    /// 最近添加的条目（用于聚合首页）。
    func latestItems(limit: Int) async throws -> [MediaItem]

    /// 已收藏的条目。
    func favorites() async throws -> [MediaItem]

    /// 设置 / 取消收藏。
    func setFavorite(_ id: MediaID, _ isFavorite: Bool) async throws

    /// 跨库搜索。
    func search(_ query: String) async throws -> [MediaItem]

    /// 剧集的季列表。
    func seasons(of seriesID: MediaID) async throws -> [MediaItem]

    /// 某季的分集列表。
    func episodes(of seriesID: MediaID, seasonID: MediaID) async throws -> [MediaItem]

    /// 条目详情（音轨 / 字幕 / 媒体源）。
    func detail(_ id: MediaID) async throws -> MediaDetail

    /// 相似 / 推荐作品。
    func similar(_ id: MediaID) async throws -> [MediaItem]

    /// 协商播放地址（优先 Direct Play，否则转码）。
    func streamInfo(for id: MediaID, options: StreamOptions) async throws -> StreamInfo

    /// 开始播放（注册会话，使服务器"继续观看"正确更新）。
    func reportPlaybackStart(_ id: MediaID) async

    /// 上报播放进度（续播 / 跨设备同步）。
    func reportProgress(_ id: MediaID, position: TimeInterval, state: PlaybackState) async throws

    /// 结束播放（最终位置，刷新服务器"继续观看"列表）。
    func reportPlaybackStopped(_ id: MediaID, position: TimeInterval) async

    /// 标记为已观看。
    func markWatched(_ id: MediaID) async throws
}

public extension MediaServer {
    /// 默认无相似作品（未实现的服务器走此分支）。
    func similar(_ id: MediaID) async throws -> [MediaItem] { [] }
    /// 默认无最近添加（未实现的服务器走此分支）。
    func latestItems(limit: Int) async throws -> [MediaItem] { [] }
    /// 默认无收藏（未实现的服务器走此分支）。
    func favorites() async throws -> [MediaItem] { [] }
    func setFavorite(_ id: MediaID, _ isFavorite: Bool) async throws {}
}

/// 按类型创建对应服务器实现。
public enum MediaServerFactory {
    public static func make(for kind: ServerKind) -> any MediaServer {
        switch kind {
        case .jellyfin: return JellyfinServer()
        case .emby: return EmbyServer()
        case .plex: return PlexServer()
        }
    }
}

import Foundation
import CoreModels

/// Plex 服务器实现。与 Emby/Jellyfin 差异较大：
/// - 鉴权走 X-Plex-Token（可经 plex.tv 账户发现服务器）
/// - 媒体树为 Sections → Metadata
/// - 端点与字段命名不同
/// 因此独立实现，但对外仍是同一个 MediaServer 协议。
public final class PlexServer: MediaServer {
    public let kind: ServerKind = .plex
    public private(set) var session: ServerSession?
    private var client: HTTPClient?

    public init() {}

    public func authenticate(_ credentials: ServerCredentials) async throws -> ServerSession {
        // 直连：使用已有 token；账户登录：POST https://plex.tv/api/v2/users/signin
        guard let token = credentials.accessToken else {
            // TODO: plex.tv 账户登录换取 token + 服务器发现
            throw ServerError.notImplemented
        }
        let headers = ["X-Plex-Token": token, "Accept": "application/json"]
        let s = ServerSession(kind: .plex, baseURL: credentials.baseURL, accessToken: token, userID: "")
        session = s
        client = HTTPClient(baseURL: credentials.baseURL, defaultHeaders: headers)
        return s
    }

    public func restore(session: ServerSession) {
        self.session = session
        client = HTTPClient(
            baseURL: session.baseURL,
            defaultHeaders: ["X-Plex-Token": session.accessToken, "Accept": "application/json"]
        )
    }

    public func libraries() async throws -> [Library] {
        // GET /library/sections
        throw ServerError.notImplemented
    }

    public func items(in library: Library, startIndex: Int, limit: Int) async throws -> ItemPage {
        // GET /library/sections/{key}/all?X-Plex-Container-Start=...&X-Plex-Container-Size=...
        throw ServerError.notImplemented
    }

    public func resumeItems() async throws -> [MediaItem] {
        // GET /library/onDeck
        []
    }

    public func search(_ query: String) async throws -> [MediaItem] {
        // GET /search?query=...
        []
    }

    public func seasons(of seriesID: MediaID) async throws -> [MediaItem] { [] }
    public func episodes(of seriesID: MediaID, seasonID: MediaID) async throws -> [MediaItem] { [] }

    public func detail(_ id: MediaID) async throws -> MediaDetail {
        // GET /library/metadata/{id}
        throw ServerError.notImplemented
    }

    public func streamInfo(for id: MediaID, options: StreamOptions) async throws -> StreamInfo {
        // /library/parts + /video/:/transcode/universal/decision 协商
        throw ServerError.notImplemented
    }

    public func reportPlaybackStart(_ id: MediaID) async {}
    public func reportPlaybackStopped(_ id: MediaID, position: TimeInterval) async {}

    public func reportProgress(_ id: MediaID, position: TimeInterval, state: PlaybackState) async throws {
        // GET /:/timeline?ratingKey=...&time={ms}&state=playing|paused|stopped
        throw ServerError.notImplemented
    }

    public func markWatched(_ id: MediaID) async throws {
        // GET /:/scrobble?key={id}&identifier=com.plexapp.plugins.library
        throw ServerError.notImplemented
    }
}

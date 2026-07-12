import Foundation

/// 支持的流媒体服务器类型。
public enum ServerKind: String, Codable, Sendable, CaseIterable {
    case jellyfin
    case emby
    case plex

    public var displayName: String {
        switch self {
        case .jellyfin: return "Jellyfin"
        case .emby: return "Emby"
        case .plex: return "Plex"
        }
    }
}

/// 连接服务器所需的凭据。
public struct ServerCredentials: Sendable {
    public var kind: ServerKind
    public var baseURL: URL
    public var username: String?
    public var password: String?
    /// 已有的访问令牌（用于免密续连）。
    public var accessToken: String?

    public init(
        kind: ServerKind,
        baseURL: URL,
        username: String? = nil,
        password: String? = nil,
        accessToken: String? = nil
    ) {
        self.kind = kind
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.accessToken = accessToken
    }
}

/// 认证成功后的会话。
public struct ServerSession: Sendable {
    public var kind: ServerKind
    public var baseURL: URL
    public var accessToken: String
    public var userID: String
    public var serverName: String?

    public init(kind: ServerKind, baseURL: URL, accessToken: String, userID: String, serverName: String? = nil) {
        self.kind = kind
        self.baseURL = baseURL
        self.accessToken = accessToken
        self.userID = userID
        self.serverName = serverName
    }
}

/// 服务器层统一错误类型。
public enum ServerError: Error, Sendable {
    case notImplemented
    case authenticationFailed
    case unauthorized
    case invalidResponse
    case notFound
    case network(String)
    case decoding(String)
}

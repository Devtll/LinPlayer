import Foundation
import SwiftData
import CoreModels

/// 已保存的流媒体服务器配置（含连接信息与登录后令牌）。
@Model
public final class ServerConfig {
    public var id: UUID
    public var kindRaw: String
    public var name: String
    public var note: String
    public var host: String
    public var path: String
    public var port: Int
    public var useHTTPS: Bool
    public var username: String
    public var accessToken: String
    public var userID: String
    public var createdAt: Date
    public var lastUsedAt: Date

    public init(
        id: UUID = UUID(),
        kind: ServerKind,
        name: String = "",
        note: String = "",
        host: String,
        path: String = "",
        port: Int = 8096,
        useHTTPS: Bool = false,
        username: String = "",
        accessToken: String = "",
        userID: String = ""
    ) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.name = name
        self.note = note
        self.host = host
        self.path = path
        self.port = port
        self.useHTTPS = useHTTPS
        self.username = username
        self.accessToken = accessToken
        self.userID = userID
        self.createdAt = .now
        self.lastUsedAt = .now
    }

    public var kind: ServerKind { ServerKind(rawValue: kindRaw) ?? .jellyfin }

    /// 显示名：优先自定义名称，否则用主机。
    public var displayName: String { name.isEmpty ? host : name }

    /// 拼装 baseURL。
    public var baseURL: URL? {
        var c = URLComponents()
        c.scheme = useHTTPS ? "https" : "http"
        c.host = host
        c.port = port
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !trimmed.isEmpty { c.path = "/" + trimmed }
        return c.url
    }
}

/// 续播进度 + 最近播放条目（本地用安全作用域书签以便重新打开）。
@Model
public final class PlaybackProgress {
    @Attribute(.unique) public var itemID: String
    public var title: String
    public var position: TimeInterval
    public var duration: TimeInterval
    public var updatedAt: Date
    /// 本地文件的安全作用域书签，用于在列表中重新打开。
    public var bookmarkData: Data?
    /// 列表缩略图（JPEG）。
    public var thumbnailData: Data?

    public init(
        itemID: String,
        title: String = "",
        position: TimeInterval = 0,
        duration: TimeInterval = 0,
        bookmarkData: Data? = nil
    ) {
        self.itemID = itemID
        self.title = title
        self.position = position
        self.duration = duration
        self.bookmarkData = bookmarkData
        self.updatedAt = .now
    }

    public var fraction: Double { duration > 0 ? position / duration : 0 }
    public var isFinished: Bool { duration > 0 && fraction > 0.95 }
}

/// 收藏。
@Model
public final class FavoriteItem {
    @Attribute(.unique) public var itemID: String
    public var title: String
    public var addedAt: Date

    public init(itemID: String, title: String) {
        self.itemID = itemID
        self.title = title
        self.addedAt = .now
    }
}

public enum PersistenceSchema {
    /// 供 App 构造 ModelContainer 使用。
    public static let models: [any PersistentModel.Type] = [
        ServerConfig.self, PlaybackProgress.self, FavoriteItem.self,
    ]
}

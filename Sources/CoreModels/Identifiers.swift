import Foundation

/// 媒体条目在某个来源（服务器或本地）内的唯一标识。
public struct MediaID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }
}

/// 音轨 / 字幕轨标识。
public struct TrackID: Hashable, Codable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

/// 媒体库（服务器视图 / Plex section / 本地目录）标识。
public struct LibraryID: Hashable, Codable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

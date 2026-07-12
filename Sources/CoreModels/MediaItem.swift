import Foundation

/// 媒体类型。
public enum MediaKind: String, Codable, Sendable {
    case movie, series, season, episode, video, audio, unknown
}

/// 列表层级使用的轻量条目。
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public let id: MediaID
    public var title: String
    public var kind: MediaKind
    public var overview: String?
    public var posterURL: URL?
    public var backdropURL: URL?
    public var duration: TimeInterval?
    /// 已观看进度（0...1），nil 表示未开始。
    public var watchedFraction: Double?
    public var year: Int?
    public var premiereDate: Date?
    /// 更新日期（最近新增内容 / 修改时间）。
    public var updateDate: Date?
    public var genres: [String]
    public var officialRating: String?
    /// 评分（如豆瓣/社区评分）。
    public var rating: Double?
    /// 是否已收藏（服务器 UserData.IsFavorite）。
    public var isFavorite: Bool
    /// 最后播放时间（服务器 UserData.LastPlayedDate / 本机乐观项写入时间），用于继续观看排序。
    public var lastPlayedDate: Date?
    /// 精确续播位置（秒），由服务器记录。
    public var resumePosition: TimeInterval?
    /// 分辨率标签（如 "4K" / "1080P"），列表层展示用。
    public var resolution: String?
    /// 文件大小（字节），列表层展示用。
    public var sizeBytes: Int64?
    /// 序号（剧集集号 / 季号）。
    public var index: Int?
    /// 所属剧集 / 季（分集才有）。
    public var seriesID: MediaID?
    public var seasonID: MediaID?
    public var seriesName: String?
    /// 季号（分集的 ParentIndexNumber）。
    public var parentIndex: Int?

    public init(
        id: MediaID,
        title: String,
        kind: MediaKind = .video,
        overview: String? = nil,
        posterURL: URL? = nil,
        backdropURL: URL? = nil,
        duration: TimeInterval? = nil,
        watchedFraction: Double? = nil,
        year: Int? = nil,
        premiereDate: Date? = nil,
        updateDate: Date? = nil,
        genres: [String] = [],
        officialRating: String? = nil,
        rating: Double? = nil,
        isFavorite: Bool = false,
        lastPlayedDate: Date? = nil,
        resumePosition: TimeInterval? = nil,
        resolution: String? = nil,
        sizeBytes: Int64? = nil,
        index: Int? = nil,
        seriesID: MediaID? = nil,
        seasonID: MediaID? = nil,
        seriesName: String? = nil,
        parentIndex: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.overview = overview
        self.posterURL = posterURL
        self.backdropURL = backdropURL
        self.duration = duration
        self.watchedFraction = watchedFraction
        self.year = year
        self.premiereDate = premiereDate
        self.updateDate = updateDate
        self.genres = genres
        self.officialRating = officialRating
        self.rating = rating
        self.isFavorite = isFavorite
        self.lastPlayedDate = lastPlayedDate
        self.resumePosition = resumePosition
        self.resolution = resolution
        self.sizeBytes = sizeBytes
        self.index = index
        self.seriesID = seriesID
        self.seasonID = seasonID
        self.seriesName = seriesName
        self.parentIndex = parentIndex
    }
}

/// 一页媒体条目（含总数，用于"显示全部 N"）。
public struct ItemPage: Sendable {
    public var items: [MediaItem]
    public var total: Int
    public init(items: [MediaItem], total: Int) {
        self.items = items
        self.total = total
    }
}

/// 媒体库。
public struct Library: Identifiable, Hashable, Sendable {
    public let id: LibraryID
    public var name: String
    public var kind: MediaKind
    public var imageURL: URL?

    public init(id: LibraryID, name: String, kind: MediaKind = .unknown, imageURL: URL? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.imageURL = imageURL
    }
}

/// 演职人员（演员 / 导演 / 编剧等）。
public struct Person: Identifiable, Hashable, Sendable {
    public enum Role: String, Sendable { case actor, director, writer, producer, other }
    public let id: String
    public var name: String
    /// 饰演角色（演员）或职务描述。
    public var character: String?
    public var role: Role
    public var imageURL: URL?

    public init(id: String, name: String, character: String? = nil, role: Role = .other, imageURL: URL? = nil) {
        self.id = id
        self.name = name
        self.character = character
        self.role = role
        self.imageURL = imageURL
    }
}

/// 详情层级：包含可播放源、音轨、字幕等完整信息。
public struct MediaDetail: Identifiable, Sendable {
    public let id: MediaID
    public var item: MediaItem
    public var audioTracks: [MediaTrack]
    public var subtitles: [MediaTrack]
    /// 可直接播放或转码的媒体源（一个条目可能有多版本）。
    public var sources: [MediaSource]
    /// 演职人员。
    public var people: [Person]

    public init(
        id: MediaID,
        item: MediaItem,
        audioTracks: [MediaTrack] = [],
        subtitles: [MediaTrack] = [],
        sources: [MediaSource] = [],
        people: [Person] = []
    ) {
        self.id = id
        self.item = item
        self.audioTracks = audioTracks
        self.subtitles = subtitles
        self.sources = sources
        self.people = people
    }
}

/// 单条媒体流（视频/音频/字幕轨）。
public struct MediaStreamInfo: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case video, audio, subtitle, other }
    public let id: Int                  // stream index
    public var kind: Kind
    public var title: String            // 展示名
    public var codec: String?
    public var language: String?
    public var channels: Int?
    public var width: Int?
    public var height: Int?
    public var bitrate: Int?
    public var frameRate: Double?
    public var videoRange: String?      // SDR / HDR
    public var isDefault: Bool
    public var isExternal: Bool

    public init(id: Int, kind: Kind, title: String, codec: String? = nil, language: String? = nil,
                channels: Int? = nil, width: Int? = nil, height: Int? = nil, bitrate: Int? = nil,
                frameRate: Double? = nil, videoRange: String? = nil, isDefault: Bool = false, isExternal: Bool = false) {
        self.id = id; self.kind = kind; self.title = title; self.codec = codec
        self.language = language; self.channels = channels; self.width = width; self.height = height
        self.bitrate = bitrate; self.frameRate = frameRate; self.videoRange = videoRange
        self.isDefault = isDefault; self.isExternal = isExternal
    }

    /// 分辨率标签：优先按宽度判定（4K 文件常因画幅高度 < 2160）。
    public var resolutionLabel: String? {
        let w = width ?? 0, h = height ?? 0
        if w >= 3840 || h >= 2160 { return "4K" }
        if w >= 1920 || h >= 1080 { return "1080P" }
        if w >= 1280 || h >= 720 { return "720P" }
        if h > 0 { return "\(h)P" }
        return nil
    }
}

/// 单个媒体源（一个文件版本）。
public struct MediaSource: Identifiable, Sendable {
    public let id: String
    public var name: String?
    public var container: String?       // mkv / mp4 / ts ...
    public var sizeBytes: Int64?
    public var bitrate: Int?
    public var streams: [MediaStreamInfo]

    public init(id: String, name: String? = nil, container: String? = nil,
                sizeBytes: Int64? = nil, bitrate: Int? = nil, streams: [MediaStreamInfo] = []) {
        self.id = id
        self.name = name
        self.container = container
        self.sizeBytes = sizeBytes
        self.bitrate = bitrate
        self.streams = streams
    }

    public var videoStream: MediaStreamInfo? { streams.first { $0.kind == .video } }
    public var audioStreams: [MediaStreamInfo] { streams.filter { $0.kind == .audio } }
    public var subtitleStreams: [MediaStreamInfo] { streams.filter { $0.kind == .subtitle } }

    /// 版本展示名：分辨率 + 编码 + 大小。
    public var displayName: String {
        if let name, !name.isEmpty { return name }
        var parts: [String] = []
        if let h = videoStream?.height { parts.append("\(h)p") }
        if let c = videoStream?.codec { parts.append(c.uppercased()) }
        if let s = sizeBytes { parts.append(String(format: "%.1fG", Double(s) / 1_073_741_824)) }
        return parts.isEmpty ? "默认版本" : parts.joined(separator: " · ")
    }
}

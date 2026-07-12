import Foundation

/// 播放状态机。
public enum PlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case buffering
    case ended
    case failed(String)
}

/// 音轨 / 字幕轨。
public struct MediaTrack: Identifiable, Hashable, Sendable {
    public enum Kind: Sendable { case audio, subtitle }

    public let id: TrackID
    public var kind: Kind
    public var title: String
    public var languageCode: String?    // ISO 639，如 "zh" / "en" / "ja"
    public var isExternal: Bool         // 外挂字幕 / 外部音轨
    public var isSelected: Bool         // 引擎当前启用的轨（用于菜单回显默认选中）

    public init(id: TrackID, kind: Kind, title: String, languageCode: String? = nil, isExternal: Bool = false, isSelected: Bool = false) {
        self.id = id
        self.kind = kind
        self.title = title
        self.languageCode = languageCode
        self.isExternal = isExternal
        self.isSelected = isSelected
    }
}

/// 交给播放引擎的可播放项：URL + 必要的请求头（流媒体鉴权）。
public struct PlayableItem: Sendable, Identifiable, Hashable {
    public let id: MediaID
    public var title: String
    public var url: URL
    public var httpHeaders: [String: String]
    public var startPosition: TimeInterval     // 续播起点
    public var isTranscoding: Bool             // 是否服务器转码流
    public var externalSubtitles: [URL]

    public init(
        id: MediaID,
        title: String,
        url: URL,
        httpHeaders: [String: String] = [:],
        startPosition: TimeInterval = 0,
        isTranscoding: Bool = false,
        externalSubtitles: [URL] = []
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.httpHeaders = httpHeaders
        self.startPosition = startPosition
        self.isTranscoding = isTranscoding
        self.externalSubtitles = externalSubtitles
    }
}

import Foundation

/// 请求播放地址时的客户端能力 / 偏好，服务器据此决定 Direct Play 还是转码。
public struct StreamOptions: Sendable {
    /// 指定播放的媒体源（多版本时）。
    public var mediaSourceID: String?
    public var preferredMaxBitrate: Int?
    public var preferredAudioLanguage: String?
    public var preferredSubtitleLanguage: String?
    /// 客户端能直接解码的容器/编码（用于协商 Direct Play）。
    public var supportedContainers: [String]
    public var supportedVideoCodecs: [String]

    public init(
        mediaSourceID: String? = nil,
        preferredMaxBitrate: Int? = nil,
        preferredAudioLanguage: String? = nil,
        preferredSubtitleLanguage: String? = nil,
        supportedContainers: [String] = ["mkv", "mp4", "mov", "ts", "webm", "avi", "flv"],
        supportedVideoCodecs: [String] = ["h264", "hevc", "av1", "vp9", "mpeg4"]
    ) {
        self.mediaSourceID = mediaSourceID
        self.preferredMaxBitrate = preferredMaxBitrate
        self.preferredAudioLanguage = preferredAudioLanguage
        self.preferredSubtitleLanguage = preferredSubtitleLanguage
        self.supportedContainers = supportedContainers
        self.supportedVideoCodecs = supportedVideoCodecs
    }
}

/// 服务器协商后返回的播放信息。
public struct StreamInfo: Sendable {
    public var url: URL
    public var httpHeaders: [String: String]
    public var isTranscoding: Bool
    public var audioTracks: [MediaTrack]
    public var subtitles: [MediaTrack]
    /// 用于上报进度的会话句柄（如 Jellyfin 的 PlaySessionId）。
    public var playSessionID: String?

    public init(
        url: URL,
        httpHeaders: [String: String] = [:],
        isTranscoding: Bool = false,
        audioTracks: [MediaTrack] = [],
        subtitles: [MediaTrack] = [],
        playSessionID: String? = nil
    ) {
        self.url = url
        self.httpHeaders = httpHeaders
        self.isTranscoding = isTranscoding
        self.audioTracks = audioTracks
        self.subtitles = subtitles
        self.playSessionID = playSessionID
    }

    /// 转换为交给播放引擎的 PlayableItem。
    public func playableItem(id: MediaID, title: String, startPosition: TimeInterval = 0) -> PlayableItem {
        PlayableItem(
            id: id,
            title: title,
            url: url,
            httpHeaders: httpHeaders,
            startPosition: startPosition,
            isTranscoding: isTranscoding
        )
    }
}

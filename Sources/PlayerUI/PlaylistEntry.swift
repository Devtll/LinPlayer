import Foundation

/// 播放列表条目（剧集分集），用于播放器内的选集 / 上下集。
public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String        // 如 "S01E01 威尔·拜尔斯失踪"
    public var detail: String       // 如 "960P · 47:32 · 1.74G"
    public var thumbnailURL: URL?

    public init(id: String, title: String, detail: String, thumbnailURL: URL? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.thumbnailURL = thumbnailURL
    }
}

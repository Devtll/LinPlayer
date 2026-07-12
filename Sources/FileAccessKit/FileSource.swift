import Foundation
import CoreModels

/// 文件条目（目录或文件）。
public struct FileEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var isDirectory: Bool
    public var sizeBytes: Int64?

    public init(name: String, path: String, isDirectory: Bool, sizeBytes: Int64? = nil) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
    }

    /// 常见视频扩展名判断。
    public var looksLikeVideo: Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ["mkv", "mp4", "mov", "m4v", "ts", "webm", "avi", "flv", "wmv", "rmvb", "m2ts"].contains(ext)
    }
}

/// 文件来源统一抽象：本地、SMB、WebDAV。
public protocol FileSource: AnyObject {
    var displayName: String { get }
    func connect() async throws
    func listing(at path: String) async throws -> [FileEntry]
    /// 返回可交给播放引擎的项（本地为 file://；网络源含鉴权头或临时 URL）。
    func playableItem(for entry: FileEntry) async throws -> PlayableItem
}

public enum FileAccessError: Error, Sendable {
    case notImplemented
    case notConnected
    case notFound
    case io(String)
}

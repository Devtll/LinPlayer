import Foundation
import CoreModels

/// WebDAV 文件来源，基于原生 URLSession（PROPFIND）。
public final class WebDAVFileSource: FileSource {
    public let displayName: String
    private let baseURL: URL
    private let username: String?
    private let password: String?

    public init(baseURL: URL, username: String? = nil, password: String? = nil, displayName: String? = nil) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.displayName = displayName ?? baseURL.host ?? "WebDAV"
    }

    private var authHeaders: [String: String] {
        guard let username, let password else { return [:] }
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        return ["Authorization": "Basic \(token)"]
    }

    public func connect() async throws {
        _ = try await listing(at: "")
    }

    public func listing(at path: String) async throws -> [FileEntry] {
        // TODO: 发送 PROPFIND (Depth: 1) 并解析 multistatus XML。
        // 解析后返回 FileEntry 列表。
        throw FileAccessError.notImplemented
    }

    public func playableItem(for entry: FileEntry) async throws -> PlayableItem {
        let url = baseURL.appendingPathComponent(entry.path)
        return PlayableItem(id: MediaID(entry.path), title: entry.name, url: url, httpHeaders: authHeaders)
    }
}

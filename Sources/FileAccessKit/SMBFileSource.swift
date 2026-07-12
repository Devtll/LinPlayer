import Foundation
import CoreModels

// 仅在已接入 AMSMB2 依赖时编译。在 Package.swift 取消注释 AMSMB2 依赖后激活。
#if canImport(AMSMB2)
import AMSMB2

/// SMB/CIFS 网络共享文件来源，基于 AMSMB2（libsmb2）。
public final class SMBFileSource: FileSource {
    public let displayName: String
    private let serverURL: URL
    private let share: String
    private let credential: URLCredential
    private var client: SMB2Manager?

    public init(serverURL: URL, share: String, username: String, password: String, displayName: String? = nil) {
        self.serverURL = serverURL
        self.share = share
        self.credential = URLCredential(user: username, password: password, persistence: .forSession)
        self.displayName = displayName ?? serverURL.host ?? "SMB"
    }

    public func connect() async throws {
        guard let client = SMB2Manager(url: serverURL, credential: credential) else {
            throw FileAccessError.io("无法创建 SMB 客户端")
        }
        try await client.connectShare(name: share)
        self.client = client
    }

    public func listing(at path: String) async throws -> [FileEntry] {
        guard let client else { throw FileAccessError.notConnected }
        let files = try await client.contentsOfDirectory(atPath: path)
        return files.compactMap { attrs in
            guard let name = attrs[.nameKey] as? String else { return nil }
            let isDir = (attrs[.fileResourceTypeKey] as? URLFileResourceType) == .directory
            let size = (attrs[.fileSizeKey] as? Int).map(Int64.init)
            let full = path.isEmpty ? name : "\(path)/\(name)"
            return FileEntry(name: name, path: full, isDirectory: isDir, sizeBytes: size)
        }
    }

    public func playableItem(for entry: FileEntry) async throws -> PlayableItem {
        // KSPlayer 可直接通过 smb:// URL 播放（FFmpeg 内置 libsmb2）。
        // 形如 smb://user@host/share/path
        var comps = URLComponents()
        comps.scheme = "smb"
        comps.host = serverURL.host
        comps.path = "/\(share)/\(entry.path)"
        guard let url = comps.url else { throw FileAccessError.io("无法构造 SMB URL") }
        return PlayableItem(id: MediaID(entry.path), title: entry.name, url: url)
    }
}
#endif

import Foundation
import CoreModels

/// 本地文件来源（设备沙盒目录 / macOS 任意目录 / 书签授权目录）。
public final class LocalFileSource: FileSource {
    public let displayName: String
    private let rootURL: URL

    public init(rootURL: URL, displayName: String? = nil) {
        self.rootURL = rootURL
        self.displayName = displayName ?? rootURL.lastPathComponent
    }

    public func connect() async throws { /* 本地无需连接 */ }

    public func listing(at path: String) async throws -> [FileEntry] {
        let dir = path.isEmpty ? rootURL : URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .nameKey]
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
            )
        } catch {
            throw FileAccessError.io(error.localizedDescription)
        }
        return contents.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return FileEntry(
                name: url.lastPathComponent,
                path: url.path,
                isDirectory: values?.isDirectory ?? false,
                sizeBytes: (values?.fileSize).map(Int64.init)
            )
        }
        .sorted { ($0.isDirectory ? 0 : 1, $0.name.lowercased()) < ($1.isDirectory ? 0 : 1, $1.name.lowercased()) }
    }

    public func playableItem(for entry: FileEntry) async throws -> PlayableItem {
        let url = URL(fileURLWithPath: entry.path)
        return PlayableItem(id: MediaID(entry.path), title: entry.name, url: url)
    }
}

import Foundation
import CoreModels
import FileAccessKit

/// 扫描某个文件来源，递归收集视频文件并转为 MediaItem。
public struct LocalLibraryScanner: Sendable {
    public init() {}

    /// 递归扫描（限制深度，避免超大目录卡顿）。
    public func scan(_ source: FileSource, at path: String = "", maxDepth: Int = 4) async throws -> [MediaItem] {
        guard maxDepth >= 0 else { return [] }
        let entries = try await source.listing(at: path)
        var result: [MediaItem] = []
        for entry in entries {
            if entry.isDirectory {
                let nested = try await scan(source, at: entry.path, maxDepth: maxDepth - 1)
                result.append(contentsOf: nested)
            } else if entry.looksLikeVideo {
                result.append(
                    MediaItem(
                        id: MediaID(entry.path),
                        title: (entry.name as NSString).deletingPathExtension,
                        kind: .video
                    )
                )
            }
        }
        return result
    }
}

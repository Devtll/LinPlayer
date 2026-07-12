import Foundation
import SwiftData

/// 续播进度的读写封装（基于 SwiftData）。
@MainActor
public struct ProgressStore {
    private let context: ModelContext

    public init(_ context: ModelContext) {
        self.context = context
    }

    /// 返回某条目的续播起点；已基本看完（>95%）则从头开始。
    public func resumePosition(for itemID: String) -> TimeInterval {
        guard let p = fetch(itemID) else { return 0 }
        if p.duration > 0, p.fraction > 0.95 { return 0 }
        return p.position
    }

    /// 保存/更新进度。
    public func save(itemID: String, position: TimeInterval, duration: TimeInterval) {
        if let p = fetch(itemID) {
            p.position = position
            p.duration = duration
            p.updatedAt = .now
        } else {
            context.insert(PlaybackProgress(itemID: itemID, position: position, duration: duration))
        }
        try? context.save()
    }

    /// 打开某条目时记录标题与书签（不改动进度），并刷新最近时间。
    public func recordOpen(itemID: String, title: String, bookmarkData: Data?) {
        if let p = fetch(itemID) {
            p.title = title
            if let bookmarkData { p.bookmarkData = bookmarkData }
            p.updatedAt = .now
        } else {
            context.insert(PlaybackProgress(itemID: itemID, title: title, bookmarkData: bookmarkData))
        }
        try? context.save()
    }

    /// 保存缩略图。
    public func saveThumbnail(itemID: String, data: Data) {
        guard let p = fetch(itemID) else { return }
        p.thumbnailData = data
        try? context.save()
    }

    /// 从最近列表删除一条。
    public func delete(_ item: PlaybackProgress) {
        context.delete(item)
        try? context.save()
    }

    private func fetch(_ itemID: String) -> PlaybackProgress? {
        let descriptor = FetchDescriptor<PlaybackProgress>(
            predicate: #Predicate { $0.itemID == itemID }
        )
        return try? context.fetch(descriptor).first
    }
}

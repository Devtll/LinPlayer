import SwiftUI
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

/// 安全作用域书签：让"最近播放"在应用重启后仍能重新打开本地文件。
enum SecurityScopedBookmark {
    static func create(_ url: URL) -> Data? {
        #if os(macOS)
        return try? url.bookmarkData(options: .withSecurityScope)
        #else
        return try? url.bookmarkData()
        #endif
    }

    /// 解析书签为 URL（调用方负责 startAccessingSecurityScopedResource）。
    static func resolve(_ data: Data) -> URL? {
        var stale = false
        #if os(macOS)
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale)
        #else
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
        #endif
    }
}

/// 图像数据互转辅助。
enum ImageData {
    /// CGImage → JPEG Data（用于持久化缩略图）。
    static func jpeg(from cg: CGImage, quality: CGFloat = 0.8) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Data → SwiftUI Image（跨平台）。
    static func image(_ data: Data) -> Image? {
        #if os(macOS)
        guard let ns = NSImage(data: data) else { return nil }
        return Image(nsImage: ns)
        #else
        guard let ui = UIImage(data: data) else { return nil }
        return Image(uiImage: ui)
        #endif
    }
}

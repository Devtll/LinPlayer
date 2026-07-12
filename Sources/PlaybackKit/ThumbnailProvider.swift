import Foundation
import AVFoundation
import CoreGraphics

/// 基于 AVAssetImageGenerator 的缩略图生成器，用于 seek 预览。
/// 适用于本地文件；对网络源也尝试，失败则返回 nil。
public actor ThumbnailProvider {
    private let generator: AVAssetImageGenerator

    public init(url: URL, headers: [String: String] = [:]) {
        let options = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 320, height: 180)
        g.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        g.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        generator = g
    }

    public func image(at seconds: TimeInterval) async -> CGImage? {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }
}

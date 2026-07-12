import Foundation
import CoreModels

/// 根据可播放项的特征，选择合适的播放引擎。
///
/// 策略：KSPlayer（FFmpeg 内核）可用时优先 —— 它兼容性最好；
/// 否则回退到 AVFoundation（系统原生、最省电，但格式受限）。
public enum PlaybackEngineSelector {

    public enum Backend {
        case ksPlayer
        case avFoundation
    }

    /// AVPlayer 大致能直接播放的容器（其余交给 KSPlayer）。
    private static let avFriendlyContainers: Set<String> = ["mp4", "mov", "m4v", "m3u8"]

    public static func backend(for item: PlayableItem, sourceContainer: String? = nil) -> Backend {
        #if canImport(KSPlayer)
        // 转码流通常是 HLS，AVPlayer 处理 HLS 最佳；其余优先 KSPlayer。
        if item.isTranscoding { return .avFoundation }
        if let container = sourceContainer?.lowercased(), avFriendlyContainers.contains(container) {
            return .avFoundation
        }
        return .ksPlayer
        #else
        return .avFoundation
        #endif
    }

    /// 工厂：构造对应后端的引擎实例。
    public static func makeEngine(for item: PlayableItem, sourceContainer: String? = nil) -> PlaybackEngine {
        switch backend(for: item, sourceContainer: sourceContainer) {
        case .ksPlayer:
            #if canImport(KSPlayer)
            return KSVideoPlayerEngine()
            #else
            return AVFoundationEngine()
            #endif
        case .avFoundation:
            return AVFoundationEngine()
        }
    }
}

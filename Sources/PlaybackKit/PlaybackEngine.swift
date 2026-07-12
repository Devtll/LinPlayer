import Foundation
import Combine
import CoreGraphics
import CoreModels

/// 当前时刻应显示的字幕内容（文本字幕或 PGS 图形字幕），nil = 无字幕。
public struct SubtitleContent: Equatable {
    public let text: NSAttributedString?
    public let image: CGImage?

    public init(text: NSAttributedString?, image: CGImage?) {
        self.text = text
        self.image = image
    }

    public static func == (lhs: SubtitleContent, rhs: SubtitleContent) -> Bool {
        lhs.text == rhs.text && lhs.image === rhs.image
    }
}

/// 统一播放引擎抽象。上层 UI 不感知底层是 KSPlayer 还是 AVFoundation。
public protocol PlaybackEngine: AnyObject {
    // 状态
    var statePublisher: AnyPublisher<PlaybackState, Never> { get }
    var timePublisher: AnyPublisher<TimeInterval, Never> { get }
    /// 字幕内容流（选中字幕轨后按播放时间推送；无字幕/关闭时为 nil）。
    var subtitlePublisher: AnyPublisher<SubtitleContent?, Never> { get }
    var state: PlaybackState { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    /// 已缓冲到的绝对时间（用于进度条缓冲段）。
    var bufferedTime: TimeInterval { get }
    var rate: Float { get }
    var volume: Float { get set }   // 0...1

    // 轨道
    var availableAudioTracks: [MediaTrack] { get }
    var availableSubtitles: [MediaTrack] { get }

    // 渲染
    var renderView: PlatformView { get }

    // 控制
    func load(_ item: PlayableItem)
    func play()
    func pause()
    func stop()
    func seek(to time: TimeInterval)
    func setRate(_ rate: Float)
    func selectAudioTrack(_ id: TrackID)
    func selectSubtitle(_ id: TrackID?)
    func loadExternalSubtitle(_ url: URL)
    func togglePictureInPicture()
}

public extension PlaybackEngine {
    func togglePictureInPicture() {}
    var bufferedTime: TimeInterval { 0 }
    var subtitlePublisher: AnyPublisher<SubtitleContent?, Never> {
        Just(nil).eraseToAnyPublisher()
    }
}

public extension PlaybackEngine {
    /// 切换播放/暂停。
    func togglePlayPause() {
        switch state {
        case .playing, .buffering: pause()
        default: play()
        }
    }

    /// 相对跳转。
    func seek(by delta: TimeInterval) {
        seek(to: max(0, min(currentTime + delta, duration)))
    }
}

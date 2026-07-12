import Foundation
import Combine
import AVFoundation
import CoreModels

/// 基于 AVFoundation 的播放引擎。用于 HLS / MP4 等系统原生支持的格式，
/// 也作为 KSPlayer 不可用时的兜底。
public final class AVFoundationEngine: PlaybackEngine {

    private let player = AVPlayer()
    private let containerView = AVPlayerContainerView()

    private let stateSubject = CurrentValueSubject<PlaybackState, Never>(.idle)
    private let timeSubject = CurrentValueSubject<TimeInterval, Never>(0)
    private var timeObserver: Any?
    private var itemObservations: [NSKeyValueObservation] = []
    private var endObserver: NSObjectProtocol?
    private var desiredRate: Float = 1.0

    public init() {
        containerView.player = player
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            self?.timeSubject.send(time.seconds)
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    // MARK: PlaybackEngine

    public var statePublisher: AnyPublisher<PlaybackState, Never> { stateSubject.eraseToAnyPublisher() }
    public var timePublisher: AnyPublisher<TimeInterval, Never> { timeSubject.eraseToAnyPublisher() }
    public var state: PlaybackState { stateSubject.value }
    public var currentTime: TimeInterval { player.currentTime().seconds }
    public var duration: TimeInterval { player.currentItem?.duration.seconds ?? 0 }
    public var bufferedTime: TimeInterval {
        guard let r = player.currentItem?.loadedTimeRanges.first?.timeRangeValue else { return 0 }
        return r.start.seconds + r.duration.seconds
    }
    public var rate: Float { desiredRate }
    public var volume: Float {
        get { player.volume }
        set { player.volume = newValue }
    }

    public private(set) var availableAudioTracks: [MediaTrack] = []
    public private(set) var availableSubtitles: [MediaTrack] = []

    public var renderView: PlatformView { containerView }

    public func load(_ item: PlayableItem) {
        stateSubject.send(.loading)

        let asset: AVURLAsset
        if item.httpHeaders.isEmpty {
            asset = AVURLAsset(url: item.url)
        } else {
            asset = AVURLAsset(url: item.url, options: ["AVURLAssetHTTPHeaderFieldsKey": item.httpHeaders])
        }
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.audioTimePitchAlgorithm = .timeDomain   // 倍速保持音调

        observe(playerItem)
        player.replaceCurrentItem(with: playerItem)

        if item.startPosition > 0 {
            seek(to: item.startPosition)
        }
    }

    public func play() {
        player.rate = desiredRate
        stateSubject.send(.playing)
    }

    public func pause() {
        player.pause()
        stateSubject.send(.paused)
    }

    public func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        stateSubject.send(.idle)
    }

    public func seek(to time: TimeInterval) {
        let target = CMTime(seconds: time, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func setRate(_ rate: Float) {
        desiredRate = rate
        if case .playing = state { player.rate = rate }
    }

    public func selectAudioTrack(_ id: TrackID) {
        // TODO: 通过 AVMediaSelectionGroup 切换音轨。
    }

    public func selectSubtitle(_ id: TrackID?) {
        // TODO: 通过 AVMediaSelectionGroup (legible) 切换字幕。
    }

    public func loadExternalSubtitle(_ url: URL) {
        // AVFoundation 对外挂字幕支持有限；需要时走 KSPlayer。
    }

    // MARK: - Private

    private func observe(_ playerItem: AVPlayerItem) {
        itemObservations.removeAll()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }

        itemObservations.append(playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard let self else { return }
            switch item.status {
            case .readyToPlay where self.stateSubject.value == .loading:
                self.play()   // 就绪后自动开始播放
            case .failed:
                self.stateSubject.send(.failed(item.error?.localizedDescription ?? "playback failed"))
            default:
                break
            }
        })

        itemObservations.append(playerItem.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] item, _ in
            if item.isPlaybackBufferEmpty { self?.stateSubject.send(.buffering) }
        })

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            self?.stateSubject.send(.ended)
        }
    }
}

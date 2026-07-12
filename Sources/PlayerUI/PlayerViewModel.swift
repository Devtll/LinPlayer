import Foundation
import Combine
import Observation
import CoreModels
import PlaybackKit

/// 播放页的状态容器。桥接 PlaybackEngine 的 Combine 流到 SwiftUI（@Observable）。
@MainActor
@Observable
public final class PlayerViewModel {
    public private(set) var state: PlaybackState = .idle
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    /// 已缓冲到的绝对时间（进度条缓冲段）。
    public private(set) var bufferedTime: TimeInterval = 0
    /// 当前应显示的字幕（文本或 PGS 图像），nil = 无。
    public private(set) var subtitleContent: SubtitleContent?
    public var rate: Float = 1.0

    public private(set) var audioTracks: [MediaTrack] = []
    public private(set) var subtitles: [MediaTrack] = []
    /// 当前选中的音轨 / 字幕轨（nil 字幕 = 关闭），用于菜单回显。
    public private(set) var selectedAudioTrackID: TrackID?
    public private(set) var selectedSubtitleTrackID: TrackID?

    /// 可选倍速档位。
    public let availableRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]

    @ObservationIgnored public let engine: PlaybackEngine
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var rateBeforeTempBoost: Float?
    @ObservationIgnored private var didAutoSelectSubtitle = false

    public init(engine: PlaybackEngine) {
        self.engine = engine
        engine.volume = volume   // 引擎与真源对齐
        bind()
    }

    private func bind() {
        engine.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                self.state = $0
                self.duration = self.engine.duration
                self.audioTracks = self.engine.availableAudioTracks
                self.subtitles = self.engine.availableSubtitles
                // 音轨默认选中引擎启用的那条（用户未手动选择时）。
                if self.selectedAudioTrackID == nil {
                    self.selectedAudioTrackID = self.audioTracks.first(where: \.isSelected)?.id
                }
                // 字幕自动选择：有中文优先中文（简体 > 繁体/其它中文）；没有则保持关闭。
                if !self.didAutoSelectSubtitle, !self.subtitles.isEmpty {
                    self.didAutoSelectSubtitle = true
                    if let best = self.subtitles
                        .compactMap({ t in Self.chineseSubtitleScore(t).map { (t, $0) } })
                        .min(by: { $0.1 < $1.1 })?.0 {
                        self.selectSubtitle(best.id)
                    }
                }
            }
            .store(in: &cancellables)

        engine.timePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                self.currentTime = $0
                self.bufferedTime = self.engine.bufferedTime
                // 时长可能在就绪后才可用，随 tick 刷新一次。
                if self.duration != self.engine.duration { self.duration = self.engine.duration }
            }
            .store(in: &cancellables)

        engine.subtitlePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.subtitleContent = $0 }
            .store(in: &cancellables)
    }

    // MARK: 控制

    public func load(_ item: PlayableItem) {
        selectedAudioTrackID = nil
        selectedSubtitleTrackID = nil
        didAutoSelectSubtitle = false
        engine.load(item)
    }

    /// 中文字幕优先级评分：越小越优先；非中文返回 nil。简体 < 其它中文；强制(forced)轨排后。
    private static func chineseSubtitleScore(_ t: MediaTrack) -> Int? {
        let lang = (t.languageCode ?? "").lowercased()
        let title = t.title.lowercased()
        let isChinese = lang.hasPrefix("zh") || ["chi", "zho", "chs", "cht"].contains(lang)
            || title.contains("chinese") || title.contains("中文")
            || title.contains("简") || title.contains("繁") || title.contains("汉语")
            || title.contains("chs") || title.contains("cht")
        guard isChinese else { return nil }
        var score = 10
        if lang.contains("hans") || lang == "chs" || lang == "zh-cn"
            || title.contains("简") || title.contains("simplified") || title.contains("chs") {
            score = 0   // 简体优先
        }
        if title.contains("forced") || title.contains("强制") { score += 100 }
        if title.contains("sdh") || title.contains("听障") { score += 50 }
        return score
    }

    public func togglePlayPause() { engine.togglePlayPause() }

    public func selectAudioTrack(_ id: TrackID) {
        engine.selectAudioTrack(id)
        selectedAudioTrackID = id
    }

    public func selectSubtitle(_ id: TrackID?) {
        engine.selectSubtitle(id)
        selectedSubtitleTrackID = id
    }

    /// seek 后若之前在播放则自动恢复（避免拖动进度条/快进退后停住）。
    public func seek(to t: TimeInterval) {
        let wasPlaying = isPlaying
        engine.seek(to: t)
        if wasPlaying { engine.play() }
    }

    public func skip(_ delta: TimeInterval) {
        seek(to: max(0, min(currentTime + delta, duration)))
    }

    public func setRate(_ rate: Float) {
        self.rate = rate
        engine.setRate(rate)
    }

    /// 音量真源：以 VM 为准并同步到引擎（引擎回读不一定可靠）。
    public private(set) var volume: Float = 1.0
    public func setVolume(_ v: Float) {
        volume = max(0, min(v, 1))
        engine.volume = volume
    }

    /// 长按临时倍速（如 2x），松手恢复。
    public func beginTemporaryBoost(_ rate: Float = 2.0) {
        rateBeforeTempBoost = self.rate
        engine.setRate(rate)
    }

    public func endTemporaryBoost() {
        if let prev = rateBeforeTempBoost {
            engine.setRate(prev)
            rateBeforeTempBoost = nil
        }
    }

    public var isPlaying: Bool {
        if case .playing = state { return true }
        return false
    }
}

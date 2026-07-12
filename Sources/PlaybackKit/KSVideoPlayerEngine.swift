import Foundation
import Combine
import AVFoundation
import CoreModels
#if canImport(AVKit)
import AVKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// 仅在已接入 KSPlayer 依赖时编译。在 Package.swift 取消注释 KSPlayer 依赖后激活。
// API 已对照 KSPlayer 2.3.4 的 MediaPlayerProtocol / KSOptions / KSMEPlayer 核对。
#if canImport(KSPlayer)
import KSPlayer

/// 基于 KSPlayer（FFmpeg/mpv 内核）的播放引擎封装。
/// 负责绝大多数格式（MKV、多音轨、ASS 字幕等 AVFoundation 不支持的场景）。
public final class KSVideoPlayerEngine: NSObject, PlaybackEngine {

    private var player: (any MediaPlayerProtocol)?
    private let stateSubject = CurrentValueSubject<PlaybackState, Never>(.idle)
    private let timeSubject = CurrentValueSubject<TimeInterval, Never>(0)
    private var desiredRate: Float = 1.0
    private var desiredVolume: Float = 1.0
    // 稳定的容器视图：始终在 SwiftUI 层级中，load() 时把播放器自身的视图挂进来。
    private let containerView = PlatformView()
    // 定时上报播放进度（KSPlayer 不通过 delegate 推送时间）。
    private var ticker: Timer?
    // FFmpeg cache: 协议包装状态与回退所需的原始条目。
    private var currentItem: PlayableItem?
    private var usingFFmpegCache = false
    // 字幕：选中的字幕源（FFmpegAssetTrack 实现 SubtitleInfo.search），由 ticker 按时间取词。
    private var selectedSubtitleInfo: (any SubtitleInfo)?
    private let subtitleSubject = CurrentValueSubject<SubtitleContent?, Never>(nil)
    // 内嵌字幕来自解码输出队列，被消费后 search 不再返回——需要留住当前词直到过期或被新词替换。
    private var currentSubtitlePart: SubtitlePart?

    public override init() {
        super.init()
        KSOptions.isAutoPlay = false
        // FFmpeg cache: 协议的临时文件走 TMPDIR；沙盒下其兜底路径 /tmp 不可写，强制指到容器可写目录。
        setenv("TMPDIR", NSTemporaryDirectory(), 1)
    }

    deinit { ticker?.invalidate() }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, let player = self.player else { return }
            let time = player.currentPlaybackTime
            self.timeSubject.send(time)
            self.refreshSubtitle(at: time)
        }
    }

    /// 按当前播放时间取字幕（文本或 PGS 图像）并去重发布。
    private func refreshSubtitle(at time: TimeInterval) {
        guard let info = selectedSubtitleInfo else {
            currentSubtitlePart = nil
            if subtitleSubject.value != nil { subtitleSubject.send(nil) }
            return
        }
        let t = time - info.delay
        if let fresh = info.search(for: t).last {
            currentSubtitlePart = fresh          // 新词到来即替换
        } else if let held = currentSubtitlePart {
            // 队列已消费，靠时间窗判断保留：end 无效（<=start）时给 4s 最小展示时长。
            let effectiveEnd = max(held.end, held.start + 4)
            if t < held.start || t > effectiveEnd { currentSubtitlePart = nil }
        }
        let content = currentSubtitlePart.map { p -> SubtitleContent in
            #if canImport(UIKit)
            let cg = p.image?.cgImage
            #else
            let cg = p.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            #endif
            return SubtitleContent(text: p.text, image: cg)
        }
        if subtitleSubject.value != content { subtitleSubject.send(content) }
    }

    private func stopTicker() { ticker?.invalidate(); ticker = nil }

    public var statePublisher: AnyPublisher<PlaybackState, Never> { stateSubject.eraseToAnyPublisher() }
    public var timePublisher: AnyPublisher<TimeInterval, Never> { timeSubject.eraseToAnyPublisher() }
    public var subtitlePublisher: AnyPublisher<SubtitleContent?, Never> { subtitleSubject.eraseToAnyPublisher() }
    public var state: PlaybackState { stateSubject.value }
    public var currentTime: TimeInterval { player?.currentPlaybackTime ?? 0 }
    public var duration: TimeInterval { player?.duration ?? 0 }
    public var bufferedTime: TimeInterval { player?.playableTime ?? 0 }
    public var rate: Float { desiredRate }
    public var volume: Float {
        get { desiredVolume }
        set { desiredVolume = newValue; applyVolume(newValue) }
    }

    /// KSPlayer 默认音频输出 AudioEnginePlayer 的 `playbackVolume` 走 AVAudioSourceNode.volume，
    /// 实际输出不可靠；其静音用的是 engine.mainMixerNode.outputVolume——这才是可靠主音量。
    /// 故同时写 mainMixerNode（主路径）并保留 playbackVolume（兼容其它输出类型）。
    private func applyVolume(_ v: Float) {
        player?.playbackVolume = v
        if let me = player as? KSMEPlayer, let ae = me.audioOutput as? AudioEnginePlayer {
            ae.engine.mainMixerNode.outputVolume = v
        }
    }

    public private(set) var availableAudioTracks: [MediaTrack] = []
    public private(set) var availableSubtitles: [MediaTrack] = []

    public var renderView: PlatformView { containerView }

    public func load(_ item: PlayableItem) {
        load(item, allowCache: true)
    }

    private func load(_ item: PlayableItem, allowCache: Bool) {
        // 先彻底关闭旧播放器，否则切集时旧实例仍在后台解码出声。
        stopTicker()
        player?.delegate = nil
        player?.shutdown()
        player = nil

        stateSubject.send(.loading)
        currentItem = item
        selectedSubtitleInfo = nil
        currentSubtitlePart = nil
        subtitleSubject.send(nil)
        let options = KSOptions()
        options.appendHeader(item.httpHeaders)
        options.startPlayTime = item.startPosition
        // seek/首开更快恢复：视频轨只需缓冲阈值的一半即可起播（仅影响 playable() 判定，不会额外开流）。
        options.isSecondOpen = true
        // 向前预读上限（默认仅 30s）。内存占用≈码率×时长：4K 25Mbps 下 180s≈560MB，够用且可控。
        #if os(macOS)
        options.maxBufferDuration = 180
        #else
        options.maxBufferDuration = 120
        #endif
        // 注：不用 isSeekImageSubtitle——它在 select(track:) 里做裸 seek（绕过显示层时间基处理），画面会卡住。
        // 切图形字幕的重读由 selectSubtitle 走标准 seek 路径完成。
        // FFmpeg cache: 协议——顺序下载的数据落盘，seek 命中已缓存区间直接读本地，不重新发请求。
        let playURL: URL
        if allowCache, let wrapped = Self.cacheWrapped(item.url) {
            playURL = wrapped
            usingFFmpegCache = true
        } else {
            playURL = item.url
            usingFFmpegCache = false
        }
        let player = KSMEPlayer(url: playURL, options: options)
        player.delegate = self
        self.player = player
        if let playerView = player.view { attach(playerView) }
        for sub in item.externalSubtitles { loadExternalSubtitle(sub) }
        player.prepareToPlay()
    }

    /// 仅包装 http(s) 直链；HLS 清单（m3u8）不适用 cache 协议。
    private static func cacheWrapped(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              !url.path.lowercased().hasSuffix(".m3u8")
        else { return nil }
        return URL(string: "cache:" + url.absoluteString)
    }

    /// 把播放器自身的渲染视图填充进稳定容器（容器始终在 SwiftUI 视图层级中）。
    private func attach(_ view: PlatformView) {
        containerView.subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            view.topAnchor.constraint(equalTo: containerView.topAnchor),
            view.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])
    }

    public func play() { player?.play(); stateSubject.send(.playing); startTicker() }
    public func pause() { player?.pause(); stateSubject.send(.paused); stopTicker() }
    public func stop() { stopTicker(); player?.shutdown(); player = nil; stateSubject.send(.idle) }

    public func seek(to time: TimeInterval) {
        player?.seek(time: time) { [weak self] _ in self?.timeSubject.send(time) }
    }

    public func setRate(_ rate: Float) {
        desiredRate = rate
        player?.playbackRate = rate
    }

    public func selectAudioTrack(_ id: TrackID) {
        selectTrack(id, mediaType: .audio)
    }

    public func selectSubtitle(_ id: TrackID?) {
        guard let player else { return }
        guard let id else {
            // nil = 关闭字幕：禁用所有字幕轨并清空显示。
            for track in player.tracks(mediaType: .subtitle) { track.isEnabled = false }
            selectedSubtitleInfo = nil
            currentSubtitlePart = nil
            subtitleSubject.send(nil)
            return
        }
        selectTrack(id, mediaType: .subtitle)
        // FFmpegAssetTrack 实现了 SubtitleInfo，可直接作为取词源。
        let track = player.tracks(mediaType: .subtitle).first { String($0.trackID) == id.rawValue }
        selectedSubtitleInfo = track as? (any SubtitleInfo)
        currentSubtitlePart = nil
        subtitleSubject.send(nil)   // 清掉旧轨残留，等 ticker 取新词

        // 图形字幕（PGS/DVB 等）：包稀疏，需 seek 回当前位置重读才能立即出词。
        // 走标准 seek 路径（与拖进度条一致：完整的时间基处理 + 恢复播放），避免 isSeekImageSubtitle 裸 seek 卡画面。
        if let f = track as? FFmpegAssetTrack, f.isImageSubtitle {
            let wasPlaying = player.isPlaying
            player.seek(time: player.currentPlaybackTime) { [weak self] _ in
                guard let self, wasPlaying else { return }
                DispatchQueue.main.async { self.player?.play() }
            }
        }
    }

    public func loadExternalSubtitle(_ url: URL) {
        // TODO: 通过 KSPlayer 的 SubtitleDataSouce 加载外挂字幕。
    }

    public func togglePictureInPicture() {
        #if os(iOS)
        guard let me = player as? KSMEPlayer, let pip = me.pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            pip.startPictureInPicture()
        }
        #endif
    }

    private func selectTrack(_ id: TrackID, mediaType: AVMediaType) {
        guard let player else { return }
        let tracks = player.tracks(mediaType: mediaType)
        if let track = tracks.first(where: { String($0.trackID) == id.rawValue }) {
            player.select(track: track)
        }
    }

    private func refreshTracks() {
        guard let player else { return }
        availableAudioTracks = player.tracks(mediaType: .audio).map(Self.map)
        availableSubtitles = player.tracks(mediaType: .subtitle).map(Self.map)
    }

    private static func map(_ t: any MediaPlayerTrack) -> MediaTrack {
        MediaTrack(
            id: TrackID(String(t.trackID)),
            kind: t.mediaType == .audio ? .audio : .subtitle,
            title: t.name,
            languageCode: t.language,
            isSelected: t.isEnabled
        )
    }
}

extension KSVideoPlayerEngine: MediaPlayerDelegate {
    public func readyToPlay(player: some MediaPlayerProtocol) {
        // 兜底：若 view 在 load() 时尚未就绪，此处确保挂入容器。
        if let playerView = player.view, playerView.superview !== containerView {
            attach(playerView)
        }
        refreshTracks()
        player.playbackRate = desiredRate
        applyVolume(desiredVolume)
        self.play()   // 就绪后自动开始播放
        prewarmPictureInPicture()   // 预建 PiP 控制器，消除首次点击卡顿
    }

    /// 提前触发 KSPlayer 懒创建 AVPictureInPictureController，使首次点击 PiP 不再现场初始化。
    private func prewarmPictureInPicture() {
        #if os(iOS)
        _ = (player as? KSMEPlayer)?.pipController
        #endif
    }
    public func changeLoadState(player: some MediaPlayerProtocol) {}
    public func changeBuffering(player: some MediaPlayerProtocol, progress: Int) {}
    public func playBack(player: some MediaPlayerProtocol, loopCount: Int) {}
    public func finish(player: some MediaPlayerProtocol, error: Error?) {
        if let error {
            // cache: 协议失败（如临时文件不可写）→ 自动回退原始 URL，从当前位置续播。
            if usingFFmpegCache, var item = currentItem {
                print("[KSVideoPlayerEngine] cache: 协议失败，回退直连重试：\(error.localizedDescription)")
                if player.currentPlaybackTime > 1 { item.startPosition = player.currentPlaybackTime }
                load(item, allowCache: false)
                return
            }
            stateSubject.send(.failed(error.localizedDescription))
        } else {
            stateSubject.send(.ended)
        }
    }
}
#endif

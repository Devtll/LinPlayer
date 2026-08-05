import SwiftUI
import CoreModels
import PlaybackKit
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// 完整播放页：渲染层 + 手势 + 自动隐藏的控制层。
public struct VideoPlayerView: View {
    private enum PanMode { case none, seek, brightness, volume }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerDismiss) private var playerDismiss
    @State private var model: PlayerViewModel
    @State private var showControls = true
    @State private var hideWork: DispatchWorkItem?
    @State private var isBoosting = false
    @State private var lastSavedSecond = -1

    // 拖动手势
    @State private var panMode: PanMode = .none
    @State private var seekBase: TimeInterval?
    @State private var seekPreview: TimeInterval?
    @State private var panStartValue: Float = 0
    @State private var brightnessHUD: Float?
    @State private var volumeHUD: Float?

    // seek 缩略图
    @State private var seekThumb: Image?
    @State private var lastThumbTime: TimeInterval = -100
    @State private var thumbTask: Task<Void, Never>?

    // 选集 / 上下集
    @State private var currentIndex: Int
    @State private var currentTitle: String
    @State private var currentItemID: String
    @State private var showEpisodes = false
    @State private var portraitMode = false
    #if os(iOS)
    @State private var status = PlayerStatus()
    #endif

    private let item: PlayableItem
    private let onProgress: ((String, TimeInterval, TimeInterval) -> Void)?
    private let onStarted: ((String) -> Void)?
    private let onStopped: ((String, TimeInterval) -> Void)?
    private let thumbnailer: ThumbnailProvider
    private let supportsThumbnail: Bool
    private let videoInfo: String?
    private let playlist: [PlaylistEntry]
    private let resolve: ((Int) async -> PlayableItem?)?

    @State private var reportedStartID: String?
    @State private var wakeLock = WakeLock()

    public init(
        item: PlayableItem,
        sourceContainer: String? = nil,
        videoInfo: String? = nil,
        playlist: [PlaylistEntry] = [],
        startIndex: Int = 0,
        resolve: ((Int) async -> PlayableItem?)? = nil,
        onProgress: ((String, TimeInterval, TimeInterval) -> Void)? = nil,
        onStarted: ((String) -> Void)? = nil,
        onStopped: ((String, TimeInterval) -> Void)? = nil
    ) {
        self.item = item
        self.onProgress = onProgress
        self.onStarted = onStarted
        self.onStopped = onStopped
        self.videoInfo = videoInfo
        self.playlist = playlist
        self.resolve = resolve
        self.thumbnailer = ThumbnailProvider(url: item.url, headers: item.httpHeaders)
        self.supportsThumbnail = item.url.isFileURL   // 网络流缩略图太慢，仅本地启用
        _currentIndex = State(initialValue: startIndex)
        _currentItemID = State(initialValue: item.id.rawValue)
        _currentTitle = State(initialValue: playlist.indices.contains(startIndex) ? playlist[startIndex].title : item.title)
        let engine = PlaybackEngineSelector.makeEngine(for: item, sourceContainer: sourceContainer)
        _model = State(initialValue: PlayerViewModel(engine: engine))
    }

    private var canSwitchEpisodes: Bool { playlist.count > 1 && resolve != nil }

    /// 关闭播放：独立窗口走 playerDismiss，否则回退 SwiftUI dismiss。
    private func closePlayer() {
        if let playerDismiss { playerDismiss() } else { dismiss() }
    }

    /// Esc：若窗口处于全屏 / 最大化（zoom），先还原；否则关闭播放。
    private func handleEscape() {
        #if os(macOS)
        if let win = NSApp.keyWindow {
            if win.styleMask.contains(.fullScreen) { win.toggleFullScreen(nil); return }
            if win.isZoomed { win.zoom(nil); return }
        }
        #endif
        closePlayer()
    }

    public var body: some View {
        GeometryReader { geo in
            content(width: geo.size.width)
                // 拖动手势挂在根层：无论控制层是否显示都能左右/上下滑动。
                .simultaneousGesture(panGesture(width: geo.size.width))
        }
    }

    private func content(width: CGFloat) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoRenderView(engine: model.engine)
                .ignoresSafeArea()

            subtitleOverlay

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { model.togglePlayPause(); flashControls() }
                .onTapGesture(count: 1) { toggleControls() }
                .simultaneousGesture(holdGesture)

            if isBoosting { boostIndicator }
            if let preview = seekPreview { seekIndicator(preview) }
            if case .failed(let message) = model.state { failureOverlay(message) }
            if let b = brightnessHUD { verticalHUD(icon: "sun.max.fill", value: b, alignment: .leading) }
            if let v = volumeHUD {
                verticalHUD(icon: v <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", value: v, alignment: .trailing)
            }

            if showControls {
                controlsOverlay
                    .transition(.opacity)
                    .onAppear { scheduleAutoHide() }
            }

            if showEpisodes { episodePanel }
        }
        .animation(.easeInOut(duration: 0.2), value: showControls)
        .animation(.easeInOut(duration: 0.15), value: isBoosting)
        .animation(.easeInOut(duration: 0.1), value: seekPreview)
        .animation(.easeInOut(duration: 0.25), value: showEpisodes)
        .onAppear {
            model.load(item)
            #if os(iOS)
            PlayerOrientation.enterLandscape()
            status.start()
            #endif
        }
        .onDisappear {
            wakeLock.disable()
            reportProgress()
            if model.currentTime > 1, model.duration > 0 { onStopped?(currentItemID, model.currentTime) }
            model.engine.stop()
            thumbTask?.cancel()
            #if os(iOS)
            PlayerOrientation.exitLandscape()
            status.stop()
            #endif
        }
        .onChange(of: model.isPlaying) { _, playing in
            if playing {
                wakeLock.enable()
                scheduleAutoHide()
                if reportedStartID != currentItemID {
                    reportedStartID = currentItemID
                    onStarted?(currentItemID)
                }
            } else {
                wakeLock.disable()
                cancelAutoHide(); showControls = true; reportProgress()
            }
        }
        .onChange(of: model.currentTime) { _, t in
            guard model.isPlaying, model.duration > 0 else { return }
            let s = Int(t)
            if s % 5 == 0, s != lastSavedSecond {
                lastSavedSecond = s
                onProgress?(currentItemID, t, model.duration)
            }
        }
        .onChange(of: model.state) { _, state in
            // 播放到结尾：自动播下一集；已是最后一集则显示控制层。
            guard state == .ended else { return }
            if canSwitchEpisodes, currentIndex + 1 < playlist.count {
                Task { await switchTo(currentIndex + 1) }
            } else {
                showControls = true
            }
        }
        #if os(iOS)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        #endif
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) { model.togglePlayPause(); flashControls(); return .handled }
        .onKeyPress(.leftArrow) { model.skip(-10); flashControls(); return .handled }
        .onKeyPress(.rightArrow) { model.skip(10); flashControls(); return .handled }
        .onKeyPress(.escape) { handleEscape(); return .handled }
        #endif
    }

    // MARK: 字幕

    @ViewBuilder
    private var subtitleOverlay: some View {
        if let sub = model.subtitleContent {
            VStack {
                Spacer()
                if let image = sub.image {
                    // PGS 位图按 KSPlayer 官方规则摆放：等比缩放但不放大（zoom<=1），水平居中贴底。
                    GeometryReader { geo in
                        let fit = Self.subtitleFitRect(
                            imageSize: CGSize(width: image.width, height: image.height),
                            in: geo.size
                        )
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: fit.width, height: fit.height)
                            .offset(x: fit.minX, y: fit.minY)
                    }
                    .padding()
                } else if let text = sub.text {
                    Text(text.string)
                        .font(.system(size: isMobile ? 22 : 28, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.9), radius: 2)
                        .shadow(color: .black.opacity(0.9), radius: 2)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                        .padding(.horizontal, 24)
                        .padding(.bottom, showControls ? 90 : 36)
                }
            }
            .allowsHitTesting(false)
            .animation(nil, value: showControls)
        }
    }

    /// 与 KSPlayer 官方一致的图像字幕布局：等比缩放（不放大），水平居中，贴底。
    private static func subtitleFitRect(imageSize: CGSize, in fitSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let zoom = min(min(fitSize.width / imageSize.width, fitSize.height / imageSize.height), 1)
        let size = CGSize(width: imageSize.width * zoom, height: imageSize.height * zoom)
        return CGRect(
            origin: CGPoint(x: (fitSize.width - size.width) / 2, y: fitSize.height - size.height),
            size: size
        )
    }

    // MARK: 控制层 / 选集

    private var controlsOverlay: some View {
        PlayerControlsOverlay(
            model: model,
            title: currentTitle,
            statusTime: statusTime,
            statusSpeed: statusSpeed,
            statusBattery: statusBattery,
            statusIsWifi: statusIsWifi,
            videoInfo: videoInfo,
            isMobile: isMobile,
            canSwitchEpisodes: canSwitchEpisodes,
            onClose: { closePlayer() },
            onToggleOrientation: toggleOrientation,
            onPiP: { model.engine.togglePictureInPicture() },
            onPrev: { Task { await switchTo(currentIndex - 1) } },
            onNext: { Task { await switchTo(currentIndex + 1) } },
            onEpisodes: { showEpisodes = true },
            onBackgroundTap: { toggleControls() },
            onMenuInteraction: { open in
                // 菜单打开时暂停自动隐藏（否则选字幕/音轨时列表会随控制层一起消失），选择后恢复。
                if open { cancelAutoHide() } else { scheduleAutoHide() }
            }
        )
    }

    private var episodePanel: some View {
        HStack(spacing: 0) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { showEpisodes = false }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Array(playlist.enumerated()), id: \.element.id) { idx, ep in
                            Button {
                                showEpisodes = false
                                Task { await switchTo(idx) }
                            } label: {
                                episodeRow(ep, selected: idx == currentIndex)
                            }
                            .buttonStyle(.plain)
                            .id(idx)
                        }
                    }
                    .padding()
                }
                .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
            }
            .frame(width: 300)
            .background(.ultraThinMaterial)
            .ignoresSafeArea()
        }
        .transition(.move(edge: .trailing))
    }

    private func episodeRow(_ ep: PlaylistEntry, selected: Bool) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: ep.thumbnailURL) { phase in
                if case .success(let image) = phase { image.resizable().scaledToFill() }
                else { Color.gray.opacity(0.3) }
            }
            .frame(width: 96, height: 54).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(ep.title).font(.subheadline).lineLimit(1)
                Text(ep.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(selected ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? .white.opacity(0.6) : .clear))
    }

    private func switchTo(_ index: Int) async {
        guard canSwitchEpisodes, playlist.indices.contains(index), let resolve else { return }
        reportProgress()
        if model.currentTime > 1, model.duration > 0 { onStopped?(currentItemID, model.currentTime) }
        if let newItem = await resolve(index) {
            currentIndex = index
            currentTitle = playlist[index].title
            currentItemID = newItem.id.rawValue
            reportedStartID = nil   // 新集重新上报开始
            model.load(newItem)
            flashControls()
        }
    }

    private func toggleOrientation() {
        #if os(iOS)
        portraitMode.toggle()
        if portraitMode { PlayerOrientation.exitLandscape() } else { PlayerOrientation.enterLandscape() }
        #endif
    }

    // 状态栏数据（iOS 提供，macOS 为 nil）
    private var isMobile: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }
    private var statusTime: String? {
        #if os(iOS)
        status.time
        #else
        nil
        #endif
    }
    private var statusSpeed: String? {
        #if os(iOS)
        status.speedText
        #else
        nil
        #endif
    }
    private var statusBattery: String? {
        #if os(iOS)
        status.batteryPercent
        #else
        nil
        #endif
    }
    private var statusIsWifi: Bool {
        #if os(iOS)
        status.isWifi
        #else
        true
        #endif
    }

    // MARK: 手势

    /// 单一拖动手势：水平=快进退；左半竖直=亮度；右半竖直=音量。
    private func panGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !showEpisodes else { return }   // 选集面板打开时不响应拖动手势
                if panMode == .none { classifyPan(value, width: width) }
                switch panMode {
                case .seek:
                    let delta = Double(value.translation.width) / 5.0      // 5pt ≈ 1s
                    let target = clampToDuration((seekBase ?? 0) + delta)
                    seekPreview = target
                    requestThumbnail(target)
                case .brightness:
                    let f = panStartValue - Float(value.translation.height / 300)
                    let nb = min(max(f, 0), 1)
                    setBrightness(nb); brightnessHUD = nb
                case .volume:
                    let f = min(max(panStartValue - Float(value.translation.height / 300), 0), 1)
                    #if os(iOS)
                    SystemVolume.shared.set(f)     // 调系统音量
                    #else
                    model.setVolume(f)             // macOS：播放器音量
                    #endif
                    volumeHUD = f
                case .none:
                    break
                }
            }
            .onEnded { _ in
                if panMode == .seek, let target = seekPreview { model.seek(to: target) }
                panMode = .none
                seekBase = nil; seekPreview = nil; seekThumb = nil
                brightnessHUD = nil; volumeHUD = nil
                thumbTask?.cancel()
                scheduleAutoHide()
            }
    }

    private func classifyPan(_ value: DragGesture.Value, width: CGFloat) {
        if abs(value.translation.width) > abs(value.translation.height) {
            panMode = .seek
            seekBase = model.currentTime
            cancelAutoHide(); showControls = true
        } else if value.startLocation.x < width / 2 {
            panMode = .brightness
            panStartValue = currentBrightness()
        } else {
            panMode = .volume
            #if os(iOS)
            panStartValue = SystemVolume.shared.current
            #else
            panStartValue = model.volume
            #endif
        }
    }

    /// 长按住临时 2x，松手恢复。
    private var holdGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.45)
            .onEnded { _ in isBoosting = true; model.beginTemporaryBoost(2.0) }
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onEnded { _ in isBoosting = false; model.endTemporaryBoost() }
    }

    // MARK: 缩略图

    private func requestThumbnail(_ t: TimeInterval) {
        guard supportsThumbnail else { return }
        guard abs(t - lastThumbTime) > 1.0 else { return }
        lastThumbTime = t
        thumbTask?.cancel()
        thumbTask = Task { @MainActor in
            let cg = await thumbnailer.image(at: t)
            if Task.isCancelled { return }
            if let cg { seekThumb = Image(decorative: cg, scale: 1) }
        }
    }

    // MARK: 指示器

    private func failureOverlay(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(.yellow)
            Text("播放失败").font(.headline)
            Text(message)
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding(.horizontal)
            Button("关闭") { closePlayer() }.buttonStyle(.borderedProminent)
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(40)
    }

    private var boostIndicator: some View {
        VStack {
            HStack(spacing: 6) {
                Image(systemName: "forward.fill")
                Text("2x").font(.callout.bold().monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 40)
            Spacer()
        }
    }

    private func seekIndicator(_ target: TimeInterval) -> some View {
        let delta = target - (seekBase ?? target)
        let fraction = model.duration > 0 ? target / model.duration : 0
        return VStack {
            VStack(spacing: 8) {
                if let thumb = seekThumb {
                    thumb
                        .resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 200, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Text("\(timeString(target)) / \(timeString(model.duration))")
                    .font(.title3.monospacedDigit().bold())
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.3)).frame(width: 160, height: 3)
                    Capsule().fill(.white).frame(width: 160 * max(0, min(fraction, 1)), height: 3)
                }
                Text(String(format: "%@ %@", delta >= 0 ? "+" : "-", timeString(abs(delta))))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.top, 28)
            Spacer()
        }
    }

    private func verticalHUD(icon: String, value: Float, alignment: Alignment) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
            ZStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.25)).frame(width: 6, height: 120)
                Capsule().fill(.white).frame(width: 6, height: 120 * CGFloat(value))
            }
            Text("\(Int(value * 100))").font(.caption.monospacedDigit())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .padding(alignment == .leading ? .leading : .trailing, 40)
    }

    // MARK: 控制条显隐

    private func toggleControls() {
        if showControls { cancelAutoHide(); showControls = false }
        else { showControls = true; scheduleAutoHide() }
    }

    private func flashControls() {
        showControls = true
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        cancelAutoHide()
        guard model.isPlaying else { return }
        let work = DispatchWorkItem { showControls = false }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    private func cancelAutoHide() {
        hideWork?.cancel()
        hideWork = nil
    }

    private func reportProgress() {
        guard model.currentTime > 1, model.duration > 0 else { return }
        onProgress?(currentItemID, model.currentTime, model.duration)
    }

    // MARK: 亮度 / 全屏 / 平台

    private func currentBrightness() -> Float {
        #if os(iOS)
        Float(activeScreen?.brightness ?? 0.5)
        #else
        return 0.5
        #endif
    }

    private func setBrightness(_ v: Float) {
        #if os(iOS)
        activeScreen?.brightness = CGFloat(v)
        #endif
    }

    #if os(iOS)
    private var activeScreen: UIScreen? {
        (UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene)?.screen
    }
    #endif

    private var isMac: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    private func toggleFullScreen() {
        #if os(macOS)
        NSApp.keyWindow?.toggleFullScreen(nil)
        #endif
    }

    private func clampToDuration(_ t: TimeInterval) -> TimeInterval {
        max(0, min(t, max(model.duration, 0)))
    }

    private func timeString(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let total = Int(t)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

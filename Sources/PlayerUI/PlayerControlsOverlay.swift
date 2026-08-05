import SwiftUI
import CoreModels

/// 播放控制层（参考 SenPlayer 排版）：
/// 顶部状态栏 + 顶部控制行 + 底部（视频信息/音轨字幕 + 进度条 + 上下集/选集）。
public struct PlayerControlsOverlay: View {
    @Bindable var model: PlayerViewModel
    let title: String
    var statusTime: String?
    var statusSpeed: String?
    var statusBattery: String?
    var statusIsWifi: Bool = true
    var videoInfo: String?
    var isMobile: Bool = false
    var canSwitchEpisodes: Bool = false
    var onClose: () -> Void = {}
    var onToggleOrientation: () -> Void = {}
    var onPiP: () -> Void = {}
    var onPrev: () -> Void = {}
    var onNext: () -> Void = {}
    var onEpisodes: () -> Void = {}
    var onBackgroundTap: () -> Void = {}
    /// 菜单交互：true=菜单打开（暂停自动隐藏），false=完成选择（恢复计时）。
    var onMenuInteraction: (Bool) -> Void = { _ in }

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showVideoInfo = false

    public init(
        model: PlayerViewModel, title: String = "",
        statusTime: String? = nil, statusSpeed: String? = nil, statusBattery: String? = nil, statusIsWifi: Bool = true,
        videoInfo: String? = nil, isMobile: Bool = false, canSwitchEpisodes: Bool = false,
        onClose: @escaping () -> Void = {}, onToggleOrientation: @escaping () -> Void = {},
        onPiP: @escaping () -> Void = {}, onPrev: @escaping () -> Void = {},
        onNext: @escaping () -> Void = {}, onEpisodes: @escaping () -> Void = {},
        onBackgroundTap: @escaping () -> Void = {},
        onMenuInteraction: @escaping (Bool) -> Void = { _ in }
    ) {
        self.model = model; self.title = title
        self.statusTime = statusTime; self.statusSpeed = statusSpeed
        self.statusBattery = statusBattery; self.statusIsWifi = statusIsWifi
        self.videoInfo = videoInfo; self.isMobile = isMobile; self.canSwitchEpisodes = canSwitchEpisodes
        self.onClose = onClose; self.onToggleOrientation = onToggleOrientation
        self.onPiP = onPiP; self.onPrev = onPrev; self.onNext = onNext; self.onEpisodes = onEpisodes
        self.onBackgroundTap = onBackgroundTap
        self.onMenuInteraction = onMenuInteraction
    }

    public var body: some View {
        ZStack {
            // 背景层：接管空白处点击以隐藏控制层（按钮在其之上，点击优先）。
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.6)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onBackgroundTap() }

            VStack(spacing: 0) {
                if statusTime != nil { statusBar.padding(.horizontal, 40).padding(.top, 8) }
                topControls.padding(.horizontal, 16).padding(.top, 8)
                Spacer()
                bottomBlock.padding(.horizontal, 16).padding(.bottom, 10)
            }
            .ignoresSafeArea()
        }
        .tint(.white)
        .foregroundStyle(.white)
    }

    // MARK: 顶部状态栏

    private var statusBar: some View {
        ZStack {
            HStack(spacing: 8) {
                if let t = statusTime { Text(t).font(.footnote.monospacedDigit()) }
                Image(systemName: statusIsWifi ? "wifi" : "antenna.radiowaves.left.and.right").font(.caption)
                if let s = statusSpeed { Text(s).font(.caption.monospacedDigit()) }
                Spacer()
                if let b = statusBattery, !b.isEmpty {
                    Text(b).font(.footnote.monospacedDigit())
                    Image(systemName: "battery.100").font(.caption)
                }
            }
            Text(title).font(.footnote.weight(.medium)).lineLimit(1).padding(.horizontal, 120)
        }
    }

    // MARK: 顶部控制行

    private var topControls: some View {
        HStack(spacing: 4) {
            iconButton("xmark", action: onClose)
            if isMobile { iconButton("arrow.up.left.and.arrow.down.right", action: onToggleOrientation) }
            Spacer()
            if isMobile { iconButton("rectangle.inset.filled.on.rectangle", action: onPiP) }
            speedMenu
        }
    }

    private var speedMenu: some View {
        Menu {
            Section("倍速") {
                ForEach(model.availableRates, id: \.self) { r in
                    Button { onMenuInteraction(false); model.setRate(r) } label: {
                        if model.rate == r { Label(rateLabel(r), systemImage: "checkmark") }
                        else { Text(rateLabel(r)) }
                    }
                }
            }
            .tint(.primary)   // 菜单在浅色背景上，勾选图标不能继承控制层的白色
        } label: {
            Text(rateLabel(model.rate))
                .font(.callout.monospacedDigit())
                .padding(.horizontal, 10).padding(.vertical, 5)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.7)))
        }
        .menuStyle(.button).buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { onMenuInteraction(true) })
    }

    // MARK: 底部

    private var bottomBlock: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                if let info = videoInfo {
                    Button { showVideoInfo.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle").font(.title3)
                            if showVideoInfo {
                                Text(info).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                audioMenu
                subtitleMenu
            }
            scrubber
            controlRow
        }
    }

    private var scrubber: some View {
        HStack(spacing: 10) {
            Text(timeString(scrubbing ? scrubValue : model.currentTime))
                .font(.caption.monospacedDigit()).foregroundStyle(.white)
            progressBar
            Text(timeString(model.duration))
                .font(.caption.monospacedDigit()).foregroundStyle(.white)
        }
    }

    private var progressBar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let dur = max(model.duration, 1)
            let playFrac = min(max((scrubbing ? scrubValue : model.currentTime) / dur, 0), 1)
            let bufFrac = min(max(model.bufferedTime / dur, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28)).frame(height: 5)
                Capsule().fill(.white.opacity(0.5)).frame(width: w * bufFrac, height: 5)
                Capsule().fill(.white).frame(width: w * playFrac, height: 5)
                Circle().fill(.white)
                    .frame(width: scrubbing ? 16 : 13, height: scrubbing ? 16 : 13)
                    .shadow(color: .black.opacity(0.3), radius: 1.5)
                    .offset(x: w * playFrac - (scrubbing ? 8 : 6.5))
            }
            .frame(height: 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        scrubbing = true
                        scrubValue = Double(min(max(v.location.x / w, 0), 1)) * dur
                    }
                    .onEnded { _ in
                        model.seek(to: scrubValue)
                        scrubbing = false
                    }
            )
            .animation(.easeOut(duration: 0.12), value: scrubbing)
        }
        .frame(height: 16)
    }

    private var controlRow: some View {
        ZStack {
            HStack(spacing: 40) {
                if canSwitchEpisodes { iconButton("backward.end.fill", action: onPrev) }
                Button(action: { model.togglePlayPause() }) {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.title)
                }.buttonStyle(.plain)
                if canSwitchEpisodes { iconButton("forward.end.fill", action: onNext) }
            }
            if canSwitchEpisodes {
                HStack { Spacer(); iconButton("list.bullet", action: onEpisodes) }
            }
        }
    }

    private var audioMenu: some View {
        Menu {
            Section("音轨") {
                if model.audioTracks.isEmpty { Text("无") }
                ForEach(model.audioTracks) { t in
                    Button { onMenuInteraction(false); model.selectAudioTrack(t.id) } label: {
                        if t.id == model.selectedAudioTrackID { Label(t.title, systemImage: "checkmark") }
                        else { Text(t.title) }
                    }
                }
            }
            .tint(.primary)
        } label: { Image(systemName: "waveform").font(.title3) }
        .menuStyle(.button).buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { onMenuInteraction(true) })
    }

    private var subtitleMenu: some View {
        Menu {
            Section("字幕") {
                Button { onMenuInteraction(false); model.selectSubtitle(nil) } label: {
                    if model.selectedSubtitleTrackID == nil { Label("关闭", systemImage: "checkmark") }
                    else { Text("关闭") }
                }
                ForEach(model.subtitles) { t in
                    Button { onMenuInteraction(false); model.selectSubtitle(t.id) } label: {
                        if t.id == model.selectedSubtitleTrackID { Label(t.title, systemImage: "checkmark") }
                        else { Text(t.title) }
                    }
                }
            }
            .tint(.primary)
        } label: { Image(systemName: "captions.bubble").font(.title3) }
        .menuStyle(.button).buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { onMenuInteraction(true) })
    }

    // MARK: Helpers

    private func iconButton(_ system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system).font(.title3)
                .frame(width: 40, height: 40)          // 放大点击热区，避免点偏命中背景
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rateLabel(_ r: Float) -> String {
        r == r.rounded() ? "\(Int(r))x" : String(format: "%gx", r)
    }

    private func timeString(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let total = Int(t)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

#if os(iOS)
import UIKit
import MediaPlayer
import AVFoundation

/// 通过隐藏的 MPVolumeView 调整 iOS 系统音量（并抑制系统音量 HUD，以便显示自定义 HUD）。
@MainActor
final class SystemVolume {
    static let shared = SystemVolume()

    // 放在离屏位置：必须在视图层级中且非 hidden 才能生效。
    private let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
    private var slider: UISlider?

    private init() {
        volumeView.alpha = 0.0001
        volumeView.isUserInteractionEnabled = false
        attachIfNeeded()
    }

    /// 当前系统音量（0...1）。
    var current: Float { AVAudioSession.sharedInstance().outputVolume }

    /// 设置系统音量。
    func set(_ value: Float) {
        attachIfNeeded()
        let v = max(0, min(value, 1))
        // 直接设 value 不会触发 UIControl 动作，用 setValue 立即生效。
        slider?.setValue(v, animated: false)
    }

    private func attachIfNeeded() {
        if volumeView.superview == nil, let window = keyWindow {
            window.addSubview(volumeView)
        }
        if slider == nil {
            slider = volumeView.subviews.compactMap { $0 as? UISlider }.first
        }
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
    }
}
#endif

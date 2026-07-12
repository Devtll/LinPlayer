import AVFoundation
import CoreModels

#if canImport(UIKit)
import UIKit

/// 承载 AVPlayerLayer 的跨平台视图（iOS）。
public final class AVPlayerContainerView: UIView {
    public override class var layerClass: AnyClass { AVPlayerLayer.self }
    public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    public var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }
}

#elseif canImport(AppKit)
import AppKit

/// 承载 AVPlayerLayer 的跨平台视图（macOS）。
public final class AVPlayerContainerView: NSView {
    private let _playerLayer = AVPlayerLayer()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.addSublayer(_playerLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layer = CALayer()
        layer?.addSublayer(_playerLayer)
    }

    public var playerLayer: AVPlayerLayer { _playerLayer }
    public var player: AVPlayer? {
        get { _playerLayer.player }
        set { _playerLayer.player = newValue }
    }

    public override func layout() {
        super.layout()
        _playerLayer.frame = bounds
    }
}
#endif

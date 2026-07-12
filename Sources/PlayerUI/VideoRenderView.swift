import SwiftUI
import PlaybackKit

/// 把播放引擎的原生渲染视图桥接进 SwiftUI。
#if canImport(UIKit)
import UIKit

public struct VideoRenderView: UIViewRepresentable {
    private let renderView: PlatformView
    public init(engine: PlaybackEngine) { self.renderView = engine.renderView }

    public func makeUIView(context: Context) -> PlatformView { renderView }
    public func updateUIView(_ uiView: PlatformView, context: Context) {}
}

#elseif canImport(AppKit)
import AppKit

public struct VideoRenderView: NSViewRepresentable {
    private let renderView: PlatformView
    public init(engine: PlaybackEngine) { self.renderView = engine.renderView }

    public func makeNSView(context: Context) -> PlatformView { renderView }
    public func updateNSView(_ nsView: PlatformView, context: Context) {}
}
#endif

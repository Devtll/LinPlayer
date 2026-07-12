#if os(macOS)
import AppKit
import SwiftUI
import PlayerUI

/// macOS：把播放器放进独立浮动窗口（参考 SenPlayer），详情页保持在后面可见。
@MainActor
final class PlayerWindowManager: NSObject, NSWindowDelegate {
    static let shared = PlayerWindowManager()

    private var window: NSWindow?
    private var onClose: (() -> Void)?

    /// 在独立窗口中展示播放器。`onClose` 在窗口关闭后回调（用于回填状态、触发返回刷新）。
    func present<Content: View>(
        title: String,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        // 先关掉上一个，避免叠加。
        if window != nil { self.onClose = nil; window?.close(); window = nil }

        let root = content()
            .environment(\.playerDismiss, { [weak self] in self?.window?.close() })
            .frame(minWidth: 480, minHeight: 270)

        let hosting = NSHostingController(rootView: root)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.contentViewController = hosting
        win.title = title
        win.tabbingMode = .disallowed
        win.isReleasedWhenClosed = false
        win.center()
        win.delegate = self

        self.window = win
        self.onClose = onClose

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let cb = onClose
        onClose = nil
        window = nil
        cb?()
    }
}
#endif

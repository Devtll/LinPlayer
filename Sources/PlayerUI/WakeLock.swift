import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

/// 播放期间阻止屏幕 / 系统休眠；暂停或退出时释放。
@MainActor
final class WakeLock {
    #if os(macOS)
    private var token: NSObjectProtocol?
    #endif

    func enable() {
        #if os(macOS)
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "Video playback"
        )
        #else
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
    }

    func disable() {
        #if os(macOS)
        if let token {
            ProcessInfo.processInfo.endActivity(token)
            self.token = nil
        }
        #else
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }

    deinit {
        #if os(macOS)
        if let token { ProcessInfo.processInfo.endActivity(token) }
        #endif
    }
}

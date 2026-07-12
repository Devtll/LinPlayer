import SwiftUI

/// 自定义关闭动作：当播放器被放进独立窗口（macOS）时，关闭按钮 / Esc 走此动作关闭窗口，
/// 而非 SwiftUI 的 `dismiss`（对手动创建的 NSWindow 无效）。未设置时回退到 `dismiss`。
public struct PlayerDismissKey: EnvironmentKey {
    public static let defaultValue: (() -> Void)? = nil
}

public extension EnvironmentValues {
    var playerDismiss: (() -> Void)? {
        get { self[PlayerDismissKey.self] }
        set { self[PlayerDismissKey.self] = newValue }
    }
}

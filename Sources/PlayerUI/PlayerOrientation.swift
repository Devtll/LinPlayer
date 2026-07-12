#if os(iOS)
import UIKit

/// iOS 播放页的横屏控制。
/// `lockLandscape` 标志由 App 的 UIApplicationDelegate 在
/// `supportedInterfaceOrientationsFor` 中读取，从而把朝向锁在横屏。
public enum PlayerOrientation {
    public static var lockLandscape = false

    /// 进入播放页：锁定并旋转到横屏。
    public static func enterLandscape() {
        lockLandscape = true
        apply(.landscapeRight)
    }

    /// 退出播放页：解锁并回到竖屏。
    public static func exitLandscape() {
        lockLandscape = false
        apply(.portrait)
    }

    private static func apply(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}
#endif

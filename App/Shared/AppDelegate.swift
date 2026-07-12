#if os(iOS)
import UIKit
import PlayerUI

/// 让系统朝向跟随播放页的横屏锁。
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        if PlayerOrientation.lockLandscape { return .landscape }
        // 非播放态：iPhone 锁竖屏（退出播放即强制转回竖屏），iPad 保持自由旋转。
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }
}
#endif

#if os(iOS)
import UIKit

/// 隐藏系统返回按钮（navigationBarBackButtonHidden）会默认禁用左边缘侧滑返回手势。
/// 这里把交互式 pop 手势重新接管，恢复"从最左边缘右滑返回"。
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
#endif

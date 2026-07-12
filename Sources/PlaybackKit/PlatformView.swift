#if canImport(UIKit)
import UIKit
/// 跨平台视图别名：iOS 为 UIView，macOS 为 NSView。
public typealias PlatformView = UIView
#elseif canImport(AppKit)
import AppKit
public typealias PlatformView = NSView
#endif

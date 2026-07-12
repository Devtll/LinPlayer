#if os(iOS)
import Foundation
import Observation
import UIKit
import Network

/// 播放器顶部状态栏信息：时间、电量、网速、网络类型。每秒刷新。
@MainActor
@Observable
final class PlayerStatus {
    var time = ""
    var batteryPercent = ""
    var speedText = ""
    var isWifi = true

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastBytes: UInt64 = 0
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private let formatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    func start() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.isWifi = path.usesInterfaceType(.wifi) }
        }
        pathMonitor.start(queue: .global(qos: .utility))
        lastBytes = Self.totalReceivedBytes()
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        pathMonitor.cancel()
    }

    private func update() {
        time = formatter.string(from: Date())

        let level = UIDevice.current.batteryLevel
        batteryPercent = level < 0 ? "" : "\(Int((level * 100).rounded()))%"

        let now = Self.totalReceivedBytes()
        let delta = now >= lastBytes ? now - lastBytes : 0
        lastBytes = now
        speedText = Self.formatSpeed(delta)
    }

    private static func formatSpeed(_ bytesPerSec: UInt64) -> String {
        let b = Double(bytesPerSec)
        if b >= 1_048_576 { return String(format: "%.1f MB/s", b / 1_048_576) }
        return String(format: "%.0f KB/s", b / 1024)
    }

    /// 累计 Wi‑Fi + 蜂窝接口接收字节数。
    private static func totalReceivedBytes() -> UInt64 {
        var total: UInt64 = 0
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return 0 }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            if let addr = cur.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK) {
                let name = String(cString: cur.pointee.ifa_name)
                if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                    if let data = cur.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                        total += UInt64(data.pointee.ifi_ibytes)
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        freeifaddrs(ifaddr)
        return total
    }
}
#endif

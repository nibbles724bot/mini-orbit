import Observation
import UIKit

/// 地圖繪製的精細程度。只影響畫面，不影響定位、轉彎提示與語音。
enum MapDetail {
    case full
    /// 低電量：改用平面地圖並取消視角動畫。
    case reduced
    /// 過熱：再降低地圖更新頻率。
    case minimal

    init(thermalState: ProcessInfo.ThermalState, isLowPowerMode: Bool, batteryLevel: Float, isCharging: Bool) {
        // 電量為負值代表無法讀取。
        let isBatteryLow = !isCharging && (0...0.2).contains(batteryLevel)
        if thermalState == .serious || thermalState == .critical {
            self = .minimal
        } else if isLowPowerMode || isBatteryLow {
            self = .reduced
        } else {
            self = .full
        }
    }

    /// 兩次地圖更新的最短間隔。
    var updateInterval: TimeInterval { self == .minimal ? 2 : 0 }

    var notice: String? {
        switch self {
        case .full: nil
        case .reduced: "省電中，已簡化地圖"
        case .minimal: "手機過熱，已簡化地圖"
        }
    }
}

@MainActor
@Observable
final class PowerMonitor {
    static let shared = PowerMonitor()

    private(set) var detail = MapDetail.full

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification,
        ]
        for name in names {
            // 與 App 同生命週期，不需要移除。
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    private func refresh() {
        let device = UIDevice.current
        let updated = MapDetail(
            thermalState: ProcessInfo.processInfo.thermalState,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            batteryLevel: device.batteryLevel,
            isCharging: device.batteryState == .charging || device.batteryState == .full
        )
        if updated != detail { detail = updated }
    }
}

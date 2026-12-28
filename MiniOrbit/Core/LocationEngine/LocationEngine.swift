import CoreLocation
import Observation

/// 定位權限與即時位置。模擬行駛時 `current` 改由軌跡提供。
@MainActor
@Observable
final class LocationEngine: NSObject {
    enum Access {
        case undecided, denied, granted
    }

    private(set) var access = Access.undecided
    private(set) var current: CLLocation?

    /// 直接回呼而不經由畫面更新，背景導航時才不會中斷。
    @ObservationIgnored var onUpdate: ((CLLocation) -> Void)?

    @ObservationIgnored private(set) var isSimulating = false
    @ObservationIgnored private var live: CLLocation?
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        setPrecision(navigating: false)
        manager.activityType = .automotiveNavigation
        // 系統自動暫停後不會自行恢復，位置會停在舊的地方。
        manager.pausesLocationUpdatesAutomatically = false
        // 設定 delegate 後系統會立即回報目前的權限狀態。
        manager.delegate = self
    }

    func requestAccess() {
        manager.requestWhenInUseAuthorization()
    }

    /// 真實位置；模擬行駛時與 `current` 不同。
    var liveLocation: CLLocation? { isSimulating ? live : current }

    /// 導航期間在背景持續定位，結束後立即關閉以節省電力。
    func setNavigating(_ navigating: Bool) {
        setPrecision(navigating: navigating)
        // 只給「大概位置」時誤差達數公里，無法導航，因此請求暫時使用精確位置。
        if navigating, access == .granted, manager.accuracyAuthorization == .reducedAccuracy {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Navigation")
        }
        manager.allowsBackgroundLocationUpdates = navigating
        manager.showsBackgroundLocationIndicator = navigating
    }

    /// 導航時不設距離門檻，停車後時速才會歸零；平時降低精度以省電。
    private func setPrecision(navigating: Bool) {
        manager.desiredAccuracy = navigating ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = navigating ? kCLDistanceFilterNone : 5
    }

    func beginSimulation() {
        isSimulating = true
    }

    func endSimulation() {
        guard isSimulating else { return }
        isSimulating = false
        current = live
    }

    func simulate(_ sample: SimulatedTrack.Sample) {
        guard isSimulating else { return }
        publish(CLLocation(
            coordinate: sample.coordinate,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: -1,
            course: sample.course,
            speed: sample.speed,
            timestamp: .now
        ))
    }

    private func receive(_ location: CLLocation) {
        live = location
        if !isSimulating { publish(location) }
    }

    func publish(_ location: CLLocation) {
        current = location
        onUpdate?(location)
    }

    private func update(status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined:
            access = .undecided
        case .authorizedWhenInUse, .authorizedAlways:
            access = .granted
            manager.startUpdatingLocation()
        default:
            access = .denied
            live = nil
            if !isSimulating { current = nil }
            manager.stopUpdatingLocation()
        }
    }
}

extension LocationEngine: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.update(status: status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // 負的 horizontalAccuracy 代表座標無效。
        guard let latest = locations.last(where: { $0.horizontalAccuracy >= 0 }) else { return }
        Task { @MainActor in self.receive(latest) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 暫時收不到訊號時系統會繼續嘗試；權限被拒則由授權回呼處理。
    }
}

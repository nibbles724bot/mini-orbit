import CoreLocation
import Observation

/// 定位權限與即時位置。Phase 2 的導航引擎會以這裡的 `current` 為輸入。
@MainActor
@Observable
final class LocationEngine: NSObject {
    enum Access {
        case undecided, denied, granted
    }

    private(set) var access = Access.undecided
    private(set) var current: CLLocation?

    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        // 設定 delegate 後系統會立即回報目前的權限狀態。
        manager.delegate = self
    }

    func requestAccess() {
        manager.requestWhenInUseAuthorization()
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
            current = nil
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
        Task { @MainActor in self.current = latest }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 暫時收不到訊號時系統會繼續嘗試；權限被拒則由授權回呼處理。
    }
}

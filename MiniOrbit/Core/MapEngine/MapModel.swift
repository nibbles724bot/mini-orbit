import MapKit
import Observation

/// 地圖的單一狀態來源。介面只改這裡，由 MapCanvas 套用到 MKMapView。
@MainActor
@Observable
final class MapModel {
    struct FocusRequest: Equatable {
        let id = UUID()
        let coordinates: [CLLocationCoordinate2D]

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    var dimension = MapDimension.flat
    var tracking = MapTracking.none
    var selection: Place?
    private(set) var places: [Place] = []
    private(set) var focus: FocusRequest?

    /// 目前可見範圍，搜尋時用來優先顯示附近結果。不驅動畫面更新。
    @ObservationIgnored var visibleRegion: MKCoordinateRegion?

    enum CameraCommand {
        /// 小於 1 拉近，大於 1 拉遠。
        case zoom(Double)
        /// 如同手指拖曳地圖的位移（點）。
        case drag(CGSize)
    }

    /// 由 MapCanvas 設定。車機的按鈕與平移是連續動作，直接執行才不會被畫面更新合併掉。
    @ObservationIgnored var camera: ((CameraCommand) -> Void)?

    func beginDriving() {
        dimension = .tilted
        tracking = .heading
    }

    func endDriving(hasLocation: Bool) {
        dimension = .flat
        tracking = hasLocation ? .follow : .none
    }

    func show(_ newPlaces: [Place]) {
        places = newPlaces
        selection = newPlaces.count == 1 ? newPlaces.first : nil
        fit(newPlaces.map(\.coordinate))
    }

    func select(_ place: Place) {
        fit([place.coordinate])
        selection = place
    }

    func fit(_ coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else { return }
        tracking = .none
        focus = FocusRequest(coordinates: coordinates)
    }

    func clearPlaces() {
        places = []
        selection = nil
    }
}

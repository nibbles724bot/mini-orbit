import SwiftUI

/// 車機底圖。CarPlay 規定這一層只能畫地圖，按鈕與文字都由 CPMapTemplate 提供。
struct CarPlayMapView: View {
    let map: MapModel
    let navigation: NavigationSession
    let location: LocationEngine

    var body: some View {
        MapCanvas(
            model: map,
            layout: .car,
            dimension: map.dimension,
            tracking: map.tracking,
            places: map.places,
            selection: map.selection,
            focus: map.focus,
            routes: navigation.routes,
            selectedRouteID: navigation.selectedRouteID,
            vehicle: navigation.isDriving ? location.current : nil
        )
        .ignoresSafeArea()
    }
}

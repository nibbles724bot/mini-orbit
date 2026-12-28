import SwiftUI

/// 車機底圖。CarPlay 規定這一層只能畫地圖，按鈕與文字都由 CPMapTemplate 提供。
struct CarPlayMapView: View {
    let map: MapModel
    let navigation: NavigationSession
    let location: LocationEngine

    private var settings: AppSettings { .shared }

    var body: some View {
        GeometryReader { proxy in
            MapCanvas(
                model: map,
                layout: settings.usesRoundCarDisplay ? .roundCar(size: proxy.size) : .car,
                theme: settings.theme,
                dimension: map.dimension,
                tracking: map.tracking,
                places: map.places,
                selection: map.selection,
                focus: map.focus,
                routes: navigation.routes,
                selectedRouteID: navigation.selectedRouteID,
                vehicle: navigation.isDriving ? location.current : nil
            )
            .onChange(of: proxy.size, initial: true) { _, size in
                guard size.width > 0, size.height > 0 else { return }
                settings.carDisplay = "\(Int(size.width)) × \(Int(size.height))"
            }
        }
        .ignoresSafeArea()
    }
}

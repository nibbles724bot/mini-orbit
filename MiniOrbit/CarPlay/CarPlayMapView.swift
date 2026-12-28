import SwiftUI

/// 車機底圖。CarPlay 的按鈕與導航文字都由 CPMapTemplate 提供；
/// 範本沒有速限欄位，因此畫在底圖上，放在安全區域內避開系統面板。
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
                detail: PowerMonitor.shared.detail,
                showsTraffic: settings.showsTraffic,
                dimension: map.dimension,
                tracking: map.tracking,
                places: navigation.destination.map { [$0] } ?? [],
                selection: nil,
                focus: map.focus,
                routes: navigation.routes,
                selectedRouteID: navigation.selectedRouteID,
                arrowPosition: navigation.arrowPosition,
                signals: navigation.road.signals,
                cameras: navigation.road.cameras,
                vehicle: navigation.isDriving ? navigation.vehicle : nil
            )
            .onChange(of: proxy.size, initial: true) { _, size in
                guard size.width > 0, size.height > 0 else { return }
                settings.carDisplay = "\(Int(size.width)) × \(Int(size.height))"
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottomLeading) {
            if navigation.isActive {
                RoadInfoView(road: navigation.road, speed: navigation.isCoasting ? nil : location.current?.speed, allowsLevelChoice: false)
                    .padding(settings.usesRoundCarDisplay ? 48 : 8)
            }
        }
    }
}

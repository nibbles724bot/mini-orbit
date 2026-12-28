import SwiftUI
import UIKit

struct MapScreen: View {
    let map: MapModel
    let location: LocationEngine
    let search: SearchModel
    @Binding var appearance: Appearance

    @State private var showsLocationHelp = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            MapCanvas(
                model: map,
                dimension: map.dimension,
                tracking: map.tracking,
                places: map.places,
                selection: map.selection,
                focus: map.focus
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                SearchPanel(search: search, map: map)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    MapControls(map: map, appearance: $appearance, locate: locate)
                }
                if let place = map.selection {
                    PlaceCard(place: place, origin: location.current) { map.selection = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(16)
            .animation(.snappy, value: map.selection)
        }
        .onAppear {
            if location.access == .undecided { location.requestAccess() }
        }
        .onChange(of: location.current != nil) { _, hasLocation in
            // 首次定位成功時移到目前位置，但不打斷正在看搜尋結果的人。
            if hasLocation, map.places.isEmpty { map.tracking = .follow }
        }
        .alert("無法取得位置", isPresented: $showsLocationHelp) {
            Button("前往設定") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("請在「設定」中允許 Mini Orbit 使用你的位置。")
        }
    }

    private func locate() {
        switch location.access {
        case .undecided: location.requestAccess()
        case .denied: showsLocationHelp = true
        case .granted: map.tracking = map.tracking.next
        }
    }
}

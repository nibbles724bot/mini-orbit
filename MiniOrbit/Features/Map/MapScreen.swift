import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MapScreen: View {
    let map: MapModel
    let location: LocationEngine
    let search: SearchModel
    let navigation: NavigationSession
    let favorites: FavoritesStore
    @Binding var appearance: Appearance

    @State private var showsLocationHelp = false
    @State private var showsGPXImporter = false
    @State private var showsSettings = false
    @State private var showsGPXError = false
    @Environment(\.openURL) private var openURL

    /// 部分 App 匯出的 GPX 只標示為 XML。
    private static let gpxTypes = [UTType(filenameExtension: "gpx"), .xml].compactMap { $0 }

    private var isDriving: Bool { navigation.isDriving }

    var body: some View {
        ZStack {
            MapCanvas(
                model: map,
                layout: .phone,
                theme: AppSettings.shared.theme,
                dimension: map.dimension,
                tracking: map.tracking,
                places: map.places,
                selection: map.selection,
                focus: map.focus,
                routes: navigation.routes,
                selectedRouteID: navigation.selectedRouteID,
                vehicle: isDriving ? location.current : nil
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                topPanel
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    MapControls(
                        map: map,
                        importGPX: navigation.phase == .idle ? { showsGPXImporter = true } : nil,
                        openSettings: { showsSettings = true },
                        locate: locate
                    )
                }
                bottomPanel
            }
            .padding(16)
            .animation(.snappy, value: map.selection)
            .animation(.snappy, value: navigation.phase)
        }
        .onAppear {
            if location.access == .undecided { location.requestAccess() }
        }
        .onChange(of: location.current != nil) { _, hasLocation in
            // 首次定位成功時移到目前位置，但不打斷正在看搜尋結果或路線的人。
            if hasLocation, map.places.isEmpty, navigation.phase == .idle { map.tracking = .follow }
        }
        .onChange(of: navigation.phase) { _, phase in phaseChanged(to: phase) }
        .onChange(of: isDriving) { _, driving in
            UIApplication.shared.isIdleTimerDisabled = driving
            if driving {
                map.beginDriving()
            } else {
                map.endDriving(hasLocation: location.current != nil)
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsScreen(settings: .shared, favorites: favorites, appearance: $appearance)
                .preferredColorScheme(appearance.colorScheme)
        }
        .fileImporter(isPresented: $showsGPXImporter, allowedContentTypes: Self.gpxTypes) { result in
            if case .success(let url) = result { replayGPX(at: url) }
        }
        .alert("無法讀取 GPX", isPresented: $showsGPXError) {
            Button("好") {}
        } message: {
            Text("檔案需要包含至少兩個不同位置的軌跡點。")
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

    @ViewBuilder
    private var topPanel: some View {
        if navigation.phase == .idle {
            SearchPanel(search: search, map: map, favorites: favorites) { route in
                navigation.plan(using: route.plan, to: route.destination.place)
            }
        } else if navigation.isActive, let guidance = navigation.guidance {
            ManeuverBanner(guidance: guidance)
        }
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if isDriving {
            TripPanel(navigation: navigation, fields: AppSettings.shared.tripFields, speed: location.current?.speed)
        } else if navigation.phase != .idle {
            RoutePreviewPanel(navigation: navigation, favorites: favorites)
        } else if let place = map.selection {
            PlaceCard(
                place: place,
                origin: location.current,
                isFavorite: favorites.isSaved(place),
                toggleFavorite: { favorites.toggle(place) },
                plan: { navigation.plan(to: place) },
                close: { map.selection = nil }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func phaseChanged(to phase: NavigationSession.Phase) {
        if phase == .preview {
            map.fit(navigation.routes.flatMap(\.geometry.coordinates))
        }
    }

    private func replayGPX(at url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let points = try? GPXParser.parse(data),
              let track = SimulatedTrack(points: points) else {
            showsGPXError = true
            return
        }
        map.clearPlaces()
        navigation.replay(track)
    }

    private func locate() {
        if isDriving {
            map.tracking = map.tracking == .heading ? .follow : .heading
            return
        }
        switch location.access {
        case .undecided: location.requestAccess()
        case .denied: showsLocationHelp = true
        case .granted: map.tracking = map.tracking.next
        }
    }
}

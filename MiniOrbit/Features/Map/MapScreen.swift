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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    /// 部分 App 匯出的 GPX 只標示為 XML。
    private static let gpxTypes = [UTType(filenameExtension: "gpx"), .xml].compactMap { $0 }

    /// iPad 與橫向時不讓面板橫跨整個地圖。
    private static let panelWidth: CGFloat = 520

    private var isDriving: Bool { navigation.isDriving }

    var body: some View {
        ZStack {
            MapCanvas(
                model: map,
                layout: verticalSizeClass == .compact ? .phoneLandscape : .phone,
                theme: AppSettings.shared.theme,
                detail: PowerMonitor.shared.detail,
                showsTraffic: AppSettings.shared.showsTraffic,
                dimension: map.dimension,
                tracking: map.tracking,
                places: navigation.destination.map { [$0] } ?? map.places,
                selection: navigation.phase == .idle ? map.selection : nil,
                focus: map.focus,
                routes: navigation.routes,
                selectedRouteID: navigation.selectedRouteID,
                arrowPosition: navigation.arrowPosition,
                signals: navigation.road.signals,
                cameras: navigation.road.cameras,
                vehicle: isDriving ? navigation.vehicle : nil
            )
            .ignoresSafeArea()

            Group {
                if verticalSizeClass == .compact {
                    // 橫放時高度不足以上下堆疊，面板靠左、按鈕靠右。
                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(spacing: 8) {
                            topPanel
                            Spacer(minLength: 0)
                            bottomPanel
                        }
                        .frame(maxWidth: 400)
                        roadInfo
                        Spacer(minLength: 0)
                        controls
                    }
                } else {
                    VStack(spacing: 12) {
                        topPanel.frame(maxWidth: Self.panelWidth)
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom) {
                            roadInfo
                            Spacer()
                            controls
                        }
                        bottomPanel.frame(maxWidth: Self.panelWidth)
                    }
                }
            }
            .padding(verticalSizeClass == .compact ? 8 : 16)
            .animation(reduceMotion ? nil : .snappy, value: map.selection)
            .animation(reduceMotion ? nil : .snappy, value: navigation.phase)
        }
        // 在這裡設定，切換主題時按鈕才會一起變色。
        .tint(Theme.accent)
        .onAppear {
            if location.access == .undecided { location.requestAccess() }
            // 可能先由 CarPlay 啟動，手機畫面出現時已經定位或正在導航。
            if isDriving {
                drivingChanged(to: true)
            } else if navigation.phase == .idle {
                if location.current != nil, map.places.isEmpty { map.tracking = .follow }
            } else {
                phaseChanged(to: navigation.phase)
            }
        }
        .onChange(of: location.current != nil) { _, hasLocation in
            // 首次定位成功時移到目前位置，但不打斷正在看搜尋結果或路線的人。
            if hasLocation, map.places.isEmpty, navigation.phase == .idle { map.tracking = .follow }
        }
        .onChange(of: navigation.phase) { _, phase in phaseChanged(to: phase) }
        .onChange(of: isDriving) { _, driving in drivingChanged(to: driving) }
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
    private var roadInfo: some View {
        if navigation.isActive {
            RoadInfoView(road: navigation.road, speed: navigation.isCoasting ? nil : location.current?.speed)
        }
    }

    private var controls: some View {
        MapControls(
            map: map,
            importGPX: navigation.phase == .idle ? { showsGPXImporter = true } : nil,
            openSettings: { showsSettings = true },
            locate: locate
        )
    }

    @ViewBuilder
    private var topPanel: some View {
        if navigation.phase == .idle {
            SearchPanel(search: search, map: map, favorites: favorites) { route in
                navigation.plan(using: route.plan, to: route.destination.place)
            }
        } else if navigation.isActive, let guidance = navigation.guidance {
            ManeuverBanner(
                guidance: guidance,
                lanes: navigation.laneHint,
                signalNumber: navigation.signalNumber
            ) { navigation.repeatInstruction() }
        }
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if isDriving {
            TripPanel(navigation: navigation, fields: AppSettings.shared.tripFields, location: location.current)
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
        } else if map.places.count > 1 {
            ResultsPanel(places: map.places, origin: location.current) { map.select($0) }
        }
    }

    private func drivingChanged(to driving: Bool) {
        UIApplication.shared.isIdleTimerDisabled = driving
        if driving {
            map.beginDriving()
        } else {
            map.endDriving(hasLocation: location.current != nil)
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
        guard let data = try? Data(contentsOf: url) else {
            showsGPXError = true
            return
        }
        Task {
            // 長途軌跡可能有數十 MB，解析時不能卡住畫面。
            let track = await Task.detached {
                (try? GPXParser.parse(data)).flatMap(SimulatedTrack.init(points:))
            }.value
            guard let track else {
                showsGPXError = true
                return
            }
            guard navigation.phase == .idle else { return }
            map.clearPlaces()
            navigation.replay(track)
        }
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

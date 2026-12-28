/// 手機與 CarPlay 場景共用的服務。CarPlay 場景由系統建立，無法由 App 傳入相依物件。
@MainActor
final class AppServices {
    static let shared = AppServices()

    let location: LocationEngine
    let navigation: NavigationSession
    let favorites = FavoritesStore(defaults: .standard)

    private init() {
        location = LocationEngine()
        let settings = AppSettings.shared
        let road = RoadGuide(provider: OverpassClient(), cameras: SpeedCameraStore())
        road.warnsOfCameras = { settings.warnsOfCameras }
        road.isEnabled = { settings.showsRoadData }
        road.warnsOfSpeeding = { settings.warnsOfSpeeding }
        navigation = NavigationSession(
            location: location,
            router: RoutingEngine {
                RouteOptions(avoidsTolls: settings.avoidsTolls, avoidsHighways: settings.avoidsHighways)
            },
            voice: VoiceGuide(),
            road: road
        )
        navigation.isMuted = settings.isMuted
        navigation.onMuteChange = { settings.isMuted = $0 }
        navigation.onStart = { [favorites] in favorites.addRecent($0) }
    }
}

/// 手機與 CarPlay 場景共用的服務。CarPlay 場景由系統建立，無法由 App 傳入相依物件。
@MainActor
final class AppServices {
    static let shared = AppServices()

    let location: LocationEngine
    let navigation: NavigationSession
    let favorites = FavoritesStore(defaults: .standard)

    private init() {
        location = LocationEngine()
        navigation = NavigationSession(location: location, router: RoutingEngine(), voice: VoiceGuide())
    }
}

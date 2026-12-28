import SwiftUI

@main
struct MiniOrbitApp: App {
    @State private var map = MapModel()
    @State private var location: LocationEngine
    @State private var search = SearchModel()
    @State private var navigation: NavigationSession
    @AppStorage("appearance") private var appearance = Appearance.system

    init() {
        let location = LocationEngine()
        _location = State(initialValue: location)
        _navigation = State(initialValue: NavigationSession(
            location: location,
            router: RoutingEngine(),
            voice: VoiceGuide()
        ))
    }

    var body: some Scene {
        WindowGroup {
            MapScreen(
                map: map,
                location: location,
                search: search,
                navigation: navigation,
                appearance: $appearance
            )
            .tint(Theme.accent)
            .preferredColorScheme(appearance.colorScheme)
        }
    }
}

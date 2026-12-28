import SwiftUI

@main
struct MiniOrbitApp: App {
    @State private var map = MapModel()
    @State private var location = LocationEngine()
    @State private var search = SearchModel()
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            MapScreen(map: map, location: location, search: search, appearance: $appearance)
                .tint(Theme.accent)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

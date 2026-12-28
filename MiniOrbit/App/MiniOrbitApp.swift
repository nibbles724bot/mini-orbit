import SwiftUI

@main
struct MiniOrbitApp: App {
    @State private var map = MapModel()
    @State private var search = SearchModel()
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            MapScreen(
                map: map,
                location: AppServices.shared.location,
                search: search,
                navigation: AppServices.shared.navigation,
                favorites: AppServices.shared.favorites,
                appearance: $appearance
            )
            .tint(Theme.accent)
            .preferredColorScheme(appearance.colorScheme)
        }
    }
}

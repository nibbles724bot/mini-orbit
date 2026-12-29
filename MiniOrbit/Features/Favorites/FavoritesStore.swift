import CoreLocation
import Observation

struct SavedPlace: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let address: String
    let latitude: Double
    let longitude: Double

    init(_ place: Place) {
        id = UUID()
        name = place.name
        address = place.address
        latitude = place.coordinate.latitude
        longitude = place.coordinate.longitude
    }

    var place: Place {
        Place(
            name: name,
            address: address,
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        )
    }
}

/// 儲存完整路線，之後能照同一條路走，而不是由 MapKit 重新決定。
struct SavedRoute: Codable, Identifiable, Equatable {
    struct Step: Codable, Equatable {
        let instruction: String
        let position: Double
    }

    let id: UUID
    var name: String
    let destination: SavedPlace
    let routeName: String
    let travelTime: TimeInterval
    let hasTolls: Bool
    let latitudes: [Double]
    let longitudes: [Double]
    let steps: [Step]

    init(_ route: RoutePlan, to place: Place) {
        id = UUID()
        name = route.name.isEmpty ? place.name : "\(place.name)（\(route.name)）"
        destination = SavedPlace(place)
        routeName = route.name
        travelTime = route.travelTime
        hasTolls = route.hasTolls
        latitudes = route.geometry.coordinates.map(\.latitude)
        longitudes = route.geometry.coordinates.map(\.longitude)
        steps = route.steps.map { Step(instruction: $0.instruction, position: $0.position) }
    }

    var plan: RoutePlan {
        let geometry = RouteGeometry(coordinates: zip(latitudes, longitudes).map {
            CLLocationCoordinate2D(latitude: $0, longitude: $1)
        })
        return RoutePlan(
            name: routeName,
            travelTime: travelTime,
            hasTolls: hasTolls,
            geometry: geometry,
            steps: steps.map {
                RouteStep(
                    instruction: InstructionText.cleaned($0.instruction),
                    position: $0.position,
                    turn: Turn(geometry: geometry, at: $0.position, instruction: $0.instruction)
                )
            }
        )
    }
}

/// 只存在這支手機上。
@MainActor
@Observable
final class FavoritesStore {
    private(set) var places: [SavedPlace] {
        didSet { save(places, as: Key.places) }
    }
    private(set) var routes: [SavedRoute] {
        didSet { save(routes, as: Key.routes) }
    }

    /// 最近導航過的目的地，新的在前。
    private(set) var recents: [SavedPlace] {
        didSet { save(recents, as: Key.recents) }
    }
    var isEmpty: Bool { places.isEmpty && routes.isEmpty && recents.isEmpty }
    /// 已收藏的不重複列出。
    var unsavedRecents: [SavedPlace] { recents.filter { !isSaved($0.place) } }

    @ObservationIgnored private let defaults: UserDefaults
    private static let maxRecents = 10

    private enum Key {
        static let places = "favoritePlaces"
        static let routes = "favoriteRoutes"
        static let recents = "recentPlaces"
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        places = Self.load(Key.places, from: defaults)
        routes = Self.load(Key.routes, from: defaults)
        recents = Self.load(Key.recents, from: defaults)
    }

    func addRecent(_ place: Place) {
        let others = recents.filter { !Self.isSame($0, place) }
        recents = Array(([SavedPlace(place)] + others).prefix(Self.maxRecents))
    }

    func clearRecents() {
        recents = []
    }

    func isSaved(_ place: Place) -> Bool {
        places.contains { Self.isSame($0, place) }
    }

    func toggle(_ place: Place) {
        if isSaved(place) {
            places.removeAll { Self.isSame($0, place) }
        } else {
            places.append(SavedPlace(place))
        }
    }

    func add(_ route: RoutePlan, to place: Place) {
        guard !isSaved(route) else { return }
        routes.append(SavedRoute(route, to: place))
    }

    /// 同一條路重新規劃後 ID 會不同，因此比較路徑本身。
    func isSaved(_ route: RoutePlan) -> Bool {
        let coordinates = route.geometry.coordinates
        return routes.contains { saved in
            saved.latitudes.count == coordinates.count
                && zip(saved.latitudes, coordinates).allSatisfy { $0 == $1.latitude }
                && zip(saved.longitudes, coordinates).allSatisfy { $0 == $1.longitude }
        }
    }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let index = places.firstIndex(where: { $0.id == id }) { places[index].name = name }
        if let index = routes.firstIndex(where: { $0.id == id }) { routes[index].name = name }
    }

    func removePlaces(at offsets: IndexSet) {
        places = places.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    func removeRoutes(at offsets: IndexSet) {
        routes = routes.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    /// 使用者可能改過名稱，因此以位置判斷。
    private static func isSame(_ saved: SavedPlace, _ place: Place) -> Bool {
        saved.place.coordinate.distance(to: place.coordinate) < 15
    }

    private static func load<Item: Decodable>(_ key: String, from defaults: UserDefaults) -> [Item] {
        guard let data = defaults.data(forKey: key) else { return [] }
        if let items = try? JSONDecoder().decode([Item].self, from: data) { return items }
        // 讀不出來時另存一份，否則下次儲存會把原資料蓋掉。
        defaults.set(data, forKey: "\(key).unreadable")
        return []
    }

    private func save<Item: Encodable>(_ items: [Item], as key: String) {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
    }
}

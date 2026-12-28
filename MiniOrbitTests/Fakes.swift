import CoreLocation
@testable import MiniOrbit

@MainActor
final class FakeRouter: RouteProviding {
    var results: [[RoutePlan]]
    private(set) var origins: [CLLocationCoordinate2D] = []

    init(_ results: [[RoutePlan]]) { self.results = results }

    func routes(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async throws -> [RoutePlan] {
        origins.append(origin)
        return results.isEmpty ? [] : results.removeFirst()
    }
}

/// 永遠不回應，直到被取消。
@MainActor
final class StalledRouter: RouteProviding {
    var first: [RoutePlan]?

    init(first: [RoutePlan]) { self.first = first }

    func routes(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async throws -> [RoutePlan] {
        if let first {
            self.first = nil
            return first
        }
        try await Task.sleep(for: .seconds(3600))
        return []
    }
}

@MainActor
final class FakeVoice: SpeechOutput {
    private(set) var spoken: [String] = []
    func speak(_ text: String, interrupting: Bool) { spoken.append(text) }
    func stop() {}
}

@MainActor
struct FakeCameras: SpeedCameraProviding {
    let items: [SpeedCamera]
    func cameras() async -> [SpeedCamera]? { items }
}

@MainActor
struct FixedRoads: RoadDataProviding {
    let result: RoadNetwork
    func network(along path: [CLLocationCoordinate2D]) async throws -> RoadNetwork { result }
}

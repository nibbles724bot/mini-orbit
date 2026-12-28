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

@MainActor
final class FakeVoice: SpeechOutput {
    private(set) var spoken: [String] = []
    func speak(_ text: String) { spoken.append(text) }
    func stop() {}
}

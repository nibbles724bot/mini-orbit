import MapKit

@MainActor
protocol RouteProviding {
    /// 建議路線排在最前面。
    func routes(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async throws -> [RoutePlan]
}

struct RoutingEngine: RouteProviding {
    func routes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async throws -> [RoutePlan] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        return try await MKDirections(request: request).calculate().routes.map(RoutePlan.init(route:))
    }
}

extension RoutePlan {
    init(route: MKRoute) {
        // 由各步驟的折線接成整條路線，步驟里程才會與幾何完全一致。
        var coordinates: [CLLocationCoordinate2D] = []
        var starts: [(instruction: String, index: Int)] = []
        for step in route.steps {
            starts.append((step.instructions, max(coordinates.count - 1, 0)))
            coordinates += step.polyline.coordinates
        }
        if coordinates.count < 2 { coordinates = route.polyline.coordinates }

        let geometry = RouteGeometry(coordinates: coordinates)
        self.init(
            name: route.name,
            travelTime: route.expectedTravelTime,
            hasTolls: route.hasTolls,
            geometry: geometry,
            steps: starts.compactMap { instruction, index in
                guard !instruction.isEmpty else { return nil }
                let start = RouteGeometry(coordinates: Array(coordinates.prefix(index + 1))).length
                return RouteStep(
                    instruction: instruction,
                    start: start,
                    turn: Turn(angle: geometry.turnAngle(at: start))
                )
            }
        )
    }
}

extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var result = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: pointCount)
        getCoordinates(&result, range: NSRange(location: 0, length: pointCount))
        return result
    }
}

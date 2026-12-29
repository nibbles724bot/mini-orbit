import MapKit

@MainActor
protocol RouteProviding {
    /// 建議路線排在最前面。
    func routes(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async throws -> [RoutePlan]
}

struct RouteOptions {
    var avoidsTolls = false
    var avoidsHighways = false
}

struct RoutingEngine: RouteProviding {
    /// 每次規劃時讀取，設定改變後重新規劃就會生效。
    var options: @MainActor () -> RouteOptions = { RouteOptions() }

    func routes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async throws -> [RoutePlan] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        let options = options()
        request.tollPreference = options.avoidsTolls ? .avoid : .any
        request.highwayPreference = options.avoidsHighways ? .avoid : .any
        return try await MKDirections(request: request).calculate().routes.map(RoutePlan.init(route:))
    }
}

extension RoutePlan {
    init(route: MKRoute) {
        // 由各步驟的折線接成整條路線，步驟里程才會與幾何完全一致。
        var coordinates: [CLLocationCoordinate2D] = []
        // MapKit 的指示是在該步驟的「終點」執行：先走完這一段，再依指示轉彎。
        var maneuvers: [(instruction: String, position: Double)] = []
        var length = 0.0
        for step in route.steps {
            for coordinate in step.polyline.coordinates {
                if let last = coordinates.last { length += last.distance(to: coordinate) }
                coordinates.append(coordinate)
            }
            maneuvers.append((InstructionText.cleaned(step.instructions), length))
        }
        if coordinates.count < 2 { coordinates = route.polyline.coordinates }

        let geometry = RouteGeometry(coordinates: coordinates)
        self.init(
            name: route.name,
            travelTime: route.expectedTravelTime,
            hasTolls: route.hasTolls,
            geometry: geometry,
            steps: maneuvers.compactMap { instruction, position in
                guard !instruction.isEmpty else { return nil }
                return RouteStep(
                    instruction: instruction,
                    position: position,
                    turn: Turn(geometry: geometry, at: position, instruction: instruction)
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

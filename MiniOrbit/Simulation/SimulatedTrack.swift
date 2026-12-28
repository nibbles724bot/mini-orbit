import CoreLocation

/// 帶時間的軌跡，可查詢任一秒的位置。
struct SimulatedTrack {
    struct Sample {
        let coordinate: CLLocationCoordinate2D
        let course: Double
        let speed: Double
    }

    let start: CLLocationCoordinate2D
    let end: CLLocationCoordinate2D
    let duration: TimeInterval
    private let coordinates: [CLLocationCoordinate2D]
    private let times: [TimeInterval]

    /// GPX 沒有時間資料時採用的速度（約 40 km/h）。
    static let defaultSpeed = 11.0

    init(route: RoutePlan) {
        let average = route.travelTime > 0 ? route.geometry.length / route.travelTime : Self.defaultSpeed
        self.init(coordinates: route.geometry.coordinates, speed: max(average, 5))
    }

    /// 時間不完整或倒退時改用固定速度。少於兩個不同位置則回傳 nil。
    init?(points: [GPXPoint]) {
        guard let first = points.first,
              points.contains(where: { $0.coordinate.distance(to: first.coordinate) > 0 }) else { return nil }
        let dates = points.compactMap(\.time)
        if dates.count == points.count, zip(dates, dates.dropFirst()).allSatisfy({ $0 <= $1 }), dates[0] < dates[dates.count - 1] {
            self.init(
                coordinates: points.map(\.coordinate),
                times: dates.map { $0.timeIntervalSince(dates[0]) }
            )
        } else {
            self.init(coordinates: points.map(\.coordinate), speed: Self.defaultSpeed)
        }
    }

    private init(coordinates: [CLLocationCoordinate2D], speed: Double) {
        var times: [TimeInterval] = [0]
        for (from, to) in zip(coordinates, coordinates.dropFirst()) {
            times.append(times[times.count - 1] + from.distance(to: to) / speed)
        }
        self.init(coordinates: coordinates, times: times)
    }

    private init(coordinates: [CLLocationCoordinate2D], times: [TimeInterval]) {
        self.coordinates = coordinates
        self.times = times
        start = coordinates.first ?? CLLocationCoordinate2D()
        end = coordinates.last ?? CLLocationCoordinate2D()
        duration = times.last ?? 0
    }

    func sample(at time: TimeInterval) -> Sample {
        guard coordinates.count > 1 else { return Sample(coordinate: start, course: -1, speed: 0) }
        let next = min(max(times.firstIndex(above: time), 1), times.count - 1)
        let from = coordinates[next - 1], to = coordinates[next]
        let span = times[next] - times[next - 1]
        let fraction = span > 0 ? min(max((time - times[next - 1]) / span, 0), 1) : 1
        let distance = from.distance(to: to)
        return Sample(
            coordinate: from.interpolated(to: to, fraction: fraction),
            // 停在原地時沒有方向，負值代表無效。
            course: distance > 0 ? from.bearing(to: to) : -1,
            speed: span > 0 ? distance / span : 0
        )
    }
}

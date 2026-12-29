import CoreLocation

/// 路線折線，所有位置都以「從起點沿路線走了幾公尺」表示。
struct RouteGeometry {
    struct Match {
        /// 沿路線的里程。
        let distance: Double
        /// 與路線的垂直距離。
        let offset: Double
    }

    let coordinates: [CLLocationCoordinate2D]
    /// 各座標的里程，遞增。
    private let cumulative: [Double]

    var length: Double { cumulative.last ?? 0 }

    init(coordinates: [CLLocationCoordinate2D]) {
        var kept: [CLLocationCoordinate2D] = []
        var cumulative: [Double] = []
        for coordinate in coordinates {
            guard let last = kept.last else {
                kept.append(coordinate)
                cumulative.append(0)
                continue
            }
            let step = last.distance(to: coordinate)
            guard step > 0 else { continue }
            kept.append(coordinate)
            cumulative.append((cumulative.last ?? 0) + step)
        }
        self.coordinates = kept
        self.cumulative = cumulative
    }

    func coordinate(at distance: Double) -> CLLocationCoordinate2D? {
        guard let first = coordinates.first, let last = coordinates.last else { return nil }
        if distance <= 0 { return first }
        guard distance < length, case let end = cumulative.firstIndex(above: distance), end < cumulative.count else { return last }
        let fraction = (distance - cumulative[end - 1]) / (cumulative[end] - cumulative[end - 1])
        return coordinates[end - 1].interpolated(to: coordinates[end], fraction: fraction)
    }

    func coordinates(between start: Double, and end: Double) -> [CLLocationCoordinate2D] {
        let first = cumulative.firstIndex(above: start)
        let last = cumulative.firstIndex(above: end.nextDown)
        return first < last ? Array(coordinates[first..<last]) : []
    }

    /// 找出里程落在 `range` 內、最接近 `point` 的位置。
    /// `progress` 讓重疊路段（例如原路折返）優先選擇接近目前里程的一段。
    func match(
        _ point: CLLocationCoordinate2D,
        in range: ClosedRange<Double>,
        near progress: Double
    ) -> Match? {
        var best: (match: Match, score: Double)?
        // 長途路線有上萬個點，每次定位只檢查範圍內的線段。
        let firstSegment = max(cumulative.firstIndex(above: range.lowerBound.nextDown), 1)
        for index in firstSegment..<max(coordinates.count, firstSegment) {
            let start = cumulative[index - 1], end = cumulative[index]
            guard start <= range.upperBound else { break }

            // 以 point 為原點的平面座標（公尺）。
            let a = point.offset(to: coordinates[index - 1])
            let b = point.offset(to: coordinates[index])
            let dx = b.x - a.x, dy = b.y - a.y
            let squared = dx * dx + dy * dy
            guard squared > 0 else { continue }
            let segment = end - start
            let lower = max(0, (range.lowerBound - start) / segment)
            let upper = min(1, (range.upperBound - start) / segment)
            let t = min(max(-(a.x * dx + a.y * dy) / squared, lower), upper)

            let x = a.x + dx * t, y = a.y + dy * t
            let match = Match(distance: start + segment * t, offset: (x * x + y * y).squareRoot())
            let score = match.offset + abs(match.distance - progress) * 0.05
            if score < best?.score ?? .infinity { best = (match, score) }
        }
        return best?.match
    }

    /// 是否近到可以直接從這裡開始走這條路線。
    func isNear(_ point: CLLocationCoordinate2D) -> Bool {
        guard let match = match(point, in: 0...length, near: 0) else { return false }
        return match.offset <= NavigationTracker.joiningDistance
    }

    /// 在某里程處的轉彎角度，右轉為正、左轉為負。
    /// `leaving` 是轉彎後隔多遠才開始量測離開的方向。
    func turnAngle(at distance: Double, leaving gap: Double = 0) -> Double {
        guard distance > 1, distance < length - 1,
              let before = coordinate(at: distance - 25),
              let here = coordinate(at: distance),
              let after = coordinate(at: distance + gap + 25),
              let exit = coordinate(at: distance + gap) else { return 0 }
        // 路線在量測範圍內就結束，沒有方向可言。
        guard exit.distance(to: after) > 1 else { return 0 }
        let change = exit.bearing(to: after) - before.bearing(to: here)
        return (change + 540).truncatingRemainder(dividingBy: 360) - 180
    }
}

extension [Double] {
    /// 在遞增陣列中二分搜尋第一個大於 `value` 的位置；沒有則回傳 count。
    func firstIndex(above value: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle] > value { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

extension CLLocationCoordinate2D {
    private static let metersPerDegree = 6_371_000 * Double.pi / 180

    /// 短距離平面近似，x 向東、y 向北。
    func offset(to other: CLLocationCoordinate2D) -> (x: Double, y: Double) {
        let middle = (latitude + other.latitude) / 2 * .pi / 180
        var longitudeChange = other.longitude - longitude
        if longitudeChange > 180 { longitudeChange -= 360 }
        if longitudeChange < -180 { longitudeChange += 360 }
        return (
            longitudeChange * Self.metersPerDegree * cos(middle),
            (other.latitude - latitude) * Self.metersPerDegree
        )
    }

    func distance(to other: CLLocationCoordinate2D) -> Double {
        let (x, y) = offset(to: other)
        return (x * x + y * y).squareRoot()
    }

    /// 0 為正北，順時針 0..<360。
    func bearing(to other: CLLocationCoordinate2D) -> Double {
        let (x, y) = offset(to: other)
        return (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    func moved(by meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        let angle = bearing * .pi / 180
        return CLLocationCoordinate2D(
            latitude: latitude + meters * cos(angle) / Self.metersPerDegree,
            longitude: longitude + meters * sin(angle) / (Self.metersPerDegree * cos(latitude * .pi / 180))
        )
    }

    func interpolated(to other: CLLocationCoordinate2D, fraction: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: latitude + (other.latitude - latitude) * fraction,
            longitude: longitude + (other.longitude - longitude) * fraction
        )
    }
}

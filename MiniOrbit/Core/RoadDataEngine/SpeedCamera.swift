import CoreLocation
import Foundation

struct SpeedCamera: Equatable {
    let latitude: Double
    let longitude: Double
    let address: String
    /// km/h；不同方向速限不同而無法判斷時為 nil。
    let limit: Int?
    /// 被拍攝車輛的行進方向，0 為北、順時針；nil 代表雙向或資料沒有寫明。
    let heading: Double?
    /// 國道、省道的「南下／北上」是整條路的方向，局部可能明顯偏離。
    let isTrunkRoad: Bool
    /// 區間測速。
    let isAverage: Bool
    /// 地址明確寫出在高架道路上。
    let isElevated: Bool
    /// 國道名稱與里程，例如「國道一號」37 公里。
    var freeway: String?
    var milestone: Double?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension SpeedCamera {
    /// 讀取警政署「測速執法設置點」CSV。欄位以標題列辨識，順序改變也不受影響。
    static func parse(csv: String) -> [SpeedCamera] {
        var rows = csv.replacingOccurrences(of: "\u{FEFF}", with: "")
            .split(whereSeparator: \.isNewline)
            .map(fields)
        guard !rows.isEmpty else { return [] }
        let header = rows.removeFirst()
        guard let city = header.firstIndex(of: "CityName"),
              let address = header.firstIndex(of: "Address"),
              let longitude = header.firstIndex(of: "Longitude"),
              let latitude = header.firstIndex(of: "Latitude"),
              let direct = header.firstIndex(of: "direct"),
              let limit = header.firstIndex(of: "limit") else { return [] }

        return rows.compactMap { row in
            // 第二列是中文標題，座標不是數字，會在這裡略過。
            guard row.count == header.count,
                  let longitude = Double(row[longitude]), (118...123).contains(longitude),
                  let latitude = Double(row[latitude]), (20...27).contains(latitude) else { return nil }
            let place = row[address], direction = row[direct]
            return SpeedCamera(
                latitude: latitude,
                longitude: longitude,
                address: place,
                // 例如「南向60北向70」，單一速限欄位不可靠。
                limit: direction.contains(where: \.isNumber) ? nil : Int(row[limit]),
                heading: heading(from: direction),
                isTrunkRoad: row[city].hasPrefix("國道") || row[city].hasPrefix("台") || place.hasPrefix("台"),
                isAverage: (place + direction).contains("區間"),
                isElevated: place.contains("高架") && !place.contains("高架下") && !place.contains("高架橋"),
                freeway: row[city].hasPrefix("國道") ? row[city] : nil,
                milestone: row[city].hasPrefix("國道") ? milestone(in: place) : nil
            )
        }
    }

    private static func milestone(in address: String) -> Double? {
        guard let match = address.firstMatch(of: /(\d+(?:\.\d+)?)公里/) else { return nil }
        return Double(match.1)
    }

    /// 「北向南」、「往南」、「南向」、「南下」都代表往南行駛。寫法不明確時回傳 nil，寧可兩個方向都提醒。
    static func heading(from text: String) -> Double? {
        guard !text.contains("雙") else { return nil }
        let compass = "[東西南北]{1,2}"
        // 「往南崁」是地名，方位後面必須是結尾、標點或「方向」才算數。
        let isDirection = "(?=方向|[向上下]|$|\\P{Han})"
        let pattern = "\(compass)[向往](?<to>\(compass))|往(?<toward>\(compass))\(isDirection)|(?<bound>\(compass))向|(?<trunk>南下|北上)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count == 1, let match = matches.first else { return nil }
        for name in ["to", "toward", "bound", "trunk"] {
            if let range = Range(match.range(withName: name), in: text) {
                return headings[String(text[range])]
            }
        }
        return nil
    }

    private static let headings: [String: Double] = [
        "北": 0, "東北": 45, "東": 90, "東南": 135, "南": 180, "西南": 225, "西": 270, "西北": 315,
        "北上": 0, "南下": 180,
    ]

    private static func fields(_ line: Substring) -> [String] {
        var fields = [""]
        var isQuoted = false
        for character in line {
            if character == "\"" {
                isQuoted.toggle()
            } else if character == ",", !isQuoted {
                fields.append("")
            } else {
                fields[fields.count - 1].append(character)
            }
        }
        return fields.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

/// 路線上的測速照相。
struct RouteCamera: Equatable {
    /// 路線里程。
    let position: Double
    /// 路線上的位置；原始座標標在路邊的桿子。
    let coordinate: CLLocationCoordinate2D
    let camera: SpeedCamera

    static func == (lhs: RouteCamera, rhs: RouteCamera) -> Bool {
        lhs.position == rhs.position && lhs.camera == rhs.camera
    }
}

enum CameraMatcher {
    /// 座標多半標在路邊的桿子上，比對範圍要比道路寬。
    private static let maxOffset = 30.0
    private static let maxAngle = 75.0
    private static let maxTrunkAngle = 120.0

    static func cameras(_ cameras: [SpeedCamera], on route: RouteGeometry) -> [RouteCamera] {
        guard let first = route.coordinates.first else { return [] }
        let margin = 0.0005
        var south = first.latitude, north = first.latitude, west = first.longitude, east = first.longitude
        for point in route.coordinates {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
        let freeways = Dictionary(grouping: cameras.filter { $0.milestone != nil }) { $0.freeway }
        return cameras.compactMap { camera -> RouteCamera? in
            guard (south - margin...north + margin).contains(camera.latitude),
                  (west - margin...east + margin).contains(camera.longitude),
                  let match = route.match(camera.coordinate, in: 0...route.length, near: 0),
                  match.offset <= maxOffset,
                  let coordinate = route.coordinate(at: match.distance) else { return nil }
            if let faces = facesFreewayTraffic(camera, at: match.distance, on: route, among: freeways[camera.freeway] ?? []) {
                guard faces else { return nil }
            } else if let heading = camera.heading,
               let before = route.coordinate(at: match.distance - 30),
               let after = route.coordinate(at: match.distance + 30) {
                let turn = (before.bearing(to: after) - heading + 540).truncatingRemainder(dividingBy: 360) - 180
                guard abs(turn) <= (camera.isTrunkRoad ? maxTrunkAngle : maxAngle) else { return nil }
            }
            return RouteCamera(position: match.distance, coordinate: coordinate, camera: camera)
        }
        .sorted { $0.position < $1.position }
    }

    /// 國道的「南下／北上」指整條路的方向，東西走向的路段無法用角度判斷。
    /// 里程固定往南、往東遞增，因此看行進方向是朝里程大或小的一端。資料不足時回傳 nil。
    private static func facesFreewayTraffic(
        _ camera: SpeedCamera,
        at position: Double,
        on route: RouteGeometry,
        among others: [SpeedCamera]
    ) -> Bool? {
        guard let heading = camera.heading, let milestone = camera.milestone,
              let before = route.coordinate(at: position - 500),
              let after = route.coordinate(at: position + 500) else { return nil }
        func gap(_ other: SpeedCamera) -> Double { abs((other.milestone ?? milestone) - milestone) }
        // 太近的兩支容易受座標誤差影響，太遠則路已轉向。
        // 少數資料的里程與座標互相矛盾，直線距離與里程差不相稱的不能當參考。
        func isReliable(_ other: SpeedCamera) -> Bool {
            let gap = gap(other)
            let distance = camera.coordinate.distance(to: other.coordinate) / 1000
            return (0.5...10).contains(gap) && (gap * 0.5...gap * 1.1 + 0.5).contains(distance)
        }
        guard let other = others.filter(isReliable).min(by: { gap($0) < gap($1) }),
              let otherMilestone = other.milestone else { return nil }
        let towardOther = camera.coordinate.bearing(to: other.coordinate)
        let turn = (before.bearing(to: after) - towardOther + 540).truncatingRemainder(dividingBy: 360) - 180
        let isIncreasing = (abs(turn) < 90) == (otherMilestone > milestone)
        return isIncreasing == (90...180).contains(heading)
    }
}

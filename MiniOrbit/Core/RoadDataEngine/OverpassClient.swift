import CoreLocation

@MainActor
protocol RoadDataProviding {
    func network(along path: [CLLocationCoordinate2D]) async throws -> RoadNetwork
}

/// 透過 Overpass API 讀取 OpenStreetMap。路線座標會送到這個公開伺服器。
struct OverpassClient: RoadDataProviding {
    enum Failure: Error { case badResponse }

    private static let endpoint = URL(string: "https://overpass-api.de/api/interpreter")!
    private static let roads = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street"

    func network(along path: [CLLocationCoordinate2D]) async throws -> RoadNetwork {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("MiniOrbit/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        var body = URLComponents()
        body.queryItems = [URLQueryItem(name: "data", value: Self.query(along: path))]
        request.httpBody = body.percentEncodedQuery.map { Data($0.utf8) }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.badResponse }
        return try Self.decode(data)
    }

    static func query(along path: [CLLocationCoordinate2D]) -> String {
        let points = path
            .map { String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), $0.latitude, $0.longitude) }
            .joined(separator: ",")
        return """
        [out:json][timeout:25];
        area["ISO3166-2"="TW-TPE"]->.taipei;
        way(around:25,\(points))[highway~"^(\(roads))(_link)?$"]->.roads;
        way.roads(area.taipei);
        out ids;
        .roads out geom;
        node(around:25,\(points))[highway=traffic_signals];
        out;
        """
    }

    static func decode(_ data: Data) throws -> RoadNetwork {
        var network = RoadNetwork()
        let elements = try JSONDecoder().decode(Response.self, from: data).elements
        // 只有 ID、沒有形狀的項目，是用來標明哪些道路在臺北市。
        let taipei = Set(elements.filter { $0.type == "way" && $0.geometry == nil }.map(\.id))
        for element in elements {
            let tags = element.tags ?? [:]
            if element.type == "node", let latitude = element.lat, let longitude = element.lon {
                network.signals[element.id] = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            } else if element.type == "way", let geometry = element.geometry {
                let both = speed(tags["maxspeed"])
                let isTagged = tags.keys.contains { $0.hasPrefix("maxspeed") }
                let local = !isTagged && taipei.contains(element.id) ? TaipeiSpeedLimits.limit(for: tags) : nil
                network.ways.append(RoadWay(
                    nodes: element.nodes ?? [],
                    coordinates: geometry.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) },
                    forwardLimit: speed(tags["maxspeed:forward"]) ?? both ?? local?.value,
                    backwardLimit: speed(tags["maxspeed:backward"]) ?? both ?? local?.value,
                    isOneway: tags["oneway"] == "yes" || tags["highway"]?.hasPrefix("motorway") == true
                        || tags["junction"] == "roundabout",
                    layer: tags["layer"].flatMap { Int($0) } ?? 0,
                    isEstimated: local?.isEstimated ?? false,
                    highway: tags["highway"] ?? "",
                    destination: destination(tags),
                    forwardLanes: RoadLane.parse(tags["turn:lanes:forward"] ?? tags["turn:lanes"]),
                    backwardLanes: RoadLane.parse(tags["turn:lanes:backward"])
                ))
            }
        }
        return network
    }

    /// 路標常列出好幾個地名，只取前兩個，語音才不會太長。
    private static func destination(_ tags: [String: String]) -> String? {
        guard let text = tags["destination"] ?? tags["destination:ref"] else { return nil }
        let names = text.split(separator: ";").prefix(2).map { $0.trimmingCharacters(in: .whitespaces) }
        return names.isEmpty ? nil : names.joined(separator: "、")
    }

    /// 只接受明確的數字；「none」、「TW:urban」等代碼視為沒有資料。
    static func speed(_ text: String?) -> Int? {
        guard let parts = text?.split(separator: " "), let first = parts.first, let value = Int(first) else { return nil }
        guard parts.count > 1 else { return value }
        switch parts[1] {
        case "km/h": return value
        case "mph": return Int((Double(value) * 1.609).rounded())
        default: return nil
        }
    }

    private struct Response: Decodable {
        struct Element: Decodable {
            struct Point: Decodable {
                let lat: Double
                let lon: Double
            }

            let type: String
            let id: Int
            let lat: Double?
            let lon: Double?
            let nodes: [Int]?
            let geometry: [Point]?
            let tags: [String: String]?
        }

        let elements: [Element]
    }
}

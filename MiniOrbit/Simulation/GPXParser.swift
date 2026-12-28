import CoreLocation

struct GPXPoint {
    let coordinate: CLLocationCoordinate2D
    let time: Date?
}

/// 讀取 GPX 的軌跡點；沒有軌跡時依序改用路線點、航點。
final class GPXParser: NSObject, XMLParserDelegate {
    enum Failure: Error { case invalid }

    private static let pointTags = ["trkpt", "rtept", "wpt"]

    private var points: [String: [GPXPoint]] = [:]
    private var coordinate: CLLocationCoordinate2D?
    private var time: Date?
    private var text = ""

    static func parse(_ data: Data) throws -> [GPXPoint] {
        let delegate = GPXParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(),
              let points = pointTags.lazy.compactMap({ delegate.points[$0] }).first else { throw Failure.invalid }
        return points
    }

    func parser(
        _ parser: XMLParser,
        didStartElement name: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        text = ""
        guard Self.pointTags.contains(name) else { return }
        time = nil
        coordinate = nil
        if let latitude = attributes["lat"].flatMap(Double.init),
           let longitude = attributes["lon"].flatMap(Double.init) {
            let parsed = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            if CLLocationCoordinate2DIsValid(parsed) { coordinate = parsed }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "time" {
            time = Self.date(from: text.trimmingCharacters(in: .whitespacesAndNewlines))
        } else if Self.pointTags.contains(name), let coordinate {
            points[name, default: []].append(GPXPoint(coordinate: coordinate, time: time))
            self.coordinate = nil
        }
    }

    private static func date(from text: String) -> Date? {
        (try? Date(text, strategy: .iso8601))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}

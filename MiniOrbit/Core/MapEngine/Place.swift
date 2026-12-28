import CoreLocation
import MapKit

struct Place: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let address: String
    let coordinate: CLLocationCoordinate2D

    init(name: String, address: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.address = address
        self.coordinate = coordinate
    }

    init(mapItem: MKMapItem) {
        name = mapItem.name ?? "未命名地點"
        address = mapItem.placemark.title ?? ""
        coordinate = mapItem.placemark.coordinate
    }

    static func == (lhs: Place, rhs: Place) -> Bool { lhs.id == rhs.id }

    func distance(from location: CLLocation) -> CLLocationDistance {
        location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }
}

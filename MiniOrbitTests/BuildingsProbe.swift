import MapKit
import XCTest
@testable import MiniOrbit

/// 暫時的比較：哪種設定真的會隱藏大樓。
@MainActor
final class BuildingsProbe: XCTestCase {
    func testVariants() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let root = try XCTUnwrap(window.rootViewController?.view)
        let size = CGSize(width: root.bounds.width / 2, height: root.bounds.height / 2)
        var maps: [MKMapView] = []
        for index in 0..<4 {
            let map = MKMapView(frame: CGRect(
                origin: CGPoint(x: CGFloat(index % 2) * size.width, y: CGFloat(index / 2) * size.height), size: size
            ))
            root.addSubview(map)
            maps.append(map)
            switch index {
            case 0:
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
            case 1:
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic)
            case 2:
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            default:
                map.mapType = .standard
            }
            map.showsBuildings = false
            map.camera = MKMapCamera(lookingAtCenter: Fixture.origin, fromDistance: 700, pitch: 55, heading: 0)
        }
        try await Task.sleep(for: .seconds(12))
        for (index, map) in maps.enumerated() {
            print("CROSS PROBE \(index) showsBuildings=\(map.showsBuildings) pitch=\(map.camera.pitch)")
        }
        try window.save(as: "probe")
    }
}

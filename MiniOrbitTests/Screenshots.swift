import MapKit
import UIKit
import XCTest
@testable import MiniOrbit

extension UIWindow {
    /// 有指定輸出資料夾時（CI）才存截圖。
    func save(as name: String) throws {
        try UIGraphicsImageRenderer(bounds: bounds).image { _ in
            drawHierarchy(in: bounds, afterScreenUpdates: true)
        }.save(as: name)
    }
}

extension UIImage {
    func save(as name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    }
}

extension UIView {
    func firstDescendant<T: UIView>(of type: T.Type) -> T? {
        if let match = self as? T { return match }
        for subview in subviews {
            if let match = subview.firstDescendant(of: type) { return match }
        }
        return nil
    }
}

extension MKMapView {
    /// 視角是否仍跟著車輛，供紀錄判讀。
    func followState(of vehicle: CLLocationCoordinate2D) -> String {
        let point = convert(vehicle, toPointTo: self)
        let views = annotations.compactMap { view(for: $0) }
        return "偏離 \(Int(camera.centerCoordinate.distance(to: vehicle))) 公尺，距離 \(Int(camera.centerCoordinateDistance))，"
            + "傾斜 \(Int(camera.pitch))，車輛 (\(Int(point.x)), \(Int(point.y)))，圖層 \(overlays.count)，"
            + "圖示 \(views.filter { !$0.isHidden && $0.window != nil }.count)/\(annotations.count)"
    }
}

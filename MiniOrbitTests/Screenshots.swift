import UIKit
import XCTest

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

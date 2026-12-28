import UIKit

/// 地圖與面板共用的測速照相圖示。
enum CameraSymbol {
    static let image: UIImage = {
        let size = CGSize(width: 28, height: 28)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            UIColor.systemRed.setFill()
            UIBezierPath(ovalIn: CGRect(x: 2, y: 2, width: 24, height: 24)).fill()
            let icon = UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            if let icon {
                icon.draw(at: CGPoint(x: (size.width - icon.size.width) / 2, y: (size.height - icon.size.height) / 2))
            }
        }
    }()
}

import UIKit

/// 地圖與面板共用的紅綠燈圖示。
enum SignalSymbol {
    static let image: UIImage = {
        let size = CGSize(width: 12, height: 26)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(white: 0.15, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4).fill()
            for (index, color) in [UIColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                color.setFill()
                UIBezierPath(ovalIn: CGRect(x: 3, y: 2.5 + CGFloat(index) * 7.5, width: 6, height: 6)).fill()
            }
        }
    }()
}

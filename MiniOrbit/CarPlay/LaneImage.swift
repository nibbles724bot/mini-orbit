import UIKit

/// CarPlay 的車道圖。系統只接受圖片，且最大為 120 × 18。
enum LaneImage {
    static let size = CGSize(width: 120, height: 18)

    /// 該走的車道是亮的，其他變淡。卡片底色由 App 指定，日夜都是深色，因此固定用白色。
    static func draw(_ hint: LaneHint) -> UIImage {
        let cell = min(size.width / CGFloat(hint.lanes.count), 24)
        let start = (size.width - cell * CGFloat(hint.lanes.count)) / 2
        return UIGraphicsImageRenderer(size: size).image { _ in
            for (index, lane) in hint.lanes.enumerated() {
                let configuration = UIImage.SymbolConfiguration(pointSize: 14, weight: lane.isRecommended ? .black : .semibold)
                guard let symbol = UIImage(systemName: lane.symbol, withConfiguration: configuration)?
                    .withTintColor(.white, renderingMode: .alwaysOriginal) else { continue }
                let scale = min((cell - 2) / symbol.size.width, size.height / symbol.size.height, 1)
                let fitted = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
                symbol.draw(
                    in: CGRect(
                        x: start + cell * (CGFloat(index) + 0.5) - fitted.width / 2,
                        y: (size.height - fitted.height) / 2,
                        width: fitted.width,
                        height: fitted.height
                    ),
                    blendMode: .normal,
                    alpha: lane.isRecommended ? 1 : 0.4
                )
            }
        }
    }
}

import SwiftUI

/// 叉路圖示：要走的一邊是箭頭，另一邊變淡。畫面與 CarPlay 共用。
enum ForkSymbol {
    static let left = draw(mirrored: false)
    static let right = draw(mirrored: true)

    private static func draw(mirrored: Bool) -> UIImage {
        let size = CGSize(width: 48, height: 48)
        return UIGraphicsImageRenderer(size: size).image { context in
            if mirrored {
                context.cgContext.translateBy(x: size.width, y: 0)
                context.cgContext.scaleBy(x: -1, y: 1)
            }
            let split = CGPoint(x: 24, y: 32)
            let other = UIBezierPath()
            other.move(to: split)
            other.addQuadCurve(to: CGPoint(x: 38, y: 10), controlPoint: CGPoint(x: 26, y: 20))
            let tip = CGPoint(x: 9, y: 8)
            let chosen = UIBezierPath()
            chosen.move(to: CGPoint(x: 24, y: 44))
            chosen.addLine(to: split)
            chosen.addQuadCurve(to: tip, controlPoint: CGPoint(x: 23, y: 22))
            chosen.move(to: CGPoint(x: tip.x + 13, y: tip.y))
            chosen.addLine(to: tip)
            chosen.addLine(to: CGPoint(x: tip.x, y: tip.y + 13))
            for (path, alpha) in [(other, 0.4), (chosen, 1.0)] {
                path.lineWidth = 6.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                UIColor.black.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }
        }
        .withRenderingMode(.alwaysTemplate)
    }
}

struct TurnIcon: View {
    let turn: Turn
    let size: CGFloat

    var body: some View {
        if let fork = turn.forkImage {
            Image(uiImage: fork)
                .resizable()
                .scaledToFit()
                .frame(width: size * 1.2, height: size * 1.2)
        } else {
            Image(systemName: turn.symbol).font(.system(size: size, weight: .bold))
        }
    }
}

extension Turn {
    var forkImage: UIImage? {
        switch self {
        case .keepLeft: ForkSymbol.left
        case .keepRight: ForkSymbol.right
        default: nil
        }
    }
}

import SwiftUI
import UIKit

/// Mini Orbit 自有的視覺語彙：深青綠＋琥珀色、圓形控制鈕。
enum Theme {
    static let accent = dynamic(light: 0x0B7A75, dark: 0x3CCFC4)
    static let marker = UIColor(rgb: 0xE08A1E)
    static let route = UIColor(rgb: 0x12958D)
    static let alternateRoute = UIColor(rgb: 0x8FA9A6)
    static let bannerColor = UIColor(rgb: 0x0A5F5B)
    static let banner = Color(uiColor: bannerColor)
    static let panel = dynamic(light: 0xFBF8F2, dark: 0x14201F)

    static let cornerRadius: CGFloat = 22
    static let controlSize: CGFloat = 52

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension View {
    func orbitPanel() -> some View {
        background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}

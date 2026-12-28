import UIKit

enum ThemeStyle: String, CaseIterable {
    case standard, sport

    var title: String {
        switch self {
        case .standard: "標準"
        case .sport: "運動"
        }
    }

    var palette: Palette {
        switch self {
        case .standard: .standard
        case .sport: .sport
        }
    }
}

struct Palette {
    let accent: UIColor
    let marker: UIColor
    let route: UIColor
    let alternateRoute: UIColor
    let banner: UIColor
    let panel: UIColor

    /// 深青綠＋琥珀色。
    static let standard = Palette(
        accent: .dynamic(light: 0x0B7A75, dark: 0x3CCFC4),
        marker: UIColor(rgb: 0xE08A1E),
        route: UIColor(rgb: 0x12958D),
        alternateRoute: UIColor(rgb: 0x8FA9A6),
        banner: UIColor(rgb: 0x0A5F5B),
        panel: .dynamic(light: 0xFBF8F2, dark: 0x14201F)
    )

    /// 石墨色＋橘紅。
    static let sport = Palette(
        accent: .dynamic(light: 0xBF3B0C, dark: 0xFF9152),
        marker: UIColor(rgb: 0x3A6EA5),
        route: UIColor(rgb: 0xE4552B),
        alternateRoute: UIColor(rgb: 0x9A9CA0),
        banner: UIColor(rgb: 0x26282C),
        panel: .dynamic(light: 0xF6F5F3, dark: 0x17181B)
    )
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

    static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) }
    }
}

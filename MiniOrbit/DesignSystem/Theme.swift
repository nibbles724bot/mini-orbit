import SwiftUI
import UIKit

/// Mini Orbit 自有的視覺語彙。顏色取自目前選擇的主題，在畫面中讀取就會隨主題更新。
@MainActor
enum Theme {
    static var accent: Color { Color(uiColor: palette.accent) }
    static var banner: Color { Color(uiColor: palette.banner) }
    static var panel: Color { Color(uiColor: palette.panel) }

    static let cornerRadius: CGFloat = 22
    static let controlSize: CGFloat = 52

    private static var palette: Palette { AppSettings.shared.theme.palette }
}

extension View {
    @MainActor
    func orbitPanel() -> some View {
        background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}

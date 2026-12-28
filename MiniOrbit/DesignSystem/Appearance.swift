import SwiftUI

enum Appearance: String, CaseIterable {
    case system, day, night

    /// nil 代表跟隨系統。
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .day: .light
        case .night: .dark
        }
    }

    var title: String {
        switch self {
        case .system: "跟隨系統"
        case .day: "日間"
        case .night: "夜間"
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .day: "sun.max.fill"
        case .night: "moon.fill"
        }
    }
}

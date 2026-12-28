import Foundation
import Observation

/// 行駛中手機面板可顯示的資訊。
enum TripField: String, CaseIterable {
    case arrival, time, distance, speed

    var title: String {
        switch self {
        case .arrival: "抵達時間"
        case .time: "剩餘時間"
        case .distance: "剩餘距離"
        case .speed: "目前時速"
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings(defaults: .standard)

    var theme: ThemeStyle {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }
    /// 開啟時會把路線座標送到 OpenStreetMap 的查詢伺服器。
    var showsRoadData: Bool {
        didSet { defaults.set(showsRoadData, forKey: Key.showsRoadData) }
    }
    var warnsOfCameras: Bool {
        didSet { defaults.set(warnsOfCameras, forKey: Key.warnsOfCameras) }
    }
    var warnsOfSpeeding: Bool {
        didSet { defaults.set(warnsOfSpeeding, forKey: Key.warnsOfSpeeding) }
    }
    var showsTraffic: Bool {
        didSet { defaults.set(showsTraffic, forKey: Key.showsTraffic) }
    }
    var avoidsTolls: Bool {
        didSet { defaults.set(avoidsTolls, forKey: Key.avoidsTolls) }
    }
    var avoidsHighways: Bool {
        didSet { defaults.set(avoidsHighways, forKey: Key.avoidsHighways) }
    }
    var isMuted: Bool {
        didSet { defaults.set(isMuted, forKey: Key.isMuted) }
    }
    /// 圓形螢幕：把車機地圖的重要內容收進圓形可見範圍。
    var usesRoundCarDisplay: Bool {
        didSet { defaults.set(usesRoundCarDisplay, forKey: Key.roundDisplay) }
    }
    /// 上次連接時車機提供的畫面大小，供實車確認使用。
    var carDisplay: String? {
        didSet { defaults.set(carDisplay, forKey: Key.carDisplay) }
    }
    private(set) var tripFields: [TripField] {
        didSet { defaults.set(tripFields.map(\.rawValue), forKey: Key.tripFields) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let theme = "theme"
        static let showsRoadData = "showsRoadData"
        static let warnsOfCameras = "warnsOfCameras"
        static let warnsOfSpeeding = "warnsOfSpeeding"
        static let showsTraffic = "showsTraffic"
        static let avoidsTolls = "avoidsTolls"
        static let avoidsHighways = "avoidsHighways"
        static let isMuted = "isMuted"
        static let roundDisplay = "roundCarDisplay"
        static let carDisplay = "carDisplay"
        static let tripFields = "tripFields"
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        theme = defaults.string(forKey: Key.theme).flatMap(ThemeStyle.init) ?? .standard
        showsRoadData = defaults.object(forKey: Key.showsRoadData) as? Bool ?? true
        warnsOfCameras = defaults.object(forKey: Key.warnsOfCameras) as? Bool ?? true
        warnsOfSpeeding = defaults.object(forKey: Key.warnsOfSpeeding) as? Bool ?? true
        showsTraffic = defaults.object(forKey: Key.showsTraffic) as? Bool ?? true
        avoidsTolls = defaults.bool(forKey: Key.avoidsTolls)
        avoidsHighways = defaults.bool(forKey: Key.avoidsHighways)
        isMuted = defaults.bool(forKey: Key.isMuted)
        usesRoundCarDisplay = defaults.bool(forKey: Key.roundDisplay)
        carDisplay = defaults.string(forKey: Key.carDisplay)
        let saved = defaults.stringArray(forKey: Key.tripFields)?.compactMap(TripField.init) ?? []
        tripFields = saved.isEmpty ? [.arrival, .time, .distance] : saved
    }

    /// 維持固定順序，且至少保留一項。
    func setField(_ field: TripField, visible: Bool) {
        let updated = TripField.allCases.filter { $0 == field ? visible : tripFields.contains($0) }
        if !updated.isEmpty { tripFields = updated }
    }
}

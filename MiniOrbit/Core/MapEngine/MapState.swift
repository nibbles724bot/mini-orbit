import Foundation

enum MapDimension: Equatable {
    case flat, tilted

    static let tiltedPitch: Double = 55
    /// 視角太高時 MapKit 會限制傾斜角，切到 3D 前先把距離拉近到此範圍內。
    static let maxTiltedDistance: Double = 10_000

    /// 使用者也能用手勢傾斜地圖，因此由實際視角回推狀態。
    init(pitch: Double) {
        self = pitch > 5 ? .tilted : .flat
    }

    var pitch: Double { self == .tilted ? Self.tiltedPitch : 0 }

    var toggled: MapDimension { self == .flat ? .tilted : .flat }

    func cameraDistance(from current: Double) -> Double {
        self == .tilted ? min(current, Self.maxTiltedDistance) : current
    }
}

enum MapTracking: Equatable {
    case none, follow, heading

    /// 定位鈕：自由瀏覽 → 跟隨 → 跟隨＋車頭朝上 → 跟隨。
    var next: MapTracking { self == .follow ? .heading : .follow }
}

enum DurationText {
    static func string(seconds: Double) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        guard minutes >= 60 else { return "\(minutes) 分鐘" }
        return minutes % 60 == 0 ? "\(minutes / 60) 小時" : "\(minutes / 60) 小時 \(minutes % 60) 分"
    }
}

enum SpeedText {
    static func string(metersPerSecond speed: Double?) -> String {
        guard let speed, speed >= 0 else { return "-- km/h" }
        return "\(Int((speed * 3.6).rounded())) km/h"
    }
}

enum DistanceText {
    static func string(meters: Double) -> String {
        let rounded = (meters / 10).rounded() * 10
        if rounded < 1000 { return "\(Int(rounded)) 公尺" }
        let tenths = Int((meters / 100).rounded())
        // 整數公里不顯示「.0」，語音也比較自然。
        return tenths % 10 == 0 ? "\(tenths / 10) 公里" : "\(tenths / 10).\(tenths % 10) 公里"
    }
}

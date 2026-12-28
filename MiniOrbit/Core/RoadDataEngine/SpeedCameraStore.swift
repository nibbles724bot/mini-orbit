import Foundation

@MainActor
protocol SpeedCameraProviding {
    /// 尚無資料且下載失敗時回傳 nil。
    func cameras() async -> [SpeedCamera]?
}

/// 下載全國測速照相清單並存在手機上，每天最多更新一次。下載的是整份清單，不會送出使用者位置。
@MainActor
final class SpeedCameraStore: SpeedCameraProviding {
    private static let source = URL(string: "https://opdadm.moi.gov.tw/api/v1/no-auth/resource/api/dataset/EA5E6FCD-B82D-43B7-A5CF-E9893253187E/resource/7619119A-BA1B-4BF7-B6CB-69527C1D1F40/download")!
    private static let lifetime: TimeInterval = 24 * 3600

    private let file = URL.cachesDirectory.appending(path: "speed-cameras.csv")
    private var loaded: (cameras: [SpeedCamera], date: Date)?

    func cameras() async -> [SpeedCamera]? {
        if loaded == nil { loaded = await Self.read(file) }
        if let loaded, Date.now.timeIntervalSince(loaded.date) < Self.lifetime { return loaded.cameras }
        if let fresh = await Self.download(from: Self.source, to: file) { loaded = (fresh, .now) }
        // 更新失敗時沿用舊資料。
        return loaded?.cameras
    }

    private nonisolated static func read(_ file: URL) async -> (cameras: [SpeedCamera], date: Date)? {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        let cameras = SpeedCamera.parse(csv: text)
        return cameras.isEmpty ? nil : (cameras, date)
    }

    private nonisolated static func download(from source: URL, to file: URL) async -> [SpeedCamera]? {
        let request = URLRequest(url: source, timeoutInterval: 20)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else { return nil }
        // 伺服器偶爾回傳錯誤網頁，內容不對就不覆蓋舊檔。
        let cameras = SpeedCamera.parse(csv: text)
        guard !cameras.isEmpty else { return nil }
        try? data.write(to: file, options: .atomic)
        return cameras
    }
}

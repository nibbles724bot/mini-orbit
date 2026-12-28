import CoreLocation
import Observation

/// 依軌跡送出模擬位置，下游無法分辨與真實 GPS 的差別。
@MainActor
@Observable
final class DriveSimulator {
    private(set) var isRunning = false
    private(set) var rate = 1.0

    @ObservationIgnored private let location: LocationEngine
    @ObservationIgnored private var task: Task<Void, Never>?

    init(location: LocationEngine) {
        self.location = location
    }

    func start(_ track: SimulatedTrack, onFinish: @escaping @MainActor () -> Void) {
        stop()
        rate = 1
        isRunning = true
        location.beginSimulation()
        task = Task {
            var elapsed = 0.0
            while !Task.isCancelled {
                location.simulate(track.sample(at: elapsed))
                if elapsed >= track.duration { break }
                // 每次固定前進一秒路程，加速時改為縮短間隔，提示點才不會被跳過。
                elapsed += 1
                try? await Task.sleep(for: .seconds(1 / rate))
            }
            guard !Task.isCancelled else { return }
            isRunning = false
            onFinish()
        }
    }

    func toggleRate() {
        rate = rate == 1 ? 4 : 1
    }

    func stop() {
        task?.cancel()
        task = nil
        isRunning = false
    }
}

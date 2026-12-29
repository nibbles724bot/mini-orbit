import CoreLocation
import SwiftUI

struct TripPanel: View {
    let navigation: NavigationSession
    let fields: [TripField]
    let location: CLLocation?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 塞車或收不到 GPS 時沒有新位置，仍要定時更新抵達時間與訊號狀態。
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            content(now: timeline.date)
        }
    }

    private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let notice = PowerMonitor.shared.detail.notice {
                Label(notice, systemImage: "bolt.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if navigation.phase == .rerouting {
                Label("重新規劃路線中…", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline)
            } else if navigation.isCoasting {
                Label("GPS 訊號中斷，依車速推估位置", systemImage: "location.slash.fill")
                    .font(.subheadline)
            } else if navigation.isActive, !navigation.simulator.isRunning, isSignalLost(now) {
                Label("GPS 訊號中斷", systemImage: "location.slash.fill")
                    .font(.subheadline)
            } else if let message = navigation.message {
                Text(message).font(.subheadline)
            } else if navigation.simulator.isRunning {
                Label("模擬行駛中，非實際位置", systemImage: "play.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if navigation.phase == .arrived {
                HStack {
                    Label("已抵達 \(navigation.destination?.name ?? "目的地")", systemImage: "flag.checkered")
                        .font(.headline)
                    Spacer(minLength: 12)
                    Button("完成") { navigation.stop() }
                        .buttonStyle(.borderedProminent)
                }
            } else if let guidance = navigation.guidance {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        // 第一項放大，其餘排成一行。
                        if let first = fields.first {
                            Text(text(first, guidance))
                                .font(.title3.bold().monospacedDigit())
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                .minimumScaleFactor(0.7)
                        }
                        if fields.count > 1 {
                            Text(fields.dropFirst().map { text($0, guidance) }.joined(separator: " · "))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if navigation.simulator.isRunning {
                        Button("\(Int(navigation.simulator.rate))×") { navigation.simulator.toggleRate() }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("模擬速度")
                    }
                    Button {
                        navigation.isMuted.toggle()
                    } label: {
                        Image(systemName: navigation.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(navigation.isMuted ? "開啟語音" : "靜音")
                    Button("結束", role: .destructive) { navigation.stop() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .orbitPanel()
    }

    private func isSignalLost(_ now: Date) -> Bool {
        guard let location else { return true }
        return now.timeIntervalSince(location.timestamp) > 10
    }

    private func text(_ field: TripField, _ guidance: Guidance) -> String {
        switch field {
        case .arrival: "\(arrival(guidance)) 抵達"
        case .time: DurationText.string(seconds: guidance.remainingTime)
        case .distance: DistanceText.string(meters: guidance.remainingDistance)
        case .speed: SpeedText.string(metersPerSecond: navigation.isCoasting ? nil : location?.speed)
        }
    }

    private func arrival(_ guidance: Guidance) -> String {
        // 省略「清晨」「上午」，數字才能更大更好讀。
        Date.now.addingTimeInterval(guidance.remainingTime)
            .formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }
}

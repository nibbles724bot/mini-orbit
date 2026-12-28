import SwiftUI

struct TripPanel: View {
    let navigation: NavigationSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if navigation.phase == .rerouting {
                Label("重新規劃路線中…", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline)
            } else if let message = navigation.message {
                Text(message).font(.subheadline)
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
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(arrival(guidance)) 抵達")
                            .font(.title3.bold().monospacedDigit())
                        Text("\(DurationText.string(seconds: guidance.remainingTime)) · \(DistanceText.string(meters: guidance.remainingDistance))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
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

    private func arrival(_ guidance: Guidance) -> String {
        Date.now.addingTimeInterval(guidance.remainingTime).formatted(date: .omitted, time: .shortened)
    }
}

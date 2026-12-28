import SwiftUI

/// 速限、目前時速、前方紅綠燈與測速照相。手機與車機共用。
struct RoadInfoView: View {
    let road: RoadGuide
    /// 公尺／秒。
    let speed: Double?
    /// 車機底圖不能觸控，改由導覽列按鈕切換。
    var allowsLevelChoice = true

    private var isSpeeding: Bool {
        guard let limit = road.limit, let speed, speed >= 0 else { return false }
        return speed * 3.6 > Double(limit) + 1
    }

    private func levelButton(_ title: String, _ level: RoadLevel) -> some View {
        let isSelected = road.level == level
        return Button { road.choose(level) } label: {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(isSelected ? .white : Theme.accent)
                .frame(minWidth: 56, minHeight: 44)
                .background(isSelected ? Theme.banner : Theme.panel, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("目前在\(title)道路")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if allowsLevelChoice, road.isStacked {
                HStack(spacing: 6) {
                    levelButton("高架", .elevated)
                    levelButton("平面", .ground)
                }
            }
            if let camera = road.nextCamera?.camera, let distance = road.cameraDistance {
                let kind = camera.isAverage ? "區間測速" : "測速照相"
                HStack(spacing: 6) {
                    Image(uiImage: CameraSymbol.image)
                    Text(camera.limit.map { "\(kind) \($0)" } ?? kind)
                        .font(.subheadline.bold())
                    Text(DistanceText.string(meters: distance))
                        .font(.subheadline.monospacedDigit())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.panel, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("前方\(kind) \(DistanceText.string(meters: distance))\(camera.limit.map { "，速限 \($0)" } ?? "")")
            }
            if let distance = road.signalDistance {
                HStack(spacing: 6) {
                    Image(uiImage: SignalSymbol.image)
                    Text(DistanceText.string(meters: distance))
                        .font(.subheadline.bold().monospacedDigit())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.panel, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("前方紅綠燈 \(DistanceText.string(meters: distance))")
            }
            if let limit = road.limit {
                HStack(spacing: 8) {
                    Text("\(limit)")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 54, height: 54)
                        .background(.white, in: Circle())
                        .overlay(Circle().strokeBorder(road.isLimitEstimated ? .gray : .red, lineWidth: 6))
                        .overlay(alignment: .bottom) {
                            if road.isLimitEstimated {
                                Text("推定")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .background(.gray, in: Capsule())
                                    .offset(y: 5)
                            }
                        }
                    if let speed, speed >= 0 {
                        Text("\(Int((speed * 3.6).rounded()))")
                            .font(.title2.bold().monospacedDigit())
                            .foregroundStyle(isSpeeding ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isSpeeding ? Color.red : Theme.panel, in: Capsule())
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(road.isLimitEstimated ? "推定" : "")速限 \(limit)，目前 \(SpeedText.string(metersPerSecond: speed))\(isSpeeding ? "，已超速" : "")")
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }
}

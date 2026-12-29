import SwiftUI

struct ManeuverBanner: View {
    let guidance: Guidance
    var lanes: LaneHint?
    var signalNumber: Int?
    let repeatInstruction: () -> Void

    var body: some View {
        Button(action: repeatInstruction) { content }
            .buttonStyle(.plain)
            .accessibilityHint("重播語音指示")
    }

    private var content: some View {
        let text = InstructionText(guidance.instruction)
        // 只有「右轉」這類短句時同樣放大。
        let isShort = text.headline != nil || text.action.count <= 8
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                TurnIcon(turn: guidance.turn, size: 44)
                    .frame(width: 54)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(guidance.isImminent ? "現在" : DistanceText.string(meters: guidance.distanceToManeuver))
                            .font(.title.bold().monospacedDigit())
                            .layoutPriority(1)
                        if text.headline != nil {
                            Text(text.action).font(.title3.weight(.semibold))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    Text(text.headline ?? text.action)
                        .font(isShort ? .title2.bold() : .headline)
                        .lineLimit(isShort ? 2 : 3)
                        .minimumScaleFactor(0.7)
                    if let detail = text.detail {
                        Text(detail)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    if let signalNumber {
                        HStack(spacing: 6) {
                            Image(uiImage: SignalSymbol.image)
                            Text("在第 \(signalNumber) 個紅綠燈").font(.headline)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            if let lanes {
                LaneRow(hint: lanes)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            if let next = guidance.followUp {
                HStack(spacing: 10) {
                    Text("接著")
                    TurnIcon(turn: next.turn, size: 20)
                    Text(InstructionText(next.instruction).short)
                    Spacer(minLength: 0)
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.black.opacity(0.22))
            }
        }
        .foregroundStyle(.white)
        .background(Theme.banner)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let distance = guidance.isImminent ? "現在" : "\(DistanceText.string(meters: guidance.distanceToManeuver))後"
        let next = guidance.followUp.map { "，接著\($0.instruction)" } ?? ""
        let signal = signalNumber.map { "在第 \($0) 個紅綠燈，" } ?? ""
        let lane = lanes.map { "，\($0.text)" } ?? ""
        return "\(distance)，\(signal)\(guidance.instruction)\(lane)\(next)"
    }
}

import SwiftUI

struct ManeuverBanner: View {
    let guidance: Guidance
    let repeatInstruction: () -> Void

    var body: some View {
        Button(action: repeatInstruction) { content }
            .buttonStyle(.plain)
            .accessibilityHint("重播語音指示")
    }

    private var content: some View {
        HStack(spacing: 16) {
            TurnIcon(turn: guidance.turn, size: 40)
                .frame(width: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(guidance.isImminent ? "現在" : DistanceText.string(meters: guidance.distanceToManeuver))
                    .font(.title.bold().monospacedDigit())
                Text(guidance.instruction)
                    .font(.headline)
                    // 往向寫在句尾，不能被截斷。
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                if let next = guidance.followUp {
                    Label {
                        Text("然後\(next.instruction)")
                    } icon: {
                        TurnIcon(turn: next.turn, size: 14)
                    }
                    .font(.subheadline)
                    .lineLimit(next.turn.isFork ? 2 : 1)
                    .opacity(0.85)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Theme.banner, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

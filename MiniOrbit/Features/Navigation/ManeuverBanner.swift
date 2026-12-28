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
            Image(systemName: guidance.turn.symbol)
                .font(.system(size: 36, weight: .bold))
                .frame(width: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(guidance.isImminent ? "現在" : DistanceText.string(meters: guidance.distanceToManeuver))
                    .font(.title.bold().monospacedDigit())
                Text(guidance.instruction)
                    .font(.headline)
                    .lineLimit(2)
                if let next = guidance.followUp {
                    Label("然後\(next.instruction)", systemImage: next.turn.symbol)
                        .font(.subheadline)
                        .lineLimit(1)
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

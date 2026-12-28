import SwiftUI

struct ManeuverBanner: View {
    let guidance: Guidance

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: guidance.turn.symbol)
                .font(.system(size: 36, weight: .bold))
                .frame(width: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(DistanceText.string(meters: guidance.distanceToManeuver))
                    .font(.title.bold().monospacedDigit())
                Text(guidance.instruction)
                    .font(.headline)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Theme.banner, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private extension Turn {
    var symbol: String {
        switch self {
        case .straight: "arrow.up"
        case .slightLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .slightRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .uTurn: "arrow.uturn.down"
        case .arrive: "flag.checkered"
        }
    }
}

import SwiftUI

/// 車道示意：該走的車道是亮的，其他變淡。
struct LaneRow: View {
    let hint: LaneHint

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(hint.lanes.enumerated()), id: \.offset) { _, lane in
                Image(systemName: Self.symbol(lane.direction))
                    .font(.system(size: 20, weight: .bold))
                    .frame(maxWidth: 44, minHeight: 32)
                    .background(.white.opacity(lane.isRecommended ? 0.25 : 0), in: RoundedRectangle(cornerRadius: 8))
                    .opacity(lane.isRecommended ? 1 : 0.4)
            }
            Spacer(minLength: 0)
        }
    }

    private static func symbol(_ direction: String) -> String {
        switch direction {
        case "left", "sharp_left": "arrow.turn.up.left"
        case "right", "sharp_right": "arrow.turn.up.right"
        case "slight_left", "merge_to_left": "arrow.up.left"
        case "slight_right", "merge_to_right": "arrow.up.right"
        case "reverse": "arrow.uturn.down"
        default: "arrow.up"
        }
    }
}

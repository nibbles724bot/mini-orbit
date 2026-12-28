import CoreLocation
import SwiftUI

struct PlaceCard: View {
    let place: Place
    let origin: CLLocation?
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    let plan: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name)
                    .font(.title3.bold())
                if !place.address.isEmpty, place.address != place.name {
                    Text(place.address)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let origin {
                    Text("直線距離 \(DistanceText.string(meters: place.distance(from: origin)))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                Button(action: plan) {
                    Label("規劃路線", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                IconButton(
                    symbol: isFavorite ? "star.fill" : "star",
                    label: isFavorite ? "從常用地點移除" : "加入常用地點",
                    color: Theme.accent,
                    action: toggleFavorite
                )
                IconButton(symbol: "xmark.circle.fill", label: "關閉", action: close)
            }
        }
        .padding(16)
        .orbitPanel()
    }
}

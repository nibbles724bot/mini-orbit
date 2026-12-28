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
                if !place.address.isEmpty {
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
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
            }
            .accessibilityLabel(isFavorite ? "從常用地點移除" : "加入常用地點")
            Button(action: close) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("關閉")
        }
        .padding(16)
        .orbitPanel()
    }
}

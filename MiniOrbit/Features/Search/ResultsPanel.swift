import CoreLocation
import SwiftUI

/// 搜尋到多個地點時的清單，不必逐一點地圖標記。
struct ResultsPanel: View {
    let places: [Place]
    let origin: CLLocation?
    let select: (Place) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(places) { place in
                    Button { select(place) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name)
                                if !place.address.isEmpty {
                                    Text(place.address)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            if let origin {
                                Text(DistanceText.string(meters: place.distance(from: origin)))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(height: 200)
        .orbitPanel()
    }
}

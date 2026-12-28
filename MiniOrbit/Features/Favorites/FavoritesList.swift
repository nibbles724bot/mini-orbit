import SwiftUI

/// 點選搜尋列但尚未輸入時顯示。
struct FavoritesList: View {
    let favorites: FavoritesStore
    let choosePlace: (Place) -> Void
    let chooseRoute: (SavedRoute) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(favorites.places) { saved in
                    row(saved.name, detail: saved.address, symbol: "star.fill") { choosePlace(saved.place) }
                }
                ForEach(favorites.unsavedRecents) { saved in
                    row(saved.name, detail: saved.address, symbol: "clock") { choosePlace(saved.place) }
                }
                ForEach(favorites.routes) { route in
                    row(
                        route.name,
                        detail: DurationText.string(seconds: route.travelTime),
                        symbol: "bookmark.fill"
                    ) { chooseRoute(route) }
                }
            }
        }
        .frame(maxHeight: 300)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if !detail.isEmpty {
                        Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

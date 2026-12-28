import MapKit
import SwiftUI

struct SearchPanel: View {
    @Bindable var search: SearchModel
    let map: MapModel
    let favorites: FavoritesStore
    let chooseRoute: (SavedRoute) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            field
            if let message = search.message {
                Divider()
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            } else if isFocused, !search.suggestions.isEmpty {
                Divider()
                suggestionList
            } else if isFocused, search.query.isEmpty, !(favorites.places.isEmpty && favorites.routes.isEmpty) {
                Divider()
                FavoritesList(
                    favorites: favorites,
                    choosePlace: { show([$0]) },
                    chooseRoute: {
                        isFocused = false
                        chooseRoute($0)
                    }
                )
            }
        }
        .orbitPanel()
        .onChange(of: isFocused) { _, focused in
            if focused { search.setRegion(map.visibleRegion) }
        }
    }

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.accent)
            TextField("搜尋地址或地點", text: $search.query)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { search.submit(near: map.visibleRegion, completion: show) }
            if search.isSearching {
                ProgressView()
            } else if !search.query.isEmpty {
                Button {
                    search.query = ""
                    map.clearPlaces()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("清除搜尋")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.controlSize)
    }

    private var suggestionList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(search.suggestions, id: \.self) { suggestion in
                    Button {
                        search.choose(suggestion, near: map.visibleRegion, completion: show)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title)
                                .foregroundStyle(.primary)
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: 300)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ places: [Place]) {
        isFocused = false
        map.show(places)
    }
}

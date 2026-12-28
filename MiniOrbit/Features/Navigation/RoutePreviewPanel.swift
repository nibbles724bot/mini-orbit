import SwiftUI

struct RoutePreviewPanel: View {
    let navigation: NavigationSession
    let favorites: FavoritesStore
    @State private var savedRouteID: RoutePlan.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(navigation.destination?.name ?? "")
                    .font(.title3.bold())
                    .lineLimit(1)
                Spacer(minLength: 12)
                if let route = navigation.selectedRoute, let destination = navigation.destination {
                    let isSaved = savedRouteID == route.id
                    Button {
                        favorites.add(route, to: destination)
                        savedRouteID = route.id
                    } label: {
                        Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                            .font(.title2)
                            .foregroundStyle(Theme.accent)
                    }
                    .disabled(isSaved)
                    .accessibilityLabel(isSaved ? "已加入最愛路線" : "加入最愛路線")
                }
                Button {
                    navigation.stop()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("取消路線")
            }

            if navigation.phase == .planning {
                ProgressView("規劃路線中…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if navigation.routes.isEmpty {
                Text(navigation.message ?? "找不到路線")
                    .foregroundStyle(.secondary)
                if let destination = navigation.destination {
                    Button("再試一次") { navigation.plan(to: destination) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                if let message = navigation.message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(navigation.routes) { route in
                    RouteRow(route: route, isSelected: route.id == navigation.selectedRouteID) {
                        navigation.select(route)
                    }
                }
                HStack(spacing: 12) {
                    Button { navigation.start(simulated: false) } label: {
                        Label("開始導航", systemImage: "location.north.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("模擬行駛") { navigation.start(simulated: true) }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
        }
        .padding(16)
        .orbitPanel()
    }
}

private struct RouteRow: View {
    let route: RoutePlan
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(DurationText.string(seconds: route.travelTime))
                        .font(.headline)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var detail: String {
        var parts = [DistanceText.string(meters: route.geometry.length)]
        if !route.name.isEmpty { parts.append(route.name) }
        if route.hasTolls { parts.append("含收費路段") }
        return parts.joined(separator: " · ")
    }
}

import CarPlay
import MapKit

/// 車機搜尋。每次輸入直接取得地點，選取後即可規劃路線。
@MainActor
final class CarPlaySearch: NSObject {
    let template = CPSearchTemplate()

    private let region: () -> MKCoordinateRegion?
    private let onSelect: (Place) -> Void
    private var task: Task<Void, Never>?

    init(region: @escaping () -> MKCoordinateRegion?, onSelect: @escaping (Place) -> Void) {
        self.region = region
        self.onSelect = onSelect
        super.init()
        template.delegate = self
    }

    private func places(matching text: String) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address, .pointOfInterest]
        if let region = region() { request.region = region }
        let response = try? await MKLocalSearch(request: request).start()
        return response?.mapItems.map(Place.init(mapItem:)) ?? []
    }
}

extension CarPlaySearch: @preconcurrency CPSearchTemplateDelegate {
    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        updatedSearchText searchText: String,
        completionHandler: @escaping ([CPListItem]) -> Void
    ) {
        task?.cancel()
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            completionHandler([])
            return
        }
        task = Task {
            // 等輸入停頓再查，避免超過 MapKit 的查詢頻率限制。
            try? await Task.sleep(for: .milliseconds(300))
            let found = Task.isCancelled ? [] : await places(matching: text)
            completionHandler(Task.isCancelled ? [] : found.map { place in
                let item = CPListItem(text: place.name, detailText: place.address)
                item.userInfo = place
                return item
            })
        }
    }

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        selectedResult item: CPListItem,
        completionHandler: @escaping () -> Void
    ) {
        if let place = item.userInfo as? Place { onSelect(place) }
        completionHandler()
    }
}

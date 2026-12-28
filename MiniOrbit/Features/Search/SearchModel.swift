import MapKit
import Observation

/// 輸入時提供建議，選取建議或送出後取得實際地點。
@MainActor
@Observable
final class SearchModel: NSObject {
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            queryChanged()
        }
    }
    private(set) var suggestions: [MKLocalSearchCompletion] = []
    private(set) var isSearching = false
    private(set) var message: String?

    @ObservationIgnored private let suggester = MKLocalSearchCompleter()
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    override init() {
        super.init()
        suggester.resultTypes = [.address, .pointOfInterest]
        suggester.delegate = self
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setRegion(_ region: MKCoordinateRegion?) {
        if let region { suggester.region = region }
    }

    func submit(near region: MKCoordinateRegion?, completion: @escaping @MainActor ([Place]) -> Void) {
        guard !trimmedQuery.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmedQuery
        run(request, near: region, completion: completion)
    }

    func choose(
        _ suggestion: MKLocalSearchCompletion,
        near region: MKCoordinateRegion?,
        completion: @escaping @MainActor ([Place]) -> Void
    ) {
        run(MKLocalSearch.Request(completion: suggestion), near: region, completion: completion)
    }

    private func queryChanged() {
        // 改了關鍵字，進行中的搜尋結果就已過時。
        searchTask?.cancel()
        isSearching = false
        message = nil
        if trimmedQuery.isEmpty {
            suggester.cancel()
            suggestions = []
        } else {
            suggester.queryFragment = trimmedQuery
        }
    }

    private func run(
        _ request: MKLocalSearch.Request,
        near region: MKCoordinateRegion?,
        completion: @escaping @MainActor ([Place]) -> Void
    ) {
        searchTask?.cancel()
        request.resultTypes = [.address, .pointOfInterest]
        if let region { request.region = region }
        isSearching = true
        message = nil

        searchTask = Task {
            var places: [Place] = []
            var failure: String?
            do {
                let response = try await MKLocalSearch(request: request).start()
                places = response.mapItems.map(Place.init(mapItem:))
                if places.isEmpty { failure = "找不到符合的地點" }
            } catch {
                let notFound = (error as? MKError)?.code == .placemarkNotFound
                failure = notFound ? "找不到符合的地點" : "搜尋失敗，請檢查網路連線後再試一次"
            }
            guard !Task.isCancelled else { return }
            isSearching = false
            message = failure
            if failure == nil {
                suggestions = []
                completion(places)
            }
        }
    }
}

extension SearchModel: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // MapKit 在主執行緒回呼。
        MainActor.assumeIsolated {
            // 已清空關鍵字時，忽略遲來的建議。
            suggestions = trimmedQuery.isEmpty ? [] : suggester.results
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { suggestions = [] }
    }
}

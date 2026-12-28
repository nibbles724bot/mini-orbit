import Foundation

/// 補上 OpenStreetMap 在臺北市沒有標示的速限。
///
/// 依據「臺北市市區道路速限表」（data.gov.tw/dataset/121671）：表中列出速限不是 50 的路段，
/// 其餘為法定速限 50。表列路段視為官方資料；沒列出而採用 50 的屬於推定。
enum TaipeiSpeedLimits {
    struct Limit: Equatable {
        let value: Int
        let isEstimated: Bool
    }

    /// 只收錄整段速限單一的項目。環東大道、環河快速道路、信義快速道路等
    /// 依直線、曲線或方向而異，光看路名無法判斷，因此不列入，也不會推定為 50。
    private static let elevated = ["市民": 80, "建國": 70, "新生": 70, "基隆路": 60]
    private static let listed: [(name: String, limit: Int)] = [
        ("洲美快速道路", 80),
        ("承德路五段", 60), ("承德路六段", 60), ("承德路七段", 60),
        ("市民大道一段", 40), ("市民大道二段", 40), ("市民大道三段", 40),
        ("市民大道四段", 40), ("市民大道五段", 40), ("市民大道六段", 40),
        ("仰德大道", 40), ("格致路", 40), ("陽明路一段", 40), ("湖山路一段", 40), ("竹子湖路", 40),
        ("行義路", 40), ("泉源路", 40), ("新民路", 40), ("稻香路", 40), ("公館路", 40), ("指南路二段", 40),
        ("萬美街", 40), ("萬樂街", 40), ("萬寧街", 40), ("萬利街", 40), ("臥龍街", 40), ("和平東路四段", 40),
        ("碧山路", 40), ("舊莊街二段", 40),
    ]
    /// 表中有列、但速限依車道或路段而異的道路。
    private static let varying = ["大業路", "大度路", "堤頂大道", "環東大道", "萬壽路", "南深路", "快速", "高架"]

    static func limit(for tags: [String: String]) -> Limit? {
        // 台、臺混用；巷弄不適用主要道路的速限。
        guard let name = tags["name"]?.replacingOccurrences(of: "台", with: "臺"),
              let road = tags["highway"], !road.hasSuffix("_link"),
              !name.hasSuffix("巷"), !name.hasSuffix("弄") else { return nil }

        if name.contains("高架") {
            return elevated.first { name.contains($0.key) }.map { Limit(value: $0.value, isEstimated: false) }
        }
        let layer = tags["layer"].flatMap { Int($0) } ?? 0
        // 表列的是平面道路；同名的高架、地下道不能套用。
        if layer == 0 || name.contains("快速"), let match = listed.first(where: { name.hasPrefix($0.name) }) {
            return Limit(value: match.limit, isEstimated: false)
        }
        // 沒有劃設車道線的道路是 30，因此只推定主要道路，以及標明有兩個以上車道的次要道路。
        let lanes = tags["lanes"].flatMap { Int($0) } ?? 0
        guard layer == 0, road == "primary" || road == "secondary" || (road == "tertiary" && lanes >= 2),
              !varying.contains(where: name.contains) else { return nil }
        // 市民大道沒寫段別時，平面可能是 40 或 50。
        guard name != "市民大道" else { return nil }
        return Limit(value: 50, isEstimated: true)
    }
}

import Foundation

/// 把 MapKit 的一整句指示拆成重點，行駛中一眼就能看懂。
/// 認不出的句子（包含其他語言）整句放在 `action`，不會遺漏內容。
struct InstructionText: Equatable {
    /// 要做的動作，例如「靠左」「25號出口」。
    var action: String
    /// 要進入的道路。
    var road: String?
    /// 路標上的往向。
    var toward: String?

    init(_ instruction: String) {
        var actions: [String] = []
        for part in instruction.split(separator: "，").map(String.init) {
            if let match = part.wholeMatch(of: /[朝往](.+?)(?:前進)?/) {
                toward = String(match.1)
            } else if let match = part.wholeMatch(of: /(.*?)進入(.+)/) {
                actions.append(String(match.1))
                road = String(match.2)
            } else if let match = part.wholeMatch(of: /(.*?(?:轉|行駛))上(.+)/) {
                actions.append(String(match.1))
                road = String(match.2)
            } else if let match = part.wholeMatch(of: /從(.+出口)下交流道/) {
                actions.append(String(match.1))
            } else {
                actions.append(part)
            }
        }
        action = actions
            .map { $0.count > 2 && $0.hasSuffix("行駛") ? String($0.dropLast(2)) : $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        // 沒有動作就沒有拆解的意義，保留原句。
        if action.isEmpty {
            action = instruction
            road = nil
            toward = nil
        }
    }

    /// 最醒目的一行：優先顯示道路，其次是往向。
    var headline: String? { road ?? toward.map { "往 \($0)" } }
    /// 道路之外的往向；已經是醒目的一行時不重複。
    var detail: String? { road == nil ? nil : toward.map { "往 \($0)" } }

    /// 空間有限時的簡短說法。
    var short: String { [action, headline].compactMap { $0 }.joined(separator: " ") }

    /// 圖資的方向寫成「南S.」，語音會唸得很怪。
    static func cleaned(_ instruction: String) -> String {
        [("南", "S", "南下"), ("北", "N", "北上"), ("東", "E", "東向"), ("西", "W", "西向")]
            .reduce(instruction) { text, item in
                text.replacingOccurrences(
                    of: "\\s*\(item.0)\(item.1)\\.", with: " \(item.2)", options: .regularExpression
                )
            }
    }
}

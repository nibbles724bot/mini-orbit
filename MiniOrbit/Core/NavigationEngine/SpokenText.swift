import Foundation

/// 把畫面用的簡寫換成唸得出來的說法。
enum SpokenText {
    private static let numerals = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    static func string(_ text: String) -> String {
        text.replacing(/國\s?(\d+)/) { match -> String in
            guard let number = Int(match.1), (1...numerals.count).contains(number) else { return String(match.0) }
            return "國道\(numerals[number - 1])號"
        }
    }
}

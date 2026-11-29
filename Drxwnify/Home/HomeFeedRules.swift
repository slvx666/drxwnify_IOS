import Foundation

enum HomeFeedRules {
    static func titleKey(_ title: String) -> String {
        var value = title.lowercased()
        for separator in [" (", " - ", " ["] {
            if let range = value.range(of: separator) {
                value = String(value[..<range.lowerBound])
            }
        }
        return String(value.filter { $0.isLetter || $0.isNumber })
    }

    static func isUnheard(trackTitles: [String], heardTitles: Set<String>) -> Bool {
        let titles = Set(trackTitles.map(titleKey).filter { !$0.isEmpty })
        guard !titles.isEmpty else { return false }
        let heard = titles.filter { heardTitles.contains($0) }.count
        return heard < 3 && heard * 4 < titles.count
    }
}

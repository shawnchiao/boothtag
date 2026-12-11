import Foundation

/// Scores how well a query matches a name. Higher is better; nil means no match.
enum FuzzyMatcher {
    static func score(_ query: String, in candidate: String) -> Int? {
        let q = normalize(query)
        guard !q.isEmpty else { return 0 }
        let c = normalize(candidate)
        if c == q { return 1000 }
        if c.hasPrefix(q) { return 800 - c.count }
        if let range = c.range(of: q) {
            let atWordStart = range.lowerBound == c.startIndex || !c[c.index(before: range.lowerBound)].isLetter
            return (atWordStart ? 600 : 400) - c.distance(from: c.startIndex, to: range.lowerBound)
        }
        // Letters in order, with gaps.
        var qi = q.startIndex
        var gaps = 0
        for ch in c {
            if qi == q.endIndex { break }
            if ch == q[qi] { qi = q.index(after: qi) } else { gaps += 1 }
        }
        return qi == q.endIndex ? max(1, 200 - gaps) : nil
    }

    /// Indices of matching candidates, best first; ties keep their original order.
    static func rank(_ query: String, _ candidates: [String]) -> [Int] {
        candidates.enumerated()
            .compactMap { i, name in score(query, in: name).map { (i, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
            .map(\.0)
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }
}

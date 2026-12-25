import Foundation

/// Finds which parts of an edited list came from which parts of the old one.
enum Matching {
    /// For each new item, the index of the old one it is or was made from. Indices only go up.
    static func sources<Item: Hashable>(of new: [Item], in old: [Item], text: (Item) -> String) -> [Int?] {
        var result = [Int?](repeating: nil, count: new.count)
        for (oldGap, newGap) in gaps(old, new, matched: { result[$1] = $0 }) {
            for (from, to) in pairs(old[oldGap].map(text), new[newGap].map(text)) {
                result[newGap.lowerBound + to] = oldGap.lowerBound + from
            }
        }
        return result
    }

    /// Calls `matched` for items that stayed the same, and returns the stretches between them.
    static func gaps<Item: Hashable>(_ old: [Item], _ new: [Item], matched: (Int, Int) -> Void) -> [(old: Range<Int>, new: Range<Int>)] {
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.prefix(min(old.count, new.count) - start).count
        // Finding the difference compares items over and over, which is much faster with numbers.
        var numbers: [Item: Int] = [:]
        func numbered(_ items: ArraySlice<Item>) -> [Int] {
            items.map { item in
                if let number = numbers[item] { return number }
                numbers[item] = numbers.count
                return numbers.count - 1
            }
        }
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in numbered(new[start..<new.count - end]).difference(from: numbered(old[start..<old.count - end])) {
            switch change {
            case .remove(let offset, _, _): removed.insert(start + offset)
            case .insert(let offset, _, _): inserted.insert(start + offset)
            }
        }
        var result: [(Range<Int>, Range<Int>)] = [], from = 0, to = 0
        let kept = zip(old.indices.filter { !removed.contains($0) }, new.indices.filter { !inserted.contains($0) })
        for (a, b) in Array(kept) + [(old.count, new.count)] {
            if from < a || to < b { result.append((from..<a, to..<b)) }
            if a < old.count { matched(a, b) }
            (from, to) = (a + 1, b + 1)
        }
        return result
    }

    /// Items that share most of their words belong together. Between those, if there are as many new
    /// items as old ones, each was changed. Otherwise, they are new or gone.
    private static func pairs(_ oldTexts: [String], _ newTexts: [String]) -> [(Int, Int)] {
        // Nothing to compare, or too much.
        if oldTexts.isEmpty || newTexts.isEmpty { return [] }
        guard oldTexts.count * newTexts.count <= 250_000 else { return oldTexts.count == newTexts.count ? Array(zip(oldTexts.indices, newTexts.indices)) : [] }
        let old = oldTexts.map(words), new = newTexts.map(words)
        let oldTotals = old.map { $0.values.reduce(0, +) }, newTotals = new.map { $0.values.reduce(0, +) }
        // The best total from each pair of positions to the end.
        var best = Array(repeating: Array(repeating: 0.0, count: new.count + 1), count: old.count + 1)
        var likeness = best
        for a in old.indices.reversed() {
            for b in new.indices.reversed() {
                let total = oldTotals[a] + newTotals[b]
                // Texts of very different length cannot share more than half of their words.
                let canShare = 4 * min(oldTotals[a], newTotals[b]) > total
                let shared = canShare ? old[a].reduce(0) { $0 + min($1.value, new[b][$1.key] ?? 0) } : 0
                let value = total == 0 ? 0 : 2 * Double(shared) / Double(total)
                likeness[a][b] = value > 0.5 ? value : 0
                best[a][b] = max(best[a + 1][b], best[a][b + 1], likeness[a][b] + best[a + 1][b + 1])
            }
        }
        var alike: [(Int, Int)] = [], a = 0, b = 0
        while a < old.count, b < new.count {
            if likeness[a][b] > 0, best[a][b] == likeness[a][b] + best[a + 1][b + 1] {
                alike.append((a, b))
                (a, b) = (a + 1, b + 1)
            } else if best[a][b] == best[a + 1][b] { a += 1 } else { b += 1 }
        }
        var result: [(Int, Int)] = []
        (a, b) = (0, 0)
        for (nextA, nextB) in alike + [(old.count, new.count)] {
            if nextA - a == nextB - b { result += zip(a..<nextA, b..<nextB) }
            if nextA < old.count { result.append((nextA, nextB)) }
            (a, b) = (nextA + 1, nextB + 1)
        }
        return result
    }

    private static func words(_ text: String) -> [Substring: Int] {
        Dictionary(text.split { $0.isWhitespace }.map { ($0, 1) }, uniquingKeysWith: +)
    }
}

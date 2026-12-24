import Foundation

/// Turns text into the numbers that Laya reads. This is the byte-level BPE of ModernBERT, read from
/// a Hugging Face `tokenizer.json`.
struct Tokenizer: Sendable {
    let start: Int32, separator: Int32, mask: Int32, padding: Int32
    private let vocabulary: [String: Int32]
    /// Lower ranks are joined first.
    private let ranks: [Pair: Int]

    private struct Pair: Hashable { let left: String, right: String }
    struct Unreadable: Error {}

    init(contentsOf url: URL) throws {
        guard let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let model = json["model"] as? [String: Any], let vocabulary = model["vocab"] as? [String: Int],
              let merges = model["merges"] as? [Any], let added = json["added_tokens"] as? [[String: Any]]
        else { throw Unreadable() }
        self.vocabulary = vocabulary.mapValues(Int32.init)
        var ranks: [Pair: Int] = [:]
        for (rank, merge) in merges.enumerated() {
            // Newer files have pairs, and older ones have "a b".
            guard let pair = merge as? [String] ?? (merge as? String)?.components(separatedBy: " "), pair.count == 2 else { throw Unreadable() }
            ranks[Pair(left: pair[0], right: pair[1])] = rank
        }
        self.ranks = ranks
        func special(_ name: String) throws -> Int32 {
            guard let id = added.first(where: { $0["content"] as? String == name })?["id"] as? Int else { throw Unreadable() }
            return Int32(id)
        }
        start = try special("[CLS]")
        separator = try special("[SEP]")
        mask = try special("[MASK]")
        padding = try special("[PAD]")
    }

    func tokens(_ text: String) -> [Int32] {
        // Runs of spaces have tokens of their own, which spoken phrases never need.
        let text = text.precomposedStringWithCanonicalMapping.replacing(/\s+/, with: " ") as NSString
        return Self.pieces.matches(in: text as String, range: NSRange(location: 0, length: text.length)).flatMap { match in
            joined(text.substring(with: match.range).utf8.map { Self.letters[Int($0)] }).compactMap { vocabulary[$0] }
        }
    }

    private func joined(_ parts: [String]) -> [String] {
        var parts = parts
        while parts.count > 1 {
            var best: (index: Int, rank: Int)?
            for index in 0..<parts.count - 1 {
                if let rank = ranks[Pair(left: parts[index], right: parts[index + 1])], rank < best?.rank ?? .max { best = (index, rank) }
            }
            guard let best else { break }
            parts.replaceSubrange(best.index...best.index + 1, with: [parts[best.index] + parts[best.index + 1]])
        }
        return parts
    }

    private static let pieces = try! NSRegularExpression(pattern: #"'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"#)

    /// The visible letter that stands for each byte.
    private static let letters: [String] = {
        var next: UInt32 = 256
        return (0..<256).map { (byte: UInt32) in
            if (33...126).contains(byte) || (161...172).contains(byte) || (174...255).contains(byte) { return String(Unicode.Scalar(byte)!) }
            defer { next += 1 }
            return String(Unicode.Scalar(next)!)
        }
    }()
}

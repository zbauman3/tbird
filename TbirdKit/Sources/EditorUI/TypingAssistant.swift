import AppKit
import EditorCore

/// Decides what to change as someone types: spelling, capitals, quotes, dashes, shortcuts, links, and lists.
///
/// It only looks at text and returns changes. The text view turns each change into a command, so
/// every change is its own undo step.
struct TypingAssistant {
    struct Options: Hashable {
        var spelling = true
        var capitals = true
        var quotes = true
        var dashes = true
        var shortcuts = true
        var periods = true
        var links = true
    }

    enum Change: Hashable {
        /// Ranges are UTF-16 offsets into the text that was passed in.
        case replace(Range<Int>, String)
        case link(Range<Int>, String)
        /// Takes out the characters that stand for a list, and starts one.
        case list(Range<Int>, ListKind)
    }

    var options = Options()
    /// Quotation marks for the user's language: double, then single.
    var quotes = [("\u{201C}", "\u{201D}"), ("\u{2018}", "\u{2019}")]
    /// Short forms and what they expand to.
    var shortcuts: () -> [String: String] = { [:] }
    /// The fix for a misspelled word, if there is a confident one.
    var correction: (String) -> String? = { _ in nil }

    /// What to change after a character is typed. `text` is the paragraph up to and including it.
    func changes(afterTyping text: String) -> [Change] {
        guard let typed = text.last else { return [] }
        if text == "- " { return [.list(0..<2, .bulleted)] }
        let before = text.dropLast()
        let end = before.utf16.count
        if options.quotes, typed == "\"" || typed == "'" {
            let (open, close) = quotes[typed == "\"" ? 0 : 1]
            let opens = before.last.map { $0.isWhitespace || "([{\u{2014}\u{2013}-\u{201C}\u{2018}".contains($0) } ?? true
            return [.replace(end..<end + 1, opens ? open : close)]
        }
        if options.dashes, typed != "-", before.hasSuffix("--"), !before.hasSuffix("---") {
            return [.replace(end - 2..<end, "\u{2014}")]
        }
        if options.periods, typed == " ", before.last == " ", let letter = before.dropLast().last,
           letter.isLetter || letter.isNumber || ")\u{201D}\u{2019}".contains(letter) {
            return [.replace(end - 1..<end + 1, ". ")]
        }
        return typed.isWhitespace || ",;:!?)".contains(typed) ? changes(toLastWordOf: String(before)) : []
    }

    /// What to change in a word that was just finished at the end of `text`.
    func changes(toLastWordOf text: String) -> [Change] {
        let token = text.suffix(while: { !$0.isWhitespace })
        guard !token.isEmpty else { return [] }
        let tokenStart = text[..<token.startIndex].utf16.count
        let shortcuts = options.shortcuts ? shortcuts() : [:]
        if let expansion = shortcuts[String(token)] {
            return [.replace(tokenStart..<tokenStart + token.utf16.count, expansion)]
        }

        let isEdge: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
        let leading = token.prefix(while: isEdge)
        let word = String(token.dropFirst(leading.count).reversed().drop(while: isEdge).reversed())
        guard !word.isEmpty else { return [] }
        let start = tokenStart + leading.utf16.count
        let range = start..<start + word.utf16.count
        if options.links, let address = Self.address(in: word) { return [.link(range, address)] }
        if let expansion = shortcuts[word] { return [.replace(range, expansion)] }
        guard word.allSatisfy({ $0.isLetter || "'\u{2019}-".contains($0) }) else { return [] }

        var fixed = word
        if options.spelling, let correction = correction(word) { fixed = correction }
        // Leaves names such as "iPhone" alone.
        if options.capitals, fixed == fixed.lowercased(), Self.startsSentence(after: text[..<token.startIndex]) {
            fixed = fixed.prefix(1).uppercased() + fixed.dropFirst()
        }
        return fixed == word ? [] : [.replace(range, fixed)]
    }

    /// Making one takes far longer than using it, and this runs after every word.
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func address(in word: String) -> String? {
        // Without one of these, nothing is an address.
        guard word.utf8.contains(where: { ".:@/".utf8.contains($0) }) else { return nil }
        let whole = NSRange(location: 0, length: word.utf16.count)
        guard let match = detector?.firstMatch(in: word, range: whole), match.range == whole else { return nil }
        return LinkAddress.completed(word)
    }

    private static func startsSentence(after text: Substring) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard let previous = words.last else { return true }
        let ended = previous.reversed().drop { "\"'\u{201D}\u{2019})]".contains($0) }
        guard let mark = ended.first, ".!?".contains(mark) else { return false }
        if mark != "." { return true }
        // "e.g.", initials, and "..." do not end a sentence.
        let word = ended.dropFirst()
        let abbreviations = ["mr", "mrs", "ms", "dr", "st", "vs", "etc", "jr", "sr", "no", "approx", "prof"]
        let letters = String(word.reversed()).lowercased()
        return !word.contains(".") && word.count > 1 && !abbreviations.contains(letters)
    }
}

private extension String {
    func suffix(while matches: (Character) -> Bool) -> Substring {
        var start = endIndex
        while start > startIndex, matches(self[index(before: start)]) { start = index(before: start) }
        return self[start...]
    }
}

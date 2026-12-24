/// Finds the characters around a position, to keep the spaces between words right.
extension RichDocument {
    /// The character before a position, or `nil` at the start of a paragraph.
    public func character(before position: Int) -> Character? {
        let paragraph = paragraphs(touching: position..<position)[0]
        return position > paragraph.start ? content(in: paragraph.start..<position).text.last : nil
    }

    /// The character after a position, or `nil` at the end of a paragraph.
    public func character(after position: Int) -> Character? {
        let paragraph = paragraphs(touching: position..<position)[0]
        return position < paragraph.end ? content(in: position..<paragraph.end).text.first : nil
    }

    /// Adds a space beside the range if deleting only the range would leave one too many: two in a
    /// row, one before a period, or one at the start or end of a paragraph.
    func closingGap(around range: Range<Int>) -> Range<Int> {
        let before = character(before: range.lowerBound), after = character(after: range.upperBound)
        if after == " ", before == nil || before == " " { return range.lowerBound..<(range.upperBound + 1) }
        if before == " ", after.map({ ".,;:!?)]}”’".contains($0) }) ?? true { return (range.lowerBound - 1)..<range.upperBound }
        return range
    }

    /// The spaces that words need, so that they do not run into what is around them.
    public func spaces(for words: String, replacing range: Range<Int>) -> (before: String, after: String) {
        let before = character(before: range.lowerBound), after = character(after: range.upperBound)
        let followsWord = before.map { !$0.isWhitespace && !"([{“‘\"-—/@$".contains($0) } ?? false
        let canTouch = words.first.map { $0.isWhitespace || ".,;:!?)]}”’".contains($0) } ?? true
        let precedesWord = after.map { $0.isLetter || $0.isNumber } ?? false
        let hasSpace = words.last?.isWhitespace ?? true
        return (followsWord && !canTouch ? " " : "", precedesWord && !hasSpace ? " " : "")
    }

    /// Only text within a paragraph needs spaces.
    func spaces(for content: RichDocument, replacing range: Range<Int>) -> (before: String, after: String) {
        guard content.blocks.count == 1, case .paragraph(let paragraph) = content.blocks[0] else { return ("", "") }
        return spaces(for: paragraph.text, replacing: range)
    }

    /// Whether a range starts and ends beside words, and not inside of them.
    public func hasWholeWords(in range: Range<Int>) -> Bool {
        func isInside(_ position: Int) -> Bool {
            guard let before = character(before: position), let after = character(after: position) else { return false }
            return (before.isLetter || before.isNumber) && (after.isLetter || after.isNumber)
        }
        return !range.isEmpty && !isInside(range.lowerBound) && !isInside(range.upperBound)
    }

    /// Whether the next word is the first one of a paragraph or sentence.
    public func startsSentence(at position: Int) -> Bool {
        let paragraph = paragraphs(touching: position..<position)[0]
        guard position > paragraph.start else { return true }
        return content(in: paragraph.start..<position).text.last { !$0.isWhitespace && !"“\"‘([".contains($0) }.map { ".!?".contains($0) } ?? true
    }
}

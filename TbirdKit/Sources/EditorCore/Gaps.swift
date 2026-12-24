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
}

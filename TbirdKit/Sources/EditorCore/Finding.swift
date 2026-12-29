import Foundation

/// Text to look for.
public struct FindQuery: Hashable, Sendable {
    public var text: String
    /// Otherwise, capital letters, accents, and the shape of quotation marks make no difference: "don't" finds
    /// "Don’t".
    public var matchesCase: Bool

    public init(_ text: String, matchesCase: Bool = false) {
        self.text = text
        self.matchesCase = matchesCase
    }

    /// Some text the way it is compared. Every character stays in its place.
    fileprivate func searched(_ text: String) -> NSString {
        if matchesCase { return text as NSString }
        let result = NSMutableString(string: text)
        for (curly, straight) in [("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\"")] {
            result.replaceOccurrences(of: curly, with: straight, options: .literal, range: NSRange(location: 0, length: result.length))
        }
        return result
    }
}

/// A heading, for links to it and for moving between headings.
public struct OutlineItem: Hashable, Sendable {
    /// 1 to 6. A document title counts as level 1.
    public let level: Int
    public let title: String
    public let position: Int
}

extension RichDocument {
    /// Every place the query's text appears, in order. Matches never overlap.
    public func matches(for query: FindQuery) -> [Range<Int>] {
        guard !query.text.isEmpty else { return [] }
        let text = query.searched(text), wanted = query.searched(query.text) as String
        let options: NSString.CompareOptions = query.matchesCase ? [] : [.caseInsensitive, .diacriticInsensitive]
        var result: [Range<Int>] = []
        var start = 0
        while start < text.length {
            let found = text.range(of: wanted, options: options, range: NSRange(location: start, length: text.length - start))
            if found.location == NSNotFound || found.length == 0 { break }
            result.append(found.location..<NSMaxRange(found))
            start = NSMaxRange(found)
        }
        return result
    }

    /// The closest match on one side of a range, or else the farthest one on the other side.
    func match(for query: FindQuery, _ direction: Direction, of range: Range<Int>) -> Range<Int>? {
        guard !query.text.isEmpty else { return nil }
        let text = query.searched(text), wanted = query.searched(query.text) as String
        var options: NSString.CompareOptions = query.matchesCase ? [] : [.caseInsensitive, .diacriticInsensitive]
        if direction == .backward { options.insert(.backwards) }
        let nearby = direction == .forward ? range.upperBound..<text.length : 0..<range.lowerBound
        for part in [nearby, 0..<text.length] {
            let found = text.range(of: wanted, options: options, range: NSRange(part))
            if found.location != NSNotFound, found.length > 0 { return found.location..<NSMaxRange(found) }
        }
        return nil
    }

    /// The document's headings, in order.
    public var outline: [OutlineItem] {
        paragraphs.compactMap { item in
            let style = item.paragraph.format.style
            guard let level = style == .title ? 1 : style.headingLevel else { return nil }
            let title = item.paragraph.text.trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? nil : OutlineItem(level: level, title: title, position: item.start)
        }
    }

    /// The start of the heading an in-document link such as `#a1b2` points to.
    public func position(ofLink link: String) -> Int? {
        guard link.hasPrefix("#") else { return nil }
        let anchor = String(link.dropFirst())
        return paragraphs.first { $0.paragraph.format.anchor == anchor }?.start
    }

    /// The whole link around a position, even when its text has several formats.
    public func linkRange(at position: Int) -> Range<Int>? {
        let item = paragraph(at: position)
        var start = item.start
        var current: (link: String, range: Range<Int>)?
        for run in item.paragraph.runs {
            let end = start + run.text.utf16.count
            if let link = run.format.link, link == current?.link {
                current = (link, current!.range.lowerBound..<end)
            } else {
                if let current, current.range.contains(position) || current.range.upperBound == position { return current.range }
                current = run.format.link.map { ($0, start..<end) }
            }
            start = end
        }
        if let current, current.range.contains(position) || current.range.upperBound == position { return current.range }
        return nil
    }
}

public enum LinkAddress {
    /// Completes what someone typed, such as "example.com" or "me@example.com". Returns `nil` if it
    /// cannot be a link.
    public static func completed(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if text.hasPrefix("#") { return text }
        if let scheme = URL(string: text)?.scheme?.lowercased() {
            // Other kinds of link, such as scripts, are not safe to open with a click.
            if ["http", "https", "mailto", "tel"].contains(scheme) { return text }
            if text.contains("://") || ["javascript", "data", "file"].contains(scheme) { return nil }
        }
        // Websites have names such as "youtube.com/@name", too.
        if text.prefix(while: { !"/?#".contains($0) }).contains("@") { return "mailto:" + text }
        return text.contains(".") ? "https://" + text : nil
    }
}

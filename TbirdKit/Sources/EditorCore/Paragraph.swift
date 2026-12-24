/// A stretch of text with one format.
public struct Run: Codable, Hashable, Sendable {
    public var text: String
    public var format: TextFormat

    public init(_ text: String, _ format: TextFormat = TextFormat()) {
        self.text = text
        self.format = format
    }
}

/// A paragraph. Its text never contains a line break.
///
/// Positions are UTF-16 offsets, which match the ones AppKit uses.
public struct Paragraph: Codable, Hashable, Sendable {
    public private(set) var runs: [Run]
    public var format: ParagraphFormat

    public init(_ runs: [Run] = [], format: ParagraphFormat = ParagraphFormat()) {
        self.runs = Self.merged(runs)
        self.format = format
    }

    public init(_ text: String, format: ParagraphFormat = ParagraphFormat()) {
        self.init([Run(text)], format: format)
    }

    public var text: String { runs.map(\.text).joined() }
    public var length: Int { runs.reduce(0) { $0 + $1.text.utf16.count } }

    /// Returns the runs inside a range, cutting runs at its edges.
    public func runs(in range: Range<Int>) -> [Run] {
        var result: [Run] = []
        var start = 0
        for run in runs {
            let end = start + run.text.utf16.count
            let lower = max(range.lowerBound, start), upper = min(range.upperBound, end)
            if lower < upper {
                let from = String.Index(utf16Offset: lower - start, in: run.text)
                let to = String.Index(utf16Offset: upper - start, in: run.text)
                result.append(Run(String(run.text[from..<to]), run.format))
            }
            start = end
        }
        return result
    }

    /// The same text for use in a paragraph with another style, with the look that came from this
    /// paragraph's style set directly.
    func withLook(for style: NamedStyle) -> Paragraph {
        guard style != format.style else { return self }
        let base = format.style.textFormat
        return Paragraph(runs.map { run in
            var run = run
            run.format.bold = run.format.bold ?? base.bold
            run.format.italic = run.format.italic ?? base.italic
            run.format.fontSize = run.format.fontSize ?? base.fontSize
            run.format.color = run.format.color ?? base.color
            return run
        }, format: format)
    }

    /// Changes the runs inside a range.
    mutating func transform(_ range: Range<Int>, _ change: (inout Run) -> Void) {
        let middle = runs(in: range).map { run in
            var run = run
            change(&run)
            return run
        }
        runs = Self.merged(runs(in: 0..<range.lowerBound) + middle + runs(in: range.upperBound..<length))
    }

    /// Joins neighbors that share a format and removes empty runs.
    private static func merged(_ runs: [Run]) -> [Run] {
        runs.reduce(into: []) { result, run in
            if run.text.isEmpty { return }
            if result.last?.format == run.format {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
    }
}

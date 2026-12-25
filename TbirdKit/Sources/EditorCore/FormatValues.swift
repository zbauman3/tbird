// What modules for outside formats need to read and write values.

extension Double {
    /// Reads a number from a file. Files can hold "nan", "inf", and numbers too large for any text,
    /// which would do damage much later, so these count as missing.
    public init?(inFile text: (some StringProtocol)?) {
        guard let text, let value = Double(text), abs(value) < 10_000_000 else { return nil }
        self = value
    }
}

extension DocumentColor {
    /// Reads "RRGGBB". Returns `nil` for anything else.
    public init?(hex: (some StringProtocol)?) {
        guard let hex, hex.count == 6, hex.allSatisfy(\.isHexDigit), let value = Int(hex, radix: 16) else { return nil }
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    /// "RRGGBB"
    public var hex: String {
        [red, green, blue].map { part in
            let digits = String(Int((min(max(part, 0), 1) * 255).rounded()), radix: 16, uppercase: true)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }
}

// A tbird paragraph cannot hold a line break, so each line of an outside paragraph gets its own.

extension [Run] {
    /// The runs of each line, without the breaks between them.
    public var lines: [[Run]] {
        var result: [[Run]] = [[]]
        for run in self {
            for (index, part) in run.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                if index > 0 { result.append([]) }
                if !part.isEmpty { result[result.count - 1].append(Run(String(part), run.format)) }
            }
        }
        return result
    }
}

extension ParagraphFormat {
    /// The format for the lines after the first one. In a list, they line up with the first one, without a marker.
    public var forLaterLines: ParagraphFormat {
        var format = self
        format.anchor = nil
        if format.list != nil {
            format.list = nil
            format.indent = Swift.min(format.indent + 1, Self.maximumIndent)
        }
        return format
    }
}

extension Paragraph {
    /// Points links to other places in the document to the anchor that `resolve` returns for a name.
    /// A link without one becomes ordinary text.
    public func resolvingInternalLinks(_ resolve: (String) -> String?) -> Paragraph {
        Paragraph(runs.map { run in
            var run = run
            if let link = run.format.link, link.hasPrefix("#") { run.format.link = resolve(String(link.dropFirst())).map { "#" + $0 } }
            return run
        }, format: format)
    }
}

extension String {
    /// The text with a space for each line break, because a paragraph cannot hold any.
    public var withoutLineBreaks: String {
        // Nearly no text has any, and looking at characters takes far longer.
        let hasBreak = unicodeScalars.contains { (0xA...0xD).contains($0.value) || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029 }
        return hasBreak ? String(map { $0.isNewline ? " " : $0 }) : self
    }
}

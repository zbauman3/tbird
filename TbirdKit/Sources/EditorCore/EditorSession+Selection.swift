/// What is selected, and how it looks.
extension EditorSession {
    public var selectedText: String {
        document.content(in: selection).text
    }

    public var selectedParagraphs: [LocatedParagraph] {
        document.paragraphs(touching: selection)
    }

    /// The format of the selection's first character, or of the next typed text.
    /// It includes only what was set directly, not what comes from the paragraph style.
    public var directFormat: TextFormat {
        if selection.isEmpty { return pendingFormat ?? inheritedFormat }
        var first: TextFormat?
        _ = hasSelectedText { format, _ in
            first = format
            return true
        }
        return first ?? TextFormat()
    }

    /// The format of the selection's last character, without its link.
    public var formatAtSelectionEnd: TextFormat {
        let item = document.paragraph(at: selection.upperBound), offset = selection.upperBound - item.start
        guard !selection.isEmpty, offset > 0 else { return directFormat }
        var format = item.paragraph.textFormat(at: offset - 1)
        format.link = nil
        return format
    }

    /// The format as it appears, including the paragraph style.
    public var visibleFormat: TextFormat {
        directFormat.filled(from: firstParagraph.paragraph.format.style.textFormat)
    }

    public func isOn(_ toggle: TextToggle) -> Bool {
        if selection.isEmpty { return toggle.isOn(in: visibleFormat) }
        var hasText = false
        let hasOther = hasSelectedText { format, style in
            hasText = true
            return !toggle.isOn(in: format.filled(from: style.textFormat))
        }
        return hasText && !hasOther
    }

    /// Whether all of the selected text already looks the way a change would make it, by itself or because
    /// of the style of its paragraph. `isActive` only knows what was set on the text itself.
    public func isVisible(_ change: TextFormatChange) -> Bool {
        func looksSame(_ format: TextFormat) -> Bool {
            var changed = format
            change.apply(to: &changed)
            return changed == format
        }
        return looksSame(visibleFormat) && !hasSelectedText { format, style in !looksSame(format.filled(from: style.textFormat)) }
    }

    /// The address of the link the selection starts in.
    public var selectedLink: String? {
        // Text right after a link is not part of it.
        guard selection.isEmpty else { return directFormat.link }
        guard let range = document.linkRange(at: selection.lowerBound) else { return nil }
        return document.textFormat(at: range.lowerBound).link
    }

    /// The whole link that the cursor or all of the selection is in.
    public var linkAroundSelection: Range<Int>? {
        guard !selection.isEmpty else { return document.linkRange(at: selection.lowerBound) }
        // Between two links, this is the second one.
        guard let link = document.linkRange(at: selection.lowerBound + 1) else { return nil }
        return link.lowerBound <= selection.lowerBound && link.upperBound >= selection.upperBound ? link : nil
    }

    /// The table cells the selection touches, or `nil` when it is not inside one table.
    public var selectedCells: (block: Int, rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        guard firstParagraph.location.isInTable else { return nil }
        var block: Int?, rows: [Int] = [], columns: [Int] = []
        for item in selectedParagraphs {
            guard case .cell(let itemBlock, let row, let column, _) = item.location, block ?? itemBlock == itemBlock else { return nil }
            block = itemBlock
            rows.append(row)
            columns.append(column)
        }
        guard let block else { return nil }
        return (block, rows.min()!...rows.max()!, columns.min()!...columns.max()!)
    }

    /// The paragraph that the selection starts in. Much faster than asking for all of them.
    public var firstParagraph: LocatedParagraph { document.paragraph(at: selection.lowerBound) }

    /// Whether any selected text has a format that fits. Goes through them in order, and stops at the first.
    private func hasSelectedText(where fits: (TextFormat, NamedStyle) -> Bool) -> Bool {
        let paragraphs = document.paragraphs
        for item in paragraphs[paragraphs.firstIndex { $0.end >= selection.lowerBound }...] where !selection.isEmpty {
            if item.start >= selection.upperBound { break }
            let local = max(selection.lowerBound - item.start, 0)..<max(min(selection.upperBound, item.end) - item.start, 0)
            if item.paragraph.hasText(in: local, where: { fits($0, item.paragraph.format.style) }) { return true }
        }
        return false
    }

    /// Typed text looks like the text before the cursor, except that links do not grow at their end.
    var inheritedFormat: TextFormat {
        let item = firstParagraph, offset = selection.lowerBound - item.start
        let after = offset < item.length ? item.paragraph.textFormat(at: offset) : nil
        var format = offset > 0 ? item.paragraph.textFormat(at: offset - 1) : after ?? TextFormat()
        if format.link != after?.link || offset == 0 { format.link = nil }
        return format
    }
}

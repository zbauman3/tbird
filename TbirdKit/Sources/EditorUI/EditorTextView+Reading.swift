import AppKit

/// A line of text on screen, and how far below the top of the writing area it is.
struct ReadingPlace {
    /// A character of the line.
    var position: Int
    let distance: CGFloat
}

/// Keeps text where someone is reading it, while something changes what is above, such as an AI app, larger text, or a
/// narrower window.
extension EditorTextView {
    /// The first whole line on screen. At the start of the document there is nothing above, so this is `nil`.
    var readingPlace: ReadingPlace? {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0, let top = topOnScreen, top > textContainerOrigin.y else { return nil }
        var line = NSRange()
        var frame = layoutManager.lineFragmentRect(
            forGlyphAt: layoutManager.glyphIndex(for: NSPoint(x: 0, y: top - textContainerOrigin.y), in: textContainer), effectiveRange: &line)
        if frame.minY + textContainerOrigin.y < top, NSMaxRange(line) < layoutManager.numberOfGlyphs {
            frame = layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(line), effectiveRange: &line)
        }
        return ReadingPlace(position: layoutManager.characterIndexForGlyph(at: line.location), distance: frame.minY + textContainerOrigin.y - top)
    }

    /// Scrolls so that a line is as far from the top as it was.
    func keep(_ place: ReadingPlace) {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0, let top = topOnScreen else { return }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(place.position, storage.length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + textContainerOrigin.y
        let move = line - place.distance - top
        guard abs(move) >= 1 else { return }
        // The view only gets taller once the text further down has its layout.
        let area = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: move - textContainerOrigin.y)
        layoutManager.ensureLayout(forBoundingRect: area, in: textContainer)
        scroll(NSPoint(x: visibleRect.minX, y: visibleRect.minY + move))
    }

    /// Where the writing area starts below the bars, which cover a part of the text.
    private var topOnScreen: CGFloat? {
        guard let scrollView = enclosingScrollView else { return nil }
        return scrollView.contentView.bounds.minY + scrollView.contentView.contentInsets.top
    }
}

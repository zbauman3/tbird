import AppKit
import EditorCore

/// Draws list markers in the space before each list item.
final class EditorLayoutManager: NSLayoutManager {
    /// The marker for an empty last line, which has no character to carry one.
    var lastLineMarker: MarkerBox?
    var lastLineFont: NSFont?
    /// How an empty last line looks. The system lays it out like the text at the cursor, which can be
    /// in another paragraph.
    var lastLineAttributes: [NSAttributedString.Key: Any]? {
        didSet {
            guard !(lastLineAttributes as NSDictionary? ?? [:]).isEqual(oldValue as NSDictionary? ?? [:]) else { return }
            // The last line is laid out again along with the character before it.
            guard let length = textStorage?.length, length > 0 else { return }
            invalidateLayout(forCharacterRange: NSRange(location: length - 1, length: 1), actualCharacterRange: nil)
        }
    }

    override init() {
        super.init()
        typesetter = LastLineTypesetter()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        let glyphsToShow = withoutHiddenRows(glyphsToShow, drawnAt: origin)
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        // Unlike `string`, this makes no copy.
        let text = storage.mutableString
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.listMarker, in: characters) { value, range, _ in
            guard let box = value as? MarkerBox else { return }
            var position = range.location
            while position < NSMaxRange(range) {
                let paragraph = text.paragraphRange(for: NSRange(location: position, length: 0))
                if paragraph.location >= characters.location, let line = firstLine(ofParagraphAt: paragraph.location) {
                    let font = storage.attribute(.font, at: paragraph.location, effectiveRange: nil) as? NSFont
                    let baseline: CGFloat?
                    if text.character(at: paragraph.location) == 10 {
                        // The system puts a line break without text lower than it puts text.
                        baseline = font.map { baselineOfText(in: line, font: $0) }
                    } else {
                        let glyph = glyphIndexForCharacter(at: paragraph.location)
                        baseline = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + self.location(forGlyphAt: glyph).y
                    }
                    draw(box, before: line.offsetBy(dx: origin.x, dy: origin.y), baseline: baseline.map { $0 + origin.y }, font: font)
                }
                position = NSMaxRange(paragraph)
            }
        }
        if NSMaxRange(characters) == storage.length { drawLastLineMarker(at: origin) }
    }

    /// The view calls this itself for an empty document, which has no glyphs to draw.
    func drawLastLineMarker(at origin: NSPoint) {
        guard let lastLineMarker, let line = emptyLastLine else { return }
        let baseline = lastLineFont.map { baselineOfText(in: line, font: $0) + origin.y }
        draw(lastLineMarker, before: line.offsetBy(dx: origin.x, dy: origin.y), baseline: baseline, font: lastLineFont)
    }

    /// Where the baseline of text would be on a line that has none yet.
    private func baselineOfText(in line: NSRect, font: NSFont) -> CGFloat {
        line.maxY - defaultLineHeight(for: font) + defaultBaselineOffset(for: font)
    }

    /// Where text would start on an empty last line. Unlike the place of a character, the system's
    /// rectangle leaves out the padding at the side.
    private var emptyLastLine: NSRect? {
        guard let container = extraLineFragmentTextContainer else { return nil }
        return extraLineFragmentUsedRect.offsetBy(dx: container.lineFragmentPadding, dy: 0)
    }

    /// The text view asks what is in the part that it has to draw. The system only looks at text there, and only at what is
    /// laid out so far. So it can miss a row of a table, or some of its cells, when the part has none of their text. Their
    /// borders still have to be drawn.
    override func glyphRange(forBoundingRect bounds: NSRect, in container: NSTextContainer) -> NSRange {
        let glyphs = super.glyphRange(forBoundingRect: bounds, in: container)
        guard let rows = glyphsOfTableRows(in: bounds) else { return glyphs }
        return glyphs.length > 0 ? glyphs.union(rows) : rows
    }

    /// Where the text container is being drawn, which differs between the window and paper.
    private var drawingOrigin = NSPoint.zero

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        drawingOrigin = origin
        super.drawBackground(forGlyphRange: withoutHiddenRows(glyphsToShow, drawnAt: origin), at: origin)
    }

    /// Draws highlights only behind the text, and keeps selected text readable. Text on a highlight or a colored cell is black or white to suit
    /// that color, not the window, so the selection behind it has to suit the text too.
    override func fillBackgroundRectArray(
        _ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor
    ) {
        if isHighlight(charRange, color) {
            color.setFill()
            return textRects(for: charRange, endsWithText: true).forEach { $0.fill() }
        }
        super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
        // Cell colors and borders are drawn here too, and must be left alone.
        guard Self.isSelectionColor(color), let storage = textStorage else { return }
        storage.enumerateAttributes(in: charRange) { attributes, range, _ in
            guard let appearance = Self.selectionAppearance(for: attributes) else { return }
            appearance.performAsCurrentDrawingAppearance {
                color.setFill()
                // Whole points, so no line of the first color shows at the edges.
                let isHighlighted = attributes[.backgroundColor] != nil
                for rect in textRects(for: range, endsWithText: isHighlighted) { NSIntegralRectWithOptions(rect, .alignAllEdgesOutward).fill() }
            }
        }
        color.setFill()
    }

    /// Whether the color comes from the text's own highlight. A cell's text always ends with a line
    /// break, which has no highlight, so this is never true for the color of a cell.
    private func isHighlight(_ range: NSRange, _ color: NSColor) -> Bool {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return false }
        var covered = NSRange()
        let highlight = storage.attribute(.backgroundColor, at: range.location, longestEffectiveRange: &covered, in: range)
        return covered == range && (highlight as? NSColor) == color
    }

    /// The space behind some text, where it is being drawn. The system's own rectangles reach to the
    /// margin on every line that the text continues past, unless they have to end with the text.
    private func textRects(for range: NSRange, endsWithText: Bool) -> [NSRect] {
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var result: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphs) { _, used, container, line, _ in
            guard let part = line.intersection(glyphs), part.length > 0 else { return }
            let origin = self.drawingOrigin
            self.enumerateEnclosingRects(
                forGlyphRange: part, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container
            ) { rect, _ in
                let left = endsWithText ? max(rect.minX, used.minX) : rect.minX
                let right = endsWithText ? min(rect.maxX, used.maxX) : rect.maxX
                guard right > left else { return }
                let rect = NSRect(x: left + origin.x, y: used.minY + origin.y, width: right - left, height: used.height)
                result.append(rect)
            }
        }
        return result
    }

    /// The system has several selection colors, for active and inactive windows.
    private static func isSelectionColor(_ color: NSColor) -> Bool {
        guard color.type == .catalog else { return false }
        return [
            NSColor.selectedTextBackgroundColor, .unemphasizedSelectedTextBackgroundColor,
            .selectedContentBackgroundColor, .unemphasizedSelectedContentBackgroundColor,
        ].contains { $0.colorNameComponent == color.colorNameComponent }
    }

    /// The appearance whose selection color suits text on a color of its own, or `nil` for other text.
    static func selectionAppearance(for attributes: [NSAttributedString.Key: Any]) -> NSAppearance? {
        let cell = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last
        guard attributes[.backgroundColor] != nil || cell?.backgroundColor != nil,
              let text = (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.genericGray) else { return nil }
        return NSAppearance(named: text.whiteComponent < 0.5 ? .aqua : .darkAqua)
    }

    /// The space a paragraph's checkbox takes, in text container coordinates.
    func markerRect(forParagraphAt location: Int) -> NSRect? {
        let line: NSRect? = if location == textStorage?.length {
            emptyLastLine
        } else {
            firstLine(ofParagraphAt: location)
        }
        return line.map {
            NSRect(x: $0.minX - DocumentRenderer.indentWidth, y: $0.minY, width: DocumentRenderer.indentWidth, height: $0.height)
        }
    }

    /// Where the first line's text starts, with the height of the line.
    private func firstLine(ofParagraphAt location: Int) -> NSRect? {
        let glyph = glyphIndexForCharacter(at: location)
        guard glyph < numberOfGlyphs else { return nil }
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let used = lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let x = line.minX + self.location(forGlyphAt: glyph).x
        return NSRect(x: x, y: used.minY, width: max(used.maxX - x, 0), height: used.height)
    }

    private func draw(_ box: MarkerBox, before line: NSRect, baseline: CGFloat? = nil, font: NSFont?) {
        let size = font?.pointSize ?? 14
        if case .checkbox(let isChecked) = box.marker {
            let side = size * 1.05
            let rect = NSRect(x: line.minX - side - 8, y: line.midY - side / 2 + 1, width: side, height: side)
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 3, yRadius: 3)
            path.lineWidth = 1.5
            if isChecked {
                NSColor.controlAccentColor.setFill()
                path.fill()
                let check = NSBezierPath()
                check.move(to: NSPoint(x: rect.minX + side * 0.27, y: rect.midY + side * 0.03))
                check.line(to: NSPoint(x: rect.minX + side * 0.43, y: rect.midY + side * 0.2))
                check.line(to: NSPoint(x: rect.minX + side * 0.74, y: rect.midY - side * 0.2))
                check.lineWidth = 1.6
                check.lineCapStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            } else {
                box.color.withAlphaComponent(0.6).setStroke()
                path.stroke()
            }
            return
        }
        let text = NSAttributedString(string: box.marker.text, attributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: box.color,
        ])
        let bounds = text.size()
        // Line the marker up with the text beside it, even when they use different fonts.
        let top = baseline.map { $0 - NSFont.systemFont(ofSize: size).ascender } ?? line.maxY - bounds.height
        text.draw(at: NSPoint(x: line.minX - bounds.width - 8, y: top))
    }
}

private final class LastLineTypesetter: NSATSTypesetter {
    override var attributesForExtraLineFragment: [NSAttributedString.Key: Any] {
        (layoutManager as? EditorLayoutManager)?.lastLineAttributes ?? super.attributesForExtraLineFragment
    }
}

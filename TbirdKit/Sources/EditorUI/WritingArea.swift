import AppKit

/// The column that text is written in, and the darker space beside it in wide windows. The column has no top
/// or bottom, because documents have no pages.
enum WritingArea {
    static let maximumTextWidth: CGFloat = 720
    /// Space between the text and the edge of the column: about 5 letters of normal text. Like the text, it
    /// grows with the zoom.
    static let padding: CGFloat = 36

    /// Darker than the text background in light and in dark mode, so that the column stands out in both.
    static let surroundings = NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let hasMoreContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return if isDark { NSColor(white: hasMoreContrast ? 0 : 0.07, alpha: 1) } else { NSColor(white: hasMoreContrast ? 0.85 : 0.94, alpha: 1) }
    }

    /// Where the column starts and ends in a view of some width. In a narrow one, it is all there is.
    static func column(inWidth width: CGFloat) -> ClosedRange<CGFloat> {
        let margin = max(0, ((width - maximumTextWidth) / 2 - padding).rounded())
        return margin...max(margin, width - margin)
    }

    /// Draws the space beside the column of a text view that is `width` wide and starts at zero.
    static func drawSurroundings(in rect: NSRect, width: CGFloat) {
        let column = column(inWidth: width)
        surroundings.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: column.lowerBound - rect.minX, height: rect.height).fillIfVisible()
        NSRect(x: column.upperBound, y: rect.minY, width: rect.maxX - column.upperBound, height: rect.height).fillIfVisible()
    }
}

extension NSRect {
    fileprivate func fillIfVisible() { if width > 0, height > 0 { fill() } }
}

/// Goes on with the column where the text view ends, such as behind the title bar and while bouncing.
final class WritingAreaClipView: NSClipView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let documentView { WritingArea.drawSurroundings(in: dirtyRect, width: documentView.frame.width) }
    }
}

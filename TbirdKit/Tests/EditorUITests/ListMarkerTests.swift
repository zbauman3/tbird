import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// A list marker must not move when the first letter of its item is typed.
@MainActor
@Suite struct ListMarkerTests {
    /// Where the marker of a paragraph is drawn, from the top of the view, in pixels.
    private func marker(of paragraph: Int, in session: EditorSession) throws -> ClosedRange<Int> {
        let controller = EditorViewController(session: session), view = controller.textView
        view.appearance = NSAppearance(named: .aqua)
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let layout = try #require(view.layoutManager as? EditorLayoutManager)
        layout.ensureLayout(for: try #require(view.textContainer))
        let line = try #require(layout.markerRect(forParagraphAt: session.document.paragraphs[paragraph].start))
            .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / view.bounds.width
        let rows = try (Int((line.minY - 12) * scale)..<Int((line.maxY + 12) * scale)).filter { y in
            try (Int(line.minX * scale)..<Int((line.maxX - 4) * scale)).contains { x in
                try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)).brightnessComponent < 0.5
            }
        }
        return try #require(rows.first)...(try #require(rows.last))
    }

    @Test(arguments: [ListKind.bulleted, .numbered, .checklist], [nil, 1.0, 2.0])
    func markersStayInPlaceWhenTypingStarts(kind: ListKind, lineSpacing: Double?) throws {
        // A line on its own, the last of several, and one in the middle.
        for (text, paragraph) in [("", 0), ("One\n", 1), ("One\n\nThree", 1)] {
            for style in [NamedStyle.normal, .heading1] {
                let session = EditorSession(document: RichDocument(text: text))
                for item in session.document.paragraphs {
                    session.perform(.select(item.range))
                    for change in [.style(style), .list(kind), .lineSpacing(lineSpacing)] as [ParagraphChange] {
                        session.perform(.formatParagraphs(change))
                    }
                }
                let position = session.document.paragraphs[paragraph].start
                for isAtCursor in paragraph == 0 ? [true] : [true, false] {
                    session.perform(.select(isAtCursor ? position..<position : 0..<0))
                    let empty = try marker(of: paragraph, in: session)
                    session.perform(.select(position..<position))
                    session.perform(.insertText("x"))
                    let filled = try marker(of: paragraph, in: session)
                    session.perform(.undo)
                    #expect(abs(empty.lowerBound - filled.lowerBound) <= 1 && abs(empty.upperBound - filled.upperBound) <= 1,
                            "\(text.debugDescription) \(style) cursor \(isAtCursor): \(empty) \(filled)")
                }
            }
        }
    }

    /// Clicking into an empty item once took away its indent, and its marker with it.
    @Test func emptyItemsKeepTheirIndentWhenClicked() throws {
        let session = EditorSession(document: RichDocument(text: "One\n"))
        let controller = EditorViewController(session: session), view = controller.textView
        let layout = try #require(view.layoutManager as? EditorLayoutManager), container = try #require(view.textContainer)
        func marker() -> NSRect? {
            layout.ensureLayout(for: container)
            return layout.markerRect(forParagraphAt: 4)
        }
        /// The system sets the selection when the mouse goes down, and again when it goes up.
        func click(at position: Int) {
            for isDown in [true, false] {
                view.setSelectedRanges([NSValue(range: NSRange(location: position, length: 0))], affinity: .downstream, stillSelecting: isDown)
            }
        }
        session.perform(.select(4..<4))
        session.perform(.toggleList(.bulleted))
        let before = try #require(marker())
        for position in [1, 4, 4] {
            click(at: position)
            #expect(marker() == before)
        }
        // Accents and spoken words get this look.
        let style = try #require(view.typingAttributes[.paragraphStyle] as? NSParagraphStyle)
        #expect(style.headIndent > 0)
        #expect(session.document.paragraphs[1].paragraph.format.list?.kind == .bulleted)
    }

    /// Counts how often lines have to be laid out again, which makes the cursor jump and blink.
    private final class LayoutCounter: NSObject, NSLayoutManagerDelegate {
        var count = 0
        func layoutManagerDidInvalidateLayout(_ sender: NSLayoutManager) { count += 1 }
    }

    @Test func clickingDoesNotMoveAnEmptyLastItem() throws {
        let session = EditorSession(document: RichDocument(text: "One\n"))
        let controller = EditorViewController(session: session), view = controller.textView
        let window = NSWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 900, height: 500))
        let layout = try #require(view.layoutManager as? EditorLayoutManager), container = try #require(view.textContainer)
        session.perform(.select(4..<4))
        session.perform(.toggleList(.bulleted))
        layout.ensureLayout(for: container)
        let counter = LayoutCounter()
        layout.delegate = counter
        for position in [1, 4, 4] {
            for isDown in [true, false] {
                view.setSelectedRanges([NSValue(range: NSRange(location: position, length: 0))], affinity: .downstream, stillSelecting: isDown)
                #expect(counter.count == 0, "\(position) \(isDown)")
                counter.count = 0
                layout.ensureLayout(for: container)
            }
        }
    }
}

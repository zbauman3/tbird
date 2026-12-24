import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
private func editor() throws -> (EditorSession, EditorViewController, EditorTextView) {
    let session = EditorSession(document: RichDocument([
        .paragraph(Paragraph("Top", format: ParagraphFormat(style: .heading1))),
        .paragraph(Paragraph("milk", format: ParagraphFormat(list: ListItem(.checklist, isChecked: true)))),
        .paragraph(Paragraph("Later", format: ParagraphFormat(style: .heading2))),
        .paragraph(Paragraph("text")),
    ]))
    let controller = EditorViewController(session: session)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    return (session, controller, view)
}

@MainActor
@Test func voiceOverHearsMarkersAndCanCheckItems() throws {
    let (session, controller, view) = try editor()
    let text = try #require(view.accessibilityAttributedString(for: NSRange(location: 2, length: 8)))
    #expect(text.string == "p\nmilk\nL")
    #expect((text.attribute(.accessibilityListItemPrefix, at: 3, effectiveRange: nil) as? NSAttributedString)?.string == "checked")
    #expect(text.attribute(.accessibilityListItemPrefix, at: 0, effectiveRange: nil) == nil)
    session.perform(.select(5..<5))
    let action = try #require(view.accessibilityCustomActions()?.first { $0.name == "Mark as not checked" })
    #expect(action.handler?() == true)
    #expect(session.document.paragraphs[1].paragraph.format.list?.isChecked == false)
    withExtendedLifetime(controller) {}
}

@MainActor
@Test func voiceOverMovesBetweenHeadings() throws {
    let (_, controller, view) = try editor()
    let rotor = try #require(view.accessibilityCustomRotors().first { $0.type == .heading })
    let search = NSAccessibilityCustomRotor.SearchParameters()
    search.searchDirection = .next
    let first = try #require(view.rotor(rotor, resultFor: search))
    #expect(first.targetRange == NSRange(location: 0, length: 3))
    search.currentItem = first
    let second = try #require(view.rotor(rotor, resultFor: search))
    #expect(second.customLabel == "Later")
    search.currentItem = second
    #expect(view.rotor(rotor, resultFor: search) == nil)
    withExtendedLifetime(controller) {}
}

@MainActor
@Test func zoomRewrapsTextAndStopsAtItsLimits() throws {
    let name = "tbird-zoom-tests"
    EditorSettings.store = try #require(UserDefaults(suiteName: name))
    defer {
        EditorSettings.store.removePersistentDomain(forName: name)
        EditorSettings.store = .standard
    }
    let (_, controller, view) = try editor()
    let window = NSWindow(contentViewController: controller)
    window.setContentSize(NSSize(width: 800, height: 500))
    window.layoutIfNeeded()
    #expect(abs(view.frame.width - 800) < 20)
    controller.zoom = 2
    window.layoutIfNeeded()
    #expect(abs(view.frame.width - 400) < 20)
    for _ in 0..<20 { controller.zoomIn(nil) }
    #expect(controller.zoom == 4)
    for _ in 0..<20 { controller.zoomOut(nil) }
    #expect(controller.zoom == 0.5)
    controller.zoomToActualSize(nil)
    #expect(controller.zoom == 1)
    let scrollView = try #require(controller.view as? NSScrollView)
    scrollView.magnification = 1.5
    NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    #expect(EditorSettings.store.double(forKey: "Zoom") == 1.5, "Pinching counts, too")
}

@MainActor
@Test func selectionSuitsTextOnItsOwnColor() throws {
    var pale = CellFormat(), dark = CellFormat()
    pale.background = DocumentColor(red: 0.85, green: 0.92, blue: 1)
    dark.background = DocumentColor(red: 0.1, green: 0.1, blue: 0.3)
    let session = EditorSession(document: RichDocument([
        .table(Table(cells: [[Cell([Paragraph("a")], format: pale), Cell([Paragraph("b")], format: dark), Cell([Paragraph("c")])]])),
        .paragraph(Paragraph("text")),
    ]))
    let controller = EditorViewController(session: session)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    let storage = try #require(view.textStorage)
    func appearance(at position: Int) -> NSAppearance.Name? {
        EditorLayoutManager.selectionAppearance(for: storage.attributes(at: position, effectiveRange: nil))?.name
    }
    #expect(appearance(at: 0) == .aqua)
    #expect(appearance(at: 2) == .darkAqua)
    #expect(appearance(at: 4) == nil)
    #expect(appearance(at: 6) == nil)
    withExtendedLifetime(controller) {}
}

/// Draws a pale cell for real, because borders and selections go through the same drawing method.
@MainActor
@Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
func onlySelectedCellsLookSelected(appearance: NSAppearance.Name) throws {
    var pale = CellFormat()
    pale.background = DocumentColor(red: 0.8, green: 1, blue: 0.7)
    let session = EditorSession(document: RichDocument([
        .table(Table(cells: [[Cell([Paragraph("")], format: pale), Cell([Paragraph("b")])]])),
        .paragraph(Paragraph("text")),
    ]))
    let controller = EditorViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.appearance = NSAppearance(named: appearance)
    window.setContentSize(NSSize(width: 800, height: 400))
    window.layoutIfNeeded()
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    let layout = try #require(view.layoutManager)

    /// The color in the middle of the empty pale cell.
    func middle() throws -> NSColor {
        let line = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let point = NSPoint(x: line.midX + view.textContainerOrigin.x, y: line.midY + view.textContainerOrigin.y)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        return try #require(bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB))
    }
    session.perform(.select(5..<5))
    let plain = try middle()
    #expect(plain.greenComponent - plain.blueComponent > 0.2)
    session.perform(.selectAll)
    let selected = try middle()
    #expect(selected.greenComponent - selected.blueComponent < 0.2)
    // The text in this cell is black, so the selection behind it has to be light.
    #expect(selected.brightnessComponent > 0.6)
}

/// A highlight ends with its text, even at the end of a paragraph or where a line wraps.
@MainActor
@Test func highlightsEndWithTheText() throws {
    let long = Array(repeating: "word", count: 60).joined(separator: " ")
    let session = EditorSession(document: RichDocument(text: "whole line\n\(long)\nend"))
    let controller = EditorViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    window.appearance = NSAppearance(named: .aqua)
    window.setContentSize(NSSize(width: 800, height: 400))
    window.layoutIfNeeded()
    session.perform(.select(0..<(11 + long.utf16.count)))
    session.perform(.formatText(.highlight(NamedColor.highlight[0].color)))
    session.perform(.select(session.document.length..<session.document.length))
    let view = controller.textView
    let layout = try #require(view.layoutManager)
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    func isYellow(_ x: CGFloat, _ y: CGFloat) throws -> Bool {
        let point = NSPoint(x: x + view.textContainerOrigin.x, y: y + view.textContainerOrigin.y)
        let color = try #require(bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB))
        return color.redComponent - color.blueComponent > 0.2
    }
    for position in [0, 11] {
        let used = layout.lineFragmentUsedRect(forGlyphAt: position, effectiveRange: nil)
        let line = layout.lineFragmentRect(forGlyphAt: position, effectiveRange: nil)
        #expect(line.maxX - used.maxX > 4)
        #expect(try isYellow(used.minX + 7, used.minY + 2))
        #expect(try !isYellow(used.maxX + 2, used.midY))
        #expect(try !isYellow(line.maxX - 2, used.midY))
    }
}

import AppKit
import EditorCore
import SwiftUI
import Testing
@testable import EditorUI

@MainActor
private func descendants<View: NSView>(_ type: View.Type, of view: NSView) -> [View] {
    ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { descendants(type, of: $0) }
}

@MainActor private let menus = BarControl.all.compactMap(\.menu)

@MainActor
@Suite struct FormatBarTests {
    let session: EditorSession
    let editor: EditorViewController
    let bar: FormatBarController
    var model: FormatBarModel { bar.model }

    init() {
        session = EditorSession(document: RichDocument(text: "one two"))
        editor = EditorViewController(session: session)
        bar = FormatBarController(editor: editor)
    }

    private func window(width: CGFloat) -> NSWindow {
        let window = NSWindow(contentViewController: editor)
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        window.addTitlebarAccessoryViewController(bar)
        window.setContentSize(NSSize(width: width, height: 500))
        window.layoutIfNeeded()
        return window
    }

    /// Everything in the Format menu can also be reached from the controls in the window.
    @Test func offersTheWholeFormatMenu() {
        var offered = Set(FormatBarModel.buttons).union(menus.flatMap(\.items).compactMap { if case .command(let command) = $0.job { command } else { nil } })
        if BarControl.all.contains(where: { if case .paragraphStyle = $0 { true } else { false } }) {
            offered.formUnion(NamedStyle.allCases.map { .formatParagraphs(.style($0)) })
        }
        for item in CommandMenus.format().items {
            guard case .command(let command) = item.job else { continue }
            #expect(offered.contains(command), "\(item.title)")
        }
    }

    /// A missing symbol name gives an item with no picture, which is easy to miss.
    @Test func picturesExist() {
        for symbol in BarControl.all.compactMap(\.symbol) {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
        for item in menus.flatMap(\.items) where item.symbol != nil || item.color != nil { #expect(item.image != nil, "\(item.title)") }
    }

    @Test func buttonsRunCommandsAndShowState() {
        session.perform(.selectAll)
        #expect(!model.active.contains(.toggle(.superscript)))
        model.run(.toggle(.superscript))
        #expect(session.isOn(.superscript))
        #expect(model.active == [.toggle(.superscript)])
        model.run(.formatText(.clear))
        #expect(!session.isOn(.superscript))
        #expect(model.active.isEmpty)
    }

    @Test func showsTheParagraphStyle() {
        session.perform(.formatParagraphs(.style(.heading1)))
        #expect(model.paragraphStyle == .heading1)
        #expect(model.fontSize == session.visibleFormat.fontSize?.formatted())
    }

    /// Moving the cursor through text that looks the same must not redraw anything.
    @Test func onlyChangesAreReported() {
        nonisolated(unsafe) var changes = 0
        withObservationTracking {
            _ = (model.fontName, model.fontSize, model.paragraphStyle, model.active, model.unavailable)
        } onChange: { changes += 1 }
        session.perform(.select(2..<2))
        session.perform(.insertText("a"))
        #expect(changes == 0)
        session.perform(.toggle(.bold))
        #expect(changes == 1)
    }

    @Test func menusFollowTheSelection() throws {
        let items = CommandMenus.clipboard().items
        let copies = items.filter { $0.spoken?.hasPrefix("Copy") == true }, pastes = items.filter { $0.spoken?.hasPrefix("Paste") == true }
        #expect(copies.count == 2 && pastes.count == 3)
        #expect(copies.allSatisfy { !model.canRun($0) })
        session.perform(.selectAll)
        #expect(copies.allSatisfy { model.canRun($0) })
        // Every way to paste is available whenever there is text to paste.
        let canPaste = NSPasteboard.general.availableType(from: [.string]) != nil
        #expect(pastes.allSatisfy { model.canRun($0) == canPaste })

        let center = try #require(CommandMenus.alignment().items.first { $0.title == "Center" })
        #expect(!model.isActive(center))
        model.run(center)
        #expect(model.isActive(center))
        let height = try #require(CommandMenus.table().items.first { $0.title == "Row Height…" })
        #expect(!model.canRun(height))
        session.perform(.insertTable(rows: 1, columns: 1))
        #expect(model.canRun(height))
    }

    /// Items of a menu that was open before stay alive. They look again when a menu opens, and not with every letter.
    @Test func closedMenusDoNotFollowTyping() throws {
        let center = try #require(CommandMenus.alignment().items.first { $0.title == "Center" })
        nonisolated(unsafe) var changes = 0
        withObservationTracking { _ = (model.isActive(center), model.canRun(center)) } onChange: { changes += 1 }
        session.perform(.insertText("a"))
        model.run(center)
        #expect(changes == 0)
        model.menuWillOpen()
        #expect(changes == 1)
    }

    /// Someone has to be there to run each item that is not an editor command.
    @Test func everyActionHasATarget() {
        for item in menus.flatMap(\.items) {
            guard case .action(let action) = item.job else { continue }
            #expect([editor.textView, editor, NSApplication.shared].contains { $0.responds(to: action) }, "\(item.title)")
        }
    }

    @Test func choosingAFontChangesAllOfTheSelection() {
        session.perform(.select(0..<3))
        session.perform(.formatText(.fontName("Georgia")))
        session.perform(.formatText(.fontSize(20)))
        session.perform(.selectAll)
        #expect(model.chooseFont("georgia") == "Georgia")
        #expect(model.chooseSize("20") == "20")
        var expected = TextFormat()
        expected.fontName = "Georgia"
        expected.fontSize = 20
        #expect(session.document.paragraphs[0].paragraph.runs == [Run("one two", expected)])
        // A mistake changes nothing.
        #expect(model.chooseFont("No Such Font") == "Georgia")
        #expect(model.chooseSize("big") == "20")

        // The size of a heading comes from its style, and choosing the same one leaves it at that.
        session.perform(.formatText(.clear))
        session.perform(.formatParagraphs(.style(.heading1)))
        #expect(model.chooseSize(model.fontSize) == model.fontSize)
        #expect(session.document.paragraphs[0].paragraph.runs == [Run("one two")])
    }

    @Test func theStartOfAFontNameIsEnough() {
        session.perform(.selectAll)
        #expect(model.chooseFont("geor") == "Georgia")
        #expect(model.chooseFont("  ") == "Georgia")
        #expect(model.chooseFont("system") == FormatBarModel.systemFontName)
        #expect(session.visibleFormat.fontName == nil)
    }

    /// Typing into the field, as people do.
    @Test func fieldsInTheWindowWork() async throws {
        let window = window(width: 1120)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        let fields = descendants(NSTextField.self, of: bar.view).filter(\.isEditable)
        #expect(fields.map(\.stringValue) == [FormatBarModel.systemFontName, "14"])
        session.perform(.selectAll)
        let size = try #require(fields.last)
        func type(_ text: String, then key: String, _ code: UInt16) async throws {
            window.makeFirstResponder(size)
            let typing = try #require(size.currentEditor() as? NSTextView)
            typing.selectAll(nil)
            typing.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
            ))
            window.sendEvent(event)
            // SwiftUI takes a moment, and longer while other tests run.
            for _ in 0..<200 where window.firstResponder !== editor.textView || size.stringValue != "32" {
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await type("32", then: "\r", 36)
        #expect(session.visibleFormat.fontSize == 32)
        #expect(window.firstResponder === editor.textView)
        for (text, key, code) in [("nonsense", "\r", UInt16(36)), ("50", "\u{1B}", 53)] {
            try await type(text, then: key, code)
            #expect(session.visibleFormat.fontSize == 32)
            #expect(size.stringValue == "32")
            #expect(window.firstResponder === editor.textView)
        }
    }

    /// In a narrow window, the bar has more rows instead of hiding controls, and the title bar makes room for them.
    @Test func wrapsInNarrowWindows() async throws {
        let window = window(width: 1120)
        defer { window.close() }
        // The controls get their final size a moment after they come into a window.
        try await Task.sleep(for: .milliseconds(200))
        let one = bar.view.frame.height
        #expect(one < 50)
        #expect(bar.fullScreenMinHeight == one)
        window.setContentSize(NSSize(width: FormatBarController.minimumWidth, height: 500))
        window.layoutIfNeeded()
        #expect(bar.view.frame.height > one + 20)
        #expect(bar.view.frame.width == FormatBarController.minimumWidth)
        let content = bar.view.convert(bar.view.bounds, to: nil)
        for box in descendants(NSTextField.self, of: bar.view) { #expect(content.contains(box.convert(box.bounds, to: nil))) }
        window.setContentSize(NSSize(width: 1120, height: 500))
        window.layoutIfNeeded()
        #expect(bar.view.frame.height == one)
    }
}

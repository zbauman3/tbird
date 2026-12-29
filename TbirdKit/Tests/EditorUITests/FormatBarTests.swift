import AppKit
import EditorCore
import SwiftUI
import Testing
@testable import EditorUI

@MainActor
private func descendants<View: NSView>(_ type: View.Type, of view: NSView) -> [View] {
    ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { descendants(type, of: $0) }
}

/// The role and name of everything that VoiceOver finds in a view. SwiftUI's elements answer like any other, but do not
/// declare `NSAccessibilityProtocol`, so this asks by name.
@MainActor
private func accessible(_ element: Any) -> [(role: String, name: String)] {
    func answer(_ question: String) -> Any? {
        guard let element = element as? NSObject, element.responds(to: NSSelectorFromString(question)) else { return nil }
        return element.value(forKey: question)
    }
    // The title of a menu button has attributes.
    let names = ["accessibilityLabel", "accessibilityTitle"].compactMap(answer).compactMap { $0 as? String ?? ($0 as? NSAttributedString)?.string }
    return [(answer("accessibilityRole") as? String ?? "", names.first { !$0.isEmpty } ?? "")]
        + (answer("accessibilityChildren") as? [Any] ?? []).flatMap(accessible)
}

@MainActor private let menus = BarControl.all.compactMap(\.menu)

@MainActor
@Suite struct FormatBarTests {
    let session: EditorSession
    let editor: EditorViewController
    let bar: FormatBarController
    /// Its own, so that tests neither change each other nor the user's choice.
    let size: FormatBarSizeSetting
    var model: FormatBarModel { bar.model }

    init() throws {
        let store = try #require(UserDefaults(suiteName: "FormatBarTests"))
        store.removePersistentDomain(forName: "FormatBarTests")
        size = FormatBarSizeSetting(store: store)
        session = EditorSession(document: RichDocument(text: "one two"))
        editor = EditorViewController(session: session)
        bar = FormatBarController(editor: editor, size: size) { EmptyView() }
    }

    private func window(width: CGFloat) -> NSWindow {
        let window = NSWindow(contentViewController: editor)
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        bar.add(to: window)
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

    /// What is really in the window, and what VoiceOver finds there: every control, and each of them once.
    @Test func showsEveryControlOnce() async throws {
        let window = window(width: 1120)
        defer { window.close() }
        // SwiftUI only describes its views while something like VoiceOver is on. This says so, as VoiceOver does.
        func setAssisted(_ isOn: Bool) {
            NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: isOn as NSNumber, with: "AXEnhancedUserInterface")
        }
        setAssisted(true)
        defer { setAssisted(false) }
        let roles = [NSAccessibility.Role.button, .checkBox, .menuButton, .popUpButton, .textField].map(\.rawValue)
        var found: [String] = []
        // It takes a moment.
        for _ in 0..<100 where !found.contains("Bold") {
            try await Task.sleep(for: .milliseconds(20))
            found = accessible(bar.view).filter { roles.contains($0.role) }.map(\.name)
        }
        let expected = BarControl.all.flatMap { control -> [String] in
            switch control {
            case .paragraphStyle: ["Paragraph style"]
            case .font: ["Font", "Font Choices"]
            case .fontSize: ["Font Size", "Font Size Choices"]
            case .toggle(let title, _, _), .button(let title, _, _), .action(let title, _, _): [title]
            case .menu(let list, _): [list.title]
            case .textColor: ["Text Color"]
            case .highlight: ["Highlight"]
            case .zoom: ["Zoom Out", "Zoom", "Zoom In"]
            }
        }
        #expect(found.sorted() == expected.sorted())
    }

    /// SwiftUI makes the items of its menus without what VoiceOver should say.
    @Test func menusGetTheirSpokenNames() {
        let window = window(width: 1120)
        defer { window.close() }
        func made(from list: CommandList) -> NSMenu {
            let menu = list.menu()
            for item in menu.items { item.setAccessibilityLabel(item.title) }
            return menu
        }
        bar.viewDidAppear()
        let clipboard = made(from: CommandMenus.clipboard()), alignment = made(from: CommandMenus.alignment())
        for menu in [clipboard, alignment] { NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu) }
        #expect(clipboard.items.filter { !$0.isSeparatorItem && !$0.isSectionHeader }.map { $0.accessibilityLabel() } == [
            "Copy With Styles", "Copy Without Styles", "Copy Styles Only",
            "Paste With Styles", "Paste Without Styles", "Paste With Destination Styles", "Paste Styles Only",
        ])
        #expect(alignment.items.first?.accessibilityLabel() == "Align Left")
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

    @Test func zoomsInTensAndByTyping() {
        let saved = EditorSettings.store.object(forKey: "Zoom")
        defer { EditorSettings.store.set(saved, forKey: "Zoom") }
        editor.zoom = 1
        #expect(model.zoomText == "100%")
        model.stepZoom(.forward)
        #expect(editor.zoom == 1.1 && model.zoomText == "110%")
        model.stepZoom(.backward)
        model.stepZoom(.backward)
        #expect(editor.zoom == 0.9)
        for (typed, shown) in [("90", "90%"), ("125 %", "125%"), ("75%", "75%"), ("abc", "75%"), ("", "75%"), ("0", "75%"), ("9999", "400%"), ("3", "50%"), ("1e99", "400%")] {
            #expect(model.chooseZoom(typed) == shown, "\(typed)")
        }
        // From the View menu, or a trackpad.
        editor.zoom = 1.128
        #expect(model.zoomText == "113%")
        model.stepZoom(.backward)
        #expect(model.zoom == 110)
        for _ in 0..<50 { model.stepZoom(.forward) }
        #expect(editor.zoom == EditorViewController.zoomLevels.last && model.zoom == FormatBarModel.zoomLimits.upperBound)
        for _ in 0..<50 { model.stepZoom(.backward) }
        #expect(editor.zoom == EditorViewController.zoomLevels.first && model.zoom == FormatBarModel.zoomLimits.lowerBound)
    }

    /// Closing a window and opening another one, or starting tbird again, keeps the zoom.
    @Test func newWindowsKeepTheZoomFromTheBar() async throws {
        let saved = EditorSettings.store.object(forKey: "Zoom")
        defer { EditorSettings.store.set(saved, forKey: "Zoom") }
        for typed in ["130", "70"] {
            _ = model.chooseZoom(typed)
            let other = EditorViewController(session: EditorSession(document: RichDocument(text: "three")))
            let otherBar = FormatBarController(editor: other, size: size) { EmptyView() }
            let window = NSWindow(contentViewController: other)
            window.isReleasedWhenClosed = false
            otherBar.add(to: window)
            window.orderFront(nil)
            defer { window.close() }
            for _ in 0..<100 where otherBar.model.zoomText != typed + "%" { try await Task.sleep(for: .milliseconds(20)) }
            #expect(otherBar.model.zoomText == typed + "%")
            #expect(abs(other.zoom * 100 - Double(typed)!) < 0.01)
        }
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
        // The styles do not go through the clipboard. See `stylesAreCopiedFromTheMenu`.
        let items = CommandMenus.clipboard().items.filter { if case .action = $0.job { true } else { false } }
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

    @Test func textColorFollowsTheSelection() {
        #expect(model.textColor == nil && model.textColorName == "Automatic")
        let red = NamedColor.text[0].color
        session.perform(.select(0..<3))
        session.perform(.formatText(.color(red)))
        #expect(model.textColor == red && model.textColorName == "Red")
        session.perform(.select(4..<7))
        #expect(model.textColor == nil)
        session.perform(.formatText(.color(DocumentColor(red: 0, green: 0.2, blue: 1))))
        #expect(model.textColorName == "#0033FF")
        session.perform(.select(0..<3))
        #expect(model.textColorName == "Red")
        session.perform(.undo)
        #expect(model.textColor == nil)
    }

    @Test func highlightFollowsTheSelection() {
        #expect(model.highlight == nil && model.highlightName == "None")
        session.perform(.select(0..<3))
        session.perform(.formatText(.highlight(NamedColor.highlight[1].color)))
        #expect(model.highlight == NamedColor.highlight[1].color && model.highlightName == "Green")
        session.perform(.select(4..<7))
        #expect(model.highlight == nil && model.textColor == nil)
    }

    @Test func stylesAreCopiedFromTheMenu() throws {
        let items = CommandMenus.clipboard().items
        let copy = try #require(items.first { $0.spoken == "Copy Styles Only" }), paste = try #require(items.first { $0.spoken == "Paste Styles Only" })
        session.perform(.select(0..<3))
        session.perform(.toggle(.bold))
        #expect(model.canRun(copy))
        model.run(copy)
        #expect(model.canRun(paste))
        session.perform(.select(4..<7))
        #expect(!session.isOn(.bold))
        model.run(paste)
        #expect(session.isOn(.bold))
        #expect(session.document.paragraphs[0].paragraph.text == "one two")
    }

    /// Items of a menu that was open before stay alive. They look again when a menu opens, and not with every letter.
    @Test func closedMenusDoNotFollowTyping() throws {
        let center = try #require(CommandMenus.alignment().items.first { $0.title == "Center" })
        nonisolated(unsafe) var changes = 0
        func follow() { withObservationTracking { _ = (model.isActive(center), model.canRun(center)) } onChange: { changes += 1 } }
        follow()
        session.perform(.insertText("a"))
        model.run(center)
        #expect(changes == 0)
        model.menuWillOpen()
        #expect(changes == 1)
        // Every window hears about every menu, so nothing is looked up again without a reason.
        follow()
        model.menuWillOpen()
        #expect(changes == 1)
        session.perform(.selectAll)
        model.menuWillOpen()
        #expect(changes == 2)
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
        let saved = EditorSettings.store.object(forKey: "Zoom")
        defer { EditorSettings.store.set(saved, forKey: "Zoom") }
        let window = window(width: 1120)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        let fields = descendants(NSTextField.self, of: bar.view).filter(\.isEditable)
        #expect(fields.map(\.stringValue) == [FormatBarModel.systemFontName, "14", model.zoomText])
        session.perform(.selectAll)
        try #require(fields.count == 3)
        let size = fields[1], zoom = fields[2]
        // SwiftUI takes the keyboard away once while a window is new. That can be late when other tests run, too.
        var held = 0
        for _ in 0..<200 where held < 15 {
            if size.currentEditor() == nil { window.makeFirstResponder(size); held = 0 } else { held += 1 }
            try await Task.sleep(for: .milliseconds(20))
        }
        func type(_ text: String, into field: NSTextField, then key: String, _ code: UInt16, shows expected: String) async throws {
            window.makeFirstResponder(field)
            let typing = try #require(field.currentEditor() as? NSTextView)
            typing.selectAll(nil)
            typing.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
            ))
            window.sendEvent(event)
            // SwiftUI takes a moment, and longer while other tests run.
            for _ in 0..<200 where window.firstResponder !== editor.textView || field.stringValue != expected {
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await type("32", into: size, then: "\r", 36, shows: "32")
        #expect(session.visibleFormat.fontSize == 32)
        #expect(window.firstResponder === editor.textView)
        for (text, key, code) in [("nonsense", "\r", UInt16(36)), ("50", "\u{1B}", 53)] {
            try await type(text, into: size, then: key, code, shows: "32")
            #expect(session.visibleFormat.fontSize == 32)
            #expect(size.stringValue == "32")
            #expect(window.firstResponder === editor.textView)
        }
        for (text, key, code) in [("90", "\r", UInt16(36)), ("nonsense", "\r", 36), ("200", "\u{1B}", 53)] {
            try await type(text, into: zoom, then: key, code, shows: "90%")
            #expect(editor.zoom == 0.9)
            #expect(zoom.stringValue == "90%")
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

    /// Every size in an open window, wide and as narrow as possible: the bar makes room, and no control is cut off.
    @Test func everySizeFitsEveryWindow() async throws {
        let content = DocumentViewController(session: session)
        let bar = FormatBarController(editor: content.editor, size: size) { EmptyView() }
        let window = NSWindow(contentViewController: content)
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        bar.add(to: window)
        defer { window.close() }
        for width in [1120, FormatBarController.minimumWidth] {
            var heights: [CGFloat] = []
            for choice in FormatBarSize.allCases {
                size.size = choice
                // As short as the window allows.
                window.setContentSize(NSSize(width: width, height: 50))
                try await Task.sleep(for: .milliseconds(200))
                window.setContentSize(NSSize(width: width, height: 50))
                window.layoutIfNeeded()
                heights.append(bar.view.frame.height)
                #expect(window.frame.width == width)
                #expect(bar.fullScreenMinHeight == bar.view.frame.height)
                #expect(content.editor.view.safeAreaLayoutGuide.frame.height >= DocumentViewController.minimumTextHeight, "\(choice) at \(width)")
                let boxes = descendants(NSTextField.self, of: bar.view).filter(\.isEditable)
                #expect(boxes.count == 3)
                for view in descendants(NSView.self, of: bar.view) where view !== bar.view && view.subviews.isEmpty && view.frame.width > 0 {
                    let frame = view.convert(view.bounds, to: bar.view)
                    #expect(bar.view.bounds.insetBy(dx: -1, dy: -1).contains(frame), "\(type(of: view)) \(frame) in \(choice) at \(width)")
                }
            }
            #expect(heights == heights.sorted() && Set(heights).count == heights.count, "\(heights)")
            // And back.
            size.size = .small
            try await Task.sleep(for: .milliseconds(200))
            #expect(bar.view.frame.height == heights[0])
        }
    }

    @Test func theSizeIsRemembered() throws {
        let store = try #require(UserDefaults(suiteName: "FormatBarSizeTests"))
        store.removePersistentDomain(forName: "FormatBarSizeTests")
        defer { store.removePersistentDomain(forName: "FormatBarSizeTests") }
        let setting = FormatBarSizeSetting(store: store), menu = FormatBarSizeMenu(setting: setting)
        func checked() -> [String] { menu.items().filter { menu.validateMenuItem($0) && $0.state == .on }.map(\.title) }
        #expect(checked() == ["Small"])
        let large = try #require(menu.items().first { $0.title == "Large" })
        menu.choose(large)
        #expect(checked() == ["Large"])
        #expect(FormatBarSizeSetting(store: store).size == .large)
        // Such as from a later version.
        store.set("gigantic", forKey: "FormatBarSize")
        #expect(setting.size == .small)
        #expect(FormatBarSize.small.scale.height == 24)
    }
}

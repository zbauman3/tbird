import AppKit
import DiagnosticLog
import DocumentTools
import EditorCore
import EditorUI
import Foundation
import HTMLFormat
import KeyMapping
import LayaModel
import MarkdownFormat
import MCPServer
import SpeechInput
import SpokenText
import SwiftUI
import VoiceCommands
import WordFormat

// Measures what people wait for: typing, moving around, formatting, files, AI tools, and voice.
//
//     swift run -c release --package-path TbirdKit benchmark [paragraphs] [only=<part of a name>] [repeat=<times>] [save=<file>] [model=<folder>]
//
// It shows milliseconds: the usual time, and the slowest one. A key should take less than 8, so that the
// screen can keep up.

let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? { arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) } }
let count = arguments.compactMap { Int($0) }.first ?? 1500
let watch = Stopwatch(filter: option("only"), repeats: option("repeat").flatMap { Int($0) } ?? 1)

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

/// A document window like the one in the app, outside the screen.
@MainActor
final class TestWindow {
    let session: EditorSession
    let window: NSWindow
    let textView: NSTextView
    let undoManager = UndoManager()

    init(_ document: RichDocument) {
        undoManager.groupsByEvent = false
        session = EditorSession(document: document, undoManager: undoManager)
        let content = DocumentViewController(session: session, clipboardFormats: [HTMLFile.converter])
        window = NSWindow(contentViewController: content)
        window.styleMask.insert(.fullSizeContentView)
        FormatBarController(editor: content.editor).add(to: window)
        window.isReleasedWhenClosed = false
        window.setFrame(NSRect(x: -20_000, y: -20_000, width: 1120, height: 720), display: false)
        window.orderBack(nil)
        textView = (content.editor.view as! NSScrollView).documentView as! NSTextView
        window.makeFirstResponder(textView)
        show()
    }

    /// Everything until the pixels are ready.
    func show() {
        window.layoutIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
    }

    func perform(_ command: EditorCommand) {
        session.perform(command)
        show()
    }

    /// Leaves the cursor inside a word of an ordinary paragraph near the middle.
    func moveToMiddle() {
        let paragraphs = session.document.paragraphs
        let item = paragraphs.dropFirst(paragraphs.count / 2).first { $0.length > 150 }!
        session.perform(.select(item.start + 40..<item.start + 40))
        show()
    }
}

let document = SampleDocument.document(paragraphs: count)
print("\(count) paragraphs, \(TextStatistics(document.text).words) words".padding(toLength: 52, withPad: " ", startingAt: 0), "    median", "   slowest")

// MARK: Editing

watch.measure("window: open", times: 3) { TestWindow(document).window.close() }

func measureEditing() {
    let test = TestWindow(document), session = test.session
    let none = NSRange(location: NSNotFound, length: 0)
    test.moveToMiddle()
    watch.measure("type: a letter", times: 40) { test.textView.insertText("a", replacementRange: none); test.show() }
    watch.measure("type: a space", times: 20) { test.textView.insertText(" ", replacementRange: none); test.show() }
    watch.measure("type: delete a letter", times: 40) { test.textView.deleteBackward(nil); test.show() }
    watch.measure("type: an accent", times: 20) {
        test.textView.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        test.textView.insertText("é", replacementRange: none)
        test.show()
    }
    watch.measure("type: return", times: 20) { test.textView.insertNewline(nil); test.show() }
    test.perform(.select(session.document.length..<session.document.length))
    watch.measure("type: a letter at the end", times: 20) { test.textView.insertText("a", replacementRange: none); test.show() }
    test.moveToMiddle()
    watch.measure("move: right arrow", times: 40) { test.textView.moveRight(nil); test.show() }
    watch.measure("move: down arrow", times: 20) { test.textView.moveDown(nil); test.show() }
    watch.measure("move: next word (voice)", times: 20) { test.perform(.move(.forward, .word, extending: false)) }
    watch.measure("move: any event, such as the mouse", times: 40) { test.window.update(); test.show() }
    watch.measure("select: a word (voice)", times: 20) { test.perform(.selectUnit(.word, .next(1))) }
    watch.measure("select: everything", times: 10) { test.perform(.selectAll) } reset: { test.moveToMiddle() }
    test.perform(.selectAll)
    watch.measure("move: any event, with everything selected", times: 20) { test.window.update(); test.show() }
    watch.measure("format: everything bold", times: 6) { test.perform(.toggle(.bold)) }
    watch.measure("format: everything bigger", times: 4) { test.perform(.formatText(.fontSize(18))) }
    watch.measure("format: everything centered", times: 4) { test.perform(.formatParagraphs(.alignment(session.isActive(.formatParagraphs(.alignment(.center))) ? .left : .center))) }
    watch.measure("undo: of all text", times: 4) { test.perform(.undo) }
    test.moveToMiddle()
    session.perform(.selectUnit(.word, .current))
    watch.measure("format: one word bold", times: 20) { test.perform(.toggle(.bold)) }
    watch.measure("undo: of one word", times: 10) { test.perform(.undo) }
    watch.measure("find: next", times: 10) { test.perform(.find(FindQuery("grandfather"), .forward)) }
    let places = session.document.matches(for: FindQuery("river")).map { NSValue(range: NSRange($0)) }
    watch.measure("replace: a common word with the find bar", times: 2) {
        _ = test.textView.shouldChangeText(inRanges: places, replacementStrings: places.map { _ in "stream" })
        test.show()
    } reset: { test.perform(.undo) }
    watch.measure("replace: a common word everywhere", times: 2) { test.perform(.replaceAll(FindQuery("river"), with: "stream")) } reset: { test.perform(.undo) }
    test.moveToMiddle()
    let some = session.document.content(in: 0..<session.document.length / 5)
    watch.measure("paste: a fifth of the document", times: 3) { test.perform(.insertContent(some)) } reset: { test.perform(.undo) }
    test.window.close()
}
measureEditing()

/// Text that is hard on layout: a long table, and a paragraph as long as a chapter.
func measureLargeParts() {
    guard watch.isWanted("table") || watch.isWanted("long paragraph") else { return }
    let none = NSRange(location: NSNotFound, length: 0)
    let cells = (0..<200).map { row in (0..<5).map { Cell([Paragraph("Row \(row) column \($0)")]) } }
    let table = TestWindow(RichDocument([.paragraph(Paragraph("Before")), .table(Table(cells: cells)), .paragraph(Paragraph("After"))]))
    let middle = table.session.document.paragraphs[501]
    table.perform(.select(middle.end..<middle.end))
    watch.measure("table: type a letter among 1,000 cells", times: 20) { table.textView.insertText("a", replacementRange: none); table.show() }
    watch.measure("table: delete a letter", times: 20) { table.textView.deleteBackward(nil); table.show() }
    watch.measure("table: next cell", times: 20) { table.perform(.moveToCell(.forward)) }
    watch.measure("table: move the mouse", times: 40) {
        let place = NSPoint(x: Double.random(in: 200..<800), y: 300)
        table.textView.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: place, modifierFlags: [], timestamp: 0, windowNumber: table.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
    }
    table.window.close()
    let words = String(repeating: "The dog wandered down toward the river where two boats were tied. ", count: 750)
    let long = TestWindow(RichDocument(text: words))
    long.perform(.select(words.count / 2..<words.count / 2))
    watch.measure("long paragraph: type a letter", times: 20) { long.textView.insertText("a", replacementRange: none); long.show() }
    watch.measure("long paragraph: delete a letter", times: 20) { long.textView.deleteBackward(nil); long.show() }
    watch.measure("long paragraph: next word (voice)", times: 20) { long.perform(.move(.forward, .word, extending: false)) }
    long.window.close()
}
measureLargeParts()

/// Whole key presses, from the event to the screen, with and without shortcut mode.
@MainActor
func measureKeys() {
    guard watch.isWanted("keys") else { return }
    let test = TestWindow(document), editor = (test.window.contentViewController as! DocumentViewController).editor
    func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: test.window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    func press(_ event: NSEvent) {
        test.window.sendEvent(event)
        test.show()
    }
    let store = UserDefaults(suiteName: "Benchmark")!
    store.removePersistentDomain(forName: "Benchmark")
    defer { store.removePersistentDomain(forName: "Benchmark") }
    let map = KeyMap(store: store), letter = key("a", 0), bold = key("b", 11), arrow = key("\u{F703}", 124, [.function, .numericPad])
    // More than anyone will have, with the ones in use at the end.
    for number in 0..<100 { map.add(KeyCombination(String(UnicodeScalar(0x4E00 + number)!), .command), action: "Edit/Undo") }
    map.add(KeyCombination("b"), action: "Format/Font/Bold")

    test.moveToMiddle()
    watch.measure("keys: a letter, nothing in between", times: 40) { press(letter) }
    // The same as in the app.
    editor.interceptKey = { [weak editor] event in
        switch map.meaning(of: event) {
        case .usual: return false
        case .nothing: return true
        case .action(let id):
            if let action = EditorAction.with(id: id) { editor?.perform(action) }
            return true
        }
    }
    test.moveToMiddle()
    watch.measure("keys: a letter, shortcut mode off", times: 40) { press(letter) }
    watch.measure("keys: an arrow, shortcut mode off", times: 40) { press(arrow) }
    map.isOn = true
    watch.measure("keys: an arrow, shortcut mode on", times: 40) { press(arrow) }
    watch.measure("keys: a letter that does nothing", times: 40) { press(letter) }
    test.perform(.selectUnit(.word, .next(1)))
    watch.measure("keys: B for bold", times: 40) { press(bold) }
    watch.measure("keys: bold from a menu", times: 40) { test.perform(.toggle(.bold)) }
    watch.measure("keys: 1,000 look-ups among 101", times: 20) { for _ in 0..<1000 { _ = map.meaning(of: bold) } }
    map.isOn = false
    watch.measure("keys: 1,000 look-ups, shortcut mode off", times: 20) { for _ in 0..<1000 { _ = map.meaning(of: bold) } }
    test.window.close()

    let actions = EditorAction.all.map { KeyAction(id: $0.id, path: $0.path) }
    var page: NSWindow?
    func showPage() {
        page?.layoutIfNeeded()
        page?.displayIfNeeded()
        CATransaction.flush()
    }
    watch.measure("keys: open the settings, with 101", times: 5) {
        page = NSWindow(contentViewController: NSHostingController(rootView: KeyMapSettings(map: map, actions: actions)))
        page?.isReleasedWhenClosed = false
        page?.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        page?.orderBack(nil)
        showPage()
    }
    var number = 0
    watch.measure("keys: add one in the settings", times: 10) {
        number += 1
        map.add(KeyCombination(String(UnicodeScalar(0x5E00 + number)!)), action: "Edit/Undo")
        // SwiftUI looks at changes when the run loop goes around.
        RunLoop.main.run(until: .now)
        showPage()
    }
    page?.close()
}
measureKeys()

func measureMemory() {
    guard watch.isWanted("memory") else { return }
    let test = TestWindow(document)
    test.moveToMiddle()
    for _ in 0..<500 {
        test.session.perform(.insertText("a"))
        test.session.endTyping()
    }
    let all = memoryInUse()
    test.session.undoManager.removeAllActions()
    print("memory: 500 undo steps".padding(toLength: 52, withPad: " ", startingAt: 0), Stopwatch.format(all - memoryInUse()), "MB")
    test.window.close()
}
measureMemory()

// MARK: Files

let file = try DocumentFile.data(for: document)
print("(the file has \(file.count / 1024) KB)")
try watch.measure("file: save", times: 5) { _ = try DocumentFile.data(for: document) }
try watch.measure("file: open", times: 5) { _ = try DocumentFile.document(from: file) }
for (name, converter) in [("Markdown", MarkdownFile.converter), ("Word", WordFile.converter), ("HTML", HTMLFile.converter), ("rich text", RichTextFile.converter)] {
    guard let write = converter.write, let read = converter.read else { continue }
    let data = try write(document)
    try watch.measure("file: write \(name)", times: 3) { _ = try write(document) }
    try watch.measure("file: read \(name)", times: 3) { _ = try read(data) }
}

// MARK: AI tools

@MainActor
final class Library: DocumentLibrary {
    var documents: [OpenDocument] = []
    func create(named name: String, _ content: RichDocument) -> OpenDocument? { nil }
    func fontFamily(named name: String) -> String? { name }
}

func measureTools() async {
    let test = TestWindow(document), library = Library()
    library.documents = [OpenDocument(id: "document-1", name: "Sample", session: test.session)]
    let tools = DocumentTools(library: library, format: MarkdownFile.converter)
    func call(_ name: String, _ arguments: [String: JSON] = [:]) async -> ToolResult {
        let result = await tools.call(ToolCall(name, arguments.merging(["document": "document-1"]) { $1 }))
        if result.isError { print("  \(name): \(result.texts)") }
        test.show()
        return result
    }
    func undo() { test.perform(.undo) }
    await watch.measure("tools: list documents", times: 5, showsBlocking: true) { _ = await call("list_documents") }
    await watch.measure("tools: read", times: 5, showsBlocking: true) { _ = await call("read_document") }
    await watch.measure("tools: read styles", times: 5) { _ = await call("read_styles") }
    let line = await call("read_document").texts[1].split(separator: "\n").first { $0.count > 200 }!
    await watch.measure("tools: edit one place", times: 3, showsBlocking: true) { _ = await call("edit_document", ["old_text": .string(String(line)), "new_text": .string("New. " + line)]) } reset: { undo() }
    await watch.measure("tools: edit everywhere", times: 2, showsBlocking: true) { _ = await call("edit_document", ["old_text": "river", "new_text": "stream", "replace_all": true]) } reset: { undo() }
    let rewritten = await call("read_document").texts[1].replacing("the ", with: "a ").replacing(" and", with: ", and")
    await watch.measure("tools: rewrite everything", times: 1, showsBlocking: true) { _ = await call("rewrite_document", ["text": .string(rewritten)]) } reset: { undo() }
    await watch.measure("tools: format everything", times: 2) { _ = await call("format_document", ["paragraphs": "all", "font": "Georgia", "color": "blue", "line_spacing": 1.5]) } reset: { undo() }
    await watch.measure("tools: format headings", times: 3) { _ = await call("format_document", ["paragraphs": "headings", "color": "red"]) } reset: { undo() }
    test.window.close()
}
await measureTools()

// MARK: Voice

func measureVoice() async throws {
    let test = TestWindow(document), transcriber = TypedTranscriber()
    test.moveToMiddle()
    let voice = VoiceSession(editor: test.session, source: { transcriber.transcribe() })
    voice.startListening()
    func say(_ phrase: String) async {
        let before = voice.log.last?.id
        transcriber.say(phrase)
        while voice.log.last?.id == before { await Task.yield() }
        test.show()
    }
    // The listening task has to be there first.
    try await Task.sleep(for: .milliseconds(100))
    let long = "She walked down to the river comma past the old pier and the boats period new line It was quiet there and nobody had thought to close the gate"
    await watch.measure("voice: dictate a phrase", times: 10) { await say(long) }
    await watch.measure("voice: show live words", times: 20) {
        // The words change each time.
        let words = long + String(repeating: " again", count: Int.random(in: 1...9_999) % 97) + " \(Int.random(in: 100...999))"
        transcriber.start(saying: words)
        while voice.unfinishedWords != words { await Task.yield() }
        test.show()
    }
    watch.measure("voice: find marks in a phrase", times: 20) { _ = MarkList.standard.text(from: long) }
    await say("command mode")
    await watch.measure("voice: a listed command", times: 10) { await say("select the next word") }
    voice.stopListening()

    if let folder = option("model") {
        try await watch.measure("model: load", times: 1) { try await LayaModel(contentsOf: URL(filePath: folder)).warmUp() }
        let model = try await LayaModel(contentsOf: URL(filePath: folder))
        try await model.warmUp()
        var tuning = VoiceTuning()
        tuning.knowsOnlyListedWords = false
        let reader = CommandReader(model: model, tuning: tuning)
        let phrases = ["could you get rid of the sentence before this one", "please make what I picked a bit larger", "jump back up to where the document starts"]
        var index = 0
        // It remembers its answers, so each phrase has to be a new one.
        try await watch.measure("model: a new free command", times: 9) {
            _ = try await reader.read(phrases[index % phrases.count] + " \(index)")
            index += 1
        }
        _ = try await reader.read(phrases[0])
        try await watch.measure("model: the same free command again", times: 9) { _ = try await reader.read(phrases[0]) }
        try await watch.measure("model: a listed command", times: 9) { _ = try await reader.read("select the last sentence and make it bold") }
    }
    test.window.close()
}
try await measureVoice()

// MARK: The log

func measureLog() {
    let url = FileManager.default.temporaryDirectory.appending(path: "benchmark \(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: url) }
    let log = DiagnosticLog(url: url)
    func add(_ status: Attempt.Status) {
        log.add(Attempt(scope: "a", input: "select the last sentence", status: status, result: "done", message: "Select the last sentence", seconds: 0.2, details: ["steps": String(repeating: "command: select 100%\n", count: 4), "mode": "command"]))
    }
    for index in 0..<1200 { add(index % 3 == 0 ? .failed : .worked) }
    log.finishSaving()
    watch.measure("log: add a command", times: 10) { add(.worked) } reset: { log.finishSaving() }
    watch.measure("log: write the file (in the background)", times: 5) { add(.worked); log.finishSaving() }
}
measureLog()

if let path = option("save") { try JSONEncoder().encode(watch.results).write(to: URL(filePath: path)) }
exit(0)

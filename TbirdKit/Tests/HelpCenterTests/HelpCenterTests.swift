import AppKit
import EditorCore
import Testing
@testable import EditorUI
@testable import HelpCenter
@testable import VoiceCommands

@Test func everyArticleHasATitleAndText() {
    #expect(!HelpArticle.all.isEmpty)
    #expect(Set(HelpArticle.all.map(\.id)).count == HelpArticle.all.count)
    for article in HelpArticle.all {
        guard case .paragraph(let first) = article.document.blocks.first else { return #expect(Bool(false), "\(article.id) has no title") }
        #expect(first.format.style == .title && first.text == article.title && !article.title.isEmpty)
        #expect(article.document.blocks.count > 1)
    }
}

/// Help must never suggest something that does not work. Without a language model, only listed wordings do, and those work
/// every time.
@Test func everyPhraseInTheArticleOnVoiceWorks() async throws {
    let article = try #require(HelpArticle.all.first { $0.id == "voice-commands" })
    let table = try #require(article.document.blocks.compactMap { if case .table(let table) = $0 { table } else { nil } }.first)
    let phrases = table.rows.dropFirst().flatMap { $0[1].paragraphs.map(\.text) }.filter { !$0.isEmpty }
    #expect(phrases.count > 80)
    for phrase in phrases {
        #expect(phrase.hasPrefix("“") && phrase.hasSuffix("”"), "\(phrase)")
        let said = String(phrase.dropFirst().dropLast())
        if VoiceControl.matching(said, in: .command, isAsking: true) != nil { continue }
        #expect(VoiceControl.correction(for: said) == nil, "\(phrase)")
        let readings = try await CommandReader().read(said)
        #expect(!readings.isEmpty && readings.allSatisfy { $0.isUnderstood && !$0.isRefused }, "\(phrase)")
    }
}

/// Someone looks for exactly these names in the menu of actions.
@MainActor
@Test func everyActionInTheArticleOnShortcutsExists() throws {
    let table = try #require(HelpArticle.shortcutMode.document.blocks.compactMap { if case .table(let table) = $0 { table } else { nil } }.first)
    let actions = table.rows.dropFirst().map { $0[1].paragraphs.map(\.text).joined() }
    #expect(actions.count == 8)
    for action in actions { #expect(EditorAction.with(id: action.replacing(" > ", with: "/")) != nil, "\(action)") }
}

@MainActor
@Test func theWindowOpensWithACertainArticle() throws {
    let help = HelpWindow(appName: "tbird")
    help.open(.shortcutMode)
    let window = try #require(NSApplication.shared.windows.last { $0.contentViewController is HelpViewController })
    defer { window.close() }
    let controller = try #require(window.contentViewController as? HelpViewController)
    #expect(window.isVisible && controller.reader?.session.document == HelpArticle.shortcutMode.document)
    help.open(.voiceCommands)
    #expect(controller.model.chosen == HelpArticle.voiceCommands.id)
}

@MainActor
@Test func theWindowShowsTheChosenArticle() throws {
    let articles = ["One", "Two"].map { HelpArticle(id: $0, markdown: "# \($0)\n\nText of \($0).") }
    let help = HelpWindow(appName: "tbird", articles: articles)
    #expect(help.menuItem().title == "tbird Help")
    let window = help.makeWindow()
    let controller = try #require(window.contentViewController as? HelpViewController)
    #expect(controller.reader?.session.document == articles[0].document)
    controller.model.chosen = "Two"
    #expect(controller.reader?.session.document == articles[1].document)
    #expect(controller.splitViewItems.count == 2)
    // Clicking below the list chooses nothing. The article stays.
    controller.model.chosen = nil
    #expect(controller.reader?.session.document == articles[1].document)
}

import EditorCore
import Foundation
import Testing
@testable import HTMLFormat

/// Chrome puts a `meta` tag before what it copies. When a site's own tags come next, the parser
/// takes them for part of the head, which must not hide the text.
@Test func copiedTextInsideCustomTagsIsKept() {
    let html = """
        <meta charset='utf-8'><title>Not text</title><style>p { color: red }</style>\
        <ps-article><article><div><p>First <a href="https://example.com">link</a></p><p>Second</p></div></article></ps-article>\
        <div>Contact</div>
        """
    let document = HTMLFile.document(from: Data(html.utf8)).document
    #expect(document.text == "First link\nSecond\nContact")
    #expect(document.paragraphs[0].paragraph.runs.last?.format.link == "https://example.com")
}

/// "rem" sizes depend on the page's base size, which copied text leaves out.
@Test(arguments: [
    // Nothing is guessed: without a stated size, it is the 16 pixels that browsers use.
    ("<p style='font-size: 1.8rem'>Text</p>", 21.6),
    ("<html><style>html { font-size: 62.5% } p { font-size: 1.2rem }</style><p>Text</p></html>", 9),
    ("<html><style>html { font-size: 20px } p { font-size: 2rem }</style><p>Text</p></html>", 30),
])
func relativeSizesFollowThePage(html: String, size: Double) throws {
    let run = try #require(HTMLFile.document(from: Data(html.utf8)).document.paragraphs.first?.paragraph.runs.first)
    #expect(abs((run.format.fontSize ?? 0) - size) < 0.01)
}

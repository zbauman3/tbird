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

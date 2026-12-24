import EditorCore
import Foundation
import Testing
@testable import MarkdownFormat

@Suite struct MarkdownTests {
    private let sample = """
    # Plan

    Some **bold**, *italic*, ~~old~~, and ***both*** with a [link](https://example.com/a).

    ## Lists

    - one
      - two
        1. deep
        2. deeper
    - [x] done
    - [ ] not done
    1. first
    2. second

    | Plant | When |
    | --- | :-: |
    | Tomatoes \\| more | late<br>May |
    | **Beans** |  |

    The end.

    """

    @Test func readsAndWritesTheBasics() {
        let imported = MarkdownFile.document(from: sample)
        #expect(imported.leftOut.isEmpty)
        let paragraphs = imported.document.paragraphs.map(\.paragraph)
        #expect(paragraphs[0].format.style == .heading1)
        #expect(paragraphs[1].runs.first { $0.text == "both" }?.format.italic == true)
        #expect(paragraphs[1].runs.first { $0.text == "link" }?.format.link == "https://example.com/a")
        #expect(paragraphs[3...9].map { $0.format.list?.kind } == [.bulleted, .bulleted, .numbered, .numbered, .checklist, .checklist, .numbered])
        #expect(paragraphs[3...9].map(\.format.indent) == [0, 1, 2, 2, 0, 0, 0])
        #expect(paragraphs[7].format.list?.isChecked == true)
        #expect(paragraphs[7].text == "done")
        #expect(MarkdownWriter.text(for: imported.document) == sample)
    }

    @Test func listsWhatItCannotKeep() {
        let imported = MarkdownFile.document(from: """
        > quote

        ![cat](cat.png) `code` [other](file.md)

        ---

        ```
        let a = 1
        let b = 2
        ```
        """)
        #expect(imported.document.text == "quote\n code other\nlet a = 1\nlet b = 2")
        #expect(Set(imported.leftOut.map(\.name)) == ["Block quotes", "Images", "Code formatting", "Links to other files or headings", "Horizontal lines"])
    }

    /// Whatever is typed must come back as the same words, not as formatting.
    @Test(arguments: [
        "1. not a list", "# not a heading", "- dash", "+ plus", "a * b * c", "snake_case_name", "[x](y)", "<b>", "a\\b", "`tick`",
        "~~no~~", "| a | b |", "2) no", "= x", "---", "5 > 3",
    ])
    func ordinaryTextStaysOrdinary(text: String) {
        let document = RichDocument(text: text)
        let copy = MarkdownFile.document(from: MarkdownWriter.text(for: document))
        #expect(copy.document == document)
        #expect(copy.leftOut.isEmpty)
    }

    @Test func spacesStayOutsideMarks() {
        var bold = TextFormat()
        bold.bold = true
        let document = RichDocument([.paragraph(Paragraph([Run("a"), Run(" b ", bold), Run("c"), Run(" ", bold)]))])
        #expect(MarkdownWriter.text(for: document) == "a **b** c \n")
        #expect(MarkdownWriter.text(for: RichDocument()) == "")
        #expect(MarkdownFile.document(from: "").document == RichDocument())
    }

    @Test(arguments: ["# a", "1. b", "- c", "a &amp; b", "\tindented", "AT&T #", "C#"])
    func textStaysText(_ text: String) {
        let list = ParagraphFormat(list: ListItem(.bulleted))
        let document = RichDocument([.paragraph(Paragraph(text)), .paragraph(Paragraph(text, format: list)), .paragraph(Paragraph(text, format: ParagraphFormat(style: .heading1)))])
        let copy = MarkdownFile.document(from: MarkdownWriter.text(for: document))
        #expect(copy.leftOut.isEmpty)
        #expect(copy.document.paragraphs.map(\.paragraph.text) == Array(repeating: text.trimmingCharacters(in: .whitespaces), count: 3))
        #expect(copy.document.paragraphs.map(\.paragraph.format.style) == [.normal, .normal, .heading1])
    }
}

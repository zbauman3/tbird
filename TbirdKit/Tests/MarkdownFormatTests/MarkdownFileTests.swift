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

    /// The system's reader leaves these out.
    @Test func emptyListItemsAndTableRowsStay() {
        let markdown = """
        - first
          - 
        - [ ] 
        1. 
        2. second

        | Day | Done |
        | --- | --- |
        | Monday |  |
        |  |  |
        |  |  |

        |  |
        | --- |

        """
        let document = MarkdownFile.document(from: markdown).document
        #expect(document.paragraphs.prefix(5).map(\.paragraph.text) == ["first", "", "", "", "second"])
        #expect(document.table(at: 5)?.rows.count == 4)
        #expect(MarkdownWriter.text(for: document) == markdown)
    }

    @Test func dashesCanStillMakeAHeading() {
        #expect(MarkdownFile.document(from: "Plan\n-\n\n```\n-\n|  |\n```").document.paragraphs.map(\.paragraph.text) == ["Plan", "-", "|  |"])
        #expect(MarkdownFile.document(from: "Plan\n-").document.paragraphs[0].paragraph.format.style == .heading2)
    }

    @Test func listItemsCanBeHeadingsOrStartOnTheNextLine() {
        let markdown = "1. ## Plan\n2. \\# 1\n"
        #expect(MarkdownWriter.text(for: MarkdownFile.document(from: markdown).document) == markdown)
        let item = MarkdownFile.document(from: "- [x]\n  done").document.paragraphs[0].paragraph
        #expect(item.text == "done")
        #expect(item.format.list == ListItem(.checklist, isChecked: true))
    }

    /// Links to headings are not written, so this is like any other address.
    @Test func addressesInOtherLinksStayAsTheyAre() {
        var link = TextFormat()
        link.link = "#plan"
        let document = RichDocument([.paragraph(Paragraph([Run("see http://example.com/a_b", link)]))])
        #expect(MarkdownFile.document(from: MarkdownWriter.text(for: document)).document.text == document.text)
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

    /// Readers find these by themselves, so they are not like other text.
    @Test(arguments: [
        "see http://example.com/a_b_c now", "https://example.com/~me/*x*.", "(http://example.com/a_b_)", "www.example.com/a_b, or a_b",
        "https://example.com/?a_b=1&amp;c=2", "http://example.com/a_b http://example.com", "HTTP://EXAMPLE.COM/A_B!",
        "https://example.com/<name>/file", "<script src=\"https://example.com/a.js\"></script>", "www.example.com/<name>",
    ])
    func addressesStayAsTheyAre(_ text: String) {
        var bold = TextFormat(), link = TextFormat()
        bold.bold = true
        link.link = "https://example.org"
        let document = RichDocument([.paragraph(Paragraph([Run("bold", bold), Run(" " + text)])), .paragraph(Paragraph([Run(text, link)]))])
        let copy = MarkdownFile.document(from: MarkdownWriter.text(for: document)).document
        #expect(copy.text == document.text)
        #expect(copy.paragraphs[0].paragraph.runs[0] == Run("bold", bold), "The rest keeps its look")
        #expect(copy.paragraphs[1].paragraph.runs == [Run(text, link)])
    }

    @Test func lettersStayWholeAcrossMarks() {
        var bold = TextFormat()
        bold.bold = true
        let document = RichDocument([.paragraph(Paragraph([Run("cafe", bold), Run("\u{301} au lait")]))])
        #expect(MarkdownFile.document(from: MarkdownWriter.text(for: document)).document.text == document.text)
    }

    /// Marks only work beside certain characters. Where they cannot, no stray stars may show up.
    @Test func marksNeverBecomeText() {
        var bold = TextFormat(), italic = TextFormat(), both = TextFormat(), link = TextFormat(), struck = TextFormat()
        bold.bold = true
        italic.italic = true
        both.bold = true
        both.italic = true
        struck.strikethrough = true
        link.link = "https://example.com"
        link.bold = true
        for formats in [[bold], [italic], [both], [link], [struck], [bold, italic], [both, italic], [struck, both], [link, italic, struck]] {
            for words in ["Note:", "(b)", "word", "#", "👍"] {
                let runs = [Run("a")] + formats.map { Run(words, $0) } + [Run("b")]
                let copy = MarkdownFile.document(from: MarkdownWriter.text(for: RichDocument([.paragraph(Paragraph(runs))])))
                #expect(copy.document.text == runs.map(\.text).joined())
            }
        }
        #expect(MarkdownWriter.text(for: RichDocument([.paragraph(Paragraph([Run("Note:", bold), Run("text")]))])) == "**Note**:text\n")
        #expect(MarkdownWriter.text(for: RichDocument([.paragraph(Paragraph([Run("see "), Run("this", link)]))])) == "see **[this](https://example.com)**\n")
    }

    @Test func emptyChecklistItemsKeepTheirBoxes() {
        let document = RichDocument([true, false].map { .paragraph(Paragraph("", format: ParagraphFormat(list: ListItem(.checklist, isChecked: $0)))) })
        #expect(MarkdownFile.document(from: MarkdownWriter.text(for: document)).document == document)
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

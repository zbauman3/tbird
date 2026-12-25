import EditorCore

/// The same made-up document each time, so that results can be compared.
enum SampleDocument {
    private static let words = """
        the garden was quiet that morning and nobody had thought to close the gate so the dog wandered down toward the river where \
        two boats were tied beside an old wooden pier that her grandfather built before the war when summers felt longer and letters \
        came every week from places she could only imagine
        """.split(separator: " ").map(String.init)

    /// Headings, lists, links, tables, and colored text, as in something long that a person has worked on. A paragraph has about 50 words.
    static func document(paragraphs: Int) -> RichDocument {
        var blocks: [Block] = [], next = 7
        func text(_ count: Int) -> String {
            let picked = (0..<count).map { _ -> String in
                next = (next * 1_103_515_245 + 12_345) % 2_147_483_648
                return words[next / 65_536 % words.count]
            }.joined(separator: " ")
            return picked.prefix(1).uppercased() + picked.dropFirst() + "."
        }
        for index in 0..<paragraphs {
            switch index % 20 {
            case 0: blocks.append(.paragraph(Paragraph(text(5), format: ParagraphFormat(style: index == 0 ? .title : .heading2))))
            case 11, 12, 13: blocks.append(.paragraph(Paragraph(text(12), format: ParagraphFormat(list: ListItem(.numbered)))))
            case 14: blocks.append(.paragraph(Paragraph(text(12), format: ParagraphFormat(list: ListItem(.checklist, isChecked: true)))))
            case 19 where index % 100 == 99:
                blocks.append(.table(Table(cells: (0..<4).map { _ in (0..<3).map { _ in Cell([Paragraph(text(4))]) } })))
            default:
                var bold = TextFormat(), colored = TextFormat()
                bold.bold = true
                colored.color = NamedColor.text[index % 6].color
                if index % 3 == 0 { colored.highlight = NamedColor.highlight[0].color }
                if index % 9 == 0 { colored.link = "https://example.com/\(index)" }
                blocks.append(.paragraph(Paragraph([Run(text(20) + " "), Run(text(3), bold), Run(" " + text(14) + " "), Run(text(3), colored), Run(" " + text(10))])))
            }
        }
        return RichDocument(blocks)
    }
}

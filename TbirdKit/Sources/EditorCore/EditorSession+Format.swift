/// How text and paragraphs look.
extension EditorSession {
    func format(_ change: TextFormatChange, named name: String) {
        if selection.isEmpty {
            var format = directFormat
            change.apply(to: &format)
            type(in: format)
        } else {
            commit(named: name) { document, _ in
                document.transformRuns(in: selection) { run, _ in change.apply(to: &run.format) }
            }
        }
    }

    func changeFontSize(by points: Double) {
        if selection.isEmpty {
            format(.fontSize((visibleFormat.fontSize ?? 14) + points), named: "Font Size")
            return
        }
        commit(named: "Font Size") { document, _ in
            document.transformRuns(in: selection) { run, style in
                let size = run.format.fontSize ?? style.textFormat.fontSize ?? 14
                TextFormatChange.fontSize(size + points).apply(to: &run.format)
            }
        }
    }

    func copyFormat() {
        var text = directFormat
        text.link = nil
        Self.copiedFormat = (text, firstParagraph.paragraph.format)
    }

    /// With text selected, only the text changes, unless whole paragraphs are selected.
    func pasteFormat() {
        guard let copied = Self.copiedFormat else { return }
        let items = selectedParagraphs
        let coversParagraphs = selection.isEmpty || selection.lowerBound <= items[0].start && selection.upperBound >= items.last!.end
        commit(named: "Paste Style") { document, _ in
            let range = selection.isEmpty ? items[0].range : selection
            document.transformRuns(in: range) { run, _ in
                let link = run.format.link
                run.format = copied.text
                run.format.link = link
            }
            if coversParagraphs {
                for item in items {
                    document.updateParagraph(at: item.location) { paragraph in
                        let isChecked = paragraph.format.list?.isChecked ?? false
                        let anchor = paragraph.format.anchor
                        paragraph.format = copied.paragraph
                        paragraph.format.anchor = anchor
                        paragraph.format.list?.isChecked = isChecked
                    }
                }
            }
        }
    }

    static func change(_ letterCase: LetterCase, in range: Range<Int>, of document: inout RichDocument) {
        // Work from the end, because changing case can change the length of text.
        for item in document.paragraphs(touching: range).reversed() {
            let local = max(range.lowerBound - item.start, 0)..<max(min(range.upperBound, item.end) - item.start, 0)
            var startsWord = true
            document.updateParagraph(at: item.location) { paragraph in
                paragraph.transform(local) { run in
                    switch letterCase {
                    case .lowercase: run.text = run.text.localizedLowercase
                    case .uppercase: run.text = run.text.localizedUppercase
                    case .titleCase:
                        run.text = run.text.reduce(into: "") { result, character in
                            result += startsWord ? character.uppercased() : character.lowercased()
                            startsWord = !(character.isLetter || character.isNumber || character == "'" || character == "’")
                        }
                    }
                }
            }
        }
    }

    func formatParagraphs(named name: String, _ change: (inout ParagraphFormat) -> Void) {
        let items = selectedParagraphs, typed = pendingFormat
        commit(named: name) { document, _ in
            for item in items { document.updateParagraph(at: item.location) { change(&$0.format) } }
        }
        // Someone may turn on bold first, and then center the line.
        if let typed { keepTyping(in: typed) }
    }
}

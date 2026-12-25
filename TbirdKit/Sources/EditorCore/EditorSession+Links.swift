import Foundation

/// Links to websites, and to headings in the document.
extension EditorSession {
    func setLink(_ address: String?, headingTitle: String? = nil, prepare: (inout RichDocument) -> Void = { _ in }) {
        let selection = selection
        let target = selection.isEmpty ? document.linkRange(at: selection.lowerBound) : selection
        let format = directFormat
        commit(named: address == nil ? "Remove Link" : "Link") { document, cursor in
            prepare(&document)
            if let target {
                document.transformRuns(in: target) { run, _ in run.format.link = address }
            } else if let address {
                var format = format
                format.link = address
                let title = headingTitle ?? address.replacingOccurrences(of: "mailto:", with: "")
                let paragraph = document.paragraph(at: selection.lowerBound).paragraph.format
                cursor = Range(at: document.replace(selection, with: [.paragraph(Paragraph([Run(title, format)], format: paragraph))]))
            }
        }
    }

    func link(toHeadingAt position: Int) {
        guard let heading = document.paragraphs.first(where: { $0.start == position }) else { return }
        let anchor = heading.paragraph.format.anchor ?? String(UUID().uuidString.prefix(8)).lowercased()
        setLink("#" + anchor, headingTitle: heading.paragraph.text) { document in
            document.updateParagraph(at: heading.location) { $0.format.anchor = anchor }
        }
    }
}

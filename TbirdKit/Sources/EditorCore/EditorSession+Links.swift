import Foundation

/// Links to websites, and to headings in the document.
extension EditorSession {
    func setLink(_ address: String?) {
        if selection.isEmpty, let link = document.linkRange(at: selection.lowerBound) {
            commit(named: address == nil ? "Remove Link" : "Link") { document, _ in
                document.transformRuns(in: link) { run, _ in run.format.link = address }
            }
        } else if !selection.isEmpty {
            let selection = selection
            commit(named: address == nil ? "Remove Link" : "Link") { document, _ in
                document.transformRuns(in: selection) { run, _ in run.format.link = address }
            }
        } else if let address {
            writeLink(nil, to: .address(address))
        }
    }

    func writeLink(_ text: String?, to target: LinkTarget?) {
        let selection = selection
        var format = directFormat, title = text ?? "", heading: LocatedParagraph?
        // One line, because a link is part of a paragraph.
        title = title.split(whereSeparator: \.isNewline).joined(separator: " ")
        switch target {
        case nil: format.link = nil
        case .address(let address):
            format.link = LinkAddress.completed(address)
            if title.isEmpty { title = (format.link ?? address).replacingOccurrences(of: "mailto:", with: "") }
        case .heading(let position):
            guard let found = document.paragraphs.first(where: { $0.start == position }) else { return }
            heading = found
            format.link = "#" + (found.paragraph.format.anchor ?? String(UUID().uuidString.prefix(8)).lowercased())
            if title.isEmpty { title = found.paragraph.text }
        }
        let link = format.link
        commit(named: target == nil ? "Remove Link" : "Link") { document, cursor in
            if let heading { document.updateParagraph(at: heading.location) { $0.format.anchor = link.map { String($0.dropFirst()) } } }
            if text == nil, !selection.isEmpty {
                // Text with several looks keeps them.
                document.transformRuns(in: selection) { run, _ in run.format.link = link }
                cursor = Range(at: selection.upperBound)
            } else {
                let paragraph = document.paragraph(at: selection.lowerBound).paragraph.format
                cursor = Range(at: document.replace(selection, with: [.paragraph(Paragraph([Run(title, format)], format: paragraph))]))
            }
        }
    }
}

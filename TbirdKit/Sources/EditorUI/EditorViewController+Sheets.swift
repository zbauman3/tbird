import AppKit
import EditorCore

/// Commands that ask for something first, or only show something.
extension EditorViewController {
    @objc func chooseLetterSpacing(_ sender: Any?) {
        askForNumber(
            "Letter Spacing", "Extra space between letters, in points. Use a negative number to bring letters closer together.",
            value: session.visibleFormat.letterSpacing ?? 0, range: -10...100
        ) { .formatText(.letterSpacing($0 == 0 ? nil : $0)) }
    }

    @objc func chooseLineSpacing(_ sender: Any?) {
        askForNumber(
            "Line Spacing", "A multiple of single spacing, such as 1.25.",
            value: selectedParagraphFormat.lineSpacing ?? ParagraphFormat.defaultLineSpacing, range: 0.5...10
        ) { .formatParagraphs(.lineSpacing($0)) }
    }

    @objc func chooseSpaceBefore(_ sender: Any?) {
        let format = selectedParagraphFormat
        askForNumber(
            "Space Before Paragraph", "In points.", value: format.spaceBefore ?? format.style.spacing.before, range: 0...500
        ) { .formatParagraphs(.spaceBefore($0)) }
    }

    @objc func chooseSpaceAfter(_ sender: Any?) {
        let format = selectedParagraphFormat
        askForNumber(
            "Space After Paragraph", "In points.", value: format.spaceAfter ?? format.style.spacing.after, range: 0...500
        ) { .formatParagraphs(.spaceAfter($0)) }
    }

    @objc func editLink(_ sender: Any?) {
        guard let window = view.window else { return }
        let session = session
        let outline = session.document.outline
        let current = session.selectedLink
        let address = NSTextField(string: current.map { $0.hasPrefix("#") ? "" : $0 } ?? "")
        address.placeholderString = "example.com or name@example.com"
        address.setAccessibilityLabel("Web or email address")
        let heading = NSPopUpButton()
        heading.setAccessibilityLabel("Heading in this document")
        heading.addItem(withTitle: "None")
        // Built one at a time, because a popup button drops repeated titles.
        for item in outline { heading.menu?.addItem(NSMenuItem(title: item.title, action: nil, keyEquivalent: "")) }
        if let current, let position = session.document.position(ofLink: current),
           let index = outline.firstIndex(where: { $0.position == position }) { heading.selectItem(at: index + 1) }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Address:"), address], [NSTextField(labelWithString: "Or heading:"), heading],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        address.widthAnchor.constraint(equalToConstant: 260).isActive = true
        heading.widthAnchor.constraint(equalToConstant: 260).isActive = true
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = current == nil ? "Add Link" : "Edit Link"
        alert.informativeText = "Link to a web page, an email address, or a heading in this document."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        if current != nil { alert.addButton(withTitle: "Remove Link") }
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn:
                let isDone = if !address.stringValue.isEmpty {
                    session.perform(.setLink(address.stringValue))
                } else if heading.indexOfSelectedItem > 0 {
                    session.perform(.linkToHeading(at: outline[heading.indexOfSelectedItem - 1].position))
                } else {
                    false
                }
                if !isDone { NSSound.beep() }
            case .alertThirdButtonReturn: session.perform(.setLink(nil))
            default: break
            }
        }
    }

    @objc func showWordCount(_ sender: Any?) {
        guard let window = view.window else { return }
        session.endTyping()
        func summary(_ title: String, _ text: String) -> String {
            let count = TextStatistics(text)
            return """
            \(title)
            Words: \(count.words.formatted())
            Characters: \(count.characters.formatted())
            Characters without spaces: \(count.charactersWithoutSpaces.formatted())
            Paragraphs: \(count.paragraphs.formatted())
            """
        }
        let alert = NSAlert()
        alert.messageText = "Word Count"
        let document = summary("Document", session.document.text)
        alert.informativeText = session.selection.isEmpty ? document : summary("Selection", session.selectedText) + "\n\n" + document
        alert.beginSheetModal(for: window)
    }

    @objc func evenOutColumns(_ sender: Any?) {
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        session.perform(.setTableColumnWidths(Array(repeating: 1, count: table.columnCount)))
    }

    @objc func chooseRowHeight(_ sender: Any?) {
        guard let cells = session.selectedCells, let table = session.document.table(at: cells.block) else { return }
        askForNumber(
            "Row Height", "The smallest height, in points. Use 0 to fit the text.",
            value: table.rowHeights[cells.rows.lowerBound], range: 0...2000
        ) { .setTableRowHeight($0) }
    }

    @objc func chooseTableSize(_ sender: Any?) {
        guard let window = view.window else { return }
        let fields = ["Rows", "Columns"].map { label in
            let field = NSTextField(string: "3")
            field.setAccessibilityLabel(label)
            field.widthAnchor.constraint(equalToConstant: 60).isActive = true
            return field
        }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Rows:"), fields[0]], [NSTextField(labelWithString: "Columns:"), fields[1]],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = "Insert Table"
        alert.informativeText = "A new table can have up to \(Table.maximumInsertSize) rows and columns. You can add more later."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Insert")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = fields[0]
        fields[0].nextKeyView = fields[1]
        alert.beginSheetModal(for: window) { [session] response in
            guard response == .alertFirstButtonReturn else { return }
            guard let rows = Int(fields[0].stringValue), let columns = Int(fields[1].stringValue), rows > 0, columns > 0 else {
                return NSSound.beep()
            }
            session.perform(.insertTable(rows: rows, columns: columns))
        }
    }

    private var selectedParagraphFormat: ParagraphFormat { session.selectedParagraphs[0].paragraph.format }

    /// Asks for a number in a sheet, then runs a command with it.
    private func askForNumber(
        _ title: String, _ explanation: String, value: Double, range: ClosedRange<Double>,
        command: @escaping (Double) -> EditorCommand
    ) {
        guard let window = view.window else { return }
        let field = NSTextField(string: value.formatted())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 22)
        field.setAccessibilityLabel(title)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = explanation
        alert.accessoryView = field
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [session] response in
            guard response == .alertFirstButtonReturn else { return }
            guard let number = try? Double(field.stringValue, format: .number) else { return NSSound.beep() }
            session.perform(command(min(max(number, range.lowerBound), range.upperBound)))
        }
    }
}

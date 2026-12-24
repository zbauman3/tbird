import CoreText
import EditorCore
import Foundation

/// Turns a web page into a document.
///
/// The text keeps the look it has on the page. Where that matches tbird's own style, no formatting
/// is stored, so later style changes still apply. The ordinary text and background colors of a site
/// are not kept, because they could be unreadable in light or dark mode.
struct HTMLReader {
    /// What an element passes on to everything inside it.
    private struct Context {
        var text = TextFormat()
        var fontSize = NamedStyle.normal.textFormat.fontSize!
        var paragraph = ParagraphFormat()
        var keepsSpaces = false
        var capitals: LetterCase?
        var isInCode = false, isInColoredCell = false
        var lists = 0, listKind: ListKind?, listLevel: Int?
    }

    private struct Item {
        var marker: ListItem?
        let level: Int
        var isStarted = false
    }

    private let root: Node
    private let sheet: StyleSheet
    private let fonts = Set((CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).map { $0.lowercased() })
    private var leftOut: [LeftOutItem] = []
    private var blocks: [Block] = []

    // The paragraph being read.
    private var runs: [Run] = []
    private var format: ParagraphFormat?
    private var endsInSpace = false
    private var item: Item?
    private var isInTable = false

    /// Names that links on the page point to, and the paragraphs they turned out to be in.
    private var linkedNames: Set<String> = []
    private var waitingNames: [String] = []
    private var anchors: [String: String] = [:]

    init(_ root: Node) {
        self.root = root
        var css = "", names: Set<String> = []
        root.forEach { node in
            if node.name == "style" { css += node.text + "\n" }
            if node.name == "a", let name = Self.internalName(node.attributes["href"]) { names.insert(name) }
        }
        var sheet = StyleSheet(css)
        sheet.findRootSize(in: root)
        self.sheet = sheet
        linkedNames = names
    }

    mutating func read() -> ImportedDocument {
        read(root, Context())
        finishParagraph()
        return ImportedDocument(RichDocument(blocks.map { resolvingLinks($0) }), leftOut: leftOut)
    }

    // MARK: Elements

    private static let blockNames: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "caption", "center", "dd", "details", "dialog", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "html", "li",
        "main", "nav", "ol", "p", "pre", "section", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "ul",
    ]

    private mutating func read(_ node: Node, _ parent: Context) {
        switch node.name {
        // Not the whole head: when copied content starts with a site's own tags, the parser puts it in there.
        case "script", "style", "noscript", "template", "title", "meta", "link", "col", "colgroup": return
        case "br":
            // Browsers add this one to the end of copied text.
            if !node.classes.contains("Apple-interchange-newline") { breakLine(parent) }
            return
        case "img", "svg", "picture":
            // Checklists in Google Docs draw their boxes with images.
            if item?.marker?.kind != .checklist || item?.isStarted == true { leftOut.add("Images") }
            return
        case "hr":
            finishParagraph()
            return leftOut.add("Horizontal lines")
        case "video", "audio", "iframe", "object", "embed", "canvas": return leftOut.add("Videos and other embedded content")
        case "math": return leftOut.add("Equations")
        case "input" where node.attributes["type"]?.lowercased() == "checkbox" && item?.isStarted == false && runs.isEmpty:
            item?.marker = ListItem(.checklist, isChecked: node.attributes["checked"] != nil)
            return
        case "input", "select", "textarea": return leftOut.add("Form fields")
        default: break
        }
        let style = sheet.declarations(for: node)
        if style["display"] == "none" || style["visibility"] == "hidden" || node.attributes["hidden"] != nil { return }
        let isBlock = Self.blockNames.contains(node.name)
        if isBlock { finishParagraph() }
        let context = context(for: node, style, isBlock: isBlock, in: parent)
        for name in [node.attributes["id"], node.name == "a" ? node.attributes["name"] : nil] {
            if let name, linkedNames.contains(name) { waitingNames.append(name) }
        }
        switch node.name {
        case "table" where !isInTable:
            if readTable(node, style, context) { return }
        case "table":
            leftOut.add("Tables inside tables", note: "Their text was kept.")
        case "li": return readItem(node, style, context)
        case "blockquote": leftOut.add("Block quotes", note: "The text was kept.")
        default: break
        }
        readChildren(of: node, context)
        if isBlock { finishParagraph() }
    }

    private mutating func readChildren(of node: Node, _ context: Context) {
        for (index, child) in node.children.enumerated() {
            switch child {
            case .element(let element): read(element, context)
            case .text(var text):
                // The first line break in preformatted text only makes the page easier to write.
                if index == 0, node.name == "pre", text.first?.isNewline == true { text.removeFirst() }
                add(text, context)
            }
        }
    }

    private mutating func readItem(_ node: Node, _ style: StyleSheet.Declarations, _ context: Context) {
        var marker = Self.listKind(style).map { $0.map { ListItem($0) } } ?? (context.lists == 0 ? .bulleted : context.listKind).map { ListItem($0) }
        marker?.markerColor = CSS.color(style["--marker-color"])
        if node.attributes["role"] == "checkbox" {
            marker = ListItem(.checklist, isChecked: node.attributes["aria-checked"] == "true")
        }
        // An item that holds only another list shows no marker of its own.
        item?.isStarted = true
        let outer = item
        let level = context.listLevel ?? max(context.lists - 1, 0)
        item = Item(marker: marker, level: min(level, ParagraphFormat.maximumIndent))
        readChildren(of: node, context)
        finishParagraph()
        if item?.isStarted == false, item?.marker != nil { breakLine(context) }
        item = outer
    }

    /// The kind of list a style asks for. The inner value is `nil` for a list without markers.
    private static func listKind(_ style: StyleSheet.Declarations) -> ListKind?? {
        guard let value = (style["list-style-type"] ?? style["list-style"])?.lowercased() else { return nil }
        if value.contains("none") { return .some(nil) }
        if ["disc", "circle", "square"].contains(where: value.contains) { return .some(.bulleted) }
        if ["decimal", "alpha", "latin", "roman"].contains(where: value.contains) { return .some(.numbered) }
        return nil
    }

    // MARK: Looks

    private mutating func context(for node: Node, _ style: StyleSheet.Declarations, isBlock: Bool, in parent: Context) -> Context {
        var new = parent
        let attributes = node.attributes
        var isUnderlined = false, isStruck = false
        if isBlock {
            new.paragraph.spaceBefore = nil
            new.paragraph.spaceAfter = nil
            new.paragraph.indent = 0
        }
        switch node.name {
        case "b", "strong", "th":
            new.text.bold = true
            new.text.fontWeight = nil
        case "i", "em", "cite", "var", "dfn": new.text.italic = true
        case "u", "ins": isUnderlined = true
        case "s", "strike", "del": isStruck = true
        case "sup": new.text.script = .superscript
        case "sub": new.text.script = .subscript
        case "mark": new.text.highlight = NamedColor.highlight[0].color
        case "small": setFontSize("smaller", &new)
        case "big": setFontSize("larger", &new)
        case "center": new.paragraph.alignment = .center
        case "font":
            if let color = CSS.color(attributes["color"]) { new.text.color = color }
            if let face = attributes["face"] { new.text.fontName = CSS.font(face, installed: fonts) }
            let sizes = ["1": "x-small", "2": "small", "3": "medium", "4": "large", "5": "x-large", "6": "xx-large", "7": "xxx-large"]
            if let size = attributes["size"].flatMap({ sizes[$0] }) { setFontSize(size, &new) }
        case "a":
            if let address = attributes["href"] { new.text.link = link(address) }
        case "h1", "h2", "h3", "h4", "h5", "h6": setStyle(NamedStyle(rawValue: "heading" + node.name.dropFirst())!, &new)
        case "p" where node.classes.contains("title"): setStyle(.title, &new)
        case "p" where node.classes.contains("subtitle"): setStyle(.subtitle, &new)
        case "code", "kbd", "samp", "tt", "pre":
            if !new.isInCode { leftOut.add("Code formatting", note: "The text was kept.") }
            new.isInCode = true
            if node.name == "pre" { new.keepsSpaces = true }
        case "ul", "ol":
            new.lists += 1
            new.listKind = Self.listKind(style) ?? (node.name == "ol" ? .numbered : .bulleted)
            // Pages exported from Google Docs give the level in a name such as "lst-kix_abc-1".
            new.listLevel = node.classes.first { $0.hasPrefix("lst-") }.flatMap { $0.split(separator: "-").last }.flatMap { Int($0) }
        default: break
        }

        // Text. The size comes first, because other values can depend on it.
        switch style["vertical-align"] {
        case "super" where !isBlock: new.text.script = .superscript
        case "sub" where !isBlock: new.text.script = .subscript
        case "baseline" where !isBlock: new.text.script = nil
        default: break
        }
        // Raised text is already drawn smaller in tbird.
        if let size = style["font-size"], new.text.script == parent.text.script || new.text.script == nil { setFontSize(size, &new) }
        if let weight = style["font-weight"] { setWeight(weight, &new.text) }
        if let value = style["font-style"] { new.text.italic = value.hasPrefix("italic") || value.hasPrefix("oblique") }
        if let family = style["font-family"], family != "inherit" { new.text.fontName = CSS.font(family, installed: fonts) }
        if let caps = style["font-variant-caps"] ?? style["font-variant"] { new.text.smallCaps = caps.contains("small-caps") }
        if let color = CSS.color(style["color"]) { new.text.color = color }
        if let spacing = style["letter-spacing"] {
            let points = CSS.points(spacing, em: new.fontSize)
            new.text.letterSpacing = points == 0 ? nil : points
        }
        switch style["text-transform"] {
        case "uppercase": new.capitals = .uppercase
        case "lowercase": new.capitals = .lowercase
        case "none": new.capitals = nil
        default: break
        }
        if let lines = style["text-decoration-line"] ?? style["text-decoration"] {
            isUnderlined = lines.contains("underline")
            isStruck = lines.contains("line-through")
        }
        if isUnderlined { new.text.underline = true }
        if isStruck { new.text.strikethrough = true }
        if let spaces = style["white-space"] ?? style["white-space-collapse"] {
            new.keepsSpaces = spaces.hasPrefix("pre") || spaces == "break-spaces"
        }
        if let background = CSS.color(style["background-color"]) {
            if !isBlock {
                new.text.highlight = background
            } else if !["body", "html", "table", "tbody", "thead", "tfoot", "tr", "td", "th"].contains(node.name), !background.isNeutral {
                leftOut.add("Shading behind paragraphs", note: "The text was kept.")
            }
        }

        // Paragraphs.
        guard isBlock else { return new }
        switch (style["text-align"] ?? attributes["align"])?.lowercased() {
        case "left", "start", "-webkit-left": new.paragraph.alignment = nil
        case "center", "-webkit-center": new.paragraph.alignment = .center
        case "right", "end", "-webkit-right": new.paragraph.alignment = .right
        case "justify": new.paragraph.alignment = .justified
        default: break
        }
        // For tables, these describe the table instead of the text around it.
        if node.name == "table" { new.paragraph.alignment = parent.paragraph.alignment }
        if let height = style["line-height"] {
            let multiple = Double(height) ?? CSS.points(height, em: new.fontSize).map { $0 / new.fontSize }
            new.paragraph.lineSpacing = multiple.flatMap { value in
                let spacing = min(max((value / normalLineHeight * 100).rounded() / 100, 0.5), 10)
                return value <= 0 || abs(spacing - ParagraphFormat.defaultLineSpacing) < 0.02 ? nil : spacing
            }
        }
        let isParagraph = node.name == "p" || node.name == "li" || node.name == "div" || node.name.first == "h" && node.name.count == 2
        if isParagraph {
            new.paragraph.spaceBefore = CSS.points(style["margin-top"], em: new.fontSize).map { min(max($0, 0), 500) }
            new.paragraph.spaceAfter = CSS.points(style["margin-bottom"], em: new.fontSize).map { min(max($0, 0), 500) }
        }
        if isParagraph, node.name != "div", node.name != "li" {
            let left = (CSS.points(style["margin-left"], em: new.fontSize) ?? 0) + (CSS.points(style["padding-left"], em: new.fontSize) ?? 0)
            new.paragraph.indent = min(max(Int((left / indentPoints).rounded()), 0), ParagraphFormat.maximumIndent)
        }
        return new
    }

    private func setStyle(_ style: NamedStyle, _ context: inout Context) {
        context.paragraph.style = style
        context.fontSize = style.textFormat.fontSize!
        context.text.fontSize = nil
        context.text.bold = nil
        context.text.fontWeight = nil
    }

    private func setFontSize(_ value: String, _ context: inout Context) {
        guard let size = CSS.fontSize(value, parent: context.fontSize) else { return }
        context.fontSize = min(max((size * 100).rounded() / 100, 1), 400)
        context.text.fontSize = context.fontSize
    }

    private func setWeight(_ value: String, _ format: inout TextFormat) {
        let number: Double? = switch value.lowercased() {
        case "normal": 400
        case "bold", "bolder": 700
        case "lighter": 300
        default: Double(value)
        }
        guard let number else { return }
        format.bold = (650..<750).contains(number)
        format.fontWeight = switch number {
        case ..<250: .thin
        case ..<350: .light
        case ..<450: nil
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: nil
        case ..<850: .heavy
        default: .black
        }
    }

    /// Leaves out what the paragraph style gives the text anyway, and the ordinary colors of the site.
    private static func tidied(_ format: TextFormat, in style: NamedStyle, isInColoredCell: Bool) -> TextFormat {
        var result = format
        let base = style.textFormat
        if result.bold == base.bold ?? false { result.bold = nil }
        if result.italic == base.italic ?? false { result.italic = nil }
        if result.smallCaps == false { result.smallCaps = nil }
        if let size = result.fontSize, abs(size - base.fontSize!) < 0.05 { result.fontSize = nil }
        if result.link != nil {
            result.color = nil
            result.underline = nil
        }
        if let highlight = result.highlight {
            // Light text on a dark background is how a whole site in dark mode looks.
            let isDarkSite = highlight.isNearBlack && result.color?.isLightGray != false
            if highlight.isNearWhite || isDarkSite { result.highlight = nil }
        }
        if let color = result.color {
            let isUnreadable = color.isLightGray && result.highlight == nil && !isInColoredCell
            if color.isNearBlack || isUnreadable || color.isClose(to: base.color) { result.color = nil }
        }
        return result
    }

    // MARK: Paragraphs

    private mutating func add(_ text: String, _ context: Context) {
        var text = text
        switch context.capitals {
        case .uppercase: text = text.uppercased()
        case .lowercase: text = text.lowercased()
        default: break
        }
        let look = Self.tidied(context.text, in: context.paragraph.style, isInColoredCell: context.isInColoredCell)
        if context.keepsSpaces {
            for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                if index > 0 { breakLine(context) }
                if line.isEmpty { continue }
                if format == nil { format = context.paragraph }
                runs.append(Run(String(line), look))
                endsInSpace = false
            }
            return
        }
        var result = ""
        for character in text {
            if character == " " || character == "\t" || character == "\u{c}" || character.isNewline {
                if !endsInSpace, !(runs.isEmpty && result.isEmpty) { result.append(" ") }
                endsInSpace = true
            } else {
                result.append(character)
                endsInSpace = false
            }
        }
        guard !result.isEmpty else { return }
        if format == nil { format = context.paragraph }
        runs.append(Run(result, look))
    }

    /// Ends the line, even when it is empty.
    private mutating func breakLine(_ context: Context) {
        if format == nil { format = context.paragraph }
        finishParagraph()
    }

    /// Adds the paragraph being read, if there is one.
    private mutating func finishParagraph() {
        defer {
            runs = []
            format = nil
            endsInSpace = false
        }
        guard var format else { return }
        if endsInSpace, runs.last?.text.last == " " { runs[runs.count - 1].text.removeLast() }
        // Many pages use a special space to keep an empty line open.
        if runs.allSatisfy({ $0.text.allSatisfy { $0 == "\u{a0}" } }) { runs = [] }
        if let current = item {
            format.list = current.isStarted ? nil : current.marker
            // More paragraphs in the same item have no marker, and line up with the first one.
            let isLater = current.isStarted && current.marker != nil
            format.indent = min(current.level + (isLater ? 1 : 0), ParagraphFormat.maximumIndent)
            item?.isStarted = true
        }
        let usual: (before: Double, after: Double) = isInTable ? (0, 0) : format.list == nil ? format.style.spacing : (0, 2)
        if format.spaceBefore == usual.before { format.spaceBefore = nil }
        if format.spaceAfter == usual.after { format.spaceAfter = nil }
        if let name = waitingNames.first {
            format.anchor = name
            for other in waitingNames { anchors[other] = name }
            waitingNames = []
        }
        blocks.append(.paragraph(Paragraph(runs, format: format)))
    }

    // MARK: Tables

    /// Returns `false` if there are no cells.
    private mutating func readTable(_ node: Node, _ style: StyleSheet.Declarations, _ context: Context) -> Bool {
        var rows: [(cells: [(node: Node, context: Context, style: StyleSheet.Declarations)], height: Double, background: DocumentColor?)] = []
        var widths: [Double] = []
        func width(_ node: Node) -> Double {
            let text = sheet.declarations(for: node)["width"] ?? node.attributes["width"] ?? ""
            return Double(text.prefix { $0.isNumber || $0 == "." }) ?? 0
        }
        func collect(_ parent: Node, _ context: Context) {
            for child in parent.elements {
                switch child.name {
                case "caption":
                    read(child, context)
                case "colgroup": collect(child, context)
                case "col":
                    widths += Array(repeating: width(child), count: min(max(Int(child.attributes["span"] ?? "") ?? 1, 1), 100))
                case "thead", "tbody", "tfoot":
                    collect(child, self.context(for: child, sheet.declarations(for: child), isBlock: true, in: context))
                case "tr":
                    let style = sheet.declarations(for: child)
                    if style["display"] == "none" { continue }
                    let inner = self.context(for: child, style, isBlock: true, in: context)
                    let cells = child.elements.filter { $0.name == "td" || $0.name == "th" }.map { cell in
                        let style = sheet.declarations(for: cell)
                        return (cell, self.context(for: cell, style, isBlock: true, in: inner), style)
                    }
                    let height = CSS.points(style["height"], em: inner.fontSize) ?? 0
                    if !cells.isEmpty { rows.append((cells, height, CSS.color(style["background-color"] ?? child.attributes["bgcolor"]))) }
                default: break
                }
            }
        }
        collect(node, context)
        guard !rows.isEmpty else { return false }

        let outer = (blocks: blocks, item: item)
        let tableBorder = CSS.border(style, em: context.fontSize) ?? (node.attributes["border"] == "0" ? CSS.Border(width: 0) : nil)
        var grid: [[Int: Cell]] = Array(repeating: [:], count: rows.count)
        var firstWidths: [Double] = []
        isInTable = true
        item = nil
        for (row, source) in rows.enumerated() {
            var column = 0
            for (node, context, style) in source.cells {
                while grid[row][column] != nil { column += 1 }
                let background = (CSS.color(style["background-color"] ?? node.attributes["bgcolor"]) ?? source.background)
                    .flatMap { $0.isNearWhite || $0.isNearBlack ? nil : $0 }
                var context = context
                context.isInColoredCell = background != nil
                blocks = []
                readChildren(of: node, context)
                finishParagraph()
                var format = Self.cellFormat(node, style, tableBorder, em: context.fontSize)
                format.background = background
                let paragraphs = blocks.compactMap { if case .paragraph(let paragraph) = $0 { paragraph } else { nil } }

                let columnSpan = min(max(Int(node.attributes["colspan"] ?? "") ?? 1, 1), 100)
                let rowSpan = min(max(Int(node.attributes["rowspan"] ?? "") ?? 1, 1), rows.count - row)
                if columnSpan > 1 || rowSpan > 1 {
                    leftOut.add("Merged cells", note: "They were split into separate cells. Their text is in the first one.")
                }
                for (r, c) in (row..<row + rowSpan).flatMap({ r in (column..<column + columnSpan).map { (r, $0) } }) where grid[r][c] == nil {
                    grid[r][c] = r == row && c == column ? Cell(paragraphs, format: format) : Cell(format: format)
                }
                if row == 0, columnSpan == 1 { firstWidths.append(width(node)) }
                column += columnSpan
            }
        }
        isInTable = false
        (blocks, item) = outer
        let columns = (grid.compactMap { $0.keys.max() }.max() ?? 0) + 1
        let known = [widths, firstWidths].first { $0.count == columns && $0.allSatisfy { $0 > 0 } }
        blocks.append(.table(Table(
            cells: grid.map { row in (0..<columns).map { row[$0] ?? Cell() } }, columnWidths: known, rowHeights: rows.map(\.height)
        )))
        return true
    }

    private static func cellFormat(_ node: Node, _ style: StyleSheet.Declarations, _ tableBorder: CSS.Border?, em: Double) -> CellFormat {
        var format = CellFormat()
        if let border = CSS.border(style, em: em) ?? tableBorder {
            format.borderWidth = min(max(border.width ?? 1, 0), 20)
            format.borderColor = border.color.flatMap { $0.isNearBlack ? nil : $0 }
        }
        if let padding = CSS.points(style["padding-left"] ?? style["padding-top"], em: em) { format.padding = min(max(padding, 0), 72) }
        switch style["vertical-align"] ?? node.attributes["valign"] {
        case "middle": format.verticalAlignment = .middle
        case "bottom": format.verticalAlignment = .bottom
        default: break
        }
        return format
    }

    // MARK: Links

    private static func internalName(_ address: String?) -> String? {
        guard let address, address.hasPrefix("#"), address.count > 1 else { return nil }
        return address.dropFirst().removingPercentEncoding ?? String(address.dropFirst())
    }

    private mutating func link(_ address: String) -> String? {
        // These are checked at the end, once it is known where every name is.
        if let name = Self.internalName(address) { return "#" + name }
        var address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // Pages exported from Google Docs send every link through Google.
        if let parts = URLComponents(string: address), parts.host == "www.google.com", parts.path == "/url",
           let target = parts.queryItems?.first(where: { $0.name == "q" })?.value { address = target }
        // Without a scheme, a link points to another part of the website.
        if URL(string: address)?.scheme != nil, let link = LinkAddress.completed(address) { return link }
        if !address.isEmpty { leftOut.add("Links to other files or headings", note: "The text was kept.") }
        return nil
    }

    private mutating func resolvingLinks(_ block: Block) -> Block {
        switch block {
        case .paragraph(let paragraph): return .paragraph(resolvingLinks(paragraph))
        case .table(let table):
            var rows: [[Cell]] = []
            for row in table.rows {
                var cells: [Cell] = []
                for cell in row {
                    var paragraphs: [Paragraph] = []
                    for paragraph in cell.paragraphs { paragraphs.append(resolvingLinks(paragraph)) }
                    cells.append(Cell(paragraphs, format: cell.format))
                }
                rows.append(cells)
            }
            return .table(Table(cells: rows, columnWidths: table.columnWidths, rowHeights: table.rowHeights))
        }
    }

    private mutating func resolvingLinks(_ paragraph: Paragraph) -> Paragraph {
        guard paragraph.runs.contains(where: { $0.format.link?.hasPrefix("#") == true }) else { return paragraph }
        var runs = paragraph.runs
        for index in runs.indices {
            guard let link = runs[index].format.link, link.hasPrefix("#") else { continue }
            runs[index].format.link = anchors[String(link.dropFirst())].map { "#" + $0 }
            if runs[index].format.link == nil { leftOut.add("Links to other files or headings", note: "The text was kept.") }
        }
        return Paragraph(runs, format: paragraph.format)
    }
}

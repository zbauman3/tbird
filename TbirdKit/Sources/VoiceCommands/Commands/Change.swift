import CoreText
import EditorCore
import Foundation

extension CommandTree {
    static let change = CommandNode.group(
        "change", "Change", "Change text: delete it, replace it, or change how it looks",
        ["make", "change", "turn", "set", "put", "format", "give", "apply"],
        [
            delete, replace, clipboard,
            style, weight, size, font, color, highlight, letterSpacing, clear, copyStyle, letterCase, link,
            paragraphStyle, alignment, lineSpacing, spaceAround, indent, list, check,
            table,
        ]
    )

    // MARK: Text itself

    private static let delete = CommandNode.action(
        "delete", "Delete", "Delete or remove text",
        ["delete", "erase", "remove", "get rid of", "scratch", "take out", "take … out", "backspace"]
            // "Scratch that" by itself is undo.
            + ["character", "letter", "word", "sentence", "paragraph", "line"].map { "scratch that \($0)" },
        usesTarget: true, phrasesNameTarget: true
    ) { details in
        guard let target = details.target else { return [.run(.delete(.backward, .character, closingGap: true), times: details.times)] }
        return target.steps(countingFrom: .previous) + [.run(.delete(.backward, .character, closingGap: true))]
    }

    private static let replace = CommandNode.group("replace", "Replace", "Replace words with other words", [
        .action("all", "Replace all", "Everywhere in the document", ["replace all", "replace every", "swap all", "replace everywhere"],
                textAfter: ["replace all", "replace every", "swap all", "replace everywhere"], hasReplacement: true) { details in
            guard let text = details.text, let replacement = details.replacement else { return [replaceHint] }
            return [.run(.replaceAll(FindQuery(text), with: replacement))]
        },
        .action("one", "Replace", "The selection, or the next place where the words appear", ["replace", "swap"],
                textAfter: ["replace", "swap"], hasReplacement: true) { details in
            guard let replacement = details.replacement else { return [replaceHint] }
            let insert = VoiceStep.run(.insertPlainText(replacement, matchingDestination: true))
            if let target = details.target { return target.steps(countingFrom: .next) + [insert] }
            if let text = details.text { return [.run(.find(FindQuery(text), .forward)), insert] }
            return [.requireSelection, insert]
        },
    ])
    private static let replaceHint = VoiceStep.refuse("Say what to replace, and with what. Try “replace good with great”.")

    private static let clipboard = CommandNode.group("clipboard", "Clipboard", "Cut, copy, or paste", [
        .action("cut", "Cut", "Cut text to the clipboard", ["cut"], usesTarget: true) { $0.selectingTarget + [.requireSelection, .clipboard(.cut)] },
        .action("copy", "Copy", "Copy text to the clipboard", ["copy"], usesTarget: true) { $0.selectingTarget + [.requireSelection, .clipboard(.copy)] },
        .action("paste", "Paste", "Paste from the clipboard", ["paste"]) { _ in [.clipboard(.paste)] },
        .action("plain", "Paste without formatting", "Paste only the text", ["paste … without formatting", "paste … without style", "paste … plain", "paste … match style"]) { _ in
            [.clipboard(.pastePlain)]
        },
    ])

    // MARK: Looks of text

    /// Wordings for turning something off: "unbold", "not bold", "remove the bold".
    private static func off(_ names: [String]) -> [String] {
        names.flatMap { name in
            ["un\(name)", "not \(name)", "no \(name)", "no more \(name)", "without \(name)", "remove … \(name)", "delete … \(name)", "clear … \(name)",
             "get rid of … \(name)", "take off … \(name)", "take … \(name) off", "turn off … \(name)", "turn … \(name) off", "stop \(name)"]
        }
    }

    /// Voice never toggles: saying "bold" twice leaves the text bold (ADR-0017).
    private static func onOff(_ toggle: TextToggle, _ title: String, _ meaning: String, _ names: [String]) -> [CommandNode] {
        [
            .change(toggle.rawValue, title, meaning, names, .formatText(toggle.change(to: true))),
            .change("no-\(toggle.rawValue)", "No \(title.lowercased())", "Turn off \(title.lowercased())", off(names), .formatText(toggle.change(to: false))),
        ]
    }

    private static let style = CommandNode.group(
        "style", "Style", "Bold, italic, underline, strikethrough, small caps, superscript, or subscript",
        onOff(.bold, "Bold", "Bold text", ["bold", "bolded"])
            + onOff(.italic, "Italic", "Italic, slanted text", ["italic", "italics", "italicize", "italicized"])
            + onOff(.underline, "Underline", "A line under the text", ["underline", "underlined"])
            + onOff(.strikethrough, "Strikethrough", "Strikethrough, a line through the text", ["strikethrough", "strike through", "strike out", "cross out", "cross … out", "crossed out"])
            + onOff(.smallCaps, "Small caps", "Capitals the size of small letters", ["small caps", "small capitals"])
            + onOff(.superscript, "Superscript", "Superscript, small and raised", ["superscript"])
            + onOff(.subscript, "Subscript", "Subscript, small and lowered", ["subscript"])
    )

    private static let weight = CommandNode.group("weight", "Weight", "Make letters light, medium, heavy, or another thickness", [
        weight(.thin, ["thin"]), weight(.light, ["light", "lighter"]), weight(nil, ["regular weight", "normal weight", "default weight"]),
        weight(.medium, ["medium", "medium weight"]), weight(.semibold, ["semibold", "semi bold"]),
        weight(.heavy, ["heavy", "heavier"]), weight(.black, ["black weight", "extra heavy", "heaviest"]),
    ])
    private static func weight(_ weight: FontWeight?, _ phrases: [String]) -> CommandNode {
        let name = (weight ?? .regular).rawValue
        return .change(name, "\(name.capitalized) weight", "\(name) weight", phrases, .formatText(.fontWeight(weight)))
    }

    private static let size = CommandNode.group("size", "Size", "Change how large text is", [
        .action("bigger", "Bigger", "Larger text", ["bigger", "larger", "points bigger", "points larger", "point bigger", "point larger", "increase … size", "enlarge"], usesTarget: true) {
            $0.selectingTarget + [.run(.changeFontSize(by: $0.number ?? 1))]
        },
        .action("smaller", "Smaller", "Smaller text", ["smaller", "points smaller", "point smaller", "decrease … size", "reduce … size", "shrink"], usesTarget: true) {
            $0.selectingTarget + [.run(.changeFontSize(by: -($0.number ?? 1)))]
        },
        .change("normal", "Normal size", "The usual size of the text style", ["normal size", "regular size", "default size", "reset … size"], .formatText(.fontSize(nil))),
        .action("points", "Size", "An exact size in points", ["size", "font size", "text size", "points", "point"], usesTarget: true) { details in
            guard let size = details.number, size > 0 else { return [.refuse("Say a size, such as “size 18”.")] }
            return details.selectingTarget + [.run(.formatText(.fontSize(size)))]
        },
    ])

    private static let font = CommandNode.group("font", "Font", "Change the font family", [
        .change("system", "System font", "The usual font", ["system font", "default font", "normal font", "regular font"], .formatText(.fontName(nil))),
        .action("named", "Font", "A font the user names", ["font"], usesTarget: true, textAfter: ["font", "font to", "font … to"]) { details in
            guard let name = details.text else { return [.refuse("Say a font, such as “change the font to Georgia”.")] }
            let families = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
            guard let family = families.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
                return [.refuse("There is no font called “\(name)”.")]
            }
            return details.selectingTarget + [.run(.formatText(.fontName(family)))]
        },
    ])

    private static let color = CommandNode.group(
        "color", "Color", "Change the color of the letters", ["color", "text color", "font color"],
        NamedColor.text.map { named in
            .change(named.name.lowercased(), "\(named.name) text", "\(named.name.lowercased()) letters", [named.name], .formatText(.color(named.color)))
        } + [
            .change("automatic", "Automatic color", "The usual color", ["normal color", "default color", "automatic color", "no color", "remove … color"], .formatText(.color(nil))),
        ]
    )

    private static let highlight = CommandNode.group(
        "highlight", "Highlight", "Put a color behind text, like a marker pen",
        ["highlight", "highlighted", "highlighter", "highlighting"] + off(["highlight", "highlighting"]),
        // The names of colors alone mean the color of the letters.
        includesChildPhrases: false, otherwise: "yellow",
        NamedColor.highlight.map { named in
            .change(named.name.lowercased(), "\(named.name) highlight", "\(named.name.lowercased()) behind the text", [named.name], .formatText(.highlight(named.color)))
        } + [.change("none", "No highlight", "Remove the highlight", off(["highlight", "highlighting"]), .formatText(.highlight(nil)))]
    )

    private static let letterSpacing = CommandNode.group("letter-spacing", "Letter spacing", "Move letters closer together or further apart", [
        .change("normal", "Normal letter spacing", "The usual spacing", ["normal letter spacing", "default letter spacing", "reset … letter spacing"], .formatText(.letterSpacing(nil))),
        .change("tight", "Tight letter spacing", "Closer together", ["tight letter spacing", "tighter letter spacing", "letters closer", "letter spacing … tight", "letter spacing … tighter"], .formatText(.letterSpacing(-0.5))),
        .change("loose", "Loose letter spacing", "Further apart", ["loose letter spacing", "looser letter spacing", "letter spacing", "letters further apart", "letters farther apart", "letter spacing … loose", "letter spacing … looser"], .formatText(.letterSpacing(1))),
        .change("very-loose", "Very loose letter spacing", "Much further apart", ["very loose letter spacing", "letter spacing … very loose"], .formatText(.letterSpacing(2.5))),
    ])

    private static let clear = CommandNode.change(
        "clear", "Clear formatting", "Remove all formatting from text",
        ["formatting", "styling", "all formatting", "all styling"].flatMap { ["clear … \($0)", "remove … \($0)", "reset … \($0)", "no \($0)"] } + ["plain", "plain text", "unformatted", "unformat"],
        .formatText(.clear)
    )

    private static let copyStyle = CommandNode.group("copy-style", "Copy style", "Take the look of some text and use it on other text", [
        .change("copy", "Copy style", "Remember the look of this text", ["copy … style", "copy … formatting", "copy … format"], .copyFormat),
        .change("paste", "Paste style", "Use the remembered look here", ["paste … style", "paste … formatting", "paste … format"], .pasteFormat),
    ])

    private static let letterCase = CommandNode.group("case", "Capitalization", "Change between capital and small letters", [
        .change("upper", "Uppercase", "All capital letters", ["uppercase", "upper case", "all caps", "all capitals", "capital letters"], .changeCase(.uppercase)),
        .change("lower", "Lowercase", "All small letters", ["lowercase", "lower case", "no caps", "no capitals", "small letters"], .changeCase(.lowercase)),
        .change("title", "Title case", "A capital letter for each word", ["title case", "capitalize", "capitalized", "capitalise"], .changeCase(.titleCase)),
    ])

    private static let link = CommandNode.change("unlink", "Remove link", "Remove a link, but keep its text", off(["link", "hyperlink"]), .setLink(nil))

    // MARK: Paragraphs

    private static func paragraph(_ id: String, _ title: String, _ meaning: String, _ phrases: [String], _ change: ParagraphChange) -> CommandNode {
        .change(id, title, meaning, phrases, .formatParagraphs(change))
    }

    private static let paragraphStyle = CommandNode.group("paragraph-style", "Paragraph style", "Turn a paragraph into a heading, a title, or normal text", [
        paragraph("normal", "Normal text", "An ordinary paragraph", ["normal text", "body text", "regular text", "normal paragraph", "regular paragraph"]
            // Not "remove the heading", which could also mean its text.
            + ["heading", "header", "title", "subtitle"].flatMap { ["not … \($0)", "no \($0)"] }, .style(.normal)),
        paragraph("title", "Title", "The title of the document", ["title"], .style(.title)),
        paragraph("subtitle", "Subtitle", "The line under the title", ["subtitle", "sub title"], .style(.subtitle)),
    ] + [NamedStyle.heading1, .heading2, .heading3, .heading4, .heading5, .heading6].enumerated().map { index, style in
        let level = index + 1
        let plain = level == 1 ? ["heading", "header"] : level == 2 ? ["subheading", "sub heading"] : []
        return paragraph("heading\(level)", "Heading \(level)", "A level \(level) heading", plain + ["heading \(level)", "header \(level)", "level \(level) heading", "heading level \(level)"], .style(style))
    })

    /// "Move this to the right". Only "go" moves the cursor.
    private static func placed(_ side: String) -> [String] {
        ["move", "put", "push", "place", "shift"].flatMap { ["\($0) … to the \(side)", "\($0) … on the \(side)"] }
    }

    private static let alignment = CommandNode.group("alignment", "Alignment", "Line paragraphs up with the left, the right, the middle, or both sides", [
        paragraph("left", "Align left", "Against the left side", ["align … left", "left align", "left aligned", "to the left"] + placed("left"), .alignment(.left)),
        paragraph("center", "Center", "In the middle", ["center", "centered", "centre", "centred", "in the middle"], .alignment(.center)),
        paragraph("right", "Align right", "Against the right side", ["align … right", "right align", "right aligned", "to the right"] + placed("right"), .alignment(.right)),
        paragraph("justified", "Justify", "Straight on both sides", ["justify", "justified"], .alignment(.justified)),
    ])

    private static let lineSpacing = CommandNode.group("line-spacing", "Line spacing", "Change the space between lines", [
        paragraph("single", "Single spacing", "No extra space", ["single space", "single spaced", "single spacing"], .lineSpacing(1)),
        paragraph("half", "1.5 spacing", "Half a line extra", ["1.5 spacing", "1.5 spaced", "1.5 line spacing", "one and a half spacing", "one and a half spaced"], .lineSpacing(1.5)),
        paragraph("double", "Double spacing", "A whole line extra", ["double space", "double spaced", "double spacing"], .lineSpacing(2)),
        paragraph("normal", "Normal line spacing", "The usual spacing", ["normal line spacing", "default line spacing", "normal spacing", "default spacing", "reset … line spacing"], .lineSpacing(nil)),
        .action("exact", "Line spacing", "A number of lines", ["line spacing"], usesTarget: false) { details in
            guard let number = details.number, number > 0 else { return [.refuse("Say how much, such as “double spacing” or “line spacing 1.5”.")] }
            return [.run(.formatParagraphs(.lineSpacing(number)))]
        },
    ])

    private static let spaceAround = CommandNode.group("space-around", "Space around paragraphs", "Remove or restore the space above and below paragraphs", [
        paragraph("no-before", "No space before", "Remove the space above", ["no space before", "no space above", "remove … space before", "remove … space above"], .spaceBefore(0)),
        paragraph("no-after", "No space after", "Remove the space below", ["no space after", "no space below", "remove … space after", "remove … space below"], .spaceAfter(0)),
        paragraph("before", "Normal space before", "The usual space above", ["space before", "space above"], .spaceBefore(nil)),
        paragraph("after", "Normal space after", "The usual space below", ["space after", "space below"], .spaceAfter(nil)),
    ])

    private static let indent = CommandNode.group("indent", "Indent", "Indent paragraphs, or move them back out", [
        .action("in", "Indent", "Further from the left side", ["indent", "indented", "increase … indent", "more indent"], usesTarget: true) {
            $0.selectingTarget + [.run(.formatParagraphs(.indent(by: $0.times)))]
        },
        .action("out", "Outdent", "Closer to the left side", ["outdent", "decrease … indent", "less indent"] + off(["indent"]), usesTarget: true) {
            $0.selectingTarget + [.run(.formatParagraphs(.indent(by: -$0.times)))]
        },
    ])

    private static let list = CommandNode.group("list", "List", "Lists with bullets, numbers, or check boxes", [
        paragraph("bulleted", "Bulleted list", "A list with dots", ["list", "bullet", "bullets", "bulleted", "bullet list", "bulleted list", "bullet point", "bullet points"], .list(.bulleted)),
        paragraph("numbered", "Numbered list", "A list with numbers", ["numbered", "numbered list", "number list", "ordered list"], .list(.numbered)),
        paragraph("checklist", "Checklist", "A list with boxes to check", ["checklist", "check list", "to do list", "todo list", "checkboxes", "check boxes"], .list(.checklist)),
        paragraph("none", "No list", "Ordinary paragraphs again", off(["list", "bullet", "bullets", "bullet points", "numbers", "checklist", "checkboxes"]) + ["not a list", "out of the list"], .list(nil)),
    ])

    private static let check = CommandNode.group("check", "Check", "Mark a checklist item as done or not done", [
        paragraph("on", "Check off", "Finished", ["check", "check off", "check … off", "checked", "tick", "tick … off", "mark … done", "mark … complete", "mark … completed", "mark … finished"], .checked(true)),
        paragraph("off", "Uncheck", "Not finished", ["uncheck", "unchecked", "untick", "not done", "mark … not done", "mark … undone", "mark … incomplete", "mark … unfinished"], .checked(false)),
    ])

    // MARK: Tables

    private static let table = CommandNode.group("table", "Table", "Add or delete rows and columns of the table with the cursor", [
        rows("row-below", "Add row below", "A new row under this one", adding("row", ["below", "after", "under"]) + adding("row"), .insertTableRow(.after)),
        rows("row-above", "Add row above", "A new row over this one", adding("row", ["above", "before", "over"]), .insertTableRow(.before)),
        rows("column-right", "Add column right", "A new column after this one", adding("column", ["right", "after"]) + adding("column"), .insertTableColumn(.after)),
        rows("column-left", "Add column left", "A new column before this one", adding("column", ["left", "before"]), .insertTableColumn(.before)),
        rows("delete-row", "Delete row", "Delete this row", ["delete … row", "remove … row", "delete … rows", "remove … rows", "get rid of … row"], .deleteTableRows),
        rows("delete-column", "Delete column", "Delete this column", ["delete … column", "remove … column", "delete … columns", "remove … columns", "get rid of … column"], .deleteTableColumns),
        rows("delete-table", "Delete table", "Delete the whole table", ["delete … table", "remove … table", "get rid of … table"], .deleteTable),
    ])
    /// "add a row", "insert 3 columns to the left"
    private static func adding(_ name: String, _ sides: [String] = [""]) -> [String] {
        sides.flatMap { side in
            ["add", "insert", "new"].flatMap { verb in [name, name + "s"].map { side.isEmpty ? "\(verb) … \($0)" : "\(verb) … \($0) … \(side)" } }
        }
    }
    private static func rows(_ id: String, _ title: String, _ meaning: String, _ phrases: [String], _ command: EditorCommand) -> CommandNode {
        .action(id, title, meaning, phrases) { [.run(command, times: $0.times)] }
    }
}

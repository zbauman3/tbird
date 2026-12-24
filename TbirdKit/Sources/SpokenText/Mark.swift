/// Something that is said by name, and written as a character: a comma, a quote, a new line.
public struct Mark: Hashable, Sendable {
    /// How a mark sits beside the text before it.
    public enum Before: Hashable, Sendable {
        /// With a space between, like "&".
        case space
        /// Without a space.
        case touches
        /// Without a space, even if there is one already, like a comma.
        case hugs
    }

    /// Punctuation that speech recognition put beside the name of a mark, usually because of a pause.
    public enum Automatic: Hashable, Sendable {
        /// The mark takes its place.
        case replaced
        /// Only commas go. A sentence can end before a new line.
        case replacedIfComma
        case kept
    }

    /// Permanent, for tests and logs.
    public let id: String
    public let name: String
    /// What is written. Line breaks are "\n".
    public let text: String
    /// What people say for it.
    public let wordings: [String]
    /// Everyday words, such as "space". They only count if nothing but marks is said.
    public var wordingsAlone: [String] = []
    /// Words that count only in text, and only if the phrase is nothing else. As a command they mean
    /// something different: "next line" moves the cursor.
    public var wordingsAloneInText: [String] = []
    /// Words that count only if the closing mark follows in the same phrase: "quote" before "unquote".
    public var wordingsWhenClosed: [String] = []
    /// How a recognizer may write it by itself.
    public var symbols: [String] = []
    public var before = Before.hugs
    public var touchesAfter = false
    public var automaticBefore = Automatic.replaced
    public var automaticAfter = Automatic.replaced
    /// The next word gets a capital letter.
    public var endsSentence = false
    /// An opening and a closing mark, if this only says that one of them is meant. The text before it decides.
    public var openingAndClosing: [Mark] = []
}

/// The marks that can be said. Plain data: to add a mark, add an entry.
public struct MarkList: Sendable {
    public var marks: [Mark]

    public init(_ marks: [Mark]) { self.marks = marks }

    /// The mark that a recognizer writes as some characters.
    public func mark(for symbol: String) -> Mark? { marks.first { $0.symbols.contains(symbol) } }

    private static let openQuote = Mark(id: "open-quote", name: "open quote", text: "“", wordings: ["open quote", "open quotes", "begin quote", "open quotation mark"], wordingsWhenClosed: ["quote"], symbols: ["“"], before: .space, touchesAfter: true, automaticBefore: .kept)
    private static let closeQuote = Mark(id: "close-quote", name: "close quote", text: "”", wordings: ["close quote", "close quotes", "closed quote", "end quote", "unquote", "close quotation mark"], symbols: ["”"], automaticBefore: .replacedIfComma, automaticAfter: .kept)

    public static let standard = MarkList([
        // Punctuation takes the place of what the recognizer wrote beside it.
        Mark(id: "period", name: "period", text: ".", wordings: ["period", "full stop"], symbols: ["."], endsSentence: true),
        Mark(id: "comma", name: "comma", text: ",", wordings: ["comma"], symbols: [","]),
        Mark(id: "question-mark", name: "question mark", text: "?", wordings: ["question mark"], symbols: ["?"], endsSentence: true),
        Mark(id: "exclamation-point", name: "exclamation point", text: "!", wordings: ["exclamation point", "exclamation mark"], symbols: ["!"], endsSentence: true),
        Mark(id: "colon", name: "colon", text: ":", wordings: ["colon"], symbols: [":"]),
        Mark(id: "semicolon", name: "semicolon", text: ";", wordings: ["semicolon", "semi colon"], symbols: [";"]),
        Mark(id: "ellipsis", name: "ellipsis", text: "…", wordings: ["ellipsis", "dot dot dot"], symbols: ["…", "..."]),
        // These join two words.
        Mark(id: "dash", name: "dash", text: "—", wordings: ["dash", "em dash"], symbols: ["–", "—"], before: .touches, touchesAfter: true),
        Mark(id: "hyphen", name: "hyphen", text: "-", wordings: ["hyphen"], symbols: ["-"], before: .touches, touchesAfter: true),
        Mark(id: "slash", name: "slash", text: "/", wordings: ["slash", "forward slash"], symbols: ["/"], before: .touches, touchesAfter: true),
        Mark(id: "at-sign", name: "at sign", text: "@", wordings: ["at sign"], symbols: ["@"], before: .touches, touchesAfter: true),
        Mark(id: "apostrophe", name: "apostrophe", text: "’", wordings: ["apostrophe"], symbols: ["'", "’"], before: .touches, touchesAfter: true),
        Mark(id: "ampersand", name: "ampersand", text: "&", wordings: ["ampersand"], symbols: ["&"], before: .space),
        // These belong to one side.
        openQuote, closeQuote,
        Mark(id: "quote", name: "quote", text: "\"", wordings: ["quotation mark"], symbols: ["\""], automaticBefore: .kept, openingAndClosing: [openQuote, closeQuote]),
        Mark(id: "open-parenthesis", name: "open parenthesis", text: "(", wordings: ["open parenthesis", "open parentheses", "open paren", "left parenthesis"], symbols: ["("], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "close-parenthesis", name: "close parenthesis", text: ")", wordings: ["close parenthesis", "close parentheses", "closed parenthesis", "close paren", "right parenthesis"], symbols: [")"], automaticBefore: .replacedIfComma, automaticAfter: .kept),
        Mark(id: "percent-sign", name: "percent sign", text: "%", wordings: ["percent sign"], symbols: ["%"], automaticAfter: .kept),
        Mark(id: "dollar-sign", name: "dollar sign", text: "$", wordings: ["dollar sign"], symbols: ["$"], before: .space, touchesAfter: true, automaticBefore: .kept),
        // Symbols.
        Mark(id: "open-bracket", name: "open bracket", text: "[", wordings: ["open bracket", "left bracket"], symbols: ["["], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "close-bracket", name: "close bracket", text: "]", wordings: ["close bracket", "closed bracket", "right bracket"], symbols: ["]"], automaticBefore: .replacedIfComma, automaticAfter: .kept),
        Mark(id: "asterisk", name: "asterisk", text: "*", wordings: ["asterisk"], symbols: ["*"], before: .touches, automaticAfter: .kept),
        Mark(id: "underscore", name: "underscore", text: "_", wordings: ["underscore"], symbols: ["_"], before: .touches, touchesAfter: true),
        Mark(id: "backslash", name: "backslash", text: "\\", wordings: ["backslash", "back slash"], symbols: ["\\"], before: .touches, touchesAfter: true),
        Mark(id: "hashtag", name: "hashtag", text: "#", wordings: ["hashtag", "hash sign", "number sign", "pound sign"], symbols: ["#"], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "plus-sign", name: "plus sign", text: "+", wordings: ["plus sign"], symbols: ["+"], before: .space),
        Mark(id: "equals-sign", name: "equals sign", text: "=", wordings: ["equals sign", "equal sign"], symbols: ["="], before: .space),
        Mark(id: "degree-sign", name: "degree sign", text: "°", wordings: ["degree sign"], symbols: ["°"], automaticAfter: .kept),
        Mark(id: "euro-sign", name: "euro sign", text: "€", wordings: ["euro sign"], symbols: ["€"], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "pound-sterling-sign", name: "pound sterling sign", text: "£", wordings: ["pound sterling sign"], symbols: ["£"], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "yen-sign", name: "yen sign", text: "¥", wordings: ["yen sign"], symbols: ["¥"], before: .space, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "cent-sign", name: "cent sign", text: "¢", wordings: ["cent sign"], symbols: ["¢"], automaticAfter: .kept),
        // White space. The names are those of Dictation on the Mac.
        Mark(id: "space", name: "space", text: " ", wordings: ["space bar", "spacebar"], wordingsAlone: ["space"], before: .touches, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "tab", name: "tab", text: "\t", wordings: ["tab key"], wordingsAlone: ["tab"], symbols: ["\t"], before: .touches, touchesAfter: true, automaticBefore: .kept),
        Mark(id: "new-line", name: "new line", text: "\n", wordings: ["new line", "newline"], wordingsAloneInText: ["next line"], symbols: ["\n"], before: .touches, touchesAfter: true, automaticBefore: .replacedIfComma, endsSentence: true),
        Mark(id: "new-paragraph", name: "new paragraph", text: "\n\n", wordings: ["new paragraph"], symbols: ["\n\n"], before: .touches, touchesAfter: true, automaticBefore: .replacedIfComma, endsSentence: true),
    ])
}

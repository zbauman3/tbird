import Decisions

/// Words that speech recognition should expect.
public enum VoiceHints {
    /// Words that are rare outside an editor, and short phrases that are easy to mishear. Common words
    /// do not need this. Keep it short: each entry makes listening start about 8 ms later.
    public static let commands = [
        "remove bold", "unbold", "unbold that", "italicize", "italicize that", "remove italics", "unitalicize", "italics", "underline", "strikethrough", "strike through",
        "superscript", "subscript", "small caps", "semibold", "uppercase", "lowercase", "title case", "unhighlight", "highlight in pink",
        "scratch that", "undo", "undo that", "redo", "redo that", "deselect", "select last word", "select previous word", "select next sentence", "select all",
        "delete that", "bold that", "heading one", "heading two", "subheading", "subtitle", "bulleted list", "numbered list", "checklist",
        "uncheck", "indent", "unindent", "outdent", "justify", "double space", "unlink", "paste without formatting",
        "go to the end", "go to the start", "go left", "dictation mode", "align right", "align left", "pause listening", "resume listening", "what can I say", "never mind",
    ]

    /// Whole commands, and what recognizers often made of them in tests. Only phrases that mean nothing
    /// else as a command.
    static let misheardCommands: [[String]: String] = {
        let heard = [
            "align right": [
                "a line right", "a line write", "a line ride", "the line ride", "the line right", "align write", "align ride",
                "write a line", "right a line", "ride a line", "write align",
            ],
            "align left": ["a line left", "the line left", "left a line"],
            "align center": ["a line center"],
            "undo": ["I knew", "and knew", "a new", "a new ad", "un do", "on do", "undue"],
            "remove bold": ["remove bald", "unboiled", "I'm bored", "low ball"],
        ]
        return Dictionary(uniqueKeysWithValues: heard.flatMap { command, phrases in phrases.map { (Words($0).texts, command) } })
    }()

    /// The same while dictating. Only what is said to tbird, because each entry makes other words less likely.
    public static let dictation = ["start commands", "command mode", "edit mode", "pause listening", "resume listening", "scratch that", "undo", "undo that", "redo that"]
}

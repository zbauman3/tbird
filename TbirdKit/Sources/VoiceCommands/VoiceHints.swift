/// Words that speech recognition should expect.
public enum VoiceHints {
    /// Words that are rare outside an editor, and short phrases that are easy to mishear. Common words
    /// do not need this. Keep it short: each entry makes listening start about 8 ms later.
    public static let commands = [
        "unbold", "unbold that", "italicize", "italicize that", "unitalicize", "italics", "underline", "strikethrough", "strike through",
        "superscript", "subscript", "small caps", "semibold", "uppercase", "lowercase", "title case", "unhighlight", "highlight in pink",
        "undo", "undo that", "redo", "redo that", "deselect", "select last word", "select previous word", "select next sentence", "select all",
        "delete that", "bold that", "heading one", "heading two", "subheading", "subtitle", "bulleted list", "numbered list", "checklist",
        "uncheck", "indent", "unindent", "outdent", "justify", "double space", "unlink", "paste without formatting",
        "go to the end", "go to the start", "dictation mode", "align right", "align left", "stop listening", "what can I say", "never mind",
    ]

    /// Whole commands that are often misheard as something that means nothing here.
    static let misheardCommands = [
        "a line right": "align right", "a line write": "align right", "a line ride": "align right", "the line ride": "align right",
        "align write": "align right", "align ride": "align right", "write a line": "align right", "right a line": "align right",
        "ride a line": "align right", "the line right": "align right", "the line left": "align left",
        "write align": "align right", "a line left": "align left", "left a line": "align left", "a line center": "align center",
    ]

    /// The same while dictating. Only what is said to tbird, because each entry makes other words less likely.
    public static let dictation = ["start commands", "command mode", "edit mode", "stop listening", "scratch that", "undo", "undo that", "redo that"]
}

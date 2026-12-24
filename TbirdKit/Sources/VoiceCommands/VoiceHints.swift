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
        "go to the end", "go to the start", "start writing", "start commands", "stop listening", "what can I say", "never mind",
    ]

    /// The same while writing. Only what is said to tbird, because each entry makes other words less likely.
    public static let writing = ["start commands", "command mode", "edit mode", "stop listening", "scratch that", "undo", "undo that", "redo that"]
}

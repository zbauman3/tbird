/// Every way to ask for a mode. The names of tbird are "dictation mode" and "command mode", and only
/// those are suggested. The others are what people may say instead, or what recognizers hear.
enum ModePhrases {
    /// Phrases for dictation mode that nobody dictates by themselves.
    static let dictation = phrases(
        modes: ["dictation", "dictate", "dictating", "writing", "write", "text", "typing", "speech"],
        activities: ["dictation", "dictating", "writing", "typing"]
    )
    /// More of them, which only count in command mode. While dictating, they could be text.
    static let dictationFromCommands = ["dictate", "dictation", "dictating", "take dictation", "switch to text", "switch to rite aid", "write vote"]
        // "Write" and "right" sound the same, and so do "writing" and "riding". No command has "mode" in it.
        + phrases(modes: ["right", "rite", "ride", "riding", "speed", "type"], activities: ["riding"])
    static let command = phrases(modes: ["command", "commands", "edit", "editing"], activities: ["commands", "editing"]) + ["start command"]

    private static let switches = ["switch to", "switch", "change to", "back to"]

    private static func phrases(modes: [String], activities: [String]) -> [String] {
        let openings = switches + ["go to", "go back to", "go into", "enter", "start", "begin", "use", "turn on"]
        return modes.flatMap { mode in ["\(mode) mode"] + openings.map { "\($0) \(mode) mode" } }
            + activities.flatMap { activity in (switches + ["start", "begin"]).map { "\($0) \(activity)" } }
    }

    /// Whether a phrase asks for a mode that does not exist, such as "sleep mode". "Go to dark mode" and
    /// "find dark mode" look for text.
    static func isUnknown(_ words: [String]) -> Bool {
        guard words.last == "mode" else { return false }
        return words.count <= 2 || words.count <= 4 && ["switch", "change", "enter", "start", "begin", "use", "turn"].contains(words[0])
    }
}

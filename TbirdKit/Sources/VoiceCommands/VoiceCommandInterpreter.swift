import EditorCore

/// Turns transcribed speech into editing commands.
public struct VoiceCommandInterpreter: Sendable {
    public init() {}

    /// Returns the command for a phrase. For now, every phrase is treated as dictation.
    public func command(for phrase: String) -> EditorCommand {
        .appendText(phrase)
    }
}

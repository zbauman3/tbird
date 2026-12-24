import Decisions

/// What the user is doing by voice.
public enum VoiceMode: String, Hashable, Sendable, CaseIterable {
    /// Speech becomes text in the document.
    case writing
    /// Speech is an instruction.
    case command
}

/// Phrases that control voice itself. Plain code matches them, so they work every time, whatever
/// the model does. Only a whole phrase counts, never a part of one.
public enum VoiceControl: String, Hashable, Sendable, CaseIterable {
    case yes, no, cancel, again, help, startWriting, startCommands, stopListening

    var phrases: [String] {
        switch self {
        case .yes: ["yes", "yeah", "yep", "correct", "do it", "go ahead"]
        case .no: ["no", "nope", "no thanks", "wrong"]
        case .cancel: ["cancel", "never mind", "nevermind", "forget it"]
        case .again: ["again", "do that again", "repeat that", "repeat", "one more time"]
        case .help: ["what can i say", "help", "show commands"]
        case .startWriting: ["start writing", "writing mode", "write mode", "start dictation", "start dictating"]
        case .startCommands: ["start commands", "command mode", "stop writing", "stop dictating", "edit mode"]
        case .stopListening: ["stop listening", "go to sleep", "microphone off", "turn off the microphone"]
        }
    }

    /// In writing mode, everything else is text for the document.
    private static let whileWriting: Set<VoiceControl> = [.startWriting, .startCommands, .stopListening]

    static func matching(_ phrase: String, in mode: VoiceMode, isAsking: Bool) -> VoiceControl? {
        let words = Words(phrase).texts
        return allCases.first { control in
            if control == .yes || control == .no { guard isAsking else { return false } }
            guard mode == .command || whileWriting.contains(control) else { return false }
            return control.phrases.contains { Words($0).texts == words }
        }
    }
}

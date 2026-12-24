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
    case yes, no, cancel, again, help, startWriting, startCommands, stopListening, undo, redo

    var phrases: [String] {
        switch self {
        case .yes: ["yes", "yeah", "yep", "correct", "do it", "go ahead"]
        case .no: ["no", "nope", "no thanks", "wrong"]
        case .cancel: ["cancel", "never mind", "nevermind", "forget it"]
        case .again: ["again", "do that again", "repeat that", "repeat", "one more time"]
        case .help: ["what can i say", "help", "show commands"]
        case .startWriting: ["start writing", "writing mode", "switch to writing", "write mode", "start dictation", "start dictating"]
        case .startCommands: ["start commands", "start command", "command mode", "switch to commands", "edit mode"]
        case .stopListening: ["stop listening", "microphone off", "turn off the microphone"]
        // Recognizers often mishear "undo", but these cannot be anything else.
        case .undo: ["undo", "undo that", "undo it", "scratch that", "scratch it", "un do", "on do", "undue"]
        case .redo: ["redo", "redo that", "redo it"]
        }
    }

    /// In writing mode, everything else is text for the document. So these have to be phrases that
    /// nobody writes by themselves, with a pause on both sides.
    private static let whileWriting: Set<VoiceControl> = [.startWriting, .startCommands, .stopListening, .undo, .redo]
    /// In command mode, these are ordinary commands.
    private static let onlyWhileWriting: Set<VoiceControl> = [.undo, .redo]

    /// Phrases to act on as soon as they are said, without waiting for a longer pause.
    public static let quickPhrases = whileWriting.flatMap(\.phrases)

    static func matching(_ phrase: String, in mode: VoiceMode, isAsking: Bool) -> VoiceControl? {
        let words = Words(phrase).texts
        return allCases.first { control in
            if control == .yes || control == .no { guard isAsking else { return false } }
            guard mode == .command ? !onlyWhileWriting.contains(control) : whileWriting.contains(control) else { return false }
            return control.count(in: words) > 0
        }
    }

    /// How many times a phrase says this, and nothing else. "Undo, undo" is 2. Only some can be repeated.
    func count(in words: [String]) -> Int {
        phrases.lazy.map { phrase in
            let own = Words(phrase).texts, count = words.count / own.count
            guard count > 0, count == 1 || Self.onlyWhileWriting.contains(self) else { return 0 }
            return Array(repeatElement(own, count: count).joined()) == words ? count : 0
        }.first { $0 > 0 } ?? 0
    }
}

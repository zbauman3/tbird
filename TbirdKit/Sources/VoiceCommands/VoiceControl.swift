import Decisions
import SpokenText

/// What the user is doing by voice.
public enum VoiceMode: String, Hashable, Sendable, CaseIterable {
    /// Speech becomes text in the document.
    case dictation
    /// Speech is an instruction.
    case command
}

/// Phrases that control voice itself. Plain code matches them, so they work every time, whatever
/// the model does. Only a whole phrase counts, never a part of one.
public enum VoiceControl: String, Hashable, Sendable, CaseIterable {
    case yes, no, cancel, again, help, startDictation, startCommands, pause, resume, undo, redo

    var phrases: [String] {
        switch self {
        // Only while there is a question.
        case .yes: ["yes", "yes please", "yeah", "yep", "yup", "ok", "okay", "sure", "correct", "that's right", "do it", "yes do it", "go ahead"]
        case .no: ["no", "nope", "no thanks", "no thank you", "wrong", "that's wrong", "don't", "don't do it", "don't do that"]
        case .cancel: ["cancel", "never mind", "nevermind", "forget it"]
        case .again: ["again", "do that again", "repeat that", "repeat", "one more time"]
        case .help: ["what can i say", "help", "show commands"]
        case .startDictation: ModePhrases.dictation
        case .startCommands: ModePhrases.command
        // Nothing said turns the microphone off, because then nothing said could turn it back on.
        case .pause: ["pause listening", "stop listening", "microphone off", "turn off the microphone"]
        // While paused, only these count. They must not come up when people talk to each other.
        case .resume: ["resume listening", "start listening", "unpause listening", "unpause"]
        // Recognizers often mishear "undo", but these cannot be anything else.
        case .undo: ["undo", "undo that", "undo it", "scratch that", "scratch it", "un do", "on do", "undue"]
        case .redo: ["redo", "redo that", "redo it"]
        }
    }

    /// In dictation mode, everything else is text for the document. So these have to be phrases that
    /// nobody writes by themselves, with a pause on both sides.
    private static let whileDictating: Set<VoiceControl> = [.startDictation, .startCommands, .pause, .resume, .undo, .redo]
    /// In command mode, these are ordinary commands.
    private static let onlyWhileDictating: Set<VoiceControl> = [.undo, .redo]

    /// Phrases to act on as soon as they are said, without waiting for a longer pause.
    public static let quickPhrases = whileDictating.flatMap(\.phrases)
        // "Start commands" would have to wait for "mode", which hardly anybody adds.
        .filter { !$0.hasSuffix(" commands mode") }

    /// Phrases for the other mode that count while someone goes on talking, with no pause after them.
    /// While dictating, only the name that tbird suggests does: "Edit mode is off" could be text.
    public static func handovers(from mode: VoiceMode) -> [String] {
        switch mode {
        case .dictation: startCommands.phrases.filter { $0.hasSuffix("command mode") }
        case .command: (startDictation.phrases + ModePhrases.dictationFromCommands).filter { $0.hasSuffix(" mode") }
        }
    }

    /// Right after these, "command mode" is text, as in "the command mode".
    public static let wordsBeforeNames = Array(MarkList.articles)

    static func resumes(_ phrase: String) -> Bool { VoiceControl.resume.count(in: Words(phrase).texts) > 0 }

    static func matching(_ phrase: String, in mode: VoiceMode, isAsking: Bool) -> VoiceControl? {
        let words = Words(phrase).texts
        // "Switch to the dictation mode, please"
        let politeWords: Set = mode == .command ? ["please", "the", "now"] : ["please"]
        let plainWords = words.filter { !politeWords.contains($0) }
        return allCases.first { control in
            if control == .yes || control == .no { guard isAsking else { return false } }
            guard mode == .command ? !onlyWhileDictating.contains(control) : whileDictating.contains(control) else { return false }
            if control == .startDictation, mode == .command, fromCommands.contains(plainWords) { return true }
            return control.count(in: control == .startDictation || control == .startCommands ? plainWords : words) > 0
        }
    }

    /// What comes before the words for dictation mode at the end of a phrase, in command mode.
    /// `isSeparate` tells whether "then" sets the two apart.
    static func commandBeforeDictation(in phrase: String) -> (text: String, isSeparate: Bool)? {
        let words = Words(phrase), texts = words.texts
        guard var end = texts.indices.dropFirst().first(where: { matching(words.text(from: $0), in: .command, isAsking: false) == .startDictation }) else { return nil }
        let start = end
        while end > 0, ["and", "then", "also"].contains(texts[end - 1]) { end -= 1 }
        guard end > 0 else { return nil }
        let isSeparate = texts[end..<start].contains("then")
        // "Select the word dictation", but not "select the last word, dictation mode".
        let isName = ["word", "words", "phrase", "text", "heading"].contains(texts[end - 1])
            && !(end > 1 && (["first", "last", "next", "previous", "this", "that", "current"].contains(texts[end - 2]) || Double(texts[end - 2]) != nil))
        guard isSeparate || !isName else { return nil }
        return (String(words.original[..<words.words[end - 1].range.upperBound]), isSeparate)
    }

    private static let wordsOfPhrases = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.phrases.map { Words($0).texts }) })
    private static let fromCommands = Set(ModePhrases.dictationFromCommands.map { Words($0).texts })

    /// What to say instead of a phrase that is too unclear to act on, in command mode. A model would
    /// guess, and take "right" from a misheard "write mode" for "align right".
    static func correction(for phrase: String) -> String? {
        let words = Words(phrase).texts
        if ModePhrases.isUnknown(words) { return "Say “dictation mode” or “command mode”." }
        if !words.isEmpty, words.allSatisfy(["right", "write", "rite", "ride"].contains) { return "Say “align right” or “dictation mode”." }
        // The cursor or the paragraph? "Move the cursor right" and "move this to the right" are clear.
        if words.count >= 2, words[0] == "move", ["left", "right", "up", "down"].contains(words[1]) {
            let cursor = "Say “go \(words[1])” to move the cursor"
            return ["left", "right"].contains(words[1]) ? cursor + ", or “align \(words[1])” for the paragraph." : cursor + "."
        }
        return nil
    }

    /// How many times a phrase says this, and nothing else. "Undo, undo" is 2. Only some can be repeated.
    func count(in words: [String]) -> Int {
        Self.wordsOfPhrases[self, default: []].lazy.map { own in
            let count = words.count / own.count
            guard count > 0, count == 1 || Self.onlyWhileDictating.contains(self) else { return 0 }
            return Array(repeatElement(own, count: count).joined()) == words ? count : 0
        }.first { $0 > 0 } ?? 0
    }
}

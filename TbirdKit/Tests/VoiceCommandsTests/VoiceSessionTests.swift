import Decisions
import EditorCore
import SpeechInput
import SpokenText
import Foundation
import Testing
@testable import VoiceCommands

/// Always gives the same answer, however unsure.
private struct UnsureModel: DecisionModel {
    let name = "Unsure"
    func decide(_ question: Question, about text: String) -> Decision {
        Decision(KeywordModel().decide(question, about: text).choice, confidence: 0.4)
    }
}

private struct BrokenModel: DecisionModel {
    struct Failure: Error {}
    let name = "Broken"
    func decide(_ question: Question, about text: String) throws -> Decision { throw Failure() }
}

@MainActor
@Suite struct VoiceSessionTests {
    let editor: EditorSession
    let voice: VoiceSession

    init() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        editor = EditorSession(document: RichDocument(text: "One two. Three four five."), undoManager: undoManager)
        voice = VoiceSession(editor: editor) { AsyncThrowingStream { $0.finish() } }
        voice.mode = .command
        editor.perform(.select(25..<25))
    }

    private func say(_ phrases: String...) async {
        for phrase in phrases { await voice.receive(phrase) }
    }

    @Test(arguments: ["undo nan", "undo 99999999999999999999 times", "undo infinity times", "delete the last nan words"])
    func oddNumbersAreNoProblem(_ phrase: String) async {
        editor.perform(.insertText(" Six."))
        await say(phrase)
        #expect(voice.feedback != nil)
    }

    @Test func aPhraseIsDoneCompletelyOrNotAtAll() async {
        let before = (editor.document, editor.selection)
        await say("make the first word bold and go to the word banana")
        #expect(voice.feedback?.kind == .refused)
        #expect(editor.document == before.0 && editor.selection == before.1)
        #expect(!editor.canPerform(.undo))
    }

    /// The cursor is in the second paragraph.
    @Test(arguments: [
        ("delete the second word", "One two. Three four.\nSix. Seven nine.\nTen eleven."),
        ("delete the third word of the first paragraph", "One two. Four.\nSix. Seven eight nine.\nTen eleven."),
        ("delete the 2nd to last word of the document", "One two. Three four.\nSix. Seven eight nine.\nEleven."),
        ("delete the last word of the next paragraph", "One two. Three four.\nSix. Seven eight nine.\nTen."),
        ("delete the first word of the previous paragraph", "Two. Three four.\nSix. Seven eight nine.\nTen eleven."),
        ("delete the last couple of words", "One two. Three four.\nSix. Seven.\nTen eleven."),
        ("delete paragraph 3", "One two. Three four.\nSix. Seven eight nine.\n"),
        ("delete the word before last", "One two. Three four.\nSix. Seven nine.\nTen eleven."),
        // The cursor is inside "eight".
        ("delete the rest of the sentence", "One two. Three four.\nSix. Seven ei\nTen eleven."),
        ("delete from here to the end", "One two. Three four.\nSix. Seven ei"),
        ("delete everything before the cursor", "ght nine.\nTen eleven."),
        // None of these may do something else instead.
        ("delete the seventh word", nil), ("delete the third paragraph of the paragraph", nil),
        ("delete the last few words", nil), ("delete the first word of each paragraph", nil), ("delete the fourth row", nil),
        ("delete the first and last word", nil), ("delete words 2 through 4", nil), ("delete the rest of the next sentence", nil),
        ("don’t delete this sentence", nil), ("delete everything except this word", nil), ("move this sentence up", nil),
    ] as [(String, String?)])
    func numbersFindTheRightText(phrase: String, text: String?) async {
        let before = "One two. Three four.\nSix. Seven eight nine.\nTen eleven."
        editor.perform(.selectAll)
        editor.perform(.insertPlainText(before, matchingDestination: true, addingSpaces: false))
        editor.perform(.select(34..<34))
        await say(phrase)
        // Such a large part is not deleted without asking.
        if voice.feedback?.kind == .question { await say("yes") }
        #expect(editor.document.text.lowercased() == (text ?? before).lowercased(), "\(voice.feedback?.message ?? "")")
        #expect(voice.feedback?.kind == (text == nil ? .refused : .done))
    }

    @Test func saysWhichPlaceIsMissing() async {
        await say("select the ninth word", "delete the third to last sentence")
        #expect(voice.log.suffix(2).map(\.feedback.message) == ["There is no 9th word here.", "There is no 3rd to last sentence here."])
        await say("select the second word of the first sentence")
        #expect(editor.selectedText == "two" && voice.feedback?.message == "Select the 2nd word of the first sentence")
    }

    @Test func apostrophesAreAsInTypedText() async {
        editor.perform(.insertText(" I don’t."))
        await say("select the word don't")
        #expect(editor.selectedText == "don’t")
        await say("replace four with it's")
        #expect(editor.document.text == "One two. Three it’s five. I don’t.")
        voice.mode = .dictation
        editor.perform(.select(33..<33))
        await say("I can't")
        #expect(editor.document.text.hasSuffix("I don’t I can’t."))
    }

    @Test func selectsThenActs() async {
        await say("select the last word", "make it bold")
        #expect(editor.selectedText == "five")
        #expect(editor.isOn(.bold))
        await say("bold")
        #expect(editor.isOn(.bold), "Saying it twice does not turn it off")
        await say("unbold")
        #expect(!editor.isOn(.bold))
        await say("delete that")
        #expect(editor.document.text == "One two. Three four.")
        await say("undo")
        #expect(editor.document.text == "One two. Three four five.")
    }

    /// Said without a pause, the end of these once got lost. Then the text that followed ran as commands.
    @Test(arguments: ["Italic dictate", "italic, then go to dictation mode", "make it italic and then switch to the dictation mode please", "italic dictation mode"])
    func commandsCanEndWithDictationMode(phrase: String) async {
        await say("select the last word", phrase)
        #expect(voice.mode == .dictation)
        #expect(voice.feedback == .init(kind: .done, message: "Italic, then dictation"))
        #expect(voice.log.last?.mode == .command)
        editor.perform(.select(20..<24))
        #expect(editor.selectedText == "five" && editor.isOn(.italic))
    }

    @Test func dictationGoesOnAfterTextThatWasChanged() async {
        await say("select the last word", "bold", "dictation mode", "six")
        #expect(editor.document.text == "One two. Three four five six.")
        await say("command mode", "select the last word", "bold", "bold", "dictation mode", "seven")
        #expect(editor.document.text == "One two. Three four five six seven.", "Also if it was bold already")
        await say("command mode", "select the last word", "italic, then dictation mode", "eight")
        #expect(editor.document.text == "One two. Three four five six seven eight.")
        await say("command mode", "select this paragraph", "heading 1", "dictation mode", "Nine.")
        #expect(editor.document.text == "One two. Three four five six seven eight. Nine.")
    }

    @Test func dictationGoesOnInTheLookFromBeforeTheChange() async {
        func isOn(_ toggle: TextToggle, _ word: String) -> Bool {
            let before = editor.selection
            defer { editor.perform(.select(before)) }
            let start = editor.document.text.range(of: word)!.lowerBound.utf16Offset(in: editor.document.text)
            editor.perform(.select(start..<start + word.utf16.count))
            return editor.isOn(toggle)
        }
        await say("select the last word", "bold", "italic", "dictation mode", "six")
        #expect(isOn(.bold, "five") && isOn(.italic, "five"))
        #expect(!isOn(.bold, "six") && !isOn(.italic, "six"))
        await say("command mode", "bold the last word, then dictation mode", "seven")
        #expect(isOn(.bold, "six") && !isOn(.bold, "seven"))
        await say("command mode", "underline the last word, then dictation mode", "eight", "scratch that", "nine")
        #expect(isOn(.underline, "seven") && !isOn(.underline, "nine"), "Also after taking words back")
        await say("command mode", "select the last word", "bold", "dictation mode", "command mode", "select the last word", "unbold", "dictation mode", "ten")
        #expect(!isOn(.bold, "nine") && !isOn(.bold, "ten"), "What was taken away stays away")
        await say("command mode", "bold", "dictation mode", "eleven")
        #expect(isOn(.bold, "eleven"), "Nothing was selected, so it is for the next words")
    }

    @Test func aFontForWholeParagraphsStays() async {
        editor.perform(.selectAll)
        await say("command mode", "size 20", "bold", "dictation mode")
        #expect(editor.directFormat.fontSize != nil)
        #expect(!editor.isOn(.bold))
    }

    /// As when typing. This is how to correct a word.
    @Test func dictationReplacesTextThatWasOnlySelected() async {
        await say("bold the last word", "select the last word", "dictation mode", "six")
        #expect(editor.document.text == "One two. Three four six.")
        await say("command mode", "select the last word", "bold")
        editor.perform(.select(0..<3))
        await say("dictation mode", "Four")
        #expect(editor.document.text == "Four two. Three four six.", "Something else was selected since")
    }

    @Test func dictationModeStartsEvenIfTheCommandDoesNotApply() async {
        await say("redo dictation mode")
        #expect(voice.mode == .dictation && voice.feedback?.kind == .refused)
        #expect(voice.feedback?.message.hasSuffix(" This is dictation mode now.") == true)
        await say("command mode", "delete everything, then dictation mode")
        #expect(voice.mode == .command && voice.feedback?.kind == .question)
        await say("yes")
        #expect(voice.mode == .dictation && editor.document.text.isEmpty)
    }

    /// These are about words that happen to mean a mode.
    @Test(arguments: ["select the word dictation", "find dictation mode", "replace five with dictation", "select dictation", "delete the word dictate", "sing a song dictation mode"])
    func wordsForModesCanBeLookedFor(phrase: String) async {
        await say(phrase)
        #expect(voice.mode == .command && !editor.document.text.isEmpty)
    }

    @Test func doesNotAskAboutWhatCannotWork() async {
        voice.reader = CommandReader(model: UnsureModel())
        await say("superscript the banana")
        #expect(voice.log.last?.readings.contains(where: \.isRefused) == true)
        #expect(voice.feedback?.kind == .notUnderstood)
        await say("yes")
        #expect(voice.feedback?.kind != .done)
    }

    @Test func oneSentenceCanHoldSeveralCommands() async {
        await say("Select the last two words, make them italic and underline them")
        #expect(editor.selectedText == "four five")
        #expect(editor.isOn(.italic) && editor.isOn(.underline))
        #expect(voice.feedback?.kind == .done)
    }

    @Test func actsLikeTheKeyboardWithNothingSelected() async {
        await say("delete")
        #expect(editor.document.text == "One two. Three four five")
        await say("bold", "dictation mode", "and six")
        #expect(editor.document.text == "One two. Three four five and six")
        #expect(editor.isOn(.bold))
    }

    @Test(arguments: [
        ("make that uppercase", "Nothing is selected"), ("copy that", "Nothing is selected"), ("replace that with x", "Nothing is selected"),
        ("redo", "nothing to redo"), ("delete this row", "not in a table"), ("check this off", "not in a checklist"),
        ("select next word", "no word after"), ("go to the next heading", "no heading after"), ("go to banana", "“banana” is not in the document"),
        ("delete banana", "“banana”"), ("delete this line", "only move by lines"),
    ])
    func whatDoesNotApplyChangesNothing(phrase: String, reason: String) async {
        let before = (editor.document, editor.selection)
        await say(phrase)
        #expect(voice.feedback?.kind == .refused)
        #expect(voice.feedback?.message.contains(reason) == true, "\(voice.feedback?.message ?? "")")
        #expect((editor.document, editor.selection) == before)
    }

    @Test func unknownPhrasesDoNothing() async {
        await say("what a nice day", "select the last word and sing a song")
        #expect(voice.log.map(\.feedback.kind) == [.notUnderstood, .refused])
        #expect(editor.document.text == "One two. Three four five.")
    }

    @Test(arguments: ["delete everything", "select all and delete", "select everything, then delete it"])
    func deletingEverythingIsConfirmed(phrase: String) async {
        let before = editor.document.text
        await say(phrase)
        #expect(voice.feedback?.kind == .question && editor.document.text == before)
        await say("yes")
        #expect(editor.document.text.isEmpty)
    }

    @Test func asksBeforeDeletingEverything() async {
        await say("delete everything")
        #expect(voice.feedback?.kind == .question)
        await say("no")
        #expect(editor.document.length == 25)
        await say("yes")
        #expect(editor.document.length == 25, "Nothing is waiting anymore")
        await say("delete everything", "yes")
        #expect(editor.document.text.isEmpty)
    }

    @Test func saysWhatItDid() async {
        await say("go to the end", "go to the start of the paragraph")
        #expect(voice.log.map(\.feedback.message) == ["Go to the end", "Go to the start of the paragraph"])
    }

    @Test(arguments: ["Yes, please.", "Okay", "That's right", "Sure"], ["No, thank you.", "Don't", "Nope"])
    func questionsTakeEverydayAnswers(yes: String, no: String) async {
        await say("delete everything", no)
        #expect(voice.feedback?.message == "Canceled." && editor.document.length == 25)
        await say("delete everything", yes)
        #expect(editor.document.text.isEmpty)
    }

    @Test func asksWhenTheModelIsUnsure() async {
        voice.reader.model = UnsureModel()
        await say("delete the last word")
        #expect(voice.feedback?.message == "Delete the last word? Say yes or no.")
        #expect(editor.document.length == 25)
        await say("yes")
        #expect(editor.document.length == 20)
    }

    @Test func aBrokenModelChangesNothing() async {
        voice.reader.model = BrokenModel()
        await say("delete")
        #expect(editor.document.length == 25)
        #expect(voice.feedback?.message.hasPrefix("Commands are not working") == true)
        await say("dictation mode")
        #expect(voice.mode == .dictation, "Controls do not need the model")
    }

    @Test func writingModeOnlyWrites() async {
        await say("dictation mode", "delete the last word", "cancel", ", ok")
        #expect(editor.document.text == "One two. Three four five. Delete the last word cancel, ok")
        await say("start commands", "undo")
        #expect(editor.document.text == "One two. Three four five. Delete the last word cancel")
    }

    @Test func repeatsAndReplaces() async {
        await say("go to the start of the document", "replace the first word with 1", "go forward one word", "again")
        #expect(editor.document.text.hasPrefix("1 two. Three"))
        #expect(editor.selection == 12..<12)
        await say("replace three with 3")
        #expect(editor.document.text == "1 two. 3 four five.")
    }

    @Test func onePhraseIsOneUndoStep() async {
        await say("select the last word", "make it bold and italicize it")
        #expect(voice.log.last?.readings.count == 2)
        #expect(editor.isOn(.bold) && editor.isOn(.italic))
        await say("undo")
        #expect(!editor.isOn(.bold) && !editor.isOn(.italic))
        #expect(!editor.canPerform(.undo))
        await say("redo")
        #expect(editor.isOn(.bold) && editor.isOn(.italic))
    }

    /// The model can take a moment. What happens in the meantime counts.
    @Test func interruptedCommandsDoNotRun() async throws {
        let voice = voice
        for interrupt in [{ voice.pause() }, { voice.stopListening() }, { voice.mode = .dictation }] {
            voice.mode = .command
            voice.startListening()
            voice.resume()
            let reader = voice.reader
            voice.prepareReader = {
                try await Task.sleep(for: .milliseconds(50))
                return reader
            }
            async let command: Void = voice.receive("delete the last word")
            try await Task.sleep(for: .milliseconds(10))
            interrupt()
            await command
            #expect(editor.document.length == 25)
        }
    }

    @Test func wordsKeptByAPauseAreNotWrittenAgain() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        voice.startListening()
        for last in [SpokenWords.phrase("Six seven."), .phrase("Six seven eight")] {
            let before = editor.document.text
            send?.yield(.unfinished("six seven"))
            for _ in 0..<200 where voice.unfinishedWords == nil { try await Task.sleep(for: .milliseconds(10)) }
            voice.pause()
            voice.resume()
            #expect(editor.document.text == before + " Six seven")
            send?.yield(last)
            send?.yield(.phrase("nine"))
            for _ in 0..<200 where voice.lastPhrase != "nine" { try await Task.sleep(for: .milliseconds(10)) }
            #expect(editor.document.text == before + (last == .phrase("Six seven.") ? " Six seven nine" : " Six seven eight nine"))
            send?.yield(.phrase("period"))
            for _ in 0..<200 where voice.lastPhrase != "period" { try await Task.sleep(for: .milliseconds(10)) }
        }
    }

    @Test func nothingHappensWhenAPartCanNeverWork() async {
        var actions: [ClipboardAction] = []
        voice.runClipboardAction = { actions.append($0); return true }
        let before = editor.document
        await say("select the last word", "bold")
        let bold = editor.document
        await say("cut this and paste it at the end")
        #expect(voice.feedback?.kind == .refused && actions.isEmpty)
        // Undo cannot be taken back.
        await say("undo and delete the first and last word")
        #expect(voice.feedback?.kind == .refused && editor.document == bold && bold != before)
    }

    @Test func clipboardGoesToTheApp() async {
        var actions: [ClipboardAction] = []
        voice.runClipboardAction = { actions.append($0); return true }
        await say("copy the last word", "paste without formatting", "copy the first word of the sentence without styles")
        #expect(actions == [.copy, .pastePlain, .copyPlain])
        #expect(editor.selectedText == "Three")
        voice.runClipboardAction = { _ in false }
        await say("copy without styles")
        #expect(voice.feedback?.message.hasPrefix("Nothing is selected") == true)
    }

    @Test func phrasesArriveThroughTheSource() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        voice.startListening()
        send?.yield(.phrase("six"))
        send?.yield(.phrase("stop listening"))
        for _ in 0..<200 where !voice.isPaused { try await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.isPaused && voice.isListening, "Otherwise, voice could not start it again")
        #expect(editor.document.text == "One two. Three four five. Six")
        #expect(voice.log.last?.testLine == "stop listening => none")
    }

    @Test func microphoneJoinsAndItsProblemsAreShown() async throws {
        struct Unplugged: LocalizedError { var errorDescription: String? { "Unplugged" } }
        var typed: AsyncThrowingStream<SpokenWords, any Error>.Continuation?, spoken: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor, source: { AsyncThrowingStream { typed = $0 } }, microphone: { AsyncThrowingStream { spoken = $0 } })
        var modes: [VoiceMode] = []
        voice.recognitionChanged = { mode, _ in modes.append(mode) }
        var timesHeard = 0
        voice.heardSpeech = { timesHeard += 1 }
        func wait(until isDone: () -> Bool) async throws {
            for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
            #expect(isDone())
        }
        voice.startListening()
        #expect(voice.isListening && !voice.isMicrophoneOn && spoken == nil)
        voice.startListening(withMicrophone: true)
        #expect(voice.isListening && voice.isMicrophoneOn)
        typed?.yield(.phrase("six"))
        try await wait { voice.log.count == 1 }
        #expect(timesHeard == 0)
        spoken?.yield(.phrase("start commands"))
        try await wait { voice.mode == .command }
        #expect(timesHeard == 1)
        #expect(modes == [.command])
        #expect(voice.isMicrophoneOn, "Ending the first round must not end the second")
        spoken?.finish(throwing: Unplugged())
        try await wait { voice.hasFailed }
        #expect(!voice.isListening && !voice.isMicrophoneOn)
        #expect(voice.feedback?.message == "Unplugged")
        voice.startListening()
        #expect(!voice.hasFailed)
    }

    @Test func unfinishedWordsAreOnlyShown() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        var shown: [String?] = []
        voice.showUnfinishedText = { words, _ in shown.append(words.isEmpty ? nil : words.map(\.text).joined()) }
        voice.startListening()
        for words in ["six", "six seven"] { send?.yield(.unfinished(words)) }
        send?.yield(.phrase("Six seven."))
        send?.yield(.unfinished("start commands"))
        send?.yield(.phrase("start commands"))
        send?.yield(.unfinished("select last"))
        for _ in 0..<200 where voice.unfinishedWords != "select last" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.unfinishedWords == "select last")
        #expect(shown.prefix(3) == [" Six", " Six seven", nil], "With the space that the text will have")
        #expect(shown.dropFirst(3).allSatisfy { $0 == nil }, "Commands are not text")
        #expect(editor.document.text == "One two. Three four five. Six seven.")
        voice.stopListening()
        #expect(voice.unfinishedWords == nil)
    }

    /// A mark can take the place of the space before it, and the screen has to show that, too.
    @Test func unfinishedMarksLookLikeFinishedOnes() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        var shown = ""
        voice.showUnfinishedText = { [editor] words, replaced in
            shown = String(editor.document.text.dropLast(replaced)) + words.map(\.text).joined()
        }
        voice.startListening()
        for words in ["six seven", "comma", "eight nine", "question mark", "new line", "ten"] {
            send?.yield(.unfinished(words))
            for _ in 0..<200 where voice.unfinishedWords != words { try await Task.sleep(for: .milliseconds(10)) }
            let expected = shown
            #expect(voice.documentOnScreen.text == expected)
            send?.yield(.phrase(words))
            for _ in 0..<200 where editor.document.text != expected { try await Task.sleep(for: .milliseconds(10)) }
            #expect(editor.document.text == expected)
        }
        #expect(editor.document.text == "One two. Three four five. Six seven, eight nine?\nTen")
        voice.stopListening()
    }

    @Test func deletedWordsLeaveOneSpaceAndCanBeSaidAgain() async {
        editor.perform(.select(15..<19))
        await say("delete that")
        #expect(editor.document.text == "One two. Three five.")
        await say("undo")
        #expect(editor.document.text == "One two. Three four five.")
        await say("redo", "dictation mode", "or more", "than")
        #expect(editor.document.text == "One two. Three or more than five.")
    }

    @Test func marksWorkInBothModes() async {
        await say("dictation mode", "dear Sam comma new paragraph thanks", "exclamation point")
        #expect(editor.document.text == "One two. Three four five. Dear Sam,\n\nThanks!")
        await say("start commands", "undo", "undo")
        #expect(editor.document.text == "One two. Three four five.", "Each phrase is one step")
        await say("go to the start", "select the next word", "deselect", "comma", "\n")
        #expect(editor.document.text == "One,\n two. Three four five.")
        #expect(voice.feedback?.message == "Add new line")
        await say("undo")
        #expect(editor.document.text == "One, two. Three four five.")
    }

    @Test func marksTakeTheirPlaceBesideSpaces() async {
        editor.perform(.select(4..<4))
        await say("comma")
        #expect(editor.document.text == "One, two. Three four five.")
        await say("undo")
        #expect(editor.document.text == "One two. Three four five.")
        #expect(editor.selection == 4..<4)
        editor.perform(.select(25..<25))
        await say("space", "open quote", "dictation mode", "well", "hyphen", "known", "close quote")
        #expect(editor.document.text == "One two. Three four five. “Well-known”")
    }

    @Test func marksDoNotReplaceTheSelectionInCommandMode() async {
        await say("select the last word", "new line")
        #expect(editor.document.text == "One two. Three four five\n.")
        await say("undo")
        #expect(editor.document.text == "One two. Three four five.")
        #expect(editor.selectedText == "five")
        await say("dictation mode", "six")
        #expect(editor.document.text == "One two. Three four six.", "Dictation replaces it, as typing does")
    }

    @Test func newLineContinuesAList() async {
        editor.perform(.toggleList(.bulleted))
        await say("new line", "dictation mode", "milk new line eggs")
        let paragraphs = editor.document.paragraphs.map(\.paragraph)
        #expect(paragraphs.map(\.text) == ["One two. Three four five.", "Milk", "Eggs"])
        #expect(paragraphs.allSatisfy { $0.format.list?.kind == .bulleted })
    }

    @Test(arguments: [
        "Dictation mode.", "switch to dictation", "switch to the dictation mode please", "switch the dictation", "start dictating", "dictate", "dictation", "start writing", "writing mode",
        "write mode", "right mode", "Ride mode", "riding mode", "go to write mode", "text mode", "speech mode", "back to dictation",
    ])
    func manyPhrasesStartDictation(phrase: String) async {
        await say(phrase)
        #expect(voice.mode == .dictation)
        #expect(editor.document.paragraphs[0].paragraph.format == RichDocument(text: "a").paragraphs[0].paragraph.format)
    }

    @Test(arguments: ["command mode", "Start commands.", "switch to command mode", "back to commands", "editing mode", "command mode, please"])
    func manyPhrasesStartCommands(phrase: String) async {
        voice.mode = .dictation
        await say(phrase)
        #expect(voice.mode == .command)
        #expect(editor.document.text == "One two. Three four five.")
    }

    /// The model must not see these. It took them for "align right".
    @Test func unclearPhrasesAreNotGuessedAt() async {
        struct RightModel: DecisionModel {
            let name = "Right"
            func decide(_ question: Question, about text: String) -> Decision { Decision(["change", "alignment", "right"].first { id in question.choices.contains { $0.id == id } }, confidence: 1) }
        }
        var tuning = VoiceTuning()
        tuning.knowsOnlyListedWords = false
        voice.reader = CommandReader(model: RightModel(), tuning: tuning)
        let before = editor.document
        for phrase in ["sleep mode", "mode", "switch to sleep mode", "right", "Write.", "right, right"] {
            await say(phrase)
            #expect(voice.feedback?.kind == .refused, "\(phrase)")
            #expect(editor.document == before && voice.mode == .command, "\(phrase)")
        }
        await say("go to dark mode")
        #expect(voice.log.last?.readings.isEmpty == false, "It can be text to look for")
    }

    @Test(arguments: VoiceMode.allCases)
    func whilePausedOnlyResumingCounts(mode: VoiceMode) async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        var shown: [String] = []
        voice.showUnfinishedText = { words, _ in if !words.isEmpty { shown.append(words.map(\.text).joined()) } }
        voice.mode = mode
        voice.pause()
        #expect(!voice.isPaused, "It is not listening yet")
        voice.startListening()
        send?.yield(.phrase("pause listening"))
        for words in ["delete everything", "yes", "I will resume listening later", "command mode", "dictation mode", "undo", "comma", "\n"] {
            send?.yield(.unfinished(words))
            send?.yield(.phrase(words))
        }
        // This one arrives after all the others.
        send?.yield(.phrase("Resume listening."))
        for _ in 0..<200 where voice.log.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!voice.isPaused && voice.isListening && voice.mode == mode)
        #expect(voice.log.map(\.phrase) == ["pause listening", "Resume listening."], "Nothing else is kept")
        #expect(shown.isEmpty && voice.unfinishedWords == nil)
        #expect(editor.document.text == "One two. Three four five.")
        await voice.receive(mode == .command ? "go left" : "six")
        #expect(mode == .command ? editor.selection == 24..<24 : editor.document.text.hasSuffix("five. Six"))
    }

    @Test func pausingKeepsWordsAndDropsQuestions() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        voice.startListening()
        send?.yield(.unfinished("six"))
        for _ in 0..<200 where voice.unfinishedWords == nil { try await Task.sleep(for: .milliseconds(10)) }
        voice.pause()
        #expect(editor.document.text == "One two. Three four five. Six")
        voice.resume()
        voice.mode = .command
        await voice.receive("delete everything")
        #expect(voice.feedback?.kind == .question)
        voice.pause()
        voice.resume()
        await voice.receive("yes")
        #expect(editor.document.text == "One two. Three four five. Six")
        voice.pause()
        #expect(voice.recognition == .dictation)
        var recognition: VoiceMode?
        voice.recognitionChanged = { mode, _ in recognition = mode }
        voice.stopListening()
        #expect(!voice.isPaused && recognition == .command)
    }

    /// A document is saved with the words on screen, but only the recognizer decides when they are final.
    @Test func unfinishedWordsCanBeSavedWithoutWritingThem() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        func show(_ words: String) async throws {
            send?.yield(.unfinished(words))
            for _ in 0..<200 where voice.unfinishedWords != words { try await Task.sleep(for: .milliseconds(10)) }
        }
        editor.perform(.select(3..<3))
        let before = editor.document, moment = editor.moment
        voice.startListening()
        #expect(voice.documentOnScreen == before)
        try await show("and a half")
        #expect(voice.unfinishedText == "and a half" && voice.documentOnScreen.text == "One and a half two. Three four five.")
        #expect(editor.document == before && editor.moment == moment)
        try await show("command mode")
        #expect(voice.unfinishedText == nil && voice.documentOnScreen == before, "This is not going to be text")
        try await show("and a half")
        voice.stopListening(isClosing: true)
        #expect(editor.document == before && editor.moment == moment && !voice.isListening, "Nothing may change anymore")
    }

    @Test func pausingTwiceInOnePhraseWritesItOnce() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        voice.startListening()
        for (heard, new) in [("six", "six"), ("six seven", "seven")] {
            send?.yield(.unfinished(heard))
            for _ in 0..<200 where voice.unfinishedWords != new { try await Task.sleep(for: .milliseconds(10)) }
            voice.pause()
            voice.resume()
        }
        send?.yield(.phrase("six seven eight"))
        for _ in 0..<200 where voice.log.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.document.text == "One two. Three four five. Six seven eight")
    }

    @Test func goesUpAndDownByLines() async {
        var moves: [Direction] = []
        voice.moveLine = { moves.append($0); return moves.count < 6 }
        await say("go up", "go down two lines", "next line")
        #expect(moves == [.backward, .forward, .forward, .forward])
        #expect(voice.feedback?.kind == .done)
        await say("go down 5")
        #expect(moves.count == 6 && voice.feedback?.kind == .done, "Going as far as possible is fine")
        await say("go up")
        #expect(voice.feedback?.message == "This is the first line.")
    }

    @Test func onlyGoMovesTheCursor() async {
        for phrase in ["move right", "move up", "move left 2 words"] {
            await say(phrase)
            #expect(voice.feedback?.kind == .refused, "\(phrase)")
            #expect(editor.selection == 25..<25, "\(phrase)")
        }
        #expect(voice.feedback?.message == "Say “go left” to move the cursor, or “align left” for the paragraph.")
        await say("go left")
        #expect(editor.selection == 24..<24)
    }

    @Test func scratchThatUndoesInCommandMode() async {
        await say("delete the last word", "scratch that")
        #expect(editor.document.text == "One two. Three four five.")
    }

    @Test func wordsForModesCanBeDictated() async {
        #expect(await write("dictation", "right mode", "I like command mode", "dictate") == "Dictation right mode I like command mode dictate")
    }

    // MARK: Writing

    private func write(_ phrases: String...) async -> String {
        editor.perform(.selectAll)
        editor.perform(.delete(.backward, .character))
        voice.mode = .dictation
        for phrase in phrases { await voice.receive(phrase) }
        return editor.document.text
    }

    /// A pause means nothing, however long it is. Only what is said gets written.
    @Test func pausesAddNoPunctuation() async {
        #expect(await write("I was walking through", "a forest that was dark", "and winding") == "I was walking through a forest that was dark and winding")
        #expect(await write("I went home", "comma", "and then I made dinner", "period", "it was late") == "I went home, and then I made dinner. It was late")
        #expect(await write("so we went to bed", ".\n", "how are you", "?") == "So we went to bed.\nHow are you?")
        #expect(await write("I went home", ", and then I made dinner.") == "I went home, and then I made dinner.")
        #expect(await write("we ate", ". Hello there") == "We ate. Hello there")
        #expect(await write("period", "period") == "..", "Marks that were said one by one all count")
        #expect(await write("really?", "exclamation point") == "Really?!", "Nothing that was said goes away")
    }

    @Test func undoesWhileWriting() async {
        #expect(await write("we ate", "Then we left.", "Scratch that.") == "We ate")
        #expect(await write("we ate", "then we left", "comma", "undo undo") == "We ate")
        #expect(await write("we ate", "then we left", "undo that", "redo that") == "We ate then we left")
        #expect(await write("scratch that itch", "I had to undo it all") == "Scratch that itch I had to undo it all")
        #expect(voice.mode == .dictation)
    }

    @Test func wordsOnScreenAreNotLostWhenSpeechStops() async throws {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        let voice = VoiceSession(editor: editor) { AsyncThrowingStream { send = $0 } }
        voice.startListening()
        send?.yield(.unfinished("and six"))
        for _ in 0..<200 where voice.unfinishedWords == nil { try await Task.sleep(for: .milliseconds(10)) }
        voice.stopListening()
        #expect(editor.document.text == "One two. Three four five. And six")
    }
}

/// An undo manager normally makes one step of all changes in one event, and several phrases can arrive in one.
@MainActor
@Test func phrasesThatArriveTogetherAreUndoneOneByOne() {
    let editor = EditorSession(undoManager: UndoManager())
    #expect(editor.undoManager.groupsByEvent)
    let writer = DictationWriter(editor: editor)
    for phrase in ["we ate period", "\n\n", "then we left"] { writer.write(Dictation(phrase, marks: .standard)) }
    #expect(editor.document.text == "We ate.\n\nThen we left")
    editor.perform(.undo)
    #expect(editor.document.text == "We ate.\n\n", "Only the last phrase")
    editor.perform(.redo)
    #expect(editor.document.text == "We ate.\n\nThen we left")
}

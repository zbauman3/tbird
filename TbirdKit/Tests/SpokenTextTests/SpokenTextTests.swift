import SpokenText
import Testing

/// Marks that a recognizer returns by name. It adds no punctuation of its own.
@Test(arguments: [
    ("dear Sam comma new paragraph thanks for the gift exclamation point", "dear Sam,\n\nThanks for the gift!"),
    ("how are you question mark", "how are you?"),
    ("bring apples comma pears comma and milk period", "bring apples, pears, and milk."),
    ("bring milk new line bread new line and eggs", "bring milk\nBread\nAnd eggs"),
    ("I live here period new line my name is Tom", "I live here.\nMy name is Tom"),
    ("she said comma open quote hello close quote period", "she said, “hello”."),
    ("she said open quote I am fine period close quote", "she said “I am fine.”"),
    ("open parenthesis maybe closed parenthesis", "(maybe)"),
    ("a well hyphen known fact", "a well-known fact"),
    ("wait dash what question mark", "wait—what?"),
    ("50 percent sign", "50%"), ("it costs dollar sign 50", "it costs $50"),
    ("salt ampersand pepper", "salt & pepper"), ("yes slash no", "yes/no"),
    ("sam at sign example.com", "sam@example.com"), ("it apostrophe s", "it’s"),
    ("and so on ellipsis", "and so on…"), ("dot dot dot", "…"),
    ("new line iPhone", "\niPhone"),
    ("New line", "\n"), ("period", "."), ("Period.", "."), ("comma period", ",."),
    // Said by name beside marks that arrived as characters.
    ("etc. comma and so on", "etc., and so on"), ("really? exclamation point", "really?!"), ("we left. close quote", "we left.”"),
])
func marksAreWritten(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: nil).text == text)
}

/// Names of marks that are ordinary words.
@Test(arguments: [
    "It was a long period of time.", "The comma is missing.", "Put a dash of salt in it.", "It was a new line of cars.", "The colon.",
    "We need more space.", "Open a new tab.", "He ran a 100-yard race, ok?", "Hello, how are you?", "",
])
func otherTextStaysAsItIs(phrase: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: nil).text == phrase)
}

@Test(arguments: [
    ("comma", "comma"), ("Comma.", "comma"), (",", "comma"), ("\n", "new-line"), ("\n\n", "new-paragraph"), ("insert\n", "new-line"),
    (",\n", "comma new-line"), ("period\n", "period new-line"), ("–", "dash"), ("\"", "quote"), ("$", "dollar-sign"), ("...", "ellipsis"),
    ("add a comma and a new line", "comma new-line"), ("space", "space"), ("tab", "tab"),
    ("a", nil), ("add", nil), ("comma and", nil), ("add a comma here", nil), ("undo", nil), ("the comma is missing", nil), ("+", "plus-sign"), ("open bracket", "open-bracket"), ("#", "hashtag"), ("", nil),
] as [(String, String?)])
func requestsHoldOnlyMarks(phrase: String, ids: String?) {
    #expect(MarkList.standard.request(in: phrase)?.marks.map(\.id).joined(separator: " ") == ids)
}

/// What the dictation recognizer returned. It writes most marks itself.
@Test(arguments: [
    ("Dear Sam,\n\nThanks for the gift!", "Dear Sam,\n\nThanks for the gift!"),
    ("milk,\neggs", "milk,\nEggs"), ("so we went to bed.\nHow are you?", "so we went to bed.\nHow are you?"),
    ("he said \"I am fine\"", "he said “I am fine”"), ("\"hello\" she said", "“hello” she said"), ("she said \"yes\" and \"no\".", "she said “yes” and “no”."),
    ("Wait – what", "Wait—what"), ("(maybe)", "(maybe)"), ("2+2 =4", "2+2 =4"), ("€50", "€50"), ("sam@example.com", "sam@example.com"),
    (", And then I made dinner.", ", and then I made dinner."), (", Margaret came.", ", Margaret came."), (". Hello there, how are you?", ". Hello there, how are you?"),
])
func writtenMarksStay(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: "e").text == text)
}

@Test(arguments: [
    ("he said comma quote I am fine unquote period", "he said, “I am fine”."), ("a quote unquote expert", "a quote unquote expert"),
    ("that quote is good", "that quote is good"), ("she said quote what question mark unquote", "she said “what?”"),
])
func quoteNeedsUnquote(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: nil).text == text)
}

@Test(arguments: [
    ("I don't know", "I don’t know"), ("the boys' car", "the boys’ car"), ("in the 1990's", "in the 1990’s"), ("it's 'cause he's 6' tall", "it’s ’cause he’s 6' tall"),
])
func apostrophesLookAsWhenTyped(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: "a").text == text)
}

@Test func nextLineOnlyCountsAloneInText() {
    #expect(MarkList.standard.text(from: "Next line.").marks.map(\.id) == ["new-line"])
    #expect(MarkList.standard.text(from: "the next line is long").marks.isEmpty)
    #expect(MarkList.standard.request(in: "next line") == nil, "As a command, it moves the cursor")
}

@Test func sentencesStartWithACapital() {
    #expect(MarkList.standard.text(from: "we left").written(after: " ", startsSentence: true).text == "We left")
    #expect(MarkList.standard.text(from: "\"we left\"").written(after: nil, startsSentence: true).text == "“We left”")
    for previous in [",", "e", " "] as [Character] {
        #expect(MarkList.standard.text(from: "And we left").written(after: previous).text == "and we left", "In the middle of a sentence")
        #expect(MarkList.standard.text(from: "Margaret left").written(after: previous).text == "Margaret left")
    }
    #expect(MarkList.standard.text(from: "The end").written(after: "“").text == "The end")
}

@Test func straightQuotesOpenAndClose() throws {
    let quote = try #require(MarkList.standard.request(in: "\""))
    #expect(quote.written(after: nil).text == "“")
    #expect(quote.written(after: " ").text == "“")
    #expect(quote.written(after: "o").text == "”")
}

@Test func marksAreWellFormed() {
    let marks = MarkList.standard.marks
    let wordings = marks.flatMap { $0.wordings + $0.wordingsAlone }, symbols = marks.flatMap(\.symbols)
    #expect(Set(marks.map(\.id)).count == marks.count)
    #expect(Set(wordings).count == wordings.count && Set(symbols).count == symbols.count)
}

@Test(arguments: [
    // The names of some marks have others in them.
    ("say quote well em dash no unquote now", "say “well—no” now"), ("quote this back slash that unquote", "“this\\that”"),
    ("she likes the em dash", "she likes the em dash"), ("a forward slash is missing", "a forward slash is missing"),
    // A line break in the middle of a name.
    ("one new\nline two", "one\nTwo"),
])
func namesInNamesAreOneMark(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: "a").text == text)
}

/// Whatever someone says, there is some text for it, and none of the words get lost.
@Test func anyPhraseCanBeWritten() {
    var generator = SplitMix(state: 11)
    let names = MarkList.standard.marks.flatMap { $0.wordings + $0.wordingsAlone + $0.wordingsAloneInText + $0.wordingsWhenClosed + $0.symbols }
    let words = ["apple", "the", "a", "of", "Sam", "1", "iPhone", "don't", "é", "\n", " ", "“", "\"", "...", "–", ","]
    for _ in 0..<800 {
        let parts = (0..<Int.random(in: 1...9, using: &generator)).map { _ in (Bool.random(using: &generator) ? names : words).randomElement(using: &generator)! }
        let phrase = parts.joined(separator: [" ", " ", "\n", ", ", ""].randomElement(using: &generator)!)
        let text = MarkList.standard.text(from: phrase), written = text.written(after: ["a", " ", ".", nil].randomElement(using: &generator)!).text
        #expect(written.count(of: "pple") >= phrase.count(of: "pple"), "\(phrase)")
        _ = MarkList.standard.request(in: phrase)
    }
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension String {
    fileprivate func count(of part: String) -> Int { ranges(of: part).count }
}

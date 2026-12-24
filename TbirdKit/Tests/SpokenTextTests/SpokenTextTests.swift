import SpokenText
import Testing

/// What Apple's recognizer really returned for dictated marks, and some phrases like it.
@Test(arguments: [
    ("Dear Sam comma, new paragraph, thanks for the gift exclamation point.", "Dear Sam,\n\nThanks for the gift!"),
    ("How are you question mark?", "How are you?"),
    ("Bring apples, comma pairs, comma, and milk period.", "Bring apples, pairs, and milk."),
    ("Bring milk, new line, bread, new line, and eggs.", "Bring milk\nBread\nAnd eggs."),
    ("I live here. New line. my name is Tom", "I live here.\nMy name is Tom"),
    ("Once upon a time period, she said, open quote, hello, close quote.", "Once upon a time. She said, “hello”."),
    ("She said open quote I am fine period close quote.", "She said “I am fine.”"),
    ("Open parenthesis maybe closed parenthesis.", "(maybe)."),
    ("A well hyphen known fact.", "A well-known fact."),
    ("Wait dash what?", "Wait—what?"),
    ("50 percent sign.", "50%."), ("It costs dollar sign 50.", "It costs $50."),
    ("Salt ampersand pepper", "Salt & pepper"), ("Yes slash no.", "Yes/no."),
    ("sam at sign example.com", "sam@example.com"), ("it apostrophe s", "it’s"),
    ("And so on ellipsis.", "And so on…"), ("Dot, dot, dot.", "…"),
    ("new line iPhone", "\niPhone"),
    ("New line.", "\n"), ("Period.", "."), ("Comma. Period.", ",."),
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
    ("He said, quote, I am fine, unquote.", "He said, “I am fine”."), ("a quote unquote expert", "a quote unquote expert"),
    ("that quote is good", "that quote is good"), ("she said quote what question mark unquote", "she said “what?”"),
])
func quoteNeedsUnquote(phrase: String, text: String) {
    #expect(MarkList.standard.text(from: phrase).written(after: nil).text == text)
}

@Test func nextLineOnlyCountsAloneInText() {
    #expect(MarkList.standard.text(from: "Next line.").marks.map(\.id) == ["new-line"])
    #expect(MarkList.standard.text(from: "the next line is long").marks.isEmpty)
    #expect(MarkList.standard.request(in: "next line") == nil, "As a command, it moves the cursor")
}

@Test func sentencesStartWithACapital() {
    #expect(MarkList.standard.text(from: "we left").written(after: " ", startsSentence: true).text == "We left")
    #expect(MarkList.standard.text(from: "\"we left\"").written(after: nil, startsSentence: true).text == "“We left”")
    #expect(MarkList.standard.text(from: "And we left").written(after: ",").text == "and we left")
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

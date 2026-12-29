import Decisions
import Testing

@Test func wordsAreEasyToCompare() {
    #expect(Words("Select the last THREE words, please!").texts == ["select", "the", "last", "3", "words", "please"])
    #expect(Words("twenty-one and thirty").texts == ["21", "and", "30"])
    #expect(Words("Don’t use 1.5.").texts == ["dont", "use", "1.5"])
    #expect(Words("go to New York").text(from: 2) == "New York")
}

@Test(arguments: [
    ("a hundred words", ["a", "100", "words"]), ("two hundred and five words", ["205", "words"]), ("2 dozen", ["24"]),
    ("one thousand two hundred thirty four", ["1234"]), ("a hundred and more", ["a", "100", "and", "more"]),
    ("one two three", ["1", "2", "3"]), ("twenty twenty", ["20", "20"]), ("20 1", ["20", "1"]), ("ten and five", ["10", "and", "5"]),
    ("the 3rd or twenty-first word", ["the", "3rd", "or", "21st", "word"]), ("the second", ["the", "second"]), ("18pt", ["18", "pt"]),
    ("one point five", ["1.5"]), ("size twelve point two five", ["size", "12.25"]), ("ten and a half", ["10.5"]), ("12 point font", ["12", "point", "font"]),
    ("the third point five", ["the", "third", "point", "5"]),
])
func numbersAreOneWord(text: String, words: [String]) {
    #expect(Words(text).texts == words)
}

@Test func ordinalsStandForPlaces() {
    #expect(["second", "3rd", "21st", "112th", "2", "word", "nd"].map(Words.ordinal) == [2, 3, 21, 112, nil, nil, nil])
    #expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 103, 111].map(Words.ordinal) == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "103rd", "111th"])
}

@Test func onlyDigitsAreNumbers() {
    #expect(["3", "2.5", "nan", "inf", "infinity", "0x10", "-3", ""].map(Words.number) == [3, 2.5, nil, nil, nil, nil, nil, nil])
}

@Test func patternsAllowWordsInBetween() {
    #expect(WordPattern("take … out").firstMatch(in: ["please", "take", "it", "out"]) == 1..<4)
    #expect(WordPattern("take … out").firstMatch(in: ["take", "out"]) == 0..<2)
    #expect(WordPattern("take … out").firstMatch(in: ["out", "take"]) == nil)
    #expect(WordPattern("").firstMatch(in: ["a"]) == nil)
}

@Test func earliestThenLongestPhraseWins() {
    let question = Question(id: "q", prompt: "?", choices: [
        Choice(id: "delete", meaning: "", phrases: ["delete"]),
        Choice(id: "row", meaning: "", phrases: ["delete … row"]),
        Choice(id: "bold", meaning: "", phrases: ["bold"]),
        Choice(id: "strong", meaning: "", phrases: ["bold"]),
    ])
    let model = KeywordModel()
    #expect(model.decide(question, about: "delete the bold word").choice == "delete")
    #expect(model.decide(question, about: "delete this row").choice == "row")
    #expect(model.decide(question, about: "bold").confidence == 0.5)
    #expect(model.decide(question, about: "hello").choice == nil)
}

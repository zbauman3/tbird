import Decisions
import Testing

@Test func wordsAreEasyToCompare() {
    #expect(Words("Select the last THREE words, please!").texts == ["select", "the", "last", "3", "words", "please"])
    #expect(Words("twenty-one and thirty").texts == ["21", "and", "30"])
    #expect(Words("Don’t use 1.5.").texts == ["dont", "use", "1.5"])
    #expect(Words("go to New York").text(from: 2) == "New York")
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

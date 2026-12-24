/// Picks a choice by looking for its phrases. It needs no training, and gives the same answer every
/// time, which makes it a good stand-in and a baseline for real models.
///
/// The phrase that starts earliest in the text wins, because people say what they want first. Among
/// those, the one with the most words wins, because it says more.
public struct KeywordModel: DecisionModel {
    public let name = "Keywords"

    public init() {}

    public func decide(_ question: Question, about text: String) -> Decision {
        let words = Words(text).texts
        var best: (start: Int, count: Int, ids: [String])?
        for choice in question.choices {
            for phrase in choice.phrases {
                let pattern = WordPattern.prepared(phrase)
                guard let match = pattern.firstMatch(in: words) else { continue }
                let score = (match.lowerBound, -pattern.count)
                if let current = best, score > (current.start, -current.count) { continue }
                if let current = best, score == (current.start, -current.count) {
                    if !current.ids.contains(choice.id) { best?.ids.append(choice.id) }
                } else {
                    best = (match.lowerBound, pattern.count, [choice.id])
                }
            }
        }
        guard let best else { return Decision(nil, confidence: 1) }
        // Two choices that fit equally well are a guess.
        return Decision(best.ids[0], confidence: 1 / Double(best.ids.count))
    }
}

import Decisions

/// The numbers and word lists that decide how careful voice is. Change them here, not in the code
/// that uses them.
public struct VoiceTuning: Sendable {
    /// Below this confidence, the user is asked before anything happens. It depends on the model.
    public var askBelow = 0.8
    /// Whether the model only finds listed wordings, as `KeywordModel` does. Then phrases with other
    /// words are refused instead of guessed at: "delete the title" must not delete a letter. A
    /// language model understands other words, so it sees the whole phrase and decides by itself.
    public var knowsOnlyListedWords = true
    /// Whether a phrase that uses only the wordings in the tree skips a language model. Those have one
    /// clear meaning, and finding it takes no time. The same goes for `CommandNode.firstWords`. Training
    /// turns this off, so that a model learns these, too.
    public var takesListedWordingsDirectly = true
    /// The only other words that such a phrase may have.
    public var plainWords = Set(Words("a an the that it this these them my me to of in and please um uh er hmm ah oh ok okay").texts)
    /// Words that carry no meaning for commands.
    public var fillers = Set(Words("""
        all a an the that it them those this these my i me we you your please just now can could would will should want need like to be so um uh er hmm ah oh whoops okay ok hey \
        and then also of for in on at from with into as is are was here there one ones by than out up off down its thing things stuff part bit little some more really actually \
        way text selection selected again back times time once twice only s let lets get have do does did wrote said typed change mistake
        """).texts)
    /// After these, "one" stands for a thing: "this one", "the usual one".
    public var wordsBeforePronounOne = Set(Words("this that the which each other another usual normal last next previous first").texts)
    /// Words that stand for a number.
    public var amounts = ["couple": 2, "pair": 2]
    /// Words that stand for some number, but nobody knows which. The user is asked for one.
    public var vagueAmounts = Set(Words("few several some many").texts)
    /// What such words count.
    public var counted = ["character", "letter", "word", "sentence", "paragraph", "line", "time", "change", "step", "thing", "level"]
    /// After these, a unit and a number do not belong together. "Paragraph 18" is a place, but "this paragraph 18" is about a size.
    public var wordsBeforeNamedUnit = Set(Words("the a an this that my current first last next previous whole entire every each all").texts)
    /// Numbers before these measure something.
    public var measures = Set(Words("point points pt times time percent level levels step steps").texts)

    public init() {}
}

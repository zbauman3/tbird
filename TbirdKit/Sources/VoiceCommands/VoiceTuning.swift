import Decisions

/// The numbers and word lists that decide how careful voice is. Change them here, not in the code
/// that uses them.
public struct VoiceTuning: Sendable {
    /// Below this confidence, the user is asked before anything happens. 0.8 worked for Laya.
    public var askBelow = 0.8
    /// Refuse phrases with words that the chosen command does not know, instead of guessing: "delete the
    /// title" must not delete a letter. A good language model may do without this.
    public var refusesUnknownWords = true
    /// Words that carry no meaning for commands.
    public var fillers = Set(Words("""
        all a an the that it them those this these my i me we you your please just now can could would will should want need like to be so um uh okay ok hey \
        and then also of for in on at from with into as is are was here there one ones by than out up off down its thing things stuff part bit little some more really actually \
        way text selection selected again back times time once twice only s let lets get have do does did wrote said typed change mistake
        """).texts)

    public init() {}
}

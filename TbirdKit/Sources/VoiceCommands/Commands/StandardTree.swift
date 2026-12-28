extension CommandTree {
    /// What tbird understands in command mode. Each branch has its own file.
    public static let standard = CommandTree([navigate, select, change, history], missing: MissingCommand.standard)
}

import NxlvKit

/// Shared release copy keeps the feature descriptions consistent across platforms.
public enum GameReleaseCopy {
    public static var invitation: String { L10n.text("Pull up a chair. We've got a level to finish.") }
    public static var gameplaySection: (String, String) {
        (L10n.text("Game controls"), L10n.text("The gameplay panel adapts to your screen. Classic uses the original skill icons with colour Macintosh artwork."))
    }
    public static var sections: [(String, String)] { [
        gameplaySection,
        (L10n.text("Play Introduction"), L10n.text("Learn NeoLemmix with 120 puzzles that you can play offline.")),
        (L10n.text("Cloud saves"), L10n.text("Recover your saved progress during setup after reinstalling."))
    ] }
}

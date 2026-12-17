import NxlvKit

/// Shared release copy keeps the feature descriptions consistent across platforms.
public enum GameReleaseCopy {
    public static var invitation: String { L10n.text("Pull up a chair. We've got a level to finish.") }
    public static var goldenPathSection: (String, String) {
        (L10n.text("Golden Path results"), L10n.text("Results compare your journey with the Golden Path and count the lemmings you saved."))
    }
    public static var progressSection: (String, String) {
        (L10n.text("Your level progress"), L10n.text("Level lists show the levels you played and finished. Engine checks stay separate."))
    }
    public static var playlistSection: (String, String) {
        (L10n.text("Practical Jokes"), L10n.text("A new playlist collects the saga's joke levels in release order. Missing levels stay visible in each playlist."))
    }
    public static var musicSection: (String, String) {
        (L10n.text("Music favourites"), L10n.text("The DJ shuffle plays the forum's favourite tracks more often."))
    }
    public static var releaseHighlights: [(String, String)] { [
        (L10n.text("Score"), L10n.text("See your score as you play. Rewind restores the score at that moment.")),
        (L10n.text("Hot Seat"), L10n.text("Hot Seat recovery keeps the player list and the next turn.")),
        (L10n.text("Replay moves after rewind"), L10n.text("Rewind starts a new branch. Turn on Replay moves after rewind to review old moves while paused.")),
    ] }
    public static var sections: [(String, String)] { releaseHighlights + [
        (L10n.text("Supporter rewards"), L10n.text("The support page explains both supporter rewards. Apple TV can restore your purchases."))
    ] }
}

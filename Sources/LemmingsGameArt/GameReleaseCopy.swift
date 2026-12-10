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
    public static var sections: [(String, String)] { [
        goldenPathSection,
        progressSection,
        playlistSection,
        musicSection,
        (L10n.text("Supporter rewards"), L10n.text("The support page explains both supporter rewards. Apple TV can restore your purchases."))
    ] }
}

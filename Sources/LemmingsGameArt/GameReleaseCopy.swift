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
    private static var tabletop: (String, String) {
        (L10n.text("Tabletop on Apple Vision Pro"),
         L10n.text("On Apple Vision Pro, play full-height levels on your table with sharper terrain, animated water and visible skill gear."))
    }
    private static var showcase: (String, String) {
        (L10n.text("Watch showcase"), L10n.text("Open About and choose Watch showcase to see tabletop play in action."))
    }
    private static var countries: (String, String) {
        (L10n.text("Worldwide rescues by country"), L10n.text("Choose an optional country team in Privacy. Future shared rescues count toward its worldwide total; past rescues stay unassigned."))
    }
    private static var holidays: (String, String) {
        (L10n.text("Seasonal celebrations"), L10n.text("Look for quiet festive menu and desk clock artwork over Christmas and New Year."))
    }
    private static var portfolio: (String, String) {
        (L10n.text("More apps"), L10n.text("Discover more apps from GenErik in About and Support."))
    }
    public static var releaseHighlights: [(String, String)] {
        #if os(visionOS)
        [countries, holidays, portfolio, tabletop]
        #else
        [countries, holidays, portfolio, showcase, tabletop]
        #endif
    }
    public static var sections: [(String, String)] { releaseHighlights }
}

import LemmingsAppCore
import NxlvKit

public enum CommunityPlaylistArt {
    public static func detail(_ item: CommunityPlaylist, following: Bool, playable: Bool, checking: Bool,
                              canSaveCopy: Bool, contentAvailable: Bool, busy: Bool, confirmingReport: Bool, status: String) -> GameFrontEnd.Page {
        var details = item.entries.map { "\($0.levelName)  ·  \($0.packName)" }
        if checking { details.insert(L10n.text("Checking game data…"), at: 0) }
        else if !contentAvailable {
            let sequel = item.entries.contains { [.lemmings2, .lemmings3].contains($0.identity.engine) }
            details.insert(sequel ? L10n.text("Preview only on this device") : L10n.text("Matching game data unavailable"), at: 0)
        }
        var page = GameFrontEnd.Page(title: item.name, subtitle: status.isEmpty ? L10n.text("By \(item.creator)") : status,
            rows: [
                .init("communityPlay", L10n.text("Play"), enabled: playable, primary: playable),
                .init("communityCopy", L10n.text("Save a copy"), enabled: canSaveCopy, primary: canSaveCopy && !playable),
                .init("communityFollow", following ? L10n.text("Unfollow") : L10n.text("Follow"), selected: following),
                .init("communityShare", L10n.text("Share link"))
            ], details: details, footer: [
                .init("communityListBack", L10n.text("Back"), backNavigation: true),
                .init("communityReport", confirmingReport ? L10n.text("Confirm report") : L10n.text("Report playlist"),
                      enabled: !busy, selected: confirmingReport)
            ], footerColumns: 2)
        page.listDetails = true
        return page
    }
}

import LemmingsAppCore
import LemmingsGameArt
import NxlvKit

struct MobileAssetAcquisition {
    let store: Bool
    let television: Bool

    var canDownload: Bool { store && !television }

    func actions(loading: Bool, progress: GameAssetPack.Progress?) -> [GameFrontEnd.Action] {
        var rows: [GameFrontEnd.Action] = canDownload
            ? [.init("download.gameAssets", GameAssetPack.actionTitle, enabled: !loading, primary: true)] : []
        if let progress, !rows.isEmpty { rows[0].downloadProgress = GameButtonProgress(progress) }
        if canDownload, progress == .stalledPrimary {
            rows = [.init("gameAssets.alternate", L10n.text("Try another server"), primary: true)]
        }
        let title = television ? L10n.text("Import files") : L10n.text("Restore original assets")
        rows.append(.init("import.resources", title, enabled: !loading, primary: television))
        return rows
    }
}

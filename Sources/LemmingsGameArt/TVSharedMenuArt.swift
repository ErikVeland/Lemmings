import NxlvKit
/// TV file equivalents retain the shared cloud page and its bitmap action targets.
public enum TVSharedMenuArt {
    public static func cloud(_ shared: GameFrontEnd.Page, restoring: Bool, hasCode: Bool,
                             enteringCode: Bool, busy: Bool) -> GameFrontEnd.Page {
        if restoring {
            return .init(title: L10n.text("Restore TV saves?"),
                details: [L10n.text("Restores the saves in this backup and keeps a copy of the current saves.")],
                footer: [.init("syncTVRestoreCancel", L10n.text("Cancel"), primary: true),
                         .init("syncTVRestoreConfirm", L10n.text("Restore"))])
        }
        guard !hasCode, !enteringCode else { return shared }
        var page = shared
        page.rows += [.init("syncTVBackup", L10n.text("Back up TV saves"), enabled: !busy),
                      .init("syncTVRestore", L10n.text("Restore TV backup"), enabled: !busy)]
        page.rowHeadings["syncTVBackup"] = L10n.text("TV backup")
        page.details.append(L10n.text("A TV backup includes compatible mid-level saves."))
        return page
    }
}

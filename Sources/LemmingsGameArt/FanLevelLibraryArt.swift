import Foundation
import NxlvKit

/// The phone and TV library share the same bounded collection tree as the Mac.
public enum FanLevelLibraryArt {
    public static func page(root: FanLevelOrganisation.Group, path: [String], query: String = "",
                            editing: Bool = false, status: String = "", updating: Bool = false,
                            packDetails: [String: String] = [:], supportsSequelImport: Bool = false) -> GameFrontEnd.Page {
        let group = root.group(at: path) ?? root
        let rows = group.children.compactMap { child -> GameFrontEnd.Action? in
            if let command = child.command {
                if !supportsSequelImport && (command == .importPack || command == .sources) { return nil }
                if command == .update && updating {
                    return .init(command.rawValue, L10n.text("Checking for new packs..."), enabled: false)
                }
                return .init(command.rawValue, child.title)
            }
            if let pack = child.packID {
                let detail = group.id == "start" ? "" : packDetails[pack] ?? ""
                return .init("pack." + pack, child.title + detail)
            }
            return .init("fanGroup." + child.id, child.navigationTitle, primary: child.id == "start")
        }
        let count = group.showsCount || group.id == "start" ? group.countLabel : ""
        let footer: [GameFrontEnd.Action] = [
            .init(path.isEmpty ? "home" : "fanGroupBack", L10n.text("Back"))
        ]
        var tools: [GameFrontEnd.Action] = [
            .init("search", L10n.text("Search") + (query.isEmpty ? "" : ": " + query) + (editing ? "_" : ""), selected: !query.isEmpty)
        ]
        if !query.isEmpty { tools.append(.init("searchClear", L10n.text("Clear"))) }
        if path == ["browse"] {
            tools.append(.init("shuffleAll", L10n.text("Shuffle all"), enabled: !root.packIDs.isEmpty))
        }
        if group.id == "manage" { tools = [] }
        var page = GameFrontEnd.Page(title: group.title, subtitle: status.isEmpty ? count : status,
                                     rows: rows, details: rows.isEmpty && !query.isEmpty ? [L10n.text("No matching packs")] : [],
                                     footer: footer, footerColumns: 2)
        page.pairsRows = true
        page.listTools = tools
        return page
    }
}

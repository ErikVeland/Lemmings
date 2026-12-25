import NxlvKit

/// The Mac home order and action groups, shared with the mobile render audit.
public enum MobileHomeArt {
    public static func journeyAction(run: LevelSequenceRun?, enabled: Bool = true) -> GameFrontEnd.Action {
        .init("journey", run.map { L10n.text("Resume \(LearningJourney.title) (\($0.currentIndex + 1)/\($0.entries.count))") }
            ?? LearningJourney.startTitle, enabled: enabled)
    }
    public static func journeyMap(completed: Int, enabled: Bool = true) -> GameFrontEnd.Action {
        .init("journey", L10n.text("JOURNEY MAP  \(completed) SOLVED"), enabled: enabled)
    }

    public static func journeyPage(title: String, subtitle: String = "", completed: Int,
        solved: Int, total: Int, revisit: Int, resume: (position: Int, count: Int)?,
        canContinue: Bool, comparison: String? = nil) -> GameFrontEnd.Page {
        var footer = [GameFrontEnd.Action("home", L10n.text("Back"))]
        if let resume {
            footer.append(.init("learningResume", L10n.text("Resume  \(resume.position)/\(resume.count)"), primary: true))
        }
        if canContinue && resume == nil {
            footer.append(.init("learningStart", solved == 0 ? LearningJourney.startTitle : L10n.text("Continue journey"), primary: true))
        } else if resume == nil {
            footer[0].primary = true
        }
        return .init(title: title, subtitle: subtitle, rows: [
            .init("learningBrowse", L10n.text("Choose level"), enabled: resume != nil),
            .init("learningRevisit", L10n.text("Revisit  \(revisit)"), enabled: revisit > 0),
            .init("progression", L10n.text("Progression playlists"))],
            details: [L10n.text("Completed levels \(completed)"), L10n.text("Current route \(solved)/\(total)")]
                + (comparison.map { [$0] } ?? []),
            footer: footer)
    }

    /// Home destinations after Continue. Settings stays in the footer.
    public static let destinationIDs = ["hotSeat", "play", "data", "profile", "worldwide"]

    /// Home answers "what next?": one Continue action, then destinations.
    /// Games, saved routes and collections live on Play.
    public static func page(continueAction: GameFrontEnd.Action?, hotSeatTurn: String? = nil,
                            initials: String, nextPlayerIndex: Int? = nil,
                            subtitle: String = "", showsAbout: Bool = false, television: Bool = false,
                            quickPlayAvailable: Bool = true, importAvailable: Bool = true, conversionComplete: Bool = false) -> GameFrontEnd.Page {
        var rows: [GameFrontEnd.Action] = []
        if var action = continueAction {
            action.title = lineBreakProgress(action.title)
            action.titleRuns = GameSemanticText.resume(action.title)
            rows.append(action)
        }
        let hotSeat = GameFrontEnd.Action("hotSeat", hotSeatTurn.map { L10n.text("Hot Seat: \($0)") } ?? L10n.text("Hot Seat"))
        if television {
            rows += [.init("play", L10n.text("Browse games")),
                     .init("shortGames", L10n.text("Quick play"), enabled: quickPlayAvailable), hotSeat]
        } else {
            rows += [hotSeat, .init("play", L10n.text("Play"))]
            if !conversionComplete {
                rows.append(.init("data", L10n.text("Import & Convert"), enabled: importAvailable))
            }
        }
        rows += [.init("profile", L10n.text("Profile")), .init("worldwide", L10n.text("Community"))]
        let primaryID = continueAction.flatMap { $0.enabled ? $0.id : nil } ?? "play"
        if let primary = rows.firstIndex(where: { $0.id == primaryID && $0.enabled }) {
            for row in rows.indices { rows[row].primary = row == primary }
        }
        var page = GameFrontEnd.Page(title: L10n.text("Lemmings"), subtitle: subtitle, home: true, rows: rows,
            footer: (showsAbout ? [MobileAboutArt.action] : []) + [.init("settings", L10n.text("Settings"))],
            homeInitials: initials)
        page.homeNextPlayerIndex = nextPlayerIndex
        return page
    }

    /// Shows Home without resolving imports, saved routes or player data before validation.
    public static func checkingGameFilesPage() -> GameFrontEnd.Page {
        var home = page(continueAction: nil, initials: "", subtitle: L10n.text("Checking game files"))
        for i in home.rows.indices {
            home.rows[i].enabled = false
            home.rows[i].primary = false
        }
        for i in home.footer.indices { home.footer[i].enabled = false }
        return home
    }

    /// Builds the current Home from route rows, as render audits and tests describe a session.
    /// Continue is `continueID` when present, otherwise the first enabled Journey or resume row.
    /// Game rows belong to Play, so `families` does not appear on Home.
    public static func page(resume: [GameFrontEnd.Action] = [], journey: GameFrontEnd.Action?,
                            families: [GameFrontEnd.Action] = [], continueID: String? = nil,
                            initials: String, nextPlayerIndex: Int? = nil,
                            subtitle: String = "", hotSeatTurn: String? = nil) -> GameFrontEnd.Page {
        let routes = [journey].compactMap { $0 } + resume
        let chosen = continueID.flatMap { id in routes.first { $0.id == id && $0.enabled } }
            ?? routes.first(where: \.enabled)
        return page(continueAction: chosen, hotSeatTurn: hotSeatTurn, initials: initials,
                    nextPlayerIndex: nextPlayerIndex, subtitle: subtitle)
    }

    public static var creatorSpotlightAction: GameFrontEnd.Action {
        .init("creatorSpotlights", L10n.text("Creator Spotlight"), icon: .spotlight)
    }

    /// Play holds every way into a level: the Journey, other saved routes, the games and collections.
    public static func playPage(journey: GameFrontEnd.Action?, resume: [GameFrontEnd.Action] = [],
                                families: [GameFrontEnd.Action], collectionsAvailable: Bool = true,
                                subtitle: String = "", television: Bool = false,
                                showsCreatorSpotlight: Bool = false) -> GameFrontEnd.Page {
        let continuations = [journey].compactMap { $0 } + resume
        var rows = continuations + families
        for index in rows.indices {
            rows[index].title = lineBreakProgress(rows[index].title)
            rows[index].titleRuns = index < continuations.count ? GameSemanticText.resume(rows[index].title)
                : rows[index].gameLogo == nil ? GameSemanticText.title(rows[index].title) : [.init(rows[index].title, .blue)]
            rows[index].primary = false
        }
        let primaryGame = television ? rows.indices.dropFirst(continuations.count).first { rows[$0].enabled } : nil
        if let primary = primaryGame ?? rows.firstIndex(where: \.enabled) { rows[primary].primary = true }
        var page = GameFrontEnd.Page(title: television ? L10n.text("Browse games") : L10n.text("Play"),
            subtitle: subtitle, rows: rows,
            footer: [.init("playBack", L10n.text("Back"), backNavigation: true),
                     .init("collections", L10n.text("Collections"), enabled: collectionsAvailable)])
        if showsCreatorSpotlight { page.footer.append(creatorSpotlightAction) }
        page.gameLibrary = true
        return page
    }

    private static func lineBreakProgress(_ title: String) -> String {
        title.replacingOccurrences(of: #"[ \t]+(?=\d+/\d+(?:\s|$))"#, with: "\n", options: .regularExpression)
    }
}

#if os(macOS)
import AppKit
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit

@MainActor extension ArcadeView {
    func finishCelebration() {
        perkGlowTask?.cancel(); perkGlowTask = nil
        glowingPerks = []; perkGlowAmount = 0
        celebrationGeneration = UUID()
        celebrationTask?.cancel(); celebrationTask = nil; rewardChimes.stop()
        celebrationFocusObservers.forEach { NotificationCenter.default.removeObserver($0) }
        celebrationFocusObservers = []
        revealedStars = 3; stampedStar = nil
    }
    func startCelebration(reduceMotion: Bool? = nil) {
        finishCelebration()
        guard let celebration, celebration.goals.stars > 0 else { return }
        let animate = !(reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if animate { revealedStars = 0 }
        for name in [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification] {
            celebrationFocusObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let resignedWindowID = (notification.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, name == NSApplication.didResignActiveNotification || resignedWindowID == self.window.map(ObjectIdentifier.init) else { return }
                    self.finishCelebration(); self.needsDisplay = true
                }
            })
        }
        let ornament = report.map { Self.ornamentsResult($0, celebration: celebration) } ?? false
        let generation = celebrationGeneration
        celebrationTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.celebrationGeneration == generation {
                    self.revealedStars = 3; self.stampedStar = nil
                    self.celebrationTask = nil; self.needsDisplay = true
                }
            }
            for star in 1...celebration.goals.stars {
                do { try await Task.sleep(nanoseconds: 180_000_000) } catch { return }
                guard let self, self.mode == .result, !self.isHidden, self.window != nil else { return }
                if animate {
                    self.revealedStars = star; self.stampedStar = star
                    self.glowPerkCounters(at: star); self.needsDisplay = true
                }
                self.rewardChimes.play(star: star, ornament: ornament && star == celebration.goals.stars) { [weak self] in
                    guard let self, self.mode == .result, !self.isHidden, self.window != nil else { return 0 }
                    return self.rewardVolumeProvider?() ?? self.rewardVolume
                }
                do { try await Task.sleep(nanoseconds: 90_000_000) } catch { return }
                if animate { self.stampedStar = nil; self.needsDisplay = true }
            }
            self?.celebrationTask = nil
        }
    }
    static func ornamentsResult(_ report: ArcadeReport, celebration: TrolleyCelebration,
                                history suppliedHistory: TrolleyHistory? = nil) -> Bool {
        ResultAwards.ornament(report: report, celebration: celebration,
                              history: suppliedHistory ?? ArcadeStore.shared.records.trolley)
    }

    func paragraph(_ value: String, _ rect: CGRect) {
        if let font { font.menuParagraph(value, in: rect, alignment: .left, preservesCase: true) }
        else { GamePixelText.draw(value, in: rect) }
    }
    func progressBar(value: Int, goal: Int, in rect: CGRect, earned: Bool = false) {
        GameStyle.fill(rect, GameStyle.muted.withAlphaComponent(0.18))
        let fraction = min(1, max(0, Double(value) / Double(max(1, goal))))
        GameStyle.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width * fraction, height: rect.height),
                       earned ? GameStyle.gold : GameStyle.accent)
    }
    func drawCelebratedResult(_ report: ArcadeReport) {
        guard let c = celebration else { return }
        let run = report.run, outcome = run.qualifies ? L10n.text("LEVEL COMPLETE") : L10n.text("TRY AGAIN")
        title(outcome, x: 80, y: 46, width: 960, height: 40)
        let identity = CGRect(x: 80, y: 96, width: 960, height: resultIdentityHeight)
        if let font { font.menuParagraph(resultIdentity, in: identity, alignment: .center) }
        else { GamePixelText.draw(resultIdentity, in: identity) }
        registerAchievementText(resultIdentity, rect: identity)
        title("\(run.saved)/\(run.population)", x: 80, y: 145 + resultSummaryOffset, width: 270, height: 60)
        text(L10n.text("RESCUED"), 80, 208 + resultSummaryOffset, 270, alignment: .center)
        for index in 0..<3 {
            let stamp = stampedStar == index + 1
            let size: CGFloat = stamp ? 9 : 8
            drawStar(at: CGPoint(x: 466 + CGFloat(index * 166) - (stamp ? 5 : 0), y: 149 + resultSummaryOffset - (stamp ? 4 : 0)),
                     earned: index < c.goals.stars && index < revealedStars, size: size)
            let goal: (String, String)
            switch index {
            case 0: goal = (L10n.text("Target met"), L10n.plural("count.rescueGoal", count: run.level.required, one: "Rescue %ld lemming and clear the level.", other: "Rescue %ld lemmings and clear the level."))
            case 1: goal = (L10n.text("Extra rescue"), L10n.plural("count.secondStarGoal", count: c.goals.extraSaved, one: "Save %ld lemming and clear the level to earn the second star.", other: "Save %ld lemmings and clear the level to earn the second star."))
            default: goal = (L10n.text("Three-star rescue"), c.goals.fullRescueDetail)
            }
            achievementTarget(goal.0, detail: goal.1,
                              in: CGRect(x: 460 + CGFloat(index * 166), y: 143 + resultSummaryOffset, width: 100, height: 92)) { [weak self] in
                self?.showResultAchievement([(goal.0, goal.1)])
            }
            if index == 2 && c.goals.stars < 3 && c.goals.fullSaved == nil {
                text("?", 798 + 3 * size, 149 + resultSummaryOffset + 2 * size, 5 * size, alignment: .center, height: 5 * size)
            }
        }
        if let resultStatus { text(resultStatus, 80, 253 + resultSummaryOffset, 960, alignment: .center, height: 26) }
        let improvement = report.newRescueBest || report.newSkillBest ? c.recordMessage : ""
        if !improvement.isEmpty {
            text(improvement, 96, resultBaseActionsY - 100, 928, alignment: .center)
        }
        if let progress = resultProgress, let frame = resultProgressFrame,
           let context = NSGraphicsContext.current?.cgContext {
            progress.draw(in: frame, typography: resultProgressTypography, arrangement: .columns, context: context)
            registerAchievementText(progress.accessibilityText, rect: frame)
        }
        resultActions(y: resultActionsY)
        let maximum = run.level.conditions.map { ArcadeStore.shared.records.trolley.maximum(conditions: $0, assisted: run.assisted) } ?? TrolleyMaximum()
        setAccessibilityLabel(L10n.text("\(player.initials)'s attempt. \(outcome). \(run.level.title). \(rescueSummary(run, maximum: maximum)) \(resultStatus.map { $0 + " " } ?? "")\(c.goals.stars) of 3 stars this run. \(improvement)").trimmingCharacters(in: .whitespaces))
    }

    func drawResultReview() {
        guard let report, let c = celebration else { return }
        let run = report.run
        header(L10n.text("Details"), subtitle: run.level.title)
        drawResultLevelCard(c)
        drawResultCareerCard(c)
        if let score = resultAttemptScore {
            let values = [AttemptScoreText.total(score)] + AttemptScoreText.bonuses(score)
            let columns = values.contains { value in
                let caption = MacInterfaceRenderer.menuText(value)
                let width = font.map { CGFloat($0.width(of: caption, face: .small, scale: 1)) }
                    ?? CGFloat(GamePixelTypography.width(of: caption) + 1) * 2
                return width > 228
            } ? 2 : 4
            let columnWidth = 960 / CGFloat(columns)
            let top = resultCardsY + (columns == 2 ? 120 : 128)
            for (index, value) in values.enumerated() {
                text(value, 80 + CGFloat(index % columns) * columnWidth, top + CGFloat(index / columns) * 24,
                     columnWidth - 12, height: 24,
                     palette: index == 0 ? .green : .blue)
            }
        }
        if let entry = LevelCollections.entry(attemptID: run.id) {
            let saved = LevelCollections.isFavourite(entry, profileID: run.profileID)
            button(saved ? L10n.text("Remove favourite") : L10n.text("Add favourite"), CGRect(x: 996, y: resultCardsY + 120, width: 44, height: 44), selected: saved, icon: .favourite) { [weak self] in
                LevelCollections.toggle(entry, profileID: run.profileID, owner: self?.window)
                self?.needsDisplay = true
            }
        }
        resultActionRow([
            ResultAction(title: L10n.text("Records")) { [weak self] in self?.page(.records) },
            ResultAction(title: L10n.text("Run details")) { [weak self] in self?.page(.details) },
            ResultAction(title: L10n.text("Hot Seat")) { [weak self] in self?.openSession() },
            ResultAction(title: L10n.text("Worldwide")) { [weak self] in self?.openWorldwideBoard() }
        ], y: 334)
        let board = drawResultLevelLeaderboard(run)
        pageFooter()
        setAccessibilityLabel([L10n.text("Details"), run.level.title, board].filter { !$0.isEmpty }.joined(separator: ". "))
    }
    private var resultCardsY: CGFloat { 154 }
    /// One worldwide ranking for this level, with every tied leader named. Returns its spoken summary.
    private func drawResultLevelLeaderboard(_ run: ArcadeRun) -> String {
        guard let conditions = run.level.conditions else { return "" }
        let service = HostedRankings.shared, y: CGFloat = 416
        if service.levelConditions != conditions {
            service.onLevelChange = { [weak self] in self?.needsDisplay = true }
            service.refreshLevel(conditions: conditions)
        }
        let category = service.levelCategory
        GameStyle.fill(CGRect(x: 80, y: y, width: 960, height: Self.resultLeaderboardHeight), GameStyle.accent.withAlphaComponent(0.065))
        button("‹", CGRect(x: 92, y: y + 8, width: 52, height: 36), enabled: !service.levelBusy) {
            service.refreshLevel(conditions: conditions, category: category.next(-1))
        }
        text(L10n.text("LEVEL LEADERBOARD") + "  " + category.title.uppercased(), 156, y + 14, 808,
             alignment: .center, height: 24, palette: .green)
        button("›", CGRect(x: 976, y: y + 8, width: 52, height: 36), enabled: !service.levelBusy) {
            service.refreshLevel(conditions: conditions, category: category.next())
        }
        let leaders = HostedLeaderboardText.leaders(service.levelBoard, category: category)
        if let leaders { text(leaders, 96, y + 54, 928, height: 24, palette: .green) }
        let rows = service.levelBoard?.entries.prefix(3).map { HostedLeaderboardText.row($0, category: category) } ?? []
        for (index, row) in rows.enumerated() { text(row, 96, y + 88 + CGFloat(index * 26), 928, height: 24) }
        if rows.isEmpty { text(service.levelStatus, 96, y + 88, 928, height: 24, alpha: 0.8) }
        return ([L10n.text("Level leaderboard, \(category.title).")] + (leaders.map { [$0 + "."] } ?? [])
            + rows.map { $0 + "." } + (rows.isEmpty && !service.levelStatus.isEmpty ? [service.levelStatus] : [])).joined(separator: " ") + " "
    }
    private func drawResultLevelCard(_ c: TrolleyCelebration) {
        let rect = CGRect(x: 80, y: resultCardsY, width: 466, height: 116)
        GameStyle.fill(rect, GameStyle.accent.withAlphaComponent(0.065))
        text(L10n.text("THIS LEVEL"), 96, resultCardsY + 11, 418, height: 22, alpha: 0.85, palette: .green)
        text(c.recordMessage, 96, resultCardsY + 38, 418, height: 24)
        let newGoals = c.levelAwards.filter { $0 != .firstClear }
        let names = newGoals.first.map { $0.title.capitalized + (newGoals.count > 1 ? " (+\(newGoals.count - 1))" : "") } ?? ""
        let awardRect = CGRect(x: 96, y: resultCardsY + 71, width: 418, height: 32)
        if let award = newGoals.first {
            achievementLink(L10n.text("NEW: \(names) >"), in: awardRect, title: award.title, detail: award.detail) { [weak self] in
                self?.showResultAchievement(newGoals.map { ($0.title, $0.detail) })
            }
        } else {
            link(L10n.text("Level goals and bests >"), awardRect, alignment: .left) { [weak self] in self?.page(.goals) }
        }
    }
    private func drawResultCareerCard(_ c: TrolleyCelebration) {
        GameStyle.fill(CGRect(x: 566, y: resultCardsY, width: 474, height: 116), GameStyle.gold.withAlphaComponent(0.09))
        link("\(report?.run.assisted == true ? L10n.text("REWIND CAREER") : L10n.text("CAREER"))  \(c.career.stars) STARS" + (c.addedStars > 0 ? "  (+\(c.addedStars))" : "") + " >",
             CGRect(x: 582, y: resultCardsY + 7, width: 442, height: 30), alignment: .left, palette: .green) { [weak self] in self?.page(.career) }
        if let awards = report?.trolley?.attempt.achievements, !awards.isEmpty {
            link(L10n.text("\(awards.count) new awards >"), CGRect(x: 582, y: resultCardsY + 43, width: 442, height: 28), alignment: .left) { [weak self] in self?.showNewAwards() }
        } else if let award = c.newAwards.first?.award {
            resultCareerAwardLink(award, in: CGRect(x: 582, y: resultCardsY + 43, width: 442, height: 28))
        } else {
            link(L10n.text("Awards >"), CGRect(x: 582, y: resultCardsY + 43, width: 442, height: 28), alignment: .left) { [weak self] in self?.page(.awards) }
        }
        if !savedEarnedRewards.isEmpty {
            let resources = savedEarnedRewards.filter(\.isConsumable)
            let featured = resources.first(where: { $0.title.contains("BONUS SKILL") }) ?? resources.first
            let label = featured.map { reward in
                reward.title + (resources.count > 1 ? " (+\(resources.count - 1))" : "") + " >"
            } ?? L10n.text("Rewards earned (\(savedEarnedRewards.count)) >")
            achievementLink(label, in: CGRect(x: 582, y: resultCardsY + 80, width: 442, height: 28),
                title: L10n.text("Rewards earned"), detail: savedEarnedRewards.map { $0.title + ". " + $0.reason }.joined(separator: "\n")) { [weak self] in self?.showEarnedRewards() }
        }
    }
    var resultBalanceText: String {
        perkCounters.map(\.label).joined(separator: "   ")
    }
    private func resultCareerAwardLink(_ award: TrolleyAchievement, in rect: CGRect) {
        let detail = ResultAwards.explanation(for: award)
        achievementLink(award.title + " >", in: rect, title: award.title, detail: detail) { [weak self] in
            self?.showResultAchievement([(award.title, detail)])
        }
    }
    private func precisionRewardText(_ c: TrolleyCelebration) -> String {
        guard let report, ArcadeStore.shared.storageError == nil,
              ArcadeStore.shared.records.trolley.attempts.contains(where: { $0.id == report.run.id }) else { return "" }
        var rewards: [String] = []
        if c.precisionRewards.superzoomUses > 0 { rewards.append("+\(c.precisionRewards.superzoomUses) SUPERZOOM") }
        if report.earnedLevelSkip { rewards.append("+1 SKIP") }
        if report.earnedExtraSkill { rewards.append(L10n.text("RARE: +1 BONUS SKILL")) }
        return rewards.joined(separator: "   ")
    }
    func drawLevelGoals() {
        header(L10n.text("Level goals"), subtitle: level?.title); tabs()
        guard let report, let c = celebration else {
            text(L10n.text("Finish a level to see each goal and your progress."), 80, 270, 960); pageFooter(); return
        }
        text(L10n.text("\(c.goals.stars)/3 this run   -   \(c.bestStars)/3 personal best"), 80, 210, 960)
        let previous = report.previousBest
        let run = report.run
        let fullRescueProgress = c.goals.fullSaved.map { target in
            let progress = L10n.text("Save \(target). \(max(0, target - run.saved)) more to go.")
            return c.goals.fullRescueEvidenceLabel.map { $0 + ". " + progress } ?? progress
        } ?? L10n.text("No established target for this level yet.")
        var rows: [(String, String, Bool)] = [
            (L10n.text("Target met"), L10n.text("Rescue \(run.level.required) and clear the level. Saved \(run.saved)."), run.qualifies),
            (L10n.text("Extra rescue"), L10n.text("Save \(c.goals.extraSaved). \(max(0, c.goals.extraSaved - run.saved)) more to go."), c.goals.stars >= 2),
            (L10n.text("Three-star rescue"), fullRescueProgress, c.goals.stars == 3),
            (L10n.text("One more home"), previous.map { L10n.text("Previous best \($0.saved). This run \(run.saved).") } ?? L10n.text("This run sets your first rescue record."), previous.map { run.saved > $0.saved } ?? false),
            (L10n.text("Less is more"), previous.map { L10n.text("Match \($0.saved) rescued with fewer than \($0.skillCount) skills.") } ?? L10n.text("Set a first record, then improve its skill count."), report.newSkillBest),
            (L10n.text("One trick"), L10n.text("Clear with one skill type. This run used \(run.skills.count)."), run.qualifies && run.skills.count == 1),
            (L10n.text("Everyone home"), L10n.text("Rescue all \(run.population) lemmings. Saved \(run.saved)."), run.savedAll),
            (L10n.text("Hands off"), run.skillCount == 0 && run.qualifies ? L10n.text("Cleared without assigning a skill.") : L10n.text("No hands-off clear this run. This goal may not be possible here."), run.qualifies && run.skillCount == 0)
        ]
        if !run.savedAll && c.goals.fullSaved != run.population { rows.removeAll { $0.0 == L10n.text("Everyone home") } }
        let handsOffKnown = ArcadeStore.shared.records.trolley.attempts.contains {
            $0.run.level.boardID == run.level.boardID && $0.run.qualifies && $0.run.skillCount == 0
        }
        if !handsOffKnown { rows.removeAll { $0.0 == L10n.text("Hands off") } }
        for (index, row) in rows.enumerated() {
            let y = CGFloat(252 + index * 44)
            drawStar(at: CGPoint(x: 82, y: y + 3), earned: row.2)
            let matches: [String: ArcadeLevelAchievement] = ["Target met": .firstClear, "One more home": .betterRescue,
                L10n.text("Less is more"): .fewerSkills, "One trick": .oneSkill, "Everyone home": .allHome, "Hands off": .noSkills]
            let isNew = matches[row.0].map { report.earned.contains($0) } ?? false
            text(row.0 + (isNew ? " - NEW AWARD" : row.2 ? " - MET" : ""), 130, y, 860, height: 24)
            text(row.1, 130, y + 23, 860, height: 22, alpha: 0.7)
        }
        pageFooter()
        setAccessibilityLabel("This level. " + rows.map { $0.0 + ": " + ($0.2 ? L10n.text("Met. ") : L10n.text("Not met. ")) + $0.1 }.joined(separator: " "))
    }
    func drawCareerProgress() {
        header(L10n.text("Career progress"), subtitle: L10n.text("Across all recorded levels")); tabs()
        let history = ArcadeStore.shared.records.trolley
        let score = celebration?.career ?? TrolleyCareerScore(profileID: player.id, attempts: history.attempts, assisted: assisted)
        let deltas = celebration?.awards ?? TrolleyAchievement.allCases.filter(\.isOffered).map { award in
            let progress = award.progress(attempts: history.attempts, profileID: player.id)
            return TrolleyAwardDelta(award: award, before: progress, after: progress, isNew: false)
        }
        text(L10n.text("\(score.stars) stars   \(score.clearedLevels) cleared   \(score.threeStarLevels) three-star levels"), 80, 212, assisted ? 960 : 640)
        if !assisted { drawSkipBalance(ArcadeStore.shared.records.levelSkips(profileID: player.id)) }
        text(L10n.text("Superzoom \(PrecisionZoomController.shared.remainingSuperzoom(profileID: player.id))"), 80, 238, 380, height: 22)
        let extra = ArcadeStore.shared.records.extraSkills(profileID: player.id)
        achievementLink(L10n.text("RARE: Bonus skills \(extra.available) · \(10 - extra.threeStarLevelsToNext)/10 >"),
            in: CGRect(x: 480, y: 234, width: 560, height: 30),
            title: L10n.text("Bonus skills"), detail: L10n.text("Earn one Bonus skill per ten distinct three-star levels without rewind, undo or bonus skills. Spend one per attempt on an existing level skill. Bonus runs keep separate records and earn no rewards.")) { [weak self] in
                self?.showResultAchievement([(L10n.text("Bonus skills"), L10n.text("Earn one Bonus skill per ten distinct three-star levels without rewind, undo or bonus skills. Spend one per attempt on an existing level skill. Bonus runs keep separate records and earn no rewards."))])
            }
        let milestones = deltas.filter { $0.after.goal > 1 }
        let pages = max(1, (milestones.count + 3) / 4)
        for (index, delta) in milestones.dropFirst((careerPage % pages) * 4).prefix(4).enumerated() {
            let y = CGFloat(272 + index * 77)
            link(delta.award.title + " >", CGRect(x: 80, y: y, width: 650, height: 30), alignment: .left) { [weak self] in self?.showAchievement(delta.award) }
            text(delta.status, 766, y + 7, 274, alignment: .right, height: 24)
            text(delta.after.earned ? delta.award.detail : delta.next, 80, y + 33, 960, height: 24, alpha: 0.75)
            progressBar(value: delta.after.value, goal: delta.after.goal, in: CGRect(x: 80, y: y + 61, width: 960, height: 5), earned: delta.after.earned)
        }
        link(L10n.text("More \(careerPage % pages + 1)/\(pages) >"), CGRect(x: 786, y: 574, width: 254, height: 34)) { [weak self] in self?.careerPage += 1; self?.needsDisplay = true }
        link(L10n.text("Career leaderboard >"), CGRect(x: 80, y: 574, width: 590, height: 34), alignment: .left) { [weak self] in self?.page(.records, scope: .career) }
        pageFooter()
        let skipDetails: String = {
            guard !assisted else { return "" }
            let skips = ArcadeStore.shared.records.levelSkips(profileID: player.id)
            return L10n.text("\(skips.available) level skips. \(skips.threeStarLevelsToNext) more three-star levels for the next. ")
        }()
        let milestoneDetails = milestones.map { "\($0.award.title): \($0.status). \($0.next)" }.joined(separator: " ")
        setAccessibilityLabel(L10n.text("Career progress. \(score.stars) stars, plus \(celebration?.addedStars ?? 0) this run. \(score.clearedLevels) distinct levels cleared. \(score.threeStarLevels) three-star levels. \(skipDetails)\(milestoneDetails)"))
    }
    /// Skips to spend, then filled and outlined pips for three-star levels toward the next one.
    private func drawSkipBalance(_ skips: LevelSkipBalance) {
        text(L10n.text("SKIPS \(skips.available)"), 740, 212, 180, alignment: .right, palette: .green)
        let done = LevelSkipBalance.threeStarLevelsPerSkip - skips.threeStarLevelsToNext
        for index in 0..<LevelSkipBalance.threeStarLevelsPerSkip {
            let pip = CGRect(x: 940 + CGFloat(index) * 34, y: 216, width: 20, height: 20)
            if index < done { GameStyle.fill(pip, GameStyle.gold) }
            else {
                GameStyle.gold.setStroke()
                let outline = NSBezierPath(rect: pip.insetBy(dx: 1, dy: 1)); outline.lineWidth = 2; outline.stroke()
            }
        }
    }
    /// Leaderboards pick who in the first row and what in the second. Both rows are tabs.
    func leaderboardTabs() {
        title(L10n.text("Community"), x: 96, y: 32, width: 928, height: 36)
        text(SavedLemmingsCounter.worldwideText(worldwideSaved), 96, 69, 928, alignment: .center, height: 22)
        let gameCenter = GameCenterScores.shared.available
        let scopes: [(String, Bool, () -> Void)] = [
            (L10n.text("World"), boardScope == .worldwide && !usesGameCenter, { [weak self] in self?.openWorldwideBoard() }),
        ] + (gameCenter ? [(L10n.text("Game Center"), boardScope == .worldwide && usesGameCenter, { [weak self] in
                guard let self else { return }; self.usesGameCenter = true; self.openGameCenterBoard() })] : [])
          + [(L10n.text("This Mac"), boardScope == .career, { [weak self] in
                self?.boardScope = .career; self?.usesGameCenter = false; self?.needsDisplay = true })]
        let gap: CGFloat = 16
        var width = (992 - gap * CGFloat(scopes.count - 1)) / CGFloat(scopes.count)
        for (index, scope) in scopes.enumerated() {
            button(scope.0, CGRect(x: 64 + CGFloat(index) * (width + gap), y: 96, width: width, height: 44), selected: scope.1, action: scope.2)
        }
        let categories = HostedCategory.worldwide
        width = (992 - gap * CGFloat(categories.count - 1)) / CGFloat(categories.count)
        for (index, category) in categories.enumerated() {
            button(category.title, CGRect(x: 64 + CGFloat(index) * (width + gap), y: 152, width: width, height: 40),
                   selected: hostedCategory == category) { [weak self] in
                guard let self else { return }
                hostedCategory = category; hostedPage = 0
                if usesGameCenter, let config = GameCenterScores.shared.configuration {
                    let id = [HostedCategory.stars: config.starsID, .clears: config.clearsID, .perfect: config.perfectID][category] ?? config.starsID
                    GameCenterScores.shared.refresh(profileID: player.id, boardID: id, history: ArcadeStore.shared.records.trolley)
                }
                refreshHostedBoard(); needsDisplay = true
            }
        }
    }
    func drawCareerBoard() {
        leaderboardTabs()
        let history = ArcadeStore.shared.records.trolley
        let attempts = history.attempts.map { a in a.assessed(using: history.maximum(conditions: a.run.level.conditions!, assisted: a.run.assisted)) }
        func value(_ score: TrolleyCareerScore) -> Int {
            switch hostedCategory { case .clears: score.clearedLevels; case .perfect: score.threeStarLevels; default: score.stars }
        }
        let rows = TrolleyCareerScore.rank(attempts: attempts, assisted: false).sorted {
            value($0) != value($1) ? value($0) > value($1) : $0.stars > $1.stars
        }
        text(L10n.text("RANK"), 80, 214, 90)
        text(L10n.text("PLAYER"), 174, 214, 500)
        text(hostedCategory.title, 690, 214, 350, alignment: .right)
        var rank = 0, previous: Int?
        for (index, score) in rows.prefix(7).enumerated() {
            if value(score) != previous { rank = index + 1; previous = value(score) }
            let y = CGFloat(254 + index * 47)
            let row = CGRect(x: 80, y: y - 5, width: 960, height: 44)
            GameStyle.fill(row, score.profileID == player.id ? GameStyle.gold.withAlphaComponent(0.12) : .clear)
            let owner = ArcadeStore.shared.records.profile(score.profileID)
            rowText("\(rank)", x: 96, width: 60, row: row)
            drawPortrait(owner?.portrait ?? 0, in: CGRect(x: 174, y: y - 2, width: 32, height: 39))
            rowText(owner?.initials ?? L10n.text("LEM"), x: 222, width: 252, row: row, palette: .green)
            rowText("\(value(score))", x: 690, width: 350, row: row, alignment: .right)
        }
        if rows.isEmpty { text(L10n.text("No scores"), 80, 300, 960, alignment: .center) }
        pageFooter()
        let summary = rows.enumerated().map { L10n.text("Rank \($0.offset + 1), \(ArcadeStore.shared.records.profile($0.element.profileID)?.initials ?? L10n.text("LEM")), \(value($0.element)).") }.joined(separator: " ")
        setAccessibilityLabel(L10n.text("Leaderboards. This Mac. \(hostedCategory.title). \(summary)"))
    }
}
#endif

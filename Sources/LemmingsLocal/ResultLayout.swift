#if os(macOS)
import AppKit
import LemmingsAppCore
import NxlvKit

@MainActor extension ArcadeView {
    struct ResultAction {
        let title: String
        var primary = false
        var enabled = true
        let action: () -> Void
    }

    func resultActionFrames(count: Int, y: CGFloat, height: CGFloat = 48) -> [CGRect] {
        guard count > 0 else { return [] }
        let gap: CGFloat = 16
        let width = (992 - gap * CGFloat(count - 1)) / CGFloat(count)
        return (0..<count).map { index in
            let left = (64 + CGFloat(index) * (width + gap)).rounded()
            let right = (64 + CGFloat(index) * (width + gap) + width).rounded()
            return CGRect(x: left, y: y, width: right - left, height: height)
        }
    }

    func resultActionRow(_ actions: [ResultAction], y: CGFloat, links: Bool = false) {
        let frames = resultActionFrames(count: actions.count, y: y, height: links ? 36 : 48)
        for (action, frame) in zip(actions, frames) {
            if links {
                GameStyle.fill(frame, GameStyle.accent.withAlphaComponent(0.045))
                link(action.title, frame, alpha: 0.8, action: action.action)
            } else {
                button(action.title, frame, primary: action.primary, enabled: action.enabled, action: action.action)
            }
        }
    }

    var resultIdentity: String {
        "\(player.initials)'s attempt - " + (report?.run.level.title ?? "")
            + (report?.run.assisted == true ? L10n.text(" - Rewinds used") : "")
            + (report?.run.usedBonusSkill == true ? L10n.text(" - Bonus skill used") : "")
    }
    var resultIdentityHeight: CGFloat { achievementTextHeight(resultIdentity, width: 960) }
    var resultSummaryOffset: CGFloat { max(0, resultIdentityHeight - 36) }
    var resultBaseActionsY: CGFloat {
        360 + resultSummaryOffset + (resultStatus == nil ? 0 : 38)
    }
    var resultProgressFrame: CGRect? {
        guard let resultProgress else { return nil }
        let width: CGFloat = 960
        // Keep a dated marker and an unavailable marker in the same space. A network
        // response must not move a button that already has keyboard or pointer focus.
        let height = max(168, resultProgress.height(width: width, arrangement: .columns))
        return CGRect(x: 80, y: resultBaseActionsY - 68, width: width, height: height)
    }
    var resultActionsY: CGFloat {
        resultProgressFrame.map { $0.maxY + 64 } ?? resultBaseActionsY
    }
    static let resultLeaderboardHeight: CGFloat = 168
    var pageContentHeight: CGFloat {
        switch mode {
        case .result: return resultActionsY + 100
        case .earnedRewards: return earnedRewardsFooterY + 86
        case .achievement: return achievementFooterY + 86
        default: return 720
        }
    }

    func resultActions(y: CGFloat) {
        let back = ResultAction(title: resultMenuTitle ?? L10n.text("Back")) { [weak self] in self?.back() }
        let showBack = !cleared || resultMenuTitle != continueTitle
        let retry = ResultAction(title: nextSessionPlayer == nil ? L10n.text("Retry") : L10n.text("Retry as \(player.initials)")) { [weak self] in self?.onRetry?() }
        let primary = ResultAction(title: primaryResultTitle, primary: true) { [weak self] in self?.performDefaultResultAction() }
        let skip = ResultAction(title: skipTitle, enabled: canSpendSkip) { [weak self] in self?.skipLevel() }
        var review: [ResultAction] = []
        if let onReplay {
            review.append(ResultAction(title: L10n.text("Replay")) { onReplay(false) })
        }
        if !savedEarnedRewards.isEmpty {
            review.append(ResultAction(title: L10n.text("Rewards earned (\(savedEarnedRewards.count)) >")) { [weak self] in self?.showEarnedRewards() })
        }
        review.append(ResultAction(title: L10n.text("Details")) { [weak self] in self?.page(.resultReview) })
        let side = cleared ? nil : resultSideAction.map { ResultAction(title: $0.0, action: $0.1) }
        if !cleared, onLater != nil {
            let later = ResultAction(title: L10n.text("Try later")) { [weak self] in self?.onLater?() }
            if nextSessionPlayer != nil { review.append(retry) }
            if offersSkip { review.append(later) }
            resultActionRow(review, y: y - 52, links: true)
            let hints = ResultAction(title: L10n.text("Hints")) { [weak self] in self?.onHints?() }
            var actions = [back, hints, offersSkip ? skip : later]
            if let side { actions.append(side) }
            resultActionRow(actions + [primary], y: y)
            return
        }
        resultActionRow(review, y: y - 52, links: true)
        if let next = nextSessionPlayer {
            let canHandOver = ArcadeStore.shared.profilesAreWritable && ArcadeStore.shared.storageError == nil
            let nextRetry = ResultAction(title: L10n.text("Retry as \(next.initials)"), primary: !cleared, enabled: canHandOver) { [weak self] in self?.retryAsNextProfile() }
            if cleared {
                let owner = handsOverAfterClear ?? player
                let forward = ResultAction(title: "\(continueTitle): \(owner.initials)", primary: true,
                    enabled: handsOverAfterClear == nil || canHandOver) { [weak self] in self?.continueAsNextProfile() }
                resultActionRow((showBack ? [back] : []) + [retry, nextRetry, forward], y: y)
            } else {
                var actions = [back, retry]
                if offersSkip { actions.append(skip) }
                if let side { actions.append(side) }
                resultActionRow(actions + [nextRetry], y: y)
            }
        } else {
            var actions = showBack ? [back] : []
            if cleared { actions.append(retry) }
            if offersSkip { actions.append(skip) }
            if let side { actions.append(side) }
            actions.append(primary)
            resultActionRow(actions, y: y)
        }
    }
}
#endif

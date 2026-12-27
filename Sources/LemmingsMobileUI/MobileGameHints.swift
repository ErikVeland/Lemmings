#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit
import GameController

actor MobileTeachingLoader {
    static let shared = MobileTeachingLoader()
    private var catalogue: (LevelHintCatalogue, String)?
    private var results: [String: (LevelHintDeck, VerifiedSolution?)] = [:]
    func load(initial: ClassicDOSSimulation?, title: String, skills: [String], chronicles: Bool = false) -> (LevelHintDeck, VerifiedSolution?) {
        let fingerprint = initial.map { TrolleyCapture.classicFingerprint($0) }
            ?? [title, skills.joined(separator: ","), chronicles ? "chronicles" : "practice"].joined(separator: "|")
        if let cached = results[fingerprint] { return cached }
        if catalogue == nil { catalogue = LevelHintCatalogue.load() }
        let deck = catalogue.flatMap { $0.0.level(for: fingerprint, engine: $0.1)?.deck }
            ?? .practice(title: title, skills: skills, chronicles: chronicles)
        let solution = initial.flatMap { VerifiedSolution.load(initial: $0, from: Bundle.main.resourceURL) }
        if results.count > 32 { results.removeAll() }
        results[fingerprint] = (deck, solution)
        return (deck, solution)
    }
}

extension MobileGameViewController {
    private var neoLesson: LevelHintDeck.Stage? {
        guard !session.isReadOnly, let lesson = (session as? NeoLemmixMobileSession)?.lesson else { return nil }
        #if os(tvOS)
        let television = true
        let input = NeoLemmixLesson.Input.remote
        #else
        let television = false
        let input = NeoLemmixLesson.Input.touch
        #endif
        if gameSettings.classic.controllerEnabled, GCController.current?.extendedGamepad != nil {
            return lesson.stage(for: NeoLemmixLessonArt.controller(gameSettings.classic,
                device: inputAdapter.controllerDevice, television: television))
        }
        return lesson.stage(for: input)
    }

    func showGuidedIntroduction() {
        guard let lesson = neoLesson else { resumePlay(); return }
        let page = NeoLemmixLessonArt.guidedPage(lesson,
            textScale: UIFontMetrics(forTextStyle: .body).scaledValue(for: 1, compatibleWith: traitCollection),
            increasedContrast: traitCollection.accessibilityContrast == .high)
        showOverlay(title: page.title, actions: [
            (page.footer[0].title, { [weak self] in self?.resumePlay() }),
            (page.footer[1].title, { [weak self] in self?.leaveToLibrary() })
        ], customPage: page)
    }

    func showHints(stage: Int = 0, returningTo caller: (() -> Void)? = nil) {
        guard !isForumDaily else { return }
        guard !session.isReadOnly else { pausePlay(showControls: true); return }
        let returnToCaller = caller ?? overlayReturnAction()
        pauseForPlanning()
        showCustomOverlay(title: L10n.text("Hints"), details: [L10n.text("Loading...")], actions: [(L10n.text("BACK"), returnToCaller)])
        let request = UUID(); hintRequestID = request
        let initial = (session as? ClassicMobileSession)?.initialSimulation
        let title = summary.title, skills = session.snapshot.skills.filter { $0.count != 0 }.map(\.name)
        Task { [weak self] in
            let (deck, solution) = await MobileTeachingLoader.shared.load(initial: initial, title: title, skills: skills,
                chronicles: self?.session is Lemmings3MobileSession)
            guard let self, self.hintRequestID == request, self.paused else { return }
            let help = self.neoLesson.map { deck.addingLesson($0) } ?? deck
            self.presentHints(deck: help, solution: solution, stage: stage, returningTo: returnToCaller)
        }
    }

    private func presentHints(deck: LevelHintDeck, solution: VerifiedSolution?, stage: Int, returningTo caller: @escaping () -> Void) {
        let index = min(max(0, stage), deck.stages.count - 1)
        let hint = deck.presentation(at: index)
        let currentStage = deck.stages[index]
        let map: CGImage?
        if !currentStage.moves.isEmpty, let frame = (session as? ClassicMobileSession)?.hintMapFrame(),
           let source = MobileBitmapRenderer.image(frame) {
            map = GameHintMapArt.image(source, stage: currentStage)
        } else {
            map = nil
        }
        var actions: [(String, () -> Void)] = []
        if index > 0 { actions.append((L10n.text("PREVIOUS"), { [weak self] in self?.showHints(stage: index - 1, returningTo: caller) })) }
        if index + 1 < deck.stages.count { actions.append((deck.checked ? L10n.text("NEXT HINT") : L10n.text("Next coaching"), { [weak self] in self?.showHints(stage: index + 1, returningTo: caller) })) }
        if let solution {
            actions.append((L10n.text("WATCH SOLUTION"), { [weak self] in
                if self?.hasSolutionPair == true { self?.selectSolutionMode(.solution); return }
                self?.confirmSolution(solution, stage: index, title: L10n.text("Watch solution?"),
                                      confirm: L10n.text("WATCH"), ghostOnly: false)
            }))
            // The ghost replays the verified solution behind the live lemmings without leaving the attempt.
            if session is ClassicMobileSession {
                actions.append((L10n.text("GHOST SOLUTION"), { [weak self] in
                    if self?.hasSolutionPair == true { self?.showGhostSolution(); return }
                    self?.confirmSolution(solution, stage: index, title: L10n.text("Show ghost solution?"),
                                          confirm: L10n.text("SHOW"), ghostOnly: true)
                }))
            }
        }
        actions.append((L10n.text("BACK"), caller))
        showCustomOverlay(title: hint.title,
                          details: [hint.section] + hint.body.components(separatedBy: "\n").filter { !$0.isEmpty },
                          reading: true, headings: [0], previewImage: map, actions: actions)
    }

    /// Both reveals keep the spoiler confirmation, with Cancel returning to the same hint.
    private func confirmSolution(_ solution: VerifiedSolution, stage: Int, title: String, confirm: String, ghostOnly: Bool) {
        let returnToHint = overlayReturnAction()
        showCustomOverlay(title: title,
            details: [L10n.text("Shows a full winning route.")],
            reading: true, actions: [
            (L10n.text("CANCEL"), returnToHint),
            (confirm, { [weak self] in
                guard let data = try? JSONEncoder().encode(solution.replay) else { return }
                self?.showReplay(document: data, solution: true, ghostOnly: ghostOnly)
            })])
    }
}
#endif

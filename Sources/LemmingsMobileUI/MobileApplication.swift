#if os(iOS) || os(tvOS) || os(visionOS)
import Foundation
import LemmingsMobileCore
import NxlvKit
import UIKit
#if DEBUG && os(iOS) && targetEnvironment(simulator)
import notify
#endif

/**
 * Selects the app's content and player-data boundary.
 */
public enum LemmingsMobileConfiguration: Equatable, Sendable {
    case preservation
    case ultimateLemmix

    public static var current: Self {
        Bundle.main.object(forInfoDictionaryKey: "UltimateLemmixStore") as? Bool == true
            ? .ultimateLemmix : .preservation
    }
}

public enum LemmingsMobileApplication {
    #if os(visionOS)
    @MainActor public static func makeSpatialRootViewController(
        makePlayfield: @escaping (MobileSpatialGame) -> UIViewController
    ) -> UIViewController {
        let startup = MobileStartupViewController(configuration: .current)
        startup.makeSpatialPlayfield = makePlayfield
        return startup
    }
    #endif

    #if os(iOS) || os(visionOS)
    @MainActor public static func openDeskClock(in root: UIViewController?) {
        if let startup = root as? MobileStartupViewController {
            startup.openDeskClock()
            return
        }
        guard let library = root as? MobileLibraryViewController else { return }
        library.loadViewIfNeeded()
        library.presentDeskClock(reason: .widget)
    }
    #endif
    #if os(tvOS)
    @MainActor public static func makeReplayViewController(content: MobileLevelContent, document: Data) throws -> UIViewController {
        guard let replay = try content.session.makeReplaySession(document: document), replay.isReadOnly else {
            throw MobileSessionError.invalidCheckpoint
        }
        let checkpoints = MobileCheckpointStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let controller = MobileGameViewController(summary: content.summary, session: replay, checkpointStore: checkpoints, restoredCheckpoint: nil)
        controller.modalPresentationStyle = .fullScreen
        return controller
    }
    #endif
    @MainActor public static func makeRootViewController(configuration: LemmingsMobileConfiguration = .current) -> UIViewController {
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--verify-offline-fan-catalogue") {
            Task.detached { await OfflineFanCatalogueCheck.run() }
            return UIViewController()
        }
#endif
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-l3-direction-picker")
            || ProcessInfo.processInfo.arguments.contains("--ui-test-accessible-targeting")
            || ProcessInfo.processInfo.arguments.contains("--ui-test-accessible-assignment") {
            return MobileInteractionUITestHarness.make()
        }
#endif
        return MobileStartupViewController(configuration: configuration)
    }
}

#if DEBUG
@MainActor private enum MobileInteractionUITestHarness {
    static func make() -> UIViewController {
        do {
            let width = 128
            let height = 64
            var attributes = [UInt16](repeating: 0x1000, count: width * height)
            for y in 48..<height {
                for x in 0..<width { attributes[y * width + x] = 0x20 }
            }
            let runtime = try Lemmings3Runtime(configuration: .init(
                width: width,
                height: height,
                attributes: attributes,
                entrance: .init(x: 20, y: 40),
                exits: [.init(x: 110, y: 46)],
                total: 1,
                releaseInterval: 20,
                releaseDelay: 1_000,
                pickups: [.init(id: 0, tool: .bricks, x: 20, y: 48)],
                extras: [.init(x: 20, y: 48, direction: 1)]
            ))
            let renderer: Lemmings3MobileRenderer = { current, _ in
                var rgba = [UInt8](repeating: 0, count: width * height * 4)
                for y in 48..<height {
                    for x in 0..<width {
                        let offset = (y * width + x) * 4
                        rgba[offset] = 56
                        rgba[offset + 1] = 112
                        rgba[offset + 2] = 56
                        rgba[offset + 3] = 255
                    }
                }
                for lemming in current.lemmings where lemming.active {
                    for y in max(0, lemming.y - 5)..<min(height, lemming.y) {
                        for x in max(0, lemming.x - 2)..<min(width, lemming.x + 3) {
                            let offset = (y * width + x) * 4
                            rgba[offset] = 236
                            rgba[offset + 1] = 242
                            rgba[offset + 2] = 198
                            rgba[offset + 3] = 255
                        }
                    }
                }
                return try MobilePixelFrame(width: width, height: height, rgba: Data(rgba))
            }
            let session = Lemmings3MobileSession(
                runtime: runtime,
                engineFingerprint: "ios-direction-picker-test",
                levelIdentifier: "ios-test/l3-direction",
                levelIndex: 0,
                levelFingerprint: "ios-test/l3-direction-level",
                directionPickerFrames: try directionFrames(),
                renderer: renderer
            )
            session.tick()
            let control = requireUseControl()
            guard let candidate = session.targetCandidates(for: control).first(where: { $0.assignment == .eligible }) else {
                preconditionFailure(L10n.text("The synthetic Lemmings 3 level must include an eligible tool holder."))
            }
            let selection = MobileTargetSelection(id: candidate.id, point: candidate.point, state: candidate.assignment)
            let summary = MobileLevelSummary(index: 0, rank: L10n.text("UI TEST"), number: 1, title: L10n.text("L3 direction"))
            let checkpoint = MobileCheckpointStore(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("L3DirectionPicker-\(UUID().uuidString).json"))
            let game = MobileGameViewController(summary: summary, session: session,
                checkpointStore: checkpoint, restoredCheckpoint: nil)
            return MobileInteractionTestHostController(
                game: game,
                selection: selection,
                control: control,
                opensDirectionPicker: ProcessInfo.processInfo.arguments.contains("--ui-test-l3-direction-picker"),
                checksAccessibleTargeting: ProcessInfo.processInfo.arguments.contains("--ui-test-accessible-targeting")
                    || ProcessInfo.processInfo.arguments.contains("--ui-test-accessible-assignment"),
                assignsAccessibly: ProcessInfo.processInfo.arguments.contains("--ui-test-accessible-assignment")
            )
        } catch {
            preconditionFailure(L10n.text("Could not build the Lemmings 3 direction-picker test level: \(error)"))
        }
    }

    private static func requireUseControl() -> Int {
        guard let index = Lemmings3Runtime.Action.allCases.firstIndex(of: .use) else {
            preconditionFailure(L10n.text("Lemmings 3 must define its native Use control."))
        }
        return index
    }

    private static func directionFrames() throws -> [MobilePixelFrame] {
        try (0..<8).map { frameIndex in
            guard let direction = Lemmings3Runtime.Direction.allCases.first(where: {
                MobileDirectionPickerLayout.frameIndex(for: $0) == frameIndex
            }) else { throw MobileSessionError.invalidFrame }
            return try directionFrame(for: direction)
        }
    }

    private static func directionFrame(for direction: Lemmings3Runtime.Direction) throws -> MobilePixelFrame {
        let width = 16
        let height = 16
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        func setPixel(_ x: Int, _ y: Int) {
            guard (0..<width).contains(x), (0..<height).contains(y) else { return }
            let offset = (y * width + x) * 4
            rgba[offset] = 76
            rgba[offset + 1] = 232
            rgba[offset + 2] = 84
            rgba[offset + 3] = 255
        }
        let tipX = 8 + direction.dx * 6
        let tipY = 8 + direction.dy * 6
        for step in 0...6 {
            setPixel(8 + direction.dx * step, 8 + direction.dy * step)
        }
        let wingX = -direction.dy
        let wingY = direction.dx
        for offset in -2...2 {
            setPixel(tipX - direction.dx * 3 + wingX * offset,
                     tipY - direction.dy * 3 + wingY * offset)
        }
        return try MobilePixelFrame(width: width, height: height, rgba: Data(rgba))
    }
}

@MainActor private final class MobileInteractionTestHostController: UIViewController {
    private let game: MobileGameViewController
    private let selection: MobileTargetSelection
    private let control: Int
    private let opensDirectionPicker: Bool
    private let checksAccessibleTargeting: Bool
    private let assignsAccessibly: Bool
    private var presentedPicker = false
    private var activationObserver: NSObjectProtocol?

    init(game: MobileGameViewController, selection: MobileTargetSelection, control: Int,
         opensDirectionPicker: Bool, checksAccessibleTargeting: Bool, assignsAccessibly: Bool) {
        self.game = game
        self.selection = selection
        self.control = control
        self.opensDirectionPicker = opensDirectionPicker
        self.checksAccessibleTargeting = checksAccessibleTargeting
        self.assignsAccessibly = assignsAccessibly
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(game)
        game.view.frame = view.bounds
        view.addSubview(game.view)
        game.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        game.view.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !presentedPicker else { return }
        guard game.view.window?.windowScene?.activationState == .foregroundActive else {
            guard activationObserver == nil else { return }
            activationObserver = NotificationCenter.default.addObserver(
                forName: UIScene.didActivateNotification,
                object: game.view.window?.windowScene,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.startHarness() }
            }
            return
        }
        startHarness()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
    }

    private func startHarness() {
        guard !presentedPicker else { return }
        presentedPicker = true
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        #if os(iOS)
        if #available(iOS 27.1, *) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Wait for Duo to report the cutout before the test selects a target.
                let deadline = ContinuousClock.now + .seconds(1)
                while MobileSystemRegions.read(in: game.view).isEmpty && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(20))
                }
                guard game.view.window?.windowScene?.activationState == .foregroundActive else { return }
                game.view.setNeedsLayout()
                game.view.layoutIfNeeded()
                runInteraction()
            }
            return
        }
        #endif
        runInteraction()
    }

    private func runInteraction() {
        game.applyLifecycle(.becameActive)
        game.resumePlay()
        if opensDirectionPicker {
            #if os(iOS) && targetEnvironment(simulator)
            // The Duo simulator can rotate the device without rotating the scene.
            if let name = ProcessInfo.processInfo.environment["LEMMINGS_TEST_LANDSCAPE"] {
                var token: Int32 = 0
                notify_register_dispatch(name, &token, .main) { [weak self] token in
                    notify_cancel(token)
                    MainActor.assumeIsolated {
                        self?.view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                    }
                }
            }
            #endif
            _ = game.beginL3ToolDirectionSelection(control: control, target: selection.id, selection: selection)
        } else {
            game.performCommand(.skill(control))
            if checksAccessibleTargeting {
                let nextName = L10n.text("Next eligible lemming")
                guard let next = game.playfieldView.accessibilityCustomActions?.first(where: { $0.name == nextName }),
                      next.actionHandler?(next) == true, game.highlightedTarget?.id == selection.id else {
                    preconditionFailure("The Next action did not select the tool holder.")
                }
                let skillName = SkillVocabulary.title("Use")
                let assignName = L10n.text("Assign \(skillName)")
                guard let assign = game.playfieldView.accessibilityCustomActions?.first(where: { $0.name == assignName }) else {
                    preconditionFailure("The playfield does not expose the assignment action.")
                }
                if assignsAccessibly {
                    precondition(assign.actionHandler?(assign) == true && game.isChoosingToolDirection,
                        "The assignment action did not open the direction picker.")
                }
            }
        }
    }
}
#endif
#endif

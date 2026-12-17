#if os(visionOS)
import Foundation
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

@MainActor public final class MobileSpatialGame {
    public enum PointerTool: String, CaseIterable { case fan, aim, machine }

    public static var placeOnTableTitle: String { L10n.text("Place on Table") }

    private weak var controller: MobileGameViewController?
    private let mountID: UUID

    init(_ controller: MobileGameViewController, mountID: UUID) {
        self.controller = controller
        self.mountID = mountID
    }

    /// A renderer reports this only after its terrain and a scene update exist.
    public func terrainDidMount() {
        controller?.spatialTerrainDidMount(mountID)
    }

    private var currentController: MobileGameViewController? {
        guard let controller, controller.matchesSpatialMount(mountID) else { return nil }
        return controller
    }

    public var content: MobileLevelContent? {
        currentController.map { .init(summary: $0.summary, session: $0.session) }
    }

    public var revision: Int { currentController?.spatialRevision ?? 0 }
    public var canControl: Bool { currentController?.acceptsSpatialInput == true }
    public var isRunning: Bool { currentController?.spatialRunning == true }
    public var speed: GameplaySpeed { currentController?.inputSpeed ?? GameplaySpeed() }
    public var selectedSkill: Int? { currentController?.selectedControl }
    public var isChoosingToolDirection: Bool { currentController?.isChoosingToolDirection == true }
    public var isMounted: Bool { currentController?.hasMountedSpatialPlayfield == true }
    public var cameraPoint: MobilePoint? { currentController?.spatialCameraPoint }

    public func handle(_ action: MobileHUDAction) {
        guard canControl else { return }
        currentController?.handle(action)
    }

    public func pause() {
        guard canControl else { return }
        currentController?.pauseForPlanning(preservingCountdown: true)
    }

    public func retry() {
        guard canControl else { return }
        currentController?.showRestartLevel()
    }

    public func centre(at point: MobilePoint) {
        guard canControl else { return }
        currentController?.spatialCentre(at: point)
    }

    public func target(_ id: Int) -> Bool { currentController?.spatialTarget(id) ?? false }

    public func use(_ direction: Lemmings3Runtime.Direction) -> Bool {
        guard canControl, let controller = currentController, controller.isChoosingToolDirection else { return false }
        controller.completeL3ToolDirection(direction)
        return !controller.isChoosingToolDirection
    }

    public func releasePointer() { currentController?.spatialReleasePointer() }

    public func move(_ tool: PointerTool, to point: MobilePoint, held: Bool) {
        currentController?.spatialTool(tool, at: point, held: held)
    }
}
#endif

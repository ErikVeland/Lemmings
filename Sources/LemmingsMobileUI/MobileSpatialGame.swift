#if os(visionOS)
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

@MainActor public final class MobileSpatialGame {
    public enum PointerTool: String, CaseIterable { case fan, aim, machine }

    public static var placeOnTableTitle: String { L10n.text("Place on Table") }

    private weak var controller: MobileGameViewController?

    init(_ controller: MobileGameViewController) {
        self.controller = controller
    }

    public var content: MobileLevelContent? {
        controller.map { .init(summary: $0.summary, session: $0.session) }
    }

    public var revision: Int { controller?.spatialRevision ?? 0 }
    public var canControl: Bool { controller?.acceptsSpatialInput == true }
    public var isRunning: Bool { controller?.spatialRunning == true }
    public var speed: GameplaySpeed { controller?.inputSpeed ?? GameplaySpeed() }
    public var selectedSkill: Int? { controller?.selectedControl }
    public var isChoosingToolDirection: Bool { controller?.isChoosingToolDirection == true }
    public var isMounted: Bool { controller?.hasMountedSpatialPlayfield == true }
    public var cameraPoint: MobilePoint? { controller?.spatialCameraPoint }

    public func handle(_ action: MobileHUDAction) {
        guard canControl else { return }
        controller?.handle(action)
    }

    public func pause() {
        guard canControl else { return }
        controller?.pauseForPlanning(preservingCountdown: true)
    }

    public func retry() {
        guard canControl else { return }
        controller?.showRestartLevel()
    }

    public func centre(at point: MobilePoint) {
        guard canControl else { return }
        controller?.spatialCentre(at: point)
    }

    public func target(_ id: Int) -> Bool { controller?.spatialTarget(id) ?? false }

    public func use(_ direction: Lemmings3Runtime.Direction) -> Bool {
        guard canControl, let controller, controller.isChoosingToolDirection else { return false }
        controller.completeL3ToolDirection(direction)
        return !controller.isChoosingToolDirection
    }

    public func releasePointer() { controller?.spatialReleasePointer() }

    public func move(_ tool: PointerTool, to point: MobilePoint, held: Bool) {
        controller?.spatialTool(tool, at: point, held: held)
    }
}
#endif

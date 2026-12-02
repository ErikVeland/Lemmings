import Foundation
import LemmingsMobileCore
import NxlvKit
import Observation

@MainActor
@Observable
final class DioramaPlay {
    private struct SavedRun: Codable {
        let levelKey: String
        let fingerprint: String
        let checkpoint: Data
    }

    private static let saveName = "clay-cut-checkpoint"
    private let storage: MobileStorage
    private(set) var session: (any MobileGameSession)?
    private(set) var snapshot: MobileGameSnapshot?
    private(set) var revision = 0
    private(set) var runID = UUID()
    private(set) var paused = true
    private(set) var selectedSkill: Int?
    private(set) var selectedActor: Int?
    private(set) var choices: [Int] = []
    private(set) var lastAssignment: Int?
    private(set) var lastAssignmentTick: Int?
    private(set) var rejection: String?
    private(set) var soundCues: [PositionedSoundCue] = []
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    var scale: Float = 1
    var yaw: Float = 0
    var tabletop = false
    var message: String?
    var sound = ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted"

    var canResume: Bool { storage.load(SavedRun.self, name: Self.saveName) != nil }

    init(storage: MobileStorage = .standard(profile: "_vision-clay-cut")) {
        self.storage = storage
    }

    func start() {
        if session == nil { retry() }
    }

    func retry() {
        do { activate(try MobileDioramaWorkshop.open(index: 0).session) }
        catch { message = error.localizedDescription }
    }

    private func activate(_ freshSession: any MobileGameSession) {
        session = freshSession
        runID = UUID()
        paused = true
        selectedSkill = nil
        selectedActor = nil
        lastAssignment = nil
        lastAssignmentTick = nil
        rejection = nil
        choices = []
        refresh()
    }

    func save() {
        guard let session else { return }
        do {
            let run = SavedRun(levelKey: session.levelIdentifier, fingerprint: session.levelFingerprint,
                               checkpoint: try session.checkpointPayload())
            try storage.save(run, name: Self.saveName)
            message = L10n.text("Saved.")
        } catch { message = error.localizedDescription }
    }

    @discardableResult
    func resume() -> Bool {
        guard let run = storage.load(SavedRun.self, name: Self.saveName) else { return false }
        do {
            let restored = try MobileDioramaWorkshop.open(index: 0).session
            guard restored.levelIdentifier == run.levelKey, restored.levelFingerprint == run.fingerprint else {
                throw MobileSessionError.changedLevel
            }
            try restored.restoreCheckpointPayload(run.checkpoint)
            activate(restored)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            var prior = clock.now
            var accumulated = 0.0
            while !Task.isCancelled {
                do { try await clock.sleep(for: .milliseconds(8)) } catch { break }
                guard let self else { break }
                let now = clock.now
                let elapsed = prior.duration(to: now).components
                prior = now
                guard !paused, let session else { accumulated = 0; continue }
                let interval = 1 / session.ticksPerSecond
                accumulated += min(0.25, Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
                while accumulated >= interval, !paused {
                    tick()
                    accumulated -= interval
                }
            }
        }
    }

    func tick() {
        guard !paused, let session, !session.isSimulationComplete else { return }
        session.tick()
        if session.isSimulationComplete { paused = true }
        refresh()
    }

    func togglePlay() {
        guard let session, !session.isSimulationComplete else { return }
        if !paused {
            pause()
        } else {
            paused = false
            choices = []
            selectedActor = nil
            session.resumeFromCurrentTick()
        }
    }

    func pause() {
        paused = true
    }

    func step(forward: Bool) {
        guard let session else { return }
        paused = true
        choices = []
        selectedActor = nil
        lastAssignment = nil
        lastAssignmentTick = nil
        if forward { _ = session.stepForward() }
        else { _ = session.stepBackward() }
        refresh()
    }

    func rewind() {
        guard let session else { return }
        pause()
        choices = []
        selectedActor = nil
        lastAssignment = nil
        lastAssignmentTick = nil
        _ = session.rewind(seconds: 1)
        refresh()
    }

    func changeReleaseRate(by amount: Int) {
        guard session?.adjustReleaseRate(by: amount) == true else { return }
        refresh()
    }

    func chooseSkill(_ index: Int) {
        guard let snapshot, snapshot.skills.indices.contains(index), snapshot.skills[index].hasSupply else { return }
        selectedSkill = selectedSkill == index ? nil : index
        rejection = nil
        selectedActor = nil
        choices = []
        revision += 1
    }

    var candidates: [MobileTargetCandidate] {
        guard let selectedSkill else { return [] }
        return session?.targetCandidates(for: selectedSkill) ?? []
    }

    private var visibleCandidates: [MobileTargetCandidate] {
        guard let session else { return [] }
        let area = DioramaSection(width: Int(session.levelSize.width), height: Int(session.levelSize.height), index: 0)
        return candidates.filter {
            $0.point.x >= Double(area.x) && $0.point.x < Double(area.x + area.width)
                && $0.point.y >= Double(area.y - 30) && $0.point.y < Double(area.y + area.height)
        }
    }

    func inspectTargets() {
        paused = true
        choices = visibleCandidates.sorted {
            ($0.point.x, $0.point.y, $0.id) < ($1.point.x, $1.point.y, $1.id)
        }.map(\.id)
        selectedActor = choices.first
        revision += 1
    }

    func hit(_ id: Int) {
        guard selectedSkill != nil else { return }
        guard let target = candidates.first(where: { $0.id == id }) else { return }
        let nearby = visibleCandidates.filter {
            abs($0.point.x - target.point.x) < 13 && abs($0.point.y - target.point.y) < 13
        }.sorted { ($0.point.x, $0.id) < ($1.point.x, $1.id) }
        if nearby.count > 1 {
            paused = true
            choices = nearby.map(\.id)
            selectedActor = id
            revision += 1
        } else { assign(id) }
    }

    func focus(_ id: Int) {
        selectedActor = id
        revision += 1
    }

    func assign(_ id: Int) {
        guard let session, let control = selectedSkill else { return }
        guard session.assign(control: control, to: id) else {
            rejection = session.assignmentRejection(control: control, to: id) ?? L10n.text("Skill unavailable.")
            return
        }
        let assignmentState = session.snapshot
        lastAssignment = id
        lastAssignmentTick = assignmentState.tick
        if !assignmentState.skills[control].hasSupply { selectedSkill = nil }
        rejection = nil
        choices = []
        selectedActor = nil
        refresh()
    }

    func describeRoute() -> String {
        guard let session, let map = session.dioramaTerrain else { return "" }
        let area = DioramaSection(width: map.width, height: map.height, index: 0)
        let markers = session.dioramaProps.filter {
            $0.bounds.x + $0.bounds.width >= Double(area.x) &&
                $0.bounds.x < Double(area.x + area.width) &&
                $0.bounds.y + $0.bounds.height >= Double(area.y) &&
                $0.bounds.y < Double(area.y + area.height)
        }
        var notes: [String] = []
        for marker in markers.sorted(by: { $0.bounds.x < $1.bounds.x }) {
            let place = (marker.bounds.x - Double(area.x)) / Double(area.width)
            let horizontal = place < 0.33 ? L10n.text("left") : place > 0.66 ? L10n.text("right") : L10n.text("centre")
            let vertical = marker.bounds.y - Double(area.y) < Double(area.height) / 2 ? L10n.text("upper") : L10n.text("lower")
            notes.append("\(marker.kind.rawValue.capitalized), \(vertical) \(horizontal).")
        }
        let actor = session.dioramaActors.first(where: { $0.id == selectedActor })
        if let actor {
            let x = Int(actor.foot.x), y = Int(actor.foot.y)
            func solid(_ x: Int, _ y: Int) -> Bool {
                x >= 0 && x < map.width && y >= 0 && y < map.height && map.solid[y * map.width + x] != 0
            }
            if solid(x, y) || solid(x, y + 1) {
                let direction = actor.direction < 0 ? -1 : 1
                for distance in 1...36 {
                    let ahead = x + distance * direction
                    if solid(ahead, y - 3) {
                        notes.append(L10n.text("Lemming \(actor.id + 1) is \(distance) steps from a wall."))
                        break
                    }
                    if !(0...3).contains(where: { solid(ahead, y + $0) }) {
                        notes.append(L10n.text("Lemming \(actor.id + 1) is \(distance) steps from a drop."))
                        break
                    }
                }
            }
        }
        return notes.isEmpty ? L10n.text("No landmarks in this section.") : notes.joined(separator: " ")
    }

    private func refresh() {
        snapshot = session?.snapshot
        soundCues = session?.drainSoundCues() ?? []
        revision += 1
    }
}

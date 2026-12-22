import CoreGraphics
import AVFoundation
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import Observation
import LemmingsMobileCore
import LemmingsMobileUI
import NxlvKit

@MainActor
@Observable
final class DioramaPlay {
    #if ULTIMATE_LEMMIX_VISION
    static let isLemmix = true
    static let title = "Ultimate Lemmix"
    private static let storeArtwork = GameArtworkStoreBuild.identifier
    #else
    static let isLemmix = false
    static let title = "Lemmings Dioramas"
    #endif

    typealias PointerTool = MobileSpatialGame.PointerTool

    struct SavedRun: Codable {
        let libraryID: String
        let index: Int
        let levelKey: String
        let fingerprint: String
        let checkpoint: Data
        let section: Int?
    }

    let storage = MobileStorage.standard(profile: DioramaPlay.isLemmix ? "_lemmix-vision-dioramas" : "_vision-dioramas")
    private(set) var libraries: [DioramaLibrary] = [.workshop]
    private(set) var session: (any MobileGameSession)?
    private(set) var snapshot: MobileGameSnapshot?
    private(set) var neoSkillIcons: [CGImage?] = []
    private(set) var summary: MobileLevelSummary?
    private(set) var activeLibraryID = ""
    private(set) var revision = 0
    private(set) var runID = UUID()
    private(set) var paused = true {
        didSet { updateMusic() }
    }
    private(set) var selectedSkill: Int?
    private(set) var selectedActor: Int?
    private(set) var choices: [Int] = []
    private(set) var directionChoices: [Lemmings3Runtime.Direction] = []
    private(set) var lastAssignment: Int?
    private(set) var lastAssignmentTick: Int?
    private(set) var rejection: String?
    private(set) var pointerTool: PointerTool?
    private(set) var pointer = MobilePoint(x: 0, y: 0)
    private(set) var pointerHeld = false
    private(set) var soundCues: [PositionedSoundCue] = []
    @ObservationIgnored private var soundHistory: [(revision: Int, cues: [PositionedSoundCue])] = []
    private(set) var macHUDArtwork = DioramaPlay.isLemmix ? nil : DioramaHUDArtwork(GameArtworkResources.originalArtwork)
    /// Original Macintosh terrain banks from the same authorized resource tree as the HUD.
    private(set) var macTerrainArtwork: ClassicMacArtwork? = DioramaPlay.isLemmix ? nil : GameArtworkResources.originalArtwork
    private var importedTerrainArtwork: ClassicMacArtwork?
    private var ownedTerrainArtwork: ClassicMacArtwork?
    private var importedHUDArtwork: DioramaHUDArtwork?
    private var ownedHUDArtwork: DioramaHUDArtwork?
    private var ownedLibraries: [DioramaLibrary] = []
    private var ownedContentID: String?
    private var folderLibraries: [DioramaLibrary] = []
    @ObservationIgnored private var music: AVAudioPlayer?
    private(set) var hudMap: CGImage?
    private(set) var gameSpeed = GameplaySpeed()
    @ObservationIgnored private(set) var tickStartedAt: TimeInterval = 0
    @ObservationIgnored private(set) var tickSpeed = 1.0
    @ObservationIgnored private var nukeGesture = NukeClickGesture()
    private var securityScope: URL?
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    var scale: Float = 1
    var yaw: Float = 0
    var tabletop = false
    var section = 0
    var message: String?
    var sound = ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" {
        didSet { updateMusic() }
    }

    let sharedGame: MobileSpatialGame?
    @ObservationIgnored private var sharedRevision = -1
    @ObservationIgnored private var sharedCameraPoint: MobilePoint?
    private(set) var sharedInputEnabled = false
    private(set) var sharedGameClosed = false

    init(sharedGame: MobileSpatialGame? = nil) {
        self.sharedGame = sharedGame
        if let sharedGame, let content = sharedGame.content {
            sound = false
            activate(content, libraryID: "")
        }
    }

    func synchronizeSharedGame() {
        guard let sharedGame else { return }
        if !sharedGame.isMounted, session != nil {
            session = nil
            snapshot = nil
            sharedGameClosed = true
            revision += 1
            return
        }
        if let point = sharedGame.cameraPoint, point != sharedCameraPoint, let session {
            sharedCameraPoint = point
            section = DioramaSection.index(at: point, size: session.levelSize)
        }
        let running = sharedGame.isRunning
        let acceptsInput = sharedGame.canControl
        guard sharedRevision != sharedGame.revision || paused == running || sharedInputEnabled != acceptsInput else { return }
        sharedInputEnabled = acceptsInput
        sharedRevision = sharedGame.revision
        let current = session?.snapshot
        if current?.tick != snapshot?.tick {
            tickStartedAt = ProcessInfo.processInfo.systemUptime
            tickSpeed = sharedGame.speed.multiplier
        }
        if selectedSkill != sharedGame.selectedSkill {
            selectedSkill = sharedGame.selectedSkill
            selectedActor = nil
            choices = []
            directionChoices = []
        }
        if !sharedGame.isChoosingToolDirection { directionChoices = [] }
        if !acceptsInput {
            pointerTool = nil
            pointerHeld = false
            choices = []
            selectedActor = nil
        }
        gameSpeed = sharedGame.speed
        paused = !running
        snapshot = current
        revision += 1
    }

    private func handleShared(_ action: MobileHUDAction) -> Bool {
        guard let sharedGame else { return false }
        sharedGame.handle(action)
        synchronizeSharedGame()
        return true
    }

    var usesLemmixArtwork: Bool {
        Self.isLemmix && (activeLibraryID == DioramaLibrary.workshop.id || macHUDArtwork == nil)
    }

    func refreshOwnedLibraries() {
        guard Self.isLemmix,
              let installation = MobileResourceAccess.library?.installedInstallation(),
              installation.contentID != ownedContentID else { return }
        ownedContentID = installation.contentID
        ownedLibraries = DioramaLibrary.load(folder: installation.resourcesDirectory, storage: storage)
        let artwork = installation.resourcesDirectory.appendingPathComponent("MacArtwork/lemmings", isDirectory: true)
        ownedTerrainArtwork = try? ClassicMacArtwork(directory: artwork)
        ownedHUDArtwork = DioramaHUDArtwork(ownedTerrainArtwork)
        rebuildLibraries()
    }

    private func rebuildLibraries() {
        var ids: Set<String> = []
        libraries = ([DioramaLibrary.workshop] + ownedLibraries + folderLibraries).filter { ids.insert($0.id).inserted }
    }

    var canResume: Bool { storage.load(SavedRun.self, name: "diorama-checkpoint") != nil }

    func restoreLibrary() async {
        refreshOwnedLibraries()
        guard let bookmark = storage.load(Data.self, name: "diorama-import") else { return }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: bookmark, options: [],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            try importFolder(url, saveBookmark: stale)
        } catch { message = error.localizedDescription }
    }

    func importFolder(_ url: URL, saveBookmark: Bool = true) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        let discovered = DioramaLibrary.load(folder: url, storage: storage)
        guard !discovered.isEmpty else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw DioramaLibraryError.noLibraries
        }
        do {
            if saveBookmark {
                try storage.save(url.bookmarkData(options: [], includingResourceValuesForKeys: nil,
                                                  relativeTo: nil), name: "diorama-import")
            }
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        securityScope?.stopAccessingSecurityScopedResource()
        securityScope = scoped ? url : nil
        loadMacHUD(from: url)
        folderLibraries = discovered
        rebuildLibraries()
    }

    func loadMacHUD(from resources: URL) {
        let directory = resources.appendingPathComponent("MacArtwork/lemmings", isDirectory: true)
        let artwork = (try? ClassicMacArtwork(directory: directory))
            ?? (Self.isLemmix ? nil : GameArtworkResources.originalArtwork)
        importedTerrainArtwork = artwork
        importedHUDArtwork = DioramaHUDArtwork(artwork)
        if !Self.isLemmix { macHUDArtwork = importedHUDArtwork; macTerrainArtwork = artwork }
    }

    func open(_ library: DioramaLibrary, index: Int) {
        do {
            let opened = try library.open(index)
            activate(opened.content, libraryID: library.id, skillIcons: opened.loadSkillIcons?() ?? [])
        }
        catch { message = error.localizedDescription }
    }

    private func activate(_ content: MobileLevelContent, libraryID: String, skillIcons: [CGImage?] = []) {
        releasePointer()
        pointerTool = nil
        session = content.session
        neoSkillIcons = skillIcons.map { $0.map(DioramaDock.trimmedSkillIcon) }
        if let terrain = content.session.dioramaTerrain {
            hudMap = (try? MobilePixelFrame(width: terrain.width, height: terrain.height,
                                            rgba: Data(terrain.artwork)))?.dioramaCGImage
        } else { hudMap = nil }
        summary = content.summary
        activeLibraryID = libraryID
        if Self.isLemmix {
            if libraryID == DioramaLibrary.workshop.id { macHUDArtwork = nil; macTerrainArtwork = nil }
            else if ownedLibraries.contains(where: { $0.id == libraryID }) { macHUDArtwork = ownedHUDArtwork; macTerrainArtwork = ownedTerrainArtwork }
            else if sharedGame != nil { macTerrainArtwork = GameArtworkResources.originalArtwork; macHUDArtwork = DioramaHUDArtwork(macTerrainArtwork) }
            else { macHUDArtwork = importedHUDArtwork; macTerrainArtwork = importedTerrainArtwork }
        }
        runID = UUID()
        paused = true
        gameSpeed = GameplaySpeed()
        tickStartedAt = 0
        tickSpeed = 1
        soundHistory.removeAll(keepingCapacity: true)
        nukeGesture.reset()
        selectedSkill = nil
        selectedActor = nil
        lastAssignment = nil
        lastAssignmentTick = nil
        rejection = nil
        choices = []
        directionChoices = []
        section = DioramaSection.index(at: sharedGame?.cameraPoint ?? content.session.entrancePoint,
                                       size: content.session.levelSize)
        pointer = content.session.entrancePoint
        refresh()
        prepareMusic()
    }

    private func prepareMusic() {
        guard Self.isLemmix, sharedGame == nil else { return }
        music?.stop()
        music = nil
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted",
              let bundled = Bundle.main.resourceURL else { return }
        let fallback = bundled.appendingPathComponent("Music/Lix/minim-mobius/meadow-sunrise.mp3")
        let source = usesLemmixArtwork ? fallback : GameResources.file("MacMusic/classic/cancan.m4a") ?? fallback
        music = try? AVAudioPlayer(contentsOf: source)
        music?.numberOfLoops = -1
        music?.volume = 0.44
        updateMusic()
    }

    private func updateMusic() {
        if sound, !paused, snapshot?.isComplete == false { music?.play() }
        else { music?.pause() }
    }

    func retry() {
        if let sharedGame {
            sharedGame.retry()
            synchronizeSharedGame()
            return
        }
        guard let summary, let library = libraries.first(where: { $0.id == activeLibraryID }) else { return }
        open(library, index: summary.index)
    }

    func save() {
        guard sharedGame == nil else { return }
        guard let session else { return }
        do {
            try storage.save(SavedRun(libraryID: activeLibraryID, index: session.levelIndex, levelKey: session.levelIdentifier,
                                     fingerprint: session.levelFingerprint, checkpoint: try session.checkpointPayload(),
                                     section: section),
                             name: "diorama-checkpoint")
            message = L10n.text("Saved.")
        } catch { message = error.localizedDescription }
    }

    func resume() {
        guard let run = storage.load(SavedRun.self, name: "diorama-checkpoint"),
              let library = libraries.first(where: { $0.id == run.libraryID }) else {
            message = L10n.text("Open the folder for this saved level.")
            return
        }
        // Try the saved index first. A moved level can still resolve by its identity.
        let indices = library.levels.map(\.index)
        let ordered = [run.index] + indices.filter { $0 != run.index }
        for index in ordered {
            guard let opened = try? library.open(index),
                  opened.content.session.levelIdentifier == run.levelKey,
                  opened.content.session.levelFingerprint == run.fingerprint else { continue }
            let content = opened.content
            do {
                try content.session.restoreCheckpointPayload(run.checkpoint)
                activate(content, libraryID: library.id, skillIcons: opened.loadSkillIcons?() ?? [])
                if let priorSection = run.section {
                    section = DioramaSection.restoredColumn(from: priorSection, width: Int(content.session.levelSize.width))
                }
                return
            } catch { message = error.localizedDescription; return }
        }
        message = MobileSessionError.changedLevel.localizedDescription
    }

    func startClock() {
        guard sharedGame == nil, clockTask == nil else { return }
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
                accumulated += min(0.25, Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * gameSpeed.target
                while accumulated >= interval, !paused {
                    tick()
                    accumulated -= interval
                }
            }
        }
    }

    func tick() {
        guard sharedGame == nil, !paused, let session, !session.isSimulationComplete else { return }
        session.tick()
        tickStartedAt = ProcessInfo.processInfo.systemUptime
        tickSpeed = gameSpeed.target
        if session.isSimulationComplete { paused = true }
        refresh()
    }

    func togglePlay() {
        if handleShared(.pause) { return }
        guard let session, !session.isSimulationComplete else { return }
        if !paused {
            pause()
        } else {
            paused = false
            choices = []
            directionChoices = []
            selectedActor = nil
            session.resumeFromCurrentTick()
        }
    }

    func pause() {
        if let sharedGame {
            releasePointer()
            sharedGame.pause()
            synchronizeSharedGame()
            return
        }
        releasePointer()
        paused = true
    }

    func selectPointer(_ tool: PointerTool?) {
        releasePointer()
        pointerTool = tool
        if tool != nil {
            selectedSkill = nil
            selectedActor = nil
            choices = []
            directionChoices = []
        }
        revision += 1
    }

    func movePointer(to point: MobilePoint, held: Bool) {
        if let sharedGame {
            guard sharedGame.canControl, let pointerTool else { return }
            pointer = point
            pointerHeld = held
            sharedGame.move(pointerTool, to: point, held: held)
            synchronizeSharedGame()
            return
        }
        guard let tool = pointerTool, let sequel = session as? Lemmings2MobileSession else { return }
        pointer = .init(x: min(sequel.levelSize.width - 1, max(0, point.x)),
                        y: min(sequel.levelSize.height - 1, max(0, point.y)))
        switch tool {
        case .fan: sequel.setFan(at: pointer, active: held)
        case .aim: sequel.setAim(at: pointer, held: held)
        case .machine:
            if !held, pointerHeld { _ = sequel.interact(at: pointer) }
        }
        pointerHeld = held
        refresh()
    }

    func nudgePointer(x: Double, y: Double) {
        movePointer(to: .init(x: pointer.x + x, y: pointer.y + y), held: pointerHeld)
    }

    private func releasePointer() {
        if let sharedGame {
            sharedGame.releasePointer()
            pointerHeld = false
            return
        }
        if let sequel = session as? Lemmings2MobileSession { sequel.releasePointerInput() }
        pointerHeld = false
    }

    func step(forward: Bool) {
        if handleShared(forward ? .step : .stepBackward) { return }
        guard let session else { return }
        paused = true
        directionChoices = []
        choices = []
        selectedActor = nil
        if forward { _ = session.stepForward() }
        else { _ = session.stepBackward() }
        refresh()
    }

    func rewind() {
        if handleShared(.rewind) { return }
        guard let session else { return }
        pause()
        choices = []
        directionChoices = []
        selectedActor = nil
        _ = session.rewind(seconds: 1)
        refresh()
    }

    func changeReleaseRate(by amount: Int) {
        if handleShared(.releaseRate(amount)) { return }
        guard session?.adjustReleaseRate(by: amount) == true else { return }
        refresh()
    }

    func showSection(at point: CGPoint) {
        guard let session else { return }
        let point = MobilePoint(x: point.x, y: point.y)
        section = DioramaSection.index(at: point, size: session.levelSize)
        sharedGame?.centre(at: point)
    }

    func showSection(_ index: Int) {
        guard let session else { return }
        let size = session.levelSize
        section = max(0, min(index, DioramaSection.columns(width: Int(size.width)) - 1))
        let point = MobilePoint(x: Double(section * DioramaSection.horizontalStride),
                                y: sharedGame?.cameraPoint?.y ?? session.entrancePoint.y)
        sharedGame?.centre(at: point)
    }

    func setSpeed(_ rate: Double) {
        if handleShared(.speedTier(rate)) { return }
        gameSpeed.select(rate, at: ProcessInfo.processInfo.systemUptime)
    }

    func toggleSpeed() {
        if handleShared(.speed) { return }
        gameSpeed.tap(at: ProcessInfo.processInfo.systemUptime, absorbRapidClicks: false)
    }

    func changeSpeed(by step: Int) {
        if handleShared(.speedStep(step)) { return }
        gameSpeed.step(step, at: ProcessInfo.processInfo.systemUptime)
    }

    func endRun() {
        if handleShared(.endRun) { return }
        guard let session, let state = snapshot else { return }
        switch nukeGesture.click(canUndo: state.isEndingRun, time: ProcessInfo.processInfo.systemUptime, interval: 0.5) {
        case .none: return
        case .activate: guard session.beginEndRun() else { return }
        case .undo: guard session.undoEndRun() else { return }
        }
        refresh()
    }

    func chooseSkill(_ index: Int) {
        if sharedGame != nil {
            selectPointer(nil)
            _ = handleShared(.skill(index))
            return
        }
        guard let snapshot, snapshot.skills.indices.contains(index), snapshot.skills[index].hasSupply else { return }
        selectPointer(nil)
        selectedSkill = index
        rejection = nil
        selectedActor = nil
        choices = []
        directionChoices = []
        revision += 1
    }

    var candidates: [MobileTargetCandidate] {
        guard let selectedSkill else { return [] }
        return session?.targetCandidates(for: selectedSkill) ?? []
    }

    private var visibleCandidates: [MobileTargetCandidate] {
        guard let session else { return [] }
        let actors = Dictionary(uniqueKeysWithValues: session.dioramaActors.lazy.filter(\.isDioramaTargetable).map { ($0.id, $0) })
        let area = DioramaSection(width: Int(session.levelSize.width), height: Int(session.levelSize.height), index: section)
        return candidates.filter {
            guard let actor = actors[$0.id] else { return false }
            let point = actor.magnoBoots?.contact ?? $0.point
            return point.x >= Double(area.x) && point.x < Double(area.x + area.width)
                && point.y >= Double(area.y - 30) && point.y < Double(area.y + area.height)
        }
    }

    func inspectTargets() {
        guard sharedGame?.canControl != false else { return }
        pause()
        choices = visibleCandidates.sorted {
            ($0.point.x, $0.point.y, $0.id) < ($1.point.x, $1.point.y, $1.id)
        }.map(\.id)
        selectedActor = choices.first
        revision += 1
    }

    func hit(_ id: Int) {
        guard sharedGame?.canControl != false, selectedSkill != nil else { return }
        guard let target = candidates.first(where: { $0.id == id }) else { return }
        let nearby = visibleCandidates.filter {
            abs($0.point.x - target.point.x) < 13 && abs($0.point.y - target.point.y) < 13
        }.sorted { ($0.point.x, $0.id) < ($1.point.x, $1.id) }
        if nearby.count > 1 {
            pause()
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
        if let sharedGame {
            guard sharedGame.canControl, let session else { return }
            let assigned = sharedGame.target(id)
            synchronizeSharedGame()
            if sharedGame.isChoosingToolDirection, let chronicles = session as? Lemmings3MobileSession {
                selectedActor = id
                directionChoices = Lemmings3Runtime.Direction.allCases.filter {
                    chronicles.toolUseRejection(to: id, direction: $0) == nil
                }
            } else if assigned {
                accepted(id)
            }
            return
        }
        guard let session, let control = selectedSkill else { return }
        if let sequel = session as? Lemmings3MobileSession,
           Lemmings3Runtime.Action.allCases[control] == .use {
            let directions = Lemmings3Runtime.Direction.allCases.filter { sequel.toolUseRejection(to: id, direction: $0) == nil }
            if !directions.isEmpty, candidates.contains(where: { $0.id == id && $0.assignment == .eligible }) {
                paused = true
                selectedActor = id
                directionChoices = directions
                revision += 1
                return
            }
        }
        if session.assign(control: control, to: id) { accepted(id) }
        else { rejection = session.assignmentRejection(control: control, to: id) ?? L10n.text("Skill unavailable.") }
    }

    func use(_ direction: Lemmings3Runtime.Direction) {
        if let sharedGame {
            let acceptedDirection = sharedGame.use(direction)
            synchronizeSharedGame()
            if acceptedDirection, let selectedActor { accepted(selectedActor) }
            return
        }
        guard let id = selectedActor, let sequel = session as? Lemmings3MobileSession else { return }
        if sequel.useTool(direction: direction, to: id) { accepted(id) }
        else { rejection = sequel.toolUseRejection(to: id, direction: direction) ?? L10n.text("Tool unavailable.") }
    }

    private func accepted(_ id: Int) {
        lastAssignment = id
        lastAssignmentTick = session?.snapshot.tick
        rejection = nil
        directionChoices = []
        choices = []
        selectedActor = nil
        refresh()
    }

    func describeRoute() -> String {
        guard let session, let map = session.dioramaTerrain else { return "" }
        let area = DioramaSection(width: map.width, height: map.height, index: section)
        let markers = session.dioramaProps(in: area.bounds).filter {
            $0.bounds.x + $0.bounds.width >= Double(area.x) &&
                $0.bounds.x < Double(area.x + area.width) &&
                $0.bounds.y + $0.bounds.height >= Double(area.y) &&
                $0.bounds.y < Double(area.y + area.height)
        }
        var notes: [String] = []
        var describedPads: [MobileRect] = []
        for marker in markers.sorted(by: { $0.bounds.x < $1.bounds.x }) {
            let place = (marker.bounds.x - Double(area.x)) / Double(area.width)
            let horizontal = place < 0.33 ? L10n.text("left") : place > 0.66 ? L10n.text("right") : L10n.text("centre")
            let vertical = marker.bounds.y - Double(area.y) < Double(area.height) / 2 ? L10n.text("upper") : L10n.text("lower")
            let name: String
            switch marker.mechanism?.kind {
            case .trampoline:
                guard !describedPads.contains(marker.contact) else { continue }
                describedPads.append(marker.contact)
                name = L10n.text("Trampoline")
            case .launcher:
                name = marker.mechanism?.phase == .off ? L10n.text("Inactive launcher") : L10n.text("Launcher")
            case .valve:
                name = marker.mechanism?.phase == .powered ? L10n.text("Valve on") : L10n.text("Valve off")
            case nil:
                name = marker.kind.rawValue.capitalized
            }
            notes.append("\(name), \(vertical) \(horizontal).")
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
        let next = session?.snapshot
        if let next, let snapshot, next.tick < snapshot.tick { soundHistory.removeAll(keepingCapacity: true) }
        snapshot = next
        revision += 1
        guard sharedGame == nil else { return }
        soundCues = session?.drainSoundCues() ?? []
        soundCues += session?.drainLemmings2SoundRequests().compactMap(Self.spatialSound) ?? []
        if !soundCues.isEmpty {
            soundHistory.append((revision, soundCues))
            if soundHistory.count > 12 { soundHistory.removeFirst() }
        }
    }

    func soundCues(after seenRevision: Int) -> [PositionedSoundCue] {
        soundHistory.filter { $0.revision > seenRevision }.flatMap(\.cues)
    }

    private static func spatialSound(_ request: Lemmings2SoundRequest) -> PositionedSoundCue? {
        if let effect = request.supplementalEffect { return .init(effect, at: request.point) }
        let effect: ClassicSoundEffect? = switch Lemmings2SoundCue(rawValue: request.sample) {
        case .doorOpen: .doorOpen
        case .assignSkill: .assignSkill
        case .explode: .explode
        case .splat: .splat
        case .drown: .drown
        case .fire: .vaporize
        case .hitSteel: .hitSteel
        case .launched, .rope: .projectileLaunch
        default: nil
        }
        return effect.map { .init($0, at: request.point) }
    }
}

import LemmingsMobileCore
import RealityKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct DioramaApp: App {
    @State private var play = DioramaPlay()

    var body: some SwiftUI.Scene {
        WindowGroup {
            DioramaLibraryView(play: play)
        }
        .defaultSize(width: 900, height: 680)

        WindowGroup(id: "diorama-stand") {
            DioramaView(play: play, onTable: false)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.05, height: 0.76, depth: 0.55, in: .meters)

        ImmersiveSpace(id: "diorama-table") {
            DioramaView(play: play, onTable: true)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}

private struct DioramaLibraryView: View {
    let play: DioramaPlay
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var importing = false
    @State private var restoring = false
    @State private var importingOwnedAssets = false
    @State private var selection: String? = DioramaLibrary.workshop.id
    @State private var search = ""
    @State private var restored = false
    @State private var showStandInLibrary = false
    @State private var mountedRun: UUID?

    var body: some View {
        Group {
            if showStandInLibrary, let title = play.summary?.title {
                VStack(spacing: 0) {
                    HStack {
                        Button("Back to Levels", systemImage: "chevron.backward") {
                            play.pause()
                            showStandInLibrary = false
                        }
                        Spacer()
                        Text(title).font(.headline)
                            .accessibilityIdentifier(mountedRun == play.runID ? "stand-ready" : "stand-loading")
                        Spacer()
                        if supportsMultipleWindows {
                            Button("Open as Volume", systemImage: "cube") { openWindow(id: "diorama-stand") }
                        }
                        Button("Place on Table", systemImage: "viewin.ar") { Task { await place() } }
                            .disabled(play.tabletop)
                        if play.tabletop {
                            Button("Close Table View") { Task { await dismissImmersiveSpace() } }
                        }
                    }
                    .padding()
                    DioramaView(play: play, onTable: false, onTerrainMounted: { mountedRun = $0 })
                        .id(play.runID)
                }
            } else {
                libraryBrowser
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            do { try play.importFolder(result.get()) }
            catch { play.message = error.localizedDescription }
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.folder, .applicationBundle]) { result in
            Task {
                importingOwnedAssets = true
                defer { importingOwnedAssets = false }
                do { try await play.restoreOwnedAssets(result.get()) }
                catch { play.message = error.localizedDescription }
            }
        }
        .task {
            guard !restored else { return }
            restored = true
            play.startClock()
            await play.restoreLibrary()
        }
        .alert("Dioramas", isPresented: Binding(get: { play.message != nil }, set: {
            if !$0 { play.message = nil }
        })) { Button("OK") { play.message = nil } } message: { Text(play.message ?? "") }
    }

    private var libraryBrowser: some View {
        NavigationSplitView {
            List(play.libraries, selection: $selection) { library in
                Text(library.title).tag(library.id)
            }
            .navigationTitle(DioramaPlay.title)
            .toolbar {
                Button("Import Game Folder") { importing = true }
                if DioramaPlay.isLemmix {
                    Button("Restore Original Assets") { restoring = true }
                        .disabled(importingOwnedAssets)
                }
            }
        } detail: {
            if let library = play.libraries.first(where: { $0.id == selection }) {
                List {
                    if let summary = play.summary {
                        Section(summary.title) {
                            Button("Play on Stand", action: openStand)
                            Button("Place on Table") { Task { await place() } }
                            if play.tabletop {
                                Button("Close Table View") {
                                    Task { await dismissImmersiveSpace() }
                                }
                            }
                        }
                    }
                    if play.canResume {
                        Button("Resume Saved Run") {
                            let previousRun = play.runID
                            play.resume()
                            if play.runID != previousRun, !play.tabletop { openStand() }
                        }
                    }
                    Section(library.title) {
                        ForEach(filteredLevels(library), id: \.index) { level in
                            Button {
                                let previousRun = play.runID
                                play.open(library, index: level.index)
                                if !play.tabletop, play.runID != previousRun { openStand() }
                            } label: {
                                HStack {
                                    Text(level.title)
                                    Spacer()
                                    Text(level.locationLabel).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .searchable(text: $search, prompt: "Find a level")
                .navigationTitle(library.title)
            }
        }
    }

    private func filteredLevels(_ library: DioramaLibrary) -> [MobileLevelSummary] {
        guard !search.isEmpty else { return library.levels }
        return library.levels.filter {
            $0.title.localizedStandardContains(search) || $0.locationLabel.localizedStandardContains(search)
        }
    }

    private func openStand() {
        guard play.summary != nil else { return }
        mountedRun = nil
        showStandInLibrary = true
    }

    private func place() async {
        guard !play.tabletop else { return }
        if await openImmersiveSpace(id: "diorama-table") == .opened { play.tabletop = true }
    }
}

private struct DioramaView: View {
    let play: DioramaPlay
    let onTable: Bool
    var onTerrainMounted: ((UUID) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var scene = DioramaScene()
    @State private var room = DioramaRoomRig()
    @State private var updateSubscription: EventSubscription?
    @State private var showControls = false
    @State private var showRoute = false
    @State private var reportedRun: UUID?

    var body: some View {
        RealityView { content, attachments in
            let parent: Entity
            if onTable {
                let anchor = AnchorEntity(.plane(.horizontal, classification: .table, minimumBounds: [0.45, 0.25]))
                content.add(anchor)
                parent = anchor
                let viewer = AnchorEntity(.head, trackingMode: .continuous)
                content.add(viewer)
                scene.console.anchorToView(viewer)
            } else {
                let anchor = Entity()
                content.add(anchor)
                parent = anchor
            }
            parent.addChild(scene.root)
            if onTable { Task { await room.start() } }
            updateSubscription?.cancel()
            updateSubscription = content.subscribe(to: SceneEvents.Update.self) { [weak scene = scene, room] event in
                guard let scene else { return }
                scene.advance(deltaTime: event.deltaTime, syncing: play, onTable: onTable)
                if onTable { room.update(scene: scene, deltaTime: Float(event.deltaTime)) }
            }
            mountConsole(attachments)
            updateScene()
        } update: { _, attachments in
            mountConsole(attachments)
            updateScene()
        } attachments: {
            Attachment(id: "controls") {
                DioramaDock(play: play, showControls: $showControls, showRoute: $showRoute)
            }
            Attachment(id: "control-details") {
                DioramaDock(play: play, detailsOnly: true, showControls: $showControls, showRoute: $showRoute)
            }
        }
        .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            var entity: Entity? = value.entity
            while let candidate = entity {
                if candidate.name.hasPrefix("actor-"), let id = Int(candidate.name.dropFirst(6)) {
                    play.hit(id)
                    return
                }
                entity = candidate.parent
            }
        })
        .simultaneousGesture(DragGesture(minimumDistance: 0).targetedToEntity(scene.toolSurface)
            .onChanged { value in
                let local = value.convert(value.location3D, from: .local, to: scene.field)
                if let point = scene.levelPoint(local) { play.movePointer(to: point, held: true) }
            }
            .onEnded { value in
                let local = value.convert(value.location3D, from: .local, to: scene.field)
                if let point = scene.levelPoint(local) { play.movePointer(to: point, held: false) }
            })
        .onChange(of: phase) { _, phase in
            if phase != .active { play.pause() }
        }
        .onDisappear {
            updateSubscription?.cancel()
            updateSubscription = nil
            room.stop()
            if onTable {
                play.tabletop = false
                play.pause()
            } else if !play.tabletop {
                play.pause()
            }
        }
    }

    private func updateScene() {
        scene.update(play, onTable: onTable, reducedEffects: reduceMotion)
        guard let onTerrainMounted, let mountedRun = scene.mountedTerrainRun, reportedRun != mountedRun else { return }
        Task { @MainActor in
            guard reportedRun != mountedRun else { return }
            reportedRun = mountedRun
            onTerrainMounted(mountedRun)
        }
    }

    private func mountConsole(_ attachments: RealityViewAttachments) {
        if let dock = attachments.entity(for: "controls") {
            let bounds = dock.components[ViewAttachmentComponent.self]?.bounds ?? dock.visualBounds(relativeTo: dock)
            let layout = play.snapshot.map {
                DioramaHUDLayout(skillCount: $0.skills.count, tierCount: play.gameSpeed.availableSteps.count)
            }
            scene.console.mount(dock, bounds: bounds, layout: layout, lemmix: play.usesLemmixArtwork)
        }
        if let details = attachments.entity(for: "control-details"), details.parent !== scene.console.details {
            scene.console.details.addChild(details)
        }
    }
}

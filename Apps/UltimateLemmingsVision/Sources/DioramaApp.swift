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
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var importing = false
    @State private var selection: String? = DioramaLibrary.workshop.id
    @State private var search = ""
    @State private var restored = false

    var body: some View {
        NavigationSplitView {
            List(play.libraries, selection: $selection) { library in
                Text(library.title).tag(library.id)
            }
            .navigationTitle("Dioramas")
            .toolbar { Button("Import Game Folder") { importing = true } }
        } detail: {
            if let library = play.libraries.first(where: { $0.id == selection }) {
                List {
                    if let summary = play.summary {
                        Section(summary.title) {
                            Button("Play on Stand") { openWindow(id: "diorama-stand") }
                            Button("Place on Table") { Task { await place() } }
                            if play.tabletop {
                                Button("Close Table View") {
                                    Task { await dismissImmersiveSpace() }
                                }
                            }
                        }
                    }
                    if play.canResume { Button("Resume Saved Run") { play.resume() } }
                    Section(library.title) {
                        ForEach(filteredLevels(library), id: \.index) { level in
                            Button {
                                play.open(library, index: level.index)
                                if !play.tabletop, play.summary == level { openWindow(id: "diorama-stand") }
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
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            do { try play.importFolder(result.get()) }
            catch { play.message = error.localizedDescription }
        }
        .task {
            guard !restored else { return }
            restored = true
            play.startClock()
            play.restoreLibrary()
        }
        .alert("Dioramas", isPresented: Binding(get: { play.message != nil }, set: {
            if !$0 { play.message = nil }
        })) { Button("OK") { play.message = nil } } message: { Text(play.message ?? "") }
    }

    private func filteredLevels(_ library: DioramaLibrary) -> [MobileLevelSummary] {
        guard !search.isEmpty else { return library.levels }
        return library.levels.filter {
            $0.title.localizedStandardContains(search) || $0.locationLabel.localizedStandardContains(search)
        }
    }

    private func place() async {
        guard !play.tabletop else { return }
        if await openImmersiveSpace(id: "diorama-table") == .opened { play.tabletop = true }
    }
}

private struct DioramaView: View {
    let play: DioramaPlay
    let onTable: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var scene = DioramaScene()
    @State private var room = DioramaRoomRig()
    @State private var updateSubscription: EventSubscription?
    @State private var showControls = false
    @State private var showRoute = false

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
            scene.update(play, onTable: onTable, reducedEffects: reduceMotion)
        } update: { _, attachments in
            mountConsole(attachments)
            scene.update(play, onTable: onTable, reducedEffects: reduceMotion)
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

    private func mountConsole(_ attachments: RealityViewAttachments) {
        if let dock = attachments.entity(for: "controls") {
            let bounds = dock.components[ViewAttachmentComponent.self]?.bounds ?? dock.visualBounds(relativeTo: dock)
            let layout = play.snapshot.map {
                DioramaHUDLayout(skillCount: $0.skills.count, tierCount: play.gameSpeed.availableSteps.count)
            }
            scene.console.mount(dock, bounds: bounds, layout: layout)
        }
        if let details = attachments.entity(for: "control-details"), details.parent !== scene.console.details {
            scene.console.details.addChild(details)
        }
    }
}

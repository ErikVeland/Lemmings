import RealityKit
import SwiftUI

@main
struct ClayCutVisionApp: App {
    @State private var play = DioramaPlay()

    var body: some SwiftUI.Scene {
        WindowGroup {
            ClayCutHome(play: play)
        }
        .windowResizability(.contentSize)

        WindowGroup(id: "clay-cut-stand") {
            DioramaView(play: play, onTable: false)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.04, height: 0.76, depth: 0.58, in: .meters)

        ImmersiveSpace(id: "clay-cut-table") {
            DioramaView(play: play, onTable: true)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}

private struct ClayCutHome: View {
    let play: DioramaPlay
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var opening = false

    var body: some View {
        VStack(spacing: 14) {
            DioramaLabel("The Clay Cut", scale: 4, primary: true)
                .accessibilityAddTraits(.isHeader)
            Button {
                Task { await showStand() }
            } label: {
                DioramaLabel("Play on Stand", primary: true).frame(width: 240)
            }
            .buttonStyle(DioramaStoneStyle(selected: true))
            .keyboardShortcut(.defaultAction)

            if play.tabletop {
                Button {
                    Task { await dismissImmersiveSpace() }
                } label: { DioramaLabel("Close Table View").frame(width: 240) }
                    .buttonStyle(DioramaStoneStyle(selected: false))
            } else {
                Button {
                    Task { await placeOnTable() }
                } label: { DioramaLabel("Place on Table").frame(width: 240) }
                    .buttonStyle(DioramaStoneStyle(selected: false))
            }

            if play.canResume {
                Button {
                    guard play.resume(), !play.tabletop else { return }
                    Task { await showStand() }
                } label: { DioramaLabel("Resume Saved Run").frame(width: 240) }
                    .buttonStyle(DioramaStoneStyle(selected: false))
            }
            if let message = play.message {
                Text(message).font(.callout)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .padding(34)
        .disabled(opening)
        .task {
            play.start()
            play.startClock()
        }
    }

    private func showStand() async {
        guard !opening else { return }
        opening = true
        defer { opening = false }
        play.start()
        if play.tabletop { await dismissImmersiveSpace() }
        openWindow(id: "clay-cut-stand")
    }

    private func placeOnTable() async {
        guard !opening, !play.tabletop else { return }
        opening = true
        defer { opening = false }
        play.start()
        switch await openImmersiveSpace(id: "clay-cut-table") {
        case .opened:
            play.tabletop = true
            dismissWindow(id: "clay-cut-stand")
        case .error:
            play.message = "Could not open the table view."
        case .userCancelled:
            break
        @unknown default:
            break
        }
    }
}

private struct DioramaView: View {
    let play: DioramaPlay
    let onTable: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var scene = DioramaScene()
    @State private var updateSubscription: EventSubscription?

    var body: some View {
        RealityView { content, attachments in
            let parent: Entity
            if onTable {
                parent = AnchorEntity(.plane(.horizontal, classification: .table, minimumBounds: [0.55, 0.24]))
            } else {
                parent = Entity()
            }
            content.add(parent)
            parent.addChild(scene.root)
            updateSubscription?.cancel()
            updateSubscription = content.subscribe(to: SceneEvents.Update.self) { [weak scene = scene] event in
                scene?.advance(deltaTime: event.deltaTime)
            }
            if let dock = attachments.entity(for: "controls") {
                dock.position = onTable ? [0, 0.057, 0.23] : [0, -0.255, 0.19]
                scene.root.addChild(dock)
            }
            scene.update(play, onTable: onTable, reducedEffects: reduceMotion)
        } update: { _, _ in
            scene.update(play, onTable: onTable, reducedEffects: reduceMotion)
        } attachments: {
            Attachment(id: "controls") { DioramaDock(play: play) }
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
        .onChange(of: phase) { _, phase in
            if phase != .active { play.pause() }
        }
        .onDisappear {
            updateSubscription?.cancel()
            updateSubscription = nil
            if onTable {
                play.tabletop = false
                play.pause()
            } else if !play.tabletop {
                play.pause()
            }
        }
    }
}

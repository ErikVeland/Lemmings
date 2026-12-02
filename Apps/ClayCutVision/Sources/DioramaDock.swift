import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import SwiftUI

struct DioramaDock: View {
    let play: DioramaPlay
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showControls = false
    @State private var showRoute = false

    var body: some View {
        if let state = play.snapshot, let session = play.session {
            VStack(spacing: 7) {
                HStack(spacing: 18) {
                    DioramaLabel("The Clay Cut", scale: 2, primary: true)
                        .accessibilityAddTraits(.isHeader)
                    DioramaLabel("Saved \(state.saved) / \(state.required)")
                    DioramaLabel("Released \(state.released) / \(state.total)")
                    if let seconds = state.remainingSeconds {
                        DioramaLabel(Duration.seconds(max(0, seconds)).formatted(.time(pattern: .minuteSecond)))
                            .accessibilityLabel("Time remaining")
                            .accessibilityValue("\(seconds) seconds")
                    }
                }
                if state.isComplete {
                    HStack {
                        DioramaLabel(state.didWin ? "Rescue complete" : "Rescue incomplete", primary: state.didWin)
                        textButton("Retry", action: play.retry)
                    }
                } else {
                    skills(state, session: session)
                    navigation(session)
                }
                if !play.choices.isEmpty { candidates }
                if let rejection = play.rejection { Text(rejection).font(.callout) }
                if showRoute { Text(play.describeRoute()).font(.callout).frame(maxWidth: 420) }
                if showControls { settings }
                if let message = play.message {
                    Button(message) { play.message = nil }
                        .buttonStyle(.plain)
                        .font(.callout)
                        .accessibilityHint("Dismiss")
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 15))
            .fixedSize(horizontal: true, vertical: true)
            .foregroundStyle(.white)
            .accessibilityElement(children: .contain)
            .onChange(of: play.rejection) { _, reason in
                if let reason, voiceOver { AccessibilityNotification.Announcement(reason).post() }
            }
            .onChange(of: play.lastAssignmentTick) { _, tick in
                if tick != nil, let id = play.lastAssignment, voiceOver {
                    AccessibilityNotification.Announcement(L10n.text("Assigned to lemming \(id + 1).")).post()
                }
            }
        }
    }

    @ViewBuilder
    private func skills(_ state: MobileGameSnapshot, session: any MobileGameSession) -> some View {
        if let index = ClassicSkill.allCases.firstIndex(of: .digger), state.skills.indices.contains(index) {
            let skill = state.skills[index]
            Button { play.chooseSkill(index) } label: {
                HStack(spacing: 7) {
                    if let icon = session.skillCursorFrame(control: index)?.dioramaCGImage {
                        Image(decorative: icon, scale: 1).resizable()
                            .interpolation(.none).scaledToFit().frame(width: 25, height: 25)
                    }
                    DioramaLabel(skill.name)
                    DioramaLabel("\(skill.count)", primary: skill.hasSupply)
                }
            }
            .buttonStyle(DioramaStoneStyle(selected: play.selectedSkill == index))
            .disabled(!skill.hasSupply)
            .keyboardShortcut("d", modifiers: [])
            .accessibilityValue("\(skill.count) remaining")
            .accessibilityAddTraits(play.selectedSkill == index ? .isSelected : [])
        }
    }

    private func navigation(_ session: any MobileGameSession) -> some View {
        HStack(spacing: 6) {
            glyph(play.paused ? .play : .pause, play.paused ? "Play" : "Pause", action: play.togglePlay)
                .keyboardShortcut(.space, modifiers: [])
            glyph(.rewind, "Rewind", action: play.rewind)
                .disabled(!session.supportsRewind)
            glyph(.stepBackward, "Step Back") { play.step(forward: false) }
                .disabled(!session.supportsRewind)
                .keyboardShortcut(.leftArrow, modifiers: [])
            glyph(.stepForward, "Step Forward") { play.step(forward: true) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            textButton("Targets", selected: !play.choices.isEmpty, action: play.inspectTargets)
                .disabled(play.selectedSkill == nil)
                .keyboardShortcut("t", modifiers: [])
            textButton("Route", selected: showRoute) {
                play.pause()
                showRoute.toggle()
            }
            glyph(.settings, "Options") { showControls.toggle() }
        }
    }

    private var candidates: some View {
        VStack(spacing: 4) {
            if let id = play.selectedActor,
               let candidate = play.candidates.first(where: { $0.id == id }) {
                HStack(spacing: 7) {
                    textButton("Previous") { cycle(-1) }
                        .disabled(play.choices.count < 2)
                    VStack(spacing: 3) {
                        if let source = play.session?.spriteHighlight(for: id)?.frame.dioramaCGImage {
                            Image(decorative: source, scale: 1).resizable().interpolation(.none)
                                .scaledToFit().frame(width: 36, height: 36)
                        }
                        DioramaLabel("Lemming \(id + 1)", primary: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(candidateDescription(candidate))
                    textButton("Next") { cycle(1) }
                        .disabled(play.choices.count < 2)
                    textButton("Assign", selected: candidate.assignment == .eligible) { play.assign(id) }
                        .disabled(candidate.assignment != .eligible)
                }
            } else {
                DioramaLabel("No lemmings in view.")
            }
        }
    }

    private var settings: some View {
        HStack(spacing: 6) {
            if play.snapshot?.releaseRate != nil {
                textButton("Release -", scale: 1) { play.changeReleaseRate(by: -1) }
                textButton("Release +", scale: 1) { play.changeReleaseRate(by: 1) }
            }
            textButton("Smaller", scale: 1) { play.scale = max(0.55, play.scale - 0.1) }
            textButton("Larger", scale: 1) { play.scale = min(play.tabletop ? 1.5 : 1.12, play.scale + 0.1) }
            Menu {
                Button("Turn Left") { play.yaw += .pi / 12 }
                Button("Turn Right") { play.yaw -= .pi / 12 }
                Button("Face Front") { play.yaw = 0 }
            } label: {
                DioramaLabel("Angle", scale: 1)
            }
            .buttonStyle(DioramaStoneStyle(selected: false))
            textButton(play.sound ? "Mute" : "Sound On", scale: 1) { play.sound.toggle() }
            textButton("Save", scale: 1, action: play.save)
            textButton("Retry", scale: 1, action: play.retry)
        }
    }

    private func textButton(_ title: String, selected: Bool = false, scale: CGFloat = 2,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) { DioramaLabel(title, scale: scale, primary: selected) }
            .buttonStyle(DioramaStoneStyle(selected: selected))
            .accessibilityLabel(title)
    }

    private func glyph(_ glyph: PanelGlyphArt, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if let image = glyph.cgImage(scale: 2) {
                Image(decorative: image, scale: 2).interpolation(.none)
                    .resizable().scaledToFit().frame(width: 32, height: 27)
            } else { DioramaLabel(title) }
        }
        .buttonStyle(DioramaStoneStyle(selected: false))
        .accessibilityLabel(title)
    }

    private func cycle(_ delta: Int) {
        guard !play.choices.isEmpty else { return }
        let current = play.selectedActor.flatMap { play.choices.firstIndex(of: $0) } ?? 0
        play.focus(play.choices[(current + delta + play.choices.count) % play.choices.count])
    }

    private func candidateDescription(_ candidate: MobileTargetCandidate) -> String {
        let position = L10n.text("Column \(Int(candidate.point.x)), height \(Int(candidate.point.y)).")
        let state: String
        switch candidate.assignment {
        case .eligible: state = L10n.text("Skill available.")
        case .alreadyAssigned: state = L10n.text("Already assigned.")
        case .unavailable: state = L10n.text("Skill unavailable.")
        }
        let direction = candidate.direction < 0 ? L10n.text("Facing left.") : L10n.text("Facing right.")
        let detail = voiceOver ? position : ""
        return [direction, detail, state].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct DioramaLabel: View {
    let text: String
    let scale: CGFloat
    let primary: Bool

    init(_ text: String, scale: CGFloat = 2, primary: Bool = false) {
        self.text = text
        self.scale = scale
        self.primary = primary
    }

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                GamePixelTypography.draw(text, in: CGRect(origin: .zero, size: size), context: cg,
                    typography: nil, palette: primary ? .green : .blue, maximumScale: scale, bitmapOnly: true)
            }
        }
        .frame(width: (CGFloat(GamePixelTypography.width(of: text)) + 2) * scale, height: 9 * scale)
        .accessibilityLabel(text)
    }
}

struct DioramaStoneStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(minWidth: 60, minHeight: 60)
            .background {
                Canvas { context, size in
                    context.withCGContext { cg in
                        let rect = CGRect(origin: .zero, size: size)
                        GameStoneArt.drawSocket(in: cg, frame: rect, selected: selected || configuration.isPressed, pixel: 2)
                        if selected {
                            cg.setFillColor(CGColor(red: 0.45, green: 0.94, blue: 0.31, alpha: 1))
                            cg.fill(.init(x: 9, y: rect.maxY - 5, width: rect.width - 18, height: 2))
                        }
                    }
                }
            }
            .opacity(enabled ? 1 : 0.55)
            .contentShape(.hoverEffect, Rectangle())
            .hoverEffect(.highlight)
    }
}

private extension MobilePixelFrame {
    var dioramaCGImage: CGImage? {
        guard let provider = CGDataProvider(data: rgba as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: .init(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

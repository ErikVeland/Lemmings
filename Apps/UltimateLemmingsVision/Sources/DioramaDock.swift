import LemmingsGameArt
import LemmingsMobileCore
import LemmingsMobileUI
import NxlvKit
import SwiftUI

struct DioramaDock: View {
    private static let readoutScale: CGFloat = 1.35
    private static let lixSkillImages = Dictionary(uniqueKeysWithValues: LixArtwork.Activity.allCases.compactMap { activity in
        GameArtworkResources.lixInterface?.skill(activity)
            .flatMap(GameLixInterfaceArt.iconImage).map { (activity, $0) }
    })

    let play: DioramaPlay
    var detailsOnly = false
    var usesSharedDirections = true
    @Binding var showControls: Bool
    @Binding var showRoute: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        if let state = play.snapshot, let session = play.session {
            Group {
                if detailsOnly {
                    details(session)
                } else {
                    console(state, session: session)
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
            .accessibilityElement(children: .contain)
        }
    }

    private func console(_ state: MobileGameSnapshot, session: any MobileGameSession) -> some View {
        let tiers = play.gameSpeed.availableSteps
        let hud = DioramaHUDLayout(skillCount: state.skills.count, tierCount: tiers.count)
        let layout = hud.desktop
        let presets = Array(zip(tiers, hud.tiers))
        let levelSize = CGSize(width: session.levelSize.width, height: session.levelSize.height)
        let area = DioramaSection(width: Int(levelSize.width), height: Int(levelSize.height), index: play.section)
        let buttons = controls(layout, state: state, session: session, presets: presets)
        let status = Self.statusFrame(layout)
        let map = CGRect(x: layout.minimap.minX + 264, y: layout.minimap.minY,
                         width: layout.minimap.width - 264, height: layout.minimap.height)
        let fields = Self.statusFields(play, layout: layout, state: state, session: session)
        let readouts = fields.filter { $0.id != "state" }.sorted { Self.statusOrder($0.id) < Self.statusOrder($1.id) }
        let readoutFrames = Self.readoutFrames(readouts, in: status)
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true)
            Canvas { canvas, _ in
                canvas.withCGContext { cg in
                    let toolbar = play.macHUDArtwork?.typography
                    drawMap(map, levelSize: levelSize, area: area, session: session, in: cg)
                    drawSkills(layout.skills, banks: hud.skillBanks, state: state, session: session, typography: toolbar, in: cg)
                    drawTransport(layout, state: state, presets: presets, typography: toolbar, in: cg)
                    if let field = fields.first(where: { $0.id == "state" }) {
                        let frame = CGRect(x: 84, y: map.minY, width: 176, height: map.height)
                        drawLabel(field.text, in: frame, typography: toolbar, scale: Self.readoutScale,
                                  alignment: .left, face: field.face, in: cg)
                    }
                    for (field, frame) in zip(readouts, readoutFrames) {
                        cg.saveGState()
                        cg.clip(to: frame)
                        drawLabel(field.text, in: frame.insetBy(dx: 2, dy: 0), typography: toolbar,
                                  scale: Self.readoutScale, face: field.face, oneLine: true, in: cg)
                        cg.restoreGState()
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            mapInput(in: map, size: levelSize, area: area)
            Color.clear.frame(width: status.width, height: status.height)
                .offset(x: status.minX, y: status.minY)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Released \(state.released) of \(state.total). Saved \(state.saved). Goal \(state.required).")
                .accessibilityValue(state.remainingSeconds.map { "\($0) seconds remaining" } ?? "")
            ForEach(buttons) { control in
                Button(action: control.perform) {
                    Color.clear.contentShape(Rectangle())
                        .frame(width: control.rect.width, height: control.rect.height)
                }
                .buttonStyle(DesktopTouchStyle())
                .disabled(!control.enabled || (play.sharedGame != nil && !play.sharedInputEnabled))
                .offset(x: control.rect.minX, y: control.rect.minY)
                .accessibilityLabel(control.label)
                .accessibilityValue(control.value)
                .accessibilityAddTraits(control.selected ? .isSelected : [])
                .keyboardShortcut(control.shortcut)
            }
            glyph(.settings, "Options", selected: showControls) { showControls.toggle() }
                .frame(width: hud.options.width, height: hud.options.height)
                .offset(x: hud.options.minX, y: hud.options.minY)
        }
        .frame(width: DioramaHUDLayout.width, height: hud.height)
        .accessibilityLabel("Game controls")
        .accessibilityAction(named: Text("Choose a target")) { play.inspectTargets() }
    }

    private static func statusFrame(_ layout: GameDesktopHUDLayout) -> CGRect {
        CGRect(x: layout.panel.minX + 80, y: layout.panel.maxY + 12, width: layout.panel.width - 160, height: 34)
    }

    private static func statusOrder(_ id: String) -> Int {
        ["out", "reserve", "rate", "speed", "time", "score", "points"].firstIndex(of: id) ?? Int.max
    }

    /// Reuse the shared widest-value slot sizes instead of overlapping equal-width cells.
    /// The widest reserved values stay disjoint even when scores reach additional digits.
    static func readoutFrames(_ fields: [MobileHUDRenderer.StatusField], in frame: CGRect) -> [CGRect] {
        guard !fields.isEmpty, frame.width > 0 else { return [] }
        let row = frame.insetBy(dx: 6, dy: 0)
        let n = CGFloat(fields.count)
        let gap = min(12, row.width / max(1, n * 4))
        let widths = fields.map { max(1, $0.frame.width) }
        let total = widths.reduce(0,+)
        let available = max(1, row.width - gap * max(0,n-1))
        let compression = min(1,available/total)
        let spacing = fields.count > 1 ? (row.width-total*compression)/(n-1) : 0
        var x = fields.count == 1 ? row.midX-widths[0]*compression/2 : row.minX
        return widths.map { width in
            let slot = CGRect(x:x,y:row.minY,width:width*compression,height:row.height)
            x += slot.width + spacing
            return slot
        }
    }

    static func statusFields(_ play: DioramaPlay, layout: GameDesktopHUDLayout, state: MobileGameSnapshot,
                             session: any MobileGameSession) -> [MobileHUDRenderer.StatusField] {
        MobileHUDRenderer.statusFields(in: statusFrame(layout), snapshot: state, details: nil,
            engineIdentifier: session.engineIdentifier, paused: play.paused, speed: play.gameSpeed.target,
            typography: play.macHUDArtwork?.typography, enlargesText: true)
    }

    private struct Control: Identifiable {
        let id: String
        let rect: CGRect
        let label: String
        var value = ""
        var enabled = true
        var selected = false
        var shortcut: KeyboardShortcut?
        let perform: () -> Void
    }

    private func controls(_ layout: GameDesktopHUDLayout, state: MobileGameSnapshot,
                          session: any MobileGameSession, presets: [(Double, CGRect)]) -> [Control] {
        let playing = !state.isComplete
        var keys = layout.skills.enumerated().map { index, rect in
            let skill = state.skills[index]
            return Control(id: "skill-\(index)", rect: rect, label: skill.name,
                value: skill.isUnlimited ? "Unlimited" : "\(skill.count) remaining",
                enabled: playing && skill.hasSupply, selected: play.selectedSkill == index,
                shortcut: index < 8 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: []) : nil,
                perform: { play.chooseSkill(index) })
        }
        keys += [
            Control(id: "end", rect: layout.endRun, label: state.isEndingRun ? "Undo end run" : "End run",
                    enabled: playing || state.isEndingRun, perform: play.endRun),
            Control(id: "down", rect: layout.rateDown, label: "Decrease release rate",
                    enabled: playing && state.releaseRate != nil, perform: { play.changeReleaseRate(by: -1) }),
            Control(id: "up", rect: layout.rateUp, label: "Increase release rate",
                    enabled: playing && state.releaseRate != nil, perform: { play.changeReleaseRate(by: 1) }),
            Control(id: "pause", rect: layout.pause, label: state.isComplete ? "Retry" : play.paused ? "Play" : "Pause",
                    shortcut: KeyboardShortcut(.space, modifiers: []), perform: {
                        if state.isComplete { play.retry() } else { play.togglePlay() }
                    }),
            Control(id: "rewind", rect: layout.timelineCell(0), label: "Rewind",
                    enabled: session.supportsRewind && state.tick > 0, perform: play.rewind),
            Control(id: "back", rect: layout.timelineCell(1), label: "Step back",
                    enabled: session.supportsRewind && state.tick > 0, shortcut: KeyboardShortcut(.leftArrow, modifiers: []),
                    perform: { play.step(forward: false) }),
            Control(id: "forward", rect: layout.timelineCell(2), label: "Step forward", enabled: playing,
                    shortcut: KeyboardShortcut(.rightArrow, modifiers: []), perform: { play.step(forward: true) }),
            Control(id: "route", rect: layout.timelineCell(3), label: "Route", shortcut: KeyboardShortcut("t", modifiers: []),
                    perform: {
                        if play.selectedSkill != nil { play.inspectTargets() }
                        else { play.pause(); showRoute.toggle() }
                    })
        ]
        for (index, preset) in presets.enumerated() {
            let (tier, rect) = preset
            keys.append(Control(id: "tier-\(index)", rect: rect, label: "Speed \(Int(tier)) times",
                enabled: playing, selected: tier == play.gameSpeed.target, perform: { play.setSpeed(tier) }))
        }
        let speedBoxes = SpeedPanelArt.boxes(in: layout.speed)
        keys.append(Control(id: "speed-toggle", rect: speedBoxes[1], label: "Game speed", value: play.gameSpeed.label,
                            enabled: playing, selected: play.gameSpeed.isFast, perform: play.toggleSpeed))
        for (index, delta) in [(0, -1), (2, 1)] {
            let frame = speedBoxes[index]
            keys.append(Control(id: "speed-\(index)", rect: frame, label: delta < 0 ? "Decrease speed" : "Increase speed",
                                enabled: playing, perform: { play.changeSpeed(by: delta) }))
        }
        return keys
    }

    private func drawSkills(_ frames: [CGRect], banks: [CGRect], state: MobileGameSnapshot, session: any MobileGameSession,
                            typography: GameMenuTypography?, in cg: CGContext) {
        guard let first = frames.first, let last = frames.last else { return }
        let chronicles = session.engineIdentifier == "lemmings3"
        let neo = !play.neoSkillIcons.isEmpty
        let classicIcons = session is ClassicMobileSession ? play.macHUDArtwork?.skills : nil
        let icons = state.skills.indices.map { index -> CGImage? in
            if chronicles { return session.skillCursorFrame(control: index).flatMap(Self.chroniclesSkillArt)?.dioramaCGImage }
            if play.neoSkillIcons.indices.contains(index), let icon = play.neoSkillIcons[index] { return icon }
            if play.usesLemmixArtwork {
                let name = session is ClassicMobileSession && ClassicSkill.allCases.indices.contains(index)
                    ? ClassicSkill.allCases[index].rawValue : state.skills[index].name.lowercased()
                let activity = name == "bomber" ? .exploder : LixArtwork.Activity(rawValue: name)
                return activity.flatMap { Self.lixSkillImages[$0] }
            }
            return classicIcons.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                ?? session.skillCursorFrame(control: index)?.dioramaCGImage
        }
        let largestWidth = CGFloat(icons.compactMap { $0?.width }.max() ?? 1)
        let largestHeight = CGFloat(icons.compactMap { $0?.height }.max() ?? 1)
        let availableWidth = min(first.width, last.width) - 8
        let commonScale = min(availableWidth / largestWidth, 52 / largestHeight)
        let captions = state.skills.map { Self.caption($0.name) }
        let captionInset: CGFloat = chronicles ? 3 : 12
        let captionScale: CGFloat
        if classicIcons != nil, let typography {
            let widths = captions.map { typography.width(of: GameMenuTypography.menuText($0), face: .small, scale: 1) }
            captionScale = min(1.05, (min(first.width, last.width) - captionInset * 2) / max(1, widths.max() ?? 1))
        } else {
            captionScale = 1
        }
        for (index, frame) in frames.enumerated() {
            let skill = state.skills[index]
            let selected = play.selectedSkill == index
            if !drawLemmixFace(frame, selected: selected, in: cg) {
                GameControlGroupArt.draw(in: cg, frame: frame, group: banks[index], selected: selected, face: .skill(index),
                                         bottomLeft: true, bottomRight: true, screenEdges: true,
                                         topLeft: true, topRight: true, screenRadius: DioramaHUDLayout.skillCornerRadius)
            }
            let count = skill.isUnlimited ? session.skillCursorRemaining(control: index, target: play.selectedActor).map(String.init) ?? "∞"
                : String(skill.count)
            // The L3 actions are unlimited. The Macintosh bitmap font has no infinity glyph
            // and would otherwise display five misleading question marks.
            let chroniclesLayout = chronicles ? Self.chroniclesIconAndCaption(in: frame) : nil
            if !chronicles || count != "∞" {
                let badge = chronicles
                    ? CGRect(x: frame.maxX - 37, y: frame.minY + 7, width: 27, height: 15)
                    : CGRect(x: frame.minX + 4, y: frame.minY + 4, width: frame.width - 8, height: 18)
                drawLabel(count, in: badge, typography: typography, scale: chronicles ? 1 : 1.5,
                          alignment: chronicles ? .right : .center, in: cg)
            }
            if let image = icons[index] {
                let box = chroniclesLayout?.icon ?? (neo
                    ? CGRect(x: frame.minX + 5, y: frame.minY + 24, width: frame.width - 10, height: max(1, frame.height - 48))
                    : GameDesktopHUDLayout.skillArtworkFrame(frame, wide: true, panelScale: 2))
                let fit = min(box.width / CGFloat(image.width), box.height / CGFloat(image.height))
                let scale = chronicles ? fit : classicIcons != nil ? commonScale : min(commonScale, fit)
                let device = max(1, abs(cg.convertToDeviceSpace(CGSize(width: 1, height: 0)).width))
                let snapped = scale * device >= 1 ? floor(scale * device) / device : scale
                let size = CGSize(width: image.width, height: image.height)
                let destination: CGRect
                if chronicles {
                    // Fit and centre the actual nonzero-alpha silhouette; no
                    // integer-point flooring to place one icon below the others.
                    let width = size.width * snapped, height = size.height * snapped
                    destination = CGRect(x: box.midX - width / 2, y: box.midY - height / 2,
                                         width: width, height: height)
                } else {
                    destination = GameDesktopHUDLayout.spriteFrame(size: size, in: box, scale: snapped)
                }
                GameSkillSelectionArt.drawSprite(image, in: destination,
                    selected: selected && !chronicles, hardShadow: classicIcons == nil && !chronicles, halo: true, context: cg)
            }
            let caption = (chroniclesLayout?.caption ??
                CGRect(x: frame.minX, y: frame.maxY - 26, width: frame.width, height: 20))
                .insetBy(dx: captionInset, dy: 0)
            cg.saveGState()
            cg.clip(to: caption.insetBy(dx: -2, dy: -2))
            drawLabel(captions[index], in: caption,
                      typography: typography, scale: captionScale, in: cg)
            cg.restoreGState()
        }
    }

    /// Use a separate lower caption rail so its text does not weight the
    /// compound icon down. At full size the silhouette is centred at y=40 in
    /// a 104-point stone; the visible sprite and caption balance around y=52.
    static func chroniclesIconAndCaption(in stone: CGRect) -> (icon: CGRect, caption: CGRect) {
        let scale = stone.height / 104
        let icon = CGRect(x: stone.minX + 5, y: stone.minY + 12 * scale,
                          width: max(1, stone.width - 10), height: 56 * scale)
        let caption = CGRect(x: stone.minX, y: stone.minY + 75 * scale,
                             width: stone.width, height: 18 * scale)
        return (icon, caption)
    }

    /// Trim transparent atlas margins once when a NeoLemmix stage is opened.
    /// The visible authored pixels keep their original size and palette.
    static func trimmedSkillIcon(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard w > 0, h > 0, w <= 512, h <= 512 else { return image }
        var pixels = [UInt8](repeating:0,count:w*h*4)
        let ready = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,
                  bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            return true
        }
        guard ready else { return image }
        var left=w, right = -1, top=h, bottom = -1
        for y in 0..<h { for x in 0..<w where pixels[(y*w+x)*4+3] > 0 {
            left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)
        }}
        guard right>=left,bottom>=top else { return image }
        return image.cropping(to:CGRect(x:left,y:top,width:right-left+1,height:bottom-top+1)) ?? image
    }

    /// The original L3 panel bakes a bevel and two background shades into each 35×40 tile.
    /// Read those colours from the actual tribe-specific artwork. Remove only the connected
    /// background outside the outlined lemming, preserving all authored interior pixels.
    static func chroniclesSkillArt(_ tile: MobilePixelFrame) -> MobilePixelFrame? {
        guard tile.width == 35, tile.height == 40, tile.rgba.count == 35 * 40 * 4 else { return nil }
        var pixels = [UInt8](tile.rgba)
        let w = tile.width, h = tile.height
        func color(_ x: Int, _ y: Int) -> UInt32 {
            let i = (y * w + x) * 4
            return UInt32(pixels[i]) << 16 | UInt32(pixels[i+1]) << 8 | UInt32(pixels[i+2])
        }
        let background = Set([color(4,4), color(33,4)])
        // Skip the original one-to-three pixel outer button bevel.
        let left = 3, right = 32, top = 3, bottom = 36
        var visited = Set<Int>()
        var queue = [Int]()
        func enqueue(_ x: Int, _ y: Int) {
            guard x >= left, x <= right, y >= top, y <= bottom,
                  background.contains(color(x,y)) else { return }
            let i = y*w+x
            if visited.insert(i).inserted { queue.append(i) }
        }
        for x in left...right { enqueue(x,top); enqueue(x,bottom) }
        for y in top...bottom { enqueue(left,y); enqueue(right,y) }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            enqueue(x-1,y); enqueue(x+1,y); enqueue(x,y-1); enqueue(x,y+1)
        }
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h { for x in 0..<w {
            let i = y*w+x
            if x < left || x > right || y < top || y > bottom || visited.contains(i) {
                pixels[i*4+3] = 0
            }
            if pixels[i*4+3] != 0 {
                minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
            }
        }}
        guard maxX >= minX, maxY >= minY,
              let result = try? MobilePixelFrame(width:w,height:h,rgba:Data(pixels)) else { return nil }
        return try? result.cropped(around: .init(x: Double(minX+maxX+1)/2,y: Double(minY+maxY+1)/2),
                                   width:maxX-minX+1,height:maxY-minY+1)
    }

    private func drawTransport(_ layout: GameDesktopHUDLayout, state: MobileGameSnapshot,
                               presets: [(Double, CGRect)], typography: GameMenuTypography?, in cg: CGContext) {
        if play.usesLemmixArtwork {
            drawLemmixTransport(layout, state: state, presets: presets, in: cg)
            return
        }
        let rate = layout.rateDown.union(layout.rateUp)
        let transport = rate.union(layout.speed)
        GameControlGroupArt.draw(in: cg, frame: layout.endRun, group: layout.endRun, selected: state.isEndingRun, face: .endRun)
        if !state.isEndingRun, let nuke = play.macHUDArtwork?.nuke {
            let size = CGSize(width: nuke.width, height: nuke.height)
            let rect = GameDesktopHUDLayout.spriteFrame(size: size, in: layout.endRun, scale: 1)
            GameStoneArt.drawTextOutline(nuke, in: rect, halo: true, context: cg)
            GameStoneArt.drawImage(nuke, in: rect, context: cg)
        } else {
            drawIcon(state.isEndingRun ? .undo : .nuke, in: layout.endRun, limit: 76, context: cg)
        }
        GameControlGroupArt.draw(in: cg, frame: rate, group: transport, selected: false, face: .rateDown)
        drawLabel("-", in: layout.rateDown.insetBy(dx: 4, dy: 0), typography: typography, scale: 1.5, in: cg)
        drawLabel(state.releaseRate.map(String.init) ?? "--", in: layout.rateValue.insetBy(dx: 4, dy: 0),
                  typography: typography, scale: 1.5, in: cg)
        drawLabel("+", in: layout.rateUp.insetBy(dx: 4, dy: 0), typography: typography, scale: 1.5, in: cg)
        GameControlGroupArt.draw(in: cg, frame: layout.speed, group: transport, selected: play.gameSpeed.isFast, face: .speed)
        SpeedPanelArt.drawDesktopControls(play.gameSpeed.label, in: layout.speed, inset: 2, arrows: true,
                                           interface: typography?.interface, context: cg)
        GameControlGroupArt.draw(in: cg, frame: layout.timeline, group: layout.timelineGroup ?? layout.timeline,
                                 selected: false, face: .rewind, continuous: true)
        for (index, glyph) in [PanelGlyphArt.rewind, .stepBackward, .stepForward, .hints].enumerated() {
            let cell = layout.timelineCell(index)
            if index == 3, play.session?.engineIdentifier == "lemmings3" {
                // Route/target control: draw a line with three stops instead of a question mark.
                cg.saveGState()
                cg.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.91, blue: 0.84, alpha: 1))
                cg.setFillColor(CGColor(srgbRed: 0.85, green: 0.91, blue: 0.84, alpha: 1))
                cg.setLineWidth(2.5)
                let stops = [CGPoint(x: cell.midX-9,y: cell.midY+6), CGPoint(x:cell.midX-2,y:cell.midY-5), CGPoint(x:cell.midX+9,y:cell.midY+1)]
                cg.addLines(between: stops)
                cg.strokePath()
                for dot in stops { cg.fillEllipse(in: CGRect(x:dot.x-2.5,y:dot.y-2.5,width:5,height:5)) }
                cg.restoreGState()
            } else {
                drawIcon(glyph, in: cell, limit: 25, context: cg)
            }
        }
        GameControlGroupArt.draw(in: cg, frame: layout.pause, group: layout.timelineGroup ?? layout.pause,
                                 selected: play.paused, face: .rewind, continuous: true)
        drawIcon(state.isComplete ? .undo : play.paused ? .play : .pause, in: layout.pause, limit: 26, context: cg)
        for (tier, frame) in presets {
            SpeedPanelArt.drawDesktopTier(tier, in: frame, group: layout.tiers, selected: tier == play.gameSpeed.target,
                enabled: !state.isComplete, interface: typography?.interface, context: cg)
        }
    }

    @discardableResult private func drawLemmixFace(_ rect: CGRect, selected: Bool, in cg: CGContext) -> Bool {
        guard play.usesLemmixArtwork else { return false }
        let path = GameControlShape.rounded.path(in: rect.insetBy(dx: 0.8, dy: 0.8))
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setFillColor(selected
            ? CGColor(srgbRed: 0.33, green: 0.42, blue: 0.23, alpha: 1)
            : CGColor(srgbRed: 0.16, green: 0.30, blue: 0.26, alpha: 1))
        cg.addPath(path)
        cg.fillPath()
        cg.setStrokeColor(selected
            ? CGColor(srgbRed: 0.94, green: 0.76, blue: 0.43, alpha: 1)
            : CGColor(srgbRed: 0.52, green: 0.65, blue: 0.52, alpha: 1))
        cg.setLineWidth(selected ? 2.5 : 1.3)
        cg.addPath(path)
        cg.strokePath()
        return true
    }

    private func drawLemmixTransport(_ layout: GameDesktopHUDLayout, state: MobileGameSnapshot,
                                    presets: [(Double, CGRect)], in cg: CGContext) {
        drawLemmixFace(layout.endRun, selected: state.isEndingRun, in: cg)
        drawIcon(state.isEndingRun ? .undo : .nuke, in: layout.endRun, limit: 65, context: cg)
        drawLemmixFace(layout.rateDown.union(layout.rateUp), selected: false, in: cg)
        drawLabel("-", in: layout.rateDown, typography: nil, scale: 2, in: cg)
        drawLabel(state.releaseRate.map(String.init) ?? "--", in: layout.rateValue, typography: nil, scale: 2, in: cg)
        drawLabel("+", in: layout.rateUp, typography: nil, scale: 2, in: cg)
        drawLemmixFace(layout.speed, selected: play.gameSpeed.isFast, in: cg)
        for (label, box) in zip(["<", play.gameSpeed.label, ">"], SpeedPanelArt.boxes(in: layout.speed)) {
            drawLabel(label, in: box.insetBy(dx: 4, dy: 0), typography: nil, scale: 2, in: cg)
        }
        drawLemmixFace(layout.timelineGroup ?? layout.timeline, selected: false, in: cg)
        for (index, glyph) in [PanelGlyphArt.rewind, .stepBackward, .stepForward, .hints].enumerated() {
            drawIcon(glyph, in: layout.timelineCell(index), limit: 25, context: cg)
        }
        drawIcon(state.isComplete ? .undo : play.paused ? .play : .pause, in: layout.pause, limit: 26, context: cg)
        for (tier, frame) in presets {
            drawLemmixFace(frame, selected: !state.isComplete && tier == play.gameSpeed.target, in: cg)
            drawLabel("\(Int(tier))×", in: frame.insetBy(dx: 4, dy: 3), typography: nil, scale: 2, in: cg)
        }
    }

    private func drawLabel(_ label: String, in rect: CGRect, typography: GameMenuTypography?, scale: CGFloat,
                           alignment: GameMenuTypography.Alignment = .center, face: GameMenuTypography.Face = .small,
                           oneLine: Bool = false, in cg: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        let text = GameMenuTypography.menuText(label)
        guard !text.isEmpty else { return }
        if let typography, let font = typography.font(face), font.covers(text) {
            let rows = oneLine || font.width(of: text) <= Int(rect.width * 1.35)
                ? [text] : GameTextLayout.lines(text, width: rect.width, face: face, font: font)
            let rowHeight = rect.height / CGFloat(max(1, rows.count))
            for (index, row) in rows.enumerated() {
                let width = CGFloat(max(1, font.width(of: row)))
                let height = CGFloat(max(1, font.height(of: row)))
                let top = CGFloat(font.verticalBounds(of: row).top)
                let left = CGFloat(font.horizontalBounds(of: row).left)
                let fit = min(scale, rect.width / width, rowHeight / height)
                let nativeScale = fit >= 2 ? 2 : 1
                let transformScale = fit / CGFloat(nativeScale)
                let x: CGFloat
                switch alignment {
                case .left: x = rect.minX
                case .center: x = rect.midX - width * fit / 2
                case .right: x = rect.maxX - width * fit
                }
                let y = rect.minY + CGFloat(index) * rowHeight + (rowHeight - height * fit) / 2
                cg.saveGState()
                cg.translateBy(x: x, y: y)
                cg.scaleBy(x: transformScale, y: transformScale)
                typography.draw(row, face: face,
                    at: CGPoint(x: -left * CGFloat(nativeScale), y: -top * CGFloat(nativeScale)),
                    scale: nativeScale, in: cg, palette: .blue, halo: true)
                cg.restoreGState()
            }
        } else {
            let rows = oneLine ? [text] : GamePixelTypography.lines(text, width: rect.width)
            let rowHeight = rect.height / CGFloat(max(1, rows.count))
            for (index, row) in rows.enumerated() {
                let width = CGFloat(max(1, GamePixelTypography.width(of: row)))
                let bounds = GamePixelTypography.verticalBounds(of: row)
                let height = CGFloat(max(1, bounds.bottom - bounds.top))
                let fit = min(1, rect.width / width, rowHeight / height)
                cg.saveGState()
                cg.translateBy(x: rect.minX, y: rect.minY + CGFloat(index) * rowHeight)
                cg.scaleBy(x: fit, y: fit)
                let lemmix = play.usesLemmixArtwork
                let ink = lemmix ? CGColor(srgbRed: 0.98, green: 0.91, blue: 0.72, alpha: 1) : nil
                GamePixelTypography.draw(row,
                    in: CGRect(x: 0, y: 0, width: max(width, rect.width / fit), height: rowHeight / fit),
                    context: cg, typography: nil, maximumScale: lemmix ? max(2, scale) : scale,
                    alignment: alignment, bitmapOnly: lemmix, color: ink, halo: lemmix)
                cg.restoreGState()
            }
        }
    }

    private func drawIcon(_ glyph: PanelGlyphArt, in frame: CGRect, limit: CGFloat, context: CGContext) {
        if play.usesLemmixArtwork {
            let name = switch glyph {
            case .hints: "help"
            case .settings: "menu"
            default: glyph.rawValue
            }
            let side = min(limit, frame.width - 6, frame.height - 6)
            let icon = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            if let control = LixInterfaceArtwork.Control(rawValue: name),
               GameLixInterfaceArt.drawControl(control, in: icon, context: context) { return }
        }
        guard let image = glyph.cgImage(scale: 1, transparentRock: true) else { return }
        let size = CGSize(width: CGFloat(image.width) / (glyph.isOriginalTile ? 2 : 1), height: CGFloat(image.height))
        let side = min(limit, frame.width - 6, frame.height - 6)
        let scale = min(side / max(size.width, size.height), 4)
        guard scale > 0 else { return }
        let rect = GameDesktopHUDLayout.spriteFrame(size: size, in: frame, scale: max(0.5, floor(scale * 2) / 2))
        GameStoneArt.drawTextOutline(image, in: rect, halo: true, context: context)
        GameStoneArt.drawImage(image, in: rect, context: context)
    }

    private func drawMap(_ bounds: CGRect, levelSize: CGSize, area: DioramaSection, session: any MobileGameSession, in cg: CGContext) {
        let region = CGRect(x: area.x, y: area.y, width: area.width, height: area.height)
        GameMinimapArt.draw(in: cg, bounds: bounds, image: play.hudMap, visible: region, levelSize: levelSize)
        let map = GameMinimapArt.content(in: bounds, levelSize: levelSize)
        let scale = map.width / max(1, levelSize.width)
        cg.setFillColor(CGColor(srgbRed: 0.35, green: 1, blue: 0.31, alpha: 1))
        for point in session.minimapActorPoints {
            cg.fill(CGRect(x: map.minX + point.x * scale, y: map.minY + point.y * scale, width: 2, height: 2))
        }
    }

    private func mapInput(in frame: CGRect, size: CGSize, area: DioramaSection) -> some View {
        let map = GameMinimapArt.content(in: CGRect(origin: .zero, size: frame.size), levelSize: size)
        return Color.clear.contentShape(Rectangle())
            .frame(width: frame.width, height: frame.height)
            .gesture(SpatialTapGesture().onEnded { value in
                if let point = GameMinimapArt.levelPoint(at: value.location, content: map, levelSize: size) {
                    play.showSection(at: point)
                }
            })
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityLabel("Level map")
            .accessibilityAdjustableAction { direction in
                let region = CGRect(x: area.x, y: area.y, width: area.width, height: area.height)
                switch direction {
                case .increment: play.showSection(at: GameMinimapArt.adjustedCentre(in: region, levelSize: size, direction: 1))
                case .decrement: play.showSection(at: GameMinimapArt.adjustedCentre(in: region, levelSize: size, direction: -1))
                @unknown default: break
                }
            }
    }

    private static func caption(_ skill: String) -> String {
        let classic = ["climber": L10n.text("CLIMB"), "floater": L10n.text("FLOAT"), "bomber": L10n.text("BOMB"),
                       "blocker": L10n.text("BLOCK"), "builder": L10n.text("BUILD"), "basher": L10n.text("BASH"),
                       "miner": L10n.text("MINE"), "digger": L10n.text("DIG")]
        return classic[skill.lowercased()] ?? skill
    }

    @ViewBuilder private func details(_ session: any MobileGameSession) -> some View {
        if play.tabletop, play.sharedGame != nil, !play.sharedInputEnabled {
            Button(L10n.text("Back"), systemImage: "rectangle") { Task { await dismissImmersiveSpace() } }
        } else if showControls || showRoute || (usesSharedDirections && !play.directionChoices.isEmpty)
            || !play.choices.isEmpty || play.pointerTool != nil || play.rejection != nil {
            VStack(spacing: 5) {
                if usesSharedDirections, !play.directionChoices.isEmpty { directions }
                else if !play.choices.isEmpty { candidates }
                if let rejection = play.rejection { Text(rejection).font(.callout) }
                if showRoute { Text(play.describeRoute()).frame(maxWidth: 380) }
                if let tool = play.pointerTool { pointerControls(tool) }
                if showControls {
                    navigation(session)
                    settings
                }
            }
            .padding(12)
            .foregroundStyle(Color(red: 0.94, green: 0.87, blue: 0.74))
            .background(Color(red: 0.16, green: 0.106, blue: 0.079), in: RoundedRectangle(cornerRadius: 10))
            .fixedSize(horizontal: true, vertical: true)
        }
    }

    private func navigation(_ session: any MobileGameSession) -> some View {
        HStack(spacing: 6) {
            glyph(.rewind, "Rewind", action: play.rewind)
                .disabled(!session.supportsRewind)
            glyph(.stepBackward, "Step Back") { play.step(forward: false) }
                .disabled(!session.supportsRewind)
                .keyboardShortcut(.leftArrow, modifiers: [])
            glyph(.stepForward, "Step Forward") { play.step(forward: true) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            let size = session.levelSize
            let count = DioramaSection.columns(width: Int(size.width))
            if count > 1 {
                    Menu("Section \(play.section + 1) / \(count)") {
                        ForEach(0..<count, id: \.self) { index in
                            Button("Section \(index + 1)") { play.showSection(index) }
                        }
                    }
            }
            if session is Lemmings2MobileSession {
                Menu("Tools") {
                    Button("Fan") { play.selectPointer(.fan) }
                    Button("Aim") { play.selectPointer(.aim) }
                    Button("Machine") { play.selectPointer(.machine) }
                }
            }
            Button("Route") {
                play.pause()
                showRoute.toggle()
            }
            .buttonStyle(DioramaStoneStyle(selected: showRoute))
        }
    }

    private var candidates: some View {
        VStack(spacing: 4) {
            if let id = play.selectedActor,
               let candidate = play.candidates.first(where: { $0.id == id }) {
                HStack(spacing: 7) {
                    Button("Previous") { cycle(-1) }
                    VStack(spacing: 3) {
                        if let source = play.session?.spriteHighlight(for: id)?.frame.dioramaCGImage {
                            Image(decorative: source, scale: 1).resizable().interpolation(.none)
                                .scaledToFit().frame(width: 36, height: 36)
                        }
                        Text("Lemming \(id + 1)")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(candidateDescription(candidate))
                    Button("Next") { cycle(1) }
                    Button("Assign") { play.assign(id) }
                        .disabled(candidate.assignment != .eligible)
                }
                .buttonStyle(DioramaStoneStyle(selected: false))
            } else {
                Text("No lemmings in view.")
            }
        }
    }

    private func pointerControls(_ tool: DioramaPlay.PointerTool) -> some View {
        HStack(spacing: 5) {
            Button("Left") { play.nudgePointer(x: -3, y: 0) }
            Button("Right") { play.nudgePointer(x: 3, y: 0) }
            Button("Up") { play.nudgePointer(x: 0, y: -3) }
            Button("Down") { play.nudgePointer(x: 0, y: 3) }
            Button(tool == .machine ? "Activate" : play.pointerHeld ? "Release" : "Hold") {
                if tool == .machine {
                    play.movePointer(to: play.pointer, held: true)
                    play.movePointer(to: play.pointer, held: false)
                } else { play.movePointer(to: play.pointer, held: !play.pointerHeld) }
            }
            Button("Done") { play.selectPointer(nil) }
        }
        .buttonStyle(DioramaStoneStyle(selected: false))
        .accessibilityLabel(tool.rawValue.capitalized)
        .accessibilityValue("Column \(Int(play.pointer.x)), row \(Int(play.pointer.y))")
    }

    private var directions: some View {
        HStack {
            ForEach(play.directionChoices, id: \.self) { direction in
                Button(direction.rawValue) { play.use(direction) }
                    .buttonStyle(DioramaStoneStyle(selected: false))
            }
        }
    }

    private var settings: some View {
        HStack(spacing: 12) {
            Button("Smaller") { play.scale = max(0.55, play.scale - 0.1) }
            Button("Larger") { play.scale = min(play.tabletop ? 1.5 : 1.12, play.scale + 0.1) }
            Menu("Angle") {
                Button("Turn Left") { play.yaw += .pi / 12 }
                Button("Turn Right") { play.yaw -= .pi / 12 }
                Button("Face Front") { play.yaw = 0 }
            }
            if let sharedGame = play.sharedGame {
                if play.tabletop {
                    Button(L10n.text("Close")) { Task { await dismissImmersiveSpace() } }
                }
                Button(L10n.text("Game menu")) { sharedGame.handle(.menu) }
            } else {
                Button(play.sound ? "Mute" : "Sound On") { play.sound.toggle() }
                Button("Save", action: play.save)
                Button("Retry", action: play.retry)
            }
        }
    }

    func windowActions(placeOnTable: @escaping () -> Void) -> some View {
        HStack {
            glyph(.settings, L10n.text("Options"), selected: showControls) { showControls.toggle() }
            Button(action: placeOnTable) {
                Image(systemName: "viewin.ar")
                    .frame(width: 32, height: 27)
            }
            .buttonStyle(DioramaStoneStyle(selected: play.tabletop))
            .accessibilityLabel(MobileSpatialGame.placeOnTableTitle)
            .disabled(play.tabletop)
        }
    }

    private func glyph(_ glyph: PanelGlyphArt, _ title: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if play.usesLemmixArtwork {
                Canvas { canvas, size in
                    let rect = CGRect(origin: .zero, size: size)
                    canvas.withCGContext { cg in
                        drawLemmixFace(rect, selected: selected, in: cg)
                        drawIcon(glyph, in: rect, limit: 27, context: cg)
                    }
                }
                // The button style adds three points on each side. An unbounded canvas covers the playfield.
                .frame(width: 46, height: 55)
            } else if let image = glyph.cgImage(scale: 2) {
                Image(decorative: image, scale: 2).interpolation(.none)
                    .resizable().scaledToFit().frame(width: 32, height: 27)
            } else { Text(title) }
        }
        .buttonStyle(DioramaStoneStyle(selected: selected, drawsStone: !play.usesLemmixArtwork))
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

private struct DioramaStoneStyle: ButtonStyle {
    let selected: Bool
    var compact = false
    var drawsStone = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 3)
            .frame(minWidth: compact ? 43 : 52, minHeight: compact ? 41 : 55)
            .background {
                Canvas { context, size in
                    guard drawsStone else { return }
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
            .contentShape(.hoverEffect, Rectangle())
            .hoverEffect(.highlight)
    }
}

private struct DesktopTouchStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.16) : .clear)
            .contentShape(Rectangle())
            .hoverEffect(.highlight)
    }
}

@MainActor
final class DioramaHUDArtwork {
    let typography: GameMenuTypography?
    let skills: [CGImage?]
    let nuke: CGImage?

    init?(_ artwork: ClassicMacArtwork?) {
        guard let artwork else { return nil }
        nuke = GameMacNukeArtwork.image(from: artwork)
        typography = ClassicMacUserInterface(artwork: artwork).map { GameMenuTypography(interface: $0) }
        skills = (0..<8).map { index in
            guard let frame = artwork.skillPanelIcon(index),
                  let pixels = try? MobilePixelFrame(width: frame.width, height: frame.height, rgba: frame.rgba)
            else { return nil }
            return pixels.dioramaCGImage
        }
    }
}

extension MobilePixelFrame {
    var dioramaCGImage: CGImage? {
        guard let provider = CGDataProvider(data: rgba as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: .init(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

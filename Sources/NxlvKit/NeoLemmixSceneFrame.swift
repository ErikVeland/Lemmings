import Foundation

/// Rebuilds the visible NeoLemmix scene from retained render layers and the
/// current physics terrain. Foreground gadgets stay above live terrain edits.
public enum NeoLemmixSceneFrame {
    /// Convert physics terrain independently of animated scene layers.
    public static func terrainRGBA(_ rendered: NxlvRenderedLevel, terrain current: NeoLemmixTerrain,
                                   stonerRGBA: [UInt8] = [], stonerWidth: Int = 16, stonerHeight: Int = 11) -> [UInt8] {
        let pixelCount = rendered.width * rendered.height
        guard current.width == rendered.width, current.height == rendered.height,
              current.solidMask.count == pixelCount, rendered.solidMask.count == pixelCount,
              rendered.terrainRGBA.count == pixelCount * 4 else { return rendered.terrainRGBA }
        let maskColor = rendered.constructiveRGBA.count == 4
            ? rendered.constructiveRGBA : [0xD0, 0xB0, 0x80, 0xFF]
        var terrain = rendered.terrainRGBA
        for index in 0..<pixelCount {
            let wasSolid = rendered.solidMask[index] != 0
            let isSolid = current.solidMask[index] != 0
            let offset = index * 4
            if !isSolid {
                terrain[offset + 3] = 0
            } else if let shade = current.constructionShade(
                x: index % rendered.width,
                y: index / rendered.width
            ) {
                let color = constructiveColor(maskColor, shade: shade)
                terrain[offset] = color[0]
                terrain[offset + 1] = color[1]
                terrain[offset + 2] = color[2]
                terrain[offset + 3] = color[3]
            } else if let sourceIndex = current.stonerSourceIndex(
                x: index % rendered.width,
                y: index / rendered.width
            ) {
                if stonerWidth > 0, stonerHeight > 0,
                   stonerRGBA.count == stonerWidth * stonerHeight * 4,
                   sourceIndex < stonerWidth * stonerHeight {
                    let sourceOffset = sourceIndex * 4
                    terrain[offset] = stonerRGBA[sourceOffset]
                    terrain[offset + 1] = stonerRGBA[sourceOffset + 1]
                    terrain[offset + 2] = stonerRGBA[sourceOffset + 2]
                    terrain[offset + 3] = stonerRGBA[sourceOffset + 3]
                } else {
                    terrain[offset] = maskColor[0]
                    terrain[offset + 1] = maskColor[1]
                    terrain[offset + 2] = maskColor[2]
                    terrain[offset + 3] = maskColor[3]
                }
            } else if !wasSolid {
                // Stoners are drawn from their canonical external artwork by
                // the native playfield. This fallback covers old saved states
                // that predate visual provenance.
                terrain[offset] = maskColor[0]
                terrain[offset + 1] = maskColor[1]
                terrain[offset + 2] = maskColor[2]
                terrain[offset + 3] = maskColor[3]
            }
        }
        return terrain
    }


    public static func rgba(
        _ rendered: NxlvRenderedLevel,
        terrain current: NeoLemmixTerrain,
        stonerRGBA: [UInt8] = [],
        stonerWidth: Int = 16,
        stonerHeight: Int = 11,
        zones: [NeoLemmixZone] = [],
        disabledZoneIDs: Set<Int> = [],
        gadgetAnimationFrames: [Int: Int]? = nil,
        secondaryAnimationStates: [Int: [NeoLemmixSecondaryAnimationState]]? = nil,
        tickCount: Int = 0,
        entranceOpenTick: Int? = nil,
        splitterDirections: [Int: NeoLemmixDirection]? = nil,
        useMacArtwork: Bool = false,
        useNeoLemmixHR: Bool = false,
        preparedTerrainRGBA: [UInt8]? = nil
    ) -> [UInt8] {
        frame(rendered, terrain: current, stonerRGBA: stonerRGBA, stonerWidth: stonerWidth,
            stonerHeight: stonerHeight, zones: zones, disabledZoneIDs: disabledZoneIDs,
            gadgetAnimationFrames: gadgetAnimationFrames, secondaryAnimationStates: secondaryAnimationStates,
            tickCount: tickCount, entranceOpenTick: entranceOpenTick, splitterDirections: splitterDirections,
            useMacArtwork: useMacArtwork, useNeoLemmixHR: useNeoLemmixHR, preparedTerrainRGBA: preparedTerrainRGBA).rgba
    }

    /// Retains terrain-clipped arrow light for the native HDR overlay.
    public static func frame(
        _ rendered: NxlvRenderedLevel,
        terrain current: NeoLemmixTerrain,
        stonerRGBA: [UInt8] = [],
        stonerWidth: Int = 16,
        stonerHeight: Int = 11,
        zones: [NeoLemmixZone] = [],
        disabledZoneIDs: Set<Int> = [],
        gadgetAnimationFrames: [Int: Int]? = nil,
        secondaryAnimationStates: [Int: [NeoLemmixSecondaryAnimationState]]? = nil,
        tickCount: Int = 0,
        entranceOpenTick: Int? = nil,
        splitterDirections: [Int: NeoLemmixDirection]? = nil,
        useMacArtwork: Bool = false,
        useNeoLemmixHR: Bool = false,
        includeArrowGlints: Bool = false,
        preparedTerrainRGBA: [UInt8]? = nil
    ) -> (rgba: [UInt8], glints: ClassicMacScene.ArrowGlints?) {
        let pixelCount = rendered.width * rendered.height
        let byteCount = pixelCount * 4
        guard current.width == rendered.width,
              current.height == rendered.height,
              rendered.backgroundRGBA.count == byteCount,
              rendered.terrainRGBA.count == byteCount,
              rendered.foregroundRGBA.count == byteCount,
              rendered.solidMask.count == pixelCount,
              current.solidMask.count == pixelCount else {
            return (rendered.rgba, nil)
        }

        var terrain = preparedTerrainRGBA?.count == byteCount ? preparedTerrainRGBA!
            : terrainRGBA(rendered, terrain: current, stonerRGBA: stonerRGBA,
                          stonerWidth: stonerWidth, stonerHeight: stonerHeight)
        let detailed = useMacArtwork || useNeoLemmixHR
        let pixelScale = detailed ? 2 : 1
        func displayPixels(_ pixels: [UInt8]) -> [UInt8] {
            detailed ? NeoLemmixMacArtwork.doubled(pixels, width: rendered.width, height: rendered.height) : pixels
        }
        if detailed {
            var high = rendered.macTerrainRGBA.count == byteCount * 4
                ? rendered.macTerrainRGBA : displayPixels(rendered.terrainRGBA)
            let statue = useMacArtwork && stonerRGBA.isEmpty && current.stonerSourceMask != nil ? NeoLemmixMacPose.statueRGBA : nil
            for index in 0..<pixelCount {
                let x = index % rendered.width, y = index / rendered.width
                guard current.solidMask[index] == 0 || rendered.solidMask[index] == 0
                    || current.constructionShade(x: x, y: y) != nil || current.stonerSourceIndex(x: x, y: y) != nil else { continue }
                let cell = statue == nil ? nil : current.stonerSourceIndex(x: x, y: y)
                for dy in 0..<2 { for dx in 0..<2 {
                    let d = ((y * 2 + dy) * rendered.width * 2 + x * 2 + dx) * 4
                    if let statue, let cell, cell < 16 * 11 {
                        let source = ((cell / 16 * 2 + dy) * 32 + cell % 16 * 2 + dx) * 4
                        if statue[source + 3] != 0 {
                            high[d..<d + 4] = statue[source..<source + 4]
                            continue
                        }
                    }
                    high[d..<d + 4] = terrain[index * 4..<index * 4 + 4]
                } }
            }
            terrain = high
        }
        let fullTerrain = terrain
        let region = SceneRasterContext.region(width: rendered.width * pixelScale, height: rendered.height * pixelScale)
        terrain = SceneRasterContext.crop(terrain, width: rendered.width * pixelScale, height: rendered.height * pixelScale)
        var glints: ClassicMacScene.GlintCanvas?
        if detailed && includeArrowGlints {
            let arrows = rendered.gadgets.filter { $0.visualLayer == .oneWayArrow }
            let left = max(0, arrows.map(\.x).min() ?? 0) * 2
            let top = max(0, arrows.map(\.y).min() ?? 0) * 2
            let right = min(rendered.width, arrows.map { $0.x + $0.width }.max() ?? 0) * 2
            let bottom = min(rendered.height, arrows.map { $0.y + $0.height }.max() ?? 0) * 2
            if left < right && top < bottom {
                glints = .init(x: left, y: top, width: right - left, height: bottom - top,
                    strength: .init(repeating: 0, count: (right - left) * (bottom - top)))
            }
        }
        func primaryPixels(_ gadget: NxlvRenderedGadget, frame: Int) -> [UInt8] {
            if detailed, gadget.macAnimationRGBA.indices.contains(frame),
               gadget.macAnimationRGBA[frame].count == gadget.width * gadget.height * 16 {
                return gadget.macAnimationRGBA[frame]
            }
            return gadget.animationRGBA[frame]
        }
        var result = detailed && rendered.macBackgroundRGBA.count == byteCount * 4
            ? rendered.macBackgroundRGBA : displayPixels(rendered.backgroundRGBA)
        result = SceneRasterContext.crop(result, width: rendered.width * pixelScale, height: rendered.height * pixelScale)
        let hasRetainedGadgets = !rendered.gadgets.isEmpty
            && rendered.gadgets.allSatisfy({ !$0.animationRGBA.isEmpty })
        if hasRetainedGadgets {
            for (visualGadgetID, gadget) in rendered.gadgets.enumerated()
                where gadget.visualLayer == .background {
                let frame = (gadget.initialAnimationFrame + max(0, tickCount))
                    % gadget.animationRGBA.count
                let movement = backgroundMovement(
                    gadget,
                    tickCount: tickCount,
                    levelWidth: rendered.width,
                    levelHeight: rendered.height
                )
                var layers: [(
                    zIndex: Int, order: Int, rgba: [UInt8], width: Int,
                    height: Int, x: Int, y: Int
                )] = [(
                    gadget.primaryZIndex, 0, primaryPixels(gadget, frame: frame),
                    gadget.width, gadget.height,
                    gadget.x + movement.x, gadget.y + movement.y
                )]
                appendSecondaryLayers(
                    gadget,
                    visualGadgetID: visualGadgetID,
                    primaryFrame: frame,
                    secondaryAnimationStates: secondaryAnimationStates,
                    tickCount: tickCount,
                    deltaX: movement.x,
                    deltaY: movement.y,
                    useMacArtwork: detailed,
                    to: &layers
                )
                for layer in layers.sorted(by: {
                    $0.zIndex == $1.zIndex
                        ? $0.order < $1.order : $0.zIndex < $1.zIndex
                }) {
                    compositePlaced(
                        layer.rgba,
                        width: layer.width,
                        height: layer.height,
                        x: layer.x,
                        y: layer.y,
                        noOverwrite: false,
                        canvasWidth: rendered.width,
                        canvasHeight: rendered.height,
                        pixelScale: pixelScale,
                        over: &result
                    )
                }
            }
        }
        composite(terrain, over: &result)
        if hasRetainedGadgets {
            var foreground = Array(repeating: UInt8(0), count: region.byteCount)
            let hasButtons = zones.contains { $0.effect == .unlockButton }
            let hasUnpressedButton = zones.contains {
                $0.effect == .unlockButton && !disabledZoneIDs.contains($0.id)
            }
            var claimedZoneIDs: Set<Int> = []
            for (visualGadgetID, gadget) in rendered.gadgets.enumerated() {
                let visualLayer = gadget.visualLayer
                guard visualLayer != .background else { continue }
                let zone = matchingZone(
                    for: gadget,
                    in: zones,
                    excluding: claimedZoneIDs
                )
                if let zone { claimedZoneIDs.insert(zone.id) }
                let frame: Int
                if gadget.effect == .splitter, let zone,
                   let direction = splitterDirections?[zone.id] {
                    frame = direction == .left ? 1 : 0
                } else if let zone, let liveFrame = gadgetAnimationFrames?[zone.id] {
                    frame = liveFrame
                } else {
                    switch gadget.effect {
                    case .unlockButton:
                        let pressed = zone.map {
                            disabledZoneIDs.contains($0.id)
                        } ?? false
                        frame = pressed ? 0 : gadget.initialAnimationFrame
                    case .lockedExit:
                        frame = hasButtons && hasUnpressedButton ? gadget.initialAnimationFrame : 0
                    case .pickupSkill:
                        let used = zone.map { disabledZoneIDs.contains($0.id) } ?? false
                        frame = used ? max(0, gadget.initialAnimationFrame - 1)
                            : gadget.initialAnimationFrame
                    case .entrance:
                        if let entranceOpenTick, tickCount >= entranceOpenTick {
                            let openingFrame = 2 + tickCount - entranceOpenTick
                            frame = openingFrame < gadget.animationRGBA.count ? openingFrame : 0
                        } else {
                            frame = gadget.initialAnimationFrame
                        }
                    default:
                        if alwaysAnimates(gadget.effect), !gadget.animationRGBA.isEmpty {
                            frame = (gadget.initialAnimationFrame + max(0, tickCount))
                                % gadget.animationRGBA.count
                        } else {
                            frame = gadget.initialAnimationFrame
                        }
                    }
                }
                guard gadget.animationRGBA.indices.contains(frame) else { continue }
                let movement = gadget.effect == .background
                    ? backgroundMovement(gadget, tickCount: tickCount,
                        levelWidth: rendered.width, levelHeight: rendered.height)
                    : (x: 0, y: 0)
                var layers: [(
                    zIndex: Int, order: Int, rgba: [UInt8], width: Int,
                    height: Int, x: Int, y: Int
                )] = [(
                    gadget.primaryZIndex, 0, primaryPixels(gadget, frame: frame),
                    gadget.width, gadget.height, gadget.x + movement.x, gadget.y + movement.y
                )]
                appendSecondaryLayers(
                    gadget,
                    visualGadgetID: visualGadgetID,
                    primaryFrame: frame,
                    secondaryAnimationStates: secondaryAnimationStates,
                    tickCount: tickCount,
                    deltaX: movement.x,
                    deltaY: movement.y,
                    useMacArtwork: detailed,
                    to: &layers
                )
                let noOverwrite = visualLayer == .noOverwrite
                let noOverwritePrior = noOverwrite ? foreground : nil
                let terrainDecal = visualLayer == .terrainDecal
                for layer in layers.sorted(by: {
                    $0.zIndex == $1.zIndex
                        ? $0.order < $1.order : $0.zIndex < $1.zIndex
                }) {
                    if detailed && visualLayer == .oneWayArrow {
                        let source = layer.rgba.count == layer.width * layer.height * 16
                            ? layer.rgba : NeoLemmixMacArtwork.doubled(layer.rgba, width: layer.width, height: layer.height)
                        ClassicMacScene.wrapArrows(.init(x: 0, y: 0, width: layer.width * 2,
                            height: layer.height * 2, rgba: Data(source)), into: &foreground,
                            width: rendered.width * 2, height: rendered.height * 2,
                            x: layer.x * 2, y: layer.y * 2, flipped: false,
                            visualTerrain: fullTerrain, shaded: true, glints: &glints, underlay: fullTerrain)
                        continue
                    }
                    compositePlaced(
                        layer.rgba,
                        width: layer.width,
                        height: layer.height,
                        x: layer.x,
                        y: layer.y,
                        noOverwrite: noOverwrite,
                        noOverwriteAgainst: terrain,
                        noOverwritePrior: noOverwritePrior,
                        clipToTerrain: terrainDecal || visualLayer == .oneWayArrow ? terrain : nil,
                        originalTerrain: terrainDecal ? (rendered.solidMask, current) : nil,
                        canvasWidth: rendered.width,
                        canvasHeight: rendered.height,
                        pixelScale: pixelScale,
                        over: &foreground
                    )
                }
            }
            composite(foreground, over: &result)
        } else {
            let foreground = detailed && rendered.macForegroundRGBA.count == byteCount * 4
                ? rendered.macForegroundRGBA : displayPixels(rendered.foregroundRGBA)
            composite(SceneRasterContext.crop(foreground, width: rendered.width * pixelScale, height: rendered.height * pixelScale), over: &result)
        }
        return (result, glints.flatMap { $0.lit ? .init(x: $0.x, y: $0.y,
            width: $0.width, height: $0.height, strength: Data($0.strength)) : nil })
    }

    private static func appendSecondaryLayers(
        _ gadget: NxlvRenderedGadget,
        visualGadgetID: Int,
        primaryFrame: Int,
        secondaryAnimationStates: [Int: [NeoLemmixSecondaryAnimationState]]?,
        tickCount: Int,
        deltaX: Int,
        deltaY: Int,
        useMacArtwork: Bool,
        to layers: inout [(
            zIndex: Int, order: Int, rgba: [UInt8], width: Int,
            height: Int, x: Int, y: Int
        )]
    ) {
        for (index, animation) in gadget.secondaryAnimations.enumerated()
            where !animation.framesRGBA.isEmpty {
            let liveState = secondaryAnimationStates?[visualGadgetID]?[safe: index]
            if let liveState,
               !liveState.isVisible && liveState.state == .pause { continue }
            if liveState == nil && !animation.initiallyVisible { continue }
            let secondaryFrame: Int
            switch liveState?.state ?? animation.state {
            case .play:
                secondaryFrame = liveState?.frame
                    ?? (animation.initialFrame + max(0, tickCount))
                        % animation.framesRGBA.count
            case .pause:
                secondaryFrame = liveState?.frame ?? animation.initialFrame
            case .stop:
                secondaryFrame = 0
            case .loopToZero:
                if let liveState {
                    secondaryFrame = liveState.frame
                } else {
                    let ticksToZero = animation.framesRGBA.count - animation.initialFrame
                    secondaryFrame = tickCount >= ticksToZero
                        ? 0 : animation.initialFrame + max(0, tickCount)
                }
            case .matchPrimary:
                secondaryFrame = liveState?.frame
                    ?? primaryFrame % animation.framesRGBA.count
            }
            guard animation.framesRGBA.indices.contains(secondaryFrame) else { continue }
            layers.append((
                animation.zIndex,
                index + 1,
                useMacArtwork && animation.macFramesRGBA.indices.contains(secondaryFrame)
                    && animation.macFramesRGBA[secondaryFrame].count == animation.width * animation.height * 16
                    ? animation.macFramesRGBA[secondaryFrame] : animation.framesRGBA[secondaryFrame],
                animation.width,
                animation.height,
                animation.x + deltaX,
                animation.y + deltaY
            ))
        }
    }

    private static func backgroundMovement(
        _ gadget: NxlvRenderedGadget,
        tickCount: Int,
        levelWidth: Int,
        levelHeight: Int
    ) -> (x: Int, y: Int) {
        guard tickCount > 0, gadget.backgroundSpeed != 0 else { return (0, 0) }
        let movement = [0, 1, 2, 2, 2, 2, 2, 1, 0, -1, -2, -2, -2, -2, -2, -1]
        let angle = ((gadget.backgroundAngle % 16) + 16) % 16
        let rawX = backgroundDisplacement(
            coefficient: movement[angle], speed: gadget.backgroundSpeed, ticks: tickCount
        )
        let rawY = backgroundDisplacement(
            coefficient: movement[(angle + 12) % 16],
            speed: gadget.backgroundSpeed,
            ticks: tickCount
        )
        let horizontalSpan = max(1, levelWidth + gadget.width)
        let verticalSpan = max(1, levelHeight + gadget.height)
        let movedX = positiveModulo(
            gadget.backgroundOriginX + rawX + gadget.width,
            horizontalSpan
        ) - gadget.width
        let movedY = positiveModulo(
            gadget.backgroundOriginY + rawY + gadget.height,
            verticalSpan
        ) - gadget.height
        return (
            movedX - gadget.backgroundOriginX,
            movedY - gadget.backgroundOriginY
        )
    }

    private static func backgroundDisplacement(
        coefficient: Int,
        speed: Int,
        ticks: Int
    ) -> Int {
        func step(_ iteration: Int) -> Int {
            let next = (2 * speed * (iteration + 1)) / 17
            let current = (2 * speed * iteration) / 17
            return (coefficient * (next - current)) / 2
        }
        let cycle = (0..<17).reduce(0) { $0 + step($1) }
        let cycles = ticks / 17
        let remainder = ticks % 17
        return cycles * cycle + (0..<remainder).reduce(0) { $0 + step($1) }
    }

    private static func positiveModulo(_ value: Int, _ modulus: Int) -> Int {
        let remainder = value % modulus
        return remainder >= 0 ? remainder : remainder + modulus
    }

    private static func matchingZone(
        for gadget: NxlvRenderedGadget,
        in zones: [NeoLemmixZone],
        excluding claimedZoneIDs: Set<Int> = []
    ) -> NeoLemmixZone? {
        guard let x = gadget.triggerX, let y = gadget.triggerY,
              let width = gadget.triggerWidth, let height = gadget.triggerHeight else { return nil }
        return zones.first {
            !claimedZoneIDs.contains($0.id)
                && zoneEffect(for: gadget.effect) == $0.effect
                && $0.bounds == NeoLemmixRect(x: x, y: y, width: width, height: height)
        }
    }

    private static func zoneEffect(for effect: NxlvObjectEffect) -> NeoLemmixZoneEffect? {
        switch effect {
        case .unlockButton: .unlockButton
        case .lockedExit: .lockedExit
        case .trap: .trap
        case .trapOnce: .oneShotTrap
        case .splitter: .splitter
        default: nil
        }
    }

    private static func alwaysAnimates(_ effect: NxlvObjectEffect) -> Bool {
        switch effect {
        case .none, .background, .exit, .fire, .water, .updraft, .splatPad, .antiSplatPad,
             .oneWayLeft, .oneWayRight, .oneWayDown, .oneWayUp,
             .forceLeft, .forceRight, .paint, .portal, .neutralizer,
             .deneutralizer, .removeSkills:
            true
        default:
            false
        }
    }

    public static func constructiveColor(_ maskRGBA: [UInt8], shade: Int) -> [UInt8] {
        let base = maskRGBA.count == 4 ? maskRGBA : [0xD0, 0xB0, 0x80, 0xFF]
        let delta = (min(11, max(0, shade)) - 6) * 4
        return [
            UInt8(min(255, max(0, Int(base[0]) + delta))),
            UInt8(min(255, max(0, Int(base[1]) + delta))),
            UInt8(min(255, max(0, Int(base[2]) + delta))),
            base[3],
        ]
    }

    private static func composite(_ source: [UInt8], over destination: inout [UInt8]) {
        var offset = 0
        while offset < source.count {
            compositePixel(source, at: offset, over: &destination, at: offset)
            offset += 4
        }
    }

    private static func compositePixel(
        _ source: [UInt8],
        at sourceOffset: Int,
        over destination: inout [UInt8],
        at destinationOffset: Int
    ) {
        let sourceAlpha = Int(source[sourceOffset + 3])
        if sourceAlpha == 255 {
            destination[destinationOffset] = source[sourceOffset]
            destination[destinationOffset + 1] = source[sourceOffset + 1]
            destination[destinationOffset + 2] = source[sourceOffset + 2]
            destination[destinationOffset + 3] = 255
        } else if sourceAlpha > 0 {
            let destinationAlpha = Int(destination[destinationOffset + 3])
            let inverseSourceAlpha = 255 - sourceAlpha
            let alphaScale = sourceAlpha * 255 + destinationAlpha * inverseSourceAlpha
            let outputAlpha = (alphaScale + 127) / 255
            for channel in 0..<3 {
                let numerator = Int(source[sourceOffset + channel]) * sourceAlpha * 255
                    + Int(destination[destinationOffset + channel]) * destinationAlpha
                        * inverseSourceAlpha
                destination[destinationOffset + channel] = UInt8(
                    min(255, (numerator + alphaScale / 2) / alphaScale)
                )
            }
            destination[destinationOffset + 3] = UInt8(outputAlpha)
        }
    }

    private static func compositePlaced(
        _ source: [UInt8],
        width: Int,
        height: Int,
        x destinationX: Int,
        y destinationY: Int,
        noOverwrite: Bool,
        noOverwriteAgainst: [UInt8]? = nil,
        noOverwritePrior: [UInt8]? = nil,
        clipToTerrain: [UInt8]? = nil,
        originalTerrain: (initialMask: [UInt8], current: NeoLemmixTerrain)? = nil,
        canvasWidth: Int,
        canvasHeight: Int,
        pixelScale: Int = 1,
        over destination: inout [UInt8]
    ) {
        let region = SceneRasterContext.region(width: canvasWidth * pixelScale, height: canvasHeight * pixelScale)
        guard region.intersects(x: destinationX * pixelScale, y: destinationY * pixelScale, width: width * pixelScale, height: height * pixelScale) else { return }
        let sourceScale = source.count == width * height * 16 ? 2 : 1
        guard width > 0, height > 0, source.count == width * height * 4 * sourceScale * sourceScale else { return }
        for sourceY in 0..<height * pixelScale {
            let canvasY = destinationY * pixelScale + sourceY
            guard canvasY >= 0, canvasY < canvasHeight * pixelScale else { continue }
            for sourceX in 0..<width * pixelScale {
                let canvasX = destinationX * pixelScale + sourceX
                guard canvasX >= 0, canvasX < canvasWidth * pixelScale else { continue }
                let sourceOffset = ((sourceY * sourceScale / pixelScale) * width * sourceScale + sourceX * sourceScale / pixelScale) * 4
                guard source[sourceOffset + 3] > 0 else { continue }
                guard let destinationOffset = region.offset(x: canvasX, y: canvasY) else { continue }
                if let clipToTerrain, clipToTerrain[destinationOffset + 3] == 0 { continue }
                if let originalTerrain {
                    let index = (canvasY / pixelScale) * canvasWidth + canvasX / pixelScale
                    let current = originalTerrain.current
                    if originalTerrain.initialMask[index] == 0 || current.solidMask[index] == 0
                        || (current.constructionShadeMask?[index] ?? 0) != 0
                        || (current.stonerSourceMask?[index] ?? 0) != 0 { continue }
                }
                if noOverwrite {
                    let alphaOffset = destinationOffset + 3
                    let occupied = noOverwritePrior?[safe: alphaOffset]
                        ?? destination[alphaOffset]
                    if occupied > 0
                        || (noOverwriteAgainst?[safe: alphaOffset] ?? 0) > 0 { continue }
                }
                compositePixel(source, at: sourceOffset, over: &destination, at: destinationOffset)
            }
        }
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#if os(macOS)
import AppKit
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

/// Maps between level pixels and view points for a scrolled, zoomed playfield.
struct Viewport: Equatable {
  var scrollX = 0.0
  var scrollY = 0.0
  var zoom = 3.0
  var levelSize = CGSize(width: 1, height: 1)
  var viewSize = CGSize(width: 1, height: 1)
  var cameraMagnification: CGFloat = 1
  var cameraAnchor = CGPoint.zero

  /// Level pixels visible across the view.
  var visibleSize: CGSize {
    CGSize(width: viewSize.width / zoom, height: viewSize.height / zoom)
  }

  var maximumScrollX: Double { max(0, levelSize.width - visibleSize.width) }
  var maximumScrollY: Double { max(0, levelSize.height - visibleSize.height) }

  mutating func clamp() {
    if cameraMagnification > 1.0001 {
      let first = CGPoint(x: cameraAnchor.x * (1 - 1 / cameraMagnification),
                          y: cameraAnchor.y * (1 - 1 / cameraMagnification))
      let offset = contentOffset
      scrollX = CursorCamera.clampedOrigin(scrollX,
        sourceMinimum: (first.x - offset.x) / zoom,
        sourceMaximum: (first.x + viewSize.width / cameraMagnification - offset.x) / zoom,
        levelMinimum: 0, levelMaximum: levelSize.width)
      scrollY = CursorCamera.clampedOrigin(scrollY,
        sourceMinimum: (first.y - offset.y) / zoom,
        sourceMaximum: (first.y + viewSize.height / cameraMagnification - offset.y) / zoom,
        levelMinimum: 0, levelMaximum: levelSize.height)
      return
    }
    scrollX = min(max(0, scrollX), maximumScrollX)
    scrollY = min(max(0, scrollY), maximumScrollY)
  }

  mutating func scroll(dx: Double, dy: Double) {
    scrollX += dx
    scrollY += dy
    clamp()
  }

  mutating func center(on x: Double) {
    scrollX = x - visibleSize.width / 2
    clamp()
  }

  /// Centers the level when it does not fill the view.
  ///
  /// Classic levels are 160 pixels tall, so at most zoom levels they leave
  /// space above and below.
  var contentOffset: CGPoint {
    let drawn = CGSize(width: levelSize.width * zoom, height: levelSize.height * zoom)
    return CGPoint(
      x: drawn.width < viewSize.width ? (viewSize.width - drawn.width) / 2 : 0,
      y: drawn.height < viewSize.height ? (viewSize.height - drawn.height) / 2 : 0)
  }

  /// Converts a view point to level pixels. The view is flipped, so both
  /// coordinate systems increase downward.
  func levelPoint(from viewPoint: CGPoint) -> CGPoint {
    let offset = contentOffset
    return CGPoint(
      x: scrollX + (viewPoint.x - offset.x) / zoom,
      y: scrollY + (viewPoint.y - offset.y) / zoom)
  }

  func viewPoint(fromLevel point: CGPoint) -> CGPoint {
    let offset = contentOffset
    return CGPoint(
      x: (point.x - scrollX) * zoom + offset.x,
      y: (point.y - scrollY) * zoom + offset.y)
  }

  var visibleLevelRect: CGRect {
    CGRect(x: scrollX, y: scrollY, width: visibleSize.width, height: visibleSize.height)
  }
}

/// What the screen is showing between levels.
enum GamePhase: Equatable {
  case briefing
  case playing
  case results
}

enum ReticleState { case unavailable, eligible, assigned, alreadyAssigned }

struct ReticleFeedback {
  private(set) var successUntil: TimeInterval = 0
  private var orangeUntil: TimeInterval = 0
  private var lastDuplicate: String?
  private var orangeAllowedAt: TimeInterval = 0
  mutating func assigned(now: TimeInterval) { successUntil = now + 0.10 }
  mutating func state(eligible: Bool, duplicate: String?, now: TimeInterval) -> ReticleState {
    if now < successUntil { return .assigned }
    if eligible { lastDuplicate = nil; return .eligible }
    if let duplicate, duplicate != lastDuplicate {
      lastDuplicate = duplicate
      if now >= orangeAllowedAt { orangeUntil = now + 0.08; orangeAllowedAt = now + 0.25 }
    } else if duplicate == nil { lastDuplicate = nil }
    return duplicate != nil && now < orangeUntil ? .alreadyAssigned : .unavailable
  }
  var nextChange: TimeInterval { max(successUntil, orangeUntil) }
}

@MainActor final class PlayfieldView: NSView, HotSeatGhostRendering, GameLoadingIntroHost {
  private(set) var presentationRevision: UInt64 = 0
  override var needsDisplay: Bool {
    get { super.needsDisplay }
    set { if newValue { presentationRevision &+= 1 }; super.needsDisplay = newValue }
  }

  var hdEffectsEnabled = true {
    didSet {
      if oldValue != hdEffectsEnabled { sceneTick = nil }
      if !hdEffectsEnabled {
        speedTrails.reset(); hdrBirths.removeAll(); hdrFlashes.removeAll(); hdrOverlay?.clear()
      }
      needsDisplay = true
    }
  }
  var staticHomeScreen = false
  var menuMotionReduced: Bool {
    reduceMotion || (staticHomeScreen && isHomeScreen) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }
  var reduceMotion = false {
    didSet {
      if reduceMotion { speedTrails.reset(); precisionZoomAnimation.finish() }
      needsDisplay = true
    }
  }
  var reduceFlashes = false {
    didSet {
      if reduceFlashes { hdrBirths.removeAll(); hdrFlashes.removeAll(); hdrOverlay?.clear() }
      needsDisplay = true
    }
  }
  let startCountdown = FreshLevelCountdown()
  var gameplayCursorStyle: GameplayCursorStyle = .modern { didSet { needsDisplay = true } }
  var showClassicSkillBackpacks = true { didSet { needsDisplay = true } }
  var showReticleCount = false
  var lemmingSelectionStyle: LemmingSelectionStyle = .modern { didSet { needsDisplay = true } }
    var skillCursorIconSize: SkillCursorIconSize = .one
    var favorApproachingLemmings = true
    var favorBombBlockers = true
    var favorBuilders = true
  var speedMultiplier: Double = 3 { didSet { speedTrails.multiplier = speedMultiplier } }
  var isFastForward = false
  private let speedTrails = SpeedTrails()
  private var rewindCueStartedAt: TimeInterval?
  private var rewindCueUntil: TimeInterval = 0
  private var rewindOriginTick = 0
  private var rewindCurrentTick = 0
  private var rewindCueTask: Task<Void, Never>?
  private var hdrOverlay: ExplosionHDRView?
  private(set) var selectionEffect: LemmingSelectionEffect?
  private var selectionFade = SelectionFade<Int>()
  private var directionPulse = SelectionDirectionPulse()
  private var obviousDirectionPulse = SelectionDirectionPulse()
  private var selectionOpacity: CGFloat = 1
  private var selectionWasFading = false
  func advanceSelectionFade(at now: Double) {
    let fading = selectionFade.isFading(at: now)
    if fading || selectionWasFading {
      if presentsHDR { needsDisplay = true }
      else {
        if let sample = selectionFade.sample(at: now) { selectionEffect?.opacity = sample.opacity }
        else { selectionEffect = nil }
      }
    }
    selectionWasFading = fading
  }
  private(set) var rescueAuras: [LemmingSelectionEffect] = []
  private(set) var hdrFlashes: [ExplosionFlash] = []
  private var displayedHDRFlashes: [ExplosionFlash] {
    hdrFlashes.map { .init(rect: precisionLens.display($0.rect), strength: $0.strength,
      expiresAt: $0.expiresAt, tint: $0.tint) }
  }
  private var hdrBirths: [Int:(tick:Int,expires:TimeInterval)] = [:]
  private var hdrLastTick = 0
  var presentsHDR = true {
    didSet {
      if oldValue != presentsHDR { sceneTick = nil; needsDisplay = true }
      hdrOverlay?.isHidden = !presentsHDR
      hdrOverlay?.update(presentsHDR ? displayedHDRFlashes : [],force:true)
    }
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window != nil, hdrOverlay == nil {
      let overlay = ExplosionHDRView(frame:bounds)
      overlay.autoresizingMask = [.width,.height]
      overlay.isHidden = !presentsHDR
      addSubview(overlay)
      hdrOverlay = overlay
    }
    hdrOverlay?.update(presentsHDR ? displayedHDRFlashes : [],force:true)
  }
  /// Lines drawn over the level before it starts or after it ends.
  private let accessibleElements = GameAccessibleElements()
  override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? { accessibleControls(owner: self) }
  func accessibleControls(owner: NSView, transform: (CGRect) -> CGRect = { $0 }) -> [Any] {
    guard phase != .playing else {
      let text = L10n.text("Game playfield") + (turnInitials.map { ". " + L10n.text("\($0)'s turn") } ?? "")
        + (precisionStatus.accessibility.isEmpty ? "" : ". " + precisionStatus.accessibility)
        + (deathCountdownAccessibilityText.isEmpty ? "" : ". " + deathCountdownAccessibilityText)
      let rewind = rewindCueIsVisible ? RewindCue(currentTick: rewindCurrentTick, originTick: rewindOriginTick,
        ticksPerSecond: Double(session?.ticksPerSecond ?? ClassicDOSRules.ticksPerSecond)) : nil
      let score = crtAttemptScore.map { ". " + AttemptScoreText.total($0) } ?? ""
      let status = text + score + (rewind.map { ". " + $0.accessibilityLabel } ?? "")
      return [accessibleElements.element(id: "status", owner: owner, label: status, frame: transform(bounds))]
    }
    var items: [Any] = []
    let home = usesHomeLayout ? homeOverlay() : nil
    func visibleFrame(_ frame: CGRect) -> CGRect { home == nil ? frame : frame.intersection(homeViewport) }
    if let overlayTitle {
      let titleFrame = home.map { homeFrame($0.layout.heading, scale: $0.scale, layout: $0.layout) } ?? bounds
      let rect = visibleFrame(titleFrame)
      if !rect.isEmpty {
        items.append(accessibleElements.element(id: "title", owner: owner,
          label: overlayHomePlay ? home?.page.title ?? overlayTitle : overlayTitle, frame: transform(rect)))
      }
    }
    if let rect = overlaySettingsButtonFrame().map(visibleFrame), !rect.isEmpty {
      items.append(accessibleElements.element(
        id: "settings", owner: owner, label: L10n.text("Settings"), frame: transform(rect)
      ) { [weak self] in self?.onSettings?() })
    }
    if let rect = overlayUpdateButtonFrame().map(visibleFrame), !rect.isEmpty, let label = overlayAvailableUpdate {
      items.append(accessibleElements.element(id: "update", owner: owner,
        label: L10n.text("\(label). Show update and release notes"), frame: transform(rect)) { [weak self] in self?.onUpdate?() })
    }
    let rowOrder = home.map { home in
      home.layout.targets.compactMap { target in home.page.rows.firstIndex { $0.id == target.action.id } }
    } ?? Array(overlayLines.indices)
    for index in rowOrder {
      if index == overlayHomeLeadingCount, let home, let heading = home.layout.rowHeadings.first {
        let rect = visibleFrame(homeFrame(heading.1, scale: home.scale, layout: home.layout))
        if !rect.isEmpty {
          items.append(accessibleElements.element(id: "games-heading", owner: owner, label: heading.0, frame: transform(rect)))
        }
      }
      let rect = visibleFrame(overlayLineRects.indices.contains(index) ? overlayLineRects[index] : bounds)
      if rect.isEmpty { continue }
      let actionable = overlayHighlight != nil || overlayRetryLine == index || overlayReplayLine == index
      let action: (() -> Void)? = actionable ? { [weak self] in
        guard let self else { return }
        if self.overlayRetryLine == index { self.onRetry?() }
        else if self.overlayReplayLine == index { self.onReplay?(false) }
        else { self.onSelectOverlayLine?(index) }
      } : nil
      items.append(accessibleElements.element(id: "line-\(index)", owner: owner, label: overlayLines[index], frame: transform(rect), press: action))
    }
    if let home, let initials = overlayProfileInitials {
      let rect = visibleFrame(homeFrame(home.layout.initials, scale: home.scale, layout: home.layout))
      if !rect.isEmpty {
        items.append(accessibleElements.element(id: "home-players", owner: owner,
          label: home.page.homeNextPlayerName.map { L10n.text("Active players: \(initials). Next: \($0)") }
            ?? L10n.text("Active players: \(initials)"), frame: transform(rect)))
      }
    }
    if let overlaySavedCounts {
      items.append(accessibleElements.element(id: "saved-counts", owner: owner,
        label: overlaySavedCounts, frame: transform(overlaySavedCountsFrame(overlayLayout()))))
    }
    if overlayHighlight == nil {
      let rect = handoverButtons.count == 2 && overlayHandoverRetryTitle != nil ? handoverButtons[1] : bounds
      items.append(accessibleElements.element(id: "continue", owner: owner, label: overlayHandoverRetryTitle == nil ? L10n.text("Continue") : L10n.text("Begin level"), frame: transform(rect)) { [weak self] in self?.onAdvancePhase?() })
    }
    if let title = overlayHandoverRetryTitle, let rect = handoverButtons.first {
      items.append(accessibleElements.element(id: "handover-retry", owner: owner, label: title, frame: transform(rect)) { [weak self] in self?.onHandoverRetry?() })
    }
    for button in overlayFooterButtons {
      let rect = visibleFrame(button.frame)
      if rect.isEmpty { continue }
      items.append(accessibleElements.element(id: "footer-\(button.action.rawValue)", owner: owner,
        label: button.action.accessibilityLabel, frame: transform(rect)) { [weak self] in
        self?.activateFooterButton(button.action)
      })
    }
    return items
  }
  var overlayTitle: String? {
    didSet {
      overlayTurnInitials = nil; overlayHandoverRetryTitle = nil
      if overlayTitle != L10n.text("LEMMINGS") { homeScrollOffset = 0; homePreviousSelection = nil }
    }
  }
  var overlayTurnInitials: String?
  var overlayHandoverRetryTitle: String?
  var onHandoverRetry: (() -> Void)?
  private var handoverButtons: [CGRect] = []
  var overlayLines: [String] = []
  var overlayHomeLeadingCount = 1
  var overlayHomeTitles: [String] = []
  var overlayHomeGameCaptions: [Int: [GameFrontEnd.TextRun]] = [:]
  var overlayHomeIcons: [Int: GameFrontEnd.Action.Icon] = [:]
  var overlayHomeLogos: [Int: GameFrontEnd.GameLogo] = [:]
  private var homeScrollOffset: CGFloat = 0
  private var homePreviousSelection: Int?
  private var homePreviousViewport = CGSize.zero
  var overlaySavedCounts: String?
  var overlayFooter: String? { didSet { overlayProfileInitials = nil } }
  var overlayProfileInitials: String?
  var overlayNextPlayerIndex: Int?
  var onProfiles: (() -> Void)?
  var onRecords: (() -> Void)?
  var onLeaderboards: (() -> Void)?
  var onPlaylists: (() -> Void)?
  /// The title screen shows Play: routes and games under a Play heading, with Back to Home.
  var overlayHomePlay = false {
    didSet {
      if overlayHomePlay != oldValue {
        homeScrollOffset = 0
        homePreviousSelection = nil
      }
    }
  }
  var onCreatorSpotlight: (() -> Void)?
  var onHomeBack: (() -> Void)?
  var overlayShowsSettingsButton = false
  var onSettings: (() -> Void)?
  var overlayAvailableUpdate: String?
  var overlayUpdateIsBusy = false
  var onUpdate: (() -> Void)?
    private enum OverlayFooterAction: String {
        case profiles = "players"
        case records
        case leaderboards
        case playlists
        case creatorSpotlights
        case homeBack

        var accessibilityLabel: String {
            switch self {
            case .profiles: return L10n.text("Player profiles")
            case .records: return L10n.text("Records")
            case .leaderboards: return L10n.text("Leaderboards")
            case .playlists: return L10n.text("Collections")
            case .creatorSpotlights: return MobileHomeArt.creatorSpotlightAction.title
            case .homeBack: return L10n.text("Back")
            }
        }
    }
    private var overlayFooterButtons: [(action: OverlayFooterAction, frame: CGRect)] = []
    private func activateFooterButton(_ action: OverlayFooterAction) {
        switch action {
        case .profiles: onProfiles?()
        case .records: onRecords?()
        case .leaderboards: onLeaderboards?()
        case .playlists: onPlaylists?()
        case .creatorSpotlights: onCreatorSpotlight?()
        case .homeBack: onHomeBack?()
        }
    }
  /// Which overlay line is currently chosen, when the screen offers a choice.
  var overlayHighlight: Int?
  /// Marches real lemmings along the foot of the screen.
  var overlayShowsLemmings = false
  /// The hot seat player holding the Mac. Nil in solo play, where there is
  /// nobody to tell apart and the badge would only be clutter. The game pushes
  /// this in every frame, so ending a hot seat or passing the turn cannot leave
  /// a stale name on screen. It is passed in rather than read from the record
  /// store because this view is also compiled on its own by the draw tests.
  var turnInitials: String? { didSet { if oldValue != turnInitials { needsDisplay = true } } }
  var turnPortrait: Int? { didSet { if oldValue != turnPortrait { needsDisplay = true } } }
  private var turnSprite: NSImage?
  private var turnSpriteIndex: Int?
  /// Advanced by the run loop so the march animates while a menu is up.
  var overlayFrame = 0
  var phase: GamePhase = .playing {
    didSet {
      if phase != oldValue {
        reticleFeedback = ReticleFeedback(); assignedTarget = nil; displayedTarget = nil; cursorViewPoint = nil
        overlayReplayLine = nil; overlayRetryLine = nil; assignmentHighlight.clearNotice()
      }
      if phase != oldValue { needsDisplay = true; window?.invalidateCursorRects(for: self) }
    }
  }
  var levelImage: CGImage? { didSet { if oldValue !== levelImage { needsDisplay = true } } }
  var imageScale = 1.0
  var macArtwork: ClassicMacArtwork? { didSet { invalidateSprites() } }
  /// Artwork for the menus, which outlives any level.
  ///
  /// A level's artwork is chosen in the settings and is thrown away between
  /// levels. The menus need lettering before a level is loaded and after one
  /// ends, so the front end holds its own reference.
  var interfaceArtwork: ClassicMacArtwork? {
    didSet {
      interfaceRevision = GameArtworkResources.revision
      selectedInterface = interfaceArtwork
        .flatMap(ClassicMacUserInterface.init(artwork:))
        .map(MacInterfaceRenderer.init(interface:))
      needsDisplay = true
    }
  }
  private var interfaceRevision = GameArtworkResources.revision
  private var selectedInterface: MacInterfaceRenderer?
  private var macInterface: MacInterfaceRenderer? {
    interfaceRevision == GameArtworkResources.revision
      ? (selectedInterface ?? GameMenuArtwork.renderer()) : GameMenuArtwork.renderer()
  }

  var macScene: ClassicMacScene? { didSet { invalidateClassicScene() } }
  var classicScene: ClassicRenderedLevel? {
    didSet { invalidateClassicScene() }
  }
  var neoHRArtworkEnabled = false { didSet { sceneTick = nil; invalidateSprites() } }
  private var neoPixelScale: Int { neoMacArtworkEnabled || neoHRArtworkEnabled ? 2 : 1 }
  var neoMacArtworkEnabled = false { didSet { sceneTick = nil; invalidateSprites() } }
  var neoScene: NxlvRenderedLevel? {
    didSet { sceneTick = nil; needsDisplay = true }
  }
  var lixSceneTheme: LixSceneArtwork.Theme = .brick { didSet { invalidateClassicScene() } }
  /// Keeps the starter visible without changing the player's artwork choice.
  var usesLixArtwork: Bool {
    LixArtworkRenderer.shared.isAvailable
      && (GameArtworkSkin.lixEnabled || (classicScene != nil && assets == nil))
  }
  private var sceneUsesLix = false
  private var sceneTick: Int?
  private var sceneTerrainRevision: UInt64?
  private var sceneTerrain: Data?
  /// HDR light on the Mac arrows of the current frame, in scene pixels.
  private var arrowGlints: ClassicMacScene.ArrowGlints?
  private func invalidateClassicScene() {
    sceneTick = nil; sceneTerrainRevision = nil; sceneTerrain = nil; arrowGlints = nil; needsDisplay = true
  }
  #if PERFORMANCE_TESTS
  var sceneRenderSeconds = 0.0
  var terrainRenderCount = 0
  #endif

  private func refreshClassicScene() {
    let usesLix = usesLixArtwork
    guard let classicScene, let session = session as? ClassicSession,
          sceneTick != session.currentTick || sceneTerrainRevision != session.terrainRevision || sceneUsesLix != usesLix else { return }
    if sceneUsesLix != usesLix { sceneTerrain = nil; sceneTerrainRevision = nil }
    sceneUsesLix = usesLix
    if usesLix, let frame = LixArtworkRenderer.shared.sceneFrame(classicScene, simulation: session.simulation, theme: lixSceneTheme),
       let provider = CGDataProvider(data: frame.rgba as CFData),
       let image = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8,
         bitsPerPixel: 32, bytesPerRow: frame.width * 4, space: CGColorSpaceCreateDeviceRGB(),
         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
         decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
      imageScale = Double(frame.pixelScale)
      levelImage = image; arrowGlints = nil
      sceneTick = session.currentTick; sceneTerrainRevision = session.terrainRevision
      return
    }
    #if PERFORMANCE_TESTS
    let sceneStarted = ProcessInfo.processInfo.systemUptime
    defer { sceneRenderSeconds += ProcessInfo.processInfo.systemUptime - sceneStarted }
    #endif
    if sceneTerrain == nil || sceneTerrainRevision != session.terrainRevision {
      sceneTerrain = macScene?.terrainFrame(terrain: session.simulation.terrain)
        ?? ClassicSceneFrame.terrainRGBA(classicScene, terrain: session.simulation.terrain)
      sceneTerrainRevision = session.terrainRevision
      #if PERFORMANCE_TESTS
      terrainRenderCount += 1
      #endif
    }
    let macFrame = macScene.map { scene in
      presentsHDR && hdEffectsEnabled
        ? scene.rgbaWithArrowGlints(simulation: session.simulation, terrain: sceneTerrain)
        : (rgba: scene.rgba(simulation: session.simulation, terrain: sceneTerrain), glints: nil)
    }
    arrowGlints = macFrame?.glints
    let rgba = macFrame?.rgba
      ?? ClassicSceneFrame.rgba(classicScene, simulation: session.simulation, terrain: sceneTerrain)
    imageScale = macScene == nil ? 1 : 2
    let width = macScene?.width ?? classicScene.width
    let height = macScene?.height ?? classicScene.height
    guard let provider = CGDataProvider(data: rgba as CFData),
          let image = CGImage(width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
    levelImage = image
    sceneTick = session.currentTick
  }

  private func refreshNeoScene() {
    guard let neoScene, let session = session as? NeoLemmixSession,
          sceneTick != session.currentTick else { return }
    let stoner = neoSprites?.stonerTerrainPixels()
    let frame = NeoLemmixSceneFrame.frame(
      neoScene,
      terrain: session.simulation.terrain,
      stonerRGBA: stoner?.rgba ?? [],
      stonerWidth: stoner?.width ?? 16,
      stonerHeight: stoner?.height ?? 11,
      zones: session.simulation.configuration.zones,
      disabledZoneIDs: session.simulation.disabledZoneIDs,
      gadgetAnimationFrames: session.simulation.gadgetAnimationFrames,
      secondaryAnimationStates: session.simulation.secondaryAnimationStates,
      tickCount: session.simulation.tickCount,
      entranceOpenTick: session.simulation.configuration.entranceOpenTick,
      splitterDirections: session.simulation.splitterDirections,
      useMacArtwork: neoMacArtworkEnabled, useNeoLemmixHR: neoHRArtworkEnabled,
      includeArrowGlints: presentsHDR && hdEffectsEnabled
    )
    arrowGlints = frame.glints
    guard let provider = CGDataProvider(data: Data(frame.rgba) as CFData),
          let image = CGImage(
            width: neoScene.width * neoPixelScale,
            height: neoScene.height * neoPixelScale,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: neoScene.width * 4 * neoPixelScale,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
          ) else { return }
    imageScale = Double(neoPixelScale)
    levelImage = image
    sceneTick = session.currentTick
  }
  var session: (any GameSession)? {
    didSet { if oldValue !== session { invalidateClassicScene(); reticleFeedback = ReticleFeedback(); assignedTarget = nil; displayedTarget = nil; hdrBirths.removeAll(); hdrLastTick = 0; speedTrails.reset(); selectionFade.reset(); directionPulse.reset(); obviousDirectionPulse.reset(); crowdPresentation.reset() } }
  }
  var failureMoodAmount: CGFloat = 0 { didSet { if oldValue != failureMoodAmount { needsDisplay = true } } }
  var completionGlowAmount: CGFloat = 0 { didSet { if oldValue != completionGlowAmount { needsDisplay = true } } }
  private let rescueDecoration = MacRescueDecoration()
  var showsRescueHaze: Bool {
    (phase == .playing || phase == .results)
      && MacRescueDecoration.showsHaze(amount: completionGlowAmount, enabled: hdEffectsEnabled && !reduceFlashes)
  }
  var assets: ClassicMainDATAssets?
  var neoSprites: NeoLemmixSpriteSet? { didSet { invalidateSprites() } }
  var palette: [ClassicRGBColor] = []
  var viewport = Viewport() { didSet { if oldValue != viewport { needsDisplay = true } } }
  private var precisionLens = AnimatedPrecisionZoomLens()
  private var precisionScroll = PrecisionZoomScrollGesture()
  var scrollWheelZoomEnabled = true
  private let precisionZoomAnimation = PrecisionZoomAnimation()
  var precisionStatus = PrecisionZoomStatus() { didSet { needsDisplay = true } }
  var rewardBadgeRect: CGRect {
    CGRect(origin: CGPoint(x: 12, y: 12), size: precisionStatus.size(scale: bounds.width >= 960 ? 2 : 1))
  }
    var precisionStatusOpacity: CGFloat = 1 { didSet { if oldValue != precisionStatusOpacity { needsDisplay = true } } }
  var deathCountdownText = "" { didSet { if oldValue != deathCountdownText { needsDisplay = true } } }
  var deathCountdownAccessibilityText = ""
  var showsDeathCountdownOverlay = false { didSet { needsDisplay = true } }
  private var crtAttemptScore: AttemptScore? { showsDeathCountdownOverlay ? session?.attemptScore : nil }
  var soundViewport: GameplaySoundViewport {
    let topLeft = viewport.levelPoint(from: precisionLens.source(bounds.origin))
    let bottomRight = viewport.levelPoint(from: precisionLens.source(CGPoint(x: bounds.maxX, y: bounds.maxY)))
    return GameplaySoundViewport(x: topLeft.x, y: topLeft.y,
      width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
  }
  var precisionVisibleLevelRect: CGRect {
    let topLeft = viewport.levelPoint(from: precisionLens.source(bounds.origin))
    let bottomRight = viewport.levelPoint(from: precisionLens.source(CGPoint(x: bounds.maxX, y: bounds.maxY)))
    return CGRect(x: topLeft.x, y: topLeft.y,
      width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
      .intersection(CGRect(origin: .zero, size: viewport.levelSize))
  }
  var precisionAnchor: CGPoint {
    let centre = CGPoint(x: bounds.midX, y: bounds.midY)
    let point = cursorViewPoint ?? window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } ?? centre
    return bounds.contains(point) ? point : centre
  }
  func setPrecisionZoom(_ enabled: Bool, magnification: CGFloat? = nil, at cursor: CGPoint? = nil) {
    let point = cursor.flatMap { bounds.contains($0) ? $0 : nil } ?? precisionAnchor
    precisionZoomAnimation.start(from: precisionLens.magnification, to: enabled ? (magnification ?? 2) : 1,
      reduceMotion: reduceMotion) { [weak self] magnification in
        guard let self else { return }
        let delta = self.precisionLens.transition(toMagnification: magnification, at: point,
          scaleX: self.viewport.zoom, scaleY: self.viewport.zoom)
        self.viewport.cameraMagnification = magnification
        self.viewport.cameraAnchor = point
        self.viewport.scroll(dx: delta.x, dy: delta.y)
        self.onViewportChanged?()
        self.needsDisplay = true
      }
  }
  var onAssign: ((Int) -> Void)?
  var onViewportChanged: (() -> Void)?
  var onPrecisionScroll: ((PrecisionZoomScrollAction, CGPoint) -> Void)?
  /// Called when a click should dismiss a briefing or a result.
  var onAdvancePhase: (() -> Void)?
  var onSelectOverlayLine: ((Int) -> Void)?
  var overlayReplayLine: Int?
  var onReplay: ((Bool) -> Void)?
  var overlayRetryLine: Int?
  var onRetry: (() -> Void)?
  private var overlayLineRects: [CGRect] = []

  private let crowdPresentation = LemmingCrowdPresentation()
  private var spriteCache: [String: NSImage] = [:]
  var hotSeatGhosts: HotSeatGhostPlayback?
  private let hotSeatGhostSprites = ReplayGhostSprites()
  var solutionGhost: ClassicSolutionGhost?
  var ghostSolutionEnabled = false { didSet { needsDisplay = true } }
  private var ghostPixels: [String: CGImage] = [:]
  private var spritePixels: [String: CGImage] = [:]
  private var selectionTargetID: Int?
  private var selectedSprite: (pixels: CGImage, rect: CGRect)?
  private var skillBadgeCache: [Int: NSImage] = [:]
  var usesControllerPointer: Bool { controllerPointer != nil }
  private var controllerPointer: CGPoint?
  func moveControllerPointer(_ dx: Double, _ dy: Double) {
    let p = controllerPointer ?? CGPoint(x: bounds.midX, y: bounds.midY)
    let next = CGPoint(x: max(0, min(bounds.width - 1, p.x + dx * viewport.zoom)),
                       y: max(0, min(bounds.height - 1, p.y + dy * viewport.zoom)))
    handleMove(to: next); controllerPointer = next
  }
  let assignmentHighlight = LemmingFocusHighlight()
  private let assignmentPulse = LemmingAssignmentPulse()
  var selectedSkill: () -> Int = { 0 }
  private var reticleFeedback = ReticleFeedback()
  private var reticleRedraw: Task<Void, Never>?
  private var assignedTarget: Int?

  func didAssign(to id: Int) {
    assignedTarget = id
    assignmentPulse.show(id)
    if !reduceFlashes { reticleFeedback.assigned(now: ProcessInfo.processInfo.systemUptime) }
    needsDisplay = true
    scheduleReticleRedraw()
  }

  private func scheduleReticleRedraw() {
    let remaining = reticleFeedback.nextChange - ProcessInfo.processInfo.systemUptime
    let assignmentRemaining = assignmentPulse.remaining
    let skill = session.flatMap { session in
      session.skills.indices.contains(selectedSkill()) ? session.skills[selectedSkill()] : nil
    }
    let fadingBadge = skillCursorIconSize != .none && skill?.isInfinite == false && skill?.count == 1
    let animatedPointer = cursorViewPoint != nil && !reduceMotion && !reduceFlashes && session != nil
      && (lemmingSelectionStyle == .obvious || fadingBadge)
    let delay = max(remaining, assignmentRemaining, animatedPointer ? 1.0 / 30.0 : 0)
    reticleRedraw?.cancel()
    reticleRedraw = nil
    guard delay > 0 else { return }
    reticleRedraw = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64((delay + 0.005) * 1_000_000_000))
      guard !Task.isCancelled else { return }
      self?.needsDisplay = true
      self?.scheduleReticleRedraw()
    }
  }

  func reticleState(at point: CGPoint, now: TimeInterval) -> ReticleState {
    let target = clickTarget(at: point)
    let eligible = target.map { session?.canAssign(skillIndex: selectedSkill(), to: $0.id) == true } ?? false
    if eligible { return reticleFeedback.state(eligible: true, duplicate: nil, now: now) }
    let skill = selectedSkill()
    let duplicate = session?.lemmings.filter { contains($0, point) }.sorted {
      distanceSquared($0, point) < distanceSquared($1, point)
    }.first { session?.assignmentState(skillIndex: skill, to: $0.id) == .alreadyAssigned }
    return reticleFeedback.state(eligible: eligible, duplicate: duplicate.map { "\($0.id):\(skill)" }, now: now)
  }
  private var displayedTarget: (id: Int, point: CGPoint, time: TimeInterval)?
  var pointerLemmingID: Int? { cursorViewPoint.flatMap { clickTarget(at: viewport.levelPoint(from: precisionLens.source($0)))?.id } }
  var inspectionSelectionAvailable: () -> Bool = { false }
  private var highlightedLemmingID: Int? {
    inspectionSelectionAvailable() ? inspectionPointerID : assignmentHighlight.target ?? pointerLemmingID
  }
  var inspectionPointerID: Int? {
    guard let cursorViewPoint, let session else { return nil }
    let point = viewport.levelPoint(from: precisionLens.source(cursorViewPoint))
    if let id = crowdPresentation.target(at: point, tick: session.currentTick,
      enabled: gameplayCursorStyle == .modern && viewport.zoom > 2 && phase == .playing),
      session.lemmings.contains(where: { $0.id == id }) { return id }
    return LemmingInspectionHover.nearestID(at: point,
      actors: session.lemmings.map { ($0.id, $0.x, $0.y) })
  }
  private var cursorViewPoint: CGPoint?
  private var trackingArea: NSTrackingArea?

  /// Starts the shared timeline badge without capturing the whole playfield.
  func beginRewindCue(at tick: Int) {
    rewindOriginTick = tick
    rewindCurrentTick = tick
    rewindCueStartedAt = ProcessInfo.processInfo.systemUptime
    rewindCueUntil = .infinity
    needsDisplay = true
    scheduleRewindCueRedraw()
  }

  /// Captures actor positions before seeking through history.
  func prepareRewindEffects() {
    speedTrails.prepareRewind(actors: rewindActors)
  }

  private var rewindActors: [SpeedTrails.Actor] {
    (session?.lemmings ?? []).map {
      .init(id: $0.id, position: CGPoint(x: $0.x, y: $0.y), movement: $0.pose.rawValue)
    }
  }

  private var usesTrails: Bool {
    hdEffectsEnabled && !reduceMotion && phase == .playing
      && (isFastForward || (!reduceFlashes && speedTrails.isRewinding)) && MacFXPerformance.shared.allowsSpeedEffects
  }

  /// Updates the transport cue after a deterministic history seek.
  func updateRewindCue(at tick: Int) {
    if tick < rewindCurrentTick, hdEffectsEnabled, !reduceMotion, !reduceFlashes {
      speedTrails.finishRewind(tick: tick, actors: rewindActors) { [weak self] in self?.needsDisplay = true }
    }
    rewindCurrentTick = tick
    needsDisplay = true
  }

  /// Holds the rewind badge for the same brief interval as the sprite echoes.
  func endRewindCue() {
    guard rewindCueStartedAt != nil else { return }
    rewindCueStartedAt = nil
    rewindCueUntil = ProcessInfo.processInfo.systemUptime + 0.16
    needsDisplay = true
    scheduleRewindCueRedraw()
  }

  private func scheduleRewindCueRedraw() {
    rewindCueTask?.cancel()
    guard rewindCueStartedAt != nil || ProcessInfo.processInfo.systemUptime < rewindCueUntil else { return }
    rewindCueTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 33_000_000)
      guard !Task.isCancelled else { return }
      self?.needsDisplay = true
      self?.scheduleRewindCueRedraw()
    }
  }

  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  override func setFrameSize(_ newSize: NSSize) {
    let center = viewport.scrollX + viewport.visibleSize.width / 2
    let hadSize = viewport.viewSize.width > 1
    super.setFrameSize(newSize)
    viewport.viewSize = newSize
    if hadSize { viewport.center(on: center) }
    onViewportChanged?()
  }

  // MARK: - Tracking

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingArea { removeTrackingArea(trackingArea) }
    let area = NSTrackingArea(
      rect: bounds,
      options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
      owner: self)
    addTrackingArea(area)
    trackingArea = area
  }

  override func resetCursorRects() {
    guard phase == .playing else { return }
    addCursorRect(bounds, cursor: GameCursor.gameplayCursor)
  }

  override func cursorUpdate(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if phase != .playing { NSCursor.arrow.set() }
    else if GameCursor.isOverSystemControl(at: point, in: self) { GameCursor.controlCursor(scale: viewport.zoom).set() }
    else { GameCursor.gameplayCursor.set() }
  }

  /// Takes a cursor position directly.
  ///
  /// When the picture is drawn through the tube the events land on that view,
  /// not this one, so a point arrives already converted.
  func handleMove(to point: CGPoint) {
    controllerPointer = nil
    if GameCursor.isOverSystemControl(at: point, in: self) {
      clearPointer()
      if phase == .playing { GameCursor.controlCursor(scale: viewport.zoom).set() } else { NSCursor.arrow.set() }
      return
    }
    if phase == .playing { GameCursor.gameplayCursor.set() }
    assignmentHighlight.clear()
    cursorViewPoint = point
    needsDisplay = true
  }

  /// Takes a click position directly.
  func handleClick(at point: CGPoint) {
    guard phase == .playing else {
      if usesHomeLayout, !homeViewport.contains(point) { return }
      if let rect = overlayUpdateButtonFrame(), rect.contains(point) {
        onUpdate?()
        return
      }
      if let rect = overlaySettingsButtonFrame(), rect.contains(point) {
        onSettings?()
        return
      }
      if overlayHandoverRetryTitle != nil, let index = handoverButtons.firstIndex(where: { $0.contains(point) }) {
        if index == 0 { onHandoverRetry?() } else { onAdvancePhase?() }
        return
      }
      if overlayProfileInitials != nil,
        let button = overlayFooterButtons.first(where: { $0.frame.contains(point) }) {
        activateFooterButton(button.action)
        return
      }
      if let line = overlayRetryLine, overlayLineRects.indices.contains(line), overlayLineRects[line].contains(point) {
        onRetry?(); return
      }
      if let line = overlayReplayLine, overlayLineRects.indices.contains(line), overlayLineRects[line].contains(point) {
        onReplay?(point.x > bounds.midX); return
      }
      if overlayHighlight != nil {
        if let index = overlayLineRects.firstIndex(where: { $0.contains(point) }) { onSelectOverlayLine?(index) }
      } else { onAdvancePhase?() }
      return
    }
    assignmentHighlight.clear()
    cursorViewPoint = point
    let levelPoint = viewport.levelPoint(from: precisionLens.source(point))
    let target = clickTarget(at: levelPoint)
    displayedTarget = nil
    if let target { onAssign?(target.id) }
    needsDisplay = true
  }

  override func mouseMoved(with event: NSEvent) {
    handleMove(to: convert(event.locationInWindow, from: nil))
  }

  override func mouseExited(with event: NSEvent) {
    clearPointer()
  }

  func clearPointer() {
    cursorViewPoint = nil
    displayedTarget = nil
    needsDisplay = true
  }

  /// Level pixels to scroll this frame when the cursor rests near an edge.
  ///
  /// The classic game scrolls while the cursor sits in the outer margin. The
  /// speed rises closer to the edge.
  var edgeScrollDelta: Double? {
    guard let point = cursorViewPoint, bounds.width > 0, bounds.contains(point) else { return nil }
    let margin = 48.0
    if point.x < margin {
      return -((margin - Double(point.x)) / margin) * 8
    }
    if point.x > Double(bounds.width) - margin {
      return ((Double(point.x) - (Double(bounds.width) - margin)) / margin) * 8
    }
    return nil
  }

  var edgeScrollVector: CGPoint? {
    guard let point = cursorViewPoint, bounds.width > 0, bounds.height > 0,
      bounds.contains(point) else { return nil }
    let margin = min(48.0, bounds.height / 2)
    let vertical = point.y < margin ? -(margin - point.y) / margin * 8
      : point.y > bounds.height - margin ? (point.y - bounds.height + margin) / margin * 8 : 0
    return CGPoint(x: edgeScrollDelta ?? 0, y: vertical)
  }

  override func mouseDown(with event: NSEvent) {
    handleClick(at: convert(event.locationInWindow, from: nil))
  }

  override func scrollWheel(with event: NSEvent) {
    handleScroll(event, at: convert(event.locationInWindow, from: nil))
  }

  func handleScroll(_ event: NSEvent, at point: CGPoint?, pansVertically: Bool = true) {
    if usesHomeLayout {
      let home = homeOverlay()
      homeScrollOffset = min(max(0, home.layout.size.height * home.scale - homeViewport.height),
        max(0, homeScrollOffset - event.scrollingDeltaY))
      needsDisplay = true
      return
    }
    if phase == .playing, session?.isComplete == false, let point, bounds.contains(point) {
      switch precisionScroll.handle(event, zoomEnabled: scrollWheelZoomEnabled) {
      case .zoom(let action): onPrecisionScroll?(action, point); return
      case .consumed: return
      case .pan: break
      }
    }
    viewport.scroll(dx: -Double(event.scrollingDeltaX),
      dy: pansVertically ? -Double(event.scrollingDeltaY) : 0)
    onViewportChanged?()
    needsDisplay = true
  }

  /// A small allowance covers sprite edges without reaching across the crowd.
  private static let pickBox = (halfWidth: CGFloat(6), top: CGFloat(14), bottom: CGFloat(5))

  /// Hover and input prefer active skills only when the new assignment is valid.
  func lemming(at point: CGPoint) -> SessionLemming? {
    guard let session else { return nil }
    let skill = selectedSkill()
    let visibleID = crowdPresentation.target(at: point, tick: session.currentTick,
      enabled: gameplayCursorStyle == .modern && viewport.zoom > 2 && phase == .playing)
    let candidates = session.lemmings.filter { contains($0, point) }.sorted {
      if ($0.id == visibleID) != ($1.id == visibleID) { return $0.id == visibleID }
      let a = distanceSquared($0, point), b = distanceSquared($1, point)
      return a == b ? $0.id > $1.id : a < b
    }
    let name = session.skills.indices.contains(skill) ? session.skills[skill].name.lowercased() : ""
    if favorBuilders, name == "builder", !session.isComplete, !session.isNuking,
       session.skills[skill].isInfinite || session.skills[skill].count > 0,
       let builder = candidates.first(where: {
         [.building, .shrugging].contains($0.pose) && session.canAssign(skillIndex: skill, to: $0.id)
       }) {
      return builder
    }
    func eligible(_ actor: SessionLemming) -> Bool { session.canAssign(skillIndex: skill, to: actor.id) }
    if favorBombBlockers, name == "bomber", let blocker = candidates.first(where: { $0.pose == .blocking && eligible($0) }) {
      return blocker
    }
    if favorBuilders, let worker = candidates.first(where: {
      $0.isPerformingSkill && !(name == "bomber" && !favorBombBlockers && $0.pose == .blocking) && eligible($0)
    }) {
      return worker
    }
    guard let nearest = candidates.first(where: eligible) else { return nil }
    if favorApproachingLemmings, nearest.pose == .building {
      // A follower behind the builder can sit outside the click's own pick
      // box, so look for one near the builder instead of near the click.
      let builderPoint = CGPoint(x: CGFloat(nearest.x), y: CGFloat(nearest.y))
      let nearbyFollowers = session.lemmings
        .filter { $0.id != nearest.id && contains($0, builderPoint) && session.canAssign(skillIndex: skill, to: $0.id) }
        .sorted { distanceSquared($0, point) < distanceSquared($1, point) }
      if let follower = nearbyFollowers.first(where: { isApproaching($0, point: point) && isBehind($0, builder: nearest) }) {
        return follower
      }
    }
    if favorApproachingLemmings {
      let wallDirection = LemmingApproachTargeting.wallDirection(x: nearest.x, footY: nearest.y) {
        session.terrainIsSolid(x: $0, y: $1)
      }
      func approaching(_ lemming: SessionLemming) -> Bool {
        LemmingApproachTargeting.isApproaching(x: lemming.x, direction: lemming.facingLeft ? -1 : 1,
          clickX: Double(point.x), wallDirection: wallDirection)
      }
      if !approaching(nearest), let preferred = candidates.first(where: {
        $0.facingLeft != nearest.facingLeft && approaching($0) && eligible($0)
      }) { return preferred }
    }
    return nearest
  }

  /// Whether `point` sits on the side of `lemming` that matches its facing.
  private func isApproaching(_ lemming: SessionLemming, point: CGPoint) -> Bool {
    let direction: CGFloat = lemming.facingLeft ? -1 : 1
    return (point.x - CGFloat(lemming.x)) * direction >= 0
  }

  /// Whether `lemming` follows the builder in the builder's travel direction.
  private func isBehind(_ lemming: SessionLemming, builder: SessionLemming) -> Bool {
    guard lemming.facingLeft == builder.facingLeft else { return false }
    return builder.facingLeft ? lemming.x > builder.x : lemming.x < builder.x
  }

  /// Honour the green target briefly while it walks between display and input.
  func clickTarget(at point: CGPoint) -> SessionLemming? {
    let currentTarget = lemming(at: point)
    if let session, session.skills.indices.contains(selectedSkill()) {
      let name = session.skills[selectedSkill()].name.lowercased()
      if (favorBuilders && (name == "builder" || currentTarget?.isPerformingSkill == true))
        || (favorBombBlockers && name == "bomber") {
        return currentTarget
      }
    }
    if let currentTarget, currentTarget.id == crowdPresentation.target(at: point,
      tick: session?.currentTick ?? -1, enabled: gameplayCursorStyle == .modern && viewport.zoom > 2) {
      return currentTarget
    }
    if let displayedTarget, ProcessInfo.processInfo.systemUptime - displayedTarget.time <= 0.12,
       hypot(point.x - displayedTarget.point.x, point.y - displayedTarget.point.y) <= 2,
       let session, let target = session.lemmings.first(where: { $0.id == displayedTarget.id }),
       distanceSquared(target, point) <= 16 * 16,
       session.canAssign(skillIndex: selectedSkill(), to: target.id),
       !(favorApproachingLemmings && currentTarget.map { $0.facingLeft != target.facingLeft } == true) {
      return target
    }
    return currentTarget
  }

  private func distanceSquared(_ lemming: SessionLemming, _ point: CGPoint) -> CGFloat {
    let dx = CGFloat(lemming.x) - point.x, dy = CGFloat(lemming.y - 5) - point.y
    return dx * dx + dy * dy
  }

  func hasLemming(at point: CGPoint) -> Bool {
    session?.lemmings.contains { contains($0, point) } == true
  }

  private func contains(_ lemming: SessionLemming, _ point: CGPoint) -> Bool {
    let box = Self.pickBox
    let x = CGFloat(lemming.x), y = CGFloat(lemming.y)
    return point.x >= x - box.halfWidth && point.x <= x + box.halfWidth
      && point.y >= y - box.top && point.y <= y + box.bottom
  }

  func invalidateSprites() { spriteCache.removeAll(); spritePixels.removeAll(); ghostPixels.removeAll(); hotSeatGhostSprites.clear(); needsDisplay = true }

  // MARK: - Drawing

  var loadingIntroBackdrop: GameLoadingIntroBackdrop? {
    didSet {
      if loadingIntroBackdrop != nil {
        selectionEffect = nil
        hdrFlashes.removeAll(keepingCapacity: true)
        hdrOverlay?.setArrowGlints(nil, in: bounds)
        hdrOverlay?.update([])
        rescueDecoration.hideHaze()
      }
      needsDisplay = true
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    if let loadingIntroBackdrop {
      loadingIntroBackdrop.draw(in: bounds)
      if phase != .playing { drawOverlay() }
      return
    }
    selectionEffect = nil
    let obviousID = lemmingSelectionStyle == .obvious && phase == .playing && !GameCursor.gameplaySuppressed ? highlightedLemmingID : nil
    let obviousDirection = session?.lemmings.first(where: { $0.id == obviousID }).map { $0.facingLeft ? -1 : 1 } ?? 0
    let obviousPulseTime = obviousDirectionPulse.elapsed(target: obviousID, direction: obviousDirection, at: ProcessInfo.processInfo.systemUptime)
    defer {
      if phase == .playing { startCountdown.draw(in: bounds) }
      if let id = obviousID, let lem = session?.lemmings.first(where: { $0.id == id && Self.canHighlight($0) }) {
        LemmingSelectionGlow.draw(at: precisionLens.display(viewport.viewPoint(fromLevel: CGPoint(x: lem.x, y: lem.y - 6))),
          scale: viewport.zoom, tint: assignmentHighlight.target == nil ? .systemGreen : .systemYellow, animated: !reduceMotion && !reduceFlashes,
          direction: lem.facingLeft ? -1 : 1, pulseTime: obviousPulseTime)
      }
      if presentsHDR, let selectionEffect {
        LemmingSelectionRenderer.draw(selectionEffect)
      }
    }
    updateSpeedTrails()
    hdrFlashes.removeAll(keepingCapacity:true)
    let tick = session?.currentTick ?? 0
    if tick < hdrLastTick { hdrBirths.removeAll(); selectionFade.reset(); directionPulse.reset(); obviousDirectionPulse.reset() }
    hdrLastTick = tick
    defer {
      hdrOverlay?.setArrowGlints(presentsHDR && hdEffectsEnabled && phase == .playing && !usesHomeLayout
        && levelImage != nil ? arrowGlints : nil, in: arrowGlintRect())
      hdrOverlay?.update(presentsHDR ? displayedHDRFlashes : [])
    }
    refreshClassicScene()
    refreshNeoScene()
    // Fill the view's own area, not the dirty rectangle. AppKit passes a
    // rectangle that can cover the whole window, because these views share one
    // backing layer.
    NSColor.black.setFill()
    bounds.fill()

    // A menu can appear before any level is loaded, so the overlay must not
    // depend on there being a picture behind it.
    if let levelImage, !usesHomeLayout {
      viewport.viewSize = bounds.size
      viewport.levelSize = CGSize(width: Double(levelImage.width) / imageScale, height: Double(levelImage.height) / imageScale)
      viewport.clamp()

      NSGraphicsContext.current?.imageInterpolation = .none
      if phase != .playing, overlayShowsLemmings {
        // The backdrop behind a menu is decoration, not a view onto a level,
        // so it ignores the viewport. Feeding zoom into the crop width and the
        // scroll position into the crop origin made zooming on a menu move the
        // picture sideways, and change its size only past a threshold.
        // The picture fills the height and is centred on its own width.
        let scale = bounds.height / CGFloat(levelImage.height)
        let width = min(CGFloat(levelImage.width), bounds.width / scale)
        let x = (CGFloat(levelImage.width) - width) / 2
        if let cropped = levelImage.cropping(to: CGRect(x: x, y: 0,
          width: width, height: CGFloat(levelImage.height))) {
          NSImage(cgImage: cropped, size: .zero).draw(in: bounds, from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
      } else {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        precisionLens.applyToCurrentGraphicsContext()
        drawLevel(levelImage)
        drawHotSeatGhosts()
        drawSolutionGhost()
        speedTrails.draw(enabled: usesTrails, in: bounds) { drawLemmings() }
        NSGraphicsContext.restoreGraphicsState()
      }
      if let context = NSGraphicsContext.current?.cgContext {
        rescueDecoration.drawCue(in: self, rect: bounds, amount: completionGlowAmount, context: context,
                                 showsHaze: showsRescueHaze)
      }
      FailureMoodOverlay.draw(in: bounds, amount: failureMoodAmount)
      let rewindBottom = drawRewindCue()
      if phase == .playing {
        drawTurnBadge(); drawCursor()
        let zoomBadgeSize = precisionStatus.draw(at: CGPoint(x: 12, y: 12),
          scale: bounds.width >= 960 ? 2 : 1, opacity: precisionStatusOpacity)
        var noticeY = max(12 + zoomBadgeSize.height + 4, rewindBottom)
        if showsDeathCountdownOverlay {
          let points = crtAttemptScore.map { AttemptScoreText.hud(String($0.total)) } ?? ""
          let readout = [deathCountdownText, points].filter { !$0.isEmpty }.joined(separator: "   ")
          if !readout.isEmpty {
            GameTypography.annotation(readout, at: CGPoint(x: 12, y: noticeY), palette: .blue)
            noticeY += 20
          }
        }
        assignmentHighlight.drawNotice(at: CGPoint(x: 12, y: noticeY))
      }
    } else {
      rescueDecoration.hideHaze()
    }
    if phase != .playing { drawOverlay() }
  }

  /// Dims the level and shows the briefing or the result over it.
  ///
  /// The original put these on their own screens. Keeping the level visible
  /// behind them means the player can already read the terrain while the
  /// briefing is up, which is the one thing the original made you wait for.
  /// A colour from the level palette, so menus and levels share one table.
  ///
  /// Using system colours here is what makes a menu read as an application
  /// rather than as the game. Everything on screen comes from the same
  /// sixteen entries the terrain uses.
  private func paletteColor(_ index: Int, fallback: NSColor) -> NSColor {
    guard palette.indices.contains(index) else { return fallback }
    let entry = palette[index]
    return NSColor(
      calibratedRed: CGFloat(entry.red) / 255,
      green: CGFloat(entry.green) / 255,
      blue: CGFloat(entry.blue) / 255,
      alpha: 1)
  }

  private struct OverlayLayout {
    let scale: CGFloat
    let rowHeight: CGFloat
    let rowHeights: [CGFloat]
    let headerHeight: CGFloat
    let board: CGRect
  }

  private(set) var homeBackdropImage: CGImage?
  private var homeBackdropReveal: GameHomeBackdropReveal?
  var homeBackdropIsRevealing: Bool {
    usesHomeLayout && !menuMotionReduced && homeBackdropReveal?.frame(at: homeBackdropElapsed) != nil
  }
  private var homeBackdropStart = CGPoint.zero
  private var homeBackdropGoal: CGPoint?
  private(set) var homeBackdropElapsed: TimeInterval = 0

  func setHomeBackdrop(_ bitmap: LevelPreviewBitmap) {
    guard let provider = CGDataProvider(data: bitmap.rgba as CFData),
      let image = CGImage(width: bitmap.width, height: bitmap.height, bitsPerComponent: 8,
        bitsPerPixel: 32, bytesPerRow: bitmap.width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
    homeBackdropImage = image
    homeBackdropReveal = menuMotionReduced ? nil : GameHomeBackdropReveal(image: image)
    homeBackdropStart = bitmap.start
    homeBackdropGoal = bitmap.goal
    homeBackdropElapsed = 0
    needsDisplay = true
  }

  func advanceHomeBackdrop(seconds: TimeInterval) {
    guard usesHomeLayout, !menuMotionReduced else { return }
    let elapsed = max(0, seconds)
    homeBackdropElapsed += homeBackdropReveal == nil ? elapsed : min(0.25, elapsed)
    if homeBackdropReveal?.frame(at: homeBackdropElapsed) == nil { homeBackdropReveal = nil }
  }

  /// Ease from the opening view towards the exit and back, at no more than three level pixels per second.
  func homeBackdropSource(at elapsed: TimeInterval) -> CGRect? {
    guard let image = homeBackdropImage else { return nil }
    let scale = max(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
    let size = CGSize(width: min(CGFloat(image.width), bounds.width / scale),
      height: min(CGFloat(image.height), bounds.height / scale))
    func origin(_ point: CGPoint) -> CGPoint {
      CGPoint(x: min(max(0, point.x - size.width / 2), CGFloat(image.width) - size.width),
        y: min(max(0, point.y - size.height / 2), CGFloat(image.height) - size.height))
    }
    let start = origin(homeBackdropStart)
    let goal = origin(homeBackdropGoal ?? homeBackdropStart)
    let distance = hypot(goal.x - start.x, goal.y - start.y)
    let duration = max(60, distance * .pi / 6)
    let amount = (1 - cos(max(0, elapsed) * .pi / duration)) / 2
    return CGRect(x: start.x + (goal.x - start.x) * amount,
      y: start.y + (goal.y - start.y) * amount, width: size.width, height: size.height)
  }

  private func drawHomeBackdrop() {
    if let loadingIntroBackdrop {
      loadingIntroBackdrop.draw(in: bounds)
      return
    }
    guard let image = homeBackdropImage, let source = homeBackdropSource(at: homeBackdropElapsed) else { return }
    if menuMotionReduced { homeBackdropReveal = nil }
    let artwork = homeBackdropReveal?.frame(at: homeBackdropElapsed) ?? image
    let scale = bounds.width / source.width
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: bounds).addClip()
    NSGraphicsContext.current?.imageInterpolation = .none
    NSImage(cgImage: artwork, size: .zero).draw(in: CGRect(x: -source.minX * scale, y: -source.minY * scale,
      width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale),
      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSColor.black.withAlphaComponent(0.28).setFill(); bounds.fill()
    NSGraphicsContext.restoreGraphicsState()
  }

  private var isHomeScreen: Bool { overlayTitle == L10n.text("LEMMINGS") && overlayProfileInitials != nil }
  private var usesHomeLayout: Bool { isHomeScreen && macInterface != nil }
  private var homeViewport: CGRect {
    CGRect(x: 0, y: 0, width: bounds.width,
      height: max(1, bounds.height - (overlayShowsLemmings ? 64 : 0) - (overlaySavedCounts == nil ? 0 : 44)))
  }
  private func homeOverlay() -> (page: GameFrontEnd.Page, layout: GameFrontEnd.Layout, scale: CGFloat) {
    let rows = overlayLines.enumerated().map { index, title in
      let gameCaption = overlayHomeGameCaptions[index]
      var action = GameFrontEnd.Action((index < overlayHomeLeadingCount ? "home." : "family.") + String(index),
        overlayHomeTitles.indices.contains(index) ? overlayHomeTitles[index] : title,
        primary: index == 0, selected: index == overlayHighlight, gameLogo: overlayHomeLogos[index], icon: overlayHomeIcons[index])
      action.titleRuns = gameCaption ?? GameSemanticText.resume(title)
      if action.primary {
        if action.titleRuns.count == 1 {
          action.titleRuns = GameSemanticText.title(title)
        } else {
          action.titleRuns[0].palette = .green
        }
      }
      return action
    }
    // Home's destinations are rows. Play keeps Back and Collections. Settings stays in the header.
    var footer: [GameFrontEnd.Action] = overlayHomePlay
      ? [.init("homeBack", L10n.text("Back")), .init("playlists", L10n.text("Collections"))] : []
    if overlayHomePlay, onCreatorSpotlight != nil { footer.append(MobileHomeArt.creatorSpotlightAction) }
    if overlayShowsSettingsButton { footer.append(.init("settings", L10n.text("Settings"))) }
    if overlayAvailableUpdate != nil, overlayShowsSettingsButton { footer.append(.init("whatsNew", L10n.text("Update"))) }
    for index in footer.indices {
      footer[index].selected = overlayHighlight == rows.count + index
      footer[index].busy = footer[index].id == "whatsNew" && overlayUpdateIsBusy
    }
    var page = GameFrontEnd.Page(title: overlayHomePlay ? L10n.text("Play") : L10n.text("Lemmings"),
      home: !overlayHomePlay, rows: rows, footer: footer,
      homeInitials: overlayHomePlay ? "" : overlayProfileInitials ?? "")
    page.gameLibrary = overlayHomePlay
    page.macTitleMenu = true
    page.homeNextPlayerIndex = overlayHomePlay ? nil : overlayNextPlayerIndex
    let viewport = homeViewport
    let playFont = overlayHomePlay ? macInterface?.font(.small) : nil
    if viewport.width >= 880, viewport.height >= 500 {
      if overlayHomePlay { page.macPlayCaptionScale = 0.5 }
      let layout = GameFrontEnd.layout(page, width: min(740, viewport.width / 2), minimumHeight: viewport.height / 2,
        macPlayFont: playFont)
      if overlayHomePlay || layout.size.height <= viewport.height / 2 { return (page, layout, 2) }
    }
    return (page, GameFrontEnd.layout(page, width: min(740, viewport.width), minimumHeight: viewport.height,
      macPlayFont: playFont), 1)
  }
  private func homeFrame(_ frame: CGRect, scale: CGFloat, layout: GameFrontEnd.Layout) -> CGRect {
    return frame.applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(
      dx: floor((bounds.width - layout.size.width * scale) / 2),
      dy: max(0, floor((homeViewport.height - layout.size.height * scale) / 2)) - homeScrollOffset)
  }
  var homeActionCount: Int { usesHomeLayout ? homeOverlay().layout.targets.count : overlayLines.count }
  func activateHomeSelection(_ index: Int) -> Bool {
    guard usesHomeLayout else { return false }
    let home = homeOverlay()
    let footerIndex = index - home.page.rows.count
    guard home.page.footer.indices.contains(footerIndex) else { return false }
    let id = home.page.footer[footerIndex].id
    if let action = OverlayFooterAction(rawValue: id) {
        activateFooterButton(action)
        return true
    }
    switch id {
    case "settings": onSettings?()
    case "whatsNew": onUpdate?()
    default: return false
    }
    return true
  }
  func homeSelection(from index: Int, direction: String) -> Int? {
    guard usesHomeLayout else { return nil }
    let home = homeOverlay()
    let rows = (home.page.rows + home.page.footer).compactMap { row in home.layout.targets.first { $0.action.id == row.id } }
    guard rows.indices.contains(index) else { return nil }
    let current = rows[index].frame
    let candidates = rows.indices.filter { candidate in
      let frame = rows[candidate].frame
      switch direction {
      case "left": return frame.minY == current.minY && frame.midX < current.midX
      case "right": return frame.minY == current.minY && frame.midX > current.midX
      case "up": return frame.minY < current.minY
      case "down": return frame.minY > current.minY
      default: return false
      }
    }
    return candidates.min { left, right in
      let a = rows[left].frame, b = rows[right].frame
      if direction == "up" || direction == "down", a.minY != b.minY {
        return abs(a.minY - current.minY) < abs(b.minY - current.minY)
      }
      let leftDistance = abs(a.midX - current.midX), rightDistance = abs(b.midX - current.midX)
      return abs(leftDistance - rightDistance) < 0.5 ? left < right : leftDistance < rightDistance
    } ?? index
  }
  private func drawHomeOverlay() {
    guard let macInterface, let context = NSGraphicsContext.current?.cgContext else { return }
    let home = homeOverlay()
    homeScrollOffset = min(max(0, home.layout.size.height * home.scale - homeViewport.height), max(0, homeScrollOffset))
    if homePreviousSelection != overlayHighlight || homePreviousViewport != homeViewport.size,
       let index = overlayHighlight, (home.page.rows + home.page.footer).indices.contains(index),
       let target = home.layout.targets.first(where: { $0.action.id == (home.page.rows + home.page.footer)[index].id }) {
      let frame = homeFrame(target.frame, scale: home.scale, layout: home.layout)
      if frame.minY < 8 { homeScrollOffset = max(0, homeScrollOffset + frame.minY - 8) }
      if frame.maxY > homeViewport.maxY - 8 { homeScrollOffset += frame.maxY - homeViewport.maxY + 8 }
    }
    homePreviousSelection = overlayHighlight
    homePreviousViewport = homeViewport.size
    homeScrollOffset = min(max(0, home.layout.size.height * home.scale - homeViewport.height), max(0, homeScrollOffset))
    overlayLineRects = home.page.rows.compactMap { row in
      home.layout.targets.first { $0.action.id == row.id }.map { homeFrame($0.frame, scale: home.scale, layout: home.layout) }
    }
    overlayFooterButtons = home.page.footer.compactMap { row in
        guard let action = OverlayFooterAction(rawValue: row.id),
            let target = home.layout.targets.first(where: { $0.action.id == row.id }) else { return nil }
        return (action: action, frame: homeFrame(target.frame, scale: home.scale, layout: home.layout))
    }
    let hovered = cursorViewPoint.flatMap { point in
      home.layout.targets.first { homeFrame($0.frame, scale: home.scale, layout: home.layout).contains(point) }?.action.id
    } ?? overlayHighlight.flatMap { index in
      let actions = home.page.rows + home.page.footer
      return actions.indices.contains(index) ? actions[index].id : nil
    }
    drawHomeBackdrop()
    context.saveGState()
    context.clip(to: homeViewport)
    let origin = homeFrame(.zero, scale: home.scale, layout: home.layout).origin
    context.translateBy(x: origin.x, y: origin.y)
    context.scaleBy(x: home.scale, y: home.scale)
    GameFrontEnd.draw(home.page, layout: home.layout, typography: GameMenuTypography(interface: macInterface.interface),
      highlighted: hovered, fillsCanvas: false, in: context)
    context.restoreGState()
    if let overlaySavedCounts {
      let rect = overlaySavedCountsFrame(overlayLayout())
      let lines = overlaySavedCounts.components(separatedBy: "\n")
      let height = rect.height / CGFloat(max(1, lines.count))
      for (index, line) in lines.enumerated() {
        let row = CGRect(x: rect.minX, y: rect.minY + CGFloat(index) * height, width: rect.width, height: height)
        drawMenuGameText(line, in: row, face: .small, scale: 1, palette: .blue, numberPalette: .green)
      }
    }
    if overlayShowsLemmings { drawMarchingLemmings() }
  }

  private func overlayLayout() -> OverlayLayout {
    let showsLogo = overlayTitle == L10n.text("LEMMINGS") && macInterface?.interface.logo != nil
    let headerUnits: CGFloat = showsLogo ? 116 : 62
    let marchHeight: CGFloat = overlayShowsLemmings ? 64 : 0
    let savedCountUnits: CGFloat = overlaySavedCounts == nil ? 0 : 40
    var scale = min(2.5, bounds.width / 1100,
      max(1, bounds.height - marchHeight - 24)
        / (headerUnits + 106 + CGFloat(overlayLines.count) * 42 + savedCountUnits))
    let font = macInterface?.font(.small)
    let title = MacInterfaceRenderer.menuText(overlayTitle ?? "")
    let tamilTitle = BitmapTamilGlyphs.sequences(in: title).contains(where: BitmapTamilGlyphs.supports)
    func headingHeight(at scale: CGFloat) -> CGFloat {
      let minimum = tamilTitle ? CGFloat(macInterface?.font(.large)?.height(of: title) ?? 26) + 18 * scale : 0
      return max(headerUnits * scale, minimum)
    }
    func heights(at scale: CGFloat, width: CGFloat) -> [CGFloat] {
      return overlayLines.map { line in
        let rows = overlayProfileInitials != nil && line.hasPrefix(L10n.text("RESUME"))
          ? GameTextLayout.lines(line, width: width - 64 * scale, font: font).count : 1
        let text = MacInterfaceRenderer.menuText(line)
        let compact = GamePixelTypography.verticalBounds(of: text)
        let textHeight = font?.height(of: text) ?? compact.bottom - compact.top
        return max(42 * scale, CGFloat(rows * textHeight) + 12 * scale)
      }
    }
    let availableHeight = max(1, bounds.height - marchHeight - 24)
    for _ in 0..<8 {
      let width = min(bounds.width - 28 * scale, 900 * scale)
      let height = headingHeight(at: scale) + (106 + savedCountUnits) * scale + heights(at: scale, width: width).reduce(0, +)
      guard height > availableHeight else { break }
      scale *= availableHeight / height
    }
    let width = min(bounds.width - 28 * scale, 900 * scale)
    let headerHeight = headingHeight(at: scale)
    let rowHeights = heights(at: scale, width: width)
    let height = (106 + savedCountUnits) * scale + rowHeights.reduce(0, +) + headerHeight
    let board = CGRect(
      x: (bounds.width - width) / 2,
      y: max(12, (bounds.height - marchHeight - height) / 2),
      width: width,
      height: height)
    return OverlayLayout(
      scale: scale,
      rowHeight: 42 * scale,
      rowHeights: rowHeights,
      headerHeight: headerHeight,
      board: board)
  }

  private func overlaySavedCountsFrame(_ layout: OverlayLayout) -> CGRect {
    if usesHomeLayout {
      let home = homeOverlay(), board = homeFrame(home.layout.board, scale: home.scale, layout: home.layout)
      let bottom = bounds.height - (overlayShowsLemmings ? 64 : 0)
      return CGRect(x: board.minX, y: min(bottom - 40, board.maxY + 4), width: board.width, height: 40)
    }
    return CGRect(x: layout.board.minX + 20 * layout.scale,
      y: layout.board.minY + 23 * layout.scale + layout.headerHeight
        + layout.rowHeights.reduce(0, +),
      width: layout.board.width - 40 * layout.scale, height: 32 * layout.scale)
  }

  private func overlaySettingsButtonFrame(_ layout: OverlayLayout? = nil) -> CGRect? {
    guard overlayShowsSettingsButton else { return nil }
    if usesHomeLayout {
      let home = homeOverlay()
      return home.layout.targets.first { $0.action.id == "settings" }.map { homeFrame($0.frame, scale: home.scale, layout: home.layout) }
    }
    let layout = layout ?? overlayLayout()
    let side = max(44, 48 * layout.scale)
    return CGRect(
      x: layout.board.maxX - 18 * layout.scale - side,
      y: layout.board.minY + 18 * layout.scale,
      width: side,
      height: side)
  }

  private func overlayUpdateButtonFrame(_ layout: OverlayLayout? = nil) -> CGRect? {
    guard overlayAvailableUpdate != nil, overlayShowsSettingsButton else { return nil }
    if usesHomeLayout {
      let home = homeOverlay()
      return home.layout.targets.first { $0.action.id == "whatsNew" }.map { homeFrame($0.frame, scale: home.scale, layout: home.layout) }
    }
    let layout = layout ?? overlayLayout()
    let side = max(44, 48 * layout.scale)
    return CGRect(x: layout.board.minX + 18 * layout.scale, y: layout.board.minY + 18 * layout.scale,
      width: side, height: side)
  }

  private func drawOverlay() {
    overlayLineRects = []
    overlayFooterButtons = []
    handoverButtons = []
    if usesHomeLayout { drawHomeOverlay(); return }
    NSColor.black.withAlphaComponent(0.42).setFill()
    bounds.fill()
    let showsLogo = overlayTitle == L10n.text("LEMMINGS") && macInterface?.interface.logo != nil
    let layout = overlayLayout()
    let scale = layout.scale
    let rowHeight = layout.rowHeight
    let headerHeight = layout.headerHeight
    let board = layout.board
    let settingsButton = overlaySettingsButtonFrame(layout)

    // Chunky stone edging and a moss cap echo the level terrain.
    (macInterface == nil ? NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.16, alpha: 0.97)
      : NSColor(calibratedWhite: 0.015, alpha: 0.96)).setFill()
    board.fill()
    GameMenuFrame.draw(board, scale: scale)

    // Use one face and scale for every row, fitted to the longest label.
    let rowTextWidth = board.width - 64 * scale
    let rowTextHeight = rowHeight - 12 * scale
    var menuFace = ClassicMacUserInterface.Face.small
    var menuScale = 1
    if let macInterface {
      var bestHeight = 0
      for face in [ClassicMacUserInterface.Face.large, .small] {
        guard let font = macInterface.font(face) else { continue }
        let textHeight = font.height(of: MacInterfaceRenderer.menuText(overlayLines.joined()))
        let longest = overlayLines.map { font.width(of: MacInterfaceRenderer.menuText($0)) }.max() ?? 1
        let fit = min(Int(rowTextHeight) / textHeight,
          Int(rowTextWidth) / max(1, longest))
        if fit >= 1, fit * textHeight > bestHeight {
          menuFace = face; menuScale = fit; bestHeight = fit * textHeight
        }
      }
    }

    var y = board.minY + 19 * scale
    if showsLogo, let macInterface {
      let maximumWidth: CGFloat
      if let settings = settingsButton {
        maximumWidth = max(1, min(
          board.width - 40 * scale,
          2 * (settings.minX - board.midX - 10 * scale)))
      } else {
        maximumWidth = board.width - 40 * scale
      }
      _ = macInterface.drawLogo(
        centerX: bounds.midX, top: y - 4 * scale,
        maximumWidth: maximumWidth, maximumHeight: headerHeight - 26 * scale)
    } else if let overlayTitle {
      let heading = CGRect(x: board.minX + 18 * scale, y: y,
        width: board.width - 36 * scale, height: headerHeight - 18 * scale)
      if !drawMacText(overlayTitle, in: heading, minimumScale: 1) {
        GamePixelText.draw(overlayTitle, in: heading)
      }
    }
    if let settings = settingsButton {
      let hovered = cursorViewPoint.map(settings.contains) ?? false
      let pixel = max(1, floor(scale))
      GameStoneButton.draw(
        settings,
        selected: hovered,
        pixel: pixel)
      let well = GameStoneButton.well(settings, pixel: pixel)
      if let image = PanelGlyph.settings.image(fitting: well.size) {
        image.draw(
          in: CGRect(
            x: floor(well.midX - image.size.width / 2),
            y: floor(well.midY - image.size.height / 2),
            width: image.size.width,
            height: image.size.height),
          from: .zero,
          operation: .sourceOver,
          fraction: 1,
          respectFlipped: true,
          hints: [.interpolation: NSImageInterpolation.none.rawValue])
      }
    }
    if let update = overlayUpdateButtonFrame(layout) {
      let pixel = max(1, floor(scale))
      GameStoneButton.draw(update, selected: cursorViewPoint.map(update.contains) ?? false, pixel: pixel)
      let well = GameStoneButton.well(update, pixel: pixel)
      let glyph: PanelGlyph = overlayUpdateIsBusy ? .hourglass : .download
      if let image = glyph.image(fitting: well.size) {
        image.draw(in: CGRect(x: floor(well.midX - image.size.width / 2), y: floor(well.midY - image.size.height / 2),
          width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver,
          fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
      }
    }
    y += headerHeight
    for (index, line) in overlayLines.enumerated() {
      let lineHeight = layout.rowHeights[index]
      let row = CGRect(x: board.minX + 18 * scale, y: y,
        width: board.width - 36 * scale, height: lineHeight - 5 * scale)
      // Include the row spacing in selectable targets when the home menu is compact.
      overlayLineRects.append(overlayHighlight == nil ? row : CGRect(
        x: row.minX, y: row.minY, width: row.width, height: lineHeight))
      let chosen = index == overlayHighlight
      if overlayHighlight != nil {
        GameStoneButton.draw(row, selected: chosen, pixel: max(1, floor(scale)))
      }
      drawMenuGameText(line, in: row.insetBy(dx: 14 * scale, dy: 0),
        face: menuFace, scale: menuScale, wrap: lineHeight > rowHeight)
      if index == 0, let initials = overlayTurnInitials, let macInterface,
        let font = macInterface.font(menuFace) {
        let value = MacInterfaceRenderer.menuText(line)
        let name = MacInterfaceRenderer.menuText(initials)
        let start = row.midX - macInterface.width(of: value, face: menuFace, scale: menuScale) / 2
        let prefix = String(value.dropLast(name.count))
        let placed = font.layout(prefix)
        let offset = CGFloat(((placed.last.map { $0.x + $0.advance } ?? 0) - font.horizontalBounds(of: value).left) * menuScale)
        macInterface.draw(name, face: menuFace,
          at: CGPoint(x: start + offset, y: floor(row.midY - CGFloat(font.height(of: value, scale: menuScale)) / 2 - CGFloat(font.verticalBounds(of: value).top * menuScale))),
          scale: menuScale, palette: .green)
      }
      if index == 0, turnInitials != nil { drawTurnPortrait(in: row, scale: scale) }
      y += lineHeight
    }
    if let overlaySavedCounts {
      drawMenuGameText(overlaySavedCounts, in: overlaySavedCountsFrame(layout),
        face: .small, scale: max(1, Int(scale)), palette: .blue, numberPalette: .green)
      y += 40 * scale
    }
    if let retryTitle = overlayHandoverRetryTitle {
      let footer = CGRect(x: board.minX + 20 * scale, y: y + 12 * scale,
        width: board.width - 40 * scale, height: max(36, 48 * scale))
      let gap = 16 * scale
      let retryWidth = (footer.width - gap) * 0.64
      handoverButtons = [CGRect(x: footer.minX, y: footer.minY, width: retryWidth, height: footer.height),
        CGRect(x: footer.minX + retryWidth + gap, y: footer.minY, width: footer.width - retryWidth - gap, height: footer.height)]
      for (index, label) in [retryTitle, L10n.text("Begin level")].enumerated() {
        let rect = handoverButtons[index]
        GameStoneButton.draw(rect, selected: index == 1, pixel: max(1, floor(scale)))
        drawMenuGameText(label, in: rect.insetBy(dx: 10 * scale, dy: 6 * scale), face: .small,
          scale: max(1, Int(scale)), palette: index == 1 ? .green : .blue)
      }
    } else if let initials = overlayProfileInitials {
      let footer = CGRect(x: board.minX + 20 * scale, y: y + 12 * scale,
        width: board.width - 40 * scale, height: max(36, 48 * scale))
      let footerScale = max(1, Int(scale.rounded()))
      let gap: CGFloat = 12 * scale
      let buttons: [(action: OverlayFooterAction, title: String)] = [
          (.profiles, L10n.text("PROFILES")),
          (.records, L10n.text("RECORDS")),
          (.playlists, L10n.text("PLAYLISTS"))
      ]
      let count = CGFloat(buttons.count)
      // Let the roster grow while keeping each footer action readable.
      let cell = CGFloat((macInterface?.font(.small)?.cellWidth ?? 8) * footerScale)
      let name = MacInterfaceRenderer.menuText(initials)
      let natural = (macInterface?.width(of: name, face: .small, scale: footerScale)
        ?? CGFloat(GamePixelTypography.width(of: name) * footerScale)) + 12 * scale
      let minimumButtonWidth = max(110 * scale, 9 * cell + 16 * scale)
      let widest = max(64 * scale, footer.width - count * (minimumButtonWidth + gap))
      let initialsWidth = max(64 * scale, min(natural, widest))
      let buttonWidth = min(180 * scale, max(0, (footer.width - initialsWidth - gap * count) / count))
      let start = floor(footer.midX - (initialsWidth + count * (buttonWidth + gap)) / 2)
      drawMenuGameText(initials, in: CGRect(x: start, y: footer.minY,
        width: initialsWidth, height: footer.height), face: .small, scale: footerScale, palette: .green)
      for (index, button) in buttons.enumerated() {
        let rect = CGRect(x: start + initialsWidth + gap + CGFloat(index) * (buttonWidth + gap),
          y: footer.minY, width: buttonWidth, height: footer.height)
        overlayFooterButtons.append((action: button.action, frame: rect))
        let hovered = cursorViewPoint.map { rect.contains($0) } ?? false
        (hovered ? NSColor(calibratedRed: 0.06, green: 0.16, blue: 0.035, alpha: 1)
          : NSColor(calibratedWhite: 0.025, alpha: 1)).setFill()
        rect.fill()
        (hovered ? NSColor(calibratedRed: 0.48, green: 0.80, blue: 0.24, alpha: 1)
          : NSColor(calibratedWhite: 0.35, alpha: 1)).setStroke()
        NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
        drawMenuGameText(button.title, in: rect, face: .small, scale: footerScale,
          palette: .blue)
      }
    } else if let overlayFooter {
      let footer = CGRect(x: board.minX + 20 * scale, y: y + 12 * scale,
        width: board.width - 40 * scale, height: max(36, 48 * scale))
      drawMenuGameText(overlayFooter, in: footer, face: .small, scale: 1, wrap: true)
    }
    if overlayShowsLemmings { drawMarchingLemmings() }
  }

  /// Draw the original glyphs on whole pixels and keep long text inside its band.
  private func drawMenuGameText(_ text: String, in rect: CGRect,
    face: ClassicMacUserInterface.Face, scale: Int, wrap: Bool = false,
    palette: MacInterfaceRenderer.Palette = .blue, numberPalette: MacInterfaceRenderer.Palette? = nil) {
    guard let macInterface, let font = macInterface.font(face) else {
      GamePixelText.draw(MacInterfaceRenderer.menuText(text), in: rect, palette: palette, numberPalette: numberPalette)
      return
    }
    let height = font.height(of: MacInterfaceRenderer.menuText(text), scale: scale)
    let lines = wrap ? GameTextLayout.lines(text, width: rect.width, face: face, scale: scale, font: font) : [text]
    let rows = max(1, Int(rect.height) / height)
    let shown = min(rows, lines.count)
    let top = floor(rect.midY - CGFloat(shown * height) / 2)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: rect).addClip()
    for (index, line) in lines.prefix(rows).enumerated() {
      let value = index == rows - 1 && lines.count > rows
        ? GameTextLayout.truncated(line + "...", width: rect.width, face: face, scale: scale, font: font) : line
      macInterface.menuLine(value,
        in: CGRect(x: rect.minX, y: top + CGFloat(index * height),
          width: rect.width, height: CGFloat(height)), face: face, scale: scale, palette: palette, numberPalette: numberPalette)
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  /// Draws a menu line in the release's own character set.
  ///
  /// The scale stays a whole number so the pixels stay sharp.
  private func drawMacText(
    _ text: String, in rect: CGRect, minimumScale: Int = 1
  ) -> Bool {
    guard let macInterface else { return false }
    // The original menus are upper case throughout.
    let normalized = BitmapLatinGlyphs.uppercase(text, locale: L10n.interface.locale)
      .replacingOccurrences(of: "—", with: "-")
      .replacingOccurrences(of: "’", with: "'")

    for face in [ClassicMacUserInterface.Face.large, .small] {
      guard let font = macInterface.font(face), font.covers(normalized) else { continue }
      let wide = font.width(of: normalized)
      let fit = min(Int(rect.height) / max(1, font.height(of: normalized)), Int(rect.width) / max(1, wide))
      guard fit >= minimumScale else { continue }
      macInterface.drawCentered(
        normalized, face: face, centerX: rect.midX,
        top: rect.midY - CGFloat(font.height(of: normalized, scale: fit)) / 2 - CGFloat(font.verticalBounds(of: normalized).top * fit), scale: fit, palette: .green)
      return true
    }
    return false
  }

  /// Rounds a crop to whole level pixels - multiples of `imageScale` - on
  /// every edge, clamped to the image bounds. Mac artwork doubles the source
  /// image (`imageScale == 2`); a crop edge that lands on an odd image pixel
  /// divides back into a fractional point size below, and nearest-neighbor
  /// upscaling of a fractional destination samples source pixels unevenly.
  /// That showed up as scrambled pixels on small, detailed objects such as
  /// the entrance hatch, and how it landed depended on the screen's own
  /// pixel grid, so it looked worse on some displays than others.
  ///
  /// Exposed (not private) so a test can check the geometry directly rather
  /// than inferring it from rendered pixels.
  nonisolated static func levelCropRect(visible: CGRect, imageScale: CGFloat, imageSize: CGSize) -> CGRect {
    let originX = floor(visible.minX / imageScale) * imageScale
    let originY = floor(visible.minY / imageScale) * imageScale
    let rawWidth = min(ceil(visible.width) + 1, imageSize.width - originX)
    let rawHeight = min(ceil(visible.height) + 1, imageSize.height - originY)
    return CGRect(
      x: originX, y: originY,
      width: min(ceil(rawWidth / imageScale) * imageScale, imageSize.width - originX),
      height: min(ceil(rawHeight / imageScale) * imageScale, imageSize.height - originY))
  }

  private var levelCrop: (source: CGImage, rect: CGRect, image: CGImage)?

  /// The view area of the arrow glint mask, drawn through the same camera as the level.
  private func arrowGlintRect() -> CGRect {
    guard let glints = arrowGlints else { return .null }
    let origin = viewport.viewPoint(fromLevel: CGPoint(x: CGFloat(glints.x) / imageScale,
      y: CGFloat(glints.y) / imageScale))
    return precisionLens.display(CGRect(x: origin.x, y: origin.y,
      width: CGFloat(glints.width) * viewport.zoom / imageScale,
      height: CGFloat(glints.height) * viewport.zoom / imageScale))
  }

  private func drawLevel(_ image: CGImage) {
    // Crop in image pixels. CGImage uses a top-left origin, which matches the
    // level coordinate system, so no vertical flip is needed here.
    let logical = viewport.visibleLevelRect
    let visible = CGRect(x: logical.minX * imageScale, y: logical.minY * imageScale,
      width: logical.width * imageScale, height: logical.height * imageScale)
      .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let crop = Self.levelCropRect(
      visible: visible, imageScale: imageScale,
      imageSize: CGSize(width: image.width, height: image.height))
    guard crop.width > 0, crop.height > 0 else { return }
    // A retained crop keeps Core Graphics' colour-matched copy between ticks.
    let cropped: CGImage
    if let retained = levelCrop, retained.source === image, retained.rect == crop {
      cropped = retained.image
    } else {
      guard let made = image.cropping(to: crop) else { return }
      levelCrop = (image, crop, made)
      cropped = made
    }

    let origin = viewport.viewPoint(fromLevel: CGPoint(x: crop.minX / imageScale, y: crop.minY / imageScale))
    let destination = CGRect(
      x: origin.x, y: origin.y,
      width: crop.width * viewport.zoom / imageScale, height: crop.height * viewport.zoom / imageScale)
    drawPixels(cropped, in: destination)
  }

  private func drawPixels(_ image: CGImage, in rect: CGRect, alpha: CGFloat = 1) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    context.interpolationQuality = .none
    context.setAlpha(alpha)
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
  }

  private func drawSprite(_ sprite: NSImage, key: String, in rect: CGRect, alpha: CGFloat, actor: Int?) {
    guard let pixels = spritePixels[key] ?? sprite.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    if spritePixels.count < 1500 { spritePixels[key] = pixels }
    if alpha == 1, let actor {
      crowdPresentation.drawBehind(sprite, id: actor, rect: rect,
        worldRect: CGRect(origin: viewport.levelPoint(from: rect.origin),
          size: CGSize(width: rect.width / viewport.zoom, height: rect.height / viewport.zoom)))
    }
    drawPixels(pixels, in: rect, alpha: alpha)
  }

  private func drawHotSeatGhosts() {
    guard let session else { return }
    for frame in visibleHotSeatFrames(at: session.currentTick) {
      switch frame.state {
      case .classic(let game):
        for lemming in game.lemmings where lemming.isActive {
          draw(SessionLemming(id: lemming.id, x: lemming.foot.x, y: lemming.foot.y,
            pose: spritePose(for: lemming.action), facingLeft: lemming.direction == .left,
            animationFrame: lemming.animationFrame, countdown: nil,
            hasClimber: lemming.hasClimber, hasFloater: lemming.hasFloater), hotSeatColour: frame.colour)
        }
      case .neolemmix(let game):
        for lemming in game.lemmings where lemming.isActive && lemming.action != .teleporting {
          draw(SessionLemming(id: lemming.id, x: lemming.position.x, y: lemming.position.y,
            pose: spritePose(for: lemming.action), facingLeft: lemming.direction == .left,
            animationFrame: lemming.animationFrame, countdown: nil,
            neoAction: lemming.action, neoTraits: lemming.traits), hotSeatColour: frame.colour)
        }
      default: continue
      }
    }
  }

  private func drawSolutionGhost() {
    guard ghostSolutionEnabled, let session = session as? ClassicSession, solutionGhost != nil else { return }
    solutionGhost?.synchronise(to: session.currentTick)
    guard let ghost = solutionGhost else { return }
    for lemming in ghost.simulation.lemmings where lemming.isActive {
      draw(SessionLemming(id: lemming.id, x: lemming.foot.x, y: lemming.foot.y,
        pose: spritePose(for: lemming.action), facingLeft: lemming.direction == .left,
        animationFrame: lemming.animationFrame, countdown: nil,
        hasClimber: lemming.hasClimber, hasFloater: lemming.hasFloater), solutionGhost: true)
    }
  }

  private func drawGhostSprite(_ sprite: NSImage, key: String, in rect: CGRect) {
    guard let image = spritePixels[key] ?? sprite.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    if spritePixels.count < 1500 { spritePixels[key] = image }
    let scale = max(1, Int((CGFloat(image.width) * CGFloat(viewport.zoom) / rect.width).rounded()))
    let padding = CGFloat(scale)
    if ghostPixels[key] == nil {
      guard let context = CGContext(data: nil, width: image.width, height: image.height,
        bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return }
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      let frame = SolutionGhostPixels(rgba: Data(bytes: data, count: image.width * image.height * 4),
        width: image.width, height: image.height, pixelScale: scale)
      guard let provider = CGDataProvider(data: frame.rgba as CFData),
        let ghost = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: frame.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
          decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
      if ghostPixels.count >= 512 { ghostPixels.removeAll(keepingCapacity: true) }
      ghostPixels[key] = ghost
    }
    guard let ghost = ghostPixels[key] else { return }
    let dx = rect.width / CGFloat(image.width) * padding
    let dy = rect.height / CGFloat(image.height) * padding
    drawPixels(ghost, in: rect.insetBy(dx: -dx, dy: -dy))
  }

  private func drawLemmings() {
    guard let session else { return }
    let lemmings = session.lemmings
    selectionTargetID = phase == .playing && !GameCursor.gameplaySuppressed
      ? highlightedLemmingID : nil
    let facing = lemmings.first(where: { $0.id == selectionTargetID }).map { $0.facingLeft ? -1 : 1 } ?? 0
    let pulseTime = directionPulse.elapsed(target: lemmingSelectionStyle == .modern ? selectionTargetID : nil,
      direction: facing, at: ProcessInfo.processInfo.systemUptime)
    if lemmingSelectionStyle == .modern, phase == .playing, !GameCursor.gameplaySuppressed {
      let now = ProcessInfo.processInfo.systemUptime
      selectionFade.set(selectionTargetID, at: now)
      let selection = selectionFade.sample(at: now)
      selectionTargetID = selection?.value
      selectionOpacity = selection?.opacity ?? 1
    } else { selectionFade.reset() }
    selectedSprite = nil
    crowdPresentation.begin(tick: session.currentTick, zoom: viewport.zoom,
      enabled: gameplayCursorStyle == .modern && phase == .playing)
    if usesTrails {
      for lemming in lemmings { draw(lemming, ghostsOnly: true) }
    }
    // Every solid lemming and its labels cover every ghost, including neighbours.
    let solidLemmings = session.lemmingsForRendering(
      selectedID: assignmentHighlight.target,
      highlightedID: pointerLemmingID)
    for lemming in solidLemmings { draw(lemming) }
    crowdPresentation.finish()
    for lem in lemmings where lem.pose == .explosion {
      let burst = PixelExplosion(id: lem.id, birthTick: session.currentTick - lem.animationFrame, x: lem.x, y: lem.y - 6)
      ExplosionHDR.drawSpray(burst, at: session.currentTick,
        origin: viewport.viewPoint(fromLevel: CGPoint(x: burst.x, y: burst.y)),
        pixel: CGSize(width: viewport.zoom, height: viewport.zoom))
    }
    if lemmingSelectionStyle == .modern, let selectedSprite {
      selectionEffect = LemmingSelectionEffect(sprite: selectedSprite.pixels,
        rect: precisionLens.display(selectedSprite.rect), clipRect: bounds,
        time: reduceMotion || reduceFlashes ? nil : Double(session.currentTick) / Double(session.ticksPerSecond),
        direction: session.lemmings.first(where: { $0.id == selectionTargetID }).map { $0.facingLeft ? -1 : 1 } ?? 0,
        directionTime: reduceMotion || reduceFlashes ? nil : pulseTime)
      selectionEffect?.opacity = selectionOpacity
    }
  }

  func updateSpeedTrails() {
    if speedTrails.isRewinding {
      speedTrails.update(tick: session?.currentTick ?? 0,
        enabled: hdEffectsEnabled && !reduceMotion && !reduceFlashes && phase == .playing, actors: [])
      if speedTrails.isRewinding { return }
    }
    let enabled = usesTrails
    let actors: [SpeedTrails.Actor] = enabled ? (session?.lemmings ?? []).compactMap { lemming in
      switch lemming.pose {
      case .walking, .jumping, .postClimb, .falling, .umbrellaOpening, .floating, .climbing:
        return .init(id: lemming.id, position: CGPoint(x: lemming.x, y: lemming.y), movement: lemming.pose.rawValue)
      default: return nil
      }
    } : []
    speedTrails.update(tick: session?.currentTick ?? 0, enabled: enabled, actors: actors)
  }

  /// Four opaque ticks, then an immediate cut. The engine's longer explosion
  /// state still controls terrain damage and removal timing.
  static func bombPopIsVisible(tick: Int) -> Bool { ExplosionPixelSpray.popIsVisible(age: tick, enhanced: true, singleFrameArtwork: false) }

  private func bombPop(_ rect: CGRect, tick: Int, singleFrameArtwork: Bool = true) -> (rect: CGRect, alpha: CGFloat) {
    (rect, ExplosionPixelSpray.popIsVisible(age: tick, enhanced: hdEffectsEnabled, singleFrameArtwork: singleFrameArtwork) ? 1 : 0)
  }

  /// A white-hot core followed by a yellow tick.
  private func drawBombCore(in rect: CGRect, tick: Int, actor: Int) {
    guard hdEffectsEnabled, !reduceFlashes, (0..<2).contains(tick) else { return }
    let pixel = max(1, floor(viewport.zoom))
    let x = floor(rect.midX/pixel)*pixel, y = floor(rect.midY/pixel)*pixel
    ExplosionHDR.drawCore(at: CGPoint(x: x, y: y), pixel: CGSize(width: pixel, height: pixel), phase: tick)
    if phase == .playing {
      let birthTick = (session?.currentTick ?? 0)-tick
      if hdrBirths[actor]?.tick != birthTick {
        hdrBirths[actor] = (birthTick,ProcessInfo.processInfo.systemUptime+0.14)
      }
      let expires = hdrBirths[actor]!.expires
      let strength: Float = tick == 0 ? 1 : 0.5
      hdrFlashes.append(.init(rect:CGRect(x:x-3*pixel,y:y-pixel,width:6*pixel,height:2*pixel).intersection(bounds),strength:strength,expiresAt:expires))
      hdrFlashes.append(.init(rect:CGRect(x:x-pixel,y:y-3*pixel,width:2*pixel,height:6*pixel).intersection(bounds),strength:strength,expiresAt:expires))
    }
  }

  private func draw(_ lemming: SessionLemming, ghostsOnly: Bool = false, solutionGhost: Bool = false, hotSeatColour: ReplayGhostColour? = nil) {
    let motion = ghostsOnly ? speedTrails.motion(actor: lemming.id) : .zero
    if ghostsOnly && motion == .zero { return }
    if let action = lemming.neoAction, let neoSprites,
       let frame = neoSprites.frame(
         action: action,
         direction: lemming.facingLeft ? .left : .right,
         animationFrame: lemming.animationFrame,
         traits: lemming.neoTraits, backpacks: showClassicSkillBackpacks
       ) {
      let key = "neo-\(frame.cacheKey)"
      var doorShift = 0
      if action == .exiting, neoMacArtworkEnabled, let neoScene {
        doorShift = neoSprites.exitingShift(in: neoScene, footX: lemming.x, footY: lemming.y,
                                           direction: lemming.facingLeft ? .left : .right)
      }
      let origin = viewport.viewPoint(fromLevel: CGPoint(
        x: Double(lemming.x) + Double(doorShift) / 2 - Double(frame.footX) / Double(frame.pixelScale),
        y: Double(lemming.y) - Double(frame.footY) / Double(frame.pixelScale)
      ))
      var rect = CGRect(
        x: origin.x,
        y: origin.y,
        width: frame.image.size.width * viewport.zoom,
        height: frame.image.size.height * viewport.zoom
      )
      var fraction: CGFloat = 1
      if action == .exploding { (rect, fraction) = bombPop(rect, tick: lemming.animationFrame, singleFrameArtwork: false) }
      guard rect.intersects(bounds), fraction > 0.01 else { return }
      if ghostsOnly {
        speedTrails.drawBehind(actor: lemming.id, sprite: frame.image, in: rect, motion: motion,
          pixelSize: CGSize(width: viewport.zoom, height: viewport.zoom))
        return
      }
      if let hotSeatColour {
        hotSeatGhostSprites.draw(frame.image, key: key, colour: hotSeatColour, in: rect, pixelScale: frame.pixelScale)
        return
      }
      drawSprite(frame.image, key: key, in: rect, alpha: fraction, actor: action == .exploding ? nil : lemming.id)
      captureSelectionSprite(for: lemming, key: key, sprite: frame.image, in: rect)
      drawAssignmentPulse(for: lemming, key: key, sprite: frame.image, in: rect)
      if action == .exploding { drawBombCore(in: rect, tick: lemming.animationFrame, actor: lemming.id) }
      if let countdown = lemming.countdown { drawCountdown(countdown, above: rect) }
      return
    }

    if usesLixArtwork,
       let frame = LixArtworkRenderer.shared.frame(pose: lemming.pose, animationFrame: lemming.animationFrame,
         facingLeft: lemming.facingLeft, backpack: showClassicSkillBackpacks ? ClassicSkillBackpack.kind(for: lemming) : nil) {
      let origin = viewport.viewPoint(fromLevel: CGPoint(x: CGFloat(lemming.x) - frame.footX, y: CGFloat(lemming.y) - frame.footY))
      var rect = CGRect(origin: origin, size: CGSize(width: frame.image.size.width * viewport.zoom, height: frame.image.size.height * viewport.zoom))
      var fraction: CGFloat = 1
      if lemming.pose == .explosion { (rect, fraction) = bombPop(rect, tick: lemming.animationFrame, singleFrameArtwork: false) }
      guard rect.intersects(bounds), fraction > 0.01 else { return }
      if ghostsOnly {
        speedTrails.drawBehind(actor: lemming.id, sprite: frame.image, in: rect, motion: motion,
          pixelSize: CGSize(width: viewport.zoom, height: viewport.zoom))
        return
      }
      if let hotSeatColour { hotSeatGhostSprites.draw(frame.image, key: frame.cacheKey, colour: hotSeatColour, in: rect, pixelScale: 2); return }
      if solutionGhost { drawGhostSprite(frame.image, key: frame.cacheKey, in: rect); return }
      drawSprite(frame.image, key: frame.cacheKey, in: rect, alpha: fraction, actor: lemming.pose == .explosion ? nil : lemming.id)
      captureSelectionSprite(for: lemming, key: frame.cacheKey, sprite: frame.image, in: rect)
      drawAssignmentPulse(for: lemming, key: frame.cacheKey, sprite: frame.image, in: rect)
      if lemming.pose == .explosion { drawBombCore(in: rect, tick: lemming.animationFrame, actor: lemming.id) }
      if let countdown = lemming.countdown { drawCountdown(countdown, above: rect) }
      return
    }
    guard let assets, !palette.isEmpty else { return }
    let direction: ClassicSpriteDirection = lemming.facingLeft ? .left : .right
    let pose = lemming.pose
    let backpack = showClassicSkillBackpacks ? ClassicSkillBackpack.kind(for: lemming) : nil
    let backpackKey = backpack.map { "-pack-\($0.rawValue)" } ?? ""
    let backpackPadding = backpack == nil || macArtwork?.monochrome == true ? 0.0 : 2.0
    guard
      let animation = assets.animation(for: pose, direction: direction)
        ?? assets.animation(for: pose, direction: .none),
      !animation.frames.isEmpty
    else { return }

    if let frame = macArtwork?.lemming(pose: pose, left: lemming.facingLeft, tick: lemming.animationFrame) {
      let monochrome = macArtwork?.monochrome == true
      let key = "mac-\(pose.rawValue)-\(direction.rawValue)-\(lemming.animationFrame)\(backpackKey)"
      let sprite = spriteCache[key] ?? {
        if monochrome {
          return ClassicMonochromeBackpack.render(frame,
            kind: backpack.flatMap { ClassicMonochromeBackpack.Kind(rawValue: $0.rawValue) },
            pose: pose, left: lemming.facingLeft).makeNSImage()
        }
        return backpack == nil ? frame.makeNSImage() :
          ClassicSkillBackpack.image(rgba: frame.rgba, width: frame.width, height: frame.height,
            pixelScale: 2, pose: pose, left: lemming.facingLeft, kind: backpack)
      }()
      if let sprite {
        if spriteCache.count < 1500 { spriteCache[key] = sprite }
        let padding = monochrome ? Double(sprite.size.width - CGFloat(frame.width)) / 4 : backpackPadding
        let doorShift = pose == .exiting
          ? macScene?.exitingShift(footX: lemming.x, footY: lemming.y, spriteOffsetX: animation.offsetX) ?? 0 : 0
        let origin = viewport.viewPoint(fromLevel: CGPoint(
          x: Double(lemming.x + animation.offsetX) + Double(frame.x + doorShift) / 2 - padding,
          y: Double(lemming.y + animation.offsetY) + Double(frame.y) / 2))
        var rect = CGRect(x: origin.x, y: origin.y,
          width: sprite.size.width * viewport.zoom / 2, height: sprite.size.height * viewport.zoom / 2)
        var fraction: CGFloat = 1
        if pose == .explosion { (rect, fraction) = bombPop(rect, tick: lemming.animationFrame) }
        guard rect.intersects(bounds), fraction > 0.01 else { return }
        if ghostsOnly {
          speedTrails.drawBehind(actor: lemming.id, sprite: sprite, in: rect, motion: motion,
            pixelSize: CGSize(width: viewport.zoom, height: viewport.zoom))
          return
        }
        if let hotSeatColour {
          hotSeatGhostSprites.draw(sprite, key: key, colour: hotSeatColour, in: rect, pixelScale: 2)
          return
        }
        if solutionGhost { drawGhostSprite(sprite, key: key, in: rect); return }
        drawSprite(sprite, key: key, in: rect, alpha: fraction, actor: pose == .explosion ? nil : lemming.id)
        captureSelectionSprite(for: lemming, key: key, sprite: sprite, in: rect)
        drawAssignmentPulse(for: lemming, key: key, sprite: sprite, in: rect)
        if pose == .explosion { drawBombCore(in: rect, tick: lemming.animationFrame, actor:lemming.id) }
        if let countdown = lemming.countdown { drawCountdown(countdown, above: rect) }
        return
      }
    }

    let index = abs(lemming.animationFrame) % animation.frames.count
    let key = "\(pose.rawValue)-\(direction.rawValue)-\(index)\(backpackKey)"
    let sprite: NSImage
    if let cached = spriteCache[key] {
      sprite = cached
    } else {
      guard let made = image(from: animation.frames[index], backpack: backpack, pose: pose, left: lemming.facingLeft) else { return }
      if spriteCache.count < 1500 { spriteCache[key] = made }
      sprite = made
    }

    let levelOrigin = CGPoint(
      x: CGFloat(lemming.x + animation.offsetX) - backpackPadding,
      y: CGFloat(lemming.y + animation.offsetY))
    let origin = viewport.viewPoint(fromLevel: levelOrigin)
    var rect = CGRect(
      x: origin.x, y: origin.y,
      width: sprite.size.width * viewport.zoom, height: sprite.size.height * viewport.zoom)
    var fraction: CGFloat = 1
    if pose == .explosion { (rect, fraction) = bombPop(rect, tick: lemming.animationFrame) }
    guard rect.intersects(bounds), fraction > 0.01 else { return }
    if ghostsOnly {
      speedTrails.drawBehind(actor: lemming.id, sprite: sprite, in: rect, motion: motion,
        pixelSize: CGSize(width: viewport.zoom, height: viewport.zoom))
      return
    }
    if let hotSeatColour {
      hotSeatGhostSprites.draw(sprite, key: key, colour: hotSeatColour, in: rect)
      return
    }
    if solutionGhost { drawGhostSprite(sprite, key: key, in: rect); return }
    drawSprite(sprite, key: key, in: rect, alpha: fraction, actor: pose == .explosion ? nil : lemming.id)
    captureSelectionSprite(for: lemming, key: key, sprite: sprite, in: rect)
    drawAssignmentPulse(for: lemming, key: key, sprite: sprite, in: rect)
    if pose == .explosion { drawBombCore(in: rect, tick: lemming.animationFrame, actor:lemming.id) }

    if let countdown = lemming.countdown {
      drawCountdown(countdown, above: rect)
    }
  }

  private func drawAssignmentPulse(for lem: SessionLemming, key: String, sprite: NSImage, in rect: CGRect) {
    guard Self.canHighlight(lem) else { return }
    let id = lem.id
    guard assignmentPulse.target == id,
          let pixels = spritePixels[key] ?? sprite.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return }
    assignmentPulse.draw(sprite: pixels, in: rect, scale: viewport.zoom,
      reduceMotion: reduceMotion, reduceFlashes: reduceFlashes)
  }

  private static func canHighlight(_ lem: SessionLemming) -> Bool {
    switch lem.pose {
    case .explosion, .splatting, .drowning, .frying, .exiting: return false
    default: return true
    }
  }

  private func captureSelectionSprite(for lem: SessionLemming, key: String, sprite: NSImage, in rect: CGRect) {
    guard Self.canHighlight(lem) else { return }
    let id = lem.id
    guard selectionTargetID == id,
          let pixels = spritePixels[key] ?? sprite.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return }
    selectedSprite = (pixels, rect)
  }

  private let bombCountdownRenderer = BombCountdownRenderer()

  private func drawCountdown(_ countdown: Int, above rect: CGRect) {
    let seconds = max(1, (countdown + ClassicDOSRules.ticksPerSecond - 1) / ClassicDOSRules.ticksPerSecond)
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    bombCountdownRenderer.draw(seconds: seconds, above: CGPoint(x: rect.midX, y: rect.minY),
      zoom: viewport.zoom, nukeActive: session?.isNuking == true, in: context)
  }

  private func drawCursor() {
    guard !GameCursor.gameplaySuppressed, let cursorViewPoint else { return }
    let point = viewport.levelPoint(from: precisionLens.source(cursorViewPoint))
    let target = clickTarget(at: point)
    let now = ProcessInfo.processInfo.systemUptime
    let state = reticleState(at: point, now: now)
    let pulseTarget = state == .assigned ? session?.lemmings.first(where: { $0.id == assignedTarget }) : nil
    scheduleReticleRedraw()
    displayedTarget = target.map { ($0.id, point, ProcessInfo.processInfo.systemUptime) }
    let targetPoint = precisionLens.display(viewport.viewPoint(
      fromLevel: (pulseTarget ?? target).map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y) - 5) } ?? point))
    let color: NSColor
    switch state {
    case .unavailable: color = target == nil ? NSColor(calibratedWhite: 0.6, alpha: 0.9) : .systemYellow
    case .eligible: color = NSColor(calibratedRed: 0.3, green: 0.85, blue: 0.2, alpha: 1)
    case .assigned: color = NSColor(calibratedRed: 0.65, green: 1, blue: 0.45, alpha: 1)
    case .alreadyAssigned: color = NSColor(calibratedRed: 1, green: 0.62, blue: 0.08, alpha: 1)
    }

    if state == .assigned, hdEffectsEnabled, !reduceFlashes,
       (target != nil || pulseTarget != nil) {
      let pixel = max(1, floor(viewport.zoom))
      let expires = reticleFeedback.successUntil
      hdrFlashes.append(.init(
        rect: CGRect(x: targetPoint.x - pixel, y: targetPoint.y - pixel,
          width: 2 * pixel, height: 2 * pixel).intersection(bounds),
        strength: 0.45, expiresAt: expires, tint: .green))
    }

    // The reticle stays at the input position. Selection effects follow the target.
    let occupied = hasLemming(at: point)
    let eligible = target.map { session?.canAssign(skillIndex: selectedSkill(), to: $0.id) == true } == true
    GameCursor.drawPlayfieldPointer(at: cursorViewPoint, scale: viewport.zoom,
      tint: GameCursor.targetTint(eligible: eligible, occupied: occupied),
      original: gameplayCursorStyle == .original, occupied: occupied, eligible: eligible)

    if showReticleCount {
      let centres = (session?.lemmings ?? []).map {
        precisionLens.display(viewport.viewPoint(fromLevel: CGPoint(x: CGFloat($0.x), y: CGFloat($0.y) - 5)))
      }
      let count = SkillCursorBadge.count(centres: centres, at: cursorViewPoint, scale: viewport.zoom)
      SkillCursorBadge.drawCount(count, at: cursorViewPoint, scale: viewport.zoom,
        size: skillCursorIconSize, icon: skillCursorIconSize == .none ? nil : skillBadge(for: selectedSkill()), in: bounds)
    }
    let skillIndex = selectedSkill()
    let remaining = session.flatMap { session -> Int? in
      guard session.skills.indices.contains(skillIndex) else { return nil }
      let skill = session.skills[skillIndex]
      return skill.isInfinite ? nil : skill.count
    }
    SkillCursorBadge.draw(icon: skillBadge(for: skillIndex), index: skillIndex,
      at: cursorViewPoint, scale: viewport.zoom, tint: color,
      size: skillCursorIconSize, reduceMotion: reduceMotion || reduceFlashes, remaining: remaining, in: bounds)
  }

  func skillBadge(for index: Int) -> NSImage? {
    if session is NeoLemmixSession {
      guard let skill = session?.skills[safe: index] else { return nil }
      return neoSprites?.skillIcon(named: skill.name)
    }
    guard (0..<8).contains(index), let assets else { return nil }
    if let cached = skillBadgeCache[index] { return cached }
    let poses: [ClassicLemmingPose] = [.climbing, .floating, .ohNo, .blocking,
      .building, .bashing, .mining, .digging]
    let animation = assets.animation(for: poses[index], direction: .right)
      ?? assets.animation(for: poses[index], direction: .none)
    guard let frame = animation?.frames.first,
          let image = image(from: frame) else { return nil }
    skillBadgeCache[index] = image
    return image
  }

  private var rewindCueIsVisible: Bool {
    rewindCueStartedAt != nil || ProcessInfo.processInfo.systemUptime < rewindCueUntil
  }

  private func drawRewindCue() -> CGFloat {
    guard rewindCueIsVisible else { return 0 }
    let badgeScale: CGFloat = bounds.width >= 960 ? 2 : 1
    let badgeOffset = precisionStatus.isEmpty ? 0 : precisionStatus.size(scale: badgeScale).height + 4
    let y = 12 + badgeOffset
    let height = RewindTransportCue.draw(
      origin: CGPoint(x: 12, y: y),
      currentTick: rewindCurrentTick,
      originTick: rewindOriginTick,
      ticksPerSecond: Double(session?.ticksPerSecond ?? ClassicDOSRules.ticksPerSecond)
    )
    return y + height + 4
  }

  /// Walks a row of real lemmings across the foot of a menu.
  ///
  /// These are the decoded walking frames the game uses in play, not artwork
  /// made for the menu, so the screen is built from the same sprites.
  private func turnPortraitImage() -> NSImage? {
    guard let index = turnPortrait else { return nil }
    if turnSpriteIndex == index, let cached = turnSprite { return cached }
    let poses: [ClassicLemmingPose] = [.walking, .climbing, .floating, .building,
                                       .bashing, .mining, .digging, .blocking]
    guard poses.indices.contains(index),
      let frame = macArtwork?.lemming(pose: poses[index], left: false, tick: 3),
      let image = frame.makeNSImage() else { return nil }
    turnSprite = image; turnSpriteIndex = index
    return image
  }

  /// Names the player on the briefing, beside the line that announces the turn.
  private func drawTurnPortrait(in row: CGRect, scale: CGFloat) {
    guard let image = turnPortraitImage() else { return }
    let height = min(row.height * 1.6, 40 * scale)
    let size = NSSize(width: image.size.width / image.size.height * height, height: height)
    image.draw(in: CGRect(x: row.minX + 8 * scale, y: row.midY - size.height / 2,
        width: size.width, height: size.height),
      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
      hints: [.interpolation: NSImageInterpolation.none.rawValue])
  }

  /// A quiet reminder during play. It must not compete with the level.
  private func drawTurnBadge() {
    guard let initials = turnInitials else { return }
    let scale = max(1, min(2, bounds.width / 960))
    let name = MacInterfaceRenderer.menuText(initials)
    let compact = GamePixelTypography.verticalBounds(of: name)
    let height = max(22, CGFloat(macInterface?.font(.small)?.height(of: name) ?? compact.bottom - compact.top)) * scale
    let image = turnPortraitImage()
    let spriteWidth = image.map { $0.size.width / $0.size.height * height } ?? 0
    let textWidth = (macInterface?.width(of: name, face: .small, scale: Int(scale))
      ?? CGFloat(GamePixelTypography.width(of: name)) * scale)
      + CGFloat(macInterface?.font(.small)?.cellWidth ?? 8) * scale
    let badge = CGRect(x: bounds.maxX - (spriteWidth + textWidth + 14 * scale) - 10 * scale,
      y: bounds.maxY - height - 10 * scale,
      width: spriteWidth + textWidth + 14 * scale, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current?.cgContext.setAlpha(0.55)
    NSColor.black.withAlphaComponent(0.5).setFill()
    NSBezierPath(rect: badge).fill()
    if let image {
      image.draw(in: CGRect(x: badge.minX + 5 * scale, y: badge.minY, width: spriteWidth, height: height),
        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.none.rawValue])
    }
    drawMenuGameText(initials, in: CGRect(x: badge.minX + spriteWidth + 9 * scale,
      y: badge.minY, width: textWidth, height: height), face: .small, scale: Int(scale), palette: .green)
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawMarchingLemmings() {
    if usesLixArtwork {
      let scale = max(1.5, min(3, bounds.width / 900))
      let spacing = 32 * scale
      var x = -spacing + (CGFloat(overlayFrame) * scale / 3).truncatingRemainder(dividingBy: spacing)
      var index = 0
      while x < bounds.width {
        if let frame = LixArtworkRenderer.shared.frame(activity: .walker,
          animationFrame: overlayFrame / 4 + index * 3, facingLeft: false) {
          frame.image.draw(in: CGRect(x: x, y: bounds.height - (frame.footY + 1) * scale,
            width: frame.image.size.width * scale, height: frame.image.size.height * scale),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.none.rawValue])
        }
        x += spacing; index += 1
      }
      return
    }
    if let macArtwork = macArtwork ?? interfaceArtwork {
      let scale = max(1.5, min(3, bounds.width / 900))
      let spacing = 32 * scale
      var x = -spacing + (CGFloat(overlayFrame) * scale / 3).truncatingRemainder(dividingBy: spacing)
      var index = 0
      while x < bounds.width {
        if let frame = macArtwork.lemming(pose: .walking, left: false, tick: overlayFrame / 4 + index * 3),
          let image = frame.makeNSImage() {
          image.draw(in: CGRect(x: x + CGFloat(frame.x) * scale,
            y: bounds.height - CGFloat(20 - frame.y) * scale,
            width: CGFloat(frame.width) * scale, height: CGFloat(frame.height) * scale),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        x += spacing; index += 1
      }
      return
    }
    guard let assets, !palette.isEmpty,
      let walk = assets.animation(for: .walking, direction: .right),
      !walk.frames.isEmpty
    else { return }

    let scale: CGFloat = 3
    let spacing: CGFloat = 46
    let baseline = bounds.height - 34 * scale / 3
    let drift = CGFloat(overlayFrame) * 0.6
    var x = -spacing + drift.truncatingRemainder(dividingBy: spacing)

    var index = 0
    while x < bounds.width + spacing {
      // Stagger the frames so they are not all in step, as a crowd would be.
      let frame = walk.frames[(overlayFrame / 4 + index * 3) % walk.frames.count]
      let key = "menu-\(frame.width)x\(frame.height)-\((overlayFrame / 4 + index * 3) % walk.frames.count)"
      let sprite: NSImage
      if let cached = spriteCache[key] {
        sprite = cached
      } else if let made = image(from: frame) {
        spriteCache[key] = made
        sprite = made
      } else {
        return
      }
      sprite.draw(
        in: NSRect(
          x: x, y: baseline,
          width: sprite.size.width * scale, height: sprite.size.height * scale),
        from: .zero, operation: .sourceOver, fraction: 0.85, respectFlipped: true, hints: nil)
      x += spacing
      index += 1
    }
  }

  private func image(from frame: ClassicIndexedBitmap,
                     backpack: ClassicSkillBackpack.Kind? = nil,
                     pose: ClassicLemmingPose = .walking, left: Bool = false) -> NSImage? {
    if let backpack, let rgba = try? frame.rgba(using: palette) {
      return ClassicSkillBackpack.image(rgba: rgba, width: frame.width, height: frame.height,
        pixelScale: 1, pose: pose, left: left, kind: backpack)
    }
    guard
      let rgba = try? frame.rgba(using: palette),
      let provider = CGDataProvider(data: rgba as CFData),
      let cg = CGImage(
        width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: frame.width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    return NSImage(cgImage: cg, size: CGSize(width: frame.width, height: frame.height))
  }
}

@MainActor extension ClassicMacArtwork.Frame {
  func makeNSImage() -> NSImage? {
    guard let provider = CGDataProvider(data: rgba as CFData),
      let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    return NSImage(cgImage: image, size: CGSize(width: width, height: height))
  }
}
#endif

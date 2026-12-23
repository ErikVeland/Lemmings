// Appended to main.swift by the runner to exercise private app wiring directly.
import ImageIO
import Sparkle
struct IntegrationFailure: Error { let message: String }
private func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
  if try value() == false { throw IntegrationFailure(message: message) }
}

@MainActor private final class ResultBoardTransport: HostedRankingsTransport {
  var requests: [URLRequest] = []
  var code = 200
  var board = HostedBoard(entries: [.init(rank: 1, name: "PAL", score: 12345, runID: nil, replay: false)], page: 0, hasMore: true, verification: "community")
  func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    requests.append(request)
    try await Task.sleep(nanoseconds: 30_000_000)
    return (try JSONEncoder().encode(board), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
  }
  func upload(for request: URLRequest, fromFile file: URL) async throws -> (Data, URLResponse) { throw URLError(.unsupportedURL) }
  func download(for request: URLRequest) async throws -> (URL, URLResponse) { throw URLError(.unsupportedURL) }
}

@MainActor private final class ActionBoardTransport: HostedRankingsTransport {
  var requests: [URLRequest] = []
  var downloads = 0
  var payload = Data()
  var hash = ""
  func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    requests.append(request)
    return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }
  func upload(for request: URLRequest, fromFile file: URL) async throws -> (Data, URLResponse) {
    requests.append(request); payload = try Data(contentsOf: file)
    return (Data(), HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!)
  }
  func download(for request: URLRequest) async throws -> (URL, URLResponse) {
    requests.append(request); downloads += 1
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try payload.write(to: file)
    return (file, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
      headerFields: ["Content-Type": "application/json", "X-Replay-SHA256": hash])!)
  }
}

@MainActor private final class SpeedTestWindow: NSWindow {
  override var isKeyWindow: Bool { true }
}

@MainActor func validateCameraKeyboard(_ keyboard: GameplayKeyboard, name: String) throws {
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 760),
    styleMask: [], backing: .buffered, defer: false)
  let originalCentre = keyboard.centre, originalActive = keyboard.active, originalModern = keyboard.modern
  defer { keyboard.centre = originalCentre; keyboard.active = originalActive; keyboard.modern = originalModern }
  keyboard.bind(to: host); keyboard.active = { true }; keyboard.modern = { true }
  var centres: [Bool] = []
  keyboard.centre = { entrance in originalCentre(entrance); centres.append(entrance) }
  func key(_ letter: String, repeatKey: Bool = false, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 1,
      windowNumber: host.windowNumber, context: nil, characters: letter, charactersIgnoringModifiers: letter,
      isARepeat: repeatKey, keyCode: letter == "h" ? 4 : 5)!
  }
  try check(keyboard.handle(key("h")) == nil && centres == [true], name + " H did not centre the entrance")
  _ = keyboard.handle(key("h", repeatKey: true))
  try check(centres == [true], name + " repeated H")
  _ = keyboard.handle(key("g")); _ = keyboard.handle(key("g"))
  try check(centres.last == false, name + " G did not reach the goal")
  let count = centres.count
  _ = keyboard.handle(key("g", repeatKey: true))
  try check(centres.count == count, name + " repeated G")
  try check(keyboard.handle(key("h", modifiers: [.command])) != nil, "Command-H was stolen")
  let gliderHandler = keyboard.selectGliderBeforeGoal
  var gliderSelected = false
  keyboard.selectGliderBeforeGoal = {
    guard !gliderSelected else { return false }; gliderSelected = true; return true
  }
  centres = []
  _ = keyboard.handle(key("g"))
  try check(gliderSelected && centres.isEmpty, "First G did not select Glider")
  _ = keyboard.handle(key("g"))
  try check(centres == [false], "Second G did not centre the goal")
  keyboard.selectGliderBeforeGoal = gliderHandler
  let text = NSTextView(frame: host.contentView!.bounds)
  host.contentView!.addSubview(text); host.makeFirstResponder(text)
  try check(keyboard.handle(key("h")) != nil, "Text entry was stolen")
  host.makeFirstResponder(nil)
  let overlay = KeyboardOverlayView(commands: keyboard.commandRows, modern: true, hints: true)
  overlay.frame = host.contentView!.bounds; host.contentView!.addSubview(overlay); overlay.layoutSubtreeIfNeeded()
  let buttons = overlay.subviews.compactMap { $0 as? NSButton }
  try check(buttons.count == 3 && buttons.allSatisfy { overlay.hitTest(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) === $0 },
    "Camera help overlay lost its button targets")
  let bitmap = overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds)!
  overlay.cacheDisplay(in: overlay.bounds, to: bitmap)
  try FileManager.default.createDirectory(atPath: ".build/transport", withIntermediateDirectories: true)
  try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/transport/" + name + "-camera-help.png"))
  print("PASS " + name + " camera keys, repeat suppression, modifier/text guards and rendered help targets")
}

@MainActor func validateCursorPresets(name: String, apply: (ClassicSettings) -> Void,
                                      current: () -> GameplayCursorStyle) throws {
  for modern in [false, true] {
    var settings = ClassicSettings(); settings.applyExperiencePreset(modern: modern)
    apply(settings)
    try check(current() == (modern ? .modern : .original), name + " cursor did not follow its gameplay preset")
  }
  var custom = ClassicSettings(); custom.gameplayCursorStyle = .original; custom.experiencePreset = .custom
  apply(custom)
  try check(current() == .original, name + " ignored a custom cursor choice")
  print("PASS " + name + " Original/Modern/Custom cursor wiring")
}

@MainActor func validatePauseKeyboard(_ keyboard: GameplayKeyboard, name: String, paused: () -> Bool) throws {
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300),
    styleMask: [], backing: .buffered, defer: false)
  let button = NSButton(title: "Focused control", target: nil, action: nil)
  host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
  host.contentView!.addSubview(button)
  keyboard.bind(to: host)
  try check(host.makeFirstResponder(button), "Pause fixture did not focus its control")
  func event(_ type: NSEvent.EventType, key: String, code: UInt16, repeated: Bool = false,
             modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 1,
      windowNumber: host.windowNumber, context: nil, characters: key,
      charactersIgnoringModifiers: key, isARepeat: repeated, keyCode: code)!
  }
  for (key, code) in [(" ", UInt16(49)), ("p", UInt16(35))] {
    let before = paused()
    try check(keyboard.handle(event(.keyDown, key: key, code: code)) == nil && paused() != before,
      name + " did not pause with a control focused")
    _ = keyboard.handle(event(.keyDown, key: key, code: code, repeated: true))
    _ = keyboard.handle(event(.keyUp, key: key, code: code))
    try check(paused() != before, name + " repeated or released pause")
    _ = keyboard.handle(event(.keyDown, key: key, code: code))
    try check(paused() == before, name + " did not resume on the next press")
    for flags in [NSEvent.ModifierFlags.command, .control, .option] {
      try check(keyboard.handle(event(.keyDown, key: key, code: code, modifiers: flags)) != nil
        && paused() == before, name + " intercepted a modified shortcut")
    }
    NSApp.sendEvent(event(.keyDown, key: key, code: code))
    try check(paused() != before, name + " lost pause in the AppKit event route")
    NSApp.sendEvent(event(.keyDown, key: key, code: code, repeated: true))
    NSApp.sendEvent(event(.keyUp, key: key, code: code))
    try check(paused() != before, name + " repeated or released pause through AppKit")
    NSApp.sendEvent(event(.keyDown, key: key, code: code))
    try check(paused() == before, name + " lost resume in the AppKit event route")
  }
  let editor = NSTextView(frame: host.contentView!.bounds)
  host.contentView!.addSubview(editor); host.makeFirstResponder(editor)
  let before = paused()
  try check(keyboard.handle(event(.keyDown, key: " ", code: 49)) != nil && paused() == before,
    name + " intercepted text entry")
  host.makeFirstResponder(button)
  let active = keyboard.active
  keyboard.active = { false }
  defer { keyboard.active = active }
  try check(keyboard.handle(event(.keyDown, key: " ", code: 49)) != nil && paused() == before,
    name + " intercepted a menu or handover")
  print("PASS \(name) shared Space/P pause, focused control, repeat/release, modifiers, text and menu routing")
}

extension AppDelegate {
  fileprivate func testNeoPauseKeyboard() async throws {
    if window == nil { buildInterface() }
    if gameplayKeyboard == nil { installKeyboardShortcuts() }
    GameScreen.shared.dismissAll()
    var terrain = try NeoLemmixTerrain(width: 320, height: 96)
    for x in 0..<320 { terrain.setSolid(true, x: x, y: 48) }
    let configuration = try NeoLemmixConfiguration(totalLemmings: 1, requiredToSave: 1,
      spawnInterval: 4, entrances: [], preplacedLemmings: [.init(position: .init(x: 20, y: 48))],
      skills: [.walker: .infinite])
    prepareLibrary(preservingMusic: false, resumeMusic: false)
    flow = nil
    adopt(NeoLemmixSession(simulation: try NeoLemmixSimulation(terrain: terrain, configuration: configuration),
      width: 320, height: 96))
    phase = .playing; playfield.phase = .playing; panel.isMenuMode = false
    playfield.startCountdown.cancel(); isPaused = false; panel.isPaused = false
    defer { gameplayKeyboard?.bind(to: window) }
    try validatePauseKeyboard(gameplayKeyboard!, name: "NeoLemmix", paused: { self.isPaused })
    let originalWindow = window!
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [], backing: .buffered, defer: false)
    window = host
    gameplayKeyboard?.bind(to: host)
    defer { window = originalWindow }
    let field = PlayfieldView(frame: host.contentView!.bounds)
    let launchButton = GameButton(title: "Start", target: nil, action: nil)
    host.contentView!.addSubview(field)
    host.contentView!.addSubview(launchButton)
    host.makeFirstResponder(launchButton)
    gameplayKeyboard?.focusGameplay(field)
    try check(host.firstResponder === field, "Gameplay did not take focus on launch")
    // AppKit can restore the launching control after its action returns.
    host.makeFirstResponder(launchButton)
    try await Task.sleep(nanoseconds: 20_000_000)
    try check(host.firstResponder === field, "Gameplay lost focus after the launch action returned")
    for (key, code) in [(" ", UInt16(49)), ("p", UInt16(35))] {
      func send(_ type: NSEvent.EventType, repeated: Bool = false) {
        NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: host.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
          isARepeat: repeated, keyCode: code)!)
      }
      send(.keyDown)
      try check(isPaused, "NeoLemmix pause was lost between the installed keyboard monitors")
      send(.keyDown, repeated: true); send(.keyUp)
      try check(isPaused, "NeoLemmix pause repeated or resumed on release")
      send(.keyDown)
      try check(!isPaused, "NeoLemmix resume was lost between the installed keyboard monitors")
    }
    print("PASS NeoLemmix Space/P through both installed AppKit monitors")
    let active = gameplayKeyboard!.active
    defer { gameplayKeyboard?.active = active }
    gameplayKeyboard?.focusGameplay(field)
    gameplayKeyboard?.active = { false }
    host.makeFirstResponder(launchButton)
    try await Task.sleep(nanoseconds: 20_000_000)
    try check(host.firstResponder === launchButton, "Deferred gameplay focus stole menu or Ready focus")
    print("PASS immediate/deferred gameplay focus and menu/Ready focus preservation")
  }
}

/// Capture the actual native sprite and terrain at both ends of the halo pulse.
@MainActor private func previewSelection(_ selection: LemmingSelectionEffect, background: CGImage,
    canvasSize: CGSize, name: String, folder: URL) throws {
  let backing = CGFloat(background.width) / canvasSize.width
  let dx = selection.rect.width / CGFloat(selection.sprite.width)
  let dy = selection.rect.height / CGFloat(selection.sprite.height)
  let region = selection.rect.insetBy(dx: -max(20, 18 * dx), dy: -max(20, 18 * dy))
    .intersection(CGRect(origin: .zero, size: canvasSize))
  let crop = CGRect(x: region.minX * backing, y: region.minY * backing,
    width: region.width * backing, height: region.height * backing).integral
  let terrain = background.cropping(to: crop)!
  func snapshot(time: TimeInterval?, bloom: Bool = true) -> (CGImage, Double) {
    let context = CGContext(data: nil, width: terrain.width, height: terrain.height, bitsPerComponent: 8,
      bytesPerRow: terrain.width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(terrain, in: CGRect(x: 0, y: 0, width: terrain.width, height: terrain.height))
    context.translateBy(x: -crop.minX, y: CGFloat(terrain.height) + crop.minY)
    context.scaleBy(x: backing, y: -backing)
    var effect = selection
    effect.time = time; effect.bloom = bloom
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    let start = ProcessInfo.processInfo.systemUptime
    LemmingSelectionRenderer.draw(effect)
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    NSGraphicsContext.restoreGraphicsState()
    return (context.makeImage()!, elapsed * 1000)
  }
  let low = snapshot(time: 0).0, peak = snapshot(time: 1.4).0
  let bare = NSBitmapImageRep(cgImage: snapshot(time: 0, bloom: false).0)
  let dim = NSBitmapImageRep(cgImage: low)
  var visible = 0
  for y in 0..<dim.pixelsHigh { for x in 0..<dim.pixelsWide {
    let a = dim.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
    let b = bare.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
    if a.greenComponent > b.greenComponent + 0.06 { visible += 1 }
  } }
  try check(visible > 40, name + " halo disappears against native terrain at its low point")
  for (label, image) in [("low", low), ("peak", peak)] {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name + "-halo-" + label + ".png"))
  }
  let gif = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + "-halo.gif") as CFURL,
    "com.compuserve.gif" as CFString, 28, nil)!
  CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
  var costs: [Double] = []
  for frame in 0..<120 {
    let (image, cost) = snapshot(time: Double(frame % 28) / 10)
    costs.append(cost)
    if frame < 28 {
      CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
    }
  }
  try check(CGImageDestinationFinalize(gif), name + " halo preview could not be saved")
  costs.sort()
  print(String(format: "PASS %@ visible halo on native terrain; cached draw mean %.3f ms, p95 %.3f ms",
    name, costs.reduce(0, +) / Double(costs.count), costs[Int(Double(costs.count) * 0.95)]))
}

@MainActor func validateSelectionCanvas(_ canvas: NSView, name: String,
    effect: () -> LemmingSelectionEffect?, reduce: (Bool) -> Void, hdEffects: (Bool) -> Void,
    style: (LemmingSelectionStyle) -> Void, refocus: () -> Void, advance: () -> Void) async throws {
  let folder = URL(fileURLWithPath: ".build/selection-hdr")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  @discardableResult func draw() -> NSBitmapImageRep {
    canvas.needsDisplay = true
    let bitmap = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
    canvas.displayIfNeeded()
    CATransaction.flush()
    return bitmap
  }
  style(.modern)
  for (reduced, hd) in [(false, true), (true, true), (false, false), (true, false)] {
    hdEffects(hd); reduce(reduced); refocus(); let bitmap = draw()
    guard let selection = effect() else { throw IntegrationFailure(message: name + " did not publish its selected sprite") }
    if !reduced {
      try NSBitmapImageRep(cgImage: selection.sprite).representation(using: .png, properties: [:])!.write(
        to: folder.appendingPathComponent(name + "-sprite.png"))
    }
    try check(selection.bloom && (selection.time == nil) == reduced,
      name + " lost its halo with HD effects off or ignored reduced effects")
    try check(selection.rect.intersects(selection.clipRect), name + " selected an offscreen sprite")
    let diamond = LemmingSelectionRenderer.plumbobRect(for: selection)
    try check(diamond.maxY < selection.rect.minY && abs(diamond.midX - selection.rect.midX) <= diamond.width / 9,
      name + " diamond did not follow the actual selected sprite")
    let diamondBitmap = CGContext(data: nil, width: Int(diamond.width), height: Int(diamond.height),
      bitsPerComponent: 8, bytesPerRow: Int(diamond.width) * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    diamondBitmap.translateBy(x: -diamond.minX, y: -diamond.minY)
    LemmingSelectionRenderer.draw(selection, in: diamondBitmap)
    let diamondBytes = diamondBitmap.data!.assumingMemoryBound(to: UInt8.self)
    let centre = (Int(diamond.height) / 2 * Int(diamond.width) + Int(diamond.width) / 2) * 4
    try check(diamondBytes[centre + 1] > diamondBytes[centre] && diamondBytes[centre + 3] > 200,
      name + " selected actor lost its solid green diamond")

    let overlay = canvas.subviews.compactMap { $0 as? ExplosionHDRView }.first
    try check(overlay?.layer?.isHidden != false && overlay?.hasAllocatedFlashMask != true,
      name + " selection woke the full-window HDR surface")
    try check(overlay?.hitTest(CGPoint(x: selection.rect.midX, y: selection.rect.midY)) == nil,
      name + " selection intercepted input")
    try check(overlay?.hitTest(CGPoint(x: diamond.midX, y: diamond.midY)) == nil,
      name + " diamond intercepted input")
    try bitmap.representation(using: .png, properties: [:])!.write(to:
      folder.appendingPathComponent(name + (reduced ? "-reduced" : "-modern") + (hd ? "" : "-hd-off") + ".png"))
  }
  GameCursor.gameplaySuppressed = true
  draw()
  GameCursor.gameplaySuppressed = false
  try check(effect() == nil, name + " retained selection behind a dialog")
  var plain: Data?, plainHidden: Data?
  for choice in [LemmingSelectionStyle.none, .obvious] {
    style(choice); reduce(true); refocus()
    let bitmap = draw()
    let pixels = bitmap.representation(using: .png, properties: [:])!
    try pixels.write(to: folder.appendingPathComponent(name + "-" + choice.rawValue + ".png"))
    try check(effect() == nil,
      name + " kept the Modern overlay in " + choice.title)
    if choice == .none {
      plain = pixels
      GameCursor.gameplaySuppressed = true
      plainHidden = draw().representation(using: .png, properties: [:])!
      GameCursor.gameplaySuppressed = false
    }
    else {
      try check(pixels != plain, name + " did not draw the Obvious halo and marker")
      GameCursor.gameplaySuppressed = true
      let hidden = draw().representation(using: .png, properties: [:])!
      GameCursor.gameplaySuppressed = false
      try check(hidden == plainHidden, name + " retained the Obvious halo behind a dialog")
    }
  }
  style(.modern); hdEffects(true); reduce(false); refocus(); draw()
  if let selection = effect(), let plain, let background = NSBitmapImageRep(data: plain)?.cgImage {
    try previewSelection(selection, background: background, canvasSize: canvas.bounds.size, name: name, folder: folder)
  }
  var poses = Set<Data>()
  for tick in 0..<8 {
    advance(); refocus()
    let bitmap = draw()
    guard let selection = effect() else { throw IntegrationFailure(message: name + " lost selection while sprites moved") }
    poses.insert(NSBitmapImageRep(cgImage: selection.sprite).representation(using: .png, properties: [:])!)
    let entries = LemmingSelectionRenderer.cachedFrameCount
    let heldTime = selection.time
    draw(); draw()
    try check(effect()?.time == heldTime, name + " animated selection while the simulation was paused")
    try check(LemmingSelectionRenderer.cachedFrameCount == entries, name + " rebuilt a cached sprite frame")
    if tick == 0 || tick == 7 {
      try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-frame-" + String(tick) + ".png"))
    }
  }
  try check(poses.count > 1, name + " selection did not track the sprite animation")
  print("PASS \(name) None/Obvious/Modern, native animation frames, cache reuse, dialog suppression and click-through")
}

extension AppDelegate {
  fileprivate func testSoloHotSeatRoundTrips() throws {
    if window == nil { buildInterface() }
    loadContent(); returnToLibrary(); installKeyboardShortcuts()
    let store = ArcadeStore.shared
    store.endHotSeat()
    _ = store.addProfile(initials: "TWO", portrait: 2, select: false)
    let index = dataSets.firstIndex { $0.set.title == .lemmings }!
    gamePicker.selectItem(at: index); selectDataSet()
    func progress(_ count: Int) -> ClassicGameFlow.Progress {
      var game = ClassicGameFlow(campaign: dataSets[index].set.campaign)
      for position in 0..<count {
        game.selectLevel(rank: 0, position: position); game.beginPlaying()
        game.finishLevel(saved: 10, required: 1, total: 10); game.acknowledgeResults()
      }
      var normalised = ClassicGameFlow(campaign: dataSets[index].set.campaign)
      normalised.restore(game.progress)
      return normalised.progress
    }
    let solo = progress(1), shared = progress(3)
    let baseKey = "\(flowProgressKey).\(dataSetID(dataSets[index]))"
    let soloKey = store.progressKey(baseKey)
    UserDefaults.standard.set(try JSONEncoder().encode(solo), forKey: soloKey)
    store.prepareHotSeat()
    let sharedID = store.hotSeatID!
    let sharedKey = store.progressKey(baseKey)
    UserDefaults.standard.set(try JSONEncoder().encode(shared), forKey: sharedKey)
    selectDataSet()
    func press(_ title: String) throws {
      func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
      guard let page = GameScreen.shared.controllerPage(in: window),
            let button = buttons(page).first(where: { $0.title == title }) else {
        throw IntegrationFailure(message: "Missing mode confirmation: " + title)
      }
      button.performClick(nil)
    }
    func pressTile(_ title: String) throws {
      let view = ArcadeWindow.shared.arcadeView
      window.contentView?.layoutSubtreeIfNeeded()
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let control = view.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement }
        .first { $0.accessibilityLabel() == title }
      try check(control?.accessibilityPerformPress() == true, "Missing mode tile: " + title)
    }
    for _ in 0..<3 {
      showProfiles(); try pressTile("Return to solo"); try press("Return to solo")
      try check(!store.hotSeatIsActive && store.hotSeatID == nil && !GameScreen.shared.isPresented,
        "Return to solo stayed in Hot Seat")
      try check(flow?.progress == solo, "Return to solo retained the Hot Seat campaign in memory")
      try check(playfield.overlayProfileInitials == store.records.activeProfile.initials,
        "Solo library displayed Hot Seat players")
      returnToLibrary()
      try check(try JSONDecoder().decode(ClassicGameFlow.Progress.self, from: UserDefaults.standard.data(forKey: soloKey)!) == solo,
        "Returning to the library wrote shared progress over solo progress")
      showProfiles(); try pressTile("Hot Seat"); try pressTile("Choose a game")
      try check(store.hotSeatID == sharedID && !GameScreen.shared.isPresented, "Hot Seat returned to solo")
      try check(flow?.progress == shared, "Hot Seat retained the solo campaign in memory")
      returnToLibrary()
      try check(try JSONDecoder().decode(ClassicGameFlow.Progress.self, from: UserDefaults.standard.data(forKey: sharedKey)!) == shared,
        "Returning to the library wrote solo progress over Hot Seat progress")
    }
    print("PASS repeated Solo/Hot Seat mode, campaign, save namespace and library round trips")
    store.endHotSeat(); selectDataSet(); returnToLibrary()
  }
  fileprivate func testFirstProfileLaunch() throws {
    let storage = try AppStorage.temporary(named: "first-profile")
    defer { storage.removeTemporaryFiles() }
    try check(Self.needsFirstProfile(in: storage), "Fresh installation skipped profile setup")
    storage.defaults.set(true, forKey: EffectsWelcome.choiceKey)
    try check(Self.needsFirstProfile(in: storage), "Interrupted setup sent the player to Home")
    storage.defaults.removeObject(forKey: Self.firstProfileKey)
    try check(!Self.needsFirstProfile(in: storage), "An existing installation repeated setup")

    settings.music = .silent
    settings.sound = .silent
    if window == nil { buildInterface() }
    loadContent()
    presentFirstProfile()
    guard let page = firstProfilePage else { throw IntegrationFailure(message: "No first player page") }
    let id = ArcadeStore.shared.records.activeProfileID
    let sharesCounts = AnonymousTelemetry.shared.sharesCounts
    window.contentView?.layoutSubtreeIfNeeded()
    let render = { () throws -> [GameAccessibleElement] in
      guard let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds) else {
        throw IntegrationFailure(message: "Cannot render the first player page")
      }
      page.cacheDisplay(in: page.bounds, to: bitmap)
      let directory = URL(fileURLWithPath: ".build/first-profile-renders")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let name = "first-profile.png"
      try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name))
      return page.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    }
    let elements = try render()
    guard let field = elements.first(where: { $0.accessibilityRole() == .textField }),
          let portrait = elements.first(where: { $0.accessibilityLabel() == "Portrait: Digger" }) else {
      throw IntegrationFailure(message: "Missing initials or portrait target")
    }
    // Identity comes first: the worldwide total belongs to the later consent step.
    try check(!elements.contains { $0.accessibilityLabel()?.contains(L10n.text("Lemmings saved worldwide")) == true },
      "The first profile page showed the worldwide total")
    page.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
      isARepeat: false, keyCode: 0)!)
    try check(page.initials == "A", "Typing did not replace the default initials")
    field.setAccessibilityValue("AX")
    let whereToClick = page.convert(CGPoint(x: portrait.localFrame.midX, y: portrait.localFrame.midY), to: nil)
    page.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: whereToClick, modifierFlags: [],
      timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    let edited = try render()
    try check(page.initials == "AX" && page.portrait == 6, "Rendering lost the player's edits")
    guard let play = edited.first(where: { $0.accessibilityLabel() == "Play" }) else {
      throw IntegrationFailure(message: "Missing Play target")
    }
    let asksToJoin = AnonymousTelemetry.shared.sharingAvailable && !AnonymousTelemetry.shared.consentDecided
    try check(play.accessibilityPerformPress(), "Play did not respond")
    if asksToJoin {
      try check(TelemetryConsentWindow.shared.isShowing && phase != .playing,
        "Community participation was not offered after the profile")
      TelemetryConsentWindow.shared.respond(join: sharesCounts)
    }
    try check(phase == .playing && activeTitle == .lemmings && flow?.currentLevelIndex == 0
      && session != nil && !GameScreen.shared.isPresented, "Play did not start Classic Fun 1")
    try check(AnonymousTelemetry.shared.sharesCounts == sharesCounts, "Saving a profile changed sharing consent")
    try check(ArcadeStore.shared.records.activeProfile == ArcadeProfile(id: id, initials: "AX", portrait: 6)
      && !Self.needsFirstProfile(in: .current()), "The next launch lost the profile or repeated setup")
    returnToLibrary()
    let starter = storage.applicationSupport.appendingPathComponent("starter")
    let generator = Process()
    generator.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    generator.arguments = ["python3", "Tools/AlternativeAssets/prepare_open_starter.py", "--output", starter.path]
    try generator.run(); generator.waitUntilExit()
    try check(generator.terminationStatus == 0, "Could not prepare the Open Starter fixture")
    let set = try GameStarterContent.dataSet(in: starter)
    dataSets = [(set, starter)]
    playFirstLevel()
    try check(phase == .playing && arcadeLevel?.title == "First Steps", "Open Starter did not start its first level")
    returnToLibrary()
    print("PASS first-launch counter, offline editing, portrait input, saved identity, Fun 1 and First Steps")
  }
  fileprivate func testProfileSessionActions() throws {
    if window == nil { buildInterface() }
    loadContent(); returnToLibrary(); installKeyboardShortcuts()
    let store = ArcadeStore.shared
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 1, select: false)!
    store.prepareHotSeat()
    let oldSession = store.hotSeatID
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 0); phase = .playing
    saveRunCheckpoint(immediately: true); returnToLibrary()
    try check(menuRecovery?.hotSeatID == oldSession, "Fixture has no saved Hot Seat run")
    let view = ArcadeWindow.shared.arcadeView
    func render(_ name: String) throws {
      window.contentView?.layoutSubtreeIfNeeded()
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        throw IntegrationFailure(message: "No profile/session render")
      }
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/session-reliability")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }
    func press(_ title: String) throws {
      func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
      guard let page = GameScreen.shared.controllerPage(in: window),
            let button = buttons(page).first(where: { $0.title == title }) else {
        throw IntegrationFailure(message: "Missing action " + title)
      }
      button.performClick(nil)
    }
    showHotSeat()
    try press("Save and return to library")
    try render("hot-seat-before")
    let scale = GamePageLayout.scale(in: view.bounds.size)
    let offset = CGPoint(x: (view.bounds.width - 1120 * scale) / 2, y: (view.bounds.height - 720 * scale) / 2)
    let point = view.convert(CGPoint(x: offset.x + 418 * scale, y: offset.y + 658 * scale), to: nil)
    view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    try press("Start new Hot Seat")
    try check(store.hotSeatID != oldSession && store.hotSeatIsActive && !GameScreen.shared.isPresented,
      "Start new Hot Seat did not continue to the library")
    try check(store.savedHotSeats.contains { $0.id == oldSession }, "Starting Hot Seat lost the old session")
    try check(menuRecovery == nil, "New Hot Seat kept the previous session's Resume action")
    try check(playfield.overlayProfileInitials == store.sessionProfiles.map(\.initials).joined(separator: " v "),
      "Hot Seat home screen retained the previous player badge")
    showProfiles(); view.selectProfile(guest)
    try render("profile-switch")
    try check(view.profilePrimaryTitle == "Play as PAL", "Hot Seat made profile switching unavailable")
    view.performProfilePrimaryAction()
    try check(store.records.activeProfileID == host && store.hotSeatIsActive, "Switching did not wait for confirmation")
    try press("Play as PAL")
    try check(store.records.activeProfileID == guest.id && !store.hotSeatIsActive && !GameScreen.shared.isPresented,
      "Profile switch did not reach solo play")
    store.selectProfile(host)
    try check(store.resumeHotSeat(id: oldSession!), "Profile switch lost the saved Hot Seat")
    store.endHotSeat(); returnToLibrary()
    print("PASS mouse Start new Hot Seat, saved session retention and confirmed profile switch")
  }
  fileprivate func testReportedRecovery() throws {
    if window == nil { buildInterface() }
    loadContent()
    guard let path = ProcessInfo.processInfo.environment["LEMMINGS_RECOVERY_FIXTURE"] else { return }
    var object = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
    object["profileID"] = ArcadeStore.shared.playingProfileID
    object.removeValue(forKey: "hotSeatID")
    let checkpoint = try JSONDecoder().decode(RunRecovery.self, from: JSONSerialization.data(withJSONObject: object))
    restoreRun(checkpoint)
    print("RECOVERY diagnostic", checkpoint.dataSetID, checkpoint.levelFingerprint, arcadeLevel?.conditions?.levelFingerprint ?? "nil", session?.currentTick ?? -1, checkpoint.tick)
    try check(arcadeRunID == checkpoint.runID && session?.currentTick == checkpoint.tick, "Reported saved run failed to restore")
  }
  fileprivate func testSelectionSettings() throws {
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    var applied: [LemmingSelectionStyle] = []
    preferences.onChange = { applied.append($0.lemmingSelectionStyle) }
    window.makeKeyAndOrderFront(nil)
    preferences.show()
    let root = window.contentView!
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    func popup(_ label: String) throws -> NSPopUpButton {
      guard let control = descendants(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.accessibilityLabel() == label }) else {
        throw IntegrationFailure(message: "Missing setting: " + label)
      }
      root.layoutSubtreeIfNeeded()
      control.scrollToVisible(control.bounds)
      root.layoutSubtreeIfNeeded()
      return control
    }
    func capture(_ name: String) throws {
      root.layoutSubtreeIfNeeded()
      let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
      root.cacheDisplay(in: root.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to:
        URL(fileURLWithPath: ".build/selection-settings-" + name + ".png"))
    }
    let selection = try popup("Selection effect"), preset = try popup("Presentation preset")
    try check(selection.itemTitles == ["None", "Obvious", "Modern"] && selection.titleOfSelectedItem == "Modern",
      "Selection choices or default are wrong")
    for choice in LemmingSelectionStyle.allCases {
      root.layoutSubtreeIfNeeded()
      selection.scrollToVisible(selection.bounds)
      root.layoutSubtreeIfNeeded()
      let centre = CGPoint(x: selection.bounds.midX, y: selection.bounds.midY)
      try check(root.hitTest(selection.convert(centre, to: root)) === selection, "Selection control is obscured")
      try check(selection.accessibilityPerformPress(), "Selection choices did not open")
      guard let page = GameScreen.shared.controllerPage(in: window),
        let button = descendants(page).compactMap({ $0 as? NSButton }).first(where: { $0.title == choice.title }) else {
        throw IntegrationFailure(message: "Missing selection choice: " + choice.title)
      }
      try capture("choices")
      let point = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
      try check(root.hitTest(button.convert(point, to: root)) === button, "Selection choice has the wrong input target")
      if choice == .modern {
        window.makeFirstResponder(button)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
          isARepeat: false, keyCode: 36)!
        try check(GameScreen.shared.handleDialogKey(event), "Selection choice ignored Return")
      } else {
        let location = button.convert(point, to: nil)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 1,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: location, modifierFlags: [], timestamp: 1.1,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!
        NSApp.postEvent(up, atStart: true); window.sendEvent(down)
        if let release = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
          NSApp.sendEvent(release)
        }
      }
      try check(preferences.current.lemmingSelectionStyle == choice && applied.last == choice
        && preferences.current.experiencePreset == (choice == .modern ? .modern : .custom)
        && selection.titleOfSelectedItem == choice.title,
        "Selection choice did not apply immediately with its presentation label")
      try capture(choice.rawValue)
    }
    for (index, expected) in [(0, LemmingSelectionStyle.none), (1, .modern)] {
      preset.selectItem(at: index); _ = preset.sendAction(preset.action, to: preset.target)
      try check(preferences.current.lemmingSelectionStyle == expected && selection.titleOfSelectedItem == expected.title,
        "Gameplay preset did not update selection effects")
    }
    selection.selectItem(at: 1); _ = selection.sendAction(selection.action, to: selection.target)
    for label in ["Selection effect", "Skill icon size", "Level selection"] {
      let control = try popup(label)
      root.layoutSubtreeIfNeeded()
      try check(control.visibleRect.contains(control.bounds.insetBy(dx: 1, dy: 1)), label + " is clipped")
      try check(root.hitTest(control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: root)) === control,
        label + " is covered by another control")
    }
    GameScreen.shared.dismissAll()
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(preferences.current))
    let reopened = SettingsWindow(settings: restored, options: settingsOptions())
    reopened.show()
    try check(try popup("Selection effect").titleOfSelectedItem == "Obvious"
      && reopened.current.experiencePreset == .custom, "Selection did not survive reopening Settings")
    try capture("saved-obvious")
    GameScreen.shared.dismissAll()
    print("PASS selection Settings choices, mouse/keyboard targets, presets, persistence and layout")
  }

  fileprivate func testSelectionRendering() async throws {
    let inspectionSelection = playfield.inspectionSelectionAvailable
    defer { playfield.inspectionSelectionAvailable = inspectionSelection }
    playfield.inspectionSelectionAvailable = { false }
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    settings.music = .silent; settings.confinePointer = false
    settings.display = .flat; settings.reduceMotion = false; settings.reduceFlashes = false
    loadContent()
    try testSelectionSettings()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing Classic content")
    }
    gamePicker.selectItem(at: index); selectDataSet()
    picker.selectItem(at: 0); levelChanged(); advancePhase()
    isPaused = true; playfield.startCountdown.cancel()
    for _ in 0..<100 { session?.tick() }
    applyDisplayMode(); window.makeKeyAndOrderFront(nil); window.contentView?.layoutSubtreeIfNeeded()
    if let lemming = session?.lemmings.first {
      focusLemming(lemming.id)
    }
    try await validateSelectionCanvas(playfield, name: "classic", effect: { self.playfield.selectionEffect },
      reduce: { self.playfield.reduceMotion = $0; self.playfield.reduceFlashes = $0 },
      hdEffects: { self.playfield.hdEffectsEnabled = $0 },
      style: { choice in var updated = self.settings; updated.lemmingSelectionStyle = choice; self.apply(updated) },
      refocus: { if let lemming = self.session?.lemmings.first { self.focusLemming(lemming.id) } },
      advance: { self.session?.tick(); self.session?.tick() })
    settings.display = .monitor
    playfield.reduceMotion = false; playfield.reduceFlashes = false
    step(at: 10)
    if let lemming = session?.lemmings.first { focusLemming(lemming.id) }
    step(at: 10.01)
    try check(crtView.isAvailable && playfield.selectionEffect != nil && !playfield.presentsHDR,
      "Classic did not route its selection through the final CRT pass")
    #if !SELECTION_RASTER_TESTS
    try await Task.sleep(nanoseconds: 100_000_000)
    guard let crt = CGWindowListCreateImage(.null, .optionIncludingWindow,
      CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]) else {
      throw IntegrationFailure(message: "Cannot capture CRT selection")
    }
    try NSBitmapImageRep(cgImage: crt).representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: ".build/selection-hdr/classic-crt.png"))
    #else
    print("SKIP composited CRT window capture in offscreen mode; covered by offscreen Metal pixel tests")
    #endif
    window.orderOut(nil)
    let l2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
    try await l2.testSelectionRendering(); l2.window?.orderOut(nil)
    let l3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
    try await l3.testSelectionRendering(); l3.window?.orderOut(nil)
  }
}

extension AppDelegate {
  /// Fixtures jump to later levels. The level picker refuses a locked
  /// level and stays on the current one.
  fileprivate func setAllClassicLevelsUnlocked(_ unlocked: Bool) {
    var updated = settings
    updated.unlockAllClassicLevels = unlocked
    apply(updated)
  }

  fileprivate func testFailureMoodDecision() throws {
    try check(!FailureMoodDecision.isUnrecoverable(saved: 0, active: 1, unreleased: 0, required: 1),
      "Failure mood triggered while an active lemming could still meet the target")
    try check(!FailureMoodDecision.isUnrecoverable(saved: 0, active: 0, unreleased: 1, required: 1),
      "Failure mood triggered while an unreleased lemming could still meet the target")
    try check(FailureMoodDecision.isUnrecoverable(saved: 0, active: 0, unreleased: 0, required: 1),
      "Failure mood did not trigger when no rescue remained")
    try check(!FailureMoodDecision.isUnrecoverable(saved: 1, active: 0, unreleased: 0, required: 1),
      "Failure mood ignored an already met rescue requirement")
    print("PASS unrecoverable-run failure mood decision")
  }

  fileprivate func testAccessibleMenusAndHelp() async throws {
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 400), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
    let keys = GameplayKeyboard(window: host)
    keys.speedControl = GameSpeedControl()
    keys.modern = { false }; keys.controllerEnabled = { false }
    try check(!keys.commandRows.contains { $0.keys == "Tab / Shift-Tab" || $0.group == "Controller" || $0.action == "Level goals and tiered hints" }, "Help advertised disabled controls")
    keys.modern = { true }; keys.controllerEnabled = { true }; keys.hints = {}
    try check(keys.commandRows.contains { $0.keys == "Tab / Shift-Tab" }
      && keys.commandRows.contains { $0.action == "Level goals and tiered hints" }, "Help omitted enabled controls")
    keys.speedControl?.variableEnabled = false; keys.controllerTapSpeed = { false }
    try check(!keys.commandRows.contains { $0.keys == "Hold F" || $0.keys == "Hold Shift" }, "Help advertised disabled speed modes")
    let savedSize = GameAccessibility.interfaceSize
    defer { GameAccessibility.interfaceSize = savedSize; GameScreen.shared.dismissAll() }
    for size in ClassicInterfaceSize.allCases {
      GameAccessibility.interfaceSize = size
      let page = GameMenuPage(title: "Accessible settings")
      GameScreen.shared.present(page, owner: host)
      host.contentView?.layoutSubtreeIfNeeded()
      guard let scroll = page.enclosingScrollView else { throw IntegrationFailure(message: "Page cannot scroll at larger sizes") }
      try check(abs(page.frame.width - GamePageLayout.documentSize(in: scroll.contentSize).width) < 1, "Menu size was not applied")
      GameScreen.shared.dismiss(page)
    }
    for size in ClassicInterfaceSize.allCases {
      GameAccessibility.interfaceSize = size
      let page = GameMenuPage(title: "Settings")
      page.frame = CGRect(x: 0, y: 0, width: 2390, height: 1436)
      page.layoutSubtreeIfNeeded()
      let body = page.convert(page.body.bounds, from: page.body)
      try check(abs(body.width - 992 * size.scale) < 1,
        "A large window magnified the requested UI size")
      try check(GamePageLayout.documentSize(in: page.bounds.size) == page.bounds.size,
        "A large window added unnecessary scrolling")
      let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
      page.cacheDisplay(in: page.bounds, to: bitmap)
      let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/ui-scale-shots")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("menu-\(Int(size.scale * 100)).png"))
    }
    let arcade = ArcadeView(frame: host.contentView!.bounds)
    arcade.mode = .profiles
    arcade.selectProfile(ArcadeStore.shared.records.activeProfile)
    GameScreen.shared.present(arcade, owner: host)
    host.contentView?.layoutSubtreeIfNeeded()
    let bitmap = arcade.bitmapImageRepForCachingDisplay(in: arcade.bounds)!
    arcade.cacheDisplay(in: arcade.bounds, to: bitmap)
    let output = URL(fileURLWithPath: ".build/qol-parity/profiles-large.png")
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(to: output)
    let elements = arcade.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let initials = elements.first(where: { $0.accessibilityRole() == .textField }) else {
      throw IntegrationFailure(message: "Profiles has no accessible initials field")
    }
    initials.setAccessibilityValue("ab12")
    try check(initials.accessibilityValue() as? String == "AB1", "Accessible initials editing failed")
    try check(elements.contains(where: { $0.accessibilityRole() == .button && $0.accessibilityFrame().width > 0 }), "Profiles has no accessible buttons")
    GameScreen.shared.dismiss(arcade)
    let owner = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
    host.contentView?.addSubview(owner)
    var presses = 0
    let button = GameAccessibleElement(owner: owner, label: "Retry", frame: CGRect(x: 10, y: 10, width: 80, height: 30), press: { presses += 1 })
    try check(button.accessibilityPerformPress() && presses == 1 && button.accessibilityFrame().width == 80, "Accessible action or screen frame failed")
    let backgroundPress = await Task.detached { @Sendable [button] in button.accessibilityPerformPress() }.value
    try check(backgroundPress && presses == 2, "Background accessibility action failed")
    var editedValue = "Before"
    button.readValue = { editedValue }
    button.writeValue = { editedValue = $0 }
    let backgroundValue = await Task.detached { @Sendable [button] in
      button.setAccessibilityValue("After")
      button.setAccessibilityFocused(true)
      return button.accessibilityValue() as? String
    }.value
    try check(backgroundValue == "After" && editedValue == "After", "Background accessibility value failed")
    owner.isHidden = true
    try check(!button.accessibilityPerformPress(), "Hidden accessibility control remained active")
    owner.isHidden = false; owner.removeFromSuperview()
    try check(!button.accessibilityPerformPress(), "Detached accessibility control remained active")
    let badge = TurnBadgeView()
    badge.show(initials: "ABC", portrait: nil)
    try check(!badge.isHidden && badge.accessibilityLabel() == "ABC's turn", "Turn badge did not identify player")
    badge.show(initials: nil, portrait: nil)
    try check(badge.isHidden, "Solo game retained turn badge")
    print("PASS context-aware help, scalable pages, accessible actions and turn badge")
  }
  fileprivate func testControllerQoL() async throws {
    GameScreen.shared.dismissAll()
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 620), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 620))
    host.makeKeyAndOrderFront(nil)
    defer { host.orderOut(nil) }
    let keyboard = GameplayKeyboard(window: host), speed = GameSpeedControl()
    keyboard.active = { true }; keyboard.speedControl = speed
    let driver = GameplayController(keyboard: keyboard, pollsAutomatically: false)
    var interruptions = 0
    keyboard.onInterruption = { interruptions += 1 }
    driver.disconnect()
    try check(interruptions == 0, "An unused controller paused keyboard play")
    var assigned = 0, escaped = 0, paused = 0, retried = 0, rewound = 0, steps: [Int] = []
    keyboard.assignSelected = { assigned += 1 }; keyboard.escape = { escaped += 1 }; keyboard.togglePause = { paused += 1 }
    keyboard.retry = { retried += 1 }; keyboard.rewind = { rewound += 1 }; keyboard.step = { steps.append($0) }
    driver.processButtons([], at: 0, playing: true)
    for (index, rate) in [2.0, 1, 2, 1].enumerated() {
      let time = Double(index + 1)
      driver.processButtons([.rightTrigger], at: time, playing: true)
      driver.processButtons([], at: time + 0.05, playing: true)
      try check(speed.target == rate, "RT tap did not follow the F speed sequence")
    }
    driver.processButtons([.rightTrigger], at: 7, playing: true)
    for time in [7.3, 7.8, 8.3, 8.8, 9.1] { speed.update(at: time, active: true) }
    try check(speed.target == 10, "RT did not ramp to 10x")
    driver.processButtons([], at: 9.2, playing: true); speed.update(at: 9.5, active: true)
    try check(speed.multiplier == 1, "RT release did not ease back to cruising speed")
    driver.processButtons([.rightTrigger], at: 10, playing: true); driver.processButtons([], at: 10.05, playing: true)
    driver.processButtons([.rightTrigger], at: 10.2, playing: true)
    driver.processButtons([], at: 10.25, playing: true)
    try check(speed.multiplier == 1, "RT tap did not exit immediately on release")
    speed.variableEnabled = false; speed.setFast(true)
    driver.processButtons([.rightTrigger], at: 12, playing: true)
    driver.processButtons([.rightTrigger, .b], at: 12.5, playing: true)
    driver.processButtons([], at: 13, playing: true)
    try check(!speed.isFast && escaped == 0, "B's quick exit was undone on trigger release")
    let pausesAtNormalSpeed = paused
    driver.processButtons([.b], at: 14, playing: true); driver.processButtons([], at: 14.1, playing: true)
    try check(paused == pausesAtNormalSpeed + 1 && escaped == 0, "B at 1x did not pause gameplay")
    driver.processButtons([.menu], at: 14.11, playing: true); driver.processButtons([], at: 14.12, playing: true)
    try check(escaped == 1, "Menu did not open the game menu at 1x")
    speed.setFast(false)
    driver.processButtons([.rightTrigger], at: 14.2, playing: true)
    driver.processButtons([.b], at: 14.6, playing: true)
    driver.processButtons([], at: 14.7, playing: true)
    try check(!speed.isFast && escaped == 1 && paused == pausesAtNormalSpeed + 1, "B paused or opened a menu when cancelling a temporary legacy boost")
    speed.variableEnabled = true
    keyboard.controllerTapSpeed = { false }
    driver.processButtons([.rightTrigger], at: 15, playing: true); driver.processButtons([], at: 15.05, playing: true)
    try check(!speed.isFast, "The hold-only preference did not suppress taps")
    keyboard.controllerTapSpeed = { true }
    for (index, button) in [ControllerBindings.Button.menu, .b, .leftShoulder, .rightShoulder].enumerated() {
      driver.processButtons([.leftTrigger, button], at: 16 + Double(index), playing: true)
      driver.processButtons([], at: 16.1 + Double(index), playing: true)
    }
    try check(retried == 1 && rewound == 1 && steps == [-1, 1], "Controller retry/rewind/step routing failed")
    driver.processButtons([.rightTrigger], at: 21, playing: true)
    driver.disconnect()
    try check(interruptions == 1, "Disconnecting the active controller did not pause")
    try check(!speed.isFast, "Disconnect selected a speed instead of cancelling the boost")
    driver.processButtons([.a], at: 22, playing: true)
    try check(assigned == 0, "Reconnect replayed a held assign button")
    driver.processButtons([], at: 22.1, playing: true)
    driver.processButtons([.a], at: 22.2, playing: true)
    try check(assigned == 1, "Assignment did not return after button release")
    driver.processButtons([], at: 22.3, playing: true)

    let deck = LevelHintCatalogue.load()!.0.levels[30].deck
    keyboard.hints = { LevelHintWindow.shared.show(deck, owner: host) }
    driver.processButtons([.leftTrigger, .y], at: 24, playing: true)
    try check(LevelHintWindow.shared.page != nil && keyboard.controllerIsAvailable(applicationActive: true),
      "The hint page disabled its controller")
    driver.processButtons([.a, .leftTrigger], at: 24.1, playing: false)
    try check(LevelHintWindow.shared.revealedTier == 0, "A held button exposed a hint during the page transition")
    driver.processButtons([], at: 24.2, playing: false)
    // Controller focus starts on the page's primary action: the next hint.
    driver.processButtons([.a], at: 24.5, playing: false)
    driver.processButtons([.a], at: 24.6, playing: false)
    try check(LevelHintWindow.shared.revealedTier == 1 && assigned == 1, "One controller press skipped hints or assigned behind them")
    driver.processButtons([], at: 24.7, playing: false)
    driver.processButtons([.leftTrigger, .b], at: 24.8, playing: false)
    try check(LevelHintWindow.shared.page == nil, "B did not close hints while LT was still held")

    keyboard.controllerAction(.help)
    try check(keyboard.controllerMenuRoot != nil && keyboard.controllerIsAvailable(applicationActive: true), "Controller help sheet became unreachable")
    try await Task.sleep(nanoseconds: 500_000_000)
    for _ in 0..<12 {
      if (keyboard.focusedControllerControl as? NSButton)?.title == L10n.text("Level hints") { break }
      keyboard.controllerMenuAction(.focusUnassigned(1))
    }
    let helpSelection = (keyboard.focusedControllerControl as? NSButton)?.title ?? "none"
    try check(helpSelection == L10n.text("Level hints"), "The controller could not reach Level hints")
    keyboard.controllerMenuAction(.assign)
    try await Task.sleep(nanoseconds: 500_000_000)
    try check(LevelHintWindow.shared.page != nil, "Controller could not select the hints button in controls help; selected \(helpSelection), sheet remains \(host.attachedSheet != nil)")
    keyboard.controllerMenuAction(.cancel)

    let settingsCaller = GameScreen.shared.controllerPage(in: host)
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    keyboard.settings = { preferences.show() }
    keyboard.controllerAction(.settings)
    guard let settingsPage = GameScreen.shared.controllerPage(in: host) else {
      throw IntegrationFailure(message: "Controller settings command did not open Settings")
    }
    try check(settingsPage !== settingsCaller, "Settings did not open above its caller")
    keyboard.controllerMenuAction(.cycle(1))
    func chooseControllerSetting(_ title: String) throws {
      // Navigation is pinned outside the settings body. Find each control
      // through real D-pad steps instead of assuming its old row offset.
      for _ in 0..<20 {
        if (keyboard.focusedControllerControl as? NSButton)?.title == title {
          keyboard.controllerMenuAction(.assign)
          return
        }
        keyboard.controllerMenuAction(.rate(-1))
      }
      throw IntegrationFailure(message: "Controller could not reach setting: " + title)
    }
    try chooseControllerSetting(L10n.text("Tap RT to toggle fast-forward"))
    try check(!preferences.current.controllerTapSpeed, "D-pad and A could not change the trigger setting")
    try chooseControllerSetting(L10n.text("Swap sticks"))
    try check(preferences.current.controllerSwapSticks, "D-pad and A could not swap sticks")
    if let page = keyboard.controllerMenuRoot {
      page.layoutSubtreeIfNeeded()
      let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
      page.cacheDisplay(in: page.bounds, to: bitmap)
      let output = URL(fileURLWithPath: ".build/controller-qol/settings.png")
      try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output)
    }
    keyboard.controllerMenuAction(.cancel)
    try check(!GameScreen.shared.contains(settingsPage)
      && GameScreen.shared.controllerPage(in: host) === settingsCaller,
      "B did not close Settings and return to its caller")
    GameScreen.shared.dismissAll()
    keyboard.controllerEnabled = { false }
    try check(!keyboard.controllerPlaying, "Disabled controller stayed active during gameplay")
    keyboard.controllerEnabled = { true }; keyboard.ownsController = { false }
    try check(!keyboard.controllerIsAvailable(applicationActive: true), "An inactive engine claimed controller input")
    keyboard.ownsController = { true }
    try check(!keyboard.controllerIsAvailable(applicationActive: false), "Controller input leaked into another app")
    let navigation = ControllerMenuNavigator(), menu = NSView(frame: host.contentView!.bounds)
    let choices = NSPopUpButton(frame: CGRect(x: 10, y: 10, width: 200, height: 30))
    choices.autoenablesItems = false; choices.addItems(withTitles: ["First", "Unavailable", "Last"])
    choices.item(at: 1)?.isEnabled = false; menu.addSubview(choices)
    navigation.handle(.focusUnassigned(1), in: menu)
    try check(choices.indexOfSelectedItem == 2, "Controller navigation became stuck at an unavailable setting")
    navigation.handle(.focusUnassigned(-1), in: menu)
    try check(choices.indexOfSelectedItem == 0, "Controller navigation did not skip unavailable settings in reverse")
    print("PASS actual controller dispatch: RT tiers/hold/release, rapid and B exits, reconnect, hints, sheets, settings and ownership")
  }

  fileprivate func testLeaderboardActions() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    settings.music = .silent; settings.musicVolume = 0; settings.soundVolume = 0
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 0)
    let classicContext = leaderboardReplayContext()!
    let l2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
    let l2Context = l2.testLeaderboardContext()!
    let l3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
    let l3Context = l3.leaderboardReplayContext()
    defer { GameScreen.shared.dismissAll(); l2.stop(); l2.window?.orderOut(nil); l3.stop(); l3.window?.orderOut(nil); returnToLibrary() }
    var terrain = try NeoLemmixTerrain(width: 512, height: 96)
    for x in 0..<512 { terrain.setSolid(true, x: x, y: 48) }
    let neoInitial = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1, requiredToSave: 1,
      spawnInterval: 4, entrances: [], preplacedLemmings: [.init(position: .init(x: 20, y: 48))],
      skills: [.walker: .infinite, .builder: .finite(5)]))
    let classicFloor = Data((0..<(128 * 96)).map { UInt8($0 / 128 >= 48 ? 1 : 0) })
    let liveClassic = ClassicSession(simulation: try ClassicDOSSimulation(terrain: .init(width: 128, height: 96,
      solidMask: classicFloor, steelMask: Data(repeating: 0, count: 128 * 96)), configuration: .init(totalLemmings: 1,
      requiredToSave: 1, timeLimitTicks: 1000, initialReleaseRate: 99, entrances: [.init(x: 40, y: 20)],
      initialSkills: [.climber: 1], maximumX: 127, maximumY: 95)), width: 128, height: 96)
    for _ in 0..<100 where liveClassic.lemmings.isEmpty { liveClassic.tick() }
    try check(liveClassic.assign(skillIndex: ClassicSkill.allCases.firstIndex(of: .climber)!, to: 0) == nil, "Live Classic fixture rejected climber")
    liveClassic.nuke(); liveClassic.tick(); liveClassic.undoNuke()
    liveClassic.adjustRate(by: -1); liveClassic.nuke()
    for _ in 0..<3000 where !liveClassic.isComplete { liveClassic.tick() }
    let liveConditions = TrolleyConditions(gameID: "lemmings", packID: "fixture", levelID: "1", levelFingerprint: "fixture",
      rulesetVersion: "test", physicsMode: "test", population: 1, rescueRequirement: 1, startingSkills: ["climber": 1], timeLimitSeconds: nil)
    let liveLevel = ArcadeLevel(id: "fixture", title: "Fixture", game: "lemmings", rules: "test", total: 1, required: 1, conditions: liveConditions)
    let liveRun = ArcadeRun(profileID: ArcadeProfile.legacyID, level: liveLevel, saved: liveClassic.saved, didWin: liveClassic.didWin,
      skills: liveClassic.skillAssignments, seconds: Double(liveClassic.currentTick) / 17, assisted: liveClassic.usedRewind)
    let liveReplay = try LeaderboardActionReplay.capture(run: liveRun, initial: .classic(liveClassic.initialSimulation), final: .classic(liveClassic.simulation),
      commands: liveClassic.recoveryEvents.map(LeaderboardActionReplay.Command.classic))
    _ = try liveReplay.checked(initial: .classic(liveClassic.initialSimulation))
    try check(liveReplay.assisted && liveReplay.commands.filter { $0.action == "nuke" }.count == 1, "Undone live input leaked into replay")
    // Storage and sharing use temporary players and a fake transport.
    let oldStore = ArcadeStore.shared, oldService = HostedRankings.shared
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent("action-replay-test-" + UUID().uuidString)
    let suite = "action-replay-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let store = ArcadeStore(file: storage.appendingPathComponent("records.json"), bundledProofs: nil)
    let player = store.addProfile(initials: "ACT", portrait: 1, select: false)!
    let transport = ActionBoardTransport()
    let service = HostedRankings(endpoint: URL(string: "https://example.invalid/rankings"), transport: transport, defaults: defaults,
      credentials: { _ in String(repeating: "a", count: 64) })
    service.networkEnabled = true; ArcadeStore.shared = store; HostedRankings.shared = service
    defer { ArcadeStore.shared = oldStore; HostedRankings.shared = oldService; defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: storage) }
    let storedRun = ArcadeRun(profileID: player.id, level: liveLevel, saved: liveClassic.saved, didWin: liveClassic.didWin,
      skills: liveClassic.skillAssignments, seconds: Double(liveClassic.currentTick) / 17, assisted: liveClassic.usedRewind, telemetry: TrolleyCapture.telemetry(liveClassic))
    try check(store.record(storedRun)?.trolley != nil, "Replay attempt was not stored in the ranked history")
    await store.preserveActions(run: storedRun, initial: .classic(liveClassic.initialSimulation), final: .classic(liveClassic.simulation),
      commands: try liveClassic.recoveryEvents.map(LeaderboardActionReplay.Command.classic))?.value
    try check(store.actionReplayURL(attemptID: storedRun.id) != nil && transport.requests.isEmpty, "Action storage uploaded without consent")
    service.setSharing(true, profile: player.id)
    for _ in 0..<500 where service.syncing { try await Task.sleep(nanoseconds: 10_000_000) }
    try check(!service.syncing && transport.requests.contains { $0.httpMethod == "PUT" && $0.url!.path.contains("/v1/actions/") }, "Sharing omitted action replay")
    try check(!transport.requests.contains { $0.url!.path.contains("/v1/replays/") }, "Sharing uploaded a video")
    let storedReplay = try JSONDecoder().decode(LeaderboardActionReplay.self, from: transport.payload)
    try check(storedReplay.runID == storedRun.id, "Uploaded replay belongs to another attempt")
    transport.hash = ArcadeStore.fingerprint(transport.payload)
    let entry = HostedBoard.Entry(rank: 10, name: "ACT", score: 0, runID: storedRun.id, replay: false, actionReplay: true)
    var opened = 0
    service.playbackActions(entry, conditions: liveConditions) { replay, _ in if replay.runID == storedRun.id { opened += 1 } }
    for _ in 0..<500 where service.busy { try await Task.sleep(nanoseconds: 1_000_000) }
    try check(opened == 1 && transport.requests.last?.value(forHTTPHeaderField: "Authorization") == nil, "Top-ten browsing needed a private credential")
    transport.hash = "wrong"
    service.playbackActions(entry, conditions: liveConditions) { _, _ in opened += 1 }
    for _ in 0..<500 where service.busy { try await Task.sleep(nanoseconds: 1_000_000) }
    try check(opened == 1 && service.status.contains("unavailable"), "Corrupt download opened")
    let downloads = transport.downloads
    service.playbackActions(.init(rank: 11, name: "ACT", score: 0, runID: storedRun.id, replay: false, actionReplay: true), conditions: liveConditions) { _, _ in opened += 1 }
    try check(downloads == transport.downloads, "Rank eleven downloaded actions")
    service.setSharing(false, profile: player.id)
    let retainedURL = store.actionReplayURL(attemptID: storedRun.id)!
    try check(store.deleteProfile(player.id) && !FileManager.default.fileExists(atPath: retainedURL.path), "Profile deletion retained actions")
    for _ in 0..<500 where service.busy { try await Task.sleep(nanoseconds: 1_000_000) }
    ArcadeStore.shared = oldStore; HostedRankings.shared = oldService
    print("PASS live Classic inputs/undo, local retention, opt-in action upload, no video upload, unauthenticated top-ten downloads, checksum rejection and profile deletion")
    let captures = URL(fileURLWithPath: ".build/action-replay/screens")
    try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
    let initialStates: [ActionReplayState] = [classicContext.initial, l2Context.initial, l3Context.initial, .neolemmix(neoInitial)]
    for initial in initialStates {
      var state = initial
      for _ in 0..<120 where !state.complete { state.step() }
      var commands: [LeaderboardActionReplay.Command] = []
      func command(_ c: LeaderboardActionReplay.Command) throws { try state.apply(c); commands.append(c) }
      switch state {
      case .classic:
        try command(.init(tick: state.tick, action: "rate", value: 99))
        try command(.init(tick: state.tick, action: "nuke"))
      case .lemmings2:
        try command(.init(tick: state.tick, action: "fan", x: 100, y: 50, held: true))
        state.step()
        try command(.init(tick: state.tick, action: "aim", x: 100, y: 50, held: false))
        try command(.init(tick: state.tick, action: "releasePointer"))
        try command(.init(tick: state.tick, action: "nuke"))
      case .lemmings3:
        try command(.init(tick: state.tick, action: "blocker", lemming: 0))
        for _ in 0..<30 { state.step() }
        try command(.init(tick: state.tick, action: "abort"))
      case .neolemmix:
        try command(.init(tick: state.tick, action: "assign", lemming: 0, skill: 1))
        try command(.init(tick: state.tick, action: "rate", value: 1))
        try command(.init(tick: state.tick, action: "nuke"))
      }
      for _ in 0..<3000 where !state.complete { state.step() }
      try check(state.complete, initial.engine + " action fixture did not finish")
      let conditions = TrolleyConditions(gameID: initial.engine == "classic" ? "lemmings" : initial.engine,
        packID: "action-test", levelID: "1", levelFingerprint: try initial.hash(), rulesetVersion: "test", physicsMode: "test",
        population: initial.population, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: nil)
      let level = ArcadeLevel(id: conditions.fingerprint, title: initial.engine, game: initial.engine, rules: "test", total: initial.population, required: 1, conditions: conditions)
      let skillCount = commands.filter { $0.action == "assign" || $0.action == "blocker" }.count
      let run = ArcadeRun(profileID: ArcadeStore.shared.records.activeProfileID, level: level, saved: state.saved,
        didWin: state.didWin, skills: ["used": skillCount], seconds: Double(state.tick) / state.ticksPerSecond, assisted: false)
      let replay = try LeaderboardActionReplay.capture(run: run, initial: initial, final: state, commands: commands)
      let bytes = try JSONEncoder().encode(replay)
      let decoded = try JSONDecoder().decode(LeaderboardActionReplay.self, from: bytes)
      var cursor = try decoded.checked(initial: initial)
      try cursor.seek(to: state.tick)
      try check(try cursor.state.hash() == state.hash(), initial.engine + " replay changed the final state")
      try cursor.seek(to: 100); let middle = try cursor.state.hash()
      try cursor.seek(to: 0); try cursor.seek(to: 100)
      try check(try cursor.state.hash() == middle, initial.engine + " rewind changed state")
      var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
      try check(Set(object.keys) == Set(["version", "runID", "conditions", "engine", "engineFingerprint", "initialStateHash", "finalStateHash", "ticks", "saved", "population", "skills", "won", "assisted", "commands"]), "Action file includes saved states or private identity")
      for key in ["initialStateHash", "finalStateHash", "skills"] {
        let previous = object[key]
        if key == "skills" { object[key] = 999 } else { object[key] = String(repeating: "0", count: 64) }
        let bad = try JSONDecoder().decode(LeaderboardActionReplay.self, from: JSONSerialization.data(withJSONObject: object))
        var rejected = false
        do { _ = try bad.checked(initial: initial) } catch { rejected = true }
        try check(rejected, initial.engine + " accepted changed " + key)
        object[key] = previous
      }
      var invalid = try ActionReplayCursor(replay: replay, initial: initial)
      var badState = invalid.state
      var rejected = false
      do { try badState.apply(.init(tick: badState.tick, action: "assign", lemming: 999999, skill: 99)) } catch { rejected = true }
      try check(rejected, initial.engine + " accepted invalid skill input")
      try invalid.seek(to: 100)
      let context = initial.engine == "classic" ? classicContext : initial.engine == "lemmings2" ? l2Context : initial.engine == "lemmings3" ? l3Context : nil
      if let context {
        let (field, render) = try context.makeField()
        let controller = LeaderboardReplayWindow(cursor: try replay.checked(initial: initial), field: field, render: render, title: initial.engine)
        window.setContentSize(CGSize(width: 1120, height: 720))
        var resumes = 0
        controller.show(owner: window, resume: { resumes += 1 })
        for (name, tick) in [("start", 0), ("middle", 100), ("end", state.tick), ("rewound", 100)] {
          controller.seek(tick); window.contentView?.layoutSubtreeIfNeeded(); controller.page.layoutSubtreeIfNeeded()
          func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
          invalidate(controller.page); controller.page.displayIfNeeded(); CATransaction.flush()
          let bitmap = controller.page.bitmapImageRepForCachingDisplay(in: controller.page.bounds)!
          controller.page.cacheDisplay(in: controller.page.bounds, to: bitmap)
          try bitmap.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent(initial.engine + "-" + name + ".png"))
          let buttons = controller.page.subviews.compactMap { $0 as? GameActionButton }
          for button in buttons {
            try check(controller.page.bounds.contains(button.frame), "Replay target clipped")
            try check(buttons.filter { $0 !== button }.allSatisfy { !$0.frame.intersects(button.frame) }, "Replay targets overlap")
            try check(controller.page.hitTest(CGPoint(x: button.frame.midX, y: button.frame.midY)) === button, "Replay target has no hit region")
          }
        }
        let step = controller.page.subviews.compactMap { $0 as? GameActionButton }.first { $0.title == "Step +1" }!
        step.performClick(nil)
        try check(controller.cursor.state.tick == 101, "Replay step did not advance one tick")
        let play = controller.page.subviews.compactMap { $0 as? GameActionButton }.first { $0.title == "Play" }!
        play.performClick(nil)
        try check(play.title == "Pause", "Replay did not enter its playing state")
        try await Task.sleep(nanoseconds: 130_000_000)
        try check(controller.cursor.state.tick > 101, "Replay timer did not advance")
        play.performClick(nil)
        try check(play.title == "Play", "Replay did not return to its paused state")
        let speed = controller.page.subviews.compactMap { $0 as? GameActionButton }.first { $0.title == "Speed 1x" }!
        for expected in ["Speed 2x", "Speed 5x", "Speed 1x"] {
          speed.performClick(nil); try check(speed.title == expected, "Replay speed state did not cycle")
        }
        window.setContentSize(CGSize(width: 760, height: 520))
        window.contentView?.layoutSubtreeIfNeeded(); controller.page.layoutSubtreeIfNeeded()
        func invalidateCompact(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidateCompact) }
        invalidateCompact(controller.page); controller.page.displayIfNeeded(); CATransaction.flush()
        let compact = controller.page.bitmapImageRepForCachingDisplay(in: controller.page.bounds)!
        controller.page.cacheDisplay(in: controller.page.bounds, to: compact)
        try compact.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent(initial.engine + "-compact.png"))
        let compactButtons = controller.page.subviews.compactMap { $0 as? GameActionButton }
        try check(compactButtons.allSatisfy { controller.page.bounds.contains($0.frame) }, "Compact replay clipped a control")
        let back = compactButtons.first { $0.title == "Back" }!
        back.performClick(nil)
        try check(resumes == 1 && controller.page.window == nil, "Replay did not restore its owner once")
      }
      print("PASS \(initial.engine) bounded action-only format, commands, final verification, tamper rejection, seek and replay render targets")
    }
  }

  fileprivate func testResultNavigation() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let previousStore = ArcadeStore.shared, previousHosted = HostedRankings.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("result-navigation-" + UUID().uuidString)
    let suite = "result-navigation-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let store = ArcadeStore(file: folder.appendingPathComponent("records.json"), bundledProofs: nil)
    let transport = ResultBoardTransport()
    let service = HostedRankings(endpoint: URL(string: "https://example.invalid/rankings"), transport: transport, defaults: defaults,
      credentials: { _ in throw IntegrationFailure(message: "Browsing requested a credential") })
    service.networkEnabled = true
    ArcadeStore.shared = store; HostedRankings.shared = service
    defer {
      GameScreen.shared.dismissAll(); returnToLibrary()
      ArcadeStore.shared = previousStore; HostedRankings.shared = previousHosted
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: folder)
    }
    settings.music = .silent; settings.musicVolume = 0; settings.soundVolume = 0
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 0); phase = .results
    installKeyboardShortcuts()
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2, select: false)!
    store.prepareHotSeat()
    if !store.sessionProfileIDs.contains(guest.id) { store.toggleSessionProfile(guest.id) }
    window.setContentSize(CGSize(width: 1120, height: 720))
    let sharedID = store.hotSeatID, runID = arcadeRunID
    let view = ArcadeWindow.shared.arcadeView
    let captures = URL(fileURLWithPath: ".build/result-navigation")
    try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
    func render(_ name: String) throws {
      if view.mode == .earnedRewards { view.returnFromEarnedRewards() }
      if view.mode == .result { view.finishCelebration() }
      window.contentView?.layoutSubtreeIfNeeded()
      view.layoutSubtreeIfNeeded()
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw IntegrationFailure(message: "No result render") }
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent(name + ".png"))
      try checkCompactResultActions(view)
      let buttons = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.filter { $0.accessibilityRole() == .button }
      if view.mode == .result, let primary = buttons.first(where: { $0.accessibilityLabel() == view.primaryResultTitle
        || (view.cleared && ($0.accessibilityLabel() ?? "").hasPrefix(view.continueTitle)) }) {
        try check(buttons.allSatisfy { $0.localFrame.maxY <= primary.localFrame.maxY + 1 },
          "A result action sits below the primary action")
        try check(buttons.filter { abs($0.localFrame.midY - primary.localFrame.midY) < 1 }
          .allSatisfy { $0.localFrame.maxX <= primary.localFrame.maxX + 1 },
          "The primary result action is not rightmost")
      }
      for button in buttons {
        try check(view.bounds.contains(button.localFrame), "Result action is clipped: " + (button.accessibilityLabel() ?? ""))
        if ["Hot Seat", "Worldwide", "This level >", "This level *", "All levels >", "All levels *", "Worldwide >", "Worldwide *"].contains(button.accessibilityLabel() ?? "") {
          try check(buttons.filter { $0 !== button }.allSatisfy { !$0.localFrame.intersects(button.localFrame) },
            "Navigation action target overlaps: " + (button.accessibilityLabel() ?? ""))
          try check(view.hitTest(CGPoint(x: button.localFrame.midX, y: button.localFrame.midY)) === view, "Navigation action has no mouse target")
        }
      }
    }
    func press(_ title: String) throws {
      try render("current")
      let action = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityRole() == .button && $0.accessibilityLabel() == title }
      try check(action?.accessibilityPerformPress() == true, "Missing result action: " + title)
    }
    func waitBoard() async throws {
      for _ in 0..<200 where service.busy { try await Task.sleep(nanoseconds: 5_000_000) }
      try check(!service.busy, "Community board did not finish")
    }
    for game in ["lemmings", "lemmings2", "lemmings3"] {
      let conditions = TrolleyConditions(gameID: game, packID: "test", levelID: "1", levelFingerprint: "abc", rulesetVersion: "v1", physicsMode: "classic", population: 10, rescueRequirement: 5, startingSkills: [:], timeLimitSeconds: nil)
      let level = ArcadeLevel(id: game, title: "Navigation test", game: game, rules: "v1", total: 10, required: 5, conditions: conditions)
      for solo in [false, true] {
        if solo { store.endHotSeat() } else { _ = store.resumeHotSeat(id: sharedID!) }
        for saved in [0, 6, 10] {
          let attempt = ArcadeRun(profileID: host, level: level, saved: saved, didWin: saved >= 5, skills: [:], seconds: 20)
          guard let preview = store.previewReport(for: attempt) else { throw IntegrationFailure(message: "Missing result preview") }
          ArcadeWindow.shared.showResult(preview, owner: window, retry: {}, next: {}, replay: { _ in })
          try render(game + (solo ? "-solo-" : "-hot-seat-") + String(saved))
          if solo {
            let primary = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
              .first { $0.accessibilityRole() == .button && $0.accessibilityLabel() == view.primaryResultTitle }!
            let oldRetry = view.onRetry, oldContinue = view.onContinue
            var clicks = 0
            view.onRetry = { clicks += 1 }; view.onContinue = { clicks += 1 }
            let location = view.convert(CGPoint(x: primary.localFrame.midX, y: primary.localFrame.midY), to: nil)
            let click = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0,
              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            view.mouseDown(with: click)
            view.onRetry = oldRetry; view.onContinue = oldContinue
            try check(clicks == 1, "The primary result target did not dispatch its visible action")
          }
          if saved == 0 {
            ArcadeWindow.shared.showResult(preview, owner: window, retry: {}, next: {}, replay: { _ in }, later: {}, hints: {})
            try render(game + (solo ? "-solo-later" : "-hot-seat-later"))
          }
        }
      }
      _ = store.resumeHotSeat(id: sharedID!)
      let run = ArcadeRun(profileID: host, level: level, saved: 9, didWin: true, skills: [:], seconds: 20)
      let report = store.record(run)!
      ArcadeWindow.shared.showResult(report, owner: window, retry: {}, next: {}, replay: { _ in })
      try render(game + "-result")
      try press("Details"); try press("Worldwide")
      try check(!view.usesGameCenter && view.boardScope == .worldwide && service.busy, "Worldwide did not open community boards")
      try render(game + "-loading"); try await waitBoard()
      try check(service.board?.entries.first?.name == "PAL" && transport.requests.last?.url?.query?.contains(conditions.fingerprint) == true,
        "Community board used the wrong game's conditions")
      try check(transport.requests.allSatisfy { $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "Authorization") == nil }
        && !service.sharing(host), "Browsing shared records or required an account")
      try render(game + "-worldwide")
      try press("Back"); try press("Back to result")
      try check(view.mode == .result && view.report?.run.id == run.id && store.hotSeatID == sharedID, "Returning from Worldwide changed the turn")
    }
    let lastReport = view.report!
    transport.board = .init(entries: [], page: 0, hasMore: false, verification: "community")
    try press("Details"); try press("Worldwide"); try await waitBoard(); try render("worldwide-empty")
    try check(service.board?.entries.isEmpty == true, "Empty community board was hidden")
    transport.code = 503
    try press("Worldwide *"); try await waitBoard(); try render("worldwide-offline")
    try check(service.board == nil && service.status.contains("Offline"), "Unavailable community board retained stale rows")
    try press("Game Center >"); try render("game-center")
    try check(view.usesGameCenter, "Game Center provider did not stay separate")
    transport.code = 200
    try press("Worldwide *"); try await waitBoard()
    try check(!view.usesGameCenter, "Worldwide did not return to community boards")
    ArcadeWindow.shared.showRecords(level: ArcadeLevel(id: "legacy", title: "Older record", game: "lemmings", rules: "v1", total: 10, required: 5), owner: window)
    try render("legacy-records"); try press("Worldwide >"); try await waitBoard()
    try check(view.hostedCategory == .stars && !view.usesGameCenter, "Older records could not browse community career boards")
    ArcadeWindow.shared.showResult(lastReport, owner: window, retry: {}, next: {}, replay: { _ in })
    sequencePlayingIdentity = LevelCatalogueIdentity(engine: .classic, packID: "test", levelID: "1")
    phase = .playing
    showHotSeat()
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Run in progress", "Unfinished sequence lost its navigation guard")
    (GameScreen.shared.controllerPage(in: window) as? GameMenuPage)?.onBack?()
    phase = .results
    try press("Hot Seat")
    guard let confirmation = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else { throw IntegrationFailure(message: "Hot Seat rejected a result in a sequence") }
    try check(confirmation.accessibilityLabel() == "Change Hot Seat players?", "Hot Seat showed a run-in-progress error")
    confirmation.onBack?()
    try check(sequencePlayingIdentity != nil && store.hotSeatID == sharedID && arcadeRunID == runID && view.mode == .result,
      "Cancelling Hot Seat setup changed the run")
    // The P shortcut must use the same confirmation as the pointer target.
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber,
      context: nil, characters: "p", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35)!
    view.keyDown(with: event)
    guard let page = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else { throw IntegrationFailure(message: "P did not confirm Hot Seat setup") }
    func buttons(_ root: NSView) -> [NSButton] { (root as? NSButton).map { [$0] } ?? root.subviews.flatMap(buttons) }
    guard let save = buttons(page).first(where: { $0.title == "Save and return to library" }) else { throw IntegrationFailure(message: "No saved Hot Seat exit") }
    save.performClick(nil)
    try check(sequencePlayingIdentity == nil && view.mode == .hotSeat && store.hotSeatID == sharedID && store.playingProfileID == host,
      "Hot Seat setup did not return safely to the library")
    try render("hot-seat-setup")
    print("PASS Classic/L2/L3 primary result placement and mouse targets across solo/Hot Seat success, partial success, failure and Try Later; Hot Seat confirmation/cancellation/saved exit and P shortcut; shared community navigation, loading/empty/offline states, legacy records, provider selection, account-free browsing and return targets")
  }

  fileprivate func testHotSeatBoundaries() throws {
    GameScreen.shared.dismissAll()
    let previous = ArcadeStore.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("seat-boundaries-\(UUID().uuidString)")
    let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
    ArcadeStore.shared = store
    defer { GameScreen.shared.dismissAll(); store.endHotSeat(); ArcadeStore.shared = previous }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    selectDataSet(); loadLevel(at: 30); phase = .playing
    installKeyboardShortcuts()
    _ = store.passSessionTurn(after: host)
    refreshTurnDisplay()
    try check(arcadeProfileID == host && playfield.turnInitials == store.records.profile(host)?.initials,
      "Classic badge displayed the queued player instead of the attempt owner")
    let sharedID = store.hotSeatID
    let runID = arcadeRunID
    let tick = session!.currentTick
    let view = ArcadeWindow.shared.arcadeView
    for screen: GamePhase in [.playing, .briefing, .results] {
      phase = screen
      view.mode = .details
      view.openSession()
      guard let confirmation = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
        throw IntegrationFailure(message: "Info Players link skipped Hot Seat confirmation")
      }
      confirmation.onBack?()
      try check(store.hotSeatID == sharedID && arcadeRunID == runID && session?.currentTick == tick && phase == screen,
        "Cancelling player setup changed the shared run")
    }
    showProfiles()
    try check(view.canSwitch && store.hotSeatID == sharedID && arcadeRunID == runID,
      "A completed Hot Seat turn could not select another profile")
    view.selectProfile(guest); view.performProfilePrimaryAction()
    try check(store.hotSeatID == sharedID && arcadeRunID == runID,
      "Profile selection changed a shared run before confirmation")
    (GameScreen.shared.controllerPage(in: window) as? GameMenuPage)?.onBack?()
    try check(store.hotSeatID == sharedID && arcadeRunID == runID,
      "Cancelling a profile switch changed the shared run")
    window.contentView?.layoutSubtreeIfNeeded()
    view.layoutSubtreeIfNeeded()
    let profileBitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: profileBitmap)
    let profileCapture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/session-ui/hot-seat-profiles.png")
    try FileManager.default.createDirectory(
      at: profileCapture.deletingLastPathComponent(), withIntermediateDirectories: true)
    try profileBitmap.representation(using: .png, properties: [:])!.write(to: profileCapture)
    guard let directSolo = view.accessibilityChildren()?.compactMap({ $0 as? GameAccessibleElement })
      .first(where: { $0.accessibilityLabel() == "Return to solo" }) else {
      throw IntegrationFailure(message: "Players did not expose Return to solo during Hot Seat")
    }
    try check(directSolo.accessibilityPerformPress(), "Players Return to solo has no input target")
    guard let directConfirmation = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
      buttons(directConfirmation).contains(where: { $0.title == "Return to solo" }) else {
      throw IntegrationFailure(message: "Players Return to solo bypassed confirmation")
    }
    directConfirmation.onBack?()
    try check(store.hotSeatID == sharedID && arcadeRunID == runID,
      "Cancelling Players Return to solo changed the shared run")
    view.openSession()
    guard let profileConfirmation = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
      throw IntegrationFailure(message: "Profiles Hot Seat action bypassed confirmation")
    }
    profileConfirmation.onBack?()
    try check(store.hotSeatID == sharedID && arcadeRunID == runID, "Profiles Hot Seat action changed the run on cancel")
    GameScreen.shared.dismissAll()
    phase = .playing
    showHotSeat()
    try check(store.hotSeatIsActive && GameScreen.shared.controllerPage(in: window) is GameMenuPage,
      "Changing players skipped the safe exit confirmation")
    func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
    guard let confirm = GameScreen.shared.controllerPage(in: window),
      let leave = buttons(confirm).first(where: { $0.title == "Save and return to library" }) else {
      throw IntegrationFailure(message: "Safe Hot Seat exit has no action")
    }
    leave.performClick(nil)
    try check(view.mode == .hotSeat && view.report == nil && view.onRetry == nil, "Player setup retained an old result action")
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let solo = view.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityLabel() == "Return to solo" }
    try check(solo?.accessibilityPerformPress() == true && store.hotSeatIsActive,
      "Return to solo ended Hot Seat before confirmation")
    (GameScreen.shared.controllerPage(in: window) as? GameMenuPage)?.onBack?()
    view.changeSessionPlayer(guest.id)
    try check(store.hotSeatID == sharedID, "Removing the second player ended Hot Seat before confirmation")
    (GameScreen.shared.controllerPage(in: window) as? GameMenuPage)?.onBack?()
    GameScreen.shared.dismissAll()
    showProfiles()
    guard let profileSolo = view.accessibilityChildren()?.compactMap({ $0 as? GameAccessibleElement })
      .first(where: { $0.accessibilityLabel() == "Return to solo" }),
      profileSolo.accessibilityPerformPress(),
      let soloPage = GameScreen.shared.controllerPage(in: window),
      let leaveSolo = buttons(soloPage).first(where: { $0.title == "Return to solo" }) else {
      throw IntegrationFailure(message: "Players could not confirm Return to solo")
    }
    leaveSolo.performClick(nil)
    try check(!store.hotSeatIsActive && !GameScreen.shared.isPresented,
      "Players Return to solo failed to leave shared play safely")
    try check((try recoveryStore.latest(profileID: host, hotSeatID: sharedID))?.runID == runID,
      "Players Return to solo did not checkpoint the shared attempt")
    print("PASS frozen Classic turn identity, confirmed player changes, cleared result actions and direct profile solo transition")
  }

  fileprivate func testHandoverPreviousLevel() throws {
    GameScreen.shared.dismissAll()
    let previousStore = ArcadeStore.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("handover-retry-\(UUID().uuidString)")
    let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
    ArcadeStore.shared = store
    setAllClassicLevelsUnlocked(true)
    defer {
      handoverRetry = nil; store.endHotSeat(); ArcadeStore.shared = previousStore
      setAllClassicLevelsUnlocked(false)
    }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "UVA", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    selectDataSet()
    settings.display = .flat
    picker.selectItem(at: 2); levelChanged(); advancePhase()
    var completed = flow!
    completed.finishLevel(saved: 10, required: 1, total: 10)
    flow = completed; phase = .results
    _ = store.passSessionTurn(after: host)
    advancePhase()
    try check(flow?.currentLevelIndex == 3 && phase == .briefing && arcadeProfileID == guest.id,
      "Handover did not prepare the next level for UVA")
    try check(playfield.overlayTurnInitials == "UVA" && playfield.overlayHandoverRetryTitle == "Retry last level as UVA",
      "Handover omitted the highlighted player or previous-level retry")
    window.contentView?.layoutSubtreeIfNeeded()
    let bitmap = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds)!
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    let folder = URL(fileURLWithPath: ".build/handover-retry")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("handover.png"))
    let controls = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let retry = controls.first(where: { $0.accessibilityLabel() == "Retry last level as UVA" }),
      let begin = controls.first(where: { $0.accessibilityLabel() == "Begin level" }) else {
      throw IntegrationFailure(message: "Handover actions have no accessible targets")
    }
    try check(retry.accessibilityFrame().maxX <= begin.accessibilityFrame().minX, "Begin level is not the rightmost action")
    let rect = retry.accessibilityFrame()
    let point = playfield.convert(window.convertPoint(fromScreen: CGPoint(x: rect.midX, y: rect.midY)), from: nil)
    playfield.handleClick(at: point)
    try check(flow?.currentLevelIndex == 2 && phase == .playing && session?.currentTick == 0 && arcadeProfileID == guest.id,
      "Retry last level did not start the previous level as UVA")
    try check(isPaused && panel.isPaused, "Classic incoming-player retry did not wait for the player")
    let sameOwner = arcadeProfileID
    self.retry()
    try check(isPaused && session?.currentTick == 0 && arcadeProfileID == sameOwner,
      "Classic same-player Hot Seat retry started running or changed owner")
    try check(flow?.passedCount(inRank: "Fun") == completed.passedCount(inRank: "Fun"), "Retry erased shared completion")
    completed = flow!; completed.finishLevel(saved: 10, required: 1, total: 10)
    flow = completed; phase = .results; advancePhase()
    advancePhase()
    try check(flow?.currentLevelIndex == 3 && phase == .playing && handoverRetry == nil,
      "Beginning the next level retained the old handover retry")
    completed = flow!; completed.finishLevel(saved: 0, required: 1, total: 10)
    flow = completed; phase = .results; advancePhase()
    try check(flow?.currentLevelIndex == 3 && playfield.overlayHandoverRetryTitle == nil,
      "A failed level offered two identical retry actions")
    advancePhase()
    completed = flow!; completed.finishLevel(saved: 10, required: 1, total: 10)
    flow = completed; phase = .results; advancePhase()
    let next = flow?.currentLevelIndex
    store.endHotSeat(); retryPreviousHandoverLevel()
    try check(flow?.currentLevelIndex == next && phase == .briefing, "A stale shared retry crossed into solo play")
    print("PASS green handover identity, mouse retry of the previous level as UVA, rightmost begin action, shared progress and solo boundaries")
  }

  /// Nuking before the first lemming drops is a common way to end a level.
  /// It must reach the result screen from the panel and from the frame loop.
  fileprivate func testEarlyNukeEndsLevel() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    settings.music = .silent; loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    func enterFreshLevel() throws {
      selectDataSet(); loadLevel(at: 0); phase = .playing
      // Nuke timing does not depend on asynchronous campaign solution proofs.
      arcadeLevel = nil
      flow?.selectLevel(rank: 0, position: 0, recordsCampaignProgress: false)
      flow?.beginPlaying()
      GameScreen.shared.dismissAll()
      try check(session?.released == 0 && flow?.screen.isPlaying == true, "Early nuke fixture did not start a fresh level")
    }
    try enterFreshLevel()
    try check(playfield.startCountdown.isActive, "Fresh level did not arm its countdown")
    handle(.nuke)
    try check(session?.isComplete == true && !playfield.startCountdown.isActive,
      "A nuke during the countdown did not complete the level")
    guard case .results(_, 0, _, _)? = flow?.screen else {
      throw IntegrationFailure(message: "A nuke before the drop did not show the result")
    }
    GameScreen.shared.dismissAll()
    try enterFreshLevel()
    playfield.startCountdown.cancel(); isPaused = true
    session?.nuke()
    step()
    guard case .results? = flow?.screen else {
      throw IntegrationFailure(message: "The frame loop left a completed early nuke on the playfield")
    }
    GameScreen.shared.dismissAll()
    print("PASS a nuke before the drop ends the level from the panel and the frame loop")

    let previousHD = settings.hdEffectsEnabled
    defer { settings.hdEffectsEnabled = previousHD }
    for hd in [true, false] {
      settings.hdEffectsEnabled = hd
      failureMusic.update(failed: false, isNuking: false, allPopped: false, now: -5)
      failureMusic.advance(at: -1)
      failureMood.set(active: false, now: -5)
      failureMood.advance(at: -1)
      try enterFreshLevel()
      playfield.startCountdown.cancel()
      for _ in 0..<500 where (session?.released ?? 0) < 3 { session?.tick() }
      try check(session?.lemmings.count == 3, "Nuke return fixture needs three live lemmings")
      session?.nuke()
      try check(session?.canStillReachRequirement == true, "Nuke music fixture must start with a reachable rescue target")
      updateFailureMood(at: 0)
      failureMusic.advance(at: 0.9)
      try check(failureMusic.rate == 1, "Classic nuke slowed music before countdown one")
      var pops = 0, lastPopTime = 0.0, reachedOne = false
      for index in 1...300 {
        session?.tick()
        if session?.lastCues.contains(.explode) == true { pops += 1 }
        let now = Double(index) / 17
        failureMusic.advance(at: now)
        updateFailureMood(at: now)
        if !reachedOne, let ticks = session?.lemmings.compactMap(\.countdown).min() {
          if ticks > ClassicDOSRules.ticksPerSecond {
            try check(failureMusic.rate == 1, "Classic slowed music while the countdown still showed two or more")
          } else {
            reachedOne = true
            try check(failureMusic.rate == 1, "Classic countdown one jumped to funeral speed")
            failureMusic.advance(at: now + 0.03)
            try check(failureMusic.rate < 1, "Classic 2-to-1 countdown did not start the slowdown")
            failureMood.advance(at: now + 0.9)
            try check(session?.canStillReachRequirement == true && failureMood.amount == 0,
              "Classic nuke slowdown desaturated a recoverable run")
          }
        }
        if pops == 3 { lastPopTime = now; break }
        if hd && index >= 79 {
          nukeMood.advanceReturn(at: now + 0.14)
          try check(nukeMood.amount == 1, "Classic opened its nuke filter before the final pop")
        }
      }
      try check(reachedOne && pops == 3 && session?.isComplete == false, "Classic did not retain its explosion tails after three pops")
      updateFailureMood(at: lastPopTime + NukeMusicSweep.returnDuration / 2)
      failureMusic.advance(at: lastPopTime + NukeMusicSweep.returnDuration / 2)
      try check(abs(failureMusic.rate - 0.86) < 0.0001, "Classic did not spin up after the last pop")
      try check(abs(nukeMood.amount - (hd ? 0.5 : 0)) < 0.0001, "Classic did not open its filter on the last audible pop")
      phase = .results
      updateFailureMood(at: lastPopTime + NukeMusicSweep.returnDuration + 0.02)
      failureMusic.advance(at: lastPopTime + NukeMusicSweep.returnDuration + 0.02)
      try check(abs(failureMusic.rate - 1) < 0.0001, "Classic results interrupted the tempo return")
      try check(nukeMood.amount == 0, "Classic results interrupted the filter return")
    }
    print("PASS Classic 2-to-1 nuke slowdown, separate saturation and final-pop recovery with HD on and off")
  }

  fileprivate func testNeoNukeMusic() throws {
    var terrain = try NeoLemmixTerrain(width: 320, height: 96)
    for x in 0..<320 { terrain.setSolid(true, x: x, y: 64) }
    let config = try NeoLemmixConfiguration(totalLemmings: 1, requiredToSave: 1,
      spawnInterval: 50, entrances: [.init(id: 0, position: .init(x: 40, y: 20))], skills: [:])
    let previousHD = settings.hdEffectsEnabled
    defer { settings.hdEffectsEnabled = previousHD }
    for hd in [true, false] {
      settings.hdEffectsEnabled = hd
      failureMusic.update(failed: false, isNuking: false, allPopped: false, now: -5)
      failureMusic.advance(at: -1)
      failureMood.set(active: false, now: -5)
      failureMood.advance(at: -1)
      let fixture = NeoLemmixSession(simulation: try NeoLemmixSimulation(terrain: terrain, configuration: config),
        width: 320, height: 96)
      for _ in 0..<100 where fixture.lemmings.isEmpty { fixture.tick() }
      try check(fixture.lemmings.count == 1, "Neo nuke fixture did not hatch")
      session = fixture; phase = .playing
      fixture.nuke()
      fixture.tick() // Neo applies queued input on the next logic tick.
      try check(fixture.isNuking, "Neo nuke input did not start its countdown")
      try check(fixture.canStillReachRequirement, "Neo fixture must start with a reachable target")
      updateFailureMood(at: 0)
      failureMusic.advance(at: 0.9)
      try check(failureMusic.rate == 1, "Neo nuke slowed music before countdown one")
      var lastPopTime = 0.0, reachedOne = false
      for index in 1...200 {
        fixture.tick()
        let now = Double(index) / 17
        failureMusic.advance(at: now)
        updateFailureMood(at: now)
        if !reachedOne, let ticks = fixture.lemmings.compactMap(\.countdown).min() {
          if ticks > ClassicDOSRules.ticksPerSecond {
            try check(failureMusic.rate == 1, "Neo slowed music before countdown one")
          } else {
            reachedOne = true
            try check(failureMusic.rate == 1, "Neo countdown one jumped to funeral speed")
            failureMusic.advance(at: now + 0.03)
            try check(failureMusic.rate < 1, "Neo 2-to-1 countdown did not start the slowdown")
            failureMood.advance(at: now + 0.9)
            try check(fixture.canStillReachRequirement && failureMood.amount == 0,
              "Neo nuke slowdown desaturated a recoverable run")
          }
        }
        if fixture.isComplete { lastPopTime = now; break }
      }
      try check(reachedOne && fixture.isComplete && !fixture.didWin, "Neo nuke did not complete its failed run")
      phase = .results
      updateFailureMood(at: lastPopTime + NukeMusicSweep.returnDuration / 2)
      failureMusic.advance(at: lastPopTime + NukeMusicSweep.returnDuration / 2)
      try check(abs(failureMusic.rate - 0.86) < 0.0001, "Neo results lost the spin-up")
      updateFailureMood(at: lastPopTime + NukeMusicSweep.returnDuration)
      failureMusic.advance(at: lastPopTime + NukeMusicSweep.returnDuration)
      try check(abs(failureMusic.rate - 1) < 0.0001 && nukeMood.amount == 0,
        "Neo results did not restore normal music")
    }
    print("PASS Neo 2-to-1 nuke slowdown, separate saturation and result recovery with HD on and off")
  }

  fileprivate func testPauseKeyRelease() throws {
    if window == nil { buildInterface() }
    if gameplayKeyboard == nil { installKeyboardShortcuts() }
    GameScreen.shared.dismissAll()
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    selectDataSet(); loadLevel(at: 0); phase = .playing; isPaused = false
    flow?.selectLevel(rank: 0, position: 0)
    flow?.beginPlaying()
    GameScreen.shared.dismissAll()
    window.makeFirstResponder(playfield)
    try check(session != nil && flow?.screen.isPlaying == true && !sequelIsActive && window.attachedSheet == nil, "Pause fixture did not enter Classic gameplay")
    try check(playfield.startCountdown.isActive, "Fresh Classic level did not arm its countdown")
    let freshTick = session?.currentTick
    advanceFreshLevelStart(seconds: 20, visible: false)
    try check(playfield.startCountdown.number == 3, "Inactive window consumed the countdown")
    for _ in 1...32 { advanceFreshLevelStart(seconds: 0.1, visible: true) }
    try check(!playfield.startCountdown.isActive && !isPaused, "Fresh Classic level did not start automatically")
    try check(session?.currentTick == freshTick, "Countdown advanced the level clock")
    playfield.startCountdown.arm()
    togglePause()
    try check(isPaused && !playfield.startCountdown.isActive, "Pause during countdown must remain paused")
    togglePause()
    GameScreen.shared.gameWindow = window
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    preferences.onChange = { [weak self] in self?.apply($0) }
    preferences.show()
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    let root = window.contentView!
    func reveal(_ control: NSView) {
      root.layoutSubtreeIfNeeded()
      if control.enclosingScrollView != nil { control.scrollToVisible(control.bounds) }
      root.layoutSubtreeIfNeeded()
    }
    guard let iconSize = descendants(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.accessibilityLabel() == "Skill icon size" }) else {
      try check(false, "Skill icon size control is missing"); return
    }
    guard let cursorStyle = descendants(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.accessibilityLabel() == "Cursor style" }) else {
      throw IntegrationFailure(message: "Cursor style control is missing")
    }
    try check(cursorStyle.itemTitles == ["Original", "Modern"] && cursorStyle.titleOfSelectedItem == "Modern",
      "Cursor choices or default are wrong")
    try check(iconSize.titleOfSelectedItem == "1×" && preferences.current.skillCursorIconSize.multiplier == 2,
      "Skill icon must default to actual 2× labelled 1×")
    guard let experience = descendants(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.accessibilityLabel() == "Presentation preset" }) else {
      try check(false, "Presentation preset control is missing"); return
    }
    try check(experience.itemTitles == ["Original", "Modern", "Custom"] && experience.titleOfSelectedItem == "Modern",
      "Gameplay must offer Original, Modern and Custom, with Modern selected")
    guard let countControl = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Show lemming count" }) else {
      try check(false, "Reticule count control is missing"); return
    }
    try check(countControl.state == .off && !preferences.current.showReticleCount, "Reticule count must default off")
    guard let backpacks = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Show skill backpacks" }) else {
      throw IntegrationFailure(message: "Classic backpack toggle is missing")
    }
    try check(backpacks.state == .on && preferences.current.showClassicSkillBackpacks,
      "Modern must show backpacks by default")
    root.layoutSubtreeIfNeeded()
    reveal(backpacks)
    try check(backpacks.visibleRect.contains(backpacks.bounds.insetBy(dx: 1, dy: 1)), "Backpack toggle is clipped")
    let targeting = descendants(root).compactMap { $0 as? GameControlGroup }.first { $0.accessibilityLabel() == "Targeting" }!
    let targetingCaption = descendants(root).compactMap { $0 as? GameLabel }.first { $0.stringValue == "Skill targeting" }!
    let targetingDocument = targeting.superview!
    try check(targetingCaption.convert(targetingCaption.bounds, to: targetingDocument).maxY
      <= targeting.convert(targeting.bounds, to: targetingDocument).minY,
      "Skill targeting heading must precede its control group")
    for control in targeting.arrangedSubviews {
      try check(targeting.bounds.insetBy(dx: 4, dy: 4).contains(control.convert(control.bounds, to: targeting)),
        "Targeting group clips an option")
    }
    reveal(targeting)
    try check(root.hitTest(targeting.convert(CGPoint(x: targeting.bounds.maxX - 3, y: targeting.bounds.midY), to: root)) !== playfield,
      "Targeting group background leaked input to gameplay")
    reveal(backpacks)
    try check(root.hitTest(backpacks.convert(CGPoint(x: backpacks.bounds.midX, y: backpacks.bounds.midY), to: root)) === backpacks,
      "Backpack toggle has the wrong input target")
    func click(_ point: CGPoint, in view: NSView, releaseAt: CGPoint? = nil) {
      reveal(view)
      let location = view.convert(point, to: nil)
      let down = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 1,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
      let up = NSEvent.mouseEvent(with: .leftMouseUp, location: releaseAt.map { view.convert($0, to: nil) } ?? location, modifierFlags: [], timestamp: 1.1,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!
      NSApp.postEvent(up, atStart: true)
      window.sendEvent(down)
      // Native buttons can finish tracking on the next event-loop turn.
      if let release = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
        NSApp.sendEvent(release)
      }
    }
    func capturePreset(_ name: String) throws {
      root.layoutSubtreeIfNeeded()
      for view in descendants(root) { view.needsDisplay = true }
      if GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Settings",
         let levelSelection = descendants(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.accessibilityLabel() == "Level selection" }),
         let back = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Back" }) {
        reveal(levelSelection)
        let levelRect = levelSelection.convert(levelSelection.bounds, to: root)
        let backRect = back.convert(back.bounds, to: root)
        try check(!levelRect.intersects(backRect), "Gameplay options overlap the Back button")
        try check(levelSelection.visibleRect.contains(levelSelection.bounds.insetBy(dx: 1, dy: 1)), "Level selection is clipped")
      }
      let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
      root.cacheDisplay(in: root.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/gameplay-preset-\(name).png"))
    }
    func selectPreset(_ name: String, keyboard: Bool = false) throws {
      reveal(experience)
      try check(experience.accessibilityPerformPress(), "Preset choices could not open")
      guard let page = GameScreen.shared.controllerPage(in: window),
        let button = descendants(page).compactMap({ $0 as? NSButton }).first(where: { $0.title == name }) else {
        try check(false, "Preset choice \(name) is missing"); return
      }
      root.layoutSubtreeIfNeeded()
      try capturePreset("choices")
      if keyboard {
        window.makeFirstResponder(button)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
          isARepeat: false, keyCode: 36)!
        try check(GameScreen.shared.handleDialogKey(event), "Preset ignored Return")
      } else {
        let point = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        let hit = root.hitTest(button.convert(point, to: root))
        try check(hit === button, "Preset click target was \(String(describing: hit)) instead of \(button.title)")
        click(point, in: button)
      }
      if experience.titleOfSelectedItem != name { try capturePreset("failed-\(name.lowercased())") }
      try check(experience.titleOfSelectedItem == name,
        "Preset \(name) stayed \(experience.titleOfSelectedItem ?? "nil"); choice frame=\(button.frame), visible=\(button.visibleRect), page=\(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() ?? "nil")")
    }
    try capturePreset("modern")
    try selectPreset("Original")
    try check(preferences.current.experiencePreset == .original && preferences.current.favorApproachingLemmings
      && preferences.current.favorBombBlockers && preferences.current.favorBuilders
      && preferences.current.skillCursorIconSize == .none && iconSize.titleOfSelectedItem == "None",
      "Original presentation changed assistance or retained the added icon")
    try check(!preferences.current.showClassicSkillBackpacks && backpacks.state == .off && !playfield.showClassicSkillBackpacks,
      "Original did not disable backpacks in Settings and the playfield")
    try check(preferences.current.gameplayCursorStyle == .original && playfield.gameplayCursorStyle == .original
      && cursorStyle.titleOfSelectedItem == "Original", "Original preset did not select the original cursor")
    try capturePreset("original")
    try selectPreset("Modern", keyboard: true)
    try check(preferences.current.favorApproachingLemmings && preferences.current.favorBombBlockers
      && preferences.current.favorBuilders && preferences.current.skillCursorIconSize == .one,
      "Modern presentation changed assistance or omitted the baseline icon")
    try check(preferences.current.showClassicSkillBackpacks && backpacks.state == .on && playfield.showClassicSkillBackpacks,
      "Modern did not restore backpacks in Settings and the playfield")
    try check(preferences.current.gameplayCursorStyle == .modern && playfield.gameplayCursorStyle == .modern
      && cursorStyle.titleOfSelectedItem == "Modern", "Modern preset did not restore the modern cursor")
    for title in ["Favour lemmings still approaching", "Favour blockers for bombs", "Favour active skilled lemmings", "Show skill backpacks"] {
      guard let control = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else {
        try check(false, "Targeting control is missing: \(title)"); return
      }
      try check(control.state == .on, "Modern left a targeting checkbox off")
      for x in [10.0, 40.0, control.bounds.width - 4] {
        click(CGPoint(x: x, y: control.bounds.midY), in: control)
        let visualChange = title == "Show skill backpacks"
        try check(control.state == .off && experience.titleOfSelectedItem == (visualChange ? "Custom" : "Modern")
          && preferences.current.experiencePreset == (visualChange ? .custom : .modern),
          "An assistance change altered the presentation label, or a visual change did not")
        click(CGPoint(x: x, y: control.bounds.midY), in: control)
        try check(control.state == .on && experience.titleOfSelectedItem == "Modern",
          "Restoring the presentation did not restore its label")
      }
    }
    try capturePreset("custom")
    var custom = preferences.current
    custom.experiencePreset = .custom
    try selectPreset("Custom")
    try check(preferences.current == custom, "Selecting Custom changed individual settings")
    try selectPreset("Modern", keyboard: true)
    try check(preferences.current.experiencePreset == .modern, "Explicit Modern selection did not leave Custom")
    for x in [10.0, 40.0, countControl.bounds.width - 4] {
      click(CGPoint(x: x, y: countControl.bounds.midY), in: countControl)
      try check(preferences.current.showReticleCount, "Clicking the checkbox or its text did not enable it at x=\(x), frame=\(countControl.frame)")
      click(CGPoint(x: x, y: countControl.bounds.midY), in: countControl)
      try check(!preferences.current.showReticleCount, "Clicking the checkbox or its text did not disable it")
      try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Settings",
        "A settings click navigated to another page")
    }
    click(CGPoint(x: 40, y: countControl.bounds.midY), in: countControl,
      releaseAt: CGPoint(x: 40, y: countControl.bounds.maxY + 20))
    try check(!preferences.current.showReticleCount, "Releasing outside the checkbox must cancel the click")
    try check(countControl.accessibilityPerformPress(), "Checkbox accessibility action is unavailable")
    try check(preferences.current.showReticleCount, "Accessibility press did not enable the checkbox")
    _ = countControl.accessibilityPerformPress()
    try check(!preferences.current.showReticleCount, "Accessibility press did not disable the checkbox")
    countControl.isEnabled = false
    click(CGPoint(x: 40, y: countControl.bounds.midY), in: countControl)
    try check(!preferences.current.showReticleCount, "Disabled checkbox accepted a click")
    countControl.isEnabled = true
    if let page = GameScreen.shared.controllerPage(in: window) {
      click(CGPoint(x: 10, y: 10), in: page)
      try check(GameScreen.shared.controllerPage(in: window) === page, "Clicking menu background navigated away")
    }

    print("PASS checkbox box, label, release cancellation, disabled state, accessibility and menu input isolation")
    countControl.performClick(nil)
    try check(preferences.current.showReticleCount, "Reticule count control did not enable the count")
    countControl.performClick(nil)
    try check(!preferences.current.showReticleCount, "Reticule count control did not disable the count")
    for (index, size) in SkillCursorIconSize.allCases.enumerated() {
      iconSize.selectItem(at: index)
      _ = iconSize.sendAction(iconSize.action, to: iconSize.target)
      try check(preferences.current.skillCursorIconSize == size, "Skill icon control did not apply its selection")
    }
    for style: GameplayCursorStyle in [.modern, .original] {
      root.layoutSubtreeIfNeeded()
      reveal(cursorStyle)
      let centre = CGPoint(x: cursorStyle.bounds.midX, y: cursorStyle.bounds.midY)
      try check(root.hitTest(cursorStyle.convert(centre, to: root)) === cursorStyle, "Cursor control is obscured")
      try check(cursorStyle.accessibilityPerformPress(), "Cursor choices did not open")
      let page = GameScreen.shared.controllerPage(in: window)!
      let choice = descendants(page).compactMap { $0 as? NSButton }.first { $0.title == style.title }!
      root.layoutSubtreeIfNeeded()
      click(CGPoint(x: choice.bounds.midX, y: choice.bounds.midY), in: choice)
      try check(preferences.current.gameplayCursorStyle == style && playfield.gameplayCursorStyle == style
        && preferences.current.experiencePreset == .custom, "Cursor selection did not apply immediately as Custom")
    }
    try check(backpacks.accessibilityPerformPress(), "Backpack toggle lacks an accessibility action")
    try check(!preferences.current.showClassicSkillBackpacks && !playfield.showClassicSkillBackpacks,
      "Backpack opt-out did not apply immediately")
    root.layoutSubtreeIfNeeded()
    let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/skill-icon-settings.png"))
    GameScreen.shared.dismissAll()
    let savedPreferences = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(preferences.current))
    let reopened = SettingsWindow(settings: savedPreferences, options: settingsOptions())
    reopened.show()
    let reopenedPreset = descendants(root).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityLabel() == "Presentation preset" }
    try check(reopenedPreset?.titleOfSelectedItem == "Custom", "Custom preset did not survive save and reopen")
    let reopenedCursor = descendants(root).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityLabel() == "Cursor style" }
    try check(reopened.current.gameplayCursorStyle == .original && reopenedCursor?.titleOfSelectedItem == "Original",
      "Custom cursor choice did not survive save and reopen")
    let reopenedBackpacks = descendants(root).compactMap { $0 as? NSButton }.first { $0.title == "Show skill backpacks" }
    try check(reopenedBackpacks?.state == .off && !reopened.current.showClassicSkillBackpacks,
      "Backpack opt-out did not survive save and reopen")
    let videoTab = descendants(root).compactMap { $0 as? GameTabButton }.first { $0.title == "Display" }!
    videoTab.performClick(nil)
    root.layoutSubtreeIfNeeded()
    guard let screen = descendants(root).compactMap({ $0 as? GamePopUpButton }).first(where: { $0.accessibilityLabel() == "Screen" }) else {
      throw IntegrationFailure(message: "Screen setting lacks its accessible name")
    }
    let tubeControls = descendants(root).compactMap { $0 as? GameSlider }.filter {
      ["Tube strength", "Pixel width"].contains($0.accessibilityLabel() ?? "")
    }
    let tubeLabels = descendants(root).compactMap { $0 as? GameLabel }.filter {
      ["Tube strength", "Pixel width"].contains($0.stringValue)
    }
    try check(tubeControls.count == 2 && tubeLabels.count == 2, "Tube options are missing")
    let tubeValues = tubeControls.map(\.doubleValue)
    for mode: ClassicDisplayMode in [.flat, .monitor, .television, .flat] {
      try check(screen.accessibilityPerformPress(), "Screen choices did not open")
      root.layoutSubtreeIfNeeded()
      let choice = descendants(root).compactMap { $0 as? GameActionButton }.first { $0.title == mode.displayName }!
      window.makeFirstResponder(choice)
      let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
        windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
        isARepeat: false, keyCode: 36)!
      try check(GameScreen.shared.handleDialogKey(enter), "Screen choice ignored Return")
      root.layoutSubtreeIfNeeded()
      try check(reopened.current.display == mode && tubeControls.allSatisfy { $0.isEnabled == (mode != .flat) }
        && tubeLabels.allSatisfy { $0.isEnabled == (mode != .flat) }, "Tube availability did not follow Screen")
      try check(tubeControls.map(\.doubleValue) == tubeValues, "Switching Screen reset tube values")
      for slider in tubeControls {
        try check(slider.acceptsFirstResponder == (mode != .flat), "Disabled tube slider remains keyboard focusable")
        try check(root.hitTest(slider.convert(CGPoint(x: slider.bounds.midX, y: slider.bounds.midY), to: root)) === slider,
          "Tube slider has the wrong input target")
        if mode == .flat {
          click(CGPoint(x: slider.bounds.width * 0.2, y: slider.bounds.midY), in: slider)
          try check(tubeControls.map(\.doubleValue) == tubeValues, "Disabled tube slider accepted a click")
        }
      }
      try capturePreset("video-" + String(describing: mode))
    }
    reopened.videoIsConnected = false
    try check(!screen.isEnabled && tubeControls.allSatisfy { !$0.isEnabled }, "Disconnected video left controls available")
    reopened.videoIsConnected = true
    try check(screen.isEnabled && tubeControls.allSatisfy { !$0.isEnabled }, "Reconnecting Flat Panel enabled tube controls")
    GameScreen.shared.dismissAll()
    print("PASS grouped targeting, Original/Modern/Custom presets, Flat/tube availability, mouse/keyboard targets, persistence and rendered states")
    window.makeFirstResponder(playfield)
    for (key, code) in [(" ", UInt16(49)), ("p", UInt16(35))] {
      func send(_ type: NSEvent.EventType, repeatKey: Bool = false) {
        let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: window.windowNumber, context: nil, characters: key,
          charactersIgnoringModifiers: key, isARepeat: repeatKey, keyCode: code)!
        _ = handleClassicKeyboardEvent(event)
      }
      send(.keyDown)
      try check(isPaused, "Pause key did not pause on press")
      send(.keyDown, repeatKey: true)
      try check(isPaused, "Held pause key toggled repeatedly")
      send(.keyUp)
      try check(isPaused, "Releasing pause immediately resumed play")
      send(.keyDown); send(.keyUp)
      try check(!isPaused, "Second pause press did not resume play")
    }
    print("PASS Space and P pause once per press, ignore repeat and remain paused on release")
    try validatePauseKeyboard(gameplayKeyboard!, name: "Classic", paused: { self.isPaused })
    gameplayKeyboard?.bind(to: window)
    // Imported fan play keeps a separate phase from the original campaign.
    let activeFlow = flow, wasFanPlaying = fanPlaying
    defer { flow = activeFlow; fanPlaying = wasFanPlaying }
    flow?.selectLevel(rank: 0, position: 0)
    let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ",
      isARepeat: false, keyCode: 49)!
    for fan in [false, true] {
      fanPlaying = fan
      _ = handleClassicKeyboardEvent(space)
      try check(isPaused, "Space advanced campaign state instead of pausing gameplay (fan: \(fan))")
      _ = handleClassicKeyboardEvent(space)
      try check(!isPaused, "Space did not resume gameplay (fan: \(fan))")
    }
    print("PASS Classic and fan Space pause independently of campaign menu state")
  }

  fileprivate func testInterruptionPolicy() throws {
    if gameplayKeyboard == nil { installKeyboardShortcuts() }
    GameScreen.shared.dismissAll()
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    selectDataSet(); loadLevel(at: 30); phase = .playing; isPaused = false
    settings.pauseOnInterruption = true
    guard let keyboard = gameplayKeyboard, let current = session else { throw IntegrationFailure(message: "No interruption test game") }
    speedControl.setFast(true)
    let tick = current.currentTick
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    step(at: 1); step(at: 2)
    try check(isPaused && !speedControl.isFast && current.currentTick == tick, "Focus loss did not pause Classic at 1x")
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    try check(isPaused, "Returning to the game resumed without player input")
    isPaused = false; showLevelHints()
    NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
    GameScreen.shared.dismissAll()
    try check(isPaused, "Closing hints resumed after the app was interrupted")
    isPaused = false
    let resume = keyboard.pauseForHelp()
    keyboard.handleInterruption(); resume()
    try check(isPaused, "Closing controls help resumed after an interruption")
    settings.pauseOnInterruption = false; isPaused = false
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    try check(!isPaused, "The automatic pause opt-out was ignored")
    settings.pauseOnInterruption = true
    print("PASS Classic focus loss, manual resume, interrupted hints/help and automatic pause opt-out")
  }

  #if PERFORMANCE_TESTS
  fileprivate func testReleasePerformance() async throws {
    GameScreen.shared.dismissAll()
    settings.music = .silent; settings.pauseOnInterruption = false
    loadContent()
    launchMode = .singleTitle; activeTitle = .lemmings
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet()
    setAllClassicLevelsUnlocked(true)
    defer { setAllClassicLevelsUnlocked(false) }
    window.setContentSize(NSSize(width: 1280, height: 720))
    window.makeKeyAndOrderFront(nil)
    let passes = Int(ProcessInfo.processInfo.environment["LEMMINGS_PERFORMANCE_PASSES"] ?? "1") ?? 1
    try check((1...20).contains(passes), "Performance passes must be between 1 and 20")
    var rows: [[String: Any]] = []
    func residentBytes() -> UInt64 {
      var info = mach_task_basic_info()
      var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
      let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
      }
      return result == KERN_SUCCESS ? info.resident_size : 0
    }
    for pass in 1...passes {
    for (mode, rate) in [(ClassicDisplayMode.flat, 1), (.flat, 10), (.monitor, 10), (.television, 10)] {
      settings.display = mode; settings.hdEffectsEnabled = true; settings.fullScreenHDRFlashes = true
      settings.reduceMotion = false; settings.reduceFlashes = false
      picker.selectItem(at: 29); levelChanged()
      if phase == .briefing { advancePhase() }
      // Measure simulation throughput without the key-window countdown.
      playfield.startCountdown.cancel()
      isPaused = false; panel.isPaused = false; applyDisplayMode()
      session?.adjustRate(by: 99)
      speedControl.variableEnabled = true; speedControl.reset(at: ProcessInfo.processInfo.systemUptime)
      if rate == 10 { for _ in 0..<4 { speedControl.step(1, at: ProcessInfo.processInfo.systemUptime) } }
      lastStepTime = nil; accumulator = 0
      replayCaptureSeconds = 0; playfield.sceneRenderSeconds = 0
      crtView.performanceMetrics = CRTPerformanceMetrics()
      print("PERFORMANCE pass \(pass)/\(passes) \(mode.rawValue) \(rate)x")
      let initialCapturedFrames = runMovie.capturedFrames
      var samples: [Double] = [], memories: [UInt64] = []
      try check(session?.currentTick == 0, "Benchmark did not start a fresh level")
      var completedTicks = 0, previousTick = 0, nuked = false
      let began = ProcessInfo.processInfo.systemUptime
      while ProcessInfo.processInfo.systemUptime - began < 20 {
        let start = ProcessInfo.processInfo.systemUptime
        if !nuked && start - began > 12 { session?.nuke(); nuked = true }
        step(at: start)
        window.contentView?.displayIfNeeded()
        CATransaction.flush()
        try check(runMovie.recorder?.isAcceptingFrames != false || session?.isComplete == true,
          "Benchmark encoder failed in pass \(pass), \(mode.rawValue) \(rate)x: \(String(describing: runMovie.recorder?.encodingProfile))")
        let end = ProcessInfo.processInfo.systemUptime
        samples.append((end - start) * 1000)
        memories.append(residentBytes())
        let tick = session?.currentTick ?? 0
        completedTicks += max(0, tick - previousTick); previousTick = tick
        if session?.isComplete == true { break }
        let remaining = max(0.001, 1.0 / 60 - (end - start))
        try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
      }
      let elapsed = ProcessInfo.processInfo.systemUptime - began
      try check(completedTicks >= 100, "Benchmark did not run the simulation: ticks \(completedTicks), phase \(phase), paused \(isPaused)")
      let capturedFrames = runMovie.capturedFrames - initialCapturedFrames
      try check(capturedFrames == completedTicks, "Benchmark skipped replay frames in pass \(pass), \(mode.rawValue) \(rate)x: \(capturedFrames)/\(completedTicks)")
      try check(runMovie.recorder != nil,
        "Benchmark recorder is missing")
      // Drain submitted GPU work after timing the normal asynchronous app loop.
      let gpuDeadline = ProcessInfo.processInfo.systemUptime + 2
      var gpu = crtView.performanceMetrics.snapshot
      while gpu.frames.count < gpu.submitted && ProcessInfo.processInfo.systemUptime < gpuDeadline {
        try await Task.sleep(nanoseconds: 10_000_000)
        gpu = crtView.performanceMetrics.snapshot
      }
      try check(gpu.frames.count == gpu.submitted && gpu.failures == 0, "GPU work did not complete successfully")
      if mode != .flat { try check(gpu.submitted > 0, "CRT benchmark submitted no GPU work") }
      let benchmarkRecorder = runMovie.recorder
      let movieURL = try await runMovie.performanceFile()
      let movieAsset = AVURLAsset(url: movieURL)
      guard let movieTrack = try await movieAsset.loadTracks(withMediaType: .video).first else {
        throw IntegrationFailure(message: "Benchmark movie has no video track")
      }
      let reader = try AVAssetReader(asset: movieAsset)
      let videoOutput = AVAssetReaderTrackOutput(track: movieTrack, outputSettings: nil)
      try check(reader.canAdd(videoOutput), "Benchmark movie cannot be read")
      reader.add(videoOutput)
      try check(reader.startReading(), "Benchmark movie did not start reading")
      var encodedFrames = 0
      while let sample = videoOutput.copyNextSampleBuffer() { encodedFrames += CMSampleBufferGetNumSamples(sample) }
      let encoding = benchmarkRecorder?.encodingProfile
      let movieDuration = try await movieAsset.load(.duration).seconds
      try check(reader.status == .completed && Int64(encodedFrames) == encoding?.videoSamples
        && encoding?.encodedFrames == Int64(runMovie.capturedFrames)
        && abs(movieDuration - Double(runMovie.capturedFrames) / 17) <= 1 / 17.0,
        "Benchmark movie lost video samples or changed its tick duration")
      func distribution(_ values: [Double]) -> [String: Double] {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return [:] }
        func q(_ fraction: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))] }
        return ["p50": q(0.5), "p95": q(0.95), "p99": q(0.99), "max": sorted.last!]
      }
      let sorted = samples.sorted()
      func quantile(_ fraction: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))] }
      rows.append(["pass": pass, "replayFrames": capturedFrames, "initialReplayFrames": initialCapturedFrames, "encodedReplayFrames": encodedFrames, "gpuFrames": gpu.frames.count, "gpuExecutionMS": distribution(gpu.frames.map(\.gpuMS)), "gpuCompletionMS": distribution(gpu.frames.map(\.completionMS)), "sceneRenderSeconds": playfield.sceneRenderSeconds, "replayCaptureSeconds": replayCaptureSeconds, "encoderWaitSeconds": benchmarkRecorder?.encodingProfile.admissionSeconds ?? 0, "display": mode.rawValue, "requestedSpeed": rate, "seconds": elapsed, "frames": samples.count,
        "ticks": completedTicks, "observedSimulationSpeed": Double(completedTicks) / (17 * elapsed),
        "cpuFrameMS": ["p50": quantile(0.5), "p95": quantile(0.95), "p99": quantile(0.99), "max": sorted.last!],
        "residentBytes": ["first": memories.first!, "last": memories.last!, "peak": memories.max()!],
        "nukeTriggered": nuked, "windowWidth": 1280, "windowHeight": 720])
      runMovie.discard()
    }
    }
    let report: [String: Any] = ["passes": passes, "scenarios": rows,
      "scope": "Local 1280x720 production app loop with asynchronous Metal submission and enabled replay recording. CPU work, GPU execution and submission-to-completion latency are separate measurements. GPU draining occurs outside the timed loop. Audio is silent. Repeated passes cover level restarts, display changes, nukes and replay finalisation. They do not certify uninterrupted long play or other hardware."]
    let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LEMMINGS_PERFORMANCE_OUTPUT"] ?? ".build/blocker-closure/performance.json")
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output)
    window.orderOut(nil)
    print("PASS local frame timing and resident-memory measurements: \(output.path)")
  }
  #endif

  fileprivate func testControllerRemapping() throws {
    GameScreen.shared.dismissAll()
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 720), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 720))
    let keyboard = GameplayKeyboard(window: host), speed = GameSpeedControl()
    keyboard.active = { true }; keyboard.speedControl = speed
    var mapping = ControllerBindings.swapping([:], physical: .a, role: .rightTrigger)
    keyboard.controllerMappings = { mapping }
    var assignments = 0
    keyboard.assignSelected = { assignments += 1 }
    let driver = GameplayController(keyboard: keyboard, pollsAutomatically: false)
    driver.processButtons([], at: 0, playing: true)
    driver.processButtons([.a], at: 1, playing: true)
    driver.processButtons([], at: 1.05, playing: true)
    try check(speed.target == 2 && assignments == 0, "Remapped speed button did not use tap/release semantics")
    driver.processButtons([.rightTrigger], at: 2, playing: true)
    try check(assignments == 1, "Remapped assignment did not fire")
    driver.processButtons([], at: 2.1, playing: true)
    driver.processButtons([.a], at: 3, playing: true)
    mapping = [:]
    driver.processButtons([.a], at: 3.2, playing: true)
    try check(assignments == 1, "Changing mappings replayed a held button")
    driver.processButtons([], at: 3.3, playing: true)
    mapping = ControllerBindings.swapping([:], physical: .a, role: .b)
    let page = GameMenuPage(title: "Menu test")
    page.onBack = { GameScreen.shared.dismiss(page) }
    GameScreen.shared.present(page, owner: host)
    driver.processButtons([], at: 4, playing: false)
    driver.processButtons([.b], at: 4.1, playing: false)
    try check(!GameScreen.shared.isPresented, "Gameplay remapping removed standard menu Back")
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    GameScreen.shared.gameWindow = host
    preferences.show()
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    descendants(host.contentView!).compactMap { $0 as? NSTabView }.first?.selectTabViewItem(at: 1)
    let views = descendants(host.contentView!)
    let remap = views.compactMap { $0 as? NSButton }.first { $0.title == "Remap buttons…" }!
    remap.performClick(nil)
    let controls = descendants(host.contentView!).compactMap { $0 as? NSPopUpButton }
    let source = controls.first { $0.accessibilityLabel() == "Controller button" }!
    let role = controls.first { $0.accessibilityLabel() == "Gameplay action" }!
    source.selectItem(at: ControllerBindings.Button.allCases.firstIndex(of: .a)!)
    _ = source.sendAction(source.action, to: source.target)
    role.selectItem(at: ControllerBindings.Button.allCases.firstIndex(of: .rightTrigger)!)
    _ = role.sendAction(role.action, to: role.target)
    try check(preferences.current.controllerMappings == ControllerBindings.swapping([:], physical: .a, role: .rightTrigger),
      "The remapping screen did not swap and save the chosen action")
    let persisted = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(preferences.current))
    try check(persisted.controllerMappings == preferences.current.controllerMappings, "Remapping did not persist")
    let reset = descendants(host.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "Reset button mappings" }!
    reset.performClick(nil)
    try check(preferences.current.controllerMappings.isEmpty, "Reset did not restore default buttons")
    GameScreen.shared.dismissAll(); host.orderOut(nil)
    print("PASS remapped speed/assignment, held-input reset, standard menu escape, settings swap/reset and persistence")
  }

  fileprivate func testNeoRunRecovery() throws {
    if window == nil { buildInterface() }
    var terrain = try NeoLemmixTerrain(width: 512, height: 96)
    for x in 0..<512 { terrain.setSolid(true, x: x, y: 48) }
    let config = try NeoLemmixConfiguration(totalLemmings: 1, requiredToSave: 0,
      spawnInterval: 4, entrances: [], preplacedLemmings: [.init(position: .init(x: 20, y: 48))],
      skills: [.walker: .infinite, .builder: .finite(5)])
    let initial = try NeoLemmixSimulation(terrain: terrain, configuration: config)
    func fresh() -> NeoLemmixSession { NeoLemmixSession(simulation: initial, width: 512, height: 96) }
    let limited = fresh()
    limited.setRateLimit(maximum: true); limited.tick()
    try check(limited.simulation.spawnInterval == NeoLemmixRules.minimumSpawnInterval,
      "Double-tap + did not reach the shortest NeoLemmix spawn interval")
    limited.setRateLimit(maximum: false); limited.tick()
    try check(limited.simulation.spawnInterval == initial.configuration.spawnInterval,
      "Double-tap - did not return to the level's own spawn interval")
    let original = fresh()
    for _ in 0..<12 { original.tick() }
    try check(original.assign(skillIndex: 1, to: 0) == nil, "Neo fixture could not assign builder")
    for _ in 0..<12 { original.tick() }
    original.nuke(); original.tick(); original.undoNuke()
    original.adjustRate(by: 1)
    original.nuke()
    var checkpoint = RunRecovery(engine: "test", profileID: "player", runID: UUID(), dataSetID: "neolemmix",
      levelIndex: 0, levelFingerprint: "test", initialStateHash: "state", tick: original.currentTick,
      events: [], stateHash: "state", usedRewind: original.usedRewind, nukeCount: original.nukeCount,
      rewindCount: original.rewindCount, undoCount: original.undoCount, selectedSkill: 1, scrollX: 0, scrollY: 0)
    checkpoint.neo = original.recovery; checkpoint.sourcePath = "/test.nxlv"
    checkpoint.neoPackID = "neolemmix:test-pack"
    checkpoint.neoLevelID = "x0000000000000001"
    checkpoint.neoPackName = "Test pack"
    let restored = fresh()
    let decoded = try JSONDecoder().decode(
      RunRecovery.self, from: JSONEncoder().encode(checkpoint))
    try check(decoded.neoPackID == checkpoint.neoPackID
      && decoded.neoLevelID == checkpoint.neoLevelID
      && decoded.neoPackName == checkpoint.neoPackName,
      "Neo recovery lost its stable catalogue identity")
    try restored.restore(decoded)
    try check(restored.simulation == original.simulation && restored.skillAssignments == original.skillAssignments,
      "Neo recovery changed the simulation or skill counts")
    try check(restored.canUndoNuke && restored.undoCount == 1 && restored.nukeCount == 2,
      "Neo recovery lost nuke undo or assistance counters")
    restored.undoNuke(); original.undoNuke()
    for _ in 0..<40 { restored.tick(); original.tick() }
    try check(restored.simulation == original.simulation, "Neo recovery diverged after nuke undo and queued rate")
    let saved = checkpoint.neo!
    checkpoint.neo = NeoRunRecovery(initialState: initial, state: saved.state, inputs: [])
    let rejected = fresh()
    let beforeRejection = rejected.simulation
    // A newer build may not replay the journal. The saved state then continues
    // the run, which counts as assisted because its inputs no longer prove it.
    let continued = fresh()
    try continued.restore(checkpoint)
    try check(continued.simulation == saved.state && continued.usedRewind,
      "Neo recovery did not continue an unprovable run from its saved state as assisted")
    checkpoint.neo = NeoRunRecovery(initialState: initial, state: initial, inputs: [])
    do { try rejected.restore(checkpoint); throw IntegrationFailure(message: "Neo recovery accepted a state from another tick") }
    catch RunRecoveryError.differentGame {} catch RunRecoveryError.invalid {}
    try check(beforeRejection.attemptScore != nil && rejected.simulation == beforeRejection
      && rejected.recovery.inputs.isEmpty && rejected.nukeCount == 0 && rejected.undoCount == 0,
      "Rejected Neo recovery modified the scored session.")
    for _ in 0..<12 { rejected.tick() }
    try check(rejected.assign(skillIndex: 1, to: 0) == nil && rejected.lastCues.contains(.assignSkill),
      "The live Neo assignment did not produce a cue.")
    let playing = rejected.simulation
    do { try rejected.restore(decoded); throw IntegrationFailure(message: "Neo replaced an active run.") }
    catch RunRecoveryError.differentGame {}
    try check(rejected.simulation == playing && rejected.lastCues.contains(.assignSkill)
      && rejected.recovery.inputs.count == 1, "A rejected load changed the live Neo attempt or its audio.")
    GameScreen.shared.dismissAll()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NeoRecovery-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let oldStyles = stylesDirectory
    defer { stylesDirectory = oldStyles }
    stylesDirectory = directory
    let theme = directory.appendingPathComponent("fixture")
    let lemmings = directory.appendingPathComponent("fixture_sprites/lemmings")
    try FileManager.default.createDirectory(at: theme, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: lemmings, withIntermediateDirectories: true)
    try "LEMMINGS fixture_sprites\n".write(
      to: theme.appendingPathComponent("theme.nxtm"), atomically: true, encoding: .utf8)
    let animationNames = [
      "walker", "ascender", "faller", "climber", "hoister", "floater", "glider",
      "dehoister", "slider", "swimmer", "blocker", "builder", "platformer", "stacker",
      "basher", "fencer", "laserer", "miner", "digger", "jumper", "reacher",
      "shimmier", "disarmer", "shrugger", "ohnoer", "stoner", "bomber", "splatter",
      "exiter", "drowner", "burner",
    ]
    let pixels = [UInt8](repeating: 0xFF, count: 8 * 4 * 4)
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let image = CGImage(
            width: 8, height: 4, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
      throw IntegrationFailure(message: "Could not create the Neo sprite fixture")
    }
    var animations = "$ANIMATIONS\n"
    for name in animationNames {
      animations += """
        $\(name.uppercased())
          FRAMES 1
          $RIGHT
            FOOT_X 2
            FOOT_Y 3
          $END
          $LEFT
            FOOT_X 2
            FOOT_Y 3
          $END
        $END
      """ + "\n"
      try png.write(to: lemmings.appendingPathComponent("\(name).png"))
    }
    animations += "$END\n"
    try animations.write(
      to: lemmings.appendingPathComponent("scheme.nxmi"), atomically: true, encoding: .utf8)
    let file = directory.appendingPathComponent("recovery.nxlv")
    let source = """
    TITLE Recovery test
    THEME fixture
    WIDTH 200
    HEIGHT 200
    LEMMINGS 1
    SAVE_REQUIREMENT 1
    SPAWN_INTERVAL 20
    $SKILLSET
      FLOATER 1
    $END
    $LEMMING
      X 40
      Y 20
    $END
    """
    try source.write(to: file, atomically: true, encoding: .utf8)
    loadNxlv(file)
    guard let live = session as? NeoLemmixSession else { throw IntegrationFailure(message: "Neo file did not load") }
    try check(phase == .playing && !panel.isMenuMode, "Opening a Neo file left the game in its menu")
    try check(window.firstResponder === (tubeIsActive ? crtView : playfield),
      "Opening a Neo file left keyboard focus on a menu control")
    for _ in 0..<4 { live.tick() }
    saveRunCheckpoint(immediately: true)
    guard let disk = try recoveryStore.latest(profileID: arcadeProfileID), disk.neo != nil else {
      throw IntegrationFailure(message: "Neo file run was not saved")
    }
    let starts = ArcadeStore.shared.records.trolley.starts.count
    restoreRun(disk)
    try check((session as? NeoLemmixSession)?.simulation == live.simulation && phase == .playing && isPaused,
      "Neo file restore lost its state or playing screen")
    try check(arcadeRunID == disk.runID && ArcadeStore.shared.records.trolley.starts.count == starts,
      "Neo file restore counted a new attempt")
    GameScreen.shared.dismissAll()
    try (source + "\n# changed visual content\n").write(
      to: file, atomically: true, encoding: .utf8)
    restoreRun(disk)
    try check(arcadeRunID != disk.runID && GameScreen.shared.isPresented,
      "Neo recovery accepted changed source content")
    GameScreen.shared.dismissAll()
    try source.write(to: file, atomically: true, encoding: .utf8)
    try recoveryStore.clear(disk.runID)
    print("PASS Neo checkpoint round trip, assignment, queued rate/nuke, undo, counters, continuation, changed-content rejection and transactional rejection")
  }

  fileprivate func testFanRunRecovery() throws {
    GameScreen.shared.dismissAll()
    returnToLibrary()
    settings.music = .silent; loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fan-recovery-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("Content/lemming1.pc/level000.dat")
    let sections = try ClassicDATArchive.decode(Data(contentsOf: archive))
    for index in 0..<2 {
      try Data(sections[index].data.prefix(ClassicLevel.recordSize))
        .write(to: folder.appendingPathComponent("test\(index).lvl"))
    }
    var invalid = Data(sections[0].data.prefix(ClassicLevel.recordSize))
    invalid[0x1B] = 200
    try invalid.write(to: folder.appendingPathComponent("unsupported.lvl"))
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zip.currentDirectoryURL = folder
    zip.arguments = ["-q", "pack.zip", "test0.lvl", "test1.lvl", "unsupported.lvl"]
    try zip.run(); zip.waitUntilExit()
    try check(zip.terminationStatus == 0, "Could not create fan fixture")
    let pack = folder.appendingPathComponent("pack.zip")
    let entries = FanLevelLibrary.entries(in: pack)
    try check(entries.count == 3, "Fan fixture has no levels")
    fanPack = pack
    startFanRun([entries[1], entries[0], entries[1]])
    fanQueueIndex = 1; loadCurrentFanLevel(); _ = advanceFanPlay()
    guard let original = session as? ClassicSession else { throw IntegrationFailure(message: "No fan recovery session") }
    for _ in 0..<100 { original.tick() }
    original.adjustRate(by: 5)
    for _ in 0..<20 { original.tick() }
    panel.selectedSkillIndex = 4
    saveRunCheckpoint(immediately: true)
    guard let checkpoint = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID) else {
      throw IntegrationFailure(message: "Fan run did not save a checkpoint")
    }
    try check(checkpoint.fan?.index == 1 && checkpoint.fan?.queue.count == 3 && checkpoint.sourcePath == pack.path,
      "Fan checkpoint lost pack or queue")
    let expectedState = ClassicDOSReplayRecorder.stateHash(of: original.simulation)
    endFanRun()
    if let alternate = dataSets.firstIndex(where: { $0.set.title == .ohNoMoreLemmings }) {
      gamePicker.selectItem(at: alternate); selectDataSet()
    }
    let starts = ArcadeStore.shared.records.trolley.starts.count
    restoreRun(checkpoint)
    guard let restored = session as? ClassicSession else { throw IntegrationFailure(message: "Fan checkpoint did not restore") }
    try check(fanPlaying && phase == .playing && isPaused && panel.selectedSkillIndex == 4
      && fanQueueIndex == 1 && fanQueue.map(\.file) == [entries[1].file, entries[0].file, entries[1].file],
      "Fan restoration lost pause, skill selection or shuffled queue")
    try check(arcadeRunID == checkpoint.runID && ArcadeStore.shared.records.trolley.starts.count == starts,
      "Fan recovery counted a new attempt")
    try check(ClassicDOSReplayRecorder.stateHash(of: restored.simulation) == expectedState, "Fan recovery changed state")
    for _ in 0..<25 { original.tick(); restored.tick() }
    try check(ClassicDOSReplayRecorder.stateHash(of: restored.simulation)
      == ClassicDOSReplayRecorder.stateHash(of: original.simulation), "Fan recovery diverged on continuation")
    GameScreen.shared.dismissAll()
    let hiddenPack = folder.appendingPathComponent("missing.zip")
    try FileManager.default.moveItem(at: pack, to: hiddenPack)
    restoreRun(checkpoint)
    try check(session === restored, "Missing fan pack replaced live play")
    GameScreen.shared.dismissAll()
    try FileManager.default.moveItem(at: hiddenPack, to: pack)
    phase = .results; _ = advanceFanPlay()
    try check(fanQueueIndex == 2 && phase == .briefing, "Restored fan queue lost the next level")
    returnToLibrary()
    let previousSession = session
    fanQueue = [entries.first { $0.file == "unsupported.lvl" }!]
    fanQueueIndex = 0
    loadCurrentFanLevel()
    try check(!fanPlaying && fanScreen == .levels && session === previousSession,
      "Unsupported fan graphics opened a stale playable briefing")
    var invalidGeometry = Data(sections[0].data.prefix(ClassicLevel.recordSize))
    invalidGeometry[0x1B] = 200
    let invalidLevel = try ClassicLevel(data: invalidGeometry)
    try check(!buildLevel(.standalone(invalidLevel, rank: "Invalid")),
      "Missing campaign graphics reported a successful level build")
    returnToLibrary()
    fanPack = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("Content/LevelPacks/0491-Genesis-Mayhem.zip")
    fanQueue = [FanLevelLibrary.entries(in: fanPack!)[0]]; fanQueueIndex = 0; fanScreen = .off
    fanPackGraphics = false; restoringCheckpoint = true
    loadCurrentFanLevel()
    restoringCheckpoint = false
    guard let legacySession = session as? ClassicSession, fanPlaying else {
      throw IntegrationFailure(message: "Legacy Genesis fixture failed to load")
    }
    phase = .playing
    for _ in 0..<30 { legacySession.tick() }
    saveRunCheckpoint(immediately: true)
    var legacy = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    legacy.fanPackGraphics = nil
    let legacyHash = ClassicDOSReplayRecorder.stateHash(of: legacySession.simulation)
    returnToLibrary(); restoreRun(legacy)
    try check(!fanPackGraphics && isPaused && arcadeRunID == legacy.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == legacyHash
    } == true, "Custom graphics update broke an existing fan checkpoint")
    retry()
    try check(fanPackGraphics && fanPlaying && session?.currentTick == 0,
      "A new fan attempt retained legacy graphics after retry")
    returnToLibrary()
    let steelText = """
    releaseRate = 1
    numLemmings = 10
    numToRescue = 5
    timeLimit = 3
    name = Steel recovery
    object_0 = 1, 100, 20
    object_1 = 0, 300, 80
    terrain_0 = 1, 100, 80
    steel_0 = 101, 70, 13, 9
    """
    try steelText.write(to: folder.appendingPathComponent("steel.ini"), atomically: true, encoding: .utf8)
    let steelZip = Process()
    steelZip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    steelZip.currentDirectoryURL = folder
    steelZip.arguments = ["-q", "steel.zip", "steel.ini"]
    try steelZip.run(); steelZip.waitUntilExit()
    try check(steelZip.terminationStatus == 0, "Could not create steel recovery fixture")
    fanPack = folder.appendingPathComponent("steel.zip")
    fanQueue = FanLevelLibrary.entries(in: fanPack!); fanQueueIndex = 0
    fanTextSteel = false; restoringCheckpoint = true
    loadCurrentFanLevel(); restoringCheckpoint = false
    _ = advanceFanPlay()
    guard let oldSteelSession = session as? ClassicSession, fanPlaying else {
      throw IntegrationFailure(message: "Legacy text fixture failed to load")
    }
    for _ in 0..<30 { oldSteelSession.tick() }
    saveRunCheckpoint(immediately: true)
    var oldSteel = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    oldSteel.fanTextSteel = nil
    let oldSteelHash = ClassicDOSReplayRecorder.stateHash(of: oldSteelSession.simulation)
    returnToLibrary(); restoreRun(oldSteel)
    try check(!fanTextSteel && isPaused && arcadeRunID == oldSteel.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == oldSteelHash
    } == true, "Text steel update changed an older saved attempt")
    retry()
    try check(fanTextSteel && fanPlaying && (session as? ClassicSession)?.simulation.terrain.isSteelProtected(x: 101, y: 70) == true,
      "Retry did not enable exact text steel")
    phase = .playing
    session?.tick()
    saveRunCheckpoint(immediately: true)
    let newSteel = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    try check(newSteel.fanTextSteel == true, "New steel rules were not saved")
    returnToLibrary(); restoreRun(newSteel)
    try check(fanTextSteel && isPaused && arcadeRunID == newSteel.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == newSteel.stateHash
    } == true, "New text steel checkpoint did not restore exactly")
    print("PASS legacy text steel checkpoint, retry upgrade and exact current checkpoint restoration")

    returnToLibrary()
    fanPack = Bundle.main.resourceURL!.appendingPathComponent("LevelPacks/0478-DOS-Amiga-Crazy.zip")
    fanQueue = FanLevelLibrary.entries(in: fanPack!); fanQueueIndex = 1
    fanLocalStyles = false; restoringCheckpoint = true
    loadCurrentFanLevel(); restoringCheckpoint = false
    _ = advanceFanPlay()
    guard let legacyLocalSession = session as? ClassicSession, fanPlaying else {
      throw IntegrationFailure(message: "Legacy style fixture failed: \(fanPack?.lastPathComponent ?? "missing pack"), entries=\(fanQueue.count), status=\(panel.statusText)")
    }
    let legacyLocalInitialHash = ClassicDOSReplayRecorder.stateHash(of: legacyLocalSession.simulation)
    for _ in 0..<30 { legacyLocalSession.tick() }
    saveRunCheckpoint(immediately: true)
    var legacyLocal = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    legacyLocal.fanLocalStyles = nil
    let legacyLocalHash = ClassicDOSReplayRecorder.stateHash(of: legacyLocalSession.simulation)
    returnToLibrary(); restoreRun(legacyLocal)
    try check(!fanLocalStyles && isPaused && arcadeRunID == legacyLocal.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == legacyLocalHash
    } == true, "Local style update changed an older saved attempt")
    retry()
    try check(fanLocalStyles && fanPlaying && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) != legacyLocalInitialHash
    } == true, "Retry did not enable release-local graphics")
    phase = .playing; session?.tick()
    saveRunCheckpoint(immediately: true)
    let currentLocal = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    try check(currentLocal.fanLocalStyles == true, "Local graphics convention was not saved")
    returnToLibrary(); restoreRun(currentLocal)
    try check(fanLocalStyles && isPaused && arcadeRunID == currentLocal.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == currentLocal.stateHash
    } == true, "Release-local graphics checkpoint did not restore exactly")
    print("PASS legacy graphics checkpoint, retry upgrade and exact current checkpoint restoration")
    returnToLibrary()
    fanPack = Bundle.main.resourceURL!.appendingPathComponent("LevelPacks/0482-DOS-Frost.zip")
    fanQueue = FanLevelLibrary.entries(in: fanPack!); fanQueueIndex = 0
    fanLocalStyles = true; fanHolidayStyles = false; restoringCheckpoint = true
    loadCurrentFanLevel(); restoringCheckpoint = false
    _ = advanceFanPlay()
    guard let legacyHolidaySession = session as? ClassicSession, fanPlaying else {
      throw IntegrationFailure(message: "Legacy style fixture failed: \(fanPack?.lastPathComponent ?? "missing pack"), entries=\(fanQueue.count), status=\(panel.statusText)")
    }
    let legacyHolidayInitialHash = ClassicDOSReplayRecorder.stateHash(of: legacyHolidaySession.simulation)
    for _ in 0..<30 { legacyHolidaySession.tick() }
    saveRunCheckpoint(immediately: true)
    var legacyHoliday = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    legacyHoliday.fanHolidayStyles = nil
    let legacyHolidayHash = ClassicDOSReplayRecorder.stateHash(of: legacyHolidaySession.simulation)
    returnToLibrary(); restoreRun(legacyHoliday)
    try check(!fanHolidayStyles && isPaused && arcadeRunID == legacyHoliday.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == legacyHolidayHash
    } == true, "Local style update changed an older saved attempt")
    retry()
    try check(fanHolidayStyles && fanPlaying && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) != legacyHolidayInitialHash
    } == true, "Retry did not enable release-local Holiday graphics")
    phase = .playing; session?.tick()
    saveRunCheckpoint(immediately: true)
    let currentHoliday = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    try check(currentHoliday.fanHolidayStyles == true, "Local Holiday graphics convention was not saved")
    returnToLibrary(); restoreRun(currentHoliday)
    try check(fanHolidayStyles && isPaused && arcadeRunID == currentHoliday.runID && (session as? ClassicSession).map {
      ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == currentHoliday.stateHash
    } == true, "Release-local Holiday graphics checkpoint did not restore exactly")
    print("PASS legacy Holiday graphics checkpoint, retry upgrade and exact current checkpoint restoration")
    var prunedCheckpoint = checkpoint
    let oldFan = checkpoint.fan!
    var oldQueueWithDeletion = oldFan.queue
    oldQueueWithDeletion[0] = .init(file: "removed.lvl", section: nil, label: "Removed level")
    prunedCheckpoint.fan = FanRunRecovery(
      queue: oldQueueWithDeletion, index: oldFan.index, baseDataSetID: oldFan.baseDataSetID)
    _ = try prunedCheckpoint.validated()
    let startsBeforePrunedRestore = ArcadeStore.shared.records.trolley.starts.count
    returnToLibrary(); restoreRun(prunedCheckpoint)
    try check(fanPlaying && isPaused, "Pruned fan attempt did not resume paused")
    try check(fanQueue.count == oldFan.queue.count - 1 && fanQueueIndex == oldFan.index - 1,
      "Pruned fan queue did not remove the deleted entry and adjust its position")
    try check(arcadeRunID == checkpoint.runID && ArcadeStore.shared.records.trolley.starts.count == startsBeforePrunedRestore,
      "Pruned fan restore changed attempt ownership or counted another start")
    try check((session as? ClassicSession).map { ClassicDOSReplayRecorder.stateHash(of: $0.simulation) == checkpoint.stateHash } == true,
      "Pruned fan restore changed simulation state")
    saveRunCheckpoint(immediately: true)
    let prunedSaved = try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)!
    try check(prunedSaved.fan?.queue.count == oldFan.queue.count - 1 && prunedSaved.fan?.index == oldFan.index - 1,
      "Removed fan entry returned in the next checkpoint")
    print("PASS pruned fan queue retains paused state and ownership and saves only surviving entries")
    print("PASS Classic fan checkpoint, shuffled queue, exact paused restore, identity, continuation and missing-pack rejection")
  }
  fileprivate func testEscapeToMainMenu() throws {
    GameScreen.shared.dismissAll()
    returnToLibrary(); loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 30); phase = .playing
    for _ in 0..<120 { session?.tick() }
    launchMode = .quest
    let run = arcadeRunID
    installKeyboardShortcuts()
    guard let mainMenu = gameplayKeyboard?.mainMenu else {
      throw IntegrationFailure(message: "Escape callback was not installed")
    }
    mainMenu()
    try check(activeTitle == nil && !sequelIsActive && !fanPlaying && window.attachedSheet == nil,
      "Escape did not return directly to the library")
    try check(try recoveryStore.latest(profileID: arcadeProfileID, hotSeatID: arcadeHotSeatID)?.runID == run,
      "Escape discarded the active run")
    try check(menuRecovery?.runID == run, "Main screen lost the saved standalone attempt")
    guard let resumeIndex = homeMenuItems().firstIndex(where: {
      if case .resume = $0.action { return true }; return false
    }) else { throw IntegrationFailure(message: "Main screen omitted standalone Resume") }
    try check(playfield.overlayLines[resumeIndex].hasPrefix("RESUME") && launchChoice == 0,
      "Main screen lost its Resume action or default selection")
    let image = ReplayFrameCapture.image(size: playfield.bounds.size) { ReplayFrameCapture.draw(playfield, in: playfield.bounds) }
    let output = URL(fileURLWithPath: ".build/resume-main-screen.png")
    try NSBitmapImageRep(cgImage: image!).representation(using: .png, properties: [:])!.write(to: output)
    launchChoice = resumeIndex
    advancePhase()
    try check(arcadeRunID == run && session?.currentTick == 120 && phase == .playing && launchMode == .quest && isPaused && !GameScreen.shared.isPresented,
      "Main screen resume did not restore the exact paused attempt in one action")
    let previous = ArcadeStore.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-seat-\(UUID().uuidString)")
    let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
    ArcadeStore.shared = store
    defer { ArcadeStore.shared = previous }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "UVA", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    _ = store.passSessionTurn(after: host)
    loadLevel(at: 30); phase = .playing
    let sharedRun = arcadeRunID, sharedID = store.hotSeatID
    returnToLibrary()
    try check(menuRecovery?.runID == sharedRun && menuRecovery?.tick == 0
      && homeMenuItems().first?.action == .resume && playfield.overlayLines.first?.hasPrefix("RESUME") == true,
      "Home did not offer the fresh Hot Seat attempt first")
    try check(playMenuItems().contains { $0.action == .fullQuest },
      "The Play menu lost Golden Path after a Hot Seat save")
    guard let sharedResume = homeMenuItems().firstIndex(where: { $0.action == .resume }) else {
      throw IntegrationFailure(message: "Fresh Hot Seat omitted Resume level")
    }
    launchChoice = sharedResume
    advancePhase()
    try check(arcadeRunID == sharedRun && arcadeProfileID == guest.id && arcadeHotSeatID == sharedID && session?.currentTick == 0 && isPaused,
      "Hot Seat resume changed the owner, shared session or fresh attempt")
    returnToLibrary()
    store.endHotSeat(); renderScreen()
    try check(menuRecovery?.hotSeatID == nil && menuRecovery?.runID != sharedRun, "Solo menu offered another Hot Seat's saved attempt")
    print("PASS Escape returns directly to the main menu and saves the active run")
  }
  fileprivate func testRunRecovery() throws {
    GameScreen.shared.dismissAll()
    settings.music = .silent; loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 30); phase = .playing
    guard let original = session as? ClassicSession else { throw IntegrationFailure(message: "No classic recovery fixture") }
    let initialSimulation = original.simulation
    for _ in 0..<160 { original.tick() }
    original.adjustRate(by: 5)
    if let worker = original.lemmings.first {
      _ = original.assign(skillIndex: 3, to: worker.id)
    }
    for _ in 0..<30 { original.tick() }
    original.nuke(); original.tick(); original.undoNuke()
    for _ in 0..<20 { original.tick() }
    original.adjustRate(by: 3)
    _ = original.rewind(seconds: 3)
    panel.selectedSkillIndex = 4
    saveRunCheckpoint(immediately: true)
    guard let checkpoint = try recoveryStore.latest(profileID: arcadeProfileID) else {
      throw IntegrationFailure(message: "No disk checkpoint was saved")
    }
    let encoded = try JSONEncoder().encode(checkpoint)
    // A checkpoint whose starting state this build cannot rebuild still
    // continues from its saved engine state, and counts as assisted.
    var unmatched = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    unmatched["initialStateHash"] = "a start this build never makes"
    let fromState = ClassicSession(simulation: initialSimulation, width: original.levelWidth, height: original.levelHeight)
    try fromState.restore(JSONDecoder().decode(RunRecovery.self, from: JSONSerialization.data(withJSONObject: unmatched)))
    try check(ClassicDOSReplayRecorder.stateHash(of: fromState.simulation) == ClassicDOSReplayRecorder.stateHash(of: original.simulation)
      && fromState.usedRewind, "Saved engine state did not continue the run as assisted")
    for (key, replacement) in [("tick", -1 as Any), ("tick", 120_001),
      ("stateHash", "wrong"), ("version", 2), ("selectedSkill", 8), ("nukeCount", -1)] {
      var object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
      object[key] = replacement
      let damaged = try JSONDecoder().decode(RunRecovery.self, from: JSONSerialization.data(withJSONObject: object))
      let target = ClassicSession(simulation: initialSimulation, width: original.levelWidth, height: original.levelHeight)
      let clean = ClassicDOSReplayRecorder.stateHash(of: target.simulation)
      do {
        try target.restore(damaged)
        throw IntegrationFailure(message: "Damaged checkpoint accepted: \(key)")
      } catch is RunRecoveryError {}
      try check(target.currentTick == 0 && ClassicDOSReplayRecorder.stateHash(of: target.simulation) == clean,
        "Rejected recovery modified the simulation")
    }
    let expected = ClassicDOSReplayRecorder.stateHash(of: original.simulation)
    let startsBefore = ArcadeStore.shared.records.trolley.starts.count
    restoreRun(checkpoint)
    try check(ArcadeStore.shared.records.trolley.starts.count == startsBefore, "Recovery counted a new attempt")
    guard let restored = session as? ClassicSession else { throw IntegrationFailure(message: "Recovery lost the session") }
    try check(ClassicDOSReplayRecorder.stateHash(of: restored.simulation) == expected && isPaused,
      "Recovery did not restore exact terrain, crowd, skills and paused tick")
    try check(arcadeRunID == checkpoint.runID && restored.usedRewind && restored.undoCount == original.undoCount
      && panel.selectedSkillIndex == 4, "Recovery lost run identity, assistance or selected skill")
    // Unpausing commits the rewound point in both runs, as the app does.
    original.resumeFromRewind(); restored.resumeFromRewind()
    for _ in 0..<70 { original.tick(); restored.tick() }
    try check(ClassicDOSReplayRecorder.stateHash(of: restored.simulation) == ClassicDOSReplayRecorder.stateHash(of: original.simulation),
      "Recovered simulation diverged on continuation")
    GameScreen.shared.dismissAll()

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CheckpointTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("run.json")
    let file = RunRecoveryFile(url: url)
    _ = try file.load(); try file.save(checkpoint); try file.save(checkpoint)
    let stale = RunRecoveryFile(url: url); _ = try stale.load()
    var next = checkpoint; next.savedAt = checkpoint.savedAt.addingTimeInterval(1)
    try file.save(next)
    do { try stale.save(checkpoint); throw IntegrationFailure(message: "A stale checkpoint writer overwrote newer progress") }
    catch RunRecoveryError.changed {}
    try Data("broken".utf8).write(to: url)
    let backup = RunRecoveryFile(url: url)
    try check(try backup.load()?.tick == checkpoint.tick && backup.recoveredBackup, "Checkpoint backup did not recover")
    try check(try FileManager.default.contentsOfDirectory(atPath: directory.path).contains { $0.contains("unreadable-") },
      "Recovery did not preserve damaged bytes")
    try backup.save(nil)
    try check(try RunRecoveryFile(url: url).load() == nil, "Completed checkpoint returned")
    try Data("broken again".utf8).write(to: url)
    try check(try RunRecoveryFile(url: url).load() == nil, "Backup revived a completed checkpoint")
    let unknown = Data("{\"version\":2,\"checksum\":\"\"}".utf8)
    try unknown.write(to: url)
    do { _ = try RunRecoveryFile(url: url).load(); throw IntegrationFailure(message: "Unsupported checkpoint version was replaced") }
    catch RunRecoveryError.version {}
    try check(try Data(contentsOf: url) == unknown, "Unsupported checkpoint bytes changed")
    let scoped = RunRecoveryStore(directory: directory.appendingPathComponent("scoped"))
    var sharedCheckpoint = checkpoint
    sharedCheckpoint.hotSeatID = "shared-campaign"
    scoped.save(sharedCheckpoint, immediately: true) { _ in }
    try check(try scoped.latest(profileID: checkpoint.profileID) == nil, "Solo recovery exposed a shared attempt")
    try check(try scoped.latest(profileID: checkpoint.profileID, hotSeatID: "shared-campaign")?.runID == checkpoint.runID,
      "Shared recovery lost its attempt")
    let beforeScopeRestore = session
    restoreRun(sharedCheckpoint)
    try check(session === beforeScopeRestore, "A shared checkpoint replaced a solo game")
    GameScreen.shared.dismissAll()
    let mixed = RunRecoveryStore(directory: directory.appendingPathComponent("mixed"))
    mixed.save(checkpoint, immediately: true) { _ in }
    let bad = mixed.directory.appendingPathComponent(UUID().uuidString + ".json")
    try Data("damaged older run".utf8).write(to: bad)
    try check(try mixed.latest(profileID: checkpoint.profileID)?.runID == checkpoint.runID,
      "A damaged run hid another valid checkpoint")
    try check(try Data(contentsOf: bad) == Data("damaged older run".utf8), "Discovery changed damaged bytes")
    let oversized = directory.appendingPathComponent("oversized.json")
    FileManager.default.createFile(atPath: oversized.path, contents: nil)
    let handle = try FileHandle(forWritingTo: oversized)
    try handle.truncate(atOffset: 65 * 1024 * 1024); try handle.close()
    do { _ = try RunRecoveryFile(url: oversized).load(); throw IntegrationFailure(message: "Oversized checkpoint was accepted") }
    catch RunRecoveryError.invalid {}
    try recoveryStore.clear(checkpoint.runID)
    print("PASS disk checkpoint, rewind/undo journal, exact paused restoration, continuation, backups, corruption, version and stale-writer rejection")
  }

  fileprivate func testSolutionReplaySounds() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll(); settings.music = .silent; loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 0)
    let live = session as! ClassicSession
    guard let proof = VerifiedSolution.load(initial: live.initialSimulation, from: Bundle.main.resourceURL) else {
      throw IntegrationFailure(message: "Missing Fun 1 sound replay fixture")
    }
    loadSoundEffects(for: .amigaVoices)
    let bank = effects.replayPlayer(); bank.setMuted(true); bank.setVolume(0.37)
    let ghost = SolutionReplayWindow(solution: proof, source: playfield,
      width: live.levelWidth, height: live.levelHeight, effects: bank)
    defer { ghost.stop() }
    try check(ghost.effects !== bank && ghost.effects?.muted == true && ghost.effects?.volume == 0.37,
      "Solution audio did not isolate voices or inherit sound settings")
    try check(ghost.effects?.loadedEffects == bank.loadedEffects && bank.loadedEffects.contains(.exitLevel),
      "Solution audio lost the selected sample bank")
    var cues: [ClassicSoundEffect] = []
    var dispatches = 0
    ghost.onSoundCues = { sounds in dispatches += 1; cues += sounds.map(\.effect) }
    let replayStart = ProcessInfo.processInfo.systemUptime
    let step = 1 / Double(ClassicDOSRules.ticksPerSecond)
    for index in 0...proof.replay.expected!.ticks { ghost.advance(at: replayStart + Double(index) * step) }
    try check(cues.contains(.doorOpen) && cues.contains(.assignSkill) && cues.contains(.exitLevel),
      "Solution replay omitted entrance, assignment or exit sounds")
    try check(ghost.playback.session.simulation.didWin && live.currentTick == 0,
      "Solution audio changed the live run or the winning outcome")
    let fast = SolutionReplayWindow(solution: proof, source: playfield,
      width: live.levelWidth, height: live.levelHeight, effects: bank)
    defer { fast.stop() }
    var fastCues: [ClassicSoundEffect] = []
    fast.onSoundCues = { fastCues += $0.map(\.effect) }
    fast.speedControl.ridiculousEnabled = true
    fast.speedControl.select(25, at: replayStart - 1)
    for index in 0...proof.replay.expected!.ticks where !fast.playback.session.isComplete {
      fast.advance(at: replayStart + Double(index) * step)
    }
    try check(fastCues == cues, "Fast solution replay dropped or duplicated sound events")
    let beforeSeek = dispatches
    let timeline = ghost.page.subviews.compactMap { $0 as? NSSlider }.first!
    timeline.doubleValue -= Double(ClassicDOSRules.ticksPerSecond)
    _ = timeline.sendAction(timeline.action, to: timeline.target)
    try check(dispatches == beforeSeek, "Rewind replayed historical sounds")
    ghost.advance()
    try check(dispatches == beforeSeek, "Paused replay emitted sounds")
    let stepKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
      context: nil, characters: ".", charactersIgnoringModifiers: ".", isARepeat: false, keyCode: 47)!
    try check(ghost.handleKey(stepKey), "Replay did not handle the single-step shortcut")
    try check(dispatches == beforeSeek + 1, "Single-step omitted its sound cues")
    try check(!bank.isRunning && !ghost.effects!.isRunning && bank.muted,
      "Mechanical audio regression started audible output")
    print("PASS solution replay sounds, muted settings, isolated voices, silent rewind/pause and single-step")
  }

  fileprivate func testCompletionRescueTargets() async throws {
    settings.music = .silent
    loadContent()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing Classic target fixture")
    }
    gamePicker.selectItem(at: index); selectDataSet(); loadLevel(at: 0)
    guard let classic = session as? ClassicSession, let level = arcadeLevel,
          let conditions = level.conditions else { throw IntegrationFailure(message: "Missing target conditions") }
    let initial = classic.initialSimulation
    guard let proof = VerifiedSolution.load(initial: initial, from: Bundle.main.resourceURL) else {
      throw IntegrationFailure(message: "Missing working solution")
    }
    let file = URL(fileURLWithPath: ".build/hints/target-\(UUID().uuidString).json")
    let targetStore = ArcadeStore(file: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let pending = targetStore.prepareSolutionTarget(initial: initial, conditions: conditions,
      resources: Bundle.main.resourceURL, buildVersion: "target-test")
    try check(targetStore.solutionTargetIsPending(for: conditions), "Result was not gated on target validation")
    await pending.value
    try check(!targetStore.solutionTargetIsPending(for: conditions), "Target validation did not release the result")
    for assisted in [false, true] {
      let target = targetStore.records.trolley.maximum(conditions: conditions, assisted: assisted)
      try check(target.isRescueTarget && target.value == proof.replay.expected?.saved,
        "Winning bundled solution did not establish both rescue targets")
      let run = ArcadeRun(profileID: targetStore.records.activeProfileID, level: level,
        saved: target.value!, didWin: true, skills: [:], seconds: 60, assisted: assisted)
      try check(TrolleyRescueGoals(run: run, maximum: target).stars == 3,
        "Matching a completion solution left the third star unknown")
    }
    var changed = initial; _ = changed.tick()
    try check(VerifiedSolution.validate(proof.replay, initial: changed) == nil,
      "Changed simulation accepted stale target evidence")
    print("PASS bundled completion targets, result gating, assisted parity, stale replay rejection and three-star scoring")
  }

  fileprivate func testRetainedSolutionSwitching() async throws {
    GameScreen.shared.dismissAll(); LevelHintWindow.shared.clearSolution()
    let previousStore = ArcadeStore.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("retained-solution-\(UUID().uuidString)")
    let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
    ArcadeStore.shared = store
    defer {
      GameScreen.shared.dismissAll(); LevelHintWindow.shared.clearSolution()
      store.endHotSeat(); ArcadeStore.shared = previousStore
      try? FileManager.default.removeItem(at: directory)
    }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    if window == nil { buildInterface() }
    settings.music = .silent; loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 0)
    phase = .playing; playfield.startCountdown.cancel(); isPaused = false
    // Enter the real playing flow so asynchronous Home work cannot replace the game render.
    flow?.selectLevel(rank: 0, position: 0, recordsCampaignProgress: false)
    flow?.beginPlaying()
    renderScreen()
    try check(flow?.screen.isPlaying == true && playfield.overlayTitle == nil,
      "Ghost fixture did not enter the gameplay render path")
    let live = session as! ClassicSession
    let liveHash = ClassicDOSReplayRecorder.stateHash(of: live.simulation)
    let run = arcadeRunID, owner = arcadeProfileID, seat = arcadeHotSeatID
    try check(seat != nil && owner == host, "Retained-solution test did not start a shared attempt")
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    func button(_ title: String, in view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.title == title { return button }
      return view.subviews.compactMap { button(title, in: $0) }.first
    }
    showLevelHints()
    let hints = LevelHintWindow.shared.page!
    for _ in 0..<2 { (hints.controllerInitialControl as! NSButton).performClick(nil) }
    let reveal = hints.controllerInitialControl as! NSButton
    for _ in 0..<200 where !reveal.isEnabled { try await Task.sleep(nanoseconds: 50_000_000) }
    try check(reveal.isEnabled && reveal.title == "Show solution replay", "Solution fixture was not verified")
    reveal.performClick(nil)
    let warning = GameScreen.shared.controllerPage(in: window)!
    button("Show full solution", in: warning)!.performClick(nil)
    let replay = LevelHintWindow.shared.solutionWindow!
    try check(replay.paused && isPaused && replay.playback.session.currentTick == 0,
      "Entering a solution started either simulation")
    let switchingRecords = try encoder.encode(ArcadeStore.shared.records)
    replay.seekMove(1)
    let first = replay.playback.session.currentTick
    try check(first == replay.moveNavigation.ticks.first && replay.paused, "Next move did not reach the first successful use while paused")
    guard let timeline = replay.page.subviews.compactMap({ $0 as? NSSlider }).first else {
      throw IntegrationFailure(message: "Solution replay has no timeline")
    }
    let end = replay.playback.solution.replay.expected!.ticks
    try check(timeline.intValue == Int32(first) && timeline.maxValue == Double(end),
      "Timeline position or duration disagrees with the replay")
    try check((timeline.cell as? GameSliderCell)?.trackMarks == replay.moveNavigation.ticks.map { Double($0) / Double(end) },
      "Timeline marks disagree with the recorded skill uses")
    timeline.doubleValue = Double(end)
    _ = timeline.sendAction(timeline.action, to: timeline.target)
    try check(replay.paused && replay.playback.session.currentTick == end && button("Replay", in: replay.page) != nil,
      "Seeking to the end did not hold the final frame")
    button("Replay", in: replay.page)!.performClick(nil)
    try check(!replay.paused && replay.playback.session.currentTick == 0, "Replay did not restart from the beginning")
    timeline.doubleValue = Double(first)
    _ = timeline.sendAction(timeline.action, to: timeline.target)
    for (currentSpeed, chosenSpeed) in [("1×", "3×"), ("3×", "1×")] {
      let speed = button(currentSpeed, in: replay.page)!
      speed.performClick(nil)
      button(chosenSpeed, in: GameScreen.shared.controllerPage(in: window)!)!.performClick(nil)
      try check(speed.title == chosenSpeed && replay.paused, "Selecting replay speed changed the play state or missed the tier")
    }
    guard let options = button("Options", in: replay.page) else {
      throw IntegrationFailure(message: "Solution replay has no Options control")
    }
    func chooseOption(_ title: String) throws {
      options.performClick(nil)
      let optionsPage = GameScreen.shared.controllerPage(in: window)!
      try check(optionsPage !== replay.page, "Options did not open a separate page")
      guard let option = button(title, in: optionsPage) else {
        throw IntegrationFailure(message: "Missing replay option \(title)")
      }
      option.performClick(nil)
    }
    try chooseOption("Zoom 1×")
    try chooseOption("Goal")
    let camera = replay.field.viewport
    button("Play", in: replay.page)!.performClick(nil)
    let replayStart = ProcessInfo.processInfo.systemUptime
    replay.advance(at: replayStart)
    replay.advance(at: replayStart + 1 / Double(ClassicDOSRules.ticksPerSecond))
    let retainedTick = replay.playback.session.currentTick
    replay.page.cancelOperation(nil)
    try check(isPaused && !GameScreen.shared.isPresented && replay.paused,
      "Direct return resumed a simulation or returned through hints")
    for _ in 0..<3 {
      LevelHintWindow.shared.selectSolutionMode(.solution)
      try check(LevelHintWindow.shared.solutionWindow === replay && replay.paused
        && replay.playback.session.currentTick == retainedTick, "Switching recreated or advanced the solution")
      try check(replay.field.viewport.zoom == camera.zoom && replay.field.viewport.scrollX == camera.scrollX,
        "Switching reset the replay camera")
      let controller = ControllerMenuNavigator()
      _ = controller.handle(.cancel, in: replay.page)
      try check(isPaused && replay.paused && !GameScreen.shared.isPresented, "Controller Back did not return to the paused game")
      replay.advance()
      try check(replay.playback.session.currentTick == retainedTick, "A hidden replay kept advancing")
    }
    try check(ClassicDOSReplayRecorder.stateHash(of: live.simulation) == liveHash,
      "Solution switching changed the live simulation at tick \(live.currentTick)")
    try check(arcadeRunID == run, "Solution switching replaced the attempt")
    try check(arcadeProfileID == owner && arcadeHotSeatID == seat, "Solution switching changed the owner or Hot Seat")
    try check((try encoder.encode(ArcadeStore.shared.records)) == switchingRecords,
      "Repeated solution switching changed records after the initial reveal")
    LevelHintWindow.shared.selectSolutionMode(.solution)
    replay.seekMove(-1)
    try check(replay.playback.session.currentTick == first && replay.paused, "Previous move did not retain a paused solution")
    try chooseOption("Zoom 2×")
    try chooseOption("Zoom 4×")
    try chooseOption("Turn on auto-follow")
    let output = URL(fileURLWithPath: ".build/solution-switch-mac-renders")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    func capture(_ name: String) throws {
      func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
      invalidate(replay.page)
      let bitmap = replay.page.bitmapImageRepForCachingDisplay(in: replay.page.bounds)!
      replay.page.cacheDisplay(in: replay.page.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }
    for size in [CGSize(width: 640, height: 480), .init(width: 800, height: 600), .init(width: 1120, height: 720), .init(width: 1600, height: 900)] {
      replay.page.frame.size = size; replay.page.needsLayout = true; replay.page.layoutSubtreeIfNeeded()
      try check(replay.field.frame.height >= size.height * 0.7, "Replay controls crowd out the playfield")
      try check(replay.page.hitTest(CGPoint(x: timeline.frame.midX, y: timeline.frame.midY)) === timeline,
        "Timeline has no input target")
      func checkTargets(_ view: NSView) throws {
        for child in view.subviews {
          if child.isHidden { continue }
          if let control = child as? NSButton {
            if control.isEnabled {
              try check(window.makeFirstResponder(control), "Replay control cannot receive keyboard focus: \(control.title)")
            } else { control.scrollToVisible(control.bounds) }
            let rect = control.convert(control.bounds, to: replay.page)
            try check(rect.width >= 44 && rect.height >= 44, "Replay target is too small: \(control.title)")
            try check(replay.page.bounds.contains(rect), "Replay target leaves the page: \(control.title)")
            let hit = replay.page.hitTest(CGPoint(x: rect.midX, y: rect.midY))
            try check(hit === control || hit?.isDescendant(of: control) == true, "Replay target is blocked: \(control.title)")
          } else { try checkTargets(child) }
        }
      }
      try checkTargets(replay.page)
      window.makeFirstResponder(replay.page)
      let cell = timeline.cell as! GameSliderCell
      let sliderBitmap = timeline.bitmapImageRepForCachingDisplay(in: timeline.bounds)!
      timeline.displayIgnoringOpacity(timeline.bounds, in: NSGraphicsContext(bitmapImageRep: sliderBitmap)!)
      let knob = cell.knobRect(flipped: timeline.isFlipped)
      let center = Int(knob.midX * CGFloat(sliderBitmap.pixelsWide) / timeline.bounds.width)
      let markerPixels = (0..<sliderBitmap.pixelsHigh).filter { row in
        guard let color = sliderBitmap.colorAt(x: center, y: row)?.usingColorSpace(.sRGB) else { return false }
        return color.redComponent > 0.85 && color.greenComponent > 0.55 && color.blueComponent < 0.5
      }
      try check(markerPixels.count >= 7, "The timeline thumb hides the current move marker")
      try capture("solution-\(Int(size.width))")
    }
    button("Play", in: replay.page)!.performClick(nil)
    let captureStart = ProcessInfo.processInfo.systemUptime
    for tick in 0...ClassicDOSRules.ticksPerSecond {
      replay.advance(at: captureStart + Double(tick) / Double(ClassicDOSRules.ticksPerSecond))
    }
    try capture("solution-playing")
    timeline.doubleValue = Double(end)
    _ = timeline.sendAction(timeline.action, to: timeline.target)
    try capture("solution-complete")
    timeline.doubleValue = Double(first)
    _ = timeline.sendAction(timeline.action, to: timeline.target)
    for width: CGFloat in [320, 640, 900, 1120, 1600] {
      for showsBack in [false, true] {
        let bar = ReplayBar()
        bar.showsBack = showsBack
        bar.frame = CGRect(x: 0, y: 0, width: width, height: bar.preferredHeight(for: width))
        let elements = (bar.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
        try check(elements.allSatisfy { $0.localFrame.width >= 44 && $0.localFrame.height >= 44 && bar.bounds.contains($0.localFrame) },
          "Movie replay has a small or clipped input target")
        let buttons = elements.filter { $0.accessibilityRole() == .button }
        try check(buttons.count == (showsBack ? 6 : 5), "Movie replay duplicated or lost its return")
        for row in Dictionary(grouping: buttons, by: { $0.localFrame.minY }).values {
          try check(abs(row.map { $0.localFrame.minX }.min()! - 24) < 0.01
            && abs(row.map { $0.localFrame.maxX }.max()! - (width - 24)) < 0.01,
            "Movie replay leaves an incomplete action row")
        }
        let bitmap = bar.bitmapImageRepForCachingDisplay(in: bar.bounds)!
        bar.displayIgnoringOpacity(bar.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("movie-\(Int(width))-\(showsBack).png"))
      }
    }
    LevelHintWindow.shared.selectSolutionMode(.game)
    let ghostToggle = try { () throws -> NSButton in
      guard let root = window.contentView, let toggle = button("Ghost solution", in: root) else {
        throw IntegrationFailure(message: "The live solution selector has no ghost toggle")
      }
      return toggle
    }()
    window.contentView?.layoutSubtreeIfNeeded()
    try check(ghostToggle.bounds.height >= 44 && ghostToggle.bounds.width >= 44, "Ghost toggle is too small")
    let ghostTarget = ghostToggle.convert(ghostToggle.bounds, to: window.contentView!)
    let ghostHit = window.contentView!.hitTest(CGPoint(x: ghostTarget.midX, y: ghostTarget.midY))
    try check(ghostHit === ghostToggle || ghostHit?.isDescendant(of: ghostToggle) == true, "Ghost toggle is blocked")
    // Both cursor styles must yield to the whole selector, including its gaps.
    let pointerSelector = ghostToggle.superview as! SolutionSwitchView
    let oldDisplay = settings.display, oldCursorStyle = playfield.gameplayCursorStyle
    defer { settings.display = oldDisplay; playfield.gameplayCursorStyle = oldCursorStyle; applyDisplayMode() }
    for display in [ClassicDisplayMode.flat, .monitor] {
      settings.display = display; applyDisplayMode()
      window.contentView?.layoutSubtreeIfNeeded()
      if display == .monitor {
        try check(tubeIsActive, "CRT pointer check needs a Metal device")
        guard let frame = composeNativeFrame() else { throw IntegrationFailure(message: "Missing CRT cursor fixture frame") }
        crtView.setSource(frame)
      }
      let surface: NSView = tubeIsActive ? crtView : playfield
      for style in [GameplayCursorStyle.modern, .original] {
        playfield.gameplayCursorStyle = style
        for point in [CGPoint(x: 40, y: 24), CGPoint(x: 160, y: 24),
                      CGPoint(x: 240, y: 24), CGPoint(x: 160, y: 52), CGPoint(x: 160, y: 78)] {
          let local = surface.convert(point, from: pointerSelector)
          try check(GameCursor.isOverSystemControl(at: local, in: surface), "Selector lost its system pointer region")
          let event = NSEvent.mouseEvent(with: .mouseMoved, location: pointerSelector.convert(point, to: nil),
            modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 0, pressure: 0)!
          GameCursor.invisible.set()
          if tubeIsActive { crtView.mouseMoved(with: event) }
          else { playfield.mouseMoved(with: event) }
          // Controls around gameplay show the Amiga cross. Menus keep the system arrow.
          try check(NSCursor.current == GameCursor.controlCursor() && playfield.edgeScrollVector == nil,
            "Selector hover hid the control cursor or retained a gameplay pointer")
          pointerSelector.cursorUpdate(with: event)
          try check(NSCursor.current == GameCursor.controlCursor(), "Selector cursor tracking did not restore the control cursor")
        }
        let terrain = CGPoint(x: surface.bounds.midX, y: surface.bounds.midY)
        try check(!GameCursor.isOverSystemControl(at: terrain, in: surface), "Terrain remained a system pointer region")
        let event = NSEvent.mouseEvent(with: .mouseMoved, location: surface.convert(terrain, to: nil), modifierFlags: [],
          timestamp: 2, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        if tubeIsActive { crtView.mouseMoved(with: event) } else { playfield.mouseMoved(with: event) }
        try check(NSCursor.current == GameCursor.invisible && playfield.edgeScrollVector != nil,
          "Leaving selector: display=\(display), style=\(style), phase=\(playfield.phase), suppressed=\(GameCursor.gameplaySuppressed), arrow=\(NSCursor.current == NSCursor.arrow), edge=\(String(describing: playfield.edgeScrollVector)), bounds=\(surface.bounds)")
      }
    }
    settings.display = .flat; applyDisplayMode()
    ghostToggle.performClick(nil)
    try check(playfield.ghostSolutionEnabled && isPaused && replay.paused, "Ghost toggle changed a pause state")
    playfield.phase = .playing
    for _ in 0..<first + 60 { live.tick() }
    func captureGhost(_ enabled: Bool) -> Data {
      playfield.ghostSolutionEnabled = enabled
      playfield.needsDisplay = true
      // Render explicitly. A hidden backing layer can retain its cached image.
      let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(playfield.bounds.width),
        pixelsHigh: Int(playfield.bounds.height), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      let context = NSGraphicsContext.current!.cgContext
      context.translateBy(x: 0, y: playfield.bounds.height); context.scaleBy(x: 1, y: -1)
      playfield.draw(playfield.bounds)
      NSGraphicsContext.restoreGraphicsState()
      return bitmap.representation(using: .png, properties: [:])!
    }
    let plainFrame = captureGhost(false), ghostFrame = captureGhost(true)
    print("Ghost render: different=\(plainFrame != ghostFrame), liveTick=\(live.currentTick), ghostTick=\(playfield.solutionGhost?.simulation.tickCount ?? -1), title=\(playfield.overlayTitle ?? "nil"), hidden=\(playfield.isHiddenOrHasHiddenAncestor), active=\(playfield.solutionGhost?.simulation.lemmings.filter(\.isActive).count ?? -1), image=\(playfield.levelImage != nil)")
    let ghostOutput = URL(fileURLWithPath: ".build/ghost-mac-renders")
    try FileManager.default.createDirectory(at: ghostOutput, withIntermediateDirectories: true)
    try plainFrame.write(to: ghostOutput.appendingPathComponent("live.png"))
    try ghostFrame.write(to: ghostOutput.appendingPathComponent("ghost.png"))
    try check(plainFrame != ghostFrame && playfield.solutionGhost?.simulation.tickCount == live.currentTick,
      "Ghost sprites were not drawn at the live tick")
    let selector = ghostToggle.superview!
    let selectorBitmap = selector.bitmapImageRepForCachingDisplay(in: selector.bounds)!
    selector.cacheDisplay(in: selector.bounds, to: selectorBitmap)
    try selectorBitmap.representation(using: .png, properties: [:])!.write(to: ghostOutput.appendingPathComponent("toggle-on.png"))
    let ghostLiveHash = ClassicDOSReplayRecorder.stateHash(of: live.simulation)
    ghostToggle.performClick(nil)
    try check(!playfield.ghostSolutionEnabled && isPaused, "Turning the ghost off resumed the game")
    isPaused = false
    ghostToggle.performClick(nil)
    try check(playfield.ghostSolutionEnabled && !isPaused, "Turning the ghost on paused a running game")
    LevelHintWindow.shared.selectSolutionMode(.solution)
    try check(isPaused && replay.paused && replay.playback.session.currentTick == first,
      "Ghost playback moved the retained study cursor or resumed either view")
    LevelHintWindow.shared.selectSolutionMode(.game)
    try check(ClassicDOSReplayRecorder.stateHash(of: live.simulation) == ghostLiveHash && arcadeRunID == run
      && arcadeProfileID == owner && arcadeHotSeatID == seat, "Ghost toggles changed the live attempt or Hot Seat owner")
    _ = live.rewind(seconds: 1)
    _ = captureGhost(true)
    try check(playfield.solutionGhost?.simulation.tickCount == live.currentTick, "Ghost did not follow live rewind")
    let oldRun = arcadeRunID
    loadLevel(at: 0)
    try check(arcadeRunID != oldRun && LevelHintWindow.shared.solutionWindow === replay
      && LevelHintWindow.shared.hasSolution(for: arcadeRunID) && replay.paused,
      "Retry did not retain the same player's paused solution")
    let newLive = session as! ClassicSession
    let readyPhase = phase
    ghostToggle.performClick(nil)
    try check(phase == readyPhase && newLive.currentTick == 0 && replay.paused,
      "Ghost toggle started the retried Hot Seat handover")
    ghostToggle.performClick(nil)
    LevelHintWindow.shared.selectSolutionMode(.solution)
    try check(isPaused && replay.paused && newLive.currentTick == 0, "Retained solution started the retried attempt")
    LevelHintWindow.shared.selectSolutionMode(.game)
    LevelHintWindow.shared.rebindSolution(session: newLive, owner: window, runID: UUID(), ownerKey: "different-player",
      pause: {})
    try check(LevelHintWindow.shared.solutionWindow == nil && playfield.solutionGhost == nil && !playfield.ghostSolutionEnabled,
      "A new player inherited another player's solution or ghost")
    LevelHintWindow.shared.clearSolution()
    print("PASS ghost toggle, sprite overlay, rewind, retained study cursor, Hot Seat readiness; retained solution ticks, camera, paused switches, move navigation, controller return, ownership, records and native targets")
  }

  fileprivate func testLevelHints() async throws {
    if window == nil { buildInterface() }
    if gameplayKeyboard == nil { installKeyboardShortcuts() }
    GameScreen.shared.dismissAll()
    settings.music = .silent
    loadContent()
    guard let gameIndex = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing original campaign at \(Bundle.main.resourceURL?.path ?? "none"); found \(dataSets.map { $0.set.name })")
    }
    gamePicker.selectItem(at: gameIndex); selectDataSet(); loadLevel(at: 30)
    guard let current = session, let identity = arcadeLevel?.conditions?.levelFingerprint,
          let (catalogue, engine) = LevelHintCatalogue.load(), let level = catalogue.level(for: identity, engine: engine) else {
      throw IntegrationFailure(message: "Tricky 1 did not match its checked hint data")
    }
    try check(catalogue.levels.count == 350 && level.rank == "Tricky" && level.number == 1,
      "Hint coverage or live level identity is wrong")
    for row in catalogue.levels {
      try check(catalogue.level(for: row.fingerprint, engine: engine) != nil, "Invalid hints for \(row.title)")
      try check(row.deck.stages.count == 3 && row.deck.stages[0].moves.isEmpty && row.deck.stages[1].moves.isEmpty,
        "A gentle hint exposed opening markers")
    }
    try check(catalogue.level(for: identity, engine: "changed") == nil && catalogue.level(for: "other-level", engine: engine) == nil,
      "Stale or mismatched hints were accepted")
    try check(GameMenuArtwork.renderer()?.font(.small) != nil && GameMenuArtwork.renderer()?.font(.large) != nil,
      "The packaged game fonts are unavailable")
    let renderer = GameMenuArtwork.renderer()!
    for face in ClassicMacUserInterface.Face.allCases {
      let font = renderer.font(face)!
      let text = "OUT 100 HOME 10 TIME 02:45 !?<-+>"
      // The line cache uses the source face. At 2x and 4x, the renderer uses
      // the authored display/countdown faces instead of scaled source glyphs.
      for scale in [1, 3] {
        let size = CGSize(width: font.width(of: text, scale: scale) + 20, height: font.height(scale: scale) + 20)
        func render(cached: Bool) -> Data? {
          ReplayFrameCapture.image(size: size) {
            NSColor.black.setFill(); CGRect(origin: .zero, size: size).fill()
            if cached { renderer.draw(text, face: face, at: CGPoint(x: 10, y: 10), scale: scale, alpha: 0.75) }
            else {
              for (index, character) in text.enumerated() {
                guard let glyph = font.glyph(for: character), let image = glyph.makeNSImage() else { continue }
                image.draw(in: CGRect(x: 10 + (index * font.cellWidth + glyph.x) * scale,
                  y: 10 + glyph.y * scale, width: glyph.width * scale, height: glyph.height * scale),
                  from: .zero, operation: .sourceOver, fraction: 0.75, respectFlipped: true,
                  hints: [.interpolation: NSImageInterpolation.none])
              }
            }
          }?.dataProvider?.data as Data?
        }
        try check(render(cached: true) == render(cached: false), "Cached game text changed pixels for \(face) at \(scale)x")
      }
    }
    try check(MacInterfaceRenderer.menuLines("First\n\n1. Builder → Basher", columns: 80)
      == ["FIRST", "", "1. BUILDER -> BASHER"], "Bitmap wrapping lost paragraphs or skill arrows")
    try check(MacInterfaceRenderer.menuLines("abcdefgh ij", columns: 3) == ["ABC", "DEF", "GH", "IJ"],
      "Bitmap wrapping dropped part of a long word")
    func hintText(in view: NSView) -> [HintBitmapText] {
      (view as? HintBitmapText).map { [$0] } ?? view.subviews.flatMap { hintText(in: $0) }
    }
    func verifyText(_ page: NSView, stage: LevelHintDeck.Stage, expectedBody: String? = nil) throws {
      page.layoutSubtreeIfNeeded()
      let labels = hintText(in: page)
      let expected = expectedBody ?? stage.body
      guard let body = labels.first(where: { $0.stringValue == expected }), let scroll = body.enclosingScrollView else {
        throw IntegrationFailure(message: "Hint prose does not use scrollable game text")
      }
      try check(body.frame.height >= body.requiredHeight(width: body.bounds.width), "Hint text is clipped")
      try check(body.accessibilityValue() as? String == expected, "Bitmap hints lost their accessible text")
      // AppKit rounds the clip origin to a backing pixel when the menu is scaled.
      let topOffset = scroll.contentView.convertToBacking(CGRect(x: 0, y: 0, width: 1,
        height: abs(scroll.contentView.bounds.minY))).height
      try check(topOffset <= 1, "New hint tier retained scroll position \(scroll.contentView.bounds.minY) for \(stage.title): \(stage.body.prefix(40))")
    }
    func button(_ title: String, in view: NSView) -> NSButton? {
      if let value = view as? NSButton, value.title == title { return value }
      return view.subviews.compactMap { button(title, in: $0) }.first
    }
    func capture(_ page: NSView, name: String) throws {
      page.layoutSubtreeIfNeeded()
      // A fresh bitmap also needs the unchanged parts of a previously drawn page.
      func redraw(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(redraw) }
      redraw(page)
      let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
      page.displayIgnoringOpacity(page.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
      let directory = URL(fileURLWithPath: ".build/hints")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
    }
    for mode in [ClassicDisplayMode.flat, .monitor] {
      LevelHintWindow.shared.clearSolution()
      settings.display = mode; phase = .playing; isPaused = false; applyDisplayMode()
      let before = current.currentTick, skills = current.skillAssignments
      showLevelHints()
      guard let page = LevelHintWindow.shared.page else { throw IntegrationFailure(message: "Hints did not open") }
      try check(isPaused && LevelHintWindow.shared.revealedTier == 0, "Hints failed to pause or started with spoilers")
      step(at: 100); step(at: 101)
      try check(current.currentTick == before && current.skillAssignments == skills, "Reading hints played the level")
      try verifyText(page, stage: level.deck.stages[0])
      try capture(page, name: "nudge-\(mode)")
      let next = button("Reveal the approach", in: page)!
      try check(next.keyEquivalent.isEmpty, "Return could accidentally reveal a spoiler")
      next.performClick(nil)
      try check(LevelHintWindow.shared.revealedTier == 1, "One click skipped a hint tier")
      try verifyText(page, stage: level.deck.stages[1])
      try capture(page, name: "approach-\(mode)")
      next.performClick(nil)
      try check(LevelHintWindow.shared.revealedTier == 2, "Opening moves were skipped")
      for _ in 0..<600 where !next.isEnabled { try await Task.sleep(nanoseconds: 50_000_000) }
      try check(next.isEnabled && next.title == "Show solution replay", "Verified solution was not offered after the final hint")
      let liveRun = arcadeRunID, liveOwner = arcadeProfileID, liveShared = arcadeHotSeatID
      let recordsEncoder = JSONEncoder(); recordsEncoder.outputFormatting = [.sortedKeys]
      let savedRecords = try recordsEncoder.encode(ArcadeStore.shared.records)
      let liveHash = ClassicDOSReplayRecorder.stateHash(of: (current as! ClassicSession).simulation)
      next.performClick(nil)
      guard let warning = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
        throw IntegrationFailure(message: "Missing spoiler confirmation")
      }
      try check(warning !== page && LevelHintWindow.shared.solutionWindow == nil, "Solution played without confirmation")
      try check(window.firstResponder === warning.controllerBackButton, "Spoiler confirmation did not focus Keep trying")
      let confirm = button("Show full solution", in: warning)!
      try check(confirm.keyEquivalent.isEmpty, "Return could reveal the solution")
      try capture(warning, name: "solution-confirm-\(mode)")
      let spoilerController = ControllerMenuNavigator()
      _ = spoilerController.handle(.assign, in: warning)
      try check(GameScreen.shared.controllerPage(in: window) === page, "Cancelling solution did not return to hints")
      next.performClick(nil)
      let accepted = GameScreen.shared.controllerPage(in: window)!
      button("Show full solution", in: accepted)!.performClick(nil)
      guard let ghost = LevelHintWindow.shared.solutionWindow else { throw IntegrationFailure(message: "Confirmed solution did not open") }
      ghost.stop()
      try check(ghost.playback.session !== current && isPaused, "Ghost used or resumed the live attempt")
      if let journey = LearningJourneyLibrary.journey {
        let entries = Array(journey.lessons.prefix(3).map(\.entry))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LevelPlaylistStore(file: directory.appendingPathComponent("playlists.json"))
        let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: "Journey migration", entries: entries)
        try store.add(playlist, select: false)
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
          pool: .init(id: LearningJourney.version, summary: "Journey migration"), entries: entries, currentIndex: 1)
        try store.startRun(run, hotSeatID: nil)
        try store.removeExcludedLearningLessons([entries[1].identity])
        try check(store.activeRun?.id == run.id && store.activeRun?.currentEntry.identity == entries[2].identity,
          "Withdrawing a current lesson lost run identity or failed to advance")
        let reloaded = try LevelPlaylistStore(file: store.file)
        try check(reloaded.activeRun == store.activeRun && reloaded.learningProgress == store.learningProgress,
          "Journey migration did not persist or invented progress")
        let shared = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
          pool: run.pool, entries: entries, currentIndex: 1)
        try reloaded.startRun(shared, hotSeatID: "test-shared-owner")
        try reloaded.removeExcludedLearningLessons([entries[0].identity, entries[1].identity])
        try check(reloaded.activeRun?.id == shared.id && reloaded.activeRunHotSeatID == "test-shared-owner"
          && reloaded.activeRun?.currentEntry.identity == entries[2].identity
          && reloaded.savedRuns.first?.run.id == run.id && reloaded.savedRuns.first?.hotSeatID == nil
          && reloaded.savedRuns.first?.run.currentEntry.identity == entries[2].identity,
          "Journey migration changed a saved or shared run owner or position")
      }
      let expected = ghost.playback.solution.replay.expected!
      button("Play", in: ghost.page)!.performClick(nil)
      func playTicks(_ count: Int) {
        let start = ProcessInfo.processInfo.systemUptime
        for index in 0...count {
          if ghost.playback.session.isComplete { break }
          ghost.advance(at: start + Double(index) / Double(ClassicDOSRules.ticksPerSecond))
        }
      }
      playTicks(min(338, expected.ticks))
      try capture(ghost.page, name: "solution-playing-\(mode)")
      button("Pause", in: ghost.page)!.performClick(nil)
      guard let replayViewport = ghost.page.enclosingScrollView,
        let replayNavigation = GameScreen.shared.controllerNavigationRoot(in: window) else {
        throw IntegrationFailure(message: "Replay lost its window viewport or fixed navigation")
      }
      try check(replayNavigation.bounds.size == window.contentView!.bounds.size
        && ghost.page.bounds.size == replayViewport.contentSize
        && ghost.page.bounds.width == window.contentView!.bounds.width
        && ghost.page.bounds.height > window.contentView!.bounds.height * 0.5,
        "Replay did not fill the viewport below fixed navigation")
      try check(ghost.field.frame.width == ghost.page.bounds.width && ghost.field.frame.height > ghost.page.bounds.height * 0.5,
        "Replay retained its small menu canvas")
      func choose(_ title: String, from control: String) throws {
        guard let opener = button(control, in: ghost.page) else {
          throw IntegrationFailure(message: "Missing replay control \(control)")
        }
        opener.performClick(nil)
        guard let menu = GameScreen.shared.controllerPage(in: window), menu !== ghost.page,
              let choice = button(title, in: menu) else {
          throw IntegrationFailure(message: "Missing replay choice \(title)")
        }
        choice.performClick(nil)
      }
      var currentSpeed = "1×"
      for target in [2.0, 3, 5, 10] {
        let label = "\(Int(target))×"
        try choose(label, from: currentSpeed)
        try check(ghost.speedControl.target == target, "Replay skipped a shared speed tier")
        currentSpeed = label
      }
      try choose("1×", from: currentSpeed)
      try check(ghost.speedControl.target == 1, "Replay speed did not return to normal")
      let baseZoom = ghost.field.viewport.zoom
      try choose("Zoom 1×", from: "Options")
      try check(ghost.field.viewport.zoom == baseZoom * 2, "Replay 2× zoom failed")
      try capture(ghost.page, name: "solution-zoom-\(mode)")
      try choose("Zoom 2×", from: "Options")
      try check(ghost.field.viewport.zoom == baseZoom * 4, "Replay 4× zoom failed")
      try choose("Zoom 4×", from: "Options")
      try choose("Goal", from: "Options")
      let freeX = ghost.field.viewport.scrollX
      button("Play", in: ghost.page)!.performClick(nil)
      playTicks(2)
      try check(ghost.field.viewport.scrollX == freeX, "Automatic tracking overrode the free camera")
      button("Pause", in: ghost.page)!.performClick(nil)
      try choose("Entrance", from: "Options")
      try choose("Next lemming", from: "Options")
      func replayTargets(_ view: NSView) throws {
        for child in view.subviews {
          if child.isHidden { continue }
          if let control = child as? NSButton {
            let rect = control.convert(control.bounds, to: ghost.page)
            try check(ghost.page.bounds.contains(rect), "Replay button outside page: \(control.title)")
            let hit = ghost.page.hitTest(CGPoint(x: rect.midX, y: rect.midY))
            try check(hit === control || hit?.isDescendant(of: control) == true, "Replay button target blocked: \(control.title)")
          } else { try replayTargets(child) }
        }
      }
      try replayTargets(ghost.page)
      func replayKey(_ character: String, code: UInt16, flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .keyDown) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
          characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)!
      }
      try check(ghost.handleKey(replayKey("z", code: 6)), "Replay did not own Z")
      try check(ghost.field.viewport.zoom == baseZoom * 2, "Replay Z did not zoom")
      _ = ghost.handleKey(replayKey("z", code: 6))
      ghost.speedControl.press(.shift, at: ProcessInfo.processInfo.systemUptime)
      _ = ghost.handleKey(replayKey("z", code: 6, flags: .shift))
      try check(ghost.field.viewport.zoom == baseZoom * 4 && !ghost.speedControl.state.isHeld,
        "Superzoom retained a temporary speed boost")
      _ = ghost.handleKey(replayKey("z", code: 6, flags: .shift))
      try check(ghost.handleKey(replayKey("f", code: 3)), "Replay did not own F")
      _ = ghost.handleKey(replayKey("f", code: 3, type: .keyUp))
      try check(ghost.speedControl.target > 1, "Replay F did not use shared speed control")
      ghost.speedControl.reset()
      _ = ghost.handleKey(replayKey("h", code: 4))
      button("Options", in: ghost.page)!.performClick(nil)
      let options = GameScreen.shared.controllerPage(in: window)!
      try check(button("Turn on auto-follow", in: options) != nil, "Replay H did not cancel automatic tracking")
      GameScreen.shared.dismiss(options)
      try check(!ghost.handleKey(replayKey("h", code: 4, flags: .command)), "Replay swallowed an app shortcut")
      let fullFrame = ghost.page.frame
      ghost.page.frame.size = CGSize(width: 800, height: 600)
      ghost.page.needsLayout = true; ghost.page.layoutSubtreeIfNeeded()
      try replayTargets(ghost.page)
      try capture(ghost.page, name: "solution-small-\(mode)")
      ghost.page.frame = fullFrame; ghost.page.needsLayout = true; ghost.page.layoutSubtreeIfNeeded()
      try choose("Back 1s", from: "Options")
      try check(ghost.field.session === ghost.playback.session,
        "Seeking solution replay left the canvas on a stale session")
      let stoppedTick = ghost.playback.session.currentTick
      ghost.advance()
      try check(ghost.playback.session.currentTick == stoppedTick, "Ghost pause did not stop playback")
      button("Play", in: ghost.page)!.performClick(nil)
      playTicks(expected.ticks)
      try check(ghost.playback.session.isComplete && ghost.playback.session.simulation.didWin,
        "Ghost did not complete its winning solution")
      try check(ClassicDOSReplayRecorder.stateHash(of: ghost.playback.session.simulation) == expected.stateHash,
        "Animated solution diverged from strict replay validation")
      try capture(ghost.page, name: "solution-complete-\(mode)")
      try check(ClassicDOSReplayRecorder.stateHash(of: (current as! ClassicSession).simulation) == liveHash,
        "Ghost changed the live terrain, skills or lemmings")
      try check(arcadeRunID == liveRun && arcadeProfileID == liveOwner && arcadeHotSeatID == liveShared
        && (try recordsEncoder.encode(ArcadeStore.shared.records)) == savedRecords,
        "Ghost changed run ownership, saved records or shared progress")
      ghost.page.cancelOperation(nil)
      try check(isPaused && !GameScreen.shared.isPresented && LevelHintWindow.shared.page == nil,
        "Solution did not return directly to the paused game")
      isPaused = true; showLevelHints()
      try check(LevelHintWindow.shared.revealedTier == 0, "Reopening exposed previously revealed spoilers")
      GameScreen.shared.dismissAll()
      try check(isPaused, "Reading hints unpaused a game that was already paused")
    }
    loadLevel(at: 0)
    let fresh = (session as! ClassicSession).initialSimulation
    guard let proof = VerifiedSolution.load(initial: fresh, from: Bundle.main.resourceURL) else {
      throw IntegrationFailure(message: "Missing Fun 1 solution")
    }
    let shifted = ClassicDOSReplay(rank: proof.replay.rank, number: proof.replay.number,
      title: proof.replay.title, initialStateHash: proof.replay.initialStateHash,
      initialLevelFingerprint: proof.replay.initialLevelFingerprint,
      events: [.init(tick: 0, action: .releaseRate(50), afterTick: true)] + proof.replay.events.map {
        .init(tick: $0.tick, action: $0.action, afterTick: true)
      })
    let liveOutcome = try ClassicDOSReplayPlayer.run(shifted, simulation: fresh, verify: false)
    let liveReplay = ClassicDOSReplay(rank: shifted.rank, number: shifted.number, title: shifted.title,
      initialStateHash: shifted.initialStateHash,
      initialLevelFingerprint: shifted.initialLevelFingerprint,
      events: shifted.events, expected: liveOutcome)
    guard let liveProof = VerifiedSolution.validate(liveReplay, initial: fresh) else {
      throw IntegrationFailure(message: "Valid after-tick solution was rejected")
    }
    let livePlayback = SolutionPlayback(liveProof, width: 1600, height: 160)
    for _ in 0..<liveOutcome.ticks { livePlayback.tick() }
    try check(ClassicDOSReplayRecorder.stateHash(of: livePlayback.session.simulation) == liveOutcome.stateHash,
      "Animated after-tick input timing differs from the strict replay player")
    let seekStart = min(120, liveOutcome.ticks)
    let seekDistance = min(ClassicDOSRules.ticksPerSecond, seekStart)
    let seekPlayback = SolutionPlayback(liveProof, width: 1600, height: 160)
    for _ in 0..<seekStart { seekPlayback.tick() }
    seekPlayback.seek(by: -seekDistance)
    let rewoundPlayback = SolutionPlayback(liveProof, width: 1600, height: 160)
    for _ in 0..<(seekStart - seekDistance) { rewoundPlayback.tick() }
    try check(ClassicDOSReplayRecorder.stateHash(of: seekPlayback.session.simulation)
      == ClassicDOSReplayRecorder.stateHash(of: rewoundPlayback.session.simulation),
      "Solution replay backward seek diverged from deterministic playback")
    seekPlayback.seek(by: seekDistance)
    let restoredPlayback = SolutionPlayback(liveProof, width: 1600, height: 160)
    for _ in 0..<seekStart { restoredPlayback.tick() }
    try check(ClassicDOSReplayRecorder.stateHash(of: seekPlayback.session.simulation)
      == ClassicDOSReplayRecorder.stateHash(of: restoredPlayback.session.simulation),
      "Solution replay forward seek did not restore deterministic playback")
    let routeDirectory = URL(fileURLWithPath: ".build/hints/recorded-routes")
    try? FileManager.default.removeItem(at: routeDirectory)
    let recordedURL = try ClassicRouteRecorder.save(liveReplay, initial: fresh,
      conditions: arcadeLevel?.conditions, folder: routeDirectory)
    let recorded = try JSONDecoder().decode(ClassicDOSReplay.self, from: Data(contentsOf: recordedURL))
    try check(recorded == liveReplay && recorded.events.allSatisfy { $0.afterTick == true },
      "Player route changed its inputs or timing on disk")
    try check(try ClassicRouteRecorder.save(liveReplay, initial: fresh,
      conditions: arcadeLevel?.conditions, folder: routeDirectory) == recordedURL,
      "Repeated player route created a duplicate")
    let invalidRoute = ClassicDOSReplay(rank: liveReplay.rank, number: liveReplay.number,
      title: liveReplay.title, initialStateHash: liveReplay.initialStateHash,
      initialLevelFingerprint: liveReplay.initialLevelFingerprint, events: [], expected: liveReplay.expected)
    do {
      _ = try ClassicRouteRecorder.save(invalidRoute, initial: fresh, conditions: nil, folder: routeDirectory)
      throw IntegrationFailure(message: "Invalid played route was preserved as a win")
    } catch is RunRecoveryError {}
    print("PASS completed player route persistence, exact live timing, deduplication and rejection of invalid wins")
    var changed = fresh; _ = changed.tick()
    try check(VerifiedSolution.validate(proof.replay, initial: changed) == nil,
      "Changed initial state accepted a solution")
    let incomplete = ClassicDOSReplay(rank: shifted.rank, number: shifted.number, title: shifted.title,
      initialStateHash: shifted.initialStateHash,
      initialLevelFingerprint: shifted.initialLevelFingerprint, events: shifted.events)
    try check(VerifiedSolution.validate(incomplete, initial: fresh) == nil,
      "Solution without a verified outcome was accepted")
    let broken = ClassicDOSReplay(rank: shifted.rank, number: shifted.number, title: shifted.title,
      initialStateHash: shifted.initialStateHash,
      initialLevelFingerprint: shifted.initialLevelFingerprint, events: [], expected: liveOutcome)
    try check(VerifiedSolution.validate(broken, initial: fresh) == nil,
      "Broken solution was accepted")
    let hintCampaigns: [(ClassicTitle, Int)] = [(.ohNoMoreLemmings, 0), (.xmasLemmings1991, 0),
      (.xmasLemmings1992, 0), (.holidayLemmings1993, 0), (.holidayLemmings1993, 18), (.holidayLemmings1994, 0),
      (.ohYesMoreLemmings, 0), (.ohYesMoreLemmings, 17), (.ohYesMoreLemmings, 20), (.ohYesMoreLemmings, 30)]
    for (title, levelIndex) in hintCampaigns {
      guard let index = dataSets.firstIndex(where: { $0.set.title == title }) else {
        throw IntegrationFailure(message: "Missing hint campaign \(title)")
      }
      gamePicker.selectItem(at: index); selectDataSet(); loadLevel(at: levelIndex)
      guard let fingerprint = arcadeLevel?.conditions?.levelFingerprint,
            let checked = catalogue.level(for: fingerprint, engine: engine) else {
        throw IntegrationFailure(message: "Live campaign did not find checked hints: \(title)")
      }
      phase = .playing; isPaused = false
      let tick = session!.currentTick
      showLevelHints()
      guard let page = LevelHintWindow.shared.page else { throw IntegrationFailure(message: "Campaign hints did not open") }
      try check(isPaused && LevelHintWindow.shared.revealedTier == 0, "Campaign hints skipped the paused nudge")
      try verifyText(page, stage: checked.deck.stages[0])
      button("Reveal the approach", in: page)!.performClick(nil)
      let final = checked.deck.stages[2]
      button(final.isFullSolution ? "Show full solution" : "Reveal opening moves", in: page)!.performClick(nil)
      try verifyText(page, stage: checked.deck.stages[2])
      if title == .holidayLemmings1993 && levelIndex == 18 {
        guard final.isFullSolution, let hintMap, let map = GameHintMapArt.image(hintMap, stage: final) else {
          throw IntegrationFailure(message: "Missing marked solution for Blizzard 3")
        }
        var card = MobileCareerArt.recordHintPage(level: checked.title, deck: checked.deck, stage: 2,
          solution: true, playable: true, preview: true)
        card.previewFitsImage = true
        for size in [CGSize(width: 320, height: 640), .init(width: 844, height: 390), .init(width: 834, height: 720), .init(width: 1920, height: 1080)] {
          let television = size.width == 1920
          let scale = television ? 2.0 : 1.0
          let layout = GameFrontEnd.layout(card, width: size.width / scale, minimumHeight: size.height / scale)
          try check(layout.board.contains(layout.preview) && card.previewAction == nil, "The hint map must be visible and passive")
          for target in layout.targets {
            try check(!layout.preview.intersects(target.frame)
              && layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id,
              "A marked hint preview changed an action target")
          }
          let pixels = CGSize(width: size.width, height: ceil(layout.size.height * scale))
          guard let image = ReplayFrameCapture.image(size: pixels, draw: {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.scaleBy(x: scale, y: scale)
            GameFrontEnd.draw(card, layout: layout, typography: GameMenuTypography(interface: renderer.interface),
              preview: map, highlighted: "recordPlay", fullButtonFocus: television, in: context)
          }) else { throw IntegrationFailure(message: "Missing marked hint render") }
          let path = URL(fileURLWithPath: ".build/hints/blizzard-03-\(Int(size.width)).png")
          guard let destination = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil) else {
            throw IntegrationFailure(message: "Missing marked hint render destination")
          }
          CGImageDestinationAddImage(destination, image, nil)
          try check(CGImageDestinationFinalize(destination), "Cannot save marked hint render")
        }
      }
      try await Task.sleep(nanoseconds: 200_000_000)
      try capture(page, name: "family-\(title.rawValue)-\(levelIndex)")
      try check(session!.currentTick == tick, "Reading campaign hints advanced the run")
      page.cancelOperation(nil)
      try check(isPaused, "Closing campaign hints resumed play without Resume")
    }
    // Exercise every shipped page plus an oversized imported-level coaching page.
    let longDeck = LevelHintDeck(title: "Long coaching", checked: false, stages: [
      .init(title: "A gentle nudge", body: String(repeating: "Keep a worker safe.\n", count: 100)),
      .init(title: "Make a small plan", body: "Check the exit."),
      .init(title: "Try one idea", body: "Try one skill.")])
    for deck in catalogue.levels.map(\.deck) + [longDeck] {
      LevelHintWindow.shared.show(deck, owner: window)
      let page = LevelHintWindow.shared.page!
      for tier in deck.stages.indices {
        try verifyText(page, stage: deck.stages[tier], expectedBody: deck.presentation(at: tier).body)
        try check(page.accessibilityLabel() == deck.evidenceTitle, "Hint header hid its evidence")
        if deck.title == longDeck.title && tier == 0 {
          try capture(page, name: "general-coaching")
          let body = hintText(in: page).first { $0.stringValue == deck.presentation(at: tier).body }!
          let scroll = body.enclosingScrollView!
          try check(body.frame.height > scroll.contentSize.height, "Long hints did not enable scrolling")
          let end = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 119)!
          window.firstResponder?.keyDown(with: end)
          try check(scroll.contentView.bounds.minY > 0, "Keyboard could not scroll the hint text")
        }
        if tier + 1 < deck.stages.count {
          let title: InterfaceMessage = deck.stages[tier + 1].isFullSolution ? "Show full solution"
            : tier == 1 ? (deck.checked ? "Reveal opening moves" : "Show practice tips")
            : (deck.checked ? "Reveal the approach" : "Make a small plan")
          guard let next = button(L10n.text(title), in: page), next.isEnabled else {
            throw IntegrationFailure(message: "Cannot select ‘\(title)’ for \(deck.title) at stage \(tier + 1)")
          }
          next.performClick(nil)
        }
      }
      GameScreen.shared.dismissAll()
    }
    let host = SpeedTestWindow(contentRect: window.frame, styleMask: [], backing: .buffered, defer: false)
    let keyboard = GameplayKeyboard(window: host)
    keyboard.active = { true }
    var opened = 0; keyboard.hints = { opened += 1 }
    for repeated in [false, true] {
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
        windowNumber: host.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: repeated, keyCode: 122)!
      try check(keyboard.handle(event) == nil, "F1 leaked into gameplay")
    }
    try check(opened == 1, "Holding F1 opened hints repeatedly")
    for modern in [false, true] {
      keyboard.modern = { modern }
      for repeated in [false, true] {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 2,
          windowNumber: host.windowNumber, context: nil, characters: "/", charactersIgnoringModifiers: "/",
          isARepeat: repeated, keyCode: 44)!
        try check(keyboard.handle(event) == nil, "Slash leaked into gameplay")
      }
    }
    try check(opened == 3, "Slash did not open hints once in each control mode")
    let hintSkills = SkillShortcuts(names: ["Hopper", "Hiker", "Shimmier"])
    try check(hintSkills.index(for: "h", current: 0) == nil && !hintSkills.letters.contains("h"),
      "A skill claimed H from the camera")
    try testTimelinePanelControls()

    let fallback = LevelHintDeck.practice(title: "Fan level", skills: ["Builder"])
    try check(!fallback.checked && fallback.stages.allSatisfy { $0.moves.isEmpty }, "General coaching claimed a solved route")
    let coachingDecks: [(String, LevelHintDeck)] = [
      ("classic", fallback),
      ("lemmings2", .practice(title: "Lemmings 2", skills: ["Hopper", "Fencer"])),
      ("lemmings3", .practice(title: "Lemmings 3", skills: [], chronicles: true))]
    let typography = GameMenuTypography(interface: renderer.interface)
    let output = URL(fileURLWithPath: ".build/hints")
    for (engine, deck) in coachingDecks {
      LevelHintWindow.shared.show(deck, owner: window)
      let native = LevelHintWindow.shared.page!
      try check(native.accessibilityLabel() == "General coaching", "\(engine) coaching has a misleading header")
      try verifyText(native, stage: deck.stages[0], expectedBody: deck.presentation(at: 0).body)
      try capture(native, name: "general-\(engine)-native")
      GameScreen.shared.dismissAll()
      for width: CGFloat in [320, 390, 834, 1920] {
        for tier in deck.stages.indices {
          let page = MobileCareerArt.recordHintPage(level: deck.title, deck: deck, stage: tier,
            solution: false, playable: false, preview: false)
          try check(page.title == "General coaching" && page.details.contains("No level-specific hints available."),
            "\(engine) shared coaching hid its availability")
          try check(!page.footer.contains { $0.id == "recordSolution" }, "\(engine) coaching invented a solution")
          let layout = GameFrontEnd.layout(page, width: width, minimumHeight: width == 1920 ? 1080 : 720)
          for target in layout.targets {
            try check(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id,
              "Coaching input misses its visible target")
          }
          for (index, frame) in layout.details.enumerated() {
            try check(layout.board.contains(frame) && frame.height >= GameTextLayout.height(page.details[index], width: frame.width),
              "Coaching text is clipped")
          }
          guard let context = CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
            bitsPerComponent: 8, bytesPerRow: Int(layout.size.width) * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw IntegrationFailure(message: "Missing shared hint renderer") }
          context.translateBy(x: 0, y: layout.size.height); context.scaleBy(x: 1, y: -1)
          GameFrontEnd.draw(page, layout: layout, typography: typography, highlighted: "recordHintBack", in: context)
          let file = output.appendingPathComponent("general-\(engine)-\(Int(width))-\(tier).png")
          guard let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil),
            let image = context.makeImage() else { throw IntegrationFailure(message: "Missing shared hint capture") }
          CGImageDestinationAddImage(destination, image, nil)
          try check(CGImageDestinationFinalize(destination), "Cannot save shared hint capture")
        }
      }
    }
    print("PASS checked hints, confirmed winning ghosts, exact before/after-tick playback, unchanged live runs, flat/CRT and fallback coaching")
  }

  fileprivate func testVariableSpeedInput() throws {
    GameScreen.shared.dismissAll()
    let host = SpeedTestWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: host.contentView!.bounds)
    let controller = GameSpeedControl(), keyboard = GameplayKeyboard(window: host)
    var musicCents = 0.0
    controller.onMusicPitchChange = { musicCents = $0 }
    keyboard.speedControl = controller; keyboard.active = { true }
    func key(_ type: NSEvent.EventType, _ time: Double, text: String = "f", code: UInt16 = 3, repeatKey: Bool = false, flags: NSEvent.ModifierFlags = [], in window: NSWindow? = nil) -> NSEvent {
      NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: time,
        windowNumber: (window ?? host).windowNumber, context: nil, characters: text,
        charactersIgnoringModifiers: text.lowercased(), isARepeat: repeatKey, keyCode: code)!
    }
    try check(keyboard.handle(key(.keyDown, 10)) == nil, "F leaked to the skill or window handler")
    _ = keyboard.handle(key(.keyUp, 10.1))
    try check(controller.target == 2, "Tap F did not select 2x")
    _ = keyboard.handle(key(.flagsChanged, 11, text: "", code: 56, flags: .shift))
    for time in [11.3, 11.8, 12.3, 12.8, 13.1] { controller.update(at: time, active: true) }
    _ = keyboard.handle(key(.keyDown, 13.2, repeatKey: true))
    try check(controller.target == 10, "Shift did not boost or an F repeat changed speed")
    try check(abs(musicCents - 1200 * log2(GameplayMusicPitch.ratio(for: 10))) < 0.001,
      "Held speed did not reach the music pitch target")
    _ = keyboard.handle(key(.flagsChanged, 13.3, text: "", code: 56))
    try check(controller.multiplier == 2, "Shift release did not immediately restore cruise")
    var precisionActions: [PrecisionZoomKind] = []
    keyboard.precisionZoom = { kind in
      precisionActions.append(kind)
      controller.bulletTimeActive = kind == .superzoom && !controller.bulletTimeActive
    }
    try check(keyboard.handle(key(.keyDown, 13.4, text: "z", code: 6)) == nil,
      "Z leaked to the old rewind handler")
    _ = keyboard.handle(key(.keyDown, 13.45, text: "z", code: 6, repeatKey: true))
    try check(precisionActions == [.zoom], "Z did not select Zoom once")
    _ = keyboard.handle(key(.flagsChanged, 13.5, text: "", code: 56, flags: .shift))
    _ = keyboard.handle(key(.keyDown, 13.6, text: "Z", code: 6, flags: .shift))
    try check(precisionActions == [.zoom, .superzoom] && controller.multiplier == 0.5
      && !controller.isFast && controller.panelLabel == "0.5×", "Shift-Z did not enter bullet-time")
    _ = keyboard.handle(key(.keyDown, 13.7, text: "Z", code: 6, flags: .shift))
    try check(controller.multiplier == 2, "Switching off Superzoom did not restore cruise speed")
    _ = keyboard.handle(key(.flagsChanged, 13.8, text: "", code: 56))
    _ = keyboard.handle(key(.keyDown, 14)); _ = keyboard.handle(key(.keyUp, 14.1))
    _ = keyboard.handle(key(.keyDown, 14.2)); _ = keyboard.handle(key(.keyUp, 14.25))
    try check(!controller.isFast, "Rapid F restarted a stopped game")
    var rateSteps: [Int] = [], rateLimits: [Int] = [], nukes = 0
    keyboard.rate = { rateSteps.append($0) }
    keyboard.rateLimit = { rateLimits.append($0) }
    keyboard.nukeToggle = { nukes += 1 }
    let interval = NSEvent.doubleClickInterval
    _ = keyboard.handle(key(.keyDown, 20, text: "=", code: 24))
    _ = keyboard.handle(key(.keyDown, 20 + interval / 2, text: "=", code: 24))
    try check(rateSteps == [1] && rateLimits == [1], "Double-tap = did not set the maximum release rate")
    _ = keyboard.handle(key(.keyDown, 21, text: "-", code: 27))
    _ = keyboard.handle(key(.keyDown, 21.05, text: "-", code: 27, repeatKey: true))
    _ = keyboard.handle(key(.keyDown, 21.1, text: "-", code: 27, repeatKey: true))
    try check(rateSteps == [1, -1, -1, -1] && rateLimits == [1], "Holding - did not step the release rate one at a time")
    _ = keyboard.handle(key(.keyDown, 22, text: "-", code: 27))
    _ = keyboard.handle(key(.keyDown, 22 + interval * 2, text: "-", code: 27))
    try check(rateLimits == [1], "A slow second - press set the minimum release rate")
    _ = keyboard.handle(key(.keyDown, 30, text: "-", code: 27))
    _ = keyboard.handle(key(.keyDown, 30 + interval / 2, text: "-", code: 27))
    try check(rateLimits == [1, -1], "Double-tap - did not set the minimum release rate")
    try check(keyboard.handle(key(.keyDown, 31, text: "n", code: 45)) == nil, "N leaked past the nuke toggle")
    _ = keyboard.handle(key(.keyDown, 31.05, text: "n", code: 45, repeatKey: true))
    try check(nukes == 1, "N did not toggle the nuke exactly once per press")
    keyboard.rate = nil; keyboard.rateLimit = nil; keyboard.nukeToggle = nil
    _ = keyboard.handle(key(.keyDown, 15, text: "}", code: 30, flags: .shift))
    try check(controller.target == 2 && controller.state.cruise == 2, "Shift+] did not apply the selected tier")
    _ = keyboard.handle(key(.keyDown, 16, text: "|", code: 42, flags: .shift))
    try check(!controller.isFast, "Shift+backslash did not reset")
    controller.update(at: 16, active: true); controller.update(at: 16.13, active: true)
    try check(musicCents == 0, "Reset left the music pitch raised")
    controller.tap(at: 17)
    var escaped = false; keyboard.escape = { escaped = true }; keyboard.mainMenu = {}
    _ = keyboard.handle(key(.keyDown, 18, text: "\u{1b}", code: 53))
    try check(!controller.isFast && escaped, "Escape failed to stop speed and open the pause menu in one press")
    _ = keyboard.handle(key(.keyDown, 19, text: "\u{1b}", code: 53))
    try check(escaped, "Escape at 1x failed to open the pause menu")
    escaped = false
    _ = keyboard.handle(key(.flagsChanged, 19.1, text: "", code: 56, flags: .shift))
    controller.update(at: 19.5, active: true)
    _ = keyboard.handle(key(.keyDown, 19.6, text: "\u{1b}", code: 53, flags: .shift))
    _ = keyboard.handle(key(.flagsChanged, 19.7, text: "", code: 56))
    try check(controller.multiplier == 1 && escaped, "Escape while holding Shift missed the pause menu or restarted speed")
    let attached = SpeedTestWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: false)
    keyboard.bind(to: attached)
    try check(keyboard.handle(key(.keyDown, 20)) != nil, "The detached window retained speed control")
    _ = keyboard.handle(key(.keyDown, 21, in: attached)); _ = keyboard.handle(key(.keyUp, 21.1, in: attached))
    try check(controller.target == 2, "Speed keys failed after attaching to the shared game window")
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: attached)
    try check(!controller.isFast, "Focus loss left the game accelerated")
    keyboard.modern = { false }; controller.variableEnabled = false
    _ = keyboard.handle(key(.keyDown, 22, in: attached)); _ = keyboard.handle(key(.keyUp, 22.1, in: attached))
    try check(controller.multiplier == 3, "OG mode did not retain the fixed speed")
    controller.variableEnabled = true; controller.newLevel()
    let speedPanel = PanelView(frame: CGRect(x: 0, y: 0, width: 640, height: 80))
    host.contentView = speedPanel
    speedPanel.onSpeedPress = { controller.pointerDown(at: $0, clickCount: $1) }
    speedPanel.onSpeedRelease = { controller.release(.mouse, at: $0) }
    speedPanel.onSpeedStep = { controller.step($0, at: $1) }
    speedPanel.cacheDisplay(in: speedPanel.bounds, to: speedPanel.bitmapImageRepForCachingDisplay(in: speedPanel.bounds)!)
    let rect = speedPanel.speedControlBounds
    try check(rect.width > 0, "Speed control has no mouse target")
    func mouse(_ type: NSEvent.EventType, _ time: Double, fraction: Double = 0.5, clicks: Int = 1) {
      let point = speedPanel.convert(CGPoint(x: rect.minX + rect.width * fraction, y: rect.midY), to: nil)
      let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time,
        windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
      if type == .leftMouseDown { speedPanel.mouseDown(with: event) } else { speedPanel.mouseUp(with: event) }
    }
    mouse(.leftMouseDown, 30); mouse(.leftMouseUp, 30.05)
    try check(controller.target == 2, "Mouse tap did not engage immediately")
    mouse(.leftMouseDown, 30.1, fraction: 0.1); mouse(.leftMouseUp, 30.15)
    try check(controller.target == 1, "Left arrow must step from 2× to 1×")
    mouse(.leftMouseDown, 30.2); mouse(.leftMouseUp, 30.25)
    try check(controller.target == 2, "Middle must restore 2× after stepping down to 1×")
    mouse(.leftMouseDown, 31, fraction: 0.9); mouse(.leftMouseUp, 31.05)
    try check(controller.target == 3, "Mouse arrow did not increase speed")
    mouse(.leftMouseDown, 32); mouse(.leftMouseUp, 32.05)
    mouse(.leftMouseDown, 32.1, clicks: 2); mouse(.leftMouseUp, 32.15, clicks: 2)
    try check(controller.target == 3, "Each middle click must toggle, including a double-click")
    mouse(.leftMouseDown, 32.2, clicks: 3); mouse(.leftMouseUp, 32.25, clicks: 3)
    try check(controller.target == 1, "Third middle click did not toggle off")
    mouse(.leftMouseDown, 33); mouse(.leftMouseUp, 33.05)
    try check(controller.target == 3, "Mouse toggle lost the chosen tier")
    mouse(.leftMouseDown, 34); controller.update(at: 36, active: true)
    try check(controller.target == 10, "Mouse hold did not boost")
    mouse(.leftMouseUp, 36.1)
    try check(controller.multiplier == 3, "Mouse release did not restore cruise immediately")
    mouse(.leftMouseDown, 37); controller.update(at: 39, active: true); controller.reset(at: 39.1)
    mouse(.leftMouseUp, 39.2)
    try check(controller.multiplier == 1, "Mouse release undid an emergency exit")
    mouse(.leftMouseDown, 40); mouse(.leftMouseUp, 40.05)
    mouse(.leftMouseDown, 40.1, clicks: 2); mouse(.leftMouseUp, 40.15, clicks: 2)
    try check(controller.multiplier == 1, "Second mouse press did not stop fast-forward")
    mouse(.leftMouseDown, 40.2, clicks: 3)
    controller.update(at: 42.1, active: true)
    try check(controller.target == 10, "Holding the second mouse press could not ramp to 10x")
    mouse(.leftMouseUp, 42.2, clicks: 2)
    try check(controller.multiplier == 1, "Second-click hold did not restore normal speed")
    controller.newLevel()
    mouse(.leftMouseDown, 50, fraction: 0.9); mouse(.leftMouseUp, 50.05)
    controller.update(at: 50.4, active: true)
    try check(controller.multiplier == 2, "Mouse speed choice from 1x did not affect the clock")
    mouse(.leftMouseDown, 51, fraction: 0.1); mouse(.leftMouseUp, 51.05)
    try check(controller.multiplier == 1, "Mouse decrease did not apply immediately")
    keyboard.bind(to: host)
    for initialSpeed in [1.0, 3.0] {
      controller.newLevel()
      if initialSpeed > 1 { controller.step(1, at: 98); controller.step(1, at: 99); controller.update(at: 99.5, active: true) }
      _ = keyboard.handle(key(.keyDown, 100))
      try check(controller.target == initialSpeed, "F press toggled before distinguishing a hold")
      for (time, tier) in [(100.26, initialSpeed == 1 ? 2.0 : 5.0),
                           (100.77, initialSpeed == 1 ? 3.0 : 10.0),
                           (101.27, initialSpeed == 1 ? 5.0 : 10.0), (101.77, 10.0), (105, 10.0)] {
        _ = keyboard.handle(key(.keyDown, time, repeatKey: true))
        controller.update(at: time, active: true)
        try check(controller.target == tier, "Held F did not ramp through the same tiers as the mouse and RT")
      }
      _ = keyboard.handle(key(.keyUp, 105.1))
      try check(controller.multiplier == 10 && controller.state.cruise == 10, "F release did not retain the reached speed")
    }
    controller.newLevel()
    _ = keyboard.handle(key(.keyDown, 110)); controller.update(at: 112, active: true)
    _ = keyboard.handle(key(.keyDown, 112.1, text: "\u{1b}", code: 53))
    _ = keyboard.handle(key(.keyUp, 112.2))
    try check(controller.multiplier == 1, "F release restarted speed after Escape")
    try check(keyboard.commandRows.contains { $0.keys == "Hold F" }, "Keyboard help omitted the F hold")
    controller.newLevel(); controller.ridiculousEnabled = true
    for index in 0..<5 { controller.step(1, at: 120 + Double(index)) }
    controller.update(at: 126, active: true)
    speedPanel.speedLabel = controller.panelLabel
    speedPanel.isFastForward = true
    speedPanel.variableSpeedEnabled = true
    speedPanel.needsDisplay = true
    let speedBitmap = speedPanel.bitmapImageRepForCachingDisplay(in: speedPanel.bounds)!
    speedPanel.cacheDisplay(in: speedPanel.bounds, to: speedBitmap)
    try check(controller.multiplier == 25 && speedPanel.speedLabel == "25×", "Shared controls did not display 25×")
    let output = URL(fileURLWithPath: ".build/ridiculous-speed-renders")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try speedBitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("speed-25x.png"))
    controller.ridiculousEnabled = false
    try check(controller.multiplier == 10, "Disabling ridiculous speed did not limit the live controller")

    if window == nil { buildInterface() }
    GameScreen.shared.gameWindow = window
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    defer { GameScreen.shared.dismissAll() }
    preferences.show()
    let root = window.contentView!
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    guard let ridiculous = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Ridiculous speed (25×)" }),
          let variable = descendants(root).compactMap({ $0 as? NSButton }).first(where: { $0.title.hasPrefix("Variable speed:") }) else {
      throw IntegrationFailure(message: "Speed settings are missing")
    }
    try check(ridiculous.state == .off && ridiculous.isEnabled, "Ridiculous speed must default off")
    for (name, enabled) in [("off", false), ("on", true), ("unavailable", true)] {
      if name == "on" { ridiculous.performClick(nil) }
      if name == "unavailable" { variable.performClick(nil) }
      root.layoutSubtreeIfNeeded(); ridiculous.scrollToVisible(ridiculous.bounds); root.layoutSubtreeIfNeeded()
      let point = ridiculous.convert(CGPoint(x: ridiculous.bounds.midX, y: ridiculous.bounds.midY), to: root)
      try check(root.hitTest(point) === ridiculous, "Ridiculous speed target is obscured")
      let backingScale = max(1, window.backingScaleFactor)
      try check(ceil(ridiculous.bounds.width * backingScale) >= ceil(ridiculous.intrinsicContentSize.width * backingScale)
        && ceil(ridiculous.bounds.height * backingScale) >= ceil(28 * backingScale),
        "Ridiculous speed caption or input target is clipped in rendered pixels")
      try check(preferences.current.ridiculousSpeedEnabled == enabled && ridiculous.isEnabled == (name != "unavailable"),
        "Ridiculous speed setting did not preserve its state")
      let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
      root.cacheDisplay(in: root.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("settings-" + name + ".png"))
    }
    print("PASS optional 25× setting: off/on/unavailable renders, input target and live speed label")
    print("PASS native mouse toggle, arrows, complete double-click sequence, hold and emergency release")
    print("PASS real key events: tap/hold/release, repeats, rapid exits, shortcut routing, window attachment and OG mode")
  }

  fileprivate func testShortGames() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    settings.music = .silent; loadContent()
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "Short games catalogue did not load")
    }
    rebuildLevelCatalogue(discovery)
    for level in discovery.lemmings2 where !level.isAvailable {
      let identity = LevelCatalogueIdentity(engine: .lemmings2, packID: "tribes-\(level.selection.tribe)",
        levelID: "\(level.selection.level):\(level.levelID)")
      try check(levelCatalogue.resolve(identity)?.availability == .locked,
        "Present Tribes campaign data was labelled unavailable instead of locked")
    }
    for level in discovery.lemmings3 where !level.isAvailable {
      let identity = LevelCatalogueIdentity(engine: .lemmings3, packID: "chronicles-\(level.selection.tribe.rawValue)",
        levelID: "\(level.selection.level):\(level.levelID)")
      try check(levelCatalogue.resolve(identity)?.availability == .unavailable,
        "Unsupported Chronicles data was labelled locked instead of unavailable")
    }
    for sequence in ShortPlayCatalogue.sequences where sequence.supportsCarriedSequence {
      guard let entries = shortGameEntries(sequence) else {
        throw IntegrationFailure(message: sequence.title + " did not resolve its exact opening data")
      }
      let playlist = try LevelPlaylist(name: sequence.title, entries: entries)
      let run = try sequence.run(playlist: playlist)
      try check(entries.allSatisfy { sequenceEntryCanStart($0, run: run) },
        sequence.title + " did not pass exact opening preflight")
    }
    let store = try playlistStore(), arcade = ArcadeStore.shared
    let records = arcade.records, owner = arcade.playingProfileID, seat = arcade.hotSeatID
    let roster = arcade.sessionProfiles, run = store.activeRun, progress = store.learningProgress
    let lists = store.playlists, carries = store.activeRunL2Progress
    func campaignDefaults() -> NSDictionary {
      UserDefaults.standard.dictionaryRepresentation().filter {
        $0.key.contains("Campaign") || $0.key.contains("ClassicGameProgress") || $0.key.contains("nativeL3")
      } as NSDictionary
    }
    let campaigns = campaignDefaults()
    let previousSize = window.contentLayoutRect.size
    defer { GameScreen.shared.dismissAll(); window.setContentSize(previousSize) }
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    let output = URL(fileURLWithPath: ".build/short-games-renders")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for width in [900, 1600] {
      window.setContentSize(CGSize(width: width, height: width == 900 ? 620 : 1000))
      presentShortGames()
      guard let page = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
            let carousel = descendants(page).compactMap({ $0 as? LevelCoverFlowView }).first,
            let play = descendants(page).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Play" }) else {
        throw IntegrationFailure(message: "Short games page controls were missing")
      }
      for (index, sequence) in ShortPlayCatalogue.sequences.enumerated() {
        carousel.selectItem(at: index)
        page.layoutSubtreeIfNeeded()
        try check(carousel.selectedItem?.id == sequence.id
          && play.isEnabled == sequence.supportsCarriedSequence,
          sequence.title + " selection did not match its launch availability")
        if !sequence.supportsCarriedSequence {
          try check(carousel.selectedItem?.accessibilityName.contains("Reserve carry-over unavailable") == true,
            "Unavailable Chronicles opening hid the carry-over limit")
          carousel.startSelectedItem()
          play.performClick(nil)
          try check(GameScreen.shared.controllerPage(in: window) === page,
            "Unavailable opening activated a launch action")
        }
        let playFrame = play.convert(play.bounds, to: page)
        let backFrame = page.controllerBackButton.convert(page.controllerBackButton.bounds, to: page)
        try check(page.bounds.contains(playFrame) && page.bounds.contains(backFrame)
          && playFrame.minX >= backFrame.maxX && play.bounds.width >= 44 && play.bounds.height >= 44,
          "Short games primary or Back target was clipped or reordered")
        if play.isEnabled {
          try check(page.hitTest(CGPoint(x: playFrame.midX, y: playFrame.midY)) === play,
            "Short games primary target was obscured")
        }
        let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
        page.cacheDisplay(in: page.bounds, to: bitmap)
        var visibleSamples = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 8) {
          for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            if max(color.redComponent, color.greenComponent, color.blueComponent) > 0.12 { visibleSamples += 1 }
          }
        }
        try check(visibleSamples > 32, "Short games capture omitted its child controls")
        try bitmap.representation(using: .png, properties: [:])!.write(
          to: output.appendingPathComponent(sequence.id + "-\(width).png"))
      }
      GameScreen.shared.dismissAll()
    }
    try check(arcade.records == records && arcade.playingProfileID == owner && arcade.hotSeatID == seat
      && arcade.sessionProfiles == roster && store.activeRun == run && store.learningProgress == progress
      && store.playlists == lists && store.activeRunL2Progress == carries
      && campaigns.isEqual(campaignDefaults()),
      "Browsing short games changed ownership, Journey progress, campaign saves or carry-over")
    print("PASS exact Classic and Tribes routes, unavailable Chronicles route, bitmap states and input targets")
  }

  fileprivate func testPrecisionZoomWallet() throws {
    let suite = "PrecisionZoomTests." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else {
      throw IntegrationFailure(message: "Could not create isolated Zoom test storage")
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    var earned = PrecisionZoomEarnings(threeStarLevels: 0)
    let first = UUID()
    let wallet = PrecisionZoomController(defaults: defaults, earnings: { _ in earned })
    wallet.start(attemptID: first, profileID: "one")
    try check(wallet.remainingSuperzoom() == 0, "A new player started with earned Superzoom")
    try check(wallet.applyScroll(.zoomIn) == .changed && wallet.active == .zoom,
      "A new player could not use Zoom")
    try check(wallet.applyScroll(.zoomIn) == .unchanged && wallet.active == .zoom,
      "Repeated scroll up changed an active Zoom")
    try check(wallet.applyScroll(.zoomOut) == .changed && wallet.active == nil,
      "Scroll down did not switch off Zoom")
    try check(wallet.applyScroll(.magnify(1.12)) == .changed && abs(wallet.magnification - 1.12) < 0.0001,
      "One wheel tick jumped to full Zoom")
    try check(wallet.applyScroll(.magnify(1.12)) == .changed && wallet.magnification > 1.12 && wallet.magnification < 1.3,
      "Continuous wheel input did not accumulate")
    try check(wallet.applyScroll(.magnify(100)) == .changed && wallet.magnification == 2,
      "Wheel Zoom exceeded its camera bounds")
    try check(wallet.applyScroll(.magnify(0.01)) == .changed && wallet.active == nil && wallet.magnification == 1,
      "Zooming fully out left Zoom active")
    var lens = AnimatedPrecisionZoomLens()
    _ = lens.transition(toMagnification: 1.12, at: CGPoint(x: 40, y: 60), scaleX: 3, scaleY: 3.6)
    let target = CGPoint(x: 90, y: 100), previous = lens.source(target)
    let delta = lens.transition(toMagnification: 1.4, at: target, scaleX: 3, scaleY: 3.6)
    try check(abs(delta.x * 3 + target.x - previous.x) < 0.0001
      && abs(delta.y * 3.6 + target.y - previous.y) < 0.0001
      && lens.source(lens.display(target)) == target, "Fractional Zoom changed the pointer target")
    earned = PrecisionZoomEarnings(threeStarLevels: 3)
    try check(wallet.applyScroll(.zoomOut) == .unchanged && wallet.toggle(.superzoom),
      "Scroll down altered an inactive Zoom or Superzoom could not start")
    let restored = PrecisionZoomController(defaults: defaults, earnings: { _ in earned })
    restored.start(attemptID: first, profileID: "one")
    try check(restored.active == .superzoom && restored.remainingSuperzoom() == 0,
      "Saved Superzoom state did not survive recovery")
    try check(restored.applyScroll(.zoomIn) == .unchanged && restored.active == .superzoom
      && restored.remainingSuperzoom() == 0, "Scroll up replaced an active Superzoom")
    try check(restored.applyScroll(.zoomOut) == .changed && restored.active == nil
      && restored.remainingSuperzoom() == 0, "Scroll down did not switch off Superzoom")
    restored.finish(attemptID: first, didWin: false)
    restored.start(attemptID: UUID(), profileID: "one")
    try check(restored.remainingSuperzoom() == 0 && restored.toggle(.zoom),
      "A failed run changed its Superzoom cost or disabled free Zoom")
    restored.start(attemptID: UUID(), profileID: "two")
    try check(restored.remainingSuperzoom() == 1 && restored.toggle(.zoom),
      "Another profile inherited Superzoom costs or could not use free Zoom")
    earned = PrecisionZoomEarnings(threeStarLevels: 6)
    restored.start(attemptID: UUID(), profileID: "one")
    try check(restored.remainingSuperzoom() == 1, "New three-star levels did not add Superzoom to a failed-run balance")
    restored.removeProfile("one")
    restored.start(attemptID: UUID(), profileID: "one")
    try check(restored.remainingSuperzoom() == 2,
      "Deleted profile costs were retained")
    let legacyID = UUID()
    let legacy = try JSONSerialization.data(withJSONObject: ["burnedZoom": 99, "usedZoom": 12,
      "burnedSuperzoom": 1, "usedSuperzoom": 0, "attemptID": legacyID.uuidString, "active": "zoom"])
    defaults.set(legacy, forKey: "PrecisionZoom.v1.legacy")
    restored.start(attemptID: legacyID, profileID: "legacy")
    try check(restored.active == .zoom && restored.remainingSuperzoom() == 1,
      "Legacy Zoom costs changed the restored state or Superzoom balance")
    try check(restored.toggle(.zoom) && restored.toggle(.zoom), "Legacy Zoom costs blocked free Zoom")
    defaults.set(Data("invalid".utf8), forKey: "PrecisionZoom.v1.damaged")
    restored.start(attemptID: UUID(), profileID: "damaged")
    try check(restored.storageError != nil && restored.remainingSuperzoom() == 0 && !restored.toggle(.superzoom),
      "Damaged storage granted earned Superzoom")
    try check(restored.toggle(.zoom) && restored.active == .zoom,
      "Damaged earned-use storage disabled ordinary Zoom")
    print("PASS free Zoom, profile Superzoom storage, recovery, legacy migration and damaged storage")
  }

  fileprivate func testHintsFromControlsHelp() async throws {
    guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_WINDOWS"] == "foreground" else {
      print("SKIP controls-help focus checks: require an explicitly authorised foreground run")
      return
    }
    GameScreen.shared.dismissAll()
    launchMode = .singleTitle; activeTitle = .lemmings
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet()
    settings.display = .flat
    window.setContentSize(NSSize(width: 1280, height: 800))
    setAllClassicLevelsUnlocked(true)
    defer { setAllClassicLevelsUnlocked(false) }
    picker.selectItem(at: 30); levelChanged()
    if phase == .briefing { advancePhase() }
    phase = .playing; isPaused = false
    applyDisplayMode()
    installKeyboardShortcuts()
    gameplayKeyboard?.controllerAction(.help)
    guard let overlay = gameplayKeyboard?.overlay else { throw IntegrationFailure(message: "Visual controls overlay did not open") }
    try check(isPaused && GameScreen.shared.contains(overlay), "Visual help did not freeze the level")
    try check(GameCursor.gameplaySuppressed && (window.firstResponder as? NSButton)?.title == "Close (Esc)", "Help did not restore the arrow and focus Close: suppressed=\(GameCursor.gameplaySuppressed), focus=\(String(describing: window.firstResponder))")
    try check(overlay.anchors().count >= 8, "Overlay did not attach key badges to the skill bar")
    let frozenSpeed = speedControl.target
    let speedEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber, context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)!
    overlay.keyDown(with: speedEvent)
    try check(speedControl.target == frozenSpeed, "A speed key acted through visual help")
    let frozenTick = session?.currentTick
    step(at: ProcessInfo.processInfo.systemUptime + 10)
    try check(session?.currentTick == frozenTick, "The level advanced under visual help")
    window.contentView?.layoutSubtreeIfNeeded()
    if let content = window.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
      content.cacheDisplay(in: content.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/keyboard-overlay.png"))
    }
    let escapeEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    overlay.keyDown(with: escapeEvent)
    try check(isPaused && gameplayKeyboard?.overlay == nil, "Closing visual help resumed play without Resume")
    isPaused = true
    gameplayKeyboard?.showHelp()
    gameplayKeyboard?.controllerMenuAction(.cancel)
    try check(isPaused, "Visual help resumed a previously paused level")
    isPaused = false
    gameplayKeyboard?.showHelp()
    gameplayKeyboard?.overlay?.onCommands()
    guard let sheet = window.attachedSheet else { throw IntegrationFailure(message: "Controls help did not open") }
    func findGuide(_ view: NSView) -> KeyboardCommandsView? {
      if let guide = view as? KeyboardCommandsView { return guide }
      return view.subviews.compactMap(findGuide).first
    }
    guard let guide = sheet.contentView.flatMap(findGuide) else { throw IntegrationFailure(message: "Missing command reference") }
    guard let table = guide.subviews.compactMap({ ($0 as? NSScrollView)?.documentView as? NSTableView }).first else {
      throw IntegrationFailure(message: "Missing command table")
    }
    func commandLabels() -> [String] {
      (0..<table.numberOfRows).compactMap { row in
        guide.tableView(table, viewFor: table.tableColumns.first, row: row)?.accessibilityLabel()
      }
    }
    func lists(_ key: String) -> Bool {
      commandLabels().contains {
        $0.components(separatedBy: ". ").first?.components(separatedBy: " / ").contains(key) == true
      }
    }
    func searchGuide(_ query: String) {
      guide.search.stringValue = query
      guide.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: guide.search))
    }
    try check(lists("Escape") && lists("N"), "Guide omitted navigation bindings")
    searchGuide("rewind")
    let matches = commandLabels()
    try check(!matches.isEmpty && matches.allSatisfy { $0.localizedCaseInsensitiveContains("rewind") }, "Command search did not filter")
    searchGuide("no-command-matches-this")
    try check(table.numberOfRows == 0, "Command search did not show an empty result")
    searchGuide("")
    sheet.contentView?.layoutSubtreeIfNeeded()
    if let content = sheet.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
      content.cacheDisplay(in: content.bounds, to: bitmap)
      let url = URL(fileURLWithPath: ".build/keyboard-guide.png")
      try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
    func find(_ view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.title == "Level hints" { return button }
      return view.subviews.compactMap(find).first
    }
    guard let hints = sheet.contentView.flatMap(find) else { throw IntegrationFailure(message: "Controls help omitted hints") }
    GameScreen.shared.keyboardNavigation.focus(hints, in: sheet)
    let selectedEnter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: sheet.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 76)!
    try check(GameScreen.shared.handleDialogKey(selectedEnter), "Native help sheet did not activate the focused hints button with Enter")
    try await Task.sleep(nanoseconds: 500_000_000)
    try check(LevelHintWindow.shared.page != nil && isPaused, "Controls help failed to hand off to hints; sheet: \(window.attachedSheet != nil)")
    GameScreen.shared.dismissAll()
    try check(isPaused, "Closing hints after controls help resumed play")
    isPaused = false
    gameplayKeyboard?.escape()
    guard let pause = GameScreen.shared.controllerPage(in: window),
      let hints = pauseSkipButtons(in: pause).first(where: { $0.title == "Hints" }) else {
      throw IntegrationFailure(message: "Pause menu omitted hints")
    }
    GameScreen.shared.keyboardNavigation.focus(hints, in: window)
    let pauseEnter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    try check(GameScreen.shared.handleDialogKey(pauseEnter), "Pause menu did not activate the focused hints button with Return")
    try await Task.sleep(nanoseconds: 500_000_000)
    try check(LevelHintWindow.shared.page != nil && isPaused, "Pause menu failed to open hints")
    GameScreen.shared.dismissAll()
    try check(isPaused, "Closing hints after pause menu resumed play")
    isPaused = false
    print("PASS controls-help and pause-menu buttons open hints and keep play paused")
  }

  fileprivate func testVariableSimulationClock() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    // A synthetic clock check must not record the preceding level's scene.
    runMovie.discard()
    let game = FinalTickSession(win: false, finalTick: 10000)
    // The synthetic session is not a fresh start, so clear any countdown
    // armed by the previous level.
    playfield.startCountdown.cancel()
    session = game; phase = .playing; isPaused = false
    settings.modernControlsEnabled = true; settings.variableSpeedEnabled = true
    speedControl.ridiculousEnabled = true
    defer { speedControl.ridiculousEnabled = false }
    speedControl.variableEnabled = true; speedControl.reset(at: 100)
    lastStepTime = 100; accumulator = 0
    for (index, rate) in [2, 3, 5, 10, 25].enumerated() {
      let time = 100 + Double(index) * 1.25
      if index == 0 { speedControl.newLevel(); speedControl.tap(at: time) }
      else { speedControl.step(1, at: time) }
      step(at: time + 0.25)
      let before = game.currentTick
      for frame in 1...10 { step(at: time + 0.25 + Double(frame) / 10) }
      try check(abs(game.currentTick - before - rate * 17) <= 1, "The game clock did not run at \(rate)x: ticks \(game.currentTick-before), speed \(speedControl.multiplier), paused \(isPaused), pages \(GameScreen.shared.isPresented), sequel \(sequelIsActive), phase \(phase)")
    }
    speedControl.reset(at: 112); lastStepTime = 112; accumulator = 0
    let before = game.currentTick
    for frame in 1...10 { step(at: 112 + Double(frame) / 10) }
    try check(abs(game.currentTick - before - 17) <= 1, "Quick exit failed to restore the 1x simulation clock")
    print("PASS actual Classic simulation clock at 2x, 3x, 5x, 10x, 25x and quick return to 1x")
  }
}

private final class FinalTickSession: GameSession {
  let levelWidth = 320, levelHeight = 160, ticksPerSecond = 17
  let lemmings: [SessionLemming] = []
  let entranceX: Int? = nil
  let released = 1, total = 1, required = 1, rate = 50
  let rateLabel = "Rate"
  let remainingSeconds: Int? = 1
  let isNuking = false, supportsRewind = true
  let skills: [SessionSkill] = []
  let lastCues: [ClassicSoundEffect] = []
  private(set) var currentTick = 0
  let saved: Int
  let finalTick: Int
  init(win: Bool, finalTick: Int = 1) { saved = win ? 1 : 0; self.finalTick = finalTick }
  var isComplete: Bool { currentTick >= finalTick }
  var didWin: Bool { isComplete && saved == 1 }
  func tick() { currentTick += 1 }
  func assign(skillIndex: Int, to lemmingID: Int) -> String? { nil }
  func assignmentState(skillIndex: Int, to lemmingID: Int) -> AssignmentState { .unavailable }
  func adjustRate(by delta: Int) {}
  func setRateLimit(maximum: Bool) {}
  func nuke() {}
  let canUndoNuke = false
  func undoNuke() {}
  func rewind(seconds: Double) -> Bool { false }
  func stepBackward() -> Bool { false }
  func stepForward() -> Bool { tick(); return true }
}

extension AppDelegate {
  fileprivate func testFirstLaunchEffects() throws {
    if window == nil { buildInterface() }
    if gameplayKeyboard == nil { installKeyboardShortcuts() }
    GameScreen.shared.dismissAll()
    let suite = "presentation-defaults-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let fresh = ClassicSettings()
    try check(fresh.modernControlsEnabled && fresh.controllerEnabled && fresh.pauseOnInterruption
      && !fresh.fullScreenHDRFlashes && fresh.djIncludesOtherSoundtracks && fresh.djShuffleScope == .sameTrack,
      "Fresh settings must retain safe controls with restrained presentation")
    var existing = ClassicSettings(graphics: .amiga, music: .silent, musicVolume: 0.25)
    existing.controllerMappings = ["a": "b", "b": "a"]
    existing.controllerSwapSticks = true
    existing.hdEffectsEnabled = false
    existing.fullScreenHDRFlashes = true
    existing.djIncludesOtherSoundtracks = true
    let saved = try JSONEncoder().encode(existing)
    defaults.set(saved, forKey: settingsKey)
    for _ in 0..<2 { EffectsWelcome.acknowledgeDefaults(in: defaults) }
    try check(defaults.bool(forKey: EffectsWelcome.choiceKey)
      && defaults.data(forKey: settingsKey) == saved && !GameScreen.shared.isPresented,
      "Launch acknowledgement changed saved preferences or added a presentation screen")
    apply(existing)
    let artwork = SequelArtworkPreference.enabled
    setExperiencePreset(false)
    try check(settings.experiencePreset == .original && !settings.hdEffectsEnabled
      && !playfield.hdEffectsEnabled && settings.gameplayCursorStyle == .original
      && settings.lemmingSelectionStyle == .none,
      "Original presentation did not apply original markers and effects")
    let retainedControls: [(String, Bool)] = [
      ("modern settings", settings.modernControlsEnabled), ("variable setting", settings.variableSpeedEnabled),
      ("variable transport", speedControl.variableEnabled), ("modern panel", panel.modernControlsEnabled),
      ("installed modern keyboard", gameplayKeyboard?.modern() == true), ("controller settings", settings.controllerEnabled),
      ("installed controller", gameplayKeyboard?.controllerEnabled() == true), ("pointer capture", settings.confinePointer),
      ("interruption setting", settings.pauseOnInterruption), ("installed interruption pause", gameplayKeyboard?.pauseOnInterruption() == true),
      ("targeting", settings.favorApproachingLemmings), ("bindings", settings.controllerMappings == existing.controllerMappings),
      ("stick swap", settings.controllerSwapSticks), ("artwork", SequelArtworkPreference.enabled == artwork)]
    let changedControls = retainedControls.filter { !$0.1 }.map(\.0)
    try check(changedControls.isEmpty,
      "Original presentation changed independent choices: \(changedControls.joined(separator: ", "))")
    let original = settings
    restoreSettings()
    try check(settings == original, "Original presentation and independent controls did not survive restoration")
    setExperiencePreset(true)
    try check(settings.experiencePreset == .modern && settings.hdEffectsEnabled
      && !settings.fullScreenHDRFlashes && settings.djIncludesOtherSoundtracks == existing.djIncludesOtherSoundtracks
      && settings.graphics == .amiga && settings.music == .silent && settings.musicVolume == 0.25
      && settings.controllerMappings == existing.controllerMappings && settings.controllerSwapSticks
      && SequelArtworkPreference.enabled == artwork,
      "Modern presentation changed sources or controls, or enabled dramatic effects")
    print("PASS restrained launch defaults, no presentation gate, saved choices and independent live controls")
  }

  fileprivate func testSuperSpeedPresentation() throws {
    GameScreen.shared.dismissAll()
    settings.music = .silent
    session = FinalTickSession(win:false,finalTick:1000)
    phase = .playing; isPaused = false; isFastForward = false
    accumulator = 0; lastStepTime = nil
    for mode in [ClassicDisplayMode.flat,.monitor,.television] {
      settings.display = mode
      step(at:1)
      speedControl.setFast(!isFastForward)
      step(at:1.01)
      try check(playfield.isFastForward && screenFlash.isSuperSpeedActive,
        "3x did not engage the sprite wakes and screen effects in \(mode)")
      var updated = settings
      updated.fullScreenHDRFlashes = false
      apply(updated)
      try check(screenFlash.isSuperSpeedActive, "the explosion setting disabled super speed")
      updated.hdEffectsEnabled = false; apply(updated)
      step(at: 1.011)
      try check(isFastForward && panel.isFastForward && !playfield.isFastForward && !screenFlash.isSuperSpeedActive,
        "Old-school mode failed to remove effects while retaining 3x gameplay")
      updated.hdEffectsEnabled = true; apply(updated); step(at: 1.012)
      try check(screenFlash.isSuperSpeedActive, "The HD effects switch failed to restore super speed")
      updated.reduceMotion = true; apply(updated); step(at: 1.013)
      try check(isFastForward && !screenFlash.isSuperSpeedActive && playfield.reduceMotion,
        "Reduced motion changed gameplay speed or left speed effects active")
      updated.reduceMotion = false; updated.reduceFlashes = true; apply(updated); step(at: 1.014)
      try check(screenFlash.isSuperSpeedActive && playfield.reduceFlashes && !settings.cinematicExplosionsEnabled,
        "Reduced flashes disabled speed effects or left cinematic explosions enabled")
      updated.reduceFlashes = false; apply(updated)
      updated.reduceFlashes = true; apply(updated)
      try check(screenFlash.isSuperSpeedActive, "Changing flash reduction cleared the active speed overlay")
      updated.reduceFlashes = false; apply(updated)
      isPaused = true; step(at:1.02)
      try check(!playfield.isFastForward && !screenFlash.isSuperSpeedActive,
        "pause left the speed effects running")
      isPaused = false; step(at:1.03)
      try check(screenFlash.isSuperSpeedActive, "unpausing did not resume super speed")
      speedControl.setFast(!isFastForward); step(at:1.04)
      try check(!screenFlash.isSuperSpeedActive, "returning to 1x retained super speed")
    }
    speedControl.setFast(!isFastForward); step(at:2)
    let page = GameMenuPage(title:"Speed test")
    GameScreen.shared.present(page,owner:window)
    step(at:2.1)
    try check(!screenFlash.isSuperSpeedActive, "speed effects continued behind a game menu")
    GameScreen.shared.dismiss(page)
    step(at:2.2)
    try check(screenFlash.isSuperSpeedActive, "closing the menu failed to restore super speed")
    phase = .results
    try check(!screenFlash.isSuperSpeedActive, "results retained the speed effect")
    isFastForward = false; panel.isFastForward = false
    print("PASS super speed controls: flat/CRT, pause, resume, 1x, menus, results and independent explosion settings")
  }
  fileprivate func testPortArtworkSwitching() throws {
    settings.music = .silent
    loadContent()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .ohYesMoreLemmings }) else {
      throw IntegrationFailure(message: "Missing bundled Oh Yes! campaign")
    }
    gamePicker.selectItem(at: index); selectDataSet()
    for levelIndex in [0, 20, 30, 59, 20, 0] {
      session = nil
      loadLevel(at: levelIndex)
      guard let game = session as? ClassicSession else { throw IntegrationFailure(message: "Oh Yes! level \(levelIndex) failed to start") }
      let expected = dataSets[index].set.campaign.levels[levelIndex]
      let directory = PortExclusivePack.artworkDirectory(for: expected, portsRoot: dataSets[index].directory)
      try check(loadedArtworkDirectory == directory, "Switching Oh Yes! ranks kept the previous artwork")
      for _ in 0..<110 { game.tick() }
      try check(game.released > 0 && playfield.classicScene != nil, "Oh Yes! did not render and release lemmings")
    }
    print("PASS live Oh Yes! rank changes load the original, Oh No and Sunsoft artwork")
  }
  fileprivate func testRestartSelection() async throws {
    settings.music = .silent
    loadContent()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing bundled Lemmings campaign")
    }
    gamePicker.selectItem(at: index); selectDataSet()
    picker.selectItem(at: 0); levelChanged(); advancePhase()
    guard let original = session, original.skills.count > 1 else {
      throw IntegrationFailure(message: "Restart test could not load the first level")
    }
    let defaultSkill = panel.selectedSkillIndex
    // Include an empty skill slot: retry must preserve the choice, not pick an available skill.
    for selected in [original.skills.count - 1, 0] {
      handle(.skill(selected))
      let name = session!.skills[selected].name
      session?.tick()
      playfield.onRetry?()
      try check(phase == .playing && session?.currentTick == 0 && session !== original,
        "Retry did not immediately start a fresh level")
      try check(session?.skills[panel.selectedSkillIndex].name == name,
        "Retry changed the selected skill")
    }
    handle(.skill(3))
    for _ in 0..<110 { session?.tick() }
    session?.nuke()
    for _ in 0..<2000 where session?.isComplete == false { session?.tick() }
    if let classic = session as? ClassicSession, let conditions = arcadeLevel?.conditions {
      await ArcadeStore.shared.prepareSolutionTarget(initial: classic.initialSimulation, conditions: conditions,
        resources: Bundle.main.resourceURL, buildVersion: TrolleyCapture.buildVersion).value
    }
    finishSessionIfNeeded()
    try check(phase == .results, "Restart test did not reach results")
    arcadeAutoPresent = true; presentArcadeResult(); arcadeAutoPresent = false
    let store = ArcadeStore.shared
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2)!
    store.selectProfile(host)
    store.toggleSessionProfile(guest.id)
    let previousRun = arcadeRunID
    let previousLevel = arcadeLevel?.conditions
    let progressNamespace = store.progressKey(progressKey)
    ArcadeWindow.shared.arcadeView.retryAsNextProfile()
    try check(arcadeProfileID == guest.id && arcadeRunID != previousRun && arcadeLevel?.conditions == previousLevel,
      "Hot-seat retry changed the level or failed to assign a new guest attempt")
    try check(store.records.activeProfileID == host && store.progressKey(progressKey) == progressNamespace,
      "Hot-seat retry moved shared campaign progress to the guest")
    try check(store.records.runs.first(where: { $0.id == previousRun })?.profileID == host,
      "Hot-seat retry reassigned the completed host run")
    store.endHotSeat()
    try check(phase == .playing && session?.currentTick == 0 && panel.selectedSkillIndex == 3,
      "Results Retry changed the selected skill")
    levelChanged()
    try check(panel.selectedSkillIndex == defaultSkill,
      "An explicit level selection inherited the previous run's skill")
    print("PASS restart preserves selected skills, including empty slots, while level selection uses its default")
  }
  /// Records whose owner has earned `skips` from three-star levels outside the Classic campaign.
  private func recordsWithSkips(_ skips: Int) throws -> URL {
    var records = ArcadeRecords()
    // A new records file still uses the legacy profile. Give each fixture its
    // own progress scope so earlier campaign and Journey wins cannot leak in.
    guard records.addProfile(initials: "LEM", portrait: 0) != nil else {
      throw IntegrationFailure(message: "Could not create the skip fixture owner")
    }
    for index in 0..<(skips * LevelSkipBalance.threeStarLevelsPerSkip) {
      let c = TrolleyConditions(gameID: "fixture", packID: "skips", levelID: "star-\(index)", levelFingerprint: "star-\(index)",
        rulesetVersion: "classic-dos-v1", physicsMode: "classic-dos-v1", population: 60, rescueRequirement: 40,
        startingSkills: ["builder": 20], timeLimitSeconds: 300, modifiers: [:])
      try records.acceptTrolleyMaximum(.init(value: 58, status: .verified, source: "Integration proof",
        date: Date(timeIntervalSince1970: 500), buildVersion: "test-1"), conditions: c, assisted: false)
      _ = records.record(ArcadeRun(profileID: records.activeProfileID,
        level: ArcadeLevel(id: c.levelID, title: "Star", game: c.gameID, rules: c.rulesetVersion, total: 60, required: 40, conditions: c),
        saved: 58, didWin: true, skills: ["builder": 8], seconds: 120,
        telemetry: .init(released: 60, buildVersion: "test-1")))
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("skips-\(UUID().uuidString).json")
    try ArcadeRecordFile(url: url).save(records)
    return url
  }
  private func failFirstClassicLevel(position: Int = 0) async throws {
    returnToLibrary()
    launchMode = .singleTitle; activeTitle = .lemmings
    settings.music = .silent
    loadContent()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing bundled Lemmings campaign")
    }
    gamePicker.selectItem(at: index); selectDataSet()
    picker.selectItem(at: position); levelChanged(); advancePhase()
    for _ in 0..<110 { session?.tick() }
    session?.nuke()
    for _ in 0..<2000 where session?.isComplete == false { session?.tick() }
    if let classic = session as? ClassicSession, let conditions = arcadeLevel?.conditions {
      await ArcadeStore.shared.prepareSolutionTarget(initial: classic.initialSimulation, conditions: conditions,
        resources: Bundle.main.resourceURL, buildVersion: TrolleyCapture.buildVersion).value
    }
    finishSessionIfNeeded()
    try check(phase == .results && session?.didWin == false, "The skip test did not fail its level")
    arcadeAutoPresent = true; presentArcadeResult(); arcadeAutoPresent = false
  }
  /// Draws the result screen, as a player sees it, and keeps a capture for review.
  @discardableResult private func captureResult(_ name: String) throws -> String {
    let view = ArcadeWindow.shared.arcadeView
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
      throw IntegrationFailure(message: "The result screen could not be drawn")
    }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/skip-ui")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    try checkCompactResultActions(view)
    return view.accessibilityLabel() ?? ""
  }
  fileprivate func testHotSeatJourneyRetry() async throws {
    GameScreen.shared.dismissAll()
    let previous = ArcadeStore.shared
    let store = ArcadeStore(file: try recordsWithSkips(0), bundledProofs: nil)
    ArcadeStore.shared = store
    let view = ArcadeWindow.shared.arcadeView
    defer {
      view.onLater = nil; view.onHints = nil
      GameScreen.shared.dismissAll(); store.endHotSeat(); ArcadeStore.shared = previous
    }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    try await failFirstClassicLevel()
    view.onLater = {}; view.onHints = {}
    try check(GameScreen.shared.present(view, owner: window), "Journey result fixture could not attach")
    window.contentView?.layoutSubtreeIfNeeded()
    try check(view.window === window && !view.isHiddenOrHasHiddenAncestor,
      "Journey result fixture is hidden or detached")
    try captureResult("hot-seat-journey-retry")
    let controls = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.filter { $0.accessibilityRole() == .button }
    let ownerTitle = "Retry as \(store.records.profile(host)!.initials)"
    guard let retry = controls.first(where: { $0.accessibilityLabel() == ownerTitle }),
      let next = controls.first(where: { $0.accessibilityLabel() == "Retry as PAL" }) else {
      throw IntegrationFailure(message: "Journey result omitted a named Hot Seat retry")
    }
    guard let back = controls.first(where: { $0.accessibilityLabel() == "Back" }) else {
      throw IntegrationFailure(message: "Journey result lost its Back action")
    }
    try check(back.accessibilityFrame().minX <= retry.accessibilityFrame().minX
      && back.accessibilityFrame().maxX <= next.accessibilityFrame().minX
      && !retry.accessibilityFrame().intersects(next.accessibilityFrame()),
      "Journey retry misplaced Back or overlapped the next player's target")
    let runID = arcadeRunID
    try check(retry.accessibilityPerformPress(), "Same-player retry has no input action; enabled=\(retry.isAccessibilityEnabled()), attached=\(view.window != nil), hidden=\(view.isHiddenOrHasHiddenAncestor), action=\(retry.press != nil)")
    try check(arcadeProfileID == host && store.playingProfileID == host
      && arcadeRunID != runID && phase == .playing && isPaused && panel.isPaused,
      "Journey retry changed owner, failed to restart, or skipped the paused start")
    print("PASS Hot Seat journey names both retries; same-player retry restarts paused with the attempt owner")
  }

  fileprivate func testLearningLevelSkips() async throws {
    let priorArcade = ArcadeStore.shared, priorCache = playlistStoreCache
    let priorSequence = sequencePlaylistStore, priorSettings = settings
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("journey-skips-\(UUID())")
    let defaultsName = "journey-skips-\(UUID())"
    let defaults = UserDefaults(suiteName: defaultsName)!
    defer {
      returnToLibrary(); GameScreen.shared.dismissAll()
      ArcadeStore.shared = priorArcade; playlistStoreCache = priorCache; sequencePlaylistStore = priorSequence
      settings = priorSettings; defaults.removePersistentDomain(forName: defaultsName)
      try? FileManager.default.removeItem(at: directory)
    }
    settings.applyExperiencePreset(modern: true); settings.music = .silent
    loadContent()
    guard let journey = LearningJourneyLibrary.journey,
          let discovery = await makeLevelBrowserDiscoveryTask().value else { throw IntegrationFailure(message: "Missing journey catalogue") }
    rebuildLevelCatalogue(discovery)
    let destination = journey.lessons[0].entry
    for engine in [LevelSourceEngine.classic, .lemmings2, .lemmings3] {
      let entry = try LevelPlaylistEntry(identity: .init(engine: engine, packID: "skip-test", levelID: "failed"),
        catalogueRevision: "test", sourceRevision: "test", packNameSnapshot: "Skip test", levelNameSnapshot: "Failed lesson", levelNumberSnapshot: 1)
      for mode in 0..<3 {
        print("CHECK journey Skip \(engine), mode \(mode)")
        returnToLibrary(); GameScreen.shared.dismissAll()
        defaults.removePersistentDomain(forName: defaultsName)
        let arcade = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil, defaults: defaults)
        ArcadeStore.shared = arcade
        let owner = arcade.records.activeProfileID
        var guest: ArcadeProfile?
        if mode > 0 {
          guest = arcade.addProfile(initials: "PAL", portrait: 2, select: false)!
          arcade.toggleSessionProfile(guest!.id)
          arcade.turnPolicy = mode == 1 ? .everyLevel : .atFirstFail
        }
        let runScope = arcade.hotSeatID
        let file = directory.appendingPathComponent("\(engine)-\(mode).json")
        let store = try LevelPlaylistStore(file: file); try store.add(journey.playlist())
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
          pool: .init(id: LearningJourney.version, summary: "Skip test"), entries: [entry, destination])
        try store.startRun(run, hotSeatID: runScope)
        playlistStoreCache = (owner, store); sequencePlaylistStore = store
        if engine == .classic {
          gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
          selectDataSet(); loadLevel(at: 30)
          flow?.selectLevel(rank: 1, position: 0); flow?.beginPlaying(); renderScreen()
          setSequencePlayingIdentity(entry.identity)
          session = FinalTickSession(win: false); session?.tick()
          arcadeLevel = rewardFixtureLevel("lemmings"); arcadeRunID = UUID(); arcadeReport = nil
          finishSessionIfNeeded(); arcadeAutoPresent = true; presentArcadeResult(); arcadeAutoPresent = false
        } else if engine == .lemmings2 {
          try check(openNativeL2(selection: .init(tribe: 0, level: 0), sequenceRunID: run.id, sequenceIdentity: entry.identity), "L2 journey did not open")
          try nativeL2Window!.testExitAndSequenceResult(won: false)
        } else {
          try check(openNativeL3(selection: .init(tribe: .classic, level: 0), sequenceRunID: run.id, sequenceIdentity: entry.identity), "L3 journey did not open")
          try nativeL3Window!.testExitAndSequenceResult(won: false)
        }
        let view = ArcadeWindow.shared.arcadeView
        try check(view.offersSkip && view.canSpendSkip && view.availableSkips == 1,
          "\(engine) journey loss hid its earned Skip")
        for width in [900, 1600] {
          window.setContentSize(CGSize(width: width, height: width == 900 ? 620 : 1000))
          let label = try captureResult("journey-\(engine)-\(mode)-\(width)")
          try check(!label.contains("Level Skips 1") && !label.contains("Superzoom"), "Journey loss repeated optional resource accounting")
          let controls = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.filter { $0.accessibilityRole() == .button }
          guard let skip = controls.first(where: { $0.accessibilityLabel() == view.skipTitle }) else { throw IntegrationFailure(message: "Journey Skip has no input target") }
          try check(skip.isAccessibilityEnabled() && view.bounds.contains(skip.localFrame), "Journey Skip target was disabled or clipped")
          try check(controls.filter { $0 !== skip }.allSatisfy { !skip.localFrame.intersects($0.localFrame) }, "Journey Skip overlaps another action")
        }
        if mode == 0 {
          let competing = try LevelPlaylistStore(file: file); try competing.recordVisit(entry)
          view.skipLevel()
          try check(arcade.records.levelSkips(profileID: owner).available == 1 && store.activeRun == run
            && arcade.playingProfileID == owner, "Failed journey save spent a skip or moved the turn")
          let reloaded = try LevelPlaylistStore(file: file)
          playlistStoreCache = (owner, reloaded); sequencePlaylistStore = reloaded
          let actions = learningResultActions(runID: run.id, level: entry.identity)!
          view.onPrepareSkip = actions.prepareSkip
          view.onSkip = { ArcadeWindow.shared.close(); actions.skip() }
        }
        let failedLevel = view.report!.run.level
        if mode == 0 {
          let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)!
          view.keyDown(with: event)
        } else {
          let skip = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityLabel() == view.skipTitle }!
          if mode == 1 { try check(skip.accessibilityPerformPress(), "Journey Skip accessibility action failed") }
          else {
            let point = view.convert(CGPoint(x: skip.localFrame.midX, y: skip.localFrame.midY), to: nil)
            view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
          }
        }
        let arrived = try await waitUntil(12) { self.sequencePlayingIdentity == destination.identity && self.levelBrowserLaunchTask == nil }
        try check(arrived, "\(engine) Skip did not load the next journey lesson")
        let restored = try LevelPlaylistStore(file: file)
        let restoredProgress = restored.learningProgress(hotSeatID: runScope)
        try check(restored.activeRun?.id == run.id && restored.activeRunHotSeatID == runScope
          && restored.activeRun?.currentIndex == 1 && !restoredProgress.completed.contains(entry.identity)
          && restoredProgress.later.contains(entry.identity), "Skipped lesson was lost or marked solved")
        try check(arcade.records.levelSkips(profileID: owner).available == 0 && arcade.records.hasSkipped(failedLevel, profileID: owner), "Journey Skip did not charge its attempt owner once")
        if let guest {
          try check(arcade.playingProfileID == guest.id && arcade.records.levelSkips(profileID: guest.id).spent == 0,
            "Journey Skip charged the guest or failed to pass the turn")
          try check(isPaused && panel.isPaused && session?.currentTick == 0
            && GameScreen.shared.controllerPage(in: window)?.accessibilityLabel()?.contains("PAL's turn") == true, "Journey handover did not wait at Ready")
        }
      }
    }
    print("PASS Classic/L2/L3 Learning Skip: solo, both Hot Seat rules, owner pays, saved revisit, failed-save refund, Ready, keyboard/mouse/accessibility, 18 renders")
  }

  fileprivate func testPauseLevelSkips() async throws {
    if window == nil { buildInterface() }
    let previous = ArcadeStore.shared
    defer { GameScreen.shared.dismissAll(); ArcadeStore.shared = previous }
    for count in [0, 1] {
      ArcadeStore.shared = ArcadeStore(file: try recordsWithSkips(count), bundledProofs: nil)
      try await failFirstClassicLevel()
      ArcadeWindow.shared.close()
      retry()
      playfield.startCountdown.cancel()
      isPaused = true; panel.isPaused = true
      let level = arcadeLevel!, number = flow!.currentNumber
      let owner = arcadeProfileID
      settings.modernControlsEnabled = false
      presentPauseMenu()
      let page = GameScreen.shared.controllerPage(in: window)!
      try validatePauseSkipPage(page, owner: window, name: "classic-\(count)", enabled: count > 0)
      let skip = pauseSkipButtons(in: page).first { $0.title.hasPrefix("Skip level") }!
      if count == 0 {
        try check(!skip.isEnabled && isPaused && flow?.currentNumber == number, "Zero pause skip changed the attempt")
        GameScreen.shared.dismissAll()
      } else {
        skip.performClick(nil)
        try check(flow?.currentNumber == number + 1 && ArcadeStore.shared.records.hasSkipped(level, profileID: owner)
          && !flow!.hasPassed(rank: flow!.currentRank!.name, position: number - 1), "Pause skip failed: number=\(flow?.currentNumber ?? -1), expected=\(number + 1), charged=\(ArcadeStore.shared.records.hasSkipped(level, profileID: owner)), passed=\(flow!.hasPassed(rank: flow!.currentRank!.name, position: number - 1)), balance=\(ArcadeStore.shared.records.levelSkips(profileID: owner).available), storage=\(ArcadeStore.shared.storageError ?? "none")")
      }
    }
    // A failed journey save must keep the pause screen, balance and turn.
    let store = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil)
    ArcadeStore.shared = store
    let owner = store.playingProfileID, level = arcadeLevel!
    var advanced = false, dismissed = false
    let action = PauseLevelSkip(level: level, profileID: owner,
      prepare: { throw IntegrationFailure(message: "Journey conflict") }, advance: { advanced = true })
    do { try action.perform(owner: window) { dismissed = true }; throw IntegrationFailure(message: "Conflict accepted") }
    catch { try check(!advanced && !dismissed && store.records.levelSkips(profileID: owner).available == 1
      && store.playingProfileID == owner, "Pause skip conflict did not refund and retain ownership") }
    for policy in [ArcadeStore.TurnPolicy.everyLevel, .atFirstFail] {
      let seat = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil)
      ArcadeStore.shared = seat
      let payer = seat.playingProfileID
      let guest = seat.addProfile(initials: "PAL", portrait: 2, select: false)!
      seat.toggleSessionProfile(guest.id); seat.turnPolicy = policy
      var moves = 0
      let skip = PauseLevelSkip(level: level, profileID: payer, advance: { moves += 1 })
      let page = GamePauseMenu.page(title: level.title, resume: {}, retry: {}, hints: {}, skip: skip, leave: {})
      GameScreen.shared.present(page, owner: window)
      try validatePauseSkipPage(page, owner: window, name: "hot-seat-\(policy)", enabled: true)
      let button = pauseSkipButtons(in: page).first { $0.title.hasPrefix("Skip as") }!
      try check(button.accessibilityPerformPress(), "Hot Seat pause skip rejected accessibility input")
      try check(moves == 1 && seat.playingProfileID == guest.id && seat.records.levelSkips(profileID: payer).available == 0
        && GameScreen.shared.isPresented, "Hot Seat pause skip lost its charge, turn or Ready boundary")
      try skip.perform(owner: window) { moves += 100 }
      try check(moves == 1 && seat.playingProfileID == guest.id, "Repeated pause skip charged or passed twice")
      GameScreen.shared.dismissAll(); seat.endHotSeat()
    }
    for engine in [2, 3] {
      ArcadeStore.shared = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil)
      if engine == 2 {
        let native = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), selection: .init(tribe: 0, level: 0))
        try native.testPauseLevelSkip(); native.stop()
      } else {
        let native = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3())
        try native.testPauseLevelSkip(); native.stop()
      }
    }
    settings.modernControlsEnabled = true
    print("PASS pause skips: Classic/L2/L3, rendered targets, zero, original controls, spending and save-conflict refund")
  }

  fileprivate func testLevelSkipResult() async throws {
    if window == nil { buildInterface() }
    settings.applyExperiencePreset(modern: true)
    let previousStore = ArcadeStore.shared
    defer { ArcadeStore.shared = previousStore; arcadeAutoPresent = false }
    let view = ArcadeWindow.shared.arcadeView

    ArcadeStore.shared = ArcadeStore(file: try recordsWithSkips(0), bundledProofs: nil)
    try await failFirstClassicLevel()
    try check(view.availableSkips == 0 && !(try captureResult("solo-no-skips")).contains("K skips"),
      "A player without skips was offered one")
    try captureResult("solo-zero-skips")
    let zeroSkip = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityLabel() == "Skip level (0)" }
    try check(zeroSkip != nil && zeroSkip?.isAccessibilityEnabled() == false
      && zeroSkip?.accessibilityPerformPress() == false, "Zero Skip was hidden or accepted input")
    let unmoved = flow?.screen
    view.skipLevel()
    try check(flow?.screen == unmoved, "Skip moved the campaign without a skip to spend")

    ArcadeStore.shared = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil)
    let modern = settings
    var oldSchool = settings; oldSchool.applyExperiencePreset(modern: false); apply(oldSchool)
    try await failFirstClassicLevel()
    try check(view.availableSkips == 1, "Original presentation hid the player’s earned skip")
    apply(modern)
    try await failFirstClassicLevel()
    let owner = ArcadeStore.shared.records.activeProfileID
    try captureResult("solo-one-skip")
    let earnedSkip = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
      .first { $0.accessibilityLabel() == view.skipTitle }
    try check(view.availableSkips == 1 && view.skipTitle == "Skip level (1)"
      && earnedSkip?.isAccessibilityEnabled() == true, "The earned Skip action was missing or disabled")
    if var earning = view.report {
      earning.earnedLevelSkip = true; view.report = earning
      let receipt = ResultAwards.earnedRewards(report: earning,
        celebration: .init(report: earning, history: ArcadeStore.shared.records.trolley))
      try check(receipt.allSatisfy { !$0.isConsumable }
        && !(try captureResult("unqualified-skip-cue")).contains("Earned a level skip"),
        "An unqualified result announced an earned consumable")
    }
    view.page(.career)
    try check((try captureResult("career-one-skip")).contains("1 level skips. 3 more three-star levels"), "The career page hid the skip balance")
    view.page(.result)
    guard let skipped = arcadeLevel, let skippedNumber = flow?.currentNumber else {
      throw IntegrationFailure(message: "The failed level had no records identity")
    }
    try check(flow?.hasPassed(rank: flow!.currentRank!.name, position: skippedNumber - 1) == false,
      "The skip fixture already had a passed level before Skip")
    view.skipLevel()
    try check(ArcadeStore.shared.records.hasSkipped(skipped, profileID: owner)
      && ArcadeStore.shared.records.levelSkips(profileID: owner).available == 0, "Skip did not spend the owner's skip")
    try check(flow?.currentNumber == skippedNumber + 1, "Skip did not open the next level")
    if case .briefing = flow?.screen {} else { throw IntegrationFailure(message: "Skip did not open the next briefing") }
    try check(flow?.hasPassed(rank: flow!.currentRank!.name, position: skippedNumber - 1) == false,
      "The skipped level was recorded as passed")

    ArcadeStore.shared = ArcadeStore(file: try recordsWithSkips(1), bundledProofs: nil)
    let store = ArcadeStore.shared, host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 2)!
    store.selectProfile(host); store.toggleSessionProfile(guest.id)
    try await failFirstClassicLevel()
    try check(view.skipTitle.hasPrefix("Skip as \(store.records.profile(host)!.initials)"), "Hot Seat Skip did not name its payer")
    try captureResult("hot-seat-one-skip")
    let ownerRetry = "Retry as \(store.records.profile(host)!.initials)"
    let retryButtons = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
      .filter { $0.accessibilityLabel() == ownerRetry }
    try check(retryButtons.count == 1, "The Hot Seat loss row drew the owner's Retry twice")
    view.skipLevel()
    try check(store.records.levelSkips(profileID: host).available == 0, "Hot Seat Skip did not charge the attempt owner")
    try check(store.playingProfileID == guest.id,
      "Hot Seat Skip did not pass the turn like a loss")
    GameScreen.shared.dismissAll()
    store.endHotSeat()
    print("PASS level skips: failed-level offer and zero-balance state, owner pays, next level opens, Hot Seat hands over")
  }
  fileprivate func testBundledRescueTarget() throws {
    settings.music = .silent
    loadContent()
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing bundled Lemmings campaign")
    }
    gamePicker.selectItem(at: index); selectDataSet(); loadLevel(at: 0)
    try check(arcadeLevel?.conditions?.packID == dataSets[index].set.identifierKey,
      "Returning to a bundled campaign kept the previous fan pack's identity")
    guard let conditions = arcadeLevel?.conditions, let classic = session as? ClassicSession,
          let proofs = TrolleyBundledProofs.load(), let proof = proofs.maximum(for: conditions),
          let entry = proofs.catalogue.levels.first(where: { $0.conditions == conditions }), let witness = entry.witness else {
      throw IntegrationFailure(message: "Live Classic conditions do not match the bundled proof")
    }
    let replayURL = Bundle.main.resourceURL!.appendingPathComponent("Trolley").appendingPathComponent(witness.path)
    let replay = try JSONDecoder().decode(ClassicDOSReplay.self, from: Data(contentsOf: replayURL))
    let result = try ClassicDOSReplayPlayer.run(replay, simulation: classic.simulation)
    try check(result.saved == classic.total && proof.value == result.saved && result.didWin,
      "Bundled witness did not rescue the full live Classic population")
    try check(ArcadeStore.shared.records.trolley.maximum(conditions: conditions, assisted: false) == proof,
      "The live level start did not install its verified target")
    print("PASS bundled proof matches live Classic conditions and replays to a full rescue")
  }
  fileprivate func prepareArcadeTests() {
    arcadeAutoPresent = false
    ArcadeStore.shared = ArcadeStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("arcade-integration-\(UUID().uuidString).json"))
  }
  fileprivate func testHomeUpdateFeedback() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let previousFlow = flow
    let previousFanScreen = fanScreen
    let previousFanPlaying = fanPlaying
    let previousWindowFrame = window.frame
    let previousUpdateAction = playfield.onUpdate
    defer {
      flow = previousFlow
      fanScreen = previousFanScreen
      fanPlaying = previousFanPlaying
      window.setFrame(previousWindowFrame, display: false)
      playfield.overlayAvailableUpdate = nil
      playfield.overlayUpdateIsBusy = false
      playfield.onUpdate = previousUpdateAction
    }
    flow = ClassicGameFlow(ranks: [ClassicRank(name: "Fun", levelIndices: [0])])
    fanScreen = .off
    fanPlaying = false
    renderScreen()
    var updatesOpened = 0
    playfield.onUpdate = { updatesOpened += 1 }
    for width in [900, 1120] {
      window.setContentSize(CGSize(width: width, height: 720))
      window.contentView?.layoutSubtreeIfNeeded()
      var idlePixels: Data?
      var idleTarget: CGRect?
      for (state, busy) in [("available", false), ("loading", true), ("downloading", true), ("ready", false)] {
        playfield.overlayUpdateIsBusy = busy
        playfield.overlayAvailableUpdate = "Version 1.7 " + state
        guard let capture = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds) else {
          throw IntegrationFailure(message: "Update state capture failed")
        }
        playfield.displayIgnoringOpacity(playfield.bounds, in: NSGraphicsContext(bitmapImageRep: capture)!)
        let controls = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
        guard let target = controls.first(where: { $0.accessibilityLabel()?.contains("Version 1.7 " + state) == true }) else {
          throw IntegrationFailure(message: "Update state lost its accessible label")
        }
        try check(playfield.bounds.contains(target.localFrame)
          && controls.filter { $0 !== target && $0.accessibilityRole() == .button }
            .allSatisfy { !$0.localFrame.intersects(target.localFrame) },
          "Update state clipped or overlapped another target")
        let pixels = capture.cgImage!.cropping(to: CGRect(
          x: target.localFrame.minX * CGFloat(capture.pixelsWide) / playfield.bounds.width,
          y: target.localFrame.minY * CGFloat(capture.pixelsHigh) / playfield.bounds.height,
          width: target.localFrame.width * CGFloat(capture.pixelsWide) / playfield.bounds.width,
          height: target.localFrame.height * CGFloat(capture.pixelsHigh) / playfield.bounds.height))!.dataProvider!.data! as Data
        if state == "available" { idlePixels = pixels; idleTarget = target.localFrame }
        try check(target.localFrame == idleTarget, "Update feedback moved the input target")
        try check(busy ? pixels != idlePixels : pixels == idlePixels,
          "Update feedback did not change or restore the visible glyph")
        let previousOpened = updatesOpened
        try check(target.accessibilityPerformPress(), "Update feedback lost accessibility activation")
        playfield.handleClick(at: CGPoint(x: target.localFrame.midX, y: target.localFrame.midY))
        try check(playfield.activateHomeSelection(playfield.homeActionCount - 1),
          "Update feedback lost keyboard activation")
        try check(updatesOpened == previousOpened + 3, "Update input methods diverged during feedback")
        try capture.representation(using: .png, properties: [:])!.write(to:
          URL(fileURLWithPath: ".build/home-update-\(state)-\(width).png"))
      }
    }
    window.setContentSize(CGSize(width: 900, height: 620))
    window.contentView?.layoutSubtreeIfNeeded()
    print("PASS update arrow/hourglass renders and stable mouse, keyboard and accessibility targets at two Mac sizes")
  }
  fileprivate func testHomeSettingsButton() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let previousArcade = ArcadeStore.shared, previousCache = playlistStoreCache
    let previousRecovery = menuRecovery
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("home-settings-\(UUID())")
    let defaultsName = "home-settings-\(UUID())"
    let defaults = UserDefaults(suiteName: defaultsName)!
    let arcade = ArcadeStore(file: directory.appendingPathComponent("records.json"),
      bundledProofs: nil, defaults: defaults)
    try check(arcade.addProfile(initials: "NEW", portrait: 0, select: true) != nil,
      "The home screen fixture could not create a fresh player")
    let store = try LevelPlaylistStore(file: directory.appendingPathComponent("playlists.json"))
    ArcadeStore.shared = arcade
    playlistStoreCache = (arcade.records.activeProfileID, store)
    menuRecovery = nil
    let previousFlow = flow
    let previousFanScreen = fanScreen
    let previousFanPlaying = fanPlaying
    let previousWindowFrame = window.frame
    defer {
      GameScreen.shared.dismissAll()
      ArcadeStore.shared = previousArcade; playlistStoreCache = previousCache
      menuRecovery = previousRecovery
      defaults.removePersistentDomain(forName: defaultsName)
      try? FileManager.default.removeItem(at: directory)
      flow = previousFlow
      fanScreen = previousFanScreen
      fanPlaying = previousFanPlaying
      window.setFrame(previousWindowFrame, display: false)
    }

    flow = ClassicGameFlow(ranks: [ClassicRank(name: "Fun", levelIndices: [0])])
    fanScreen = .off
    fanPlaying = false
    window.setContentSize(CGSize(width: 900, height: 620))
    window.contentView?.layoutSubtreeIfNeeded()
    renderScreen()
    let previousPlay = homeShowsPlay
    let previousChoice = launchChoice
    defer { homeShowsPlay = previousPlay; launchChoice = previousChoice }
    showHomePlay(false)
    try check(homeMenuItems().contains { $0.action == .play }, "Home omitted Play")
    showHomePlay(true)
    let expectedFamilies = HomeContentFamily.allCases.map {
      $0.displayName.uppercased()
    }
    let familyLines = Array(playfield.overlayLines.suffix(expectedFamilies.count))
    try check(familyLines.count == expectedFamilies.count && zip(familyLines, expectedFamilies).allSatisfy { line, family in
      line.uppercased().hasPrefix(family)
    }, "Play did not show all content families in order")
    let routedFamilies = homeMenuItems().compactMap { item -> HomeContentFamily? in
      if case let .browse(family) = item.action { return family }
      return nil
    }
    try check(routedFamilies == HomeContentFamily.allCases,
      "The home content rows did not keep their CoverFlow routes")
    guard let allLemmings = homeMenuItems().first(where: {
      if case .fullQuest = $0.action { return true }
      return false
    }) else {
      throw IntegrationFailure(message: "The home screen omitted the all-level run")
    }
    try check(allLemmings.title == LearningJourney.startTitle.uppercased(),
      "A fresh player did not get the Start Journey action")
    guard let journey = LearningJourneyLibrary.journey, journey.lessons.count >= 2 else {
      throw IntegrationFailure(message: "The home screen fixture has no journey lessons")
    }
    try store.add(journey.playlist())
    let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
      pool: .init(id: LearningJourney.version, summary: "Home screen fixture"),
      entries: Array(journey.lessons.prefix(2).map(\.entry)))
    try store.startRun(run, hotSeatID: nil)
    try store.recordLearningWin(runID: run.id, level: run.currentEntry.identity)
    try check(homeMenuItems().contains { item in
      if case .fullQuest = item.action { return item.title == L10n.text("Resume \(LearningJourney.title) (1/2)").uppercased() }
      return false
    }, "A returning player did not get Resume Journey with the saved position")
    renderScreen()
    let nonFanTitles = Set(HomeContentFamily.allCases
      .filter { $0 != .fan }.flatMap(\.titles))
    try check(nonFanTitles == Set(ClassicTitle.allCases),
      "The all-level run did not cover every non-fan content family")
    let bitmap = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds)!
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    let capture = URL(fileURLWithPath: ".build/home-screen-settings-minimum.png")
    try FileManager.default.createDirectory(at: capture.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(to: capture)
    let topSelection = playfield.overlayHighlight
    playfield.overlayHighlight = playfield.overlayLines.count + 1
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    let footer = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let collections = footer.first(where: { $0.accessibilityLabel() == L10n.text("Collections") }) else {
      throw IntegrationFailure(message: "Play omitted the Collections footer")
    }
    let previousPlaylistsAction = playfield.onPlaylists
    var collectionsOpened = 0
    playfield.onPlaylists = { collectionsOpened += 1 }
    try check(collections.accessibilityRole() == .button && collections.accessibilityPerformPress(),
      "The collection footer lost its accessible action")
    playfield.handleClick(at: CGPoint(x: collections.localFrame.midX, y: collections.localFrame.midY))
    playfield.onPlaylists = previousPlaylistsAction
    showHomePlay(false)
    showHomePlay(true)
    playfield.overlayHighlight = topSelection
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    try check(collectionsOpened == 2, "Collection footer mouse and accessibility actions diverged")
    let controls = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let settings = controls.first(where: { $0.accessibilityLabel() == "Settings" }) else {
      throw IntegrationFailure(message: "The real home screen omitted the Settings gear")
    }
    let settingsFrame = settings.localFrame
    try check(settingsFrame.width >= 44 && settingsFrame.height >= 28
      && playfield.bounds.contains(settingsFrame),
      "The home Settings control lost its full-size input target")
    try check(controls.filter { $0 !== settings && $0.accessibilityRole() == .button }
      .allSatisfy { !$0.localFrame.intersects(settingsFrame) },
      "The home Settings control overlaps another input target")
    let familyControls = expectedFamilies.compactMap { family in
      controls.first { ($0.accessibilityLabel() ?? "").uppercased().hasPrefix(family) }
    }
    try check(familyControls.count == expectedFamilies.count
      && familyControls.allSatisfy {
        $0.accessibilityRole() == .button
          && $0.localFrame.width >= 44
          && $0.localFrame.height >= 28
          && playfield.bounds.contains($0.localFrame)
      }, "A home content family lost its visible input target")
    for left in familyControls.indices {
      for right in familyControls.indices where right > left {
        try check(!familyControls[left].localFrame.intersects(
          familyControls[right].localFrame),
          "Home content family input targets overlap")
      }
    }
    let previousSelectAction = playfield.onSelectOverlayLine
    var selectedRow: Int?
    playfield.onSelectOverlayLine = { selectedRow = $0 }
    for control in familyControls {
      selectedRow = nil
      playfield.handleClick(at: CGPoint(x: control.localFrame.midX, y: control.localFrame.maxY - 0.5))
      try check(selectedRow.flatMap { playfield.overlayLines.indices.contains($0)
        ? playfield.overlayLines[$0] : nil } == control.accessibilityLabel(),
        "A compact home row's lower mouse target did not select that row")
    }
    playfield.onSelectOverlayLine = previousSelectAction
    try check(settings.accessibilityPerformPress(), "The home Settings control did not perform its action")
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Settings",
      "The home Settings control did not open the existing Settings page")
    GameScreen.shared.dismissAll()
    playfield.handleClick(at: CGPoint(x: settingsFrame.midX, y: settingsFrame.midY))
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Settings",
      "The home Settings control mouse target did not open Settings")
    GameScreen.shared.dismissAll()

    playfield.overlayAvailableUpdate = "Version 1.7 available to download"
    let previousUpdateAction = playfield.onUpdate
    var updatesOpened = 0
    playfield.onUpdate = { updatesOpened += 1 }
    defer { playfield.overlayAvailableUpdate = nil; playfield.onUpdate = previousUpdateAction }
    playfield.needsDisplay = true
    playfield.displayIgnoringOpacity(playfield.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/home-update-available.png"))
    let updatedControls = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let update = updatedControls.first(where: { $0.accessibilityLabel()?.contains("1.7") == true }) else {
      throw IntegrationFailure(message: "Home screen did not expose the available update")
    }
    try check(update.localFrame.width >= 44 && update.localFrame.height >= 28
      && playfield.bounds.contains(update.localFrame)
      && updatedControls.filter { $0 !== update && $0.accessibilityRole() == .button }
        .allSatisfy { !$0.localFrame.intersects(update.localFrame) }, "Update icon lost its distinct input target")
    try check(update.accessibilityPerformPress(), "Update icon lost its accessible action")
    playfield.handleClick(at: CGPoint(x: update.localFrame.midX, y: update.localFrame.midY))
    try check(updatesOpened == 2, "Update mouse and accessibility actions diverged")
    var next = flow!
    next.startGame()
    flow = next
    renderScreen()
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    try check(playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement }
      .contains(where: { $0.accessibilityLabel() == "Settings" }) != true,
      "The home Settings control remained on the rating screen")
    try check(playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement }
      .contains(where: { $0.accessibilityLabel()?.contains("1.7") == true }) != true,
      "The update reminder appeared outside the home screen")
    print("PASS all Play content families and the Settings control use distinct targets")
  }
  fileprivate func testSequelReleaseStatus() async throws {
    if window == nil { buildInterface() }
    loadContent()
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "Missing bundled sequel catalogue")
    }
    rebuildLevelCatalogue(discovery)
    for (engine, count, packCount, status) in [
      (LevelSourceEngine.lemmings2, 120, 12, LevelContentStatus.complete),
      (.lemmings3, 90, 3, .beta),
    ] {
      let packs = levelCatalogue.packs.filter { $0.engine == engine }
      try check(packs.count == packCount && packs.flatMap(\.levels).count == count
        && packs.allSatisfy { $0.status == status && $0.levels.allSatisfy { $0.status == status } },
        "The bundled \(engine.displayName) catalogue has the wrong release status")
    }
    try check(library.entries.first(where: { $0.title == .lemmings2TheTribes })?.detail == ""
      && library.entries.first(where: { $0.title == .lemmings3TheChronicles })?.detail == "",
      "The library shows internal verification ratings for the sequels")
    let actions = playMenuItems().map(\.action)
    try check(actions.contains(.browse(.lemmings2)) && actions.contains(.browse(.lemmings3)),
      "The Play menu lost a sequel destination")
    returnToLibrary()
    window.setContentSize(CGSize(width: 900, height: 620))
    window.contentView?.layoutSubtreeIfNeeded()
    renderScreen()
    let bitmap = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds)!
    playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
    try FileManager.default.createDirectory(atPath: ".build/release-1.9", withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: ".build/release-1.9/home-status.png"))
    let sequel = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(),
      selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try check(sequel.window?.title.contains("Beta") == false
      && sequel.window?.title.contains("Preview") == false,
      "The Chronicles window shows a verification rating")
    sequel.stop(); sequel.close()
    print("PASS Sequel verification stays in the catalogue and out of the menus and window")
  }

  fileprivate func testHomeContentFamilyFiltering() throws {
    GameScreen.shared.dismissAll()
    let originalCatalogue = levelCatalogue
    let originalFamilies = levelBrowserPackFamilies
    let originalPackSelection = levelBrowserPackSelection
    let originalDataSets = dataSets
    let originalFanPacks = fanPacks
    let originalBrowserFanPacks = levelBrowserFanPacks
    let originalInvalidFanPacks = levelBrowserInvalidFanPacks
    let originalInvalidFanPackRevisions = levelBrowserInvalidFanPackRevisions
    let originalLibrary = library
    let originalFlow = flow
    let originalActiveTitle = activeTitle
    let originalLaunchMode = launchMode
    let fanProgressKey = ArcadeStore.shared.progressKey("FanLevelsPassed")
    let originalFanProgress = UserDefaults.standard.object(forKey: fanProgressKey)
    let fanCountsKey = "FanLevelCountsV2"
    let originalFanCounts = UserDefaults.standard.object(forKey: fanCountsKey)
    defer {
      GameScreen.shared.dismissAll()
      levelCatalogue = originalCatalogue
      levelBrowserPackFamilies = originalFamilies
      levelBrowserPackSelection = originalPackSelection
      dataSets = originalDataSets
      fanPacks = originalFanPacks
      levelBrowserFanPacks = originalBrowserFanPacks
      levelBrowserInvalidFanPacks = originalInvalidFanPacks
      levelBrowserInvalidFanPackRevisions = originalInvalidFanPackRevisions
      library = originalLibrary
      flow = originalFlow
      activeTitle = originalActiveTitle
      launchMode = originalLaunchMode
      if let originalFanProgress {
        UserDefaults.standard.set(originalFanProgress, forKey: fanProgressKey)
      } else {
        UserDefaults.standard.removeObject(forKey: fanProgressKey)
      }
      if let originalFanCounts {
        UserDefaults.standard.set(originalFanCounts, forKey: fanCountsKey)
      } else {
        UserDefaults.standard.removeObject(forKey: fanCountsKey)
      }
    }

    let installedFanPack = URL(fileURLWithPath: "0384-Gronklems-1.zip")
    let removedFanPack = URL(fileURLWithPath: "0386-Gronklems-1.zip")
    UserDefaults.standard.set([
      FanLevelLibrary.Progress.identifier(
        pack: installedFanPack, label: "Installed level"),
      FanLevelLibrary.Progress.identifier(
        pack: removedFanPack, label: "Removed level"),
    ], forKey: fanProgressKey)
    try check(FanLevelLibrary.Progress.passedCount(for: [installedFanPack]) == 1,
      "Fan progress included a pass from a removed pack")
    FanLevelLibrary.Progress.setCount(1, for: installedFanPack)
    fanPacks = [installedFanPack]
    dataSets = []
    let sequelTotal = SequelFanPackStore.standard().listings().reduce(0) { $0 + $1.levelCount }
    try check(fanHomeStatus() == "1/\(1 + sequelTotal)",
      "The Fan Lemmings home row included progress from a removed pack")
    library = UnifiedGameLibrary(entries: [
      .init(title: .lemmings, total: 1),
    ])
    flow = ClassicGameFlow(ranks: [
      ClassicRank(name: "Fun", levelIndices: [0]),
    ])
    activeTitle = nil
    launchMode = .quest
    launchTitle(.lemmings)
    try check(flow?.screen == .title && activeTitle == nil,
      "The all-level run started the previous flow when its release could not load")
    try check(!Self.shouldSkipDetectedDataSet(
      kind: .scanned,
      title: .lemmings,
      identifierKey: "lemmings-LEVEL-120",
      loadedOfficialKeys: ["lemmings-LEVEL-120"])
      && Self.shouldSkipDetectedDataSet(
        kind: .originalLemmings,
        title: .lemmings,
        identifierKey: "lemmings-LEVEL-120",
        loadedOfficialKeys: ["lemmings-LEVEL-120"]),
      "A title-like scanned campaign used the official duplicate rule")
    let questCandidates: [(title: ClassicTitle?, kind: ClassicDataSet.Kind)] = [
      (title: .lemmings, kind: .scanned),
      (title: .lemmings, kind: .originalLemmings),
      (title: .ohYesMoreLemmings, kind: .scanned),
    ]
    try check(Self.nonFanQuestDataSetIndex(
      for: .lemmings, in: questCandidates) == 1
      && Self.nonFanQuestDataSetIndex(
        for: .ohYesMoreLemmings, in: questCandidates) == 2,
      "The all-level run did not select the non-fan data set")

    let packs = HomeContentFamily.allCases.enumerated().map { index, family in
      LevelCataloguePack(
        engine: family == .lemmings2 ? .lemmings2
          : family == .lemmings3 ? .lemmings3 : .classic,
        id: "home-family-\(index)",
        name: family.displayName,
        status: .complete,
        levels: [])
    }
    levelCatalogue = LevelCatalogue(revision: "home-family-test", packs: packs)
    levelBrowserPackFamilies = Dictionary(uniqueKeysWithValues:
      zip(packs, HomeContentFamily.allCases).map {
        (browserPackKey($0.0), $0.1)
      })
    try check(levelBrowserPacks(for: nil).map(\.id) == packs.map(\.id),
      "The File menu Level Select route lost part of the full catalogue")
    for (pack, family) in zip(packs, HomeContentFamily.allCases) {
      try check(levelBrowserPacks(for: family).map(\.id) == [pack.id],
        "The \(family.displayName) home route included another content family")
    }

    let releaseFamilies: [(ClassicTitle?, HomeContentFamily)] = [
      (.lemmings, .classic),
      (.ohNoMoreLemmings, .ohNo),
      (.xmasLemmings1991, .holiday),
      (.xmasLemmings1992, .holiday),
      (.holidayLemmings1993, .holiday),
      (.holidayLemmings1994, .holiday),
      (.ohYesMoreLemmings, .ohYes),
      (.lemmings2TheTribes, .lemmings2),
      (.lemmings3TheChronicles, .lemmings3),
      (nil, .fan),
    ]
    try check(releaseFamilies.allSatisfy {
      HomeContentFamily.family(for: $0.0) == $0.1
    } && HomeContentFamily.family(for: .lemmings, kind: .scanned) == .fan
      && HomeContentFamily.family(
        for: .lemmings2TheTribes, kind: .scanned) == .fan
      && HomeContentFamily.family(
        for: .ohYesMoreLemmings, kind: .scanned) == .ohYes,
      "A release or imported Classic pack was assigned to the wrong home family")

    let identity = LevelCatalogueIdentity(
      engine: .classic, packID: "live-pack", levelID: "level-1")
    func livePack(_ availability: LevelAvailability) -> LevelCataloguePack {
      LevelCataloguePack(
        engine: .classic,
        id: identity.packID,
        name: "Live pack",
        status: .complete,
        levels: [LevelCatalogueEntry(
          identity: identity,
          packName: "Live pack",
          levelName: "Live level",
          number: 1,
          status: .complete,
          availability: availability)])
    }
    let lockedPack = livePack(.locked)
    levelBrowserFanPacks[lockedPack.id] = installedFanPack
    levelCatalogue = LevelCatalogue(
      revision: "home-family-live-pack", packs: [lockedPack])
    presentLevelPackBrowser(packs: [lockedPack], title: "Live family")
    levelCatalogue = LevelCatalogue(
      revision: "home-family-live-pack", packs: [livePack(.available)])
    func descendants(of view: NSView) -> [NSView] {
      [view] + view.subviews.flatMap { descendants(of: $0) }
    }
    guard let packPage = GameScreen.shared.controllerPage(in: window),
          let packCarousel = descendants(of: packPage)
            .compactMap({ $0 as? LevelCoverFlowView }).first,
          let browse = descendants(of: packPage).compactMap({ $0 as? NSButton })
            .first(where: { $0.title == "Browse levels" }) else {
      throw IntegrationFailure(message: "The family pack browser did not open")
    }
    invalidateResolvedFanPack(id: lockedPack.id)
    try check(packCarousel.selectedItem?.isAvailable == false
      && packCarousel.selectedItem?.detail.hasPrefix("Unavailable") == true
      && FanLevelLibrary.knownLevelCount(in: installedFanPack) == nil
      && levelBrowserInvalidFanPacks.contains(lockedPack.id)
      && levelBrowserInvalidFanPackRevisions[lockedPack.id]
        == Self.fanPackFileRevision(installedFanPack),
      "Invalidating a pack did not refresh its open CoverFlow card")
    levelCatalogue = LevelCatalogue(
      revision: "home-family-live-pack", packs: [livePack(.available)])
    levelBrowserInvalidFanPacks.remove(lockedPack.id)
    levelBrowserInvalidFanPackRevisions[lockedPack.id] = nil
    refreshOpenLevelPackBrowser()
    browse.performClick(nil)
    guard let levelPage = GameScreen.shared.controllerPage(in: window),
          levelPage !== packPage,
          let levels = descendants(of: levelPage)
            .compactMap({ $0 as? LevelCoverFlowView }).first else {
      throw IntegrationFailure(message: "The family route did not open its level carousel")
    }
    try check(levels.selectedItem?.isAvailable == true,
      "The family route opened a stale pack after catalogue availability changed")
    print("PASS home families filter the typed catalogue without changing release identities")
  }
  fileprivate func testClassicRatingBrowser() async throws {
    GameScreen.shared.dismissAll()
    func descendants(of view: NSView) -> [NSView] {
      [view] + view.subviews.flatMap { descendants(of: $0) }
    }
    let originalLevelSelections = levelBrowserLevelSelections
    defer {
      GameScreen.shared.dismissAll()
      levelBrowserLevelSelections = originalLevelSelections
    }

    let names = ["Fun", "Tricky", "Taxing", "Mayhem"]
    var ranksByLevelID: [String: String] = [:]
    let entries = names.enumerated().flatMap { rankIndex, rank in
      (0..<30).map { levelIndex in
        let levelID = "\(rankIndex)-\(levelIndex)"
        ranksByLevelID[levelID] = rank
        return LevelCatalogueEntry(
          identity: .init(engine: .classic, packID: "classic-ratings", levelID: levelID),
          packName: "Lemmings",
          levelName: "\(rank) \(levelIndex + 1)",
          number: rankIndex * 30 + levelIndex + 1,
          status: .complete)
      }
    }
    let pack = LevelCataloguePack(
      engine: .classic, id: "classic-ratings", name: "Lemmings",
      status: .complete, levels: entries)
    let ratings = Self.classicBrowserRatings(in: pack) {
      ranksByLevelID[$0.identity.levelID]
    }
    try check(ratings.map(\.name) == names,
      "Classic ratings did not keep their original order and names")

    presentClassicRatingBrowser(pack: pack, ratings: ratings)
    guard let ratingPage = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
          let fun = descendants(of: ratingPage).compactMap({ $0 as? NSButton })
            .first(where: { $0.title == "Fun  30 levels" }),
          let tricky = descendants(of: ratingPage).compactMap({ $0 as? NSButton })
            .first(where: { $0.title == "Tricky  30 levels" }) else {
      throw IntegrationFailure(message: "Classic release did not open its rating browser")
    }
    window.contentView?.layoutSubtreeIfNeeded()
    try check(ratingPage.controllerInitialControl === fun
      && tricky.isEnabled,
      "Classic rating browser did not expose Fun and Tricky as direct choices")
    ratingPage.displayIfNeeded()
    let bitmap = ratingPage.bitmapImageRepForCachingDisplay(in: ratingPage.bounds)!
    ratingPage.cacheDisplay(in: ratingPage.bounds, to: bitmap)
    let capture = URL(fileURLWithPath: ".build/classic-rating-browser.png")
    try FileManager.default.createDirectory(
      at: capture.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(to: capture)
    fun.performClick(nil)
    guard let levelPage = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
          levelPage !== ratingPage,
          let levelCarousel = descendants(of: levelPage)
            .compactMap({ $0 as? LevelCoverFlowView }).first else {
      throw IntegrationFailure(message: "Classic rating did not open its level browser")
    }
    window.contentView?.layoutSubtreeIfNeeded()
    try check(levelCarousel.selectedItem?.detail.hasPrefix("Fun 1/30") == true,
      "Classic level browser lost its selected rating and local level number")
    let controls = descendants(of: ratingPage).compactMap { $0 as? NSButton }
    try check(controls.allSatisfy { $0.frame.width >= 44 && $0.frame.height >= 44 },
      "Classic rating browser has an undersized input target")
    print("PASS Classic releases restore rating selection before level selection")
  }
  fileprivate func testLevelBrowserRouteIntegrity() async throws {
    GameScreen.shared.dismissAll()
    GameScreen.shared.gameWindow = window
    let folder = URL(fileURLWithPath: ".build/content-browser")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let archive = folder.appendingPathComponent("route-change-fixture")
    defer {
      try? FileManager.default.removeItem(at: archive)
      GameScreen.shared.dismissAll()
    }
    try Data("before".utf8).write(to: archive, options: .atomic)
    guard let fingerprint = FanLevelLibrary.archiveFingerprint(archive) else {
      throw IntegrationFailure(message: "The route fixture could not be fingerprinted")
    }
    let identity = LevelCatalogueIdentity(
      engine: .classic, packID: "fan:fixture", levelID: "fixture.lvl#-1")
    let entry = LevelCatalogueEntry(
      identity: identity,
      packName: "Fixture pack",
      levelName: "Fixture level",
      number: 1,
      status: .unverified)
    levelCatalogue = LevelCatalogue(revision: "route-fixture", packs: [
      .init(engine: .classic, id: identity.packID, name: "Fixture pack",
        status: .unverified, levels: [entry]),
    ])
    levelBrowserRoutes = [identity: .fan(
      pack: archive,
      entry: .init(file: "fixture.lvl", section: nil, label: "Fixture level"),
      archiveFingerprint: fingerprint)]
    launchMode = .quest
    try Data("after".utf8).write(to: archive, options: .atomic)
    startBrowserLevel(identity)
    for _ in 0..<200 where levelBrowserLaunchTask != nil {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    try check(levelBrowserLaunchTask == nil,
      "The changed fan route did not finish its background validation")
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Fixture level",
      "The real browser route did not reject changed fan bytes")
    try check(launchMode == .quest,
      "A rejected browser route changed the current run mode")
    GameScreen.shared.dismissAll()

    levelCatalogue = LevelCatalogue(revision: "route-fixture-2", packs: [])
    startBrowserLevel(identity)
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Level unavailable",
      "The real browser route did not report a removed catalogue entry")
    print("PASS changed and removed level routes fail visibly")
  }

  fileprivate func testJourneyCompletionLoadsUnopenedFanPack() async throws {
    if window == nil { buildInterface() }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("journey-transition-\(UUID().uuidString)")
    let oldArcade = ArcadeStore.shared, oldCache = playlistStoreCache, oldSequenceStore = sequencePlaylistStore
    let defaultsName = "journey-transition-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: defaultsName)!
    let arcade = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil, defaults: defaults)
    try check(arcade.addProfile(initials: "NEW", portrait: 0, select: true) != nil,
      "The journey transition fixture could not create an isolated player")
    ArcadeStore.shared = arcade
    defer {
      returnToLibrary(); ArcadeStore.shared = oldArcade
      playlistStoreCache = oldCache; sequencePlaylistStore = oldSequenceStore
      GameScreen.shared.dismissAll(); defaults.removePersistentDomain(forName: defaultsName)
      try? FileManager.default.removeItem(at: directory)
    }
    settings.music = .silent; loadContent()
    guard let journey = LearningJourneyLibrary.journey,
          let index = journey.lessons.firstIndex(where: { $0.entry.levelNameSnapshot == "Snuggle up to a Lemming" }) else {
      throw IntegrationFailure(message: "The completion regression lesson is missing")
    }
    guard let next = journey.lessons.first(where: { $0.entry.identity.packID == "fan:lldb-547" }) else {
      throw IntegrationFailure(message: "The unopened fan-pack fixture is missing")
    }
    let entries = [journey.lessons[index].entry, next.entry]
    _ = arcade.addProfile(initials: "PAL", portrait: 2, select: false)
    for hotSeat in [false, true] {
      if hotSeat {
        arcade.prepareHotSeat()
        try check(arcade.startNewHotSeat(), "The transition Hot Seat could not start")
      }
      guard let discovery = await makeLevelBrowserDiscoveryTask().value else { throw IntegrationFailure(message: "The cold catalogue could not load") }
      rebuildLevelCatalogue(discovery)
      try check(levelBrowserRoutes[entries[1].identity] == nil, "The fan fixture was already resolved")
      let store = try LevelPlaylistStore(file: directory.appendingPathComponent("playlist-\(hotSeat).json"))
      let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title, entries: entries)
      try store.add(playlist)
      let run = try LevelSequenceRun.playlist(playlist, pool: .init(id: LearningJourney.version, summary: LearningJourney.title))
      try store.startRun(run, hotSeatID: arcade.hotSeatID)
      playlistStoreCache = (arcade.records.activeProfileID, store); sequencePlaylistStore = store
      try check(try recoveryStore.latest(profileID: arcade.playingProfileID, hotSeatID: arcade.hotSeatID) == nil,
        "The journey transition fixture inherited an unrelated checkpoint")
      let resume = homeMenuItems().first
      try check(resume?.action == .fullQuest && resume?.title == MobileHomeArt.journeyAction(run: run).title.uppercased(),
        "Home did not show the saved journey and its position without a checkpoint")
      if !hotSeat {
        renderScreen()
        let image = ReplayFrameCapture.image(size: playfield.bounds.size) { ReplayFrameCapture.draw(playfield, in: playfield.bounds) }
        try NSBitmapImageRep(cgImage: image!).representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: ".build/journey-resume-menu.png"))
      }
      if hotSeat { startActiveSequence() } else { resumeHomeSequence(journeyOnly: true) }
      for _ in 0..<3000 where levelBrowserLoadTask != nil || playlistFanLoadTask != nil || levelBrowserLaunchTask != nil { try await Task.sleep(nanoseconds: 10_000_000) }
      try check(sequencePlayingIdentity == entries[0].identity, "The completed official lesson did not start")
      try check(continueActiveSequence(completed: entries[0].identity, runID: run.id), "The completion action was rejected")
      for _ in 0..<3000 where playlistFanLoadTask != nil || levelBrowserLaunchTask != nil { try await Task.sleep(nanoseconds: 10_000_000) }
      try check(sequencePlayingIdentity == entries[1].identity && fanPlaying && artworkLevel?.title == entries[1].levelNameSnapshot,
        "Completion did not load the unopened next fan lesson (Hot Seat: \(hotSeat))")
      try check(store.activeRun?.id == run.id && store.activeRunHotSeatID == arcade.hotSeatID && store.learningProgress(hotSeatID: arcade.hotSeatID).completed.contains(entries[0].identity),
        "Completion lost run ownership or the official lesson win")
      if hotSeat { try check(store.learningProgress.completed.isEmpty, "Hot Seat completion changed Solo learning progress") }
      returnToLibrary(); GameScreen.shared.dismissAll()
    }
    print("PASS Snuggle completion loads the unopened next fan pack in Solo and Hot Seat")
  }

  /// Every journey lesson must resolve against the live catalogue, or no
  /// journey session can start.
  fileprivate func testLearningJourneyEntriesResolve() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    settings.music = .silent; loadContent()
    guard let journey = LearningJourneyLibrary.journey else {
      throw IntegrationFailure(message: "The bundled learning journey did not load")
    }
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "The level catalogue did not load")
    }
    rebuildLevelCatalogue(discovery)
    let failures: Set<String> = await withCheckedContinuation { continuation in
      ensureFanPacksResolved(for: journey.lessons.map(\.entry), title: "Journey test") { continuation.resume(returning: $0) }
    }
    try check(failures.isEmpty, "Journey fan packs did not resolve: \(failures.sorted().prefix(5))")
    let bundledPacks = Bundle.main.resourceURL!.appendingPathComponent("LevelPacks").resolvingSymlinksInPath().path + "/"
    for lesson in journey.lessons where lesson.entry.identity.packID.hasPrefix("fan:") {
      guard case let .fan(archive, _, _)? = levelBrowserRoutes[lesson.entry.identity] else {
        throw IntegrationFailure(message: "Journey fan lesson has no local archive")
      }
      try check(archive.resolvingSymlinksInPath().path.hasPrefix(bundledPacks),
        "Journey depends on a fan archive outside the app: " + archive.path)
    }

    let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
      pool: .init(id: LearningJourney.version, summary: LearningJourney.title),
      entries: journey.lessons.map(\.entry))
    var blocked: [String: [String]] = [:]
    for lesson in journey.lessons where !sequenceEntryCanStart(lesson.entry, run: run) {
      let kind: String
      switch playlistResolution(for: lesson.entry) {
      case .available: kind = "available"
      case .locked: kind = "locked"
      case .unavailable: kind = "unavailable"
      case .changed:
        kind = "changed"
        let live = playlistSourceRevision(for: lesson.entry.identity) ?? "none"
        blocked["revisions", default: []].append("\(lesson.entry.packNameSnapshot): saved \(lesson.entry.sourceRevision.prefix(12)) live \(live.prefix(12))")
      case .missing: kind = "missing"
      }
      blocked[kind, default: []].append(lesson.entry.packNameSnapshot + " / " + lesson.entry.levelNameSnapshot)
    }
    try check(blocked.isEmpty, "Journey lessons cannot start: " + blocked.map {
      "\($0.key) \($0.value.count), e.g. \($0.value.prefix(3).joined(separator: "; "))"
    }.sorted().joined(separator: " | "))
    print("PASS all \(journey.lessons.count) journey lessons resolve and pass session preflight")
  }

  fileprivate func testLearningJourneySessionsStart() async throws {
    if window == nil { buildInterface() }
    guard let journey = LearningJourneyLibrary.journey else {
      throw IntegrationFailure(message: "The bundled learning journey did not load")
    }
    // The menu theme is random for each launch. These checks follow a module
    // from the menu into the journey, so they need the Amiga intro module.
    let previousMenuTheme = menuTheme
    menuTheme = .amigaIntro
    defer { menuTheme = previousMenuTheme }
    let previousMusic = settings.music
    let previousMusicVolume = settings.musicVolume
    let previousShuffleMusic = settings.shuffleMusic
    let previousAlternates = settings.djIncludesOtherSoundtracks
    let previousLevelMusic = levelMusic
    let previousAudioMuted = audioMuted
    let previousMusicDirectory = UserDefaults.standard.string(forKey: musicPathKey)
    UserDefaults.standard.removeObject(forKey: musicPathKey)
    settings.music = .silent
    loadContent()
    settings.music = .amigaModules
    settings.musicVolume = 0.5
    settings.shuffleMusic = false
    settings.djIncludesOtherSoundtracks = true
    levelMusic = nil
    audioMuted = false
    applyAudioSettings()
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("learning-sessions-\(UUID().uuidString)")
    let previousArcade = ArcadeStore.shared
    let previousCache = playlistStoreCache
    let previousSequenceStore = sequencePlaylistStore
    let defaultsName = "learning-sessions-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: defaultsName)!
    let arcade = ArcadeStore(file: directory.appendingPathComponent("records.json"),
      bundledProofs: nil, defaults: defaults)
    ArcadeStore.shared = arcade
    defer {
      prepareLibrary(preservingMusic: false, resumeMusic: false)
      settings.music = previousMusic
      settings.musicVolume = previousMusicVolume
      settings.shuffleMusic = previousShuffleMusic
      settings.djIncludesOtherSoundtracks = previousAlternates
      levelMusic = previousLevelMusic
      audioMuted = previousAudioMuted
      if let previousMusicDirectory { UserDefaults.standard.set(previousMusicDirectory, forKey: musicPathKey) }
      else { UserDefaults.standard.removeObject(forKey: musicPathKey) }
      applyAudioSettings()
      ArcadeStore.shared = previousArcade
      playlistStoreCache = previousCache
      sequencePlaylistStore = previousSequenceStore
      GameScreen.shared.dismissAll()
      defaults.removePersistentDomain(forName: defaultsName)
      try? FileManager.default.removeItem(at: directory)
    }
    try check(arcade.addProfile(initials: "PAL", portrait: 2, select: false) != nil,
      "The journey test could not create a Hot Seat guest")
    let store = try LevelPlaylistStore(file: directory.appendingPathComponent("playlists.json"))
    try store.add(journey.playlist())
    playlistStoreCache = (arcade.records.activeProfileID, store)
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "The journey catalogue could not load")
    }
    rebuildLevelCatalogue(discovery)
    let entries = journey.lessons.map(\.entry)
    // Migrate both Solo and Hot Seat queues without changing ownership or progress.
    let migrationFile = directory.appendingPathComponent("migration.json")
    let migrationStore = try LevelPlaylistStore(file: migrationFile)
    try migrationStore.add(journey.playlist())
    let oldPool = try LevelPool(id: "learning-11", summary: "Earlier journey")
    let solo = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID), pool: oldPool,
      entries: Array(entries.prefix(3)), currentIndex: 1)
    try migrationStore.startRun(solo, hotSeatID: nil)
    let withdrawn = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fan:withdrawn", levelID: "1"),
      catalogueRevision: "test", sourceRevision: "test", packNameSnapshot: "Withdrawn", levelNameSnapshot: "Withdrawn", levelNumberSnapshot: 1)
    let shared = try LevelSequenceRun(source: solo.source, pool: oldPool,
      entries: [entries[0], withdrawn, entries[2]], currentIndex: 1)
    try migrationStore.startRun(shared, hotSeatID: "shared-owner")
    let progressBefore = migrationStore.learningProgress
    try migrationStore.migrateLearningJourney(journey)
    try check(migrationStore.activeRun?.id == shared.id && migrationStore.activeRunHotSeatID == "shared-owner"
      && migrationStore.activeRun?.currentEntry.identity == entries[1].identity
      && migrationStore.activeRun?.pool.id == LearningJourney.version,
      "Community migration lost owner/run identity or retained a withdrawn lesson")
    try check(migrationStore.savedRuns.first?.run.id == solo.id && migrationStore.savedRuns.first?.hotSeatID == nil
      && migrationStore.savedRuns.first?.run.currentEntry.identity == entries[1].identity
      && migrationStore.learningProgress == progressBefore,
      "Community migration changed saved Solo ownership or fabricated progress")
    let restored = try LevelPlaylistStore(file: migrationFile)
    try check(restored.activeRun == migrationStore.activeRun && restored.savedRuns.map(\.run) == migrationStore.savedRuns.map(\.run)
      && restored.savedRuns.map(\.hotSeatID) == migrationStore.savedRuns.map(\.hotSeatID),
      "Community migration was not persistent and idempotent")
    // A long old run resumes at its frontier. Skipped openers wait in "Come back to these".
    let longFile = directory.appendingPathComponent("long-migration.json")
    let longStore = try LevelPlaylistStore(file: longFile)
    try longStore.add(journey.playlist())
    let longRun = try LevelSequenceRun(source: solo.source, pool: .init(id: "learning-17", summary: "Earlier journey"),
      entries: [entries[0], entries[1], entries[15], withdrawn], currentIndex: 3)
    try longStore.startRun(longRun, hotSeatID: nil)
    let campaignWin = entries[16].identity
    let longReopened = try LevelPlaylistStore(file: longFile) { $0 == campaignWin }
    let longRevisit = longReopened.learningProgress.revisit(in: journey).map(\.identity)
    try check(longReopened.activeRun?.currentEntry.identity == entries[17].identity
      && longRevisit == entries[2..<15].map(\.identity)
      && longReopened.learningProgress.completed.isEmpty,
      "A revised journey requeued skipped openers or a campaign win after a long run")
    let futureRun = try LevelSequenceRun(source: solo.source, pool: .init(id: "learning-999", summary: "Future"), entries: [withdrawn])
    try check(try journey.migrating(futureRun) == futureRun, "Community migration downgraded a future journey")
    let custom = try LevelSequenceRun(source: .playlist(UUID()), pool: oldPool, entries: [withdrawn])
    try check(try journey.migrating(custom) == custom, "Community migration changed a user playlist")
    let finished = try LevelSequenceRun(source: solo.source, pool: oldPool, entries: entries + [withdrawn], currentIndex: entries.count)
    try check(try journey.migrating(finished) == nil, "An exhausted revised path repeated completed visits")
    var encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(journey)) as! [String: Any]
    var rows = encoded["lessons"] as! [[String: Any]]
    var placement = rows[0]["placement"] as! [String: Any]
    placement["sourceRevision"] = "stale"; rows[0]["placement"] = placement; encoded["lessons"] = rows
    let invalid = try JSONDecoder().decode(LearningJourney.self, from: JSONSerialization.data(withJSONObject: encoded))
    var rejected = false
    do { _ = try invalid.validated() } catch { rejected = true }
    try check(rejected, "Runtime accepted stale community placement evidence")
    print("PASS community placement validation and saved Solo/Hot Seat migration")
    let first = entries[0].identity
    try check(entries.count > 1 && entries[1].identity.packID.hasPrefix("fan:"),
      "The second journey lesson is not a fan level")
    guard let moduleRoot = BundledGameResources.music("lemmings_music_mod") else {
      throw IntegrationFailure(message: "The bundled Classic music is missing")
    }
    let openingTrack = moduleRoot.appendingPathComponent("cancan.mod").standardizedFileURL
    let nextTrack = moduleRoot.appendingPathComponent("lemming1.mod").standardizedFileURL
    func sameFile(_ actual: URL?, _ expected: URL) -> Bool {
      actual?.resolvingSymlinksInPath().standardizedFileURL
        == expected.resolvingSymlinksInPath().standardizedFileURL
    }
    guard let lemmingsIndex = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "The bundled Lemmings campaign is missing")
    }
    gamePicker.selectItem(at: lemmingsIndex)
    selectDataSet()
    returnToLibrary()
    music.stop(); soundtrack.stop(); dj.stop()
    music.loadLibrary(at: moduleRoot)
    try check(music.play(url: openingTrack) != nil,
      "The opening Can-Can module could not load")
    try music.start()
    music.setVolume(settings.musicVolume)
    try check(music.isOutputRunning && sameFile(music.currentURL, openingTrack),
      "The opening Can-Can module did not start")
    func waitForLaunch(keepingOutgoingTrack outgoing: URL? = nil) async throws {
      var previousSeconds = music.sourceSeconds
      for _ in 0..<3000 where playlistFanLoadTask != nil || levelBrowserLaunchTask != nil {
        if let outgoing {
          try check(music.isOutputRunning && sameFile(music.currentURL, outgoing)
            && music.sourceSeconds >= previousSeconds,
            "The outgoing module stopped or restarted while the next lesson loaded")
          previousSeconds = music.sourceSeconds
        }
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      try check(playlistFanLoadTask == nil && levelBrowserLaunchTask == nil,
        "The journey session launch did not finish")
    }
    func buttons(_ view: NSView) -> [NSButton] {
      (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }
    startLearningEntries(entries, in: store)
    try await waitForLaunch(keepingOutgoingTrack: openingTrack)
    try check(store.activeRun?.currentEntry.identity == first
      && sequencePlayingIdentity == first && !arcade.hotSeatIsActive
      && music.isOutputRunning && music.currentURL != nil
      && !music.muted && music.volume > 0,
      "New solo did not start the learning journey: run=\(String(describing: store.activeRun?.currentEntry.identity)), sequence=\(String(describing: sequencePlayingIdentity)), music=\(music.isOutputRunning), muted=\(music.muted), page=\(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() ?? "none")")
    let firstSoloID = store.activeRun!.id
    try check(sameFile(music.currentURL, openingTrack),
      "The first journey lesson did not start Can-Can")
    let openingAdvanced = try await waitUntil(3) { music.sourceSeconds > 0.2 }
    try check(openingAdvanced, "The opening module did not advance before handoff")
    let beforeLegacyWin = music.sourceSeconds
    updateDJTelemetry(.init(savedCount: 1, requiredCount: 1, didWin: true, isComplete: true))
    try check(dj.isPlaying && !sameFile(dj.currentURL, openingTrack) && music.isOutputRunning
      && music.sourceSeconds >= beforeLegacyWin,
      "The first journey win suppressed celebration or restarted its legacy tune")
    finishDJToLegacyMusicHandoff()
    resultMusic.begin(attempt: arcadeRunID)
    let beforeRetry = music.sourceSeconds
    retry()
    try check(resultMusic.owner == nil, "Retry kept the previous result filter")
    try check(sequencePlayingIdentity == first && music.isOutputRunning
      && sameFile(music.currentURL, openingTrack)
      && music.sourceSeconds >= beforeRetry && !music.isVinylBraking,
      "Retry restarted or braked the first journey lesson's music")
    let retryAdvanced = try await waitUntil(2) { music.sourceSeconds > beforeRetry }
    try check(retryAdvanced, "The opening module stopped advancing after retry")
    let beforeHandoff = music.sourceSeconds
    try check(continueActiveSequence(completed: first, runID: firstSoloID),
      "The first journey lesson did not advance")
    try check(music.isOutputRunning && sameFile(music.currentURL, openingTrack)
      && music.sourceSeconds >= beforeHandoff,
      "Handoff stopped or restarted the outgoing module")
    let duringHandoff = music.sourceSeconds
    try await waitForLaunch(keepingOutgoingTrack: openingTrack)
    try check(store.activeRun?.currentEntry.identity == entries[1].identity
      && sequencePlayingIdentity == entries[1].identity && fanPlaying,
      "The second journey lesson did not start: fan=\(fanPlaying), sequence=\(String(describing: sequencePlayingIdentity)), page=\(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() ?? "none")")
    try check(music.isOutputRunning && sameFile(music.currentURL, openingTrack)
      && music.sourceSeconds >= duringHandoff,
      "The outgoing module did not continue during the second lesson: running=\(music.isOutputRunning), url=\(music.currentURL?.lastPathComponent ?? "none"), seconds=\(music.sourceSeconds) from \(duringHandoff), soundtrack=\(soundtrack.isPlaying ? soundtrack.currentURL?.lastPathComponent ?? "?" : "stopped"), dj=\(dj.isPlaying ? dj.currentURL?.lastPathComponent ?? "?" : "stopped"), handoff=\(legacyMusicHandoffTask != nil), identity=\(startedMusicIdentity ?? "none")")
    try check(dj.isPlaying && sameFile(dj.currentURL, nextTrack),
      "The second journey lesson did not select lemming1.mod: DJ playing=\(dj.isPlaying), URL=\(dj.currentURL?.path ?? "none")")
    let beforeInterruptedBridge = music.sourceSeconds
    dj.stop()
    let recovered = try await waitUntil(2) {
      legacyMusicHandoffTask == nil && music.isOutputRunning
        && music.volume >= settings.musicVolume * 0.95
    }
    try check(recovered && music.sourceSeconds >= beforeInterruptedBridge
      && sameFile(music.currentURL, openingTrack),
      "A stopped incoming deck did not restore the outgoing module")
    let retried = try await waitUntil(2) {
      dj.isPlaying && sameFile(dj.currentURL, nextTrack)
    }
    try check(retried, "The second lesson's music did not restart after its output stopped")
    let beforeReversal = music.sourceSeconds
    try check(playLearningJourneyMusic(assignedName: "cancan", game: "classic", position: 17)
      && music.isOutputRunning && sameFile(music.currentURL, openingTrack)
      && music.sourceSeconds >= beforeReversal,
      "A rapid return to Can-Can restarted the outgoing module")
    let reversed = try await waitUntil(5) {
      !dj.isPlaying && music.isOutputRunning && music.sourceSeconds > beforeReversal
    }
    try check(reversed, "The DJ did not retire after the bridge reversed to Can-Can")
    // The offscreen window does not consume the visibility-gated start countdown.
    playfield.startCountdown.cancel(); isPaused = false; userPausedMusic = false
    let beforeSecondMix = music.sourceSeconds
    try check(playLearningJourneyMusic(assignedName: "lemming1", game: "classic", position: 1)
      && music.isOutputRunning && music.sourceSeconds >= beforeSecondMix
      && dj.isPlaying && sameFile(dj.currentURL, nextTrack),
      "The bridge did not resume the second lesson from the original module position")
    let retired = try await waitUntil(5) {
      !music.isOutputRunning && dj.isPlaying && sameFile(dj.currentURL, nextTrack)
    }
    try check(retired, "The outgoing module did not retire after the level handoff")
    let beforeCelebration = dj.currentURL
    updateDJTelemetry(.init(savedCount: 1, requiredCount: 1, didWin: true, isComplete: true))
    try check(dj.currentURL != beforeCelebration,
      "The learning journey suppressed its completed-win arrangement change")
    let celebrated = dj.currentURL
    updateDJTelemetry(.init(savedCount: 1, requiredCount: 1, didWin: true, isComplete: true))
    try check(dj.currentURL == celebrated, "The journey repeated its celebration cue")
    returnToLibrary()
    let subsetOwner = arcade.records.activeProfileID, subsetSession = arcade.hotSeatID
    startLearningEntries([entries[1]], in: store, allowsFullRestart: false)
    try await waitForLaunch()
    try check(arcade.records.activeProfileID == subsetOwner && arcade.hotSeatID == subsetSession,
      "Revisiting a lesson changed the selected owner or session")
    try check(store.activeRun?.currentEntry.identity == entries[1].identity
      && sequencePlayingIdentity == entries[1].identity
      && dj.isPlaying && sameFile(dj.currentURL, nextTrack),
      "A new session at the second lesson selected the wrong track")
    let pending = store.learningProgress.unseen(in: journey)
    try check(store.learningProgress.completed.contains(first) && pending.first?.identity != first,
      "The restart fixture did not have prior player progress")
    returnToLibrary()
    arcade.prepareHotSeat()
    let profileRecords = arcade.records
    try check(arcade.startNewHotSeat(), "The fresh Hot Seat fixture did not start")
    let freshHotSeat = arcade.hotSeatID, runBeforePrompt = store.activeRun
    presentLearningJourney()
    try await waitForLaunch()
    guard let map = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
      throw IntegrationFailure(message: "The new Hot Seat did not open the Journey Map")
    }
    try check(buttons(map).contains { $0.title == LearningJourney.startTitle }
      && !buttons(map).contains { $0.title == "Resume" || $0.title == "Continue" }
      && store.resumableLearningJourney(hotSeatID: freshHotSeat) == nil
      && arcade.hotSeatID == freshHotSeat && store.activeRun == runBeforePrompt,
      "A new Hot Seat map offered or activated an unrelated Solo journey")
    map.controllerBackButton.performClick(nil)
    guard let savedJourney = store.resumableLearningJourney(hotSeatID: nil) else {
      throw IntegrationFailure(message: "Explicit saved-run browsing lost the Solo journey")
    }
    resumeSequenceSession(runID: savedJourney.run.id, hotSeatID: nil, store: store)
    guard let resumePrompt = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
      throw IntegrationFailure(message: "Explicit saved-run navigation did not open its session prompt")
    }
    try check(resumePrompt.accessibilityLabel() == "Resume session?"
      && buttons(resumePrompt).contains(where: { $0.title == "Resume solo" })
      && arcade.hotSeatID == freshHotSeat && store.activeRun == runBeforePrompt,
      "Saved-run navigation switched ownership before confirmation")
    resumePrompt.controllerBackButton.performClick(nil)
    try check(arcade.hotSeatID == freshHotSeat && store.activeRun == runBeforePrompt,
      "Cancelling saved-run navigation changed the selected session")
    print("PASS Journey Map stays with its selected session; explicit saved-run navigation confirms owner changes and Back preserves ownership")
    try check(arcade.records == profileRecords && store.learningProgress.completed.contains(first),
      "A new Hot Seat erased profile scores, achievements or saved learning history")
    GameScreen.shared.dismissAll()
    arcade.endHotSeat()
    startLearningEntries(journey.lessons.map(\.entry), in: store)
    try await waitForLaunch()
    try check(store.activeRun?.currentEntry.identity == first
      && sequencePlayingIdentity == first && !arcade.hotSeatIsActive
      && music.isOutputRunning && music.currentURL != nil
      && !music.muted && music.volume > 0
      && store.activeRun?.id != firstSoloID
      && store.savedRuns.contains(where: { $0.run.id == firstSoloID }),
      "New solo did not replace and save the learning journey session: entry=\(store.activeRun?.currentEntry.identity == first), sequence=\(sequencePlayingIdentity == first), hotSeat=\(arcade.hotSeatIsActive), running=\(music.isOutputRunning), url=\(music.currentURL?.lastPathComponent ?? "none"), muted=\(music.muted), volume=\(music.volume), soundtrack=\(soundtrack.isPlaying ? soundtrack.currentURL?.lastPathComponent ?? "?" : "stopped"), dj=\(dj.isPlaying), newRun=\(store.activeRun?.id != firstSoloID), saved=\(store.savedRuns.contains(where: { $0.run.id == firstSoloID }))")
    let soloID = store.activeRun!.id
    returnToLibrary()
    arcade.prepareHotSeat()
    try check(arcade.startNewHotSeat(), "The explicit Hot Seat owner could not start")
    startLearningEntries(journey.lessons.map(\.entry), in: store)
    try await waitForLaunch()
    let ready = GameScreen.shared.controllerPage(in: window)
    try check(arcade.hotSeatIsActive && store.activeRunHotSeatID == arcade.hotSeatID
      && sequencePlayingIdentity == first
      && artworkLevel?.title == entries[0].levelNameSnapshot
      && store.activeRun?.entries.count == journey.lessons.count
      && isPaused && needsAttemptMusic && !music.isOutputRunning && !soundtrack.isPlaying && !dj.isPlaying
      && store.savedRuns.contains(where: { $0.run.id == soloID })
      && ready.map { buttons($0).contains(where: { $0.title.hasPrefix("Ready,") }) } == true,
      "New Hot Seat did not start the learning journey or show Ready")
    print("PASS explicit Solo and Hot Seat owners start the first curated lesson, retain earlier journeys and wait at Ready")

    // Follow the actual mixed-campaign route that previously drew snow as marble.
    GameScreen.shared.dismissAll()
    try check(try store.advanceLearningJourney(runID: store.activeRun!.id, won: true),
      "The Hot Seat journey did not advance to its second lesson")
    returnToLibrary()
    sequencePlaylistStore = store
    settings.graphics = .macintosh
    startActiveSequence()
    try await waitForLaunch()
    try check(sequencePlayingIdentity == entries[1].identity
      && artworkLevel?.title == entries[1].levelNameSnapshot,
      "The second journey lesson did not match the bundled teaching order")
    GameScreen.shared.dismissAll()
    phase = .playing; playfield.phase = .playing
    playfield.startCountdown.cancel()
    refreshProgressText()
    try check(panel.progressText.hasPrefix("JOURNEY 2/\(journey.lessons.count)"),
      "A fan lesson retained the Classic campaign's Fun 1/30 HUD")

    // Keep the snow-art regression independent of generated lesson order.
    returnToLibrary()
    let snowFailures: Set<String> = await withCheckedContinuation { continuation in
      ensureFanPacksResolved(forPackIDs: ["fan:lldb-535"], title: "Snow artwork test") {
        continuation.resume(returning: $0)
      }
    }
    try check(snowFailures.isEmpty, "The snow artwork pack could not be resolved")
    guard let snowEntry = levelCatalogue.packs.flatMap(\.levels).first(where: {
      $0.identity.packID == "fan:lldb-535" && $0.levelName == "Floating Down!"
    }) else { throw IntegrationFailure(message: "The snow artwork fixture is missing") }
    startBrowserLevel(snowEntry.identity)
    try await waitForLaunch()
    try check(fanPlaying && artworkLevel?.title == "Floating Down!",
      "The snow artwork fixture did not start")
    guard let ports = Bundle.main.resourceURL?.appendingPathComponent("Ports"),
      let rendered = playfield.classicScene, let level = artworkLevel,
      let scene = playfield.macScene, let game = session as? ClassicSession else {
      throw IntegrationFailure(message: "The snow lesson did not have a rendered scene")
    }
    let snow = try ClassicGroundSet.load(style: 2, from: ports.appendingPathComponent("holiday_native_1994"))
    let holiday = try ClassicMacArtwork(directory: Bundle.main.resourceURL!.appendingPathComponent("MacArtwork/holiday"))
    let expected = try ClassicMacScene(level: level, rendered: rendered, artwork: holiday, groundSet: snow)
    try check(scene.terrainRGBA == expected.terrainRGBA && artworkGroundOverride == snow,
      "The snow lesson reused another campaign's terrain artwork")
    let initialHash = ClassicDOSReplayRecorder.stateHash(of: game.simulation)
    for graphics in [ClassicGraphicsSource.dosVGA, .amiga, .macintosh] {
      var updated = settings; updated.graphics = graphics; apply(updated)
      try check(ClassicDOSReplayRecorder.stateHash(of: game.simulation) == initialHash,
        "Changing graphics changed the fan level's collision or simulation")
      if graphics == .macintosh {
        try check(playfield.macScene?.terrainRGBA == expected.terrainRGBA,
          "Changing graphics lost the resolved snow artwork")
      }
    }
    GameScreen.shared.dismissAll()
    phase = .playing; playfield.phase = .playing
    playfield.startCountdown.cancel()
    for _ in 0..<225 { game.tick() }
    playfield.overlayTitle = nil; playfield.overlayLines = []; playfield.overlayFooter = nil
    refreshProgressText()
    let captureFolder = URL(fileURLWithPath: ".build/journey-regression")
    try FileManager.default.createDirectory(at: captureFolder, withIntermediateDirectories: true)
    if let bitmap = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds) {
      playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: captureFolder.appendingPathComponent("floating-down-mac.png"))
    }
    print("PASS Floating Down! uses Holiday snow artwork, retains collision through graphics changes; the current second lesson shows JOURNEY 2")
  }

  /// The CE packs ship in the app. They need no folder choice, and a saved run
  /// finds its level by ID after the path it saved no longer exists.
  fileprivate func testBundledNeoLemmixPacks() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let oldStyles = stylesDirectory, oldRoot = neoLevelsDirectory
    defer { stylesDirectory = oldStyles; neoLevelsDirectory = oldRoot; GameScreen.shared.dismissAll() }
    stylesDirectory = nil
    neoLevelsDirectory = nil
    let bundled = try BundledGameResources.neoLemmix()
    try check(neoLemmixSources == [bundled] && homeContentStatus(.neolemmix) != L10n.text("No packs"),
      "Bundled NeoLemmix packs still need a folder choice")
    let library = NeoLemmixLibrary.discover(neoLemmixSources)
    rebuildLevelCatalogue(LevelBrowserDiscovery(
      classic: [], neoLemmix: library,
      lemmings2Root: nil, lemmings2: [], lemmings3Root: nil, lemmings3: [],
      nativeProgress: nativeBrowserProgressSnapshot(lemmings2Root: nil, lemmings3Root: nil),
      tribesCatalogue: nil, chroniclesCatalogue: nil))
    let neoPacks = levelCatalogue.packs.filter { $0.engine == .neolemmix }
    let entries = neoPacks.flatMap(\.levels)
    try check(neoPacks.count == 4 && entries.count == 874
      && entries.filter { $0.availability == .unavailable }.count == 75,
      "Bundled NeoLemmix catalogue lost packs or community-style availability")

    guard let february = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2027, month: 2, day: 15)),
          let issue = CreatorSpotlight.published(at: february).first,
          let pack = library.first(where: { $0.pack.title == "Fiat Lem!" }),
          let first = issue.levels.first,
          let level = pack.pack.levels.first(where: { $0.levelID == first.identity.levelID }) else {
      throw IntegrationFailure(message: "The February Spotlight did not resolve Fiat Lem!")
    }
    let spotlightEntries = try issue.levels.map { entry in
      try check(playlistSourceRevision(for: entry.identity) == entry.sourceRevision,
        "A Spotlight level has a different source revision")
      return try playlistEntry(for: entry.identity)
    }
    try check(spotlightEntries.count == 12 && spotlightEntries.allSatisfy { $0.packNameSnapshot == "Fiat Lem!" },
      "The February Spotlight lost a level or its pack credit")
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    presentLevelCollection(spotlightEntries, recent: false, profile: ArcadeStore.shared.playingProfileID, spotlight: issue)
    guard let page = GameScreen.shared.controllerPage(in: window),
          let carousel = descendants(page).compactMap({ $0 as? LevelCoverFlowView }).first,
          let play = descendants(page).compactMap({ $0 as? NSButton }).first(where: { $0.title == L10n.text("Play") }) else {
      throw IntegrationFailure(message: "The February Spotlight browser did not open")
    }
    for index in spotlightEntries.indices {
      carousel.selectItem(at: index)
      try check(carousel.selectedItem?.subtitle.contains("Fiat Lem!") == true && play.isEnabled,
        "A February Spotlight entry lost its pack credit or Play target")
    }
    GameScreen.shared.dismiss(page)

    let identity = LevelCatalogueIdentity(engine: .neolemmix, packID: pack.pack.id, levelID: level.levelID)
    try check(loadNxlv(level.url, stylesDirectory: pack.stylesRoot(for: level),
      catalogueIdentity: identity, packName: pack.pack.title), "Bundled NeoLemmix level did not start")
    guard let live = session as? NeoLemmixSession else {
      throw IntegrationFailure(message: "Bundled NeoLemmix level did not load a Neo session")
    }
    for _ in 0..<30 { live.tick() }
    saveRunCheckpoint(immediately: true)
    guard var disk = try recoveryStore.latest(profileID: arcadeProfileID), disk.neo != nil else {
      throw IntegrationFailure(message: "Bundled NeoLemmix run was not saved")
    }
    try check(disk.neoPackID == pack.pack.id && disk.neoLevelID == level.levelID,
      "Bundled NeoLemmix checkpoint lost its stable IDs")
    disk.sourcePath = "/private/tmp/removed-neolemmix-ce/levels/" + level.relativePath
    GameScreen.shared.dismissAll()
    restoreRun(disk)
    try check((session as? NeoLemmixSession)?.simulation == live.simulation && phase == .playing && isPaused,
      "A bundled NeoLemmix run did not restore after its saved path was removed")
    try recoveryStore.clear(disk.runID)
    print("PASS bundled NeoLemmix packs: 874 levels, 12 Fiat Lem! Spotlight routes, restore by stable IDs")
  }

  fileprivate func testFanPackContinuation() async throws {
    guard let pack = levelCatalogue.packs.first(where: { $0.id == "fan:lldb-547" }), pack.levels.count > 2 else {
      throw IntegrationFailure(message: "Fan continuation fixture is unavailable")
    }
    let index = pack.levels.count / 2
    startBrowserLevel(pack.levels[index].identity)
    for _ in 0..<3000 where levelBrowserLaunchTask != nil { try await Task.sleep(nanoseconds: 10_000_000) }
    try check(fanPlaying && fanQueue.count == pack.levels.count - index,
      "Selecting a middle fan level lost the rest of the pack")
    phase = .results
    advancePhase()
    try check(fanPlaying && fanQueueIndex == 1 && phase == .briefing,
      "Fan result did not continue from the selected middle level")
    returnToLibrary()
    print("PASS Classic fan packs continue from a middle selection")
  }

  fileprivate func testNeoLemmixPackBrowser() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("NeoPackBrowser-\(UUID())")
    let rank = root.appendingPathComponent("First", isDirectory: true)
    try FileManager.default.createDirectory(at: rank, withIntermediateDirectories: true)
    let bundledStyles = try BundledGameResources.neoLemmix().stylesRoot!
    defer { try? FileManager.default.removeItem(at: root); GameScreen.shared.dismissAll() }
    try "TITLE Browser Pack\nAUTHOR Test\n".write(
      to: root.appendingPathComponent("info.nxmi"), atomically: true, encoding: .utf8)
    try "$GROUP\n NAME First Steps\n FOLDER First\n$END\n".write(
      to: root.appendingPathComponent("levels.nxmi"), atomically: true, encoding: .utf8)
    try "LEVEL one.nxlv\nLEVEL two.nxlv\n".write(
      to: rank.appendingPathComponent("levels.nxmi"), atomically: true, encoding: .utf8)
    func source(_ title: String, _ id: String) -> String {
      "TITLE \(title)\nID \(id)\nTHEME orig_dirt\nWIDTH 320\nHEIGHT 160\nLEMMINGS 1\nSAVE_REQUIREMENT 1\n$LEMMING\n X 20\n Y 20\n$END\n"
    }
    let firstURL = rank.appendingPathComponent("one.nxlv")
    try source("One", "x1").write(to: firstURL, atomically: true, encoding: .utf8)
    try source("Two", "x2").write(
      to: rank.appendingPathComponent("two.nxlv"), atomically: true, encoding: .utf8)
    let packs = try NeoLemmixPackLibrary.discover(in: root)
    let discovery = LevelBrowserDiscovery(
      classic: [], neoLemmixRoot: root,
      neoLemmix: NeoLemmixLibrary.discover([.init(levelsRoot: root, stylesRoot: bundledStyles)]),
      lemmings2Root: nil, lemmings2: [], lemmings3Root: nil, lemmings3: [],
      nativeProgress: nativeBrowserProgressSnapshot(lemmings2Root: nil, lemmings3Root: nil),
      tribesCatalogue: nil, chroniclesCatalogue: nil)
    let oldStyles = stylesDirectory
    let oldRoot = neoLevelsDirectory
    defer { stylesDirectory = oldStyles; neoLevelsDirectory = oldRoot }
    stylesDirectory = bundledStyles
    neoLevelsDirectory = root
    rebuildLevelCatalogue(discovery)
    guard let pack = levelCatalogue.packs.first(where: { $0.engine == .neolemmix }) else {
      throw IntegrationFailure(message: "NeoLemmix pack did not enter the typed catalogue")
    }
    try check(pack.levels.map(\.levelName) == ["One", "Two"]
      && pack.levels.map(\.identity.levelID) == ["x0000000000000001", "x0000000000000002"]
      && neoLemmixBrowserRatings(in: pack).map(\.name) == ["First Steps"]
      && levelBrowserPacks(for: .neolemmix).map(\.id) == [pack.id],
      "NeoLemmix browser lost manifest order, IDs, groups or family routing")
    let playlist = try playlistEntry(for: pack.levels[0].identity)
    try check(playlist.sourceRevision == packs[0].levels[0].sourceRevision,
      "NeoLemmix playlist did not retain the exact level revision")
    guard let previewRequest = levelPreviewRequests[pack.levels[0].identity] else {
      throw IntegrationFailure(message: "NeoLemmix level did not register a preview")
    }
    let preview = try await LevelPreviewStore.shared.bitmap(for: previewRequest)
    try check(preview.width == 320 && preview.height == 160,
      "NeoLemmix preview did not use the shared browser dimensions")
    let completedIdentity = pack.levels[0].identity
    let completedConditions = TrolleyConditions(
      gameID: "neolemmix",
      packID: completedIdentity.packID,
      levelID: completedIdentity.levelID,
      levelFingerprint: packs[0].levels[0].sourceRevision,
      rulesetVersion: "neolemmix-v1",
      physicsMode: "neolemmix-v1",
      population: 1,
      rescueRequirement: 1,
      startingSkills: [:],
      timeLimitSeconds: nil)
    let completedLevel = ArcadeLevel(
      id: "neolemmix:\(completedIdentity.levelID)",
      title: pack.levels[0].levelName,
      game: pack.name,
      rules: "neolemmix-v1",
      total: 1,
      required: 1,
      conditions: completedConditions)
    try check(ArcadeStore.shared.record(ArcadeRun(
      profileID: ArcadeStore.shared.records.activeProfileID,
      level: completedLevel,
      saved: 1,
      didWin: true,
      skills: [:],
      seconds: 1,
      telemetry: TrolleyTelemetry(released: 1))) != nil,
      "NeoLemmix completion fixture was not recorded")
    try check(ArcadeStore.shared.records.trolley.attempts.contains { attempt in
      attempt.run.profileID == ArcadeStore.shared.records.activeProfileID
        && attempt.run.didWin
        && attempt.run.level.conditions?.gameID == "neolemmix"
        && attempt.run.level.conditions?.packID == completedIdentity.packID
        && attempt.run.level.conditions?.levelID == completedIdentity.levelID
    }, "NeoLemmix completion record lost its stable identity")
    presentResolvedLevelBrowser(pack)
    guard let completionCarousel = levelBrowserCurrentLevelPage?.body.subviews
      .compactMap({ $0 as? LevelCoverFlowView }).first else {
      throw IntegrationFailure(message: "NeoLemmix completion browser was not presented")
    }
    for index in pack.levels.indices {
      completionCarousel.selectItem(at: index)
      if completionCarousel.selectedItem?.id == completedIdentity.levelID { break }
    }
    try check(completionCarousel.selectedItem?.id == completedIdentity.levelID
      && completionCarousel.selectedItem?.detail.contains(LevelPersonalProgress.finished.label) == true,
      "NeoLemmix browser did not show the finish for its stable identity: "
        + (completionCarousel.selectedItem?.detail ?? "no selected item"))
    GameScreen.shared.dismissAll()
    func key(_ code: UInt16, _ text: String) -> NSEvent {
      NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
        windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
        isARepeat: false, keyCode: code)!
    }
    for (code, text) in [(UInt16(36), "\r"), (UInt16(49), " ")] {
      startBrowserLevel(pack.levels[0].identity)
      try check(currentNeoCatalogueIdentity == pack.levels[0].identity, "Neo pack start failed: " + panel.statusText)
      phase = .results
      _ = handleClassicKeyboardEvent(key(code, text))
      try check(currentNeoCatalogueIdentity == pack.levels[1].identity && phase == .playing,
        "Neo result key did not advance to the next manifest entry")
      phase = .results
      playfield.onAdvancePhase?()
      try check(currentNxlvURL == nil && flow?.screen == .title && panel.isMenuMode,
        "Last Neo result did not return to the library")
    }
    startBrowserLevel(pack.levels[1].identity)
    installKeyboardShortcuts()
    gameplayKeyboard?.mainMenu?()
    try check(currentNxlvURL == nil && flow?.screen == .title && panel.isMenuMode,
      "Escape from a Neo level did not leave gameplay")
    print("PASS Neo pack Return/Space continuation, last-level return and Escape to library")
    let previousSession = session
    try source("Changed", "x1").write(to: firstURL, atomically: true, encoding: .utf8)
    do {
      _ = try await LevelPreviewStore.shared.bitmap(for: previewRequest)
      throw IntegrationFailure(message: "A changed NeoLemmix source reused its stale preview")
    } catch let failure as IntegrationFailure {
      throw failure
    } catch {}
    startBrowserLevel(pack.levels[0].identity)
    try check(session === previousSession
      && GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "One",
      "A changed NeoLemmix pack started under a stale catalogue identity")
    print("PASS NeoLemmix packs keep manifest order, rank groups, stable IDs and source validation")
  }

  fileprivate func testPlaylistStartRevalidatesFanSources() async throws {
    GameScreen.shared.dismissAll()
    let folder = URL(fileURLWithPath: ".build/content-browser")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = URL(fileURLWithPath:
      "Tests/FanLevelLibraryTests/Fixtures/literal-members.zip")
    let archive = folder.appendingPathComponent(
      "playlist-source-\(UUID().uuidString).zip")
    let storeFile = folder.appendingPathComponent(
      "playlist-store-\(UUID().uuidString).json")
    let originalCatalogue = levelCatalogue
    let originalFanPacks = levelBrowserFanPacks
    let originalFanEntries = levelBrowserFanEntries
    let originalRoutes = levelBrowserRoutes
    let originalPreviews = levelPreviewRequests
    let originalStoreCache = playlistStoreCache
    let originalSequenceStore = sequencePlaylistStore
    defer {
      cancelPlaylistFanLoading()
      GameScreen.shared.dismissAll()
      levelCatalogue = originalCatalogue
      levelBrowserFanPacks = originalFanPacks
      levelBrowserFanEntries = originalFanEntries
      levelBrowserRoutes = originalRoutes
      levelPreviewRequests = originalPreviews
      playlistStoreCache = originalStoreCache
      sequencePlaylistStore = originalSequenceStore
      try? FileManager.default.removeItem(at: archive)
      LevelPlaylistStore.removeData(at: storeFile)
      try? FileManager.default.removeItem(
        at: storeFile.appendingPathExtension("lock"))
    }

    let sourceData = try Data(contentsOf: source)
    let packID = "fan:playlist-source-revalidation"
    let placeholder = LevelCataloguePack(
      engine: .classic,
      id: packID,
      name: "Source revalidation fixture",
      status: .unverified,
      levels: [])
    func resolveFixture() throws -> LevelCataloguePack {
      try sourceData.write(to: archive, options: .atomic)
      let entries = try FanLevelLibrary.validatedEntries(in: archive)
      let fingerprint = try checkFingerprint(archive)
      levelCatalogue = LevelCatalogue(
        revision: "playlist-source-revalidation",
        packs: [placeholder])
      levelBrowserFanPacks = [packID: archive]
      return resolveBrowserPack(
        placeholder,
        discovery: LevelBrowserFanDiscovery(
          fingerprint: fingerprint,
          entries: entries))
    }
    func waitForRevalidation() async throws {
      for _ in 0..<300 where playlistFanLoadTask != nil {
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      try check(playlistFanLoadTask == nil,
        "Fan-source revalidation did not finish")
    }

    _ = try resolveFixture()
    levelCatalogue = LevelCatalogue(revision: "pending-fan-test", packs: [placeholder])
    presentLevelPackBrowser(packs: [placeholder], title: "Fan levels")
    guard let sourcePage = levelBrowserPackPage else {
      throw IntegrationFailure(message: "The fan pack browser did not open")
    }
    sourcePage.layoutSubtreeIfNeeded()
    presentLevelBrowser(for: placeholder)
    try check(GameScreen.shared.controllerPage(in: window) === sourcePage
      && levelBrowserFanLoadTask != nil,
      "Reading a fan pack replaced the useful browser with a waiting screen")
    let back = sourcePage.controllerBackButton
    try check(back.isEnabled && !back.isHidden && back.window === window,
      "Back is not available while a fan pack is prepared")
    let point = back.convert(NSPoint(x: back.bounds.midX, y: back.bounds.midY), to: sourcePage)
    try check(sourcePage.hitTest(point) === back,
      "The fan preparation intercepted the Back target")
    if let view = window.contentView,
       let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent("background-fan-browser.png"))
    }
    back.performClick(nil)
    try check(levelBrowserFanLoadTask == nil && !GameScreen.shared.contains(sourcePage),
      "Back did not cancel fan preparation")
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(GameScreen.shared.controllerPage(in: window) == nil,
      "Cancelled fan preparation reopened the browser")

    GameScreen.shared.present(sourcePage, owner: window)
    var completedCancelledRequest = false
    ensureFanPacksResolved(forPackIDs: [packID], title: "Fan levels", reloadResolved: true) { _ in
      completedCancelledRequest = true
    }
    try check(GameScreen.shared.controllerPage(in: window) === sourcePage,
      "Playlist preparation presented a waiting screen")
    let otherPage = GameMenuPage(title: "Playlists")
    GameScreen.shared.present(otherPage, owner: window)
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(!completedCancelledRequest && playlistFanLoadTask == nil
      && GameScreen.shared.controllerPage(in: window) === otherPage,
      "Fan preparation replaced the player's new destination")
    GameScreen.shared.dismissAll()
    print("PASS background fan preparation preserves the browser and Back, and cannot reopen after navigation")

    let resolved = try resolveFixture()
    guard let level = resolved.levels.first else {
      throw IntegrationFailure(message: "The fan-source fixture had no levels")
    }
    let store = try LevelPlaylistStore(file: storeFile)
    let playlist = try LevelPlaylist(
      name: "Changed source",
      entries: [try playlistEntry(for: level.identity)])
    try store.add(playlist)
    playlistStoreCache = (
      ArcadeStore.shared.records.activeProfileID,
      store)
    presentPlaylistEditor(id: playlist.id)
    let originalEditor = playlistEditorPage
    try Data("changed after the playlist editor opened".utf8)
      .write(to: archive, options: .atomic)
    startPlaylist(id: playlist.id, shuffled: false)
    try await waitForRevalidation()
    try check(store.activeRun == nil,
      "Playlist Play persisted a run after its fan source changed")
    func descendants(of view: NSView) -> [NSView] {
      [view] + view.subviews.flatMap { descendants(of: $0) }
    }
    guard let refreshedEditor = playlistEditorPage else {
      throw IntegrationFailure(message: "The changed-source playlist editor disappeared")
    }
    let editorViews = descendants(of: refreshedEditor)
    let editorCarousel = editorViews.compactMap { $0 as? LevelCoverFlowView }.first
    let editorButtons = editorViews.compactMap { $0 as? NSButton }
    try check(refreshedEditor !== originalEditor
      && editorCarousel?.selectedItem?.isAvailable == false
      && editorButtons.first(where: { $0.title == "Play" })?.isEnabled == false
      && editorButtons.first(where: { $0.title == "Shuffle" })?.isEnabled == false,
      "A failed source check left the open playlist editor playable")
    GameScreen.shared.dismissAll()

    _ = try resolveFixture()
    let shuffleInput = try shuffleAllRunInput()
    try Data("changed while the Shuffle all confirmation was open".utf8)
      .write(to: archive, options: .atomic)
    startConfirmedShuffleAllFanLevels(expectedPoolID: shuffleInput.pool.id)
    try await waitForRevalidation()
    try check(store.activeRun == nil,
      "Shuffle all persisted a run after a fan source changed")
    print("PASS Playlist Play and Shuffle all revalidate fan archives at confirmation time")
  }

  private func checkFingerprint(_ archive: URL) throws -> String {
    guard let fingerprint = FanLevelLibrary.archiveFingerprint(archive) else {
      throw IntegrationFailure(message: "The fan-source fixture could not be fingerprinted")
    }
    return fingerprint
  }

  fileprivate func testPlaylistSessions() async throws {
    returnToLibrary()
    window.setContentSize(NSSize(width: 1120, height: 720))
    let previousStore = ArcadeStore.shared
    let previousCache = playlistStoreCache
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("playlist-sessions-\(UUID().uuidString)")
    let defaults = UserDefaults(suiteName: "playlist-sessions-\(UUID().uuidString)")!
    let arcade = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil, defaults: defaults)
    ArcadeStore.shared = arcade
    defer {
      returnToLibrary(); ArcadeStore.shared = previousStore; playlistStoreCache = previousCache
      sequencePlaylistStore = nil; GameScreen.shared.dismissAll()
      try? FileManager.default.removeItem(at: directory)
    }
    func buttons(_ view: NSView) -> [NSButton] {
      (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }
    func press(_ title: String) throws {
      guard let page = GameScreen.shared.controllerPage(in: window),
            let button = buttons(page).first(where: { $0.title == title }) else {
        throw IntegrationFailure(message: "Missing session action: " + title)
      }
      button.performClick(nil)
    }
    func waitForLaunch() async throws {
      for _ in 0..<1500 where levelBrowserLaunchTask != nil || playlistFanLoadTask != nil {
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      try check(levelBrowserLaunchTask == nil && playlistFanLoadTask == nil, "Session launch did not finish")
    }
    func capture(_ name: String, _ view: NSView) throws {
      window.contentView?.layoutSubtreeIfNeeded()
      view.layoutSubtreeIfNeeded()
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        throw IntegrationFailure(message: "Session screenshot has no visible bounds: " + name)
      }
      func invalidate(_ child: NSView) { child.needsDisplay = true; child.subviews.forEach(invalidate) }
      invalidate(view)
      view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
      let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/session-ui")
      try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }
    let host = arcade.records.activeProfileID
    let guest = arcade.addProfile(initials: "PAL", portrait: 2)!
    arcade.selectProfile(host); arcade.toggleSessionProfile(guest.id)
    let oldHotSeat = arcade.hotSeatID!
    loadContent()
    gamePicker.selectItem(at: dataSets.firstIndex(where: { $0.set.title == .lemmings })!)
    selectDataSet()
    picker.selectItem(at: flow!.ranks[0].levelIndices[0]); levelChanged(); advancePhase()
    try check(arcadeHotSeatID == oldHotSeat && arcadeProfileID == host,
      "Classic session fixture did not start with the shared owner")
    installKeyboardShortcuts()
    let oldAttempt = arcadeRunID
    saveRunCheckpoint(immediately: true)
    let checkpointFile = recoveryStore.directory.appendingPathComponent(oldAttempt.uuidString + ".json")
    let checkpointBytes = try Data(contentsOf: checkpointFile)
    _ = arcade.passSessionTurn(after: host)
    let l2Root = try BundledGameResources.lemmings2()
    let l2Campaign = try Lemmings2Campaign(root: l2Root)
    let l2Progress = Lemmings2Campaign.Progress(tribe: 0, level: 1, results: [0:
      .init(startingPopulation: 60, saved: 47,
        medal: Lemmings2Campaign.medal(saved: 47, total: 60, allowedLosses: l2Campaign.levels[0].allowedLossesForGold),
        levelFingerprint: l2Campaign.levels[0].fingerprint)])
    let l2Key = arcade.progressKey("nativeL2Campaign.v1." + Lemmings2PlayWindow.playlistProgressID(root: l2Root))
    UserDefaults.standard.set(try JSONEncoder().encode(l2Progress), forKey: l2Key)
    defer { UserDefaults.standard.removeObject(forKey: l2Key) }
    let newL2Progress = try JSONDecoder().decode(Lemmings2Campaign.Progress.self,
      from: Lemmings2PlayWindow.playlistProgress(root: l2Root, startingAt: [.init(tribe: 0, level: 0)]))
    try check(newL2Progress.results.isEmpty && newL2Progress.skipped?.isEmpty != false,
      "A new L2 playlist at level one inherited campaign results")
    try check(try JSONDecoder().decode(Lemmings2Campaign.Progress.self,
      from: UserDefaults.standard.data(forKey: l2Key)!) == l2Progress,
      "A fresh L2 session changed saved campaign progress")
    let l3Root = try BundledGameResources.lemmings3()
    let l3Key = arcade.progressKey("nativeL3ClassicPreview.v1.bundled")
    let l3Progress = Lemmings3ClassicCampaign.Progress(index: 1, population: 20,
      completed: [0: 20], tribe: .classic)
    let l3Bytes = try JSONEncoder().encode(l3Progress)
    UserDefaults.standard.set(l3Bytes, forKey: l3Key)
    defer { UserDefaults.standard.removeObject(forKey: l3Key) }
    let freshL3 = try Lemmings3PlayWindow(root: l3Root,
      selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try check(freshL3.testCampaignProgress.index == 0 && freshL3.testCampaignProgress.completed.isEmpty,
      "A new L3 playlist inherited campaign completions")
    freshL3.stop(); freshL3.close()
    try check(UserDefaults.standard.data(forKey: l3Key) == l3Bytes,
      "A fresh L3 session changed saved campaign progress")
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "Session fixture could not discover bundled levels")
    }
    rebuildLevelCatalogue(discovery)
    var entries: [LevelPlaylistEntry] = []
    for engine: LevelSourceEngine in [.lemmings2, .lemmings3, .classic] {
      guard let entry = levelCatalogue.packs.filter({ $0.engine == engine })
        .flatMap(\.levels).first(where: { $0.isAvailable && (engine != .lemmings2 || $0.number == 2) }) else {
        throw IntegrationFailure(message: "No available session fixture for " + engine.displayName)
      }
      entries.append(try playlistEntry(for: entry.identity))
    }
    let store = try LevelPlaylistStore(file: directory.appendingPathComponent("playlists.json"))
    let playlist = try LevelPlaylist(name: "Session test", entries: entries)
    try store.add(playlist)
    playlistStoreCache = (host, store)
    let pool = try LevelPool(id: "session-test", summary: "Across all three games")
    let solo = try LevelSequenceRun.playlist(playlist, pool: pool)
    installActiveSequence(solo, in: store)
    guard let chooser = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
      throw IntegrationFailure(message: "Hot Seat did not offer a new session")
    }
    try capture("new-session", chooser)
    let choices = buttons(chooser)
    try check(Set(choices.map(\.title)) == Set(["Back", "Main menu", "New solo", "New Hot Seat"])
      && window.firstResponder === chooser.controllerBackButton,
      "Session choice lost its actions or safe keyboard focus")
    for button in choices {
      let rect = button.convert(button.bounds, to: chooser)
      let hit = chooser.hitTest(CGPoint(x: rect.midX, y: rect.midY))
      try check(chooser.bounds.contains(rect) && (hit === button || hit?.isDescendant(of: button) == true),
        "Session choice has a misplaced input target")
      try check(choices.filter { $0 !== button }.allSatisfy {
        !rect.intersects($0.convert($0.bounds, to: chooser))
      }, "Session choices overlap")
    }
    let backKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    _ = GameScreen.shared.keyboardNavigation.handle(backKey, in: chooser, window: window, dismiss: { chooser.onBack?() })
    try check(arcade.hotSeatID == oldHotSeat && arcadeRunID == oldAttempt && store.activeRun == nil,
      "Back changed the current session")
    installActiveSequence(solo, in: store)
    try Data("changed by another writer".utf8).write(to: checkpointFile, options: .atomic)
    try press("New solo")
    try check(arcade.hotSeatID == oldHotSeat && store.activeRun == nil && arcadeRunID == oldAttempt
      && GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == "Session not started",
      "A failed checkpoint save switched the session: phase=\(phase), sameSeat=\(arcade.hotSeatID == oldHotSeat), run=\(String(describing: store.activeRun?.id)), sameAttempt=\(arcadeRunID == oldAttempt), page=\(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() ?? "none")")
    try capture("save-failed", GameScreen.shared.controllerPage(in: window)!)
    try checkpointBytes.write(to: checkpointFile, options: .atomic)
    GameScreen.shared.dismissAll()
    installActiveSequence(solo, in: store)
    try press("New solo"); try await waitForLaunch()
    try check(!arcade.hotSeatIsActive && store.activeRun?.id == solo.id
      && nativeL2Window != nil && sequencePlayingIdentity == entries[0].identity,
      "New solo did not continue into the selected playlist")
    try check(arcade.savedHotSeats.contains(where: { $0.id == oldHotSeat && $0.turn == guest.id }),
      "New solo lost the previous Hot Seat or its next turn")
    let checkpoint = try recoveryStore.latest(profileID: host, hotSeatID: oldHotSeat)
    try check(checkpoint?.runID == oldAttempt, "New solo did not checkpoint the previous Classic attempt")
    returnToLibrary()
    _ = arcade.resumeHotSeat(id: oldHotSeat)
    let shared = try LevelSequenceRun.playlist(playlist, pool: pool)
    installActiveSequence(shared, in: store)
    try press("New Hot Seat"); try await waitForLaunch()
    let sharedID = arcade.hotSeatID
    try check(sharedID != oldHotSeat && sharedID != nil && store.activeRunHotSeatID == sharedID
      && store.savedRuns.contains(where: { $0.run.id == solo.id && $0.hotSeatID == nil }),
      "New Hot Seat did not preserve the previous solo and shared sessions")
    for (index, entry) in entries.enumerated() {
      try check(sequencePlayingIdentity == entry.identity
        && sequenceRunMatches(shared.id, identity: entry.identity),
        "Hot Seat sequence ownership failed for " + entry.identity.engine.displayName)
      guard let ready = GameScreen.shared.controllerPage(in: window) as? GameMenuPage else {
        throw IntegrationFailure(message: "Shared playlist skipped Ready for " + entry.identity.engine.displayName)
      }
      try check(ready.controllerBackButton.isHidden && buttons(ready).contains(where: { $0.title.hasPrefix("Ready,") }),
        "Shared playlist handover can bypass Ready")
      try capture("ready-" + entry.identity.engine.rawValue, ready)
      try press("Ready, " + arcade.playingProfile!.initials)
      if index + 1 < entries.count {
        _ = arcade.passSessionTurn(after: arcade.playingProfileID)
        let previousContent = window.contentView
        let previousScreen = flow?.screen
        let previousOverlay = playfield.overlayTitle
        // Force the Classic destination through background preparation.
        loadedArtworkDirectory = nil
        try check(continueActiveSequence(completed: entry.identity, runID: shared.id), "Shared sequence failed to advance")
        if levelBrowserLaunchTask != nil {
          try check(window.contentView === previousContent && flow?.screen == previousScreen
            && playfield.overlayTitle == previousOverlay,
            "Next turn exposed the library while the next level was preparing")
          try capture("next-turn-pending", window.contentView!)
        }
        try await waitForLaunch()
      }
    }
    returnToLibrary()
    ArcadeWindow.shared.showSession(owner: window)
    if GameScreen.shared.controllerPage(in: window) is GameMenuPage { try press("Save and return to library") }
    try capture("hot-seat-history", ArcadeWindow.shared.arcadeView)
    let rosterView = ArcadeWindow.shared.arcadeView
    guard let savedSeats = rosterView.accessibilityChildren()?.compactMap({ $0 as? GameAccessibleElement })
      .first(where: { $0.accessibilityLabel() == "Saved Hot Seats" }) else {
      throw IntegrationFailure(message: "Saved Hot Seats has no input target")
    }
    try check(rosterView.bounds.contains(savedSeats.localFrame) && savedSeats.accessibilityPerformPress(),
      "Saved Hot Seats has an invalid input target")
    guard let history = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
          let seats = history.body.subviews.compactMap({ $0 as? LevelCoverFlowView }).first else {
      throw IntegrationFailure(message: "The saved Hot Seat list is missing")
    }
    for index in arcade.libraryHotSeats.indices {
      seats.selectItem(at: index)
      if seats.selectedItem?.id == oldHotSeat { break }
    }
    try check(seats.selectedItem?.id == oldHotSeat, "The original Hot Seat is missing from history")
    try capture("saved-hot-seats", history)
    try press("Resume")
    try check(arcade.hotSeatID == oldHotSeat && arcade.playingProfileID == guest.id,
      "Saved Hot Seats did not resume the selected roster and next turn")
    _ = arcade.resumeHotSeat(id: sharedID!)
    GameScreen.shared.dismissAll()
    presentPlaylistLibrary()
    try await waitForLaunch()
    guard let library = GameScreen.shared.controllerPage(in: window) else {
      throw IntegrationFailure(message: "The playlist library did not open after loading the fan packs")
    }
    try capture("saved-playlists", library)
    activatePlaylistLibraryItem("playlist:resume:" + solo.id.uuidString)
    try press("Resume solo"); try await waitForLaunch()
    try check(store.activeRun?.id == solo.id && !arcade.hotSeatIsActive
      && store.savedRuns.first(where: { $0.run.id == shared.id })?.run.currentIndex == 2,
      "Resuming solo discarded the shared sequence position")
    print("PASS saved Solo/Hot Seat choices, checkpoint, history, targets and Ready across Classic, L2 and L3")
  }

  fileprivate func testSequenceCheckpointResume() async throws {
    if window == nil { buildInterface() }
    returnToLibrary()
    let previousStore = ArcadeStore.shared, previousCache = playlistStoreCache
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sequence-resume-\(UUID())")
    let defaults = UserDefaults(suiteName: "sequence-resume-\(UUID())")!
    let arcade = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil, defaults: defaults)
    ArcadeStore.shared = arcade
    defer {
      returnToLibrary(); ArcadeStore.shared = previousStore; playlistStoreCache = previousCache
      sequencePlaylistStore = nil; GameScreen.shared.dismissAll()
      try? FileManager.default.removeItem(at: directory)
    }
    let host = arcade.records.activeProfileID
    _ = arcade.addProfile(initials: "PAL", portrait: 2)
    arcade.selectProfile(host)
    loadContent()
    guard let discovery = await makeLevelBrowserDiscoveryTask().value,
      let journey = LearningJourneyLibrary.journey else { throw IntegrationFailure(message: "Missing sequence fixture content") }
    rebuildLevelCatalogue(discovery)
    let output = URL(fileURLWithPath: ".build/journey-resume-renders")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    func capture(_ name: String, _ view: NSView) throws {
      view.layoutSubtreeIfNeeded()
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        throw IntegrationFailure(message: "No resume render bounds")
      }
      view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }
    func buttons(_ view: NSView) -> [NSButton] {
      (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }
    func waitForLaunch() async throws {
      for _ in 0..<1500 where levelBrowserLaunchTask != nil || playlistFanLoadTask != nil || levelBrowserLoadTask != nil {
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      try check(levelBrowserLoadTask == nil, "Sequence recovery did not finish loading the catalogue.")
      try check(playlistFanLoadTask == nil, "Sequence recovery did not finish loading the fan pack.")
      try check(levelBrowserLaunchTask == nil, "Sequence recovery did not finish opening the level.")
    }
    for shared in [false, true] {
      arcade.endHotSeat()
      if shared { arcade.prepareHotSeat(); try check(arcade.startNewHotSeat(), "Hot Seat fixture did not start") }
      let seat = arcade.hotSeatID
      for engine: LevelSourceEngine in [.classic, .lemmings2, .lemmings3] {
        returnToLibrary()
        let entry: LevelPlaylistEntry
        if engine == .classic { entry = journey.lessons[0].entry }
        else {
          guard let level = levelCatalogue.packs.filter({ $0.engine == engine }).flatMap(\.levels).first(where: \.isAvailable) else {
            throw IntegrationFailure(message: "Missing sequel resume fixture")
          }
          entry = try playlistEntry(for: level.identity)
        }
        let store = try LevelPlaylistStore(file: directory.appendingPathComponent("\(shared)-\(engine.rawValue).json"))
        let playlistID = engine == .classic ? LearningJourney.playlistID : UUID()
        try store.add(LevelPlaylist(id: playlistID, name: "Resume test", entries: [entry]))
        let run = try LevelSequenceRun(source: .playlist(playlistID),
          pool: .init(id: engine == .classic ? LearningJourney.version : "resume-test", summary: "Resume test"), entries: [entry])
        try store.startRun(run, hotSeatID: seat)
        playlistStoreCache = (host, store); sequencePlaylistStore = store
        startActiveSequence(); try await waitForLaunch()
        if shared {
          guard let ready = GameScreen.shared.controllerPage(in: window),
            let button = buttons(ready).first(where: { $0.title.hasPrefix("Ready,") }) else {
            throw IntegrationFailure(message: "Fresh shared sequence skipped Ready")
          }
          button.performClick(nil)
        }
        if engine == .classic {
          if phase == .briefing { advancePhase() }
          for _ in 0..<100 { session?.tick() }
          panel.selectedSkillIndex = 2
        } else if engine == .lemmings2 { nativeL2Window!.testRecoveryAdvance(ticks: 100) }
        else { nativeL3Window!.testRecoveryAdvance(ticks: 100) }
        saveRunCheckpoint(immediately: true)
        guard let before = try sequenceCheckpoint(for: run, hotSeatID: seat) else {
          throw IntegrationFailure(message: "Sequence checkpoint missing for " + engine.rawValue)
        }
        try check(before.tick == 100 && before.sequence?.runID == run.id, "Sequence checkpoint lost position")
        returnToLibrary()
        try check(homeMenuItems().first?.title.hasPrefix("RESUME") == true,
          "Home did not offer checkpoint resume")
        try capture("home-\(engine.rawValue)-\(shared)", playfield)
        // Restore through the Home action, including its guarded preparation.
        let canReuseCatalogue = currentPreparedDiscovery != nil
        launchChoice = 0; advancePhase()
        if canReuseCatalogue {
          try check(levelBrowserLoadTask == nil, "Home scanned a current catalogue again.")
        }
        try await waitForLaunch()
        try check(sequencePlayingIdentity == entry.identity && store.activeRun == run
          && arcade.hotSeatID == seat && arcade.playingProfileID == before.profileID,
          "Resume moved the queue or changed its owner")
        if shared {
          guard let ready = GameScreen.shared.controllerPage(in: window),
            let button = buttons(ready).first(where: { $0.title.hasPrefix("Ready,") }) else {
            throw IntegrationFailure(message: "Restored Hot Seat skipped Ready")
          }
          try check(button.isEnabled && ready.bounds.contains(button.frame), "Ready has no valid target")
          try capture("ready-\(engine.rawValue)", ready)
          button.performClick(nil)
        }
        if engine == .classic {
          try check(isPaused && session?.currentTick == 100 && arcadeRunID == before.runID
            && !playfield.startCountdown.isActive, "Classic resumed at a fresh or running state")
          presentLearningJourney()
          guard let hub = GameScreen.shared.controllerPage(in: window),
            let button = buttons(hub).first(where: { $0.title == "Resume" }) else {
            throw IntegrationFailure(message: "Journey hub did not offer Resume")
          }
          try check(button.isEnabled && hub.bounds.contains(button.frame), "Journey Resume has no valid target")
          try capture("hub-\(shared)", hub)
          GameScreen.shared.dismissAll()
        } else if engine == .lemmings2 {
          try check(nativeL2Window?.testRecoveryIsPaused == true, "L2 checkpoint recovery resumed play")
        } else {
          try check(nativeL3Window?.testRecoverySnapshot.paused == true, "L3 checkpoint recovery resumed play")
        }
        saveRunCheckpoint(immediately: true)
        let after = try sequenceCheckpoint(for: run, hotSeatID: seat)
        try check(after?.runID == before.runID && after?.tick == before.tick
          && after?.stateHash == before.stateHash && after?.selectedSkill == before.selectedSkill
          && after?.scrollX == before.scrollX && after?.scrollY == before.scrollY,
          "Recovered sequence changed its attempt, state or selected action: " + engine.rawValue)
        try check(nativeL2Window?.recordsCampaignProgress != true && nativeL3Window?.recordsCampaignProgress != true,
          "Recovered playlist started writing campaign progress")
        try capture("restored-\(engine.rawValue)-\(shared)", window.contentView!)
        print("PASS \(engine.rawValue) \(shared ? "Hot Seat" : "Solo") exact checkpoint, queue, ownership and paused recovery")
      }
    }
  }

  /// The menu bar mirrors Home: app commands, then File, Play and Profile.
  /// Every shortcut keeps its key and no two visible items share a chord.
  fileprivate func testDestinationMenus() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    buildMenu()
    guard let menu = NSApp.mainMenu else { throw IntegrationFailure(message: "The menu bar is absent") }
    func allItems(_ menu: NSMenu) -> [NSMenuItem] {
      menu.items.flatMap { item in [item] + (item.submenu.map(allItems) ?? []) }
    }
    func titles(_ menu: NSMenu?) -> [String] { (menu?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title) }
    let top = menu.items.compactMap { $0.submenu?.title }
    try check(["File", "Play", "Profile", "Edit", "View", "Audio", "Help"].allSatisfy(top.contains),
      "The menu bar lacks a destination menu: \(top)")
    let app = titles(menu.items.first?.submenu)
    try check(app == [L10n.text("About \(AppDistribution.name)"), L10n.text("Check for Updates…"),
                      L10n.text("Settings…"), L10n.text("Quit \(AppDistribution.name)")],
      "The app menu holds more than app commands: \(app)")
    let play = titles(menu.items.first { $0.submenu?.title == "Play" }?.submenu)
    let profile = titles(menu.items.first { $0.submenu?.title == "Profile" }?.submenu)
    try check(["Main menu", "Resume Saved Run…", "Level Select…", "Fan Levels…", "Replay Last Game",
               "Hot Seat…", "Community"].allSatisfy(play.contains), "Play is incomplete: \(play)")
    try check(profile == ["Profile…", "Players", "Records…", "Achievements…", "Statistics", "Cloud Saves…",
                          "Play Insights…"], "Profile is incomplete: \(profile)")
    let items = allItems(menu)
    let expected: [(String, String, NSEvent.ModifierFlags)] = [
      ("Settings…", ",", [.command]), ("Add Game…", "o", [.command]), ("Open Level File…", "O", [.command, .shift]),
      ("Main menu", "l", [.command, .shift]), ("Resume Saved Run…", "r", [.command, .shift]),
      ("Fan Levels…", "f", [.command, .shift]), ("Replay Last Game", "v", [.command, .shift]),
      ("Show Recorded Routes", "v", [.command, .shift, .option]), ("Play Lemmings 2…", "2", [.command, .shift]),
      ("Profile…", "p", [.command, .shift]), ("Records…", "b", [.command, .shift]),
      ("Achievements…", "a", [.command, .shift])]
    for (title, key, modifiers) in expected {
      guard let item = items.first(where: { $0.title == title }) else { throw IntegrationFailure(message: "Missing menu item \(title)") }
      try check(item.keyEquivalent == key && item.keyEquivalentModifierMask == modifiers && item.action != nil
        && responds(to: item.action!), "\(title) lost its shortcut or action")
    }
    try check(items.first { $0.title == "Show Recorded Routes" }?.isAlternate == true,
      "Show Recorded Routes is visible without Option")
    var chords: [String: String] = [:]
    for item in items where !item.keyEquivalent.isEmpty && !item.isAlternate {
      let shifted = item.keyEquivalent != item.keyEquivalent.lowercased()
      let mask = item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control])
        .union(shifted ? .shift : [])
      let chord = "\(mask.rawValue)-\(item.keyEquivalent.lowercased())"
      try check(chords[chord] == nil, "\(item.title) shares its shortcut with \(chords[chord] ?? "")")
      chords[chord] = item.title
    }
    // Shift-Command-P opens the Profile hub. Players still opens player selection.
    try check(menu.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero,
      modifierFlags: [.command, .shift], timestamp: 1, windowNumber: window.windowNumber, context: nil,
      characters: "P", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35)!), "Shift-Command-P was not handled")
    try check(GameScreen.shared.controllerPage(in: window)?.accessibilityLabel() == L10n.text("Profile"),
      "Shift-Command-P did not open the Profile hub")
    GameScreen.shared.dismissAll()
    print("PASS destination menus: app commands only, Play and Profile items, kept shortcuts, unique chords and the Profile hub")
  }

  fileprivate func testSequenceNavigationGuards() throws {
    GameScreen.shared.dismissAll()
    if resumeSavedRunItem == nil { buildMenu() }
    defer {
      sequenceLaunchRunID = nil
      setSequencePlayingIdentity(nil)
      GameScreen.shared.dismissAll()
    }

    for engine in LevelSourceEngine.allCases {
      let identity = LevelCatalogueIdentity(
        engine: engine,
        packID: "sequence-guard-pack",
        levelID: "sequence-guard-level")
      setSequencePlayingIdentity(identity)
      try check(resumeSavedRunItem?.isEnabled == false
        && !gamePicker.isEnabled && !picker.isEnabled,
        "A running \(engine.displayName) sequence left alternate navigation enabled")
      resumeSavedRun()
      try check(sequencePlayingIdentity == identity,
        "Resume Saved Run replaced a running \(engine.displayName) sequence")
      GameScreen.shared.dismissAll()
      setSequencePlayingIdentity(nil)
    }

    let pendingRunID = UUID()
    sequenceLaunchRunID = pendingRunID
    refreshSequenceNavigationAvailability()
    try check(resumeSavedRunItem?.isEnabled == false,
      "A pending sequence left Resume Saved Run enabled")
    try check(allowNavigationAwayFromSequence() && sequenceLaunchRunID == nil,
      "Alternate navigation did not cancel the pending sequence launch")
    sequenceLaunchRunID = nil
    refreshSequenceNavigationAvailability()
    try check(resumeSavedRunItem?.isEnabled == true
      && gamePicker.isEnabled && picker.isEnabled,
      "Leaving a sequence did not restore normal navigation")
    print("PASS active sequences guard navigation and pending starts can be cancelled")
  }

  fileprivate func testClassicLevelPickerUnlockGate() throws {
    GameScreen.shared.dismissAll()
    struct EncodedCampaign: Encodable {
      let name: String
      let levels: [ClassicCampaignLevel]
    }
    let level = try ClassicLevel(data: Data(repeating: 0, count: ClassicLevel.recordSize))
    let fixture = try JSONDecoder().decode(
      ClassicCampaign.self,
      from: JSONEncoder().encode(EncodedCampaign(
        name: "Classic unlock fixture",
        levels: [
          .standalone(level, rank: "Fun", number: 1),
          .standalone(level, rank: "Fun", number: 2),
        ])))
    campaign = fixture
    flow = ClassicGameFlow(campaign: fixture)
    classicSelectionRecordsCampaignProgress = true
    // A data-set switch saves progress, and so refreshes, before it fills
    // the picker. Build 39 stopped launch here with an NSMenu assertion.
    picker.removeAllItems()
    picker.addItem(withTitle: "1. Fun - First")
    refreshClassicLevelPickerAvailability()
    try check(picker.numberOfItems == 1 && picker.item(at: 0)?.isEnabled == true,
      "A level picker with fewer rows than the campaign did not refresh")
    picker.removeAllItems()
    picker.addItems(withTitles: ["1. Fun - First", "2. Fun - Second"])
    refreshClassicLevelPickerAvailability()
    let initialProgress = flow!.progress
    defer {
      var restored = settings
      restored.unlockAllClassicLevels = false
      apply(restored)
      GameScreen.shared.dismissAll()
    }

    try check(picker.item(at: 0)?.isEnabled == true
      && picker.item(at: 1)?.isEnabled == false,
      "The legacy level pop-up did not disable locked Fun 2")
    picker.selectItem(at: 1)
    levelChanged()
    try check(picker.indexOfSelectedItem == 0
      && flow?.screen == .title
      && flow?.progress == initialProgress,
      "The legacy level pop-up opened locked Fun 2")

    var updated = settings
    updated.unlockAllClassicLevels = true
    apply(updated)
    try check(picker.item(at: 1)?.isEnabled == true,
      "The Classic unlock setting did not update the open level pop-up")
    updated.unlockAllClassicLevels = false
    apply(updated)
    try check(picker.item(at: 1)?.isEnabled == false,
      "Turning off the Classic override left locked levels visually enabled")
    try check(flow?.progress == initialProgress,
      "Changing the Classic unlock setting advanced campaign progress")
    print("PASS legacy Classic level pop-up enforces progress and reflects the unlock override")
  }

  fileprivate func testScrollableReleaseNotes() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let welcome = ReleaseWelcome(build: 72, version: ReleaseWelcome.notesVersion)
    var continued = false
    welcome.show(in: window) { continued = true }
    guard let page = GameScreen.shared.controllerPage(in: window) as? GameMenuPage,
      let notes = page.body.subviews.first as? AboutMarkdownView,
      let document = notes.scroll.documentView else {
      throw IntegrationFailure(message: "Release notes have no scrollable body")
    }
    let scroll = notes.scroll
    let oldSize = page.frame.size
    defer { page.frame.size = oldSize; GameScreen.shared.dismissAll() }
    let folder = URL(fileURLWithPath: ".build/release-notes-layout")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for size in [CGSize(width: 900, height: 620), CGSize(width: 1120, height: 720), CGSize(width: 1600, height: 1000)] {
      page.frame.size = size; page.needsLayout = true; page.layoutSubtreeIfNeeded()
      try check(document.bounds.height > 0 && scroll.hasVerticalScroller,
        "Release notes lost their scrolling container")
      try check(abs(document.bounds.width - scroll.contentSize.width) < 1
        && document.subviews.allSatisfy { $0.frame.width <= 680 },
        "Release notes did not reflow into the bounded reading column")
      try check(document.subviews.allSatisfy { document.bounds.contains($0.frame) },
        "Release note text left its document bounds")
      let action = page.controllerInitialControl
      let actionRect = action.convert(action.bounds, to: page)
      let bodyRect = scroll.convert(scroll.bounds, to: page)
      try check(page.bounds.contains(actionRect) && !bodyRect.intersects(actionRect),
        "Release notes overlap Continue or leave the page")
      for (name, y) in [("top", max(0, document.bounds.height - scroll.contentSize.height)), ("bottom", CGFloat(0))] {
        scroll.contentView.scroll(to: CGPoint(x: 0, y: y)); scroll.reflectScrolledClipView(scroll.contentView)
        try check(abs(scroll.contentView.bounds.minY - y) < 1, "Release notes cannot reach " + name)
        let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
        func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
        invalidate(page)
        page.displayIgnoringOpacity(page.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
        try bitmap.representation(using: .png, properties: [:])!.write(
          to: folder.appendingPathComponent("\(Int(size.width))-\(name).png"))
        let hit = page.hitTest(CGPoint(x: actionRect.midX, y: actionRect.midY))
        try check(hit === action || hit?.isDescendant(of: action) == true, "Scroll content blocked Continue")
      }
    }
    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
      isARepeat: false, keyCode: 36)!
    try check(GameScreen.shared.handleDialogKey(key) && continued && !GameScreen.shared.isPresented,
      "Scrollable notes lost keyboard Continue")
    print("PASS release notes stay clipped and scrollable at three sizes; Continue remains visible and usable")
  }

  fileprivate func testAboutAndCountRecovery() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let suite = "about-counts-\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite); GameScreen.shared.dismissAll() }
    let telemetry = AnonymousTelemetry(defaults: defaults)
    defaults.set(["lemmings_saved|||": 4768], forKey: "AnonymousTelemetryCountsV1")
    let preferences = SettingsWindow(settings: ClassicSettings(), options: settingsOptions(), telemetry: telemetry)
    preferences.show()
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    func button(_ title: String, in view: NSView) throws -> NSButton {
      guard let button = descendants(view).compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else {
        throw IntegrationFailure(message: "Missing About/reset action: " + title)
      }
      return button
    }
    let folder = URL(fileURLWithPath: ".build/about-renders")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func capture(_ page: NSView, _ name: String) throws {
      page.needsLayout = true
      page.layoutSubtreeIfNeeded()
      descendants(page).forEach { $0.needsDisplay = true }
      let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds)!
      page.cacheDisplay(in: page.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }
    let settingsPage = GameScreen.shared.controllerPage(in: window)!
    try button("Privacy", in: settingsPage).performClick(nil)
    try capture(settingsPage, "privacy-before-reset")
    let clear = try button("Clear this Mac's counts", in: settingsPage)
    let clearRect = clear.convert(clear.bounds, to: settingsPage)
    try check(settingsPage.hitTest(CGPoint(x: clearRect.midX, y: clearRect.midY)) === clear,
      "Count reset target is obscured")
    clear.performClick(nil)
    try check(telemetry.localSavedTotal == 4768, "Opening confirmation reset counts")
    let confirmation = GameScreen.shared.controllerPage(in: window) as! GameMenuPage
    try check(window.firstResponder === confirmation.controllerBackButton, "Count reset did not default to Back")
    try capture(confirmation, "reset-confirmation")
    confirmation.controllerBackButton.performClick(nil)
    try check(telemetry.localSavedTotal == 4768, "Cancelling reset changed counts")
    clear.performClick(nil)
    try button("Clear counts", in: GameScreen.shared.controllerPage(in: window)!).performClick(nil)
    try check(telemetry.localSavedTotal == 0 && telemetry.hasLocalCountsBackup, "Confirmed reset lost its recovery")
    try capture(settingsPage, "privacy-recovery-available")
    defaults.set(["lemmings_saved|||": 12], forKey: "AnonymousTelemetryCountsV1")
    try button("Restore previous counts", in: settingsPage).performClick(nil)
    try check(telemetry.localSavedTotal == 4780 && !telemetry.hasLocalCountsBackup, "Recovery lost new rescues or remained reusable")
    try capture(settingsPage, "privacy-recovered")
    telemetry.restoreLocalCounts()
    try check(telemetry.localSavedTotal == 4780, "Recovery duplicated counts")
    GameScreen.shared.dismissAll()

    let markdownFixture = AboutMarkdownView(markdown: "# Release\n\n## Changes\n\n- First item\n  continued\n- Second item\n\nSeparate paragraph.\nNext source line.")
    // Narrow enough that the bullet wraps in the game font and in the compact fallback font.
    markdownFixture.frame = CGRect(x: 0, y: 0, width: 120, height: 400)
    markdownFixture.layoutSubtreeIfNeeded()
    let fixtureLabels = descendants(markdownFixture).compactMap { $0 as? GameLabel }.map(\.stringValue)
    try check(fixtureLabels.contains("First item continued") && fixtureLabels.contains("Second item")
      && fixtureLabels.contains("Separate paragraph. Next source line.") && fixtureLabels.filter { $0 == "-" }.count == 2,
      "Markdown lost its bullets, continuations or paragraph boundaries")
    let fixtureRows = markdownFixture.scroll.documentView!.subviews.compactMap { $0 as? GameLabel }
    let wrappedItem = fixtureRows.first { $0.stringValue == "First item continued" }!
    let marker = fixtureRows.first { $0.stringValue == "-" }!
    try check(wrappedItem.frame.height > 28 && wrappedItem.frame.maxY == marker.frame.maxY,
      "Wrapped bullet marker did not align with its first line")
    let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    let installedBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    let heritageSource = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("Resources/About/Heritage.md")
    let aboutResources = folder.appendingPathComponent("resources")
    let aboutFolder = aboutResources.appendingPathComponent("About")
    try FileManager.default.createDirectory(at: aboutFolder, withIntermediateDirectories: true)
    try Data(contentsOf: heritageSource).write(to: aboutFolder.appendingPathComponent("Heritage.md"))
    try Data(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("About/VersionHistory.md"))
      .write(to: aboutFolder.appendingPathComponent("VersionHistory.md"))
    let hosted = "# Contributors\n\n## Supporters\n\nFirst supporter\n\nSecond supporter\n\nFlags 🏳️‍⚧️🇵🇸"
    let about = AboutWindow(resources: aboutResources, defaults: defaults, loadContributors: { hosted })
    let page = about.show(owner: window)
    let flags = "🏳️‍⚧️🇵🇸"
    try check(GameMenuTypography.menuText(flags) == flags, "Contributor flags became question marks")
    // Without original artwork the page uses the compact font, which shows no flags.
    if let renderer = GameMenuArtwork.renderer() {
      try check(renderer.font(.small)?.covers(flags) == true && renderer.font(.large)?.covers(flags) == true,
        "Contributor flags lost their glyphs")
    }
    try check(window.firstResponder === page.controllerBackButton, "About did not retain safe Back focus")
    for _ in 0..<100 where defaults.string(forKey: "ContributorsMarkdownV1") == nil {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    try check(defaults.string(forKey: "ContributorsMarkdownV1") == hosted,
      "The contributor cache must contain only the server response")
    let storage = AppStorage.current()
    try check(storage.isIntegrationTestBuild, "Music fixtures need isolated storage")
    let intro = storage.applicationSupport.appendingPathComponent("LoadingIntros/4-Mat - Driving.mod")
    try FileManager.default.createDirectory(at: intro.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contentsOf: URL(fileURLWithPath: "Resources/LoadingIntros/4-Mat - Driving.mod")).write(to: intro)
    defer { try? FileManager.default.removeItem(at: intro) }
    NotificationCenter.default.post(name: MusicLibrary.changed, object: nil)
    func waitForMusic(_ page: GameMenuPage) async throws {
      for _ in 0..<200 {
        let labels = descendants(page).compactMap { $0 as? GameLabel }.map(\.stringValue)
        if labels.contains(where: { $0.contains("4-Mat") && $0.contains("Driving") }) {
          try check(labels.filter { $0 == "Eric Lang" }.count == 1 && labels.contains("Scoring system"),
            "The scoring credit is missing or duplicated")
          return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      throw IntegrationFailure(message: "The installed intro credit is missing")
    }
    let originalSize = page.frame.size
    for size in [CGSize(width: 900, height: 620), CGSize(width: 1120, height: 720), CGSize(width: 1600, height: 1000)] {
      page.frame.size = size; page.needsLayout = true
      for name in ["About", "Version history", "Contributors"] {
        try button(name, in: page).performClick(nil)
        if name == "Contributors" { try await waitForMusic(page) }
        page.layoutSubtreeIfNeeded()
        try capture(page, "\(Int(size.width))-\(name.replacingOccurrences(of: " ", with: "-"))")
        let visible = descendants(page).compactMap { $0 as? NSButton }.filter {
          !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect == $0.bounds
        }
        for target in visible {
          let rect = target.convert(target.bounds, to: page)
          try check(page.bounds.contains(rect), "About action left the page")
          let hit = page.hitTest(CGPoint(x: rect.midX, y: rect.midY))
          try check(hit === target || hit?.isDescendant(of: target) == true, "About action is obscured: " + target.title)
        }
        if name == "Contributors", let reader = descendants(page).compactMap({ $0 as? AboutMarkdownView })
          .first(where: { !$0.isHiddenOrHasHiddenAncestor }) {
          let document = reader.scroll.documentView!
          try check(document.subviews.allSatisfy { document.bounds.contains($0.frame) && $0.frame.width <= 680 },
            "A music credit left the reading column")
          let introRow = document.subviews.compactMap { $0 as? GameLabel }.first { $0.stringValue.contains("4-Mat") }!
          reader.scroll.contentView.scroll(to: CGPoint(x: 0, y: max(0, introRow.frame.maxY + 64 - reader.scroll.contentSize.height)))
          reader.scroll.reflectScrolledClipView(reader.scroll.contentView)
          try capture(page, "\(Int(size.width))-music-credits")
          reader.scroll.contentView.scroll(to: CGPoint(x: 0, y: max(0, document.bounds.height - reader.scroll.contentSize.height)))
          reader.scroll.reflectScrolledClipView(reader.scroll.contentView)
        }
        if name == "About", let heritage = descendants(page).compactMap({ $0 as? AboutMarkdownView })
          .first(where: { !$0.isHiddenOrHasHiddenAncestor }) {
          let play = try button("Play cracktro", in: page)
          let playRect = play.convert(play.bounds, to: page)
          try check(page.bounds.contains(playRect) && play.bounds.height >= 44, "The cracktro button is clipped")
          for point in [CGPoint(x: playRect.minX + 1, y: playRect.minY + 1),
                        CGPoint(x: playRect.midX, y: playRect.midY),
                        CGPoint(x: playRect.maxX - 1, y: playRect.maxY - 1)] {
            let hit = page.hitTest(point)
            try check(hit === play || hit?.isDescendant(of: play) == true, "The cracktro button is obscured")
          }
          play.performClick(nil)
          await Task.yield()
          guard let intro = GameScreen.shared.controllerPage(in: window) as? GameMenuPage, intro !== page else {
            throw IntegrationFailure(message: "The cracktro did not open")
          }
          intro.frame.size = size
          intro.layoutSubtreeIfNeeded()
          try capture(intro, "\(Int(size.width))-cracktro")
          let back = intro.controllerBackButton
          let hit = intro.hitTest(back.convert(CGPoint(x: back.bounds.midX, y: back.bounds.midY), to: intro))
          try check(hit === back || hit?.isDescendant(of: back) == true, "The cracktro covers Back")
          back.performClick(nil)
          try check(GameScreen.shared.controllerPage(in: window) === page && !GameScreen.shared.isLoadingIntroMusicPlaying,
            "Closing the cracktro did not restore About")
          // Returning to About resizes the page to the host window.
          page.frame.size = size
          page.needsLayout = true
          page.layoutSubtreeIfNeeded()
          try check(heritage.markdown.contains("Programming: Dave Jones")
            && heritage.markdown.contains("Animation: Gary Timmons") && heritage.markdown.contains("Graphics: Scott Johnston")
            && heritage.markdown.contains("Brian Johnston and Tim Wright") && heritage.markdown.contains("Presage, Inc.")
            && heritage.markdown.contains("reconstruction made for Ultimate Lemmings"),
            "Offline About lost the original credits or reconstruction provenance")
          let document = heritage.scroll.documentView!
          try check(document.bounds.height > heritage.scroll.contentSize.height,
            "Heritage credits are not scrollable")
          try check(document.subviews.allSatisfy { document.bounds.contains($0.frame) && $0.frame.width <= 680 },
            "Heritage credits left the bounded bitmap reading column")
          heritage.scroll.contentView.scroll(to: .zero)
          heritage.scroll.reflectScrolledClipView(heritage.scroll.contentView)
          try capture(page, "\(Int(size.width))-heritage-provenance")
          heritage.scroll.contentView.scroll(to: CGPoint(x: 0,
            y: max(0, document.bounds.height - heritage.scroll.contentSize.height)))
          heritage.scroll.reflectScrolledClipView(heritage.scroll.contentView)
        }
        if name == "Version history", let history = descendants(page).compactMap({ $0 as? AboutHistoryView }).first {
          try check(history.releases.first?.title == "\(installedVersion) · Build \(installedBuild)", "Current release is missing or out of order")
          try check(history.releases.count >= 20, "Published releases are missing from the index")
          let document = history.detail.scroll.documentView!
          // Short patch notes fit without scrolling. Longer notes must scroll rather than clip.
          let textBottom = document.subviews.map(\.frame.maxY).max() ?? 0
          try check(textBottom <= history.detail.scroll.contentSize.height
            || document.bounds.height > history.detail.scroll.contentSize.height, "Current notes cannot scroll")
          try check(document.subviews.allSatisfy { document.bounds.contains($0.frame) && $0.frame.width <= 680 },
            "History text left its bounded reading column")
          let older = try button(history.indexTitle(1), in: history)
          try check(older.bounds.height >= 44, "Release index target is too small")
          try check(older.accessibilityPerformPress() && history.selectedIndex == 1 && older.state == .on,
            "Release selection is unavailable to accessibility")
          history.layoutSubtreeIfNeeded()
          try capture(page, "\(Int(size.width))-history-older")
          try check(abs(history.detail.scroll.contentView.bounds.maxY - history.detail.scroll.documentView!.bounds.maxY) <= 1,
            "Selecting a release did not return its notes to the top")
          if let heading = document.subviews.compactMap({ $0 as? GameLabel })
            .first(where: { $0.stringValue == "Earlier 2.0.5 changes" }) {
            history.detail.scroll.contentView.scroll(to: CGPoint(x: 0,
              y: max(0, heading.frame.maxY + 8 - history.detail.scroll.contentSize.height)))
            history.detail.scroll.reflectScrolledClipView(history.detail.scroll.contentView)
            try capture(page, "\(Int(size.width))-history-bullets")
          }
          let index = history.indexScroll.documentView!
          history.indexScroll.contentView.scroll(to: .zero)
          history.indexScroll.reflectScrolledClipView(history.indexScroll.contentView)
          let oldest = try button("1.7.9", in: history)
          let rect = oldest.convert(oldest.bounds, to: page)
          try check(page.hitTest(CGPoint(x: rect.midX, y: rect.midY)) === oldest,
            "Oldest release is unreachable after scrolling")
          oldest.performClick(nil)
          try check(history.selectedIndex == history.releases.count - 1, "Oldest release cannot be selected")
          try capture(page, "\(Int(size.width))-history-oldest")
          history.indexScroll.contentView.scroll(to: CGPoint(x: 0, y: index.bounds.height - history.indexScroll.contentSize.height))
          let current = try button(history.indexTitle(0), in: history)
          window.makeFirstResponder(current)
          let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ",
            isARepeat: false, keyCode: 49)!
          try check(GameScreen.shared.handleDialogKey(space) && history.selectedIndex == 0 && current.state == .on,
            "Keyboard could not select the current release")
          history.layoutSubtreeIfNeeded()
        }
      }
    }
    page.frame.size = originalSize
    GameScreen.shared.dismissAll()
    let offline = AboutWindow(resources: aboutResources, defaults: defaults,
      loadContributors: { throw URLError(.notConnectedToInternet) })
    let offlinePage = offline.show(owner: window)
    try button("Contributors", in: offlinePage).performClick(nil)
    for _ in 0..<100 where !descendants(offlinePage).compactMap({ $0 as? GameLabel })
      .contains(where: { $0.stringValue == "Saved list · Offline" }) {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    try await waitForMusic(offlinePage)
    try capture(offlinePage, "contributors-offline")
    let retry = try button("Retry", in: offlinePage)
    let retryRect = retry.convert(retry.bounds, to: offlinePage)
    try check(offlinePage.hitTest(CGPoint(x: retryRect.midX, y: retryRect.midY)) === retry,
      "The offline contributor list covers Retry")
    try check(descendants(offlinePage).compactMap({ $0 as? GameLabel }).contains(where: { $0.stringValue == "First supporter" }),
      "Offline contributors lost the cached list")
    try button("About", in: offlinePage).performClick(nil)
    try check(descendants(offlinePage).compactMap({ $0 as? AboutMarkdownView })
      .contains(where: { !$0.isHiddenOrHasHiddenAncestor && $0.markdown.contains("Programming: Dave Jones") }),
      "Contributor refresh replaced the local heritage credits")
    offlinePage.controllerBackButton.performClick(nil)
    try check(!GameScreen.shared.contains(offlinePage), "Heritage credits blocked Back")
    if flow == nil { loadContent() }
    flow?.acknowledgeGameComplete()
    phase = .briefing
    homeShowsPlay = false
    startedMusicIdentity = "current-home-theme"
    _ = offline.show(owner: window)
    let navigation = GameScreen.shared.controllerNavigationRoot(in: window)!
    let mainMenu = try button("Main menu", in: navigation)
    mainMenu.performClick(nil)
    try check(!GameScreen.shared.isPresented && startedMusicIdentity == "current-home-theme",
      "About restarted the home audio instead of closing its page")
    showHomePlay(true)
    let playTheme = startedMusicIdentity
    _ = offline.show(owner: window)
    let playNavigation = GameScreen.shared.controllerNavigationRoot(in: window)!
    try button("Main menu", in: playNavigation).performClick(nil)
    try check(!GameScreen.shared.isPresented && !homeShowsPlay && startedMusicIdentity == playTheme,
      "Main menu did not return from About over Play to Home")
    print("PASS About returns from Home and Play without restarting the menu theme")
    showProfileHub()
    let profile = GameScreen.shared.controllerPage(in: window)!
    let statistics = try button("Statistics", in: profile)
    let personal = statistics.convert(statistics.bounds, to: profile)
    let players = try button("Players", in: profile)
    let shared = players.convert(players.bounds, to: profile)
    try check(shared.minY - personal.maxY >= 20, "Profile mixed personal and shared actions")
    try capture(profile, "profile-groups")
    statistics.performClick(nil)
    try capture(GameScreen.shared.controllerPage(in: window)!, "statistics-aligned")
    GameScreen.shared.dismissAll()
    try check(AboutWindow.coffeeURL.absoluteString == "https://buymeacoffee.com/generik", "Incorrect coffee destination")
    try check(AboutWindow.coffeeURL == GameSupport.coffeeURL, "Home and About donation destinations differ")
    try check(GameSupport.page.details == [GameSupport.coffeeURL.absoluteString] && GameSupport.page.readsDetail(0),
      "Visible coffee destination must match the link and preserve its case")
    GameScreen.shared.dismissAll()
    // Donate is an About action in the Help menu. Home keeps only its five rows and Settings.
    let home = PlayfieldView(frame: CGRect(x: 0, y: 0, width: 1120, height: 720))
    window.contentView!.addSubview(home)
    defer { home.removeFromSuperview() }
    home.phase = .briefing
    home.overlayTitle = L10n.text("LEMMINGS")
    home.overlayProfileInitials = "PLA"
    home.overlayLines = ["RESUME JOURNEY (4/120)", "HOT SEAT", "PLAY", "PROFILE", "COMMUNITY"]
    home.overlayHomeLeadingCount = home.overlayLines.count
    home.overlayShowsSettingsButton = true
    for size in [CGSize(width: 640, height: 420), CGSize(width: 1120, height: 720), CGSize(width: 1600, height: 1000)] {
      home.frame.size = size
      home.overlayHighlight = 0
      try capture(home, "home-destinations-\(Int(size.width))")
      let labels = home.accessibleControls(owner: home).compactMap { ($0 as? GameAccessibleElement)?.accessibilityLabel() }
      try check(!labels.contains(L10n.text("Donate")), "Home still shows Donate")
      try check(home.homeActionCount == home.overlayLines.count + 1,
        "Home lost a destination or Settings at \(Int(size.width))x\(Int(size.height)): \(home.homeActionCount) of \(home.overlayLines.count + 1)")
    }
    buildMenu()
    try check(NSApplication.shared.helpMenu?.items.contains { $0.action == #selector(openDonation) } == true,
      "The Help menu has no Donate item")
    print("PASS Home shows Continue, four destinations and Settings at three sizes; Donate is in the Help menu")
    print("PASS About tabs, contributor cache/offline state, pixel renders and input targets; confirmed reset and recovery retain new rescues")
  }

  fileprivate func testGamePages() throws {
    playfield.startCountdown.cancel()
    let running = FinalTickSession(win: false, finalTick: 1000)
    session = running; phase = .playing; isPaused = false; lastStepTime = 1; accumulator = 0
    let count = NSApp.windows.count
    let page = GameMenuPage(title: "Settings")
    GameScreen.shared.present(page, owner: window)
    step(at: 3)
    try check(running.currentTick == 0, "The level clock ran behind a game page")
    settings.display = tubeIsActive ? .flat : .monitor
    applyDisplayMode()
    // Dialog navigation may focus the page's default control rather than the page.
    let menuFocused = (window.firstResponder as? NSView).map { $0 === page || $0.isDescendant(of: page) } == true
    try check(page.window === window && menuFocused, "Changing display mode lost the menu")
    try check(NSApp.windows.count == count, "A game page opened another window")
    GameScreen.shared.dismiss(page)
    step(at: 3.1)
    try check(running.currentTick > 0 && running.currentTick <= 2, "Closing a page lost play or caught up its paused time")
    var confirmed = 0
    GameScreen.shared.confirm("End this run?", detail: "The lemmings you have rescued will count. You can review this attempt, then retry when you are ready.",
      actionTitle: "End run", owner: window) { confirmed += 1 }
    let confirmation = window!.contentView!.subviews.last!
    confirmation.layoutSubtreeIfNeeded()
    let bitmap = confirmation.bitmapImageRepForCachingDisplay(in: confirmation.bounds)!
    confirmation.cacheDisplay(in: confirmation.bounds, to: bitmap)
    let output = URL(fileURLWithPath: ".build/trolley/confirmation.png")
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])!.write(to: output)
    func actionButton(in view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.title == "End run" { return button }
      return view.subviews.compactMap { actionButton(in: $0) }.first
    }
    guard let endRun = actionButton(in: confirmation) else { throw IntegrationFailure(message: "Native confirmation lost its action") }
    endRun.performClick(nil)
    try check(confirmed == 1 && !GameScreen.shared.isPresented && NSApp.windows.count == count,
      "Native confirmation failed to invoke its action and return to the game")
    print("PASS same-window pages, paused clock, display changes, focus and resuming play")
    let welcome = ReleaseWelcome(build: 61, version: ReleaseWelcome.notesVersion)
    welcome.show(in: window)
    guard let notes = GameScreen.shared.controllerPage(in: window) else {
      throw IntegrationFailure(message: "Release notes did not open")
    }
    notes.layoutSubtreeIfNeeded()
    let notesBitmap = notes.bitmapImageRepForCachingDisplay(in: notes.bounds)!
    notes.cacheDisplay(in: notes.bounds, to: notesBitmap)
    try notesBitmap.representation(using: .png, properties: [:])!.write(
      to: output.deletingLastPathComponent().appendingPathComponent("release-welcome.png"))
    let continueKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    try check(GameScreen.shared.handleDialogKey(continueKey) && !GameScreen.shared.isPresented,
      "Release notes Continue did not return to the game")
  }
  fileprivate func testElapsedTimeAndAudioRecovery() async throws {
    phase = .playing
    isPaused = false
    lastStepTime = nil
    accumulator = 0
    let running = FinalTickSession(win: false, finalTick: 1000)
    session = running
    step(at: 1)
    step(at: 1.1)
    step(at: 1.2)
    try check(running.currentTick == 3, "missed display callbacks slowed the simulation")
    step(at: 1000)
    try check(running.currentTick <= 8, "wake caused an unbounded simulation catch-up")
    var updated = settings
    updated.music = .amigaModules
    apply(updated)
    suspendAudioOutput()
    try check(!music.isOutputRunning, "sleep did not suspend module output")
    wakeAudioOutput()
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(music.isOutputRunning, "wake did not restore module output")
    for source in [ClassicMusicSource.adaptiveDJ, try recordingForCurrentLevel()].compactMap({ $0 }) {
      updated.music = source
      apply(updated)
      suspendAudioOutput()
      try check(!dj.isPlaying && !soundtrack.isPlaying, "sleep left a recording playing")
      wakeAudioOutput()
      try await Task.sleep(nanoseconds: 100_000_000)
      try check(dj.isPlaying || soundtrack.isPlaying, "wake did not restore recorded audio")
    }
    suspendCurrentEngine()
    resumeAudioOutput()
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(!music.isRunning && !dj.isPlaying && !soundtrack.isPlaying, "wake resurrected a stopped source")
    print("PASS elapsed-time catch-up and audio interruption recovery")
  }
  /// Recording albums play only a documented version of the level's tune.
  /// Pick the first album that has one, as a player would need to.
  fileprivate func recordingForCurrentLevel() throws -> ClassicMusicSource? {
    guard let root = Bundle.main.resourceURL?.appendingPathComponent("Music") else {
      throw IntegrationFailure(message: "missing bundled music")
    }
    let assignedName = LevelMusicSelection.track(index: currentNxlvURL == nil ? max(0, picker.indexOfSelectedItem) : 0,
      title: currentNxlvURL == nil ? artworkLevel?.title ?? "" : "", holiday: seasonalMusic, ohNo: musicTitle == .ohNoMoreLemmings)
    let game = seasonalMusic ? "holiday" : musicTitle == .ohNoMoreLemmings ? "ohno" : "classic"
    let trackID = game + "." + assignedName.lowercased()
    guard let name = soundtrackLibrary.keys.sorted().first(where: { album in
      soundtrackLibrary[album]?.contains { SoundtrackPlayer.matches($0, trackID: trackID, root: root) } == true
    }) else { return nil }
    return .remix(name: name)
  }
  fileprivate func testMusicTransitions() throws {
    let previous = (session, phase, needsAttemptMusic, startedMusicIdentity, levelMusic)
    defer { (session, phase, needsAttemptMusic, startedMusicIdentity, levelMusic) = previous }
    session = FinalTickSession(win: false, finalTick: 1000)
    phase = .playing
    needsAttemptMusic = false
    startedMusicIdentity = nil
    levelMusic = nil
    isPaused = false; userPausedMusic = false
    playfield.startCountdown.cancel(); music.stop(); soundtrack.stop(); dj.stop()
    settings.music = .silent
    guard let resources = Bundle.main.resourceURL else {
      throw IntegrationFailure(message: "Cannot find the test music.")
    }
    music.loadLibrary(at: resources.appendingPathComponent("Music/lemmings_music_mod"))
    loadSoundtracks()
    try check(!music.library.isEmpty && !soundtrackLibrary.isEmpty, "missing audio fixtures")
    let recording = try recordingForCurrentLevel()
    let sources: [ClassicMusicSource] = [ClassicMusicSource.amigaModules, recording,
      macintoshMusic == nil ? nil : .macintoshMIDI, .adaptiveDJ, .silent].compactMap { $0 }
    for from in sources {
      for to in sources {
        for source in [from, to] {
          var updated = settings
          updated.music = source
          updated.musicVolume = 0
          updated.soundVolume = 0
          apply(updated)
        }
        try check(music.isRunning == (to == .amigaModules), "module engine wrong after \(from) -> \(to)")
        try check(soundtrack.isPlaying == (to == recording || to == .macintoshMIDI), "recording wrong after \(from) -> \(to)")
        try check(dj.isPlaying == (to == .adaptiveDJ), "DJ wrong after \(from) -> \(to)")
      }
    }
    settings.music = .amigaModules
    for shuffled in [ClassicMusicSource.adaptiveDJ, recording].compactMap({ $0 }) {
      levelMusic = shuffled
      playMusicForCurrentLevel()
      apply(settings)
      try check(shuffled == .adaptiveDJ ? dj.isPlaying : soundtrack.isPlaying,
        "applying settings stopped the shuffled source")
    }
    levelMusic = nil
    suspendCurrentEngine()
    print("PASS \(sources.count * sources.count) available music source transitions and settings applied during shuffled playback")
  }

  fileprivate func testHandoverMusicRouting() throws {
    loadContent()
    let oldSettings = settings
    defer { settings = oldSettings; dj.onTrackChange = nil; suspendCurrentEngine() }
    settings.music = .adaptiveDJ
    settings.musicVolume = 0
    settings.soundVolume = 0
    loadSoundtracks()
    guard let christmas = dataSets.firstIndex(where: { $0.set.title == .holidayLemmings1994 }) else {
      throw IntegrationFailure(message: "Missing seasonal handover fixture")
    }
    gamePicker.selectItem(at: christmas)
    fanPlaying = false; currentNxlvURL = nil
    arcadeRunID = UUID(); startedMusicIdentity = nil
    playFirstLevel()
    guard let session, !session.isComplete else { throw IntegrationFailure(message: "Missing handover level") }
    playfield.startCountdown.cancel()
    needsAttemptMusic = false
    phase = .playing
    isPaused = false
    applyAudioSettings()
    playMusicForCurrentLevel()
    try check(dj.isPlaying && dj.currentURL != nil, "Missing live attempt music")
    resultMusic.begin(attempt: arcadeRunID)
    prepareLibrary(preservingMusic: true)
    try check(!dj.isPlaying && resultMusic.owner == nil, "Outgoing music survived the handover")
    playFirstLevel()
    try check(needsAttemptMusic && !dj.isPlaying, "New attempt played before Ready")
    playfield.startCountdown.cancel()
    needsAttemptMusic = false
    isPaused = false
    playMusicForCurrentLevel()
    let identity = startedMusicIdentity
    playMusicForCurrentLevel()
    try check(identity != nil && startedMusicIdentity == identity && dj.isPlaying,
      "Destination failed to acquire one level track")
    print("PASS live level, result fade, silent handover and next attempt track")
  }

  fileprivate func testSeasonalMusic() throws {
    let previous = (session, needsAttemptMusic, sequencePlayingIdentity, levelMusic, startedMusicIdentity, settings.music)
    defer { (session, needsAttemptMusic, sequencePlayingIdentity, levelMusic, startedMusicIdentity, settings.music) = previous }
    session = FinalTickSession(win: false, finalTick: 1000)
    needsAttemptMusic = false
    sequencePlayingIdentity = nil
    loadSoundtracks()
    guard let recordingName = soundtrackLibrary.keys.sorted().first else {
      throw IntegrationFailure(message: "The seasonal fixture needs bundled recordings")
    }
    let recording = ClassicMusicSource.remix(name: recordingName)
    levelMusic = nil
    guard let root = Bundle.main.resourceURL?.appendingPathComponent("Music").resolvingSymlinksInPath() else {
      throw IntegrationFailure(message: "Cannot find the seasonal test music.")
    }
    // Catalogue identity decides seasonal music, as in the app. Path words
    // cover only uncatalogued files, such as the bundled modules.
    let catalogue = SoundtrackCatalogue.load(at: root)
    func isChristmas(_ url: URL) -> Bool {
      if let path = SoundtrackPlayer.relativePath(url, under: root), let entry = catalogue?.entry(path: path) {
        return entry.track.game == "holiday"
      }
      return SoundtrackPlayer.isSeasonal(url.path)
    }
    for includeOthers in [false, true] {
      let regular = SoundtrackPlayer.djSoundtracks(at: root, includeOtherSoundtracks: includeOthers)
      let seasonal = SoundtrackPlayer.djSoundtracks(at: root, includeOtherSoundtracks: includeOthers, seasonal: true)
      try check(!regular.isEmpty && !seasonal.isEmpty, "missing regular or seasonal DJ pool")
      try check(regular.values.flatMap { $0 }.allSatisfy { !isChristmas($0) }, "regular DJ includes Christmas tracks")
      try check(seasonal.values.flatMap { $0 }.allSatisfy { isChristmas($0) }, "Christmas DJ includes regular tracks")
    }
    loadContent()
    let selected = gamePicker.indexOfSelectedItem
    let oldFan = fanPlaying
    let oldURL = currentNxlvURL
    let oldPhase = phase
    defer {
      gamePicker.selectItem(at: selected)
      fanPlaying = oldFan
      currentNxlvURL = oldURL
      phase = oldPhase
      suspendCurrentEngine()
    }
    fanPlaying = false
    currentNxlvURL = nil
    // Level music plays during a level. The title and rank menus play the menu theme.
    phase = .playing
    for title in [ClassicTitle.holidayLemmings1994, .lemmings, .xmasLemmings1991, .ohNoMoreLemmings, .xmasLemmings1992, .holidayLemmings1993] {
      guard let index = dataSets.firstIndex(where: { $0.set.title == title }) else {
        throw NSError(domain: "MusicTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing campaign \(title)"])
      }
      gamePicker.selectItem(at: index)
      for source in [ClassicMusicSource.amigaModules, recording, .adaptiveDJ] {
        // Direct picker changes bypass the normal level-start identity reset.
        startedMusicIdentity = nil
        settings.music = source
        playMusicForCurrentLevel()
        let url = dj.isPlaying ? dj.currentURL : soundtrack.isPlaying ? soundtrack.currentURL : music.currentURL
        try check(url != nil && isChristmas(url!) == SoundtrackPlayer.isSeasonal(title), "Unexpected seasonal track for \(title), \(source). Got \(url?.lastPathComponent ?? "none")")
      }
    }
    fanPlaying = true
    startedMusicIdentity = nil
    settings.music = .amigaModules
    playMusicForCurrentLevel()
    try check(music.currentURL.map { !isChristmas($0) } == true, "fan level retained Christmas modules")
    print("PASS all 16 music source transitions, seasonal DJ pools and campaign music boundaries")
  }

  fileprivate func testSavedAudioAndBanks() throws {
    UserDefaults.standard.set(false, forKey: "AudioMuted")
    UserDefaults.standard.set(true, forKey: musicPresetKey)
    for silent in [false, true] {
      let saved = ClassicSettings(music: silent ? .silent : .amigaModules,
        musicStyle: .faithful, musicVolume: 0.12,
        sound: silent ? .silent : .macintoshResources, soundVolume: 0.23)
      UserDefaults.standard.set(try JSONEncoder().encode(saved), forKey: settingsKey)
      restoreSettings()
      applyAudioSettings()
      try check(music.muted == silent && soundtrack.muted == silent && dj.isMuted == silent,
        "saved music silence was not applied")
      try check(effects.muted == silent, "saved sound silence was not applied")
      try check(abs(music.volume - 0.12) < 0.001 && abs(effects.volume - 0.23) < 0.001
        && abs(soundtrack.volume - 0.12) < 0.001 && abs(dj.masterVolume - 0.12) < 0.001,
        "saved volumes were not applied to every player")
      try check(!music.usesModernPreset, "legacy preset overrode current settings")
    }
    var updated = settings
    updated.musicVolume = 0
    updated.soundVolume = 0
    updated.sound = .macintoshResources
    apply(updated)
    let macEffects = effects.loadedEffects
    try check(Set(macEffects) == Set(ClassicSoundEffect.allCases), "bundled Macintosh bank has missing effects")
    updated.sound = .amigaVoices
    apply(updated)
    let amigaEffects = effects.loadedEffects
    try check(Set(amigaEffects) == Set(ClassicSoundEffect.allCases), "Amiga bank has missing effects")
    updated.sound = .macintoshResources
    apply(updated)
    try check(effects.loadedEffects == macEffects, "Macintosh bank did not return")
    print("PASS saved silence, volume and preset; Macintosh/Amiga sound coverage")
  }

  fileprivate func testGlobalMuteAndStop() throws {
    for source in [ClassicMusicSource.adaptiveDJ, try recordingForCurrentLevel()].compactMap({ $0 }) {
      var updated = settings
      updated.music = source
      apply(updated)
      audioMuted = false
      toggleMute()
      try check(music.muted && soundtrack.muted && dj.isMuted && effects.muted,
        "global mute omitted a player")
      restoreSettings()
      try check(audioMuted, "global mute did not persist")
      toggleMute()
      try check(!soundtrack.muted && !dj.isMuted, "recordings did not unmute")
      suspendCurrentEngine()
      try check(!music.isRunning && !effects.isRunning && !soundtrack.isPlaying && !dj.isPlaying,
        "title suspension left audio playing")
    }
    print("PASS global mute persists and title suspension stops all players")
  }

  fileprivate func testMenuDisplayTransition() throws {
    if window == nil { buildInterface(); window.orderOut(nil) }
    GameScreen.shared.dismissAll()
    settings.display = .monitor
    phase = .playing
    playfield.phase = .playing
    panel.isMenuMode = false
    applyDisplayMode()
    try check(tubeIsActive && playfield.bounds.width == 640, "CRT fixture did not enter native gameplay")

    // A menu can replace the playfield before the controller phase settles.
    playfield.phase = .briefing
    panel.isMenuMode = true
    playfield.overlayTitle = "LEMMINGS"
    playfield.overlayLines = ["OH MY! ALL LEMMINGS!", "LEMMINGS", "XMAS LEMMINGS 1991"]
    applyDisplayMode()
    window.contentView?.layoutSubtreeIfNeeded()
    try check(!tubeIsActive && window.contentView === plainRoot,
      "A visible menu was sent to the fixed-resolution CRT texture")
    try check(playfield.bounds.width >= 900 && playfield.bounds.height >= 500,
      "Menu retained native gameplay dimensions after restoring the plain view")
    for size in [CGSize(width: 1920, height: 1080), CGSize(width: 1000, height: 620)] {
      window.setContentSize(size)
      fitClassicDisplay()
      try check(abs(playfield.bounds.width - size.width) < 1,
        "Menu width disagrees with the window after resize")
      let rep = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds)!
      playfield.cacheDisplay(in: playfield.bounds, to: rep)
    }
    phase = .briefing
    print("PASS CRT-to-menu transition, mismatched phase, native menu resolution and full-screen resize")
  }

  fileprivate func testCRTInput() async throws {
    phase = .playing
    playfield.phase = .playing
    settings.display = .monitor
    panel.panelImage = nil
    panel.macArtwork = nil
    panel.session = FinalTickSession(win: false)
    panel.isMenuMode = false
    applyDisplayMode()
    guard let frame = composeNativeFrame() else { throw IntegrationFailure(message: "no CRT frame") }
    try check(frame.width == 640 && frame.height == 400, "CRT source inherited Retina scale")
    crtView.setSource(frame)
    crtView.settings.curvature = 0
    let mapped = crtView.sourcePoint(from: CGPoint(x: crtView.bounds.midX, y: crtView.bounds.height * 0.1))
    try check(abs((mapped?.y ?? 0) - 360) < 0.01, "bottom panel did not map to source row 360")
    crtView.settings.curvature = 10
    let edge = crtView.sourcePoint(from: CGPoint(x: crtView.bounds.width * 0.9, y: crtView.bounds.height * 0.2))
    try check(abs((edge?.x ?? 0) - 576.9216) < 0.01, "CRT input disagrees with shader sampling")
    let speedClick = panel.onSpeedPress
    var forwardedSpeedClick: (TimeInterval, Int)?
    panel.onSpeedPress = { forwardedSpeedClick = ($0, $1) }
    let speedBounds = panel.speedControlBounds
    let speedPoint = crtView.viewPoint(fromSource: CGPoint(x: speedBounds.midX, y: speedBounds.midY + 320))!
    let doubleClick = NSEvent.mouseEvent(with: .leftMouseDown,
      location: crtView.convert(speedPoint, to: nil), modifierFlags: [], timestamp: 42,
      windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 2, pressure: 1)!
    crtView.mouseDown(with: doubleClick)
    panel.handlePointerUp()
    panel.onSpeedPress = speedClick
    try check(forwardedSpeedClick?.0 == 42 && forwardedSpeedClick?.1 == 2,
      "CRT speed button lost the native double-click count or timestamp")
    var presses = 0
    let originalButton = panel.onButton
    let originalScroll = panel.onMinimapScroll
    defer { panel.onButton = originalButton; panel.onMinimapScroll = originalScroll }
    let controls = panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
    guard let rate = controls.first(where: { $0.accessibilityLabel() == L10n.text("Decrease release rate") }) else {
      throw IntegrationFailure(message: "The CRT panel has no release rate control")
    }
    panel.onButton = { if $0 == .rateDown { presses += 1 } }
    tubeClick(CGPoint(x: rate.localFrame.midX, y: rate.localFrame.midY + 320))
    try await Task.sleep(nanoseconds: 450_000_000)
    try check(presses >= 3, "detached CRT panel did not repeat a held rate button")
    crtView.onMouseUp?()
    let released = presses
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(presses == released, "CRT release did not stop repetition")
    var scrolled: Double?
    panel.levelSize = CGSize(width: 1600, height: 160)
    panel.onMinimapScroll = { scrolled = $0 }
    let map = panel.minimapBounds
    tubeClick(CGPoint(x: map.midX, y: map.midY + 320))
    try check(scrolled != nil, "CRT minimap click did not scroll")
    scrolled = nil
    crtView.onMouseDragged?(CGPoint(x: map.midX + 1, y: map.midY + 320))
    try check(scrolled != nil, "CRT minimap drag did not scroll")
    let timelinePoint = CGPoint(x: panel.timeline.frame.midX, y: panel.timeline.frame.midY + 320)
    scrolled = nil
    crtView.onMouseDragged?(timelinePoint)
    try check(scrolled != nil, "The minimap lost its drag outside the map")
    crtView.onMouseUp?()
    let originalTimeline = panel.timeline.perform
    defer { panel.timeline.perform = originalTimeline }
    panel.timeline.perform = { _ in }
    scrolled = nil
    tubeClick(timelinePoint)
    crtView.onMouseDragged?(CGPoint(x: map.midX, y: map.midY + 320))
    crtView.onMouseUp?()
    try check(scrolled == nil, "CRT timeline drag moved the minimap")
    settings.display = .flat
    applyDisplayMode()
    print("PASS CRT dimensions, shader coordinates, held rate, release and minimap drag")
  }

  /// Polls until `condition` holds. Returns false when `timeout` passes first.
  private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) async throws -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    while !condition() {
      guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    return true
  }
  fileprivate func testVinylRetry() async throws {
    GameScreen.shared.dismissAll()
    var updated = settings
    updated.music = .amigaModules
    updated.musicVolume = 0
    apply(updated)
    if dataSets.isEmpty { loadContent() }
    playFirstLevel()
    try check(session?.isComplete == false, "The vinyl retry needs a live level")
    playfield.startCountdown.cancel()
    levelMusic = nil
    phase = .playing
    isPaused = false
    needsAttemptMusic = false
    startedMusicIdentity = nil
    playMusicForCurrentLevel()
    try check(music.isOutputRunning && music.currentURL != nil, "No module played before the vinyl retry")
    let tune = music.currentURL
    brakeMusicForRetry()
    try check(music.isVinylBraking, "The vinyl brake did not start")
    let braked = try await waitUntil(2) { !music.isVinylBraking && music.vinylRate < 0.7 }
    try check(braked, "The brake did not lower the pitch")
    releaseMusicAfterRetry()
    let released = try await waitUntil(2) { !music.isVinylBraking && music.vinylRate == 1 && music.isOutputRunning }
    try check(released, "The next attempt did not release the record to full speed")
    try check(music.currentURL == tune, "The vinyl ramp changed the tune")
    retry()
    try check(needsAttemptMusic && !music.isOutputRunning, "The retry played music before Ready")
    playfield.startCountdown.cancel()
    isPaused = false
    step()
    try check(!needsAttemptMusic && music.isOutputRunning && music.currentURL == tune,
        "The retry did not resume the selected tune after Ready")
    print("PASS vinyl brake and release, silent retry and music after Ready")
  }

  fileprivate func testInterruptedFade() async throws {
    // The player continues a recording when two levels use the same file.
    let recordings = soundtrackLibrary.values.flatMap { $0 }.sorted { $0.path < $1.path }
    try check(!recordings.isEmpty, "missing DJ fade fixtures")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { dj.stop(); try? FileManager.default.removeItem(at: folder) }
    var entries = 0
    func enterLevel() throws {
      entries += 1
      let source = recordings[entries % recordings.count]
      let track = folder.appendingPathComponent("\(entries)-" + source.lastPathComponent)
      try FileManager.default.copyItem(at: source, to: track)
      try check(dj.startLevel(url: track, identity: "interrupted-fade-\(entries)"),
        "The DJ could not open the next recording.")
    }
    dj.setVolume(0)
    dj.start()
    try enterLevel()
    // Interrupt the level-entry fade while its outgoing decks still play.
    try await Task.sleep(nanoseconds: 1_200_000_000)
    try enterLevel()
    try await Task.sleep(nanoseconds: 80_000_000)
    try check(dj.isCrossfading && dj.playingDeckCount >= 2, "cancelled fade finished the new transition")
    try await Task.sleep(nanoseconds: 2_800_000_000)
    try check(!dj.isCrossfading && dj.playingDeckCount == 1, "fade did not retire its outgoing deck")
    try enterLevel()
    try await Task.sleep(nanoseconds: 80_000_000)
    try check(dj.isCrossfading && dj.playingDeckCount == 2, "The fade did not start before suspension.")
    dj.suspendOutput()
    try await Task.sleep(nanoseconds: 2_800_000_000)
    try check(dj.isCrossfading && dj.playingDeckCount == 0, "Suspended fade consumed its remaining duration")
    dj.resumeOutput()
    try await Task.sleep(nanoseconds: 80_000_000)
    try check(dj.isCrossfading && dj.playingDeckCount >= 1, "Resuming skipped the suspended fade")
    // The selected level's incoming deck resumes without a beat or bar wait.
    let resumed = ProcessInfo.processInfo.systemUptime
    while dj.isCrossfading && dj.playingDeckCount < 2 && ProcessInfo.processInfo.systemUptime - resumed < 4.5 {
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    try check(dj.isCrossfading && dj.playingDeckCount == 2, "The resumed fade did not start its destination")
    // A delayed callback must not extend the fade duration.
    usleep(7_500_000)
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(!dj.isCrossfading && dj.playingDeckCount == 1, "A delayed main actor stretched the fade")
    try enterLevel()
    dj.stop()
    dj.start()
    try await Task.sleep(nanoseconds: 100_000_000)
    try check(dj.isPlaying && dj.playingDeckCount == 1, "cancelled fade damaged restarted playback")
    dj.stop()
    print("PASS overlapping DJ cues, fade completion and stop/start cancellation")
  }

  fileprivate func testSteppedCompletion() throws {
    let previousSettings = settings
    settings.music = .amigaModules; settings.musicStyle = .faithful
    settings.musicVolume = 0; settings.pauseMusicBeatOnly = false
    music.setMuted(true); music.setVolume(0); music.setEnhancements(.faithful)
    let selectedTrack = Bundle.main.resourceURL!.appendingPathComponent("Music/lemmings_music_mod/cancan.mod")
    defer {
      music.stop(); settings = previousSettings; userPausedMusic = false
      music.setEnhancements(previousSettings.musicStyle == .modern ? .modern : .faithful)
    }
    buildInterface()
    autoreleasepool { window.close() }
    window.title = "Window ownership check"
    renderScreen()
    try check(window.title == "Window ownership check", "Closing the main window invalidated the app-owned window")
    window.orderOut(nil)
    print("PASS closing the main window preserves ownership for delayed screen refreshes")
    for fan in [false, true] {
      for win in [false, true] {
        let label = "step-\(fan)-\(win)-\(UUID())"
        var gameFlow = ClassicGameFlow(ranks: [ClassicRank(name: "Test", levelIndices: [0, 1])])
        gameFlow.startGame()
        gameFlow.selectRank(0)
        gameFlow.beginPlaying()
        flow = gameFlow
        phase = .playing
        session = FinalTickSession(win: win)
        arcadeRunID = UUID(); arcadeProfileID = ArcadeStore.shared.records.activeProfileID
        let trolleyConditions = TrolleyConditions(gameID: "integration", packID: fan ? "fan" : "classic", levelID: label,
          levelFingerprint: label, rulesetVersion: "test-v1", physicsMode: "test", population: 1, rescueRequirement: 1,
          startingSkills: [:], timeLimitSeconds: 1)
        arcadeLevel = ArcadeLevel(id: label, title: label, game: "Test", rules: "Test rules", total: 1, required: 1,
          conditions: trolleyConditions)
        fanPlaying = fan
        fanPack = URL(fileURLWithPath: "/test-pack.zip")
        fanQueue = [FanLevelLibrary.Entry(file: "test.lvl", section: nil, label: label)]
        resultMusic.retire()
        music.stop(); _ = music.play(url: selectedTrack); try music.start()
        isPaused = true; applyUserMusicPause()
        try check(!music.isOutputRunning, "Paused final-tick fixture did not suspend selected music")
        stepForward()
        try check(phase == .results, "single-step did not show results (fan=\(fan), win=\(win))")
        try check(isPaused && session?.isComplete == true,
          "Completed single-step resumed gameplay")
        try check(!music.isOutputRunning && resultMusic.owner == arcadeRunID,
          "Finishing a paused attempt restarted music or lost fade ownership (fan=\(fan), win=\(win))")
        try check(music.currentURL == selectedTrack && music.muted,
          "Completion replaced the selected tune or cleared mute")
        try check(arcadeReport?.run.saved == (win ? 1 : 0), "Completion did not record the actual rescue result")
        try check(arcadeReport?.trolley?.attempt.run.didWin == win,
          "Trolley did not preserve the original pass/fail outcome")
        try check(arcadeReport?.trolley?.attempt.metrics.lost == (win ? 0 : 1),
          "Trolley did not capture released population on final tick")
        try check(arcadeReport?.trolley?.attempt.maximum.status == .observed,
          "Game completion fabricated verified metadata")
        try check(playfield.overlayRetryLine != nil, "Results omitted the clickable retry action")
        if fan {
          try check(FanLevelLibrary.Progress.hasPassed(pack: fanPack!, label: label) == win,
            "single-step recorded the wrong fan result")
        } else {
          try check(flow?.hasPassed(rank: "Test", position: 0) == win,
            "single-step recorded the wrong campaign result")
        }
        let trolleyCount = ArcadeStore.shared.records.trolley.attempts.count
        finishSessionIfNeeded()
        try check(ArcadeStore.shared.records.trolley.attempts.count == trolleyCount, "Repeated completion changed Trolley history")
        try check(phase == .results, "completion was not idempotent")
        try check(ArcadeStore.shared.records.stats(level: arcadeLevel!, profileID: arcadeProfileID, assisted: false).attempts == 1,
          "One completed level counted as several arcade attempts")
      }
    }
    fanPlaying = false
    print("PASS final single-step handles wins, losses, campaign and fan progress")
  }
}

@MainActor private func testPointerAssignment() throws {
    var terrain = try NeoLemmixTerrain(width: 128, height: 96)
    for x in 0..<128 { terrain.setSolid(true, x: x, y: 48) }
    let config = try NeoLemmixConfiguration(totalLemmings: 2, requiredToSave: 1,
        spawnInterval: 4, entrances: [], preplacedLemmings: [
            .init(position: .init(x: 40, y: 48)), .init(position: .init(x: 44, y: 48))],
        skills: [.climber: .finite(2), .builder: .finite(1)])
    let simulation = try NeoLemmixSimulation(terrain: terrain, configuration: config)
    let session = NeoLemmixSession(simulation: simulation, width: 128, height: 96)
    let skill = session.skills.firstIndex { $0.name.lowercased() == "climber" }!
    let ids = session.lemmings.map(\.id)
    let view = PlayfieldView(frame: CGRect(x: 0, y: 0, width: 384, height: 288))
    view.levelImage = CGContext(data: nil, width: 128, height: 96, bitsPerComponent: 8,
        bytesPerRow: 128 * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()
    view.session = session; view.phase = .playing; view.selectedSkill = { skill }
    view.viewport.levelSize = CGSize(width: 128, height: 96)
    view.viewport.viewSize = view.bounds.size
    var feedback = ReticleFeedback()
    try check(feedback.state(eligible: false, duplicate: nil, now: 1) == .unavailable, "Empty reticle was not grey")
    try check(feedback.state(eligible: true, duplicate: nil, now: 1) == .eligible, "Eligible reticle was not green")
    feedback.assigned(now: 2)
    try check(feedback.state(eligible: false, duplicate: "1:climber", now: 2.05) == .assigned, "Successful assignment did not pulse")
    try check(feedback.state(eligible: false, duplicate: "1:climber", now: 2.11) == .alreadyAssigned, "Already assigned target did not show orange")
    try check(feedback.state(eligible: false, duplicate: "1:climber", now: 2.20) == .unavailable, "Orange cue lingered")
    try check(feedback.state(eligible: true, duplicate: "1:climber", now: 2.21) == .eligible, "Orange cue obscured an eligible neighbour")
    let point = CGPoint(x: 40, y: 43)
    let before = session.simulation.snapshot()
    try check(view.lemming(at: point)?.id == ids[0], "Pointer did not choose the nearest eligible lemming")
    try check(session.simulation.snapshot() == before && session.recovery.inputs.isEmpty,
        "Hover eligibility mutated simulation or replay history")
    try check(session.assign(skillIndex: skill, to: ids[0]) == nil, "Target fixture could not assign the first climber")
    try check(session.assignmentState(skillIndex: skill, to: ids[0]) == .alreadyAssigned,
        "An existing permanent skill was not distinguished from an invalid assignment")
    try check(view.lemming(at: point) == nil && !session.canAssign(skillIndex: skill, to: ids[1]),
        "The pointer offered a second NeoLemmix assignment in one frame")
    session.tick()
    try check(view.lemming(at: point)?.id == ids[1], "An ineligible overlapping lemming blocked an eligible neighbour")
    try check(view.lemming(at: CGPoint(x: 50, y: 43))?.id == ids[1], "Sprite-edge allowance was not applied")
    try check(view.lemming(at: CGPoint(x: 65, y: 43)) == nil, "Pointer reached a distant lemming")
    var assigned: Int?
    view.onAssign = { id in
        if session.assign(skillIndex: skill, to: id) == nil { assigned = id }
    }
    view.handleClick(at: view.viewport.viewPoint(fromLevel: point))
    try check(assigned == ids[1] && view.lemming(at: point) == nil,
        "Green target did not assign, or empty supply still offered a target")

    let moving = NeoLemmixSession(simulation: simulation, width: 128, height: 96)
    view.session = moving
    view.onAssign = { id in
        if moving.assign(skillIndex: skill, to: id) == nil { assigned = id }
    }
    view.handleMove(to: view.viewport.viewPoint(fromLevel: point))
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    for _ in 0..<8 { moving.tick() }
    try check(view.clickTarget(at: point)?.id == ids[0], "Click lost the recently displayed green target while it moved")
    assigned = nil
    view.handleClick(at: view.viewport.viewPoint(fromLevel: point))
    try check(assigned == ids[0], "Moving green target was not assigned on click")
    view.didAssign(to: ids[0])
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try check(view.hdrFlashes.contains { $0.tint == .green }, "Assignment pulse did not reach the HDR compositor")
    view.reduceFlashes = true
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try check(view.hdrFlashes.allSatisfy { $0.tint != .green }, "Reduced flashes still emitted an HDR assignment pulse")

    try check(GameMenuArtwork.renderer() != nil, "Bundled menu artwork font is missing")
    let menu = PlayfieldView(frame: CGRect(x: 0, y: 0, width: 1000, height: 720))
    menu.interfaceArtwork = nil
    menu.phase = .briefing
    menu.overlayTitle = "LEMMINGS"
    menu.overlayLines = ["LEMMINGS 1/120", "OH MY! ALL LEMMINGS!"]
    menu.overlayHighlight = 0
    let menuBitmap = menu.bitmapImageRepForCachingDisplay(in: menu.bounds)!
    menu.cacheDisplay(in: menu.bounds, to: menuBitmap)
    var bluePixels = 0
    for y in stride(from: 0, to: menuBitmap.pixelsHigh, by: 4) {
      for x in stride(from: 0, to: menuBitmap.pixelsWide, by: 4) {
        if let color = menuBitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
           color.blueComponent > 0.25, color.blueComponent > color.greenComponent * 1.3,
           color.blueComponent > color.redComponent * 1.3 { bluePixels += 1 }
      }
    }
    try check(bluePixels > 30, "Game selection menu fell back to plain lettering without level artwork")
    let captures = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/ui-font-check")
    try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
    try menuBitmap.representation(using: .png, properties: [:])!.write(
        to: captures.appendingPathComponent("menu-without-level-artwork.png"))


    let floor = Data((0..<(128 * 96)).map { UInt8($0 / 128 >= 48 ? 1 : 0) })
    let classicTerrain = try ClassicDOSTerrain(width: 128, height: 96, solidMask: floor, steelMask: Data(repeating: 0, count: 128 * 96))
    let classicConfig = ClassicDOSConfiguration(totalLemmings: 1, requiredToSave: 1, timeLimitTicks: nil,
        initialReleaseRate: 99, entrances: [.init(x: 40, y: 20)], initialSkills: [.climber: 1], maximumX: 127, maximumY: 95)
    let classic = ClassicSession(simulation: try ClassicDOSSimulation(terrain: classicTerrain, configuration: classicConfig), width: 128, height: 96)
    for _ in 0..<100 where classic.lemmings.isEmpty { classic.tick() }
    let climber = ClassicSkill.allCases.firstIndex(of: .climber)!
    let id = classic.lemmings.first!.id
    let hash = ClassicDOSReplayRecorder.stateHash(of: classic.simulation)
    try check(classic.canAssign(skillIndex: climber, to: id), "Classic eligibility rejected a valid climber")
    try check(ClassicDOSReplayRecorder.stateHash(of: classic.simulation) == hash && classic.recoveryEvents.isEmpty,
        "Classic hover eligibility changed the run")
    try check(classic.assign(skillIndex: climber, to: id) == nil && !classic.canAssign(skillIndex: climber, to: id),
        "Classic hover eligibility did not follow actual assignment rules")
    print("PASS nearest eligible targeting, overlap, edge allowance, moving green target, exhausted skills and mutation-free Classic/fan probes")
}

@MainActor private func testGameTypography() async throws {
    GameScreen.shared.dismissAll()
    let previousWindow = GameScreen.shared.gameWindow
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
    GameScreen.shared.gameWindow = host
    defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = previousWindow }
    let folder = URL(fileURLWithPath: ".build/typography/screens")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func children(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(children) }
    func capture(_ name: String) async throws {
        let root = host.contentView!
        root.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 30_000_000)
        CATransaction.flush()
        children(root).forEach { $0.needsDisplay = true }
        let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
        root.displayIgnoringOpacity(root.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }
    let settingsPage = SettingsWindow(settings: ClassicSettings(), options: ClassicSettingsOptions(graphics: [], music: [.silent], sound: []))
    settingsPage.show()
    host.contentView!.layoutSubtreeIfNeeded()
    let tabs = children(host.contentView!).compactMap { $0 as? GameTabButton }
    try check(tabs.count == 7, "Settings lost a tab")
    for tab in tabs {
        try check(tab.frame.width > 0 && tab.frame.height >= 28, "Settings tab lost its input target")
        tab.performClick(nil)
        try check(tab.state == .on, "Settings tab did not select")
        try await capture("settings-" + tab.title.lowercased())
        if tab.title.lowercased() == "audio" {
            let falls = children(host.contentView!).compactMap { $0 as? GameCheckButton }.first { $0.title == "Play death sound" }
            try check(falls?.state == .on, "Bottom-fall sounds must default on")
            guard let falls else { fatalError("Missing bottom-fall setting") }
            try check(falls.bounds.width >= falls.intrinsicContentSize.width && falls.bounds.height >= 28, "Bottom-fall input target is clipped")
            falls.performClick(nil)
            try check(falls.state == .off, "Bottom-fall switch did not turn off")
            try await capture("settings-audio-falls-off")
            falls.performClick(nil)
            try check(falls.state == .on, "Bottom-fall switch did not turn on")
        }
    }
    GameScreen.shared.dismissAll()
    let achievements = AchievementsWindow()
    achievements.show(progress: ClassicAchievementProgress())
    try await capture("achievements")
    GameScreen.shared.dismissAll()
    let page = GameMenuPage(title: "Typography", subtitle: "Green headings / blue supporting text")
    let heading = GameLabel(labelWithString: "Section heading"); heading.role = .heading
    let body = GameLabel(labelWithString: "Supporting text"); body.role = .body
    let title = GameLabel(labelWithString: "Page title"); title.role = .title
    for (index, label) in [title, heading, body].enumerated() {
        label.frame = CGRect(x: 24, y: 390 - index * 60, width: 700, height: 48)
        label.alignment = .left; page.body.addSubview(label)
    }
    try check(title.intrinsicContentSize.height > body.intrinsicContentSize.height, "Page title lost its larger game face")
    let search = GameSearchField(frame: CGRect(x: 24, y: 120, width: 480, height: 36))
    search.stringValue = "Builder"; page.body.addSubview(search)
    var pressed = 0
    let action = GameActionButton(title: "Continue") { pressed += 1 }
    action.frame = CGRect(x: 24, y: 36, width: 240, height: 48); page.body.addSubview(action)
    GameScreen.shared.present(page, owner: host)
    try await capture("roles")
    action.performClick(nil)
    try check(pressed == 1, "Bitmap action lost its input")
    search.selectText(nil)
    guard let editor = search.currentEditor() as? GameFieldEditor else {
        throw IntegrationFailure(message: "Search editing exposed the native font: \(String(describing: search.currentEditor()))")
    }
    editor.insertText("Miner", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    try check(editor.string == "Miner", "Bitmap editor broke text replacement")
    editor.setSelectedRange(NSRange(location: 0, length: 2))
    try await capture("search-editing")
    print("PASS game typography, settings tab targets, title hierarchy, actions and bitmap search editing")
}

/** Supplies precise trackpad-sized deltas without depending on attached hardware. */
private final class ContentBrowserScrollEvent: NSEvent {
    private let horizontal: CGFloat
    private let vertical: CGFloat
    private let precise: Bool
    private let scrollPhase: NSEvent.Phase
    private let scrollMomentumPhase: NSEvent.Phase

    init(
        horizontal: CGFloat = 0,
        vertical: CGFloat,
        precise: Bool = true,
        phase: NSEvent.Phase = [],
        momentumPhase: NSEvent.Phase = []
    ) {
        self.horizontal = horizontal
        self.vertical = vertical
        self.precise = precise
        scrollPhase = phase
        scrollMomentumPhase = momentumPhase
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var scrollingDeltaX: CGFloat { horizontal }
    override var scrollingDeltaY: CGFloat { vertical }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var phase: NSEvent.Phase { scrollPhase }
    override var momentumPhase: NSEvent.Phase { scrollMomentumPhase }
}

private actor ContentBrowserArtworkFixture {
    private var requests: [String: Int] = [:]

    func load(_ key: String) -> LevelPreviewBitmap? {
        requests[key, default: 0] += 1
        let width = 320, height = 160
        let seed = key.utf8.reduce(UInt32(2_166_136_261)) {
            ($0 ^ UInt32($1)) &* 16_777_619
        }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let stripe = UInt8((x / 32 + y / 20) % 2)
                pixels[offset] = UInt8(truncatingIfNeeded: seed >> 16) &+ stripe &* 48
                pixels[offset + 1] = UInt8(truncatingIfNeeded: seed >> 8)
                  &+ UInt8(truncatingIfNeeded: y)
                pixels[offset + 2] = UInt8(truncatingIfNeeded: seed)
                  &+ UInt8(truncatingIfNeeded: x)
            }
        }
        return LevelPreviewBitmap(width: width, height: height, rgba: Data(pixels))
    }

    func requestCounts() -> [String: Int] { requests }
}

@MainActor private func testContentBrowser(checksFullLayout: Bool = true) async throws {
    GameScreen.shared.dismissAll()
    let host = SpeedTestWindow(
        contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720),
        styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1120, height: 720))
    host.makeKeyAndOrderFront(nil)
    defer { GameScreen.shared.dismissAll(); host.orderOut(nil) }
    let output = URL(fileURLWithPath: ".build/content-browser")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    func capture(_ name: String) async throws {
        let root = host.contentView!
        func invalidate(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(invalidate)
        }
        invalidate(root)
        root.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 30_000_000)
        CATransaction.flush()
        invalidate(root)
        if let composited = CGWindowListCreateImage(
          .null,
          .optionIncludingWindow,
          CGWindowID(host.windowNumber),
          [.boundsIgnoreFraming, .bestResolution]) {
            let bitmap = NSBitmapImageRep(cgImage: composited)
            try bitmap.representation(using: .png, properties: [:])!.write(
              to: output.appendingPathComponent(name + ".png"))
            return
        }
        let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
        root.displayIgnoringOpacity(
          root.bounds,
          in: NSGraphicsContext(bitmapImageRep: bitmap)!)
        try bitmap.representation(using: .png, properties: [:])!.write(
            to: output.appendingPathComponent(name + ".png"))
    }

    let classicIdentity = LevelCatalogueIdentity(
        engine: .classic, packID: "fixture-pack", levelID: "fixture-level")
    let typedEntry = LevelCatalogueEntry(
        identity: classicIdentity, packName: "Fixture pack", levelName: "Fixture level",
        number: 1, status: .complete)
    let typedCatalogue = LevelCatalogue(revision: "fixture", packs: [
        .init(engine: .classic, id: "fixture-pack", name: "Fixture pack",
              status: .complete, levels: [typedEntry]),
    ])
    try check(typedCatalogue.resolve(classicIdentity) == typedEntry
      && typedCatalogue.resolve(.init(
        engine: .lemmings2, packID: classicIdentity.packID, levelID: classicIdentity.levelID)) == nil,
      "The catalogue resolved a level without its explicit engine identity")
    let removedCatalogue = LevelCatalogue(revision: "fixture-2", packs: [])
    try check(removedCatalogue.resolve(classicIdentity) == nil,
      "The catalogue silently substituted a removed level")

    let archive = output.appendingPathComponent("changed-archive-fixture")
    defer { try? FileManager.default.removeItem(at: archive) }
    try Data("before".utf8).write(to: archive, options: .atomic)
    guard let archiveFingerprint = FanLevelLibrary.archiveFingerprint(archive) else {
        throw IntegrationFailure(message: "The browser could not fingerprint a fan archive")
    }
    try check(FanLevelLibrary.archiveMatches(archive, fingerprint: archiveFingerprint),
      "An unchanged fan archive failed its identity check")
    try Data("after".utf8).write(to: archive, options: .atomic)
    try check(!FanLevelLibrary.archiveMatches(archive, fingerprint: archiveFingerprint),
      "A changed fan archive kept its previous identity")
    try check(LevelVerificationPolicy.classicFan(archive: archive) == .unverified,
      "An imported archive was labelled Playable without corpus evidence")

    let artworkKeys = (0..<7).map { "level-\($0):revision-1" }
    let items = (0..<7).map { index in
        LevelCoverFlowItem(
            id: "level-\(index)",
            title: "Level \(index + 1)",
            subtitle: index < 3 ? "Classic / Complete" : "Lemmings 2 / Preview",
            detail: "Pack \(index / 3 + 1)",
            isAvailable: index != 6,
            artworkKey: artworkKeys[index])
    }
    let page = GameMenuPage(title: "Level Select", subtitle: "Fixture pack")
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    let artworkFixture = ContentBrowserArtworkFixture()
    carousel.artworkLoader = { key in await artworkFixture.load(key) }
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    var starts = 0
    carousel.onStart = { _ in starts += 1 }
    let primary = page.addPrimaryAction("Start") { carousel.startSelectedItem() }
    primary.keyEquivalent = "\r"; primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    carousel.onSelectionChanged = { [weak primary] item in
        primary?.isEnabled = item.isAvailable
        primary?.needsDisplay = true
    }
    carousel.configure(items: items, selectedID: "level-3", reduceMotion: false)
    GameScreen.shared.present(page, owner: host, focus: carousel)
    func checkWorkerLifecycle() async throws {
        let detachedKey = "detached-\(UUID().uuidString)"
        carousel.removeFromSuperview()
        carousel.configure(items: [.init(id: detachedKey, title: "Detached", subtitle: "Fixture", detail: "", artworkKey: detachedKey)],
          selectedID: detachedKey, reduceMotion: true)
        try await Task.sleep(nanoseconds: 10_000_000)
        let detachedRequests = await artworkFixture.requestCounts()
        try check(detachedRequests[detachedKey] == nil,
          "A detached carousel started artwork work behind gameplay")
        page.body.addSubview(carousel)
        for _ in 0..<200 where carousel.visualState(at: 0)?.hasArtwork != true {
          try await Task.sleep(nanoseconds: 5_000_000)
        }
        try check(carousel.visualState(at: 0)?.hasArtwork == true,
          "Returning to the browser did not restart its selected preview")
    }
    host.contentView?.layoutSubtreeIfNeeded()
    for _ in 0..<200 {
        if (0..<7).allSatisfy({ carousel.visualState(at: $0)?.hasArtwork == true }) { break }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    try check((0..<7).allSatisfy({ carousel.visualState(at: $0)?.hasArtwork == true }),
      "CoverFlow did not load artwork for every visible level")
    try await capture("coverflow")

    try check(carousel.selectedItem?.id == "level-3" && !carousel.usesReducedMotionLayout,
      "CoverFlow did not centre the requested typed entry")
    var cards = carousel.subviews.compactMap { $0 as? NSButton }
    try check(cards.count == 7 && cards.allSatisfy { $0.frame.width >= 100 && $0.frame.height >= 150 },
      "CoverFlow cards lost their input targets")
    try check(cards.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty },
      "CoverFlow cards lost their VoiceOver names")

    guard let centreState = carousel.visualState(at: 3),
          let leftState = carousel.visualState(at: 2),
          let rightState = carousel.visualState(at: 4) else {
        throw IntegrationFailure(message: "CoverFlow omitted a visible 3D state")
    }
    let tolerance: CGFloat = 0.001
    try check(abs(centreState.rotationY) < tolerance
      && centreState.depth > 0
      && abs(centreState.scale - 1.5) < tolerance,
      "The centred CoverFlow card did not face forward and move towards the viewer")
    try check(leftState.rotationY * rightState.rotationY < 0
      && leftState.rotationY > 0 && rightState.rotationY < 0
      && abs(abs(leftState.rotationY) - .pi / 4) < tolerance
      && abs(abs(leftState.rotationY) - abs(rightState.rotationY)) < tolerance,
      "CoverFlow side cards did not use balanced opposing rotations")
    try check(leftState.depth < 0 && rightState.depth < 0
      && centreState.backDepth > leftState.frontDepth
      && centreState.backDepth > rightState.frontDepth
      && leftState.backDepth < leftState.frontDepth
      && rightState.backDepth < rightState.frontDepth
      && leftState.scale < centreState.scale && rightState.scale < centreState.scale,
      "CoverFlow side planes did not settle fully behind the centred card")
    try check(centreState.perspective < 0
      && centreState.inputTransformIsIdentity
      && leftState.inputTransformIsIdentity
      && rightState.inputTransformIsIdentity,
      "CoverFlow did not keep stable input slots under one perspective stage")
    func edgeLength(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }
    let leftCorners = leftState.projectedCoverCorners
    let rightCorners = rightState.projectedCoverCorners
    let centreCorners = centreState.projectedCoverCorners
    func xExtent(_ corners: [CGPoint]) -> ClosedRange<CGFloat> {
        corners.map(\.x).min()!...corners.map(\.x).max()!
    }
    try check(leftCorners.count == 4 && rightCorners.count == 4
      && abs(edgeLength(leftCorners[0], leftCorners[3])
        - edgeLength(leftCorners[1], leftCorners[2])) > 2
      && abs(edgeLength(rightCorners[0], rightCorners[3])
        - edgeLength(rightCorners[1], rightCorners[2])) > 2,
      "CoverFlow side cards did not project to visible perspective trapezoids")
    try check(xExtent(leftCorners).upperBound + 4 <= xExtent(centreCorners).lowerBound
      && xExtent(centreCorners).upperBound + 4 <= xExtent(rightCorners).lowerBound,
      "A settled side cover cut across the centred cover border")
    try check((0..<7).allSatisfy {
        guard let state = carousel.visualState(at: $0) else { return false }
        return state.reflectionVisible && state.hasArtwork
          && state.artworkKey == artworkKeys[$0]
      }, "CoverFlow lost a level image or its reflection")

    carousel.setReducedMotion(true)
    host.contentView?.layoutSubtreeIfNeeded()
    guard let reducedCentre = carousel.visualState(at: 3),
          let reducedSide = carousel.visualState(at: 2) else {
        throw IntegrationFailure(message: "Live reduced motion omitted a visible card")
    }
    try check(carousel.selectedItem?.id == "level-3"
      && carousel.usesReducedMotionLayout
      && abs(reducedCentre.perspective) < tolerance
      && abs(reducedCentre.rotationY) < tolerance
      && abs(reducedSide.rotationY) < tolerance
      && !reducedCentre.reflectionVisible
      && !reducedSide.reflectionVisible,
      "Turning on reduced motion did not update the open CoverFlow in place")
    carousel.setReducedMotion(false)
    host.contentView?.layoutSubtreeIfNeeded()
    guard let restoredCentre = carousel.visualState(at: 3),
          let restoredSide = carousel.visualState(at: 2) else {
        throw IntegrationFailure(message: "Restored CoverFlow omitted a visible card")
    }
    try check(carousel.selectedItem?.id == "level-3"
      && !carousel.usesReducedMotionLayout
      && restoredCentre.perspective < 0
      && abs(restoredSide.rotationY) > tolerance
      && restoredCentre.reflectionVisible
      && restoredSide.reflectionVisible,
      "Turning off reduced motion did not restore the open CoverFlow in place")
    let initialArtworkRequests = await artworkFixture.requestCounts()
    try check(initialArtworkRequests.count == artworkKeys.count
      && artworkKeys.allSatisfy { initialArtworkRequests[$0] == 1 },
      "CoverFlow requested a visible level image more than once")

    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: -30, phase: .began))
    try check(abs(carousel.coverFlowPosition - 3.5) < tolerance,
      "The CoverFlow fixture did not reach an exact half-card position")
    guard let halfwayLeft = carousel.visualState(at: 3),
          let halfwayRight = carousel.visualState(at: 4) else {
        throw IntegrationFailure(message: "CoverFlow omitted a half-card plane")
    }
    let halfwayLeftExtent = xExtent(halfwayLeft.projectedCoverCorners)
    let halfwayRightExtent = xExtent(halfwayRight.projectedCoverCorners)
    try check(halfwayLeftExtent.upperBound + 4 <= halfwayRightExtent.lowerBound,
      "The two half-card planes intersected at the centre hand-off")
    try check(halfwayRight.stackOrder > halfwayLeft.stackOrder,
      "The selected half-card did not have an explicit front order")
    try await capture("coverflow-halfway")
    for (index, state) in [(3, halfwayLeft), (4, halfwayRight)] {
        let centroid = state.projectedCoverCorners.reduce(CGPoint.zero) {
            CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4)
        }
        let hostPoint = carousel.convert(centroid, to: host.contentView)
        let hit = host.contentView?.hitTest(hostPoint)
        try check(hit === cards.first(where: { $0.tag == index }),
          "Half-card \(index) lost its projected mouse target; hit \((hit as? NSButton)?.tag ?? -1)")
    }
    carousel.configure(items: items, selectedID: "level-3", reduceMotion: false)
    try await Task.sleep(nanoseconds: 30_000_000)
    CATransaction.flush()

    guard let selectedInputCard = cards.first(where: { $0.tag == 3 }) else {
        throw IntegrationFailure(message: "CoverFlow omitted its selected input slot")
    }
    let projectedCentre = centreState.projectedCoverCorners
    let projectedLeft = projectedCentre.map(\.x).min()!
    let projectedMidY = (projectedCentre.map(\.y).min()!
      + projectedCentre.map(\.y).max()!) / 2
    let projectedOnlyPoint = CGPoint(
      x: (projectedLeft + selectedInputCard.frame.minX) / 2,
      y: projectedMidY)
    try check(!selectedInputCard.frame.contains(projectedOnlyPoint),
      "The CoverFlow fixture did not extend beyond its stable input slot")
    let projectedHostPoint = carousel.convert(projectedOnlyPoint, to: host.contentView)
    try check(host.contentView?.hitTest(projectedHostPoint) === selectedInputCard,
      "CoverFlow did not hit the visible projected cover outside its raw input slot")

    guard let mouseCard = cards.first(where: { $0.tag == 4 }) else {
        throw IntegrationFailure(message: "CoverFlow omitted a visible mouse target")
    }
    let rightCentroid = rightCorners.reduce(CGPoint.zero) {
        CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4)
    }
    let rightOutsideEdge = CGPoint(
      x: (rightCorners[1].x + rightCorners[2].x) / 2,
      y: (rightCorners[1].y + rightCorners[2].y) / 2)
    let visibleRightPoint = CGPoint(
      x: rightCentroid.x * 0.25 + rightOutsideEdge.x * 0.75,
      y: rightCentroid.y * 0.25 + rightOutsideEdge.y * 0.75)
    let mousePoint = carousel.convert(visibleRightPoint, to: host.contentView)
    try check(host.contentView?.hitTest(mousePoint) === mouseCard,
      "CoverFlow's visible mouse target did not hit its card")
    let windowPoint = host.contentView!.convert(mousePoint, to: nil)
    let mouseDown = NSEvent.mouseEvent(with: .leftMouseDown, location: windowPoint,
      modifierFlags: [], timestamp: 1, windowNumber: host.windowNumber, context: nil,
      eventNumber: 0, clickCount: 1, pressure: 1)!
    let mouseUp = NSEvent.mouseEvent(with: .leftMouseUp, location: windowPoint,
      modifierFlags: [], timestamp: 1.01, windowNumber: host.windowNumber, context: nil,
      eventNumber: 0, clickCount: 1, pressure: 0)!
    NSApp.postEvent(mouseUp, atStart: true)
    mouseCard.mouseDown(with: mouseDown)
    try check(carousel.selectedItem?.id == "level-4" && starts == 0,
      "Clicking a neighbouring cover must select it without starting play")
    let transitionKeys = Set(
      (carousel.visualState(at: 3)?.activeAnimationKeys ?? [])
      + (carousel.visualState(at: 4)?.activeAnimationKeys ?? []))
    try check(transitionKeys.contains("coverFlow.position")
      && transitionKeys.contains("coverFlow.transform"),
      "CoverFlow did not animate position and depth between selections")

    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: -18, phase: .began))
    guard let partialState = carousel.visualState(at: 4) else {
      throw IntegrationFailure(message: "Precise scrolling hid the centred card")
    }
    try check(carousel.selectedItem?.id == "level-4"
      && carousel.isTrackingPreciseScroll
      && carousel.coverFlowPosition > 4 && carousel.coverFlowPosition < 4.5
      && partialState.rotationY > 0 && partialState.rotationY < abs(rightState.rotationY)
      && partialState.frontDepth > rightState.frontDepth
      && partialState.frontDepth < centreState.frontDepth
      && partialState.backDepth < partialState.frontDepth
      && partialState.scale < centreState.scale && partialState.scale > rightState.scale,
      "A precise scroll did not continuously interpolate the CoverFlow cards")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: -9, phase: .ended))
    try check(carousel.isTrackingPreciseScroll && carousel.coverFlowPosition > 4.4,
      "CoverFlow snapped before a pending momentum event could begin")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(
      vertical: 0, momentumPhase: .began))
    try check(carousel.isTrackingPreciseScroll && carousel.coverFlowPosition > 4.4,
      "CoverFlow did not carry the finger position into trackpad momentum")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(
      vertical: -12, momentumPhase: .changed))
    try check(carousel.selectedItem?.id == "level-5"
      && carousel.coverFlowPosition > 4.5 && carousel.coverFlowPosition < 5,
      "CoverFlow did not preserve its fractional position through momentum")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(
      vertical: 0, momentumPhase: .ended))
    try check(carousel.selectedItem?.id == "level-5"
      && !carousel.isTrackingPreciseScroll
      && abs(carousel.coverFlowPosition - 5) < tolerance,
      "CoverFlow did not snap to the nearest card when momentum ended")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: 0.1, precise: false))
    try check(carousel.selectedItem?.id == "level-4",
      "A non-precise wheel event did not make one discrete move")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: 0.1, precise: false))
    try check(carousel.selectedItem?.id == "level-3",
      "A second non-precise wheel event did not make one discrete move")
    let left = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: host.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
      isARepeat: false, keyCode: 123)!
    host.makeFirstResponder(carousel)
    host.sendEvent(left)
    try check(carousel.selectedItem?.id == "level-2", "Left did not move the CoverFlow selection")
    let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: host.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
      isARepeat: false, keyCode: 36)!
    host.sendEvent(enter)
    try check(starts == 1, "Enter did not start the focused level")

    carousel.selectItem(at: 6); carousel.startSelectedItem()
    try check(starts == 1 && !primary.isEnabled,
      "An unavailable level started or left the primary action enabled")
    carousel.configure(items: Array(items.reversed()), reduceMotion: true)
    host.contentView?.layoutSubtreeIfNeeded()
    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: -0.6))
    try check(carousel.selectedIndex == 0 && !carousel.isTrackingPreciseScroll,
      "One reduced-motion scroll fragment moved or animated the list")
    carousel.scrollWheel(with: ContentBrowserScrollEvent(vertical: -0.6))
    try check(carousel.selectedIndex == 1
      && !carousel.isTrackingPreciseScroll
      && abs(carousel.coverFlowPosition - 1) < tolerance,
      "Reduced motion did not keep precise scrolling discrete")
    carousel.selectItem(at: 0)
    try await capture("reduced-motion-list")
    try check(carousel.selectedItem?.id == "level-6" && carousel.usesReducedMotionLayout,
      "A catalogue refresh lost the typed selection or reduced-motion fallback")
    if !checksFullLayout {
      try await checkWorkerLifecycle()
      print("PASS carousel pixels, selection, native input, reduced motion and detached worker cancellation")
      return
    }
    cards = carousel.subviews.compactMap { $0 as? NSButton }
    let widths = Set(cards.map { Int($0.frame.width.rounded()) })
    try check((2...5).contains(cards.count) && widths.count == 1 && cards.allSatisfy { $0.frame.height >= 54 && carousel.bounds.contains($0.frame) },
      "The reduced-motion list has uneven or clipped targets")
    try check(cards.allSatisfy {
        guard let state = carousel.visualState(at: $0.tag) else { return false }
        return abs(state.rotationY) < tolerance
          && abs(state.depth) < tolerance
          && abs(state.scale - 1) < tolerance
          && abs(state.perspective) < tolerance
          && state.inputTransformIsIdentity
          && !state.reflectionVisible
          && state.activeAnimationKeys.isEmpty
          && state.hasArtwork
      }, "Reduced motion retained a 3D transform, reflection or transition animation")
    let reusedArtworkRequests = await artworkFixture.requestCounts()
    try check(reusedArtworkRequests == initialArtworkRequests,
      "CoverFlow reloaded cached level images after selection and layout changes")
    try check(cards.filter { $0.isAccessibilitySelected() }.map(\.tag) == [0]
      && cards.first(where: { $0.tag == 0 })?.accessibilityValueDescription() == "Selected",
      "VoiceOver could not identify the current CoverFlow selection")

    guard let voiceOverCard = cards.first(where: { $0.tag == 2 }) else {
        throw IntegrationFailure(message: "The reduced-motion list omitted a VoiceOver target")
    }
    try check(voiceOverCard.accessibilityPerformPress()
      && carousel.selectedIndex == voiceOverCard.tag && starts == 1,
      "The VoiceOver action did not select its level")

    let navigator = ControllerMenuNavigator()
    try check(navigator.handle(.assign, in: page) && starts == 2,
      "The controller did not activate the primary Start action")
    var selectedCard: NSButton?
    for _ in 0..<10 where selectedCard == nil {
        _ = navigator.handle(.focusUnassigned(-1), in: page)
        if let button = navigator.selected as? NSButton,
           button.isDescendant(of: carousel),
           button.tag != carousel.selectedIndex { selectedCard = button }
    }
    guard let selectedCard else {
        throw IntegrationFailure(message: "The controller could not focus a CoverFlow card")
    }
    _ = navigator.handle(.assign, in: page)
    try check(carousel.selectedIndex == selectedCard.tag,
      "The controller did not select its focused CoverFlow card")

    let cacheItems = (0..<30).map { index in
      LevelCoverFlowItem(
        id: "cache-level-\(index)",
        title: "Cache level \(index + 1)",
        subtitle: "Classic / Complete",
        detail: "Cache fixture",
        isAvailable: true,
        artworkKey: "cache-level-\(index):revision-1")
    }
    carousel.configure(items: cacheItems, selectedID: cacheItems[0].id, reduceMotion: false)
    for index in cacheItems.indices {
      carousel.selectItem(at: index)
      for _ in 0..<100 {
        if carousel.visualState(at: index)?.hasArtwork == true { break }
        try await Task.sleep(nanoseconds: 1_000_000)
      }
      try check(carousel.visualState(at: index)?.hasArtwork == true,
        "CoverFlow did not load cache stress fixture \(index)")
    }
    let cacheLimits = carousel.artworkCacheLimits
    try check(carousel.artworkCacheEntryCount <= cacheLimits.entries
      && carousel.artworkCacheCost <= cacheLimits.cost,
      "CoverFlow's view-local image cache exceeded its fixed limits")
    let recentKey = cacheItems[28].artworkKey!
    let recentRequests = await artworkFixture.requestCounts()[recentKey]
    carousel.selectItem(at: 28)
    let reusedRecentRequests = await artworkFixture.requestCounts()[recentKey]
    try check(reusedRecentRequests == recentRequests,
      "CoverFlow reloaded a recently visited image instead of using its bounded cache")

    func selectedReducedMotionRowIsVisible(_ expectedIndex: Int) -> Bool {
      guard carousel.selectedIndex == expectedIndex,
            let row = carousel.subviews.compactMap({ $0 as? NSButton })
              .first(where: { $0.tag == expectedIndex }) else { return false }
      let rowFrame = row.convert(row.bounds, to: carousel)
      return !row.isHidden && carousel.bounds.insetBy(dx: -1, dy: -1).contains(rowFrame)
    }
    carousel.configure(items: cacheItems, selectedID: cacheItems[0].id, reduceMotion: true)
    host.contentView?.layoutSubtreeIfNeeded()
    host.makeFirstResponder(carousel)
    let pageDown = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: host.windowNumber, context: nil,
      characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 121)!
    host.sendEvent(pageDown)
    try check(selectedReducedMotionRowIsVisible(5),
      "Reduced motion hid the selected row after keyboard navigation")
    host.sendEvent(pageDown)
    try check(selectedReducedMotionRowIsVisible(10),
      "Reduced motion did not keep a later keyboard selection visible")

    let longListNavigator = ControllerMenuNavigator()
    var laterControllerCard: NSButton?
    for _ in 0..<20 where laterControllerCard == nil {
      _ = longListNavigator.handle(.focusUnassigned(1), in: page)
      if let button = longListNavigator.selected as? NSButton,
         button.superview === carousel, button.tag > carousel.selectedIndex {
        laterControllerCard = button
      }
    }
    guard let laterControllerCard else {
      throw IntegrationFailure(message: "The controller could not focus a later reduced-motion row")
    }
    _ = longListNavigator.handle(.assign, in: page)
    try check(selectedReducedMotionRowIsVisible(laterControllerCard.tag),
      "Reduced motion hid the selected row after controller navigation")
    try await checkWorkerLifecycle()
    print("PASS typed CoverFlow selection, mouse, keyboard, controller, VoiceOver and reduced motion")
}

extension AppDelegate {
  fileprivate func testJourneyLoadingFeedback() throws {
    GameScreen.shared.dismissAll()
    let page = GameMenuPage(title: "Oh My! All Lemmings!")
    var pressed = false
    let button = page.addPrimaryAction("Resume") { pressed = true }
    GameScreen.shared.present(page, owner: window)
    let first = GameScreen.shared.beginLoading(owner: window)
    let second = GameScreen.shared.beginLoading(owner: window)
    GameScreen.shared.endLoading(first)
    func indicators(_ view: NSView) -> [GameLoadingIndicator] {
      (view as? GameLoadingIndicator).map { [$0] } ?? view.subviews.flatMap(indicators)
    }
    try check(indicators(page).count == 1, "An old completion cleared the current loading state")
    let indicator = indicators(page)[0]
    try check(indicator.hitTest(CGPoint(x: 10, y: 10)) == nil, "Loading feedback intercepted navigation")
    button.performClick(nil)
    try check(pressed, "Loading feedback disabled the menu action")
    page.frame = CGRect(x: 0, y: 0, width: 1120, height: 720)
    page.layoutSubtreeIfNeeded()
    if let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds) {
      page.cacheDisplay(in: page.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/journey-loading.png"))
    }
    GameScreen.shared.endLoading(second)
    try check(indicators(page).isEmpty, "Finished load left stale feedback")
    GameScreen.shared.dismissAll()
    let start = ProcessInfo.processInfo.systemUptime
    presentLearningJourney()
    try check(playlistFanLoadTask == nil, "Journey hub eagerly validated future fan packs")
    try check(GameScreen.shared.controllerPage(in: window) != nil, "Journey hub did not appear immediately")
    print("PASS journey hub has no fan-pack scan; loading status renders, preserves input and ignores stale completions (hub \(Int((ProcessInfo.processInfo.systemUptime - start) * 1000)) ms)")
    GameScreen.shared.dismissAll()
  }

  fileprivate func testLoadingLatency() async throws {
    if window == nil { buildInterface() }
    func measure(_ name: String, _ work: () throws -> Void) rethrows {
      let start = ProcessInfo.processInfo.systemUptime
      try work()
      print("LOAD \(name): \(String(format: "%.1f", (ProcessInfo.processInfo.systemUptime - start) * 1000)) ms")
    }
    for pass in 1...2 {
      if let root = try? BundledGameResources.lemmings2() {
        measure("L2 saved completion \(pass)") { _ = Lemmings2PlayWindow.savedCompletion(root: root, progressData: Lemmings2PlayWindow.browserProgressData(root: root)) }
        let campaign = try Lemmings2Campaign(root: root)
        let won = LevelCatalogueIdentity(engine: .lemmings2, packID: "tribes-0", levelID: "0:\(campaign.levels[0].fingerprint)")
        let before = Lemmings2PlayWindow.savedCompletion(root: root, progressData: Lemmings2PlayWindow.browserProgressData(root: root))
        try check(Lemmings2PlayWindow.savedCompletion(root: root, progressData: Lemmings2PlayWindow.browserProgressData(root: root), journeyWins: [won]) == before + 1,
          "Cached bundled content hid a new Journey win")
        try check(Lemmings2PlayWindow.savedCompletion(root: root, progressData: Lemmings2PlayWindow.browserProgressData(root: root)) == before,
          "Cached bundled content retained another session's progress")
        if pass == 1 {
          let imported = FileManager.default.temporaryDirectory.appendingPathComponent("completion-import-\(UUID().uuidString)")
          try FileManager.default.createDirectory(at: imported, withIntermediateDirectories: true)
          defer { try? FileManager.default.removeItem(at: imported) }
          try FileManager.default.copyItem(at: root.appendingPathComponent("LEVELS"), to: imported.appendingPathComponent("LEVELS"))
          try check(Lemmings2PlayWindow.savedCompletion(root: imported, progressData: Lemmings2PlayWindow.browserProgressData(root: imported), journeyWins: [won]) == 1,
            "Imported completion fixture did not match its content")
          try Data([0]).write(to: imported.appendingPathComponent("LEVELS/LEVEL000.DAT"), options: .atomic)
          try check(Lemmings2PlayWindow.savedCompletion(root: imported, progressData: Lemmings2PlayWindow.browserProgressData(root: imported), journeyWins: [won]) == 0,
            "Changed imported content reused stale completion data")
        }
        try measure("L2 catalogue \(pass)") { _ = try Lemmings2PlayWindow.browserLevels(root: root, progressData: nil) }
      }
      if let root = try? BundledGameResources.lemmings3() {
        measure("L3 saved completion \(pass)") { _ = Lemmings3PlayWindow.savedCompletion(root: root, progressData: Lemmings3PlayWindow.browserProgressData(root: root)) }
        try measure("L3 catalogue \(pass)") { _ = try Lemmings3PlayWindow.browserLevels(root: root, progressData: [:]) }
      }
    }
    settings.music = .silent
    measure("Classic content") { loadContent() }
    launchMode = .singleTitle; activeTitle = .lemmings
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    measure("Classic select") { selectDataSet() }
    for pass in 1...3 {
      measure("Classic retry \(pass)") { retry() }
    }
    let discovery = await makeLevelBrowserDiscoveryTask().value
    preparedLevelBrowserDiscovery = discovery
    window.makeKeyAndOrderFront(nil)
    for pass in 1...2 {
      GameScreen.shared.dismissAll()
      measure("Classic browser \(pass)") { openLevelBrowser(family: .classic) }
      try check(levelBrowserLoadTask == nil, "Prepared browser showed a loading page")
      try check(GameScreen.shared.controllerPage(in: window) != nil, "Prepared browser was not presented")
    }
    try await Task.sleep(nanoseconds: 250_000_000)
    if let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/loading-browser.png"))
    }
    let selected = levelBrowserPacks(for: .classic).first!.levels.first!
    measure("Prepared Classic Start") { startBrowserLevel(selected.identity) }
    try check(levelBrowserLaunchTask == nil && artworkLevel?.title == selected.levelName,
      "Prepared Start showed a loading page or opened the wrong level")
    GameScreen.shared.dismissAll()
    let replayFolder = FileManager.default.temporaryDirectory.appendingPathComponent("replay-latency-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: replayFolder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: replayFolder) }
    let store = ArcadeStore(file: replayFolder.appendingPathComponent("records.json"), bundledProofs: nil)
    let level = arcadeLevel!
    let run = ArcadeRun(profileID: store.records.activeProfileID, level: level,
      saved: level.total, didWin: true, skills: [:], seconds: 1, telemetry: .init(released: level.total))
    guard let report = store.record(run), let attempt = report.trolley?.attempt else {
      throw IntegrationFailure(message: "Replay retention fixture did not create an attempt")
    }
    let bytes = Data(repeating: 42, count: 32 * 1024 * 1024)
    let source = replayFolder.appendingPathComponent("temporary.mp4")
    try bytes.write(to: source)
    var retention: Task<Void, Never>?
    measure("Replay retention dispatch (32 MB)") {
      retention = store.preserveReplay(source, attemptID: attempt.id)
    }
    try FileManager.default.removeItem(at: source)
    await retention?.value
    guard let replay = store.records.trolley.replays.first else {
      throw IntegrationFailure(message: "Background replay retention did not finish")
    }
    try check(try Data(contentsOf: replayFolder.appendingPathComponent(replay.relativePath)) == bytes,
      "Background retention lost a discarded temporary movie")
    try check(replay.sha256 == ArcadeStore.fingerprint(bytes),
      "Background retention checksum changed")
    print("PASS background replay retention survives source deletion")
    print("Loading latency checks completed")
  }
}

extension AppDelegate {
  fileprivate func testLevelCollections() async throws {
    if window == nil { buildInterface() }
    settings.music = .silent
    loadContent()
    let profile = ArcadeStore.shared.playingProfileID
    let store = try LevelCollections.store(profileID: profile)
    let guest = ArcadeStore.shared.addProfile(initials: "PAL", portrait: 2, select: false)!
    let guestStore = try LevelCollections.store(profileID: guest.id)
    guard let discovery = await makeLevelBrowserDiscoveryTask().value else {
      throw IntegrationFailure(message: "Collections could not discover the bundled library")
    }
    rebuildLevelCatalogue(discovery)
    var examples: [LevelPlaylistEntry] = []
    for engine in LevelSourceEngine.allCases {
      guard let level = levelCatalogue.packs.filter({ $0.engine == engine }).flatMap(\.levels).first(where: \.isAvailable) else {
        throw IntegrationFailure(message: "Collections lack bundled \(engine.displayName) input")
      }
      let entry = try collectionEntry(for: level.identity)
      examples.append(entry)
      try store.toggleFavourite(entry)
      try store.recordVisit(entry)
      try check(playlistResolution(for: entry).canStart, "A \(engine.displayName) collection reference does not resolve")
    }
    try check(guestStore.favourites.isEmpty && guestStore.recentlyPlayed.isEmpty, "Collections crossed profiles")
    try store.recordVisit(examples[0])
    try check(store.recentlyPlayed.count == 4 && store.recentlyPlayed.first?.identity == examples[0].identity,
      "Replaying a level duplicated its history or failed to move it to the front")
    let reloaded = try LevelPlaylistStore(file: store.file)
    try check(reloaded.favourites == store.favourites && reloaded.recentlyPlayed == store.recentlyPlayed,
      "Collections did not survive relaunch")
    try reloaded.toggleFavourite(examples[0])
    do { try store.toggleFavourite(examples[0]); throw IntegrationFailure(message: "A stale collections writer overwrote another app") }
    catch LevelPlaylistStore.Failure.changedOnDisk {}
    try check(store.favourites.count == 4, "A failed collection save changed the in-memory favourites")
    // Continue UI checks with the current writer.
    try reloaded.toggleFavourite(examples[0])
    try LevelCollections.reload(profileID: profile)
    // Use a separate temporary file for retention and backup recovery.
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("collections-retention-\(UUID().uuidString).json")
    let history = try LevelPlaylistStore(file: file)
    for index in 0..<55 {
      let entry = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "history", levelID: "\(index)"),
        catalogueRevision: Self.levelCatalogueRevision, sourceRevision: "test", packNameSnapshot: "History",
        levelNameSnapshot: "Level \(index)", levelNumberSnapshot: index + 1)
      try history.recordVisit(entry)
    }
    try check(history.recentlyPlayed.count == 50 && history.recentlyPlayed.first?.identity.levelID == "54"
      && history.recentlyPlayed.last?.identity.levelID == "5", "Recently Played did not retain the latest 50 distinct levels")
    try Data("broken".utf8).write(to: file)
    let recovered = try LevelPlaylistStore(file: file)
    try check(recovered.recovered && recovered.recentlyPlayed.count == 50, "Collections did not recover their validated backup")
    LevelPlaylistStore.removeData(at: file)

    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    let folder = URL(fileURLWithPath: ".build/collections-ui")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func capture(_ name: String) throws {
      window.contentView?.layoutSubtreeIfNeeded()
      let view = window.contentView!
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
      guard let page = GameScreen.shared.controllerPage(in: window) else { return }
      let controls = descendants(page).compactMap { $0 as? NSButton }.filter { ($0 is GameActionButton || $0 is GameFavouriteButton) && $0.isEnabled && !$0.isHidden }
      for control in controls {
        let point = control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: page)
        try check(page.hitTest(point) === control, "A collections button lost its input target: \(control.title)")
      }
    }
    for (width, height) in [(900, 620), (1120, 720), (1600, 1000)] {
      window.setContentSize(CGSize(width: width, height: height))
      GameScreen.shared.dismissAll()
      presentLevelCollections()
      try capture("\(width)-hub")
      presentLevelCollection(examples, recent: true, profile: profile)
      try await Task.sleep(nanoseconds: 400_000_000)
      try capture("\(width)-recent")
      guard let page = GameScreen.shared.controllerPage(in: window),
            let favourite = descendants(page).compactMap({ $0 as? GameFavouriteButton }).first else {
        throw IntegrationFailure(message: "The collection bookmark is missing")
      }
      favourite.performClick(nil)
      try check(favourite.state == .off && !LevelCollections.isFavourite(examples[0], profileID: profile), "The favourite input did not remove its saved state")
      try capture("\(width)-unsaved")
      favourite.performClick(nil)
      try check(favourite.state == .on && LevelCollections.isFavourite(examples[0], profileID: profile), "The favourite input did not save its state")
      try capture("\(width)-saved")
      presentLevelCollection([], recent: false, profile: profile)
      try capture("\(width)-empty")
    }
    GameScreen.shared.dismissAll()
    // Launch from a real Classic reference and verify that the actual attempt records its visit.
    startBrowserLevel(examples[0].identity)
    for _ in 0..<500 where levelBrowserLaunchTask != nil { try await Task.sleep(nanoseconds: 10_000_000) }
    try check(LevelCollections.entry(attemptID: arcadeRunID)?.identity == examples[0].identity,
      "Classic did not record its actual launch")
    let l2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), selection: .init(tribe: 0, level: 0), recordsCampaignProgress: false)
    try l2.testCollectionVisitAndRetry(); l2.stop(); l2.close()
    let l3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try l3.testCollectionVisitAndRetry(); l3.stop(); l3.close()
    let resultRun = ArcadeRun(id: arcadeRunID, profileID: profile, level: arcadeLevel!,
      saved: 0, didWin: false, skills: [:], seconds: 120)
    let report = ArcadeStore.shared.previewReport(for: resultRun)!
    ArcadeStore.shared.toggleSessionProfile(guest.id)
    _ = ArcadeStore.shared.passSessionTurn(after: profile)
    ArcadeWindow.shared.showResult(report, owner: window, retry: {}, next: {}, replay: { _ in })
    let result = ArcadeWindow.shared.arcadeView
    result.finishCelebration()
    let bitmap = result.bitmapImageRepForCachingDisplay(in: result.bounds)!
    result.cacheDisplay(in: result.bounds, to: bitmap)
    let resultControls = result.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let details = resultControls.first(where: {
      $0.accessibilityRole() == .button && $0.accessibilityLabel() == L10n.text("Details")
    }), details.accessibilityPerformPress(), result.mode == .resultReview else {
      throw IntegrationFailure(message: "The result did not open Details")
    }
    result.cacheDisplay(in: result.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("result-saved.png"))
    let detailControls = result.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    guard let bookmark = detailControls.first(where: { $0.accessibilityLabel() == L10n.text("Remove favourite") }) else {
      throw IntegrationFailure(message: "Result Details omitted its saved bookmark")
    }
    try check(bookmark.accessibilityPerformPress() && !LevelCollections.isFavourite(examples[0], profileID: profile)
      && guestStore.favourites.isEmpty, "A result bookmark changed the queued player's collection")
    result.cacheDisplay(in: result.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("result-unsaved.png"))
    ArcadeStore.shared.endHotSeat(); ArcadeStore.shared.selectProfile(profile)
    GameScreen.shared.dismissAll()
    // Missing and changed content stays visible and cannot launch through a shortcut.
    let missing = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "missing", levelID: "missing"),
      catalogueRevision: Self.levelCatalogueRevision, sourceRevision: "missing", packNameSnapshot: "Missing pack",
      levelNameSnapshot: "Missing level", levelNumberSnapshot: 1)
    let changed = try LevelPlaylistEntry(identity: examples[3].identity, catalogueRevision: Self.levelCatalogueRevision,
      sourceRevision: "changed", packNameSnapshot: examples[3].packNameSnapshot, levelNameSnapshot: examples[3].levelNameSnapshot,
      levelNumberSnapshot: 1)
    try check(!playlistResolution(for: missing).canStart && !playlistResolution(for: changed).canStart,
      "Collections admitted missing or changed content")
    presentLevelCollection([missing, changed], recent: true, profile: profile)
    try capture("unavailable")
    if let locked = levelCatalogue.packs.flatMap(\.levels).first(where: { $0.availability == .locked }) {
      let entry = try collectionEntry(for: locked.identity)
      try check(!playlistResolution(for: entry).canStart, "A collection shortcut unlocked its level")
      presentLevelCollection([entry], recent: false, profile: profile)
      try capture("locked")
    }
    GameScreen.shared.dismissAll()
    returnToLibrary()
    showHomePlay(false)
    renderScreen()
    print("PASS four-engine collection identities, personal storage, recent order/limit, stale-writer protection, backup recovery, scaled renders and input targets")

    preparedLevelBrowserDiscovery = discovery
    func pressHomeButton(_ title: String) throws {
      window.contentView?.layoutSubtreeIfNeeded()
      if let bitmap = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds) {
        playfield.cacheDisplay(in: playfield.bounds, to: bitmap)
      }
      let controls = playfield.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
      let button = controls.first {
        $0.accessibilityRole() == .button && $0.accessibilityLabel()?.caseInsensitiveCompare(title) == .orderedSame
      }
      try check(button?.accessibilityPerformPress() == true, "The library could not open \(title)")
    }
    try pressHomeButton(L10n.text("Play"))
    try pressHomeButton(L10n.text("Collections"))
    guard let hub = GameScreen.shared.controllerPage(in: window),
          let playlists = descendants(hub).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Playlists" }) else {
      throw IntegrationFailure(message: "Collections did not expose Playlists")
    }
    if let issue = CreatorSpotlight.published().last {
      guard let spotlight = descendants(hub).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Creator Spotlight" }) else {
        throw IntegrationFailure(message: "Collections did not expose Creator Spotlight")
      }
      spotlight.performClick(nil)
      guard let archive = GameScreen.shared.controllerPage(in: window), archive !== hub,
            let issueButton = descendants(archive).compactMap({ $0 as? NSButton }).first(where: { $0.title == issue.title }) else {
        throw IntegrationFailure(message: "Creator Spotlight did not open its archive")
      }
      try capture("creator-spotlight-archive")
      issueButton.performClick(nil)
      for _ in 0..<1_500 where GameScreen.shared.controllerPage(in: window) === archive {
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      guard let issuePage = GameScreen.shared.controllerPage(in: window), issuePage !== archive,
            let carousel = descendants(issuePage).compactMap({ $0 as? LevelCoverFlowView }).first,
            let play = descendants(issuePage).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Play" }) else {
        throw IntegrationFailure(message: "The spotlight did not open a playable collection. Installed: \(issue.levels.map { levelBrowserFanPacks[$0.identity.packID] != nil }). Resolved: \(issue.levels.map { playlistSourceRevision(for: $0.identity) == $0.sourceRevision }).")
      }
      for (index, level) in issue.levels.enumerated() {
        carousel.selectItem(at: index)
        let source = levelCatalogue.resolve(level.identity)?.packName
        try check(carousel.selectedIndex == index && play.isEnabled
          && source.map { carousel.selectedItem?.subtitle.contains($0) == true } == true,
          "A spotlight level lost its original pack credit or its Play target")
      }
      try capture("creator-spotlight-level")
      GameScreen.shared.dismiss(issuePage)
      GameScreen.shared.dismiss(archive)
    }
    playlists.performClick(nil)
    for _ in 0..<500 where playlistLibraryPage == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    guard let library = playlistLibraryPage,
          let carousel = descendants(library).compactMap({ $0 as? LevelCoverFlowView }).first,
          let route = StarterPlaylistCatalogue.routes.first(where: { $0.key == "first-shift" }),
          let holiday = StarterPlaylistCatalogue.routes.first(where: { $0.key == "holiday-fun" }) else {
      throw IntegrationFailure(message: "Playlists did not show the starter routes")
    }
    try check(carousel.selectedItem?.title == route.title, "A fresh playlist library did not lead with a tiny journey")
    try capture("starter-playlists")
    while carousel.selectedItem?.title != holiday.title, carousel.moveSelection(1) {}
    try check(carousel.selectedItem?.title == holiday.title && carousel.selectedItem?.isAvailable == true,
      "The holiday collection was missing or unavailable with all four releases installed")
    carousel.startSelectedItem()
    try capture("holiday-fun")
    guard let holidayPage = GameScreen.shared.controllerPage(in: window), holidayPage !== library,
          let holidayLevels = descendants(holidayPage).compactMap({ $0 as? LevelCoverFlowView }).first else {
      throw IntegrationFailure(message: "Holiday Fun did not open its level list")
    }
    holidayLevels.selectItem(at: 39)
    try check(holidayLevels.selectedIndex == 39, "Holiday Fun did not contain all 40 levels")
    GameScreen.shared.dismiss(holidayPage)
    carousel.selectItem(at: 0)
    carousel.startSelectedItem()
    try capture("tiny-journey")
    let playlistStorage = try playlistStore()
    try check(playlistStorage.playlist(id: route.id) == nil, "Browsing a starter route wrote a personal playlist")
    guard let journeyPage = GameScreen.shared.controllerPage(in: window), journeyPage !== library,
          let play = descendants(journeyPage).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Play" }) else {
      throw IntegrationFailure(message: "The tiny journey did not expose Play")
    }
    try check(play.isEnabled, "The tiny journey was disabled for a fresh player")
    play.performClick(nil)
    for _ in 0..<500 where sequencePlayingIdentity == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    let reopened = try LevelPlaylistStore(file: playlistStorage.file)
    try check(reopened.activeRun?.source == .playlist(route.id) && reopened.activeRun?.pool.id == route.poolID
      && reopened.activeRun?.entries.map(\.identity) == route.identities
      && sequencePlayingIdentity == route.identities.first, "The tiny journey failed to launch or reopen its original queue")
    try reopened.setActiveRun(nil)
    playlistStoreCache = (ArcadeStore.shared.records.activeProfileID, reopened)
    returnToLibrary()
    print("PASS starter library, holiday collection, tiny journey launch and saved queue reopen")
  }
}

let testApp = NSApplication.shared
guard let testDomain = Bundle.main.bundleIdentifier,
  testDomain.hasPrefix("academy.glasscode.lemmings.integration-tests") else { exit(2) }
UserDefaults.standard.removePersistentDomain(forName: testDomain)
// AppKit logs an Objective-C exception from an event and keeps running, so a
// check that raises one never finishes. Stop the run instead.
UserDefaults.standard.set(true, forKey: "NSApplicationCrashOnExceptions")
testApp.setActivationPolicy(.accessory)
Task { @MainActor in
  do {
    let subject = AppDelegate()
    subject.prepareArcadeTests()
    // Match normal startup: use the packaged index before opening the home screen.
    FanLevelLibrary.Progress.seedBundledCounts()
    #if !FRAME_PERFORMANCE_TESTS
    #if !PLAYFIELD_TESTS && !EXTRA_SKILL_TESTS && !FOUNDATION_TESTS && !EARNED_REWARD_TESTS && !LEVEL_SKIP_TESTS && !SOLUTION_SWITCH_TESTS && !QUICK_CONTROLS_TESTS && !TYPOGRAPHY_TESTS && !HOME_BACKDROP_TESTS && !FIRST_PROFILE_TESTS && !NUKE_TESTS && !MAC_FIDELITY_TESTS && !EXIT_PROGRESS_TESTS && !UPDATE_TESTS && !COLLECTION_TESTS && !RELEASE_NOTES_TESTS && !SOLUTION_AUDIO_TESTS && !AUDIO_JOY_TESTS && !PACK_NAVIGATION_TESTS && !CONSOLIDATION_TESTS && !PROFILE_SESSION_TESTS && !SELECTION_HDR_TESTS && !CURSOR_INPUT_TESTS && !RELEASE_UI_TESTS && !LOADING_LATENCY_TESTS && !TRANSPORT_TESTS && !DIALOG_TESTS && !L3_STORY_TESTS && !NEO_RECOVERY_TESTS && !NEO_PACK_TESTS && !LEARNING_TESTS && !RESULT_NAVIGATION_TESTS && !ACTION_REPLAY_TESTS && !CELEBRATION_TESTS && !MENU_RECORDS_TRACK_TESTS && !SEQUENCE_RECOVERY_TESTS && !HINT_TESTS && !JOURNEY_PROGRESS_TESTS && !FAN_LIBRARY_TESTS && !MENU_TESTS
    try subject.testFailureMoodDecision()
    try subject.testSteppedCompletion()
    try subject.testFirstLaunchEffects()
    try subject.testHomeSettingsButton()
    try subject.testHomeContentFamilyFiltering()
    #if !CONTENT_BROWSER_TESTS
    try await subject.testAccessibleMenusAndHelp()
    try testPointerAssignment()
    #endif
    #endif
    #endif
    #if PLAYFIELD_TESTS
    runPlayfieldDrawingChecks()
    #elseif FOUNDATION_TESTS
    #if !FOUNDATION_REVIEW_TESTS
    try subject.testSteppedCompletion()
    try subject.testFirstLaunchEffects()
    try subject.testHomeSettingsButton()
    try subject.testPrecisionZoomWallet()
    try testLevelSkipBadges()
    try testPerkEarningStars()
    try await testEarnedRewardPresentation()
    try await subject.testLearningLevelSkips()
    try await subject.testLevelHints()
    #endif
    try await subject.testShortGames()
    #if FOUNDATION_REVIEW_TESTS
    let chronicles = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(),
        selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try chronicles.testPressedSkillArtwork()
    chronicles.window?.orderOut(nil)
    print("PASS Chronicles paused skill input and rendered feedback")
    #endif
    #if !SHORT_GAMES_TESTS
    try await subject.testAboutAndCountRecovery()
    #endif
    #if !FOUNDATION_REVIEW_TESTS
    print("Anniversary foundation input, hints, results, sequences and heritage integration tests passed.")
    #endif
    #elseif EXTRA_SKILL_TESTS
    try testExtraSkillChooserAndKeyboard()
    try testExtraSkillNativeReceipts()
    try subject.testNativeExtraSkillGrants()
    try testLevelSkipBadges()
    print("Extra-skill reward, chooser, receipt and fading control integration tests passed.")
    #elseif TYPOGRAPHY_TESTS
    try testLemmingsTypography()
    try subject.testGameplayQuickControls()
    try testExtraSkillChooserAndKeyboard()
    print("Lemmings typography and gameplay controls integration tests passed.")
    #elseif QUICK_CONTROLS_TESTS
    try subject.testGameplayQuickControls()
    try testExtraSkillChooserAndKeyboard()
    print("Gameplay quick controls integration tests passed.")
    #elseif HOME_BACKDROP_TESTS
    try await subject.testHomeBackdrop()
    #elseif FIRST_PROFILE_TESTS
    try subject.testFirstProfileLaunch()
    #elseif MAC_FIDELITY_TESTS
    try await subject.testMacintoshFidelity()
    print("Macintosh fidelity integration tests passed.")
    #elseif MENU_RECORDS_TRACK_TESTS
    try testRecordNavigationAndTrackNotice()
    print("Records and track-notice integration tests passed.")
    #elseif CELEBRATION_TESTS
    try await subject.testLearningJourneySessionsStart()
    try await subject.testExitAndImmediateProgress()
    try testPrecisionRewardResults()
    try testRecordNavigationAndTrackNotice()
    print("Celebration music, golden glow and result-input integration tests passed.")
    #elseif EXIT_PROGRESS_TESTS
    try await subject.testExitAndImmediateProgress()
    try subject.testEscapeToMainMenu()
    try subject.testHotSeatResumeRoster()
    print("Exit and immediate-progress integration tests passed.")
    #elseif UPDATE_TESTS
    try await testUpdateRequests()
    try subject.testHomeUpdateFeedback()
    try subject.testHomeSettingsButton()
    print("Update integration tests passed.")
    #elseif COLLECTION_TESTS
    try await subject.testLevelCollections()
    try subject.testScrollableReleaseNotes()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try await subject.testHotSeatJourneyRetry()
    try await subject.testPlaylistSessions()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testNeoRunRecovery()
    print("Collections integration tests passed.")
    #elseif ABOUT_TESTS
    try subject.testScrollableReleaseNotes()
    try await subject.testAboutAndCountRecovery()
    #elseif RELEASE_NOTES_TESTS
    try await subject.testSequelReleaseStatus()
    try subject.testScrollableReleaseNotes()
    try await subject.testAboutAndCountRecovery()
    #elseif RELEASE_REMAINING_TESTS
    try await subject.testRetainedSolutionSwitching()
    try await subject.testSequenceCheckpointResume()
    print("Remaining release integration tests passed.")
    #elseif SOLUTION_SWITCH_TESTS
    try await subject.testRetainedSolutionSwitching()
    try subject.testSolutionReplaySounds()
    #elseif SOLUTION_AUDIO_TESTS
    try subject.testSolutionReplaySounds()
    #elseif AUDIO_JOY_TESTS
    try subject.testSteppedCompletion()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try subject.testSolutionReplaySounds()
    print("Audio joy integration tests passed.")
    #elseif PACK_NAVIGATION_TESTS
    try subject.testSoloHotSeatRoundTrips()
    try subject.testNeoRunRecovery()
    try await subject.testPlaylistSessions()
    try await subject.testJourneyCompletionLoadsUnopenedFanPack()
    try await subject.testLearningJourneyEntriesResolve()
    try await subject.testFanPackContinuation()
    try await subject.testNeoLemmixPackBrowser()
    try subject.testEscapeToMainMenu()
    print("Pack navigation integration tests passed.")
    #elseif CONSOLIDATION_TESTS
    try subject.testSoloHotSeatRoundTrips()
    try subject.testReportedRecovery()
    try subject.testProfileSessionActions()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testNeoRunRecovery()
    try await subject.testPlaylistSessions()
    try subject.testSequenceNavigationGuards()
    try await subject.testJourneyCompletionLoadsUnopenedFanPack()
    try await subject.testLearningJourneyEntriesResolve()
    try await subject.testLearningJourneySessionsStart()
    try subject.testJourneyLoadingFeedback()
    try await subject.testLevelHints()
    try testL3OpeningStory()
    try subject.testSuperSpeedPresentation()
    if ProcessInfo.processInfo.environment["LEMMINGS_RELEASE_CANDIDATE"] == "1" {
      try subject.testScrollableReleaseNotes()
      try subject.testSolutionReplaySounds()
      try await subject.testFanPackContinuation()
      try await subject.testNeoLemmixPackBrowser()
      try subject.testEscapeToMainMenu()
    }
    print("1.8.x consolidation integration tests passed.")
    #elseif ACTION_REPLAY_TESTS
    try await subject.testLeaderboardActions()
    #elseif RESULT_NAVIGATION_TESTS
    try await subject.testResultNavigation()
    #elseif PROFILE_SESSION_TESTS
    try subject.testSoloHotSeatRoundTrips()
    try subject.testReportedRecovery()
    try subject.testProfileSessionActions()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testNeoRunRecovery()
    try await subject.testPlaylistSessions()
    try subject.testSequenceNavigationGuards()
    #elseif SELECTION_HDR_TESTS
    try await subject.testSelectionRendering()
    print("Selection integration tests passed.")
    #elseif NEO_RECOVERY_TESTS
    try subject.testNeoRunRecovery()
    print("NeoLemmix recovery integration tests passed.")
    #elseif EARNED_REWARD_TESTS
    try testPerkEarningStars()
    try await testEarnedRewardPresentation()
    try await subject.testResultNavigation()
    try await subject.testLevelSkipResult()
    try await subject.testLearningLevelSkips()
    print("Earned reward presentation and result navigation integration tests passed.")
    #elseif LEVEL_SKIP_TESTS
    try await subject.testPauseLevelSkips()
    try testPrecisionRewardResults()
    try testLevelSkipBadges()
    try await subject.testLevelSkipResult()
    try await subject.testLearningLevelSkips()
    print("Level Skip result and Learning journey integration tests passed.")
    #elseif JOURNEY_PROGRESS_TESTS
    try subject.testPrecisionZoomWallet()
    try testExtraSkillChooserAndKeyboard()
    try testExtraSkillNativeReceipts()
    try subject.testNativeExtraSkillGrants()
    try subject.testHomeJourneyProgressCounts()
    #elseif LEARNING_TESTS
    try await subject.testJourneyCompletionLoadsUnopenedFanPack()
    try await subject.testLearningJourneyEntriesResolve()
    try await subject.testLearningJourneySessionsStart()
    try await subject.testSequenceCheckpointResume()
    print("Learning journey integration tests passed.")
    #elseif NEO_PACK_TESTS
    try subject.testBundledNeoLemmixPacks()
    try await subject.testNeoLemmixPackBrowser()
    print("NeoLemmix pack integration tests passed.")
    #elseif JOURNEY_RESUME_TESTS
    try subject.testArchivedJourneyHomeResume()
    print("Archived journey Home integration tests passed.")
    #elseif SEQUENCE_RECOVERY_TESTS
    try await subject.testSequenceCheckpointResume()
    print("Sequence checkpoint integration tests passed.")
    #elseif SESSION_TESTS
    try await subject.testPlaylistSessions()
    try subject.testSequenceNavigationGuards()
    try subject.testHotSeatBoundaries()
    print("Session integration tests passed.")
    #elseif DIALOG_TESTS
    try subject.testDialogNavigation()
    try subject.testHomeSettingsButton()
    try await subject.testAccessibleMenusAndHelp()
    try await subject.testLevelHints()
    try await subject.testHintsFromControlsHelp()
    try subject.testTimelineToolbar()
    #elseif L3_STORY_TESTS
    try testL3OpeningStory()
    print("Lemmings 3 opening story tests passed.")
    #elseif L3_RECOVERY_TESTS
    try testL3BundledRecovery()
    print("Lemmings 3 bundled recovery tests passed.")
    #elseif TRANSPORT_TESTS
    try subject.testTimelineToolbar()
    try subject.testPrecisionZoomWallet()
    #elseif LOADING_LATENCY_TESTS
    try await subject.testLoadingLatency()
    if ProcessInfo.processInfo.environment["PATCH241_UI"] == "1" {
      try subject.testSelectionSettings()
      try subject.testScrollableReleaseNotes()
    }
    #elseif PERFORMANCE_TESTS
    try await subject.testReleasePerformance()
    #elseif HOT_SEAT_TESTS
    try subject.testPageKeyboardContinuation()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try await subject.testHotSeatJourneyRetry()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testEscapeToMainMenu()
    print("Hot Seat boundary integration tests passed.")
    #elseif CONTROLLER_QOL_TESTS
    try await subject.testControllerQoL()
    try subject.testVariableSpeedInput()
    try await subject.testLevelHints()
    try subject.testControllerRemapping()
    try subject.testEarlyNukeEndsLevel()
    try subject.testNeoRunRecovery()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testEscapeToMainMenu()
    try subject.testPauseKeyRelease()
    try subject.testInterruptionPolicy()
    print("Controller QoL integration tests passed.")
    #elseif RELEASE_BLOCKER_TESTS
    try subject.testControllerRemapping()
    try subject.testNeoRunRecovery()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testEscapeToMainMenu()
    print("Release blocker integration tests passed.")
    #elseif HINT_TESTS
    if ProcessInfo.processInfo.environment["RESCUE_TARGET_ONLY"] == "1" {
      try await subject.testCompletionRescueTargets()
    } else {
    try await testGameTypography()
    try await subject.testLevelHints()
    try await subject.testHintsFromControlsHelp()
    print("Level hints integration tests passed.")
    }
    #elseif FAN_LIBRARY_TESTS
    try await subject.testFanLevelOrganisation()
    #elseif CONTENT_BROWSER_TESTS
    try await subject.testClassicRatingBrowser()
    try await subject.testNeoLemmixPackBrowser()
    try await subject.testLevelBrowserRouteIntegrity()
    try await subject.testPlaylistStartRevalidatesFanSources()
    try subject.testSequenceNavigationGuards()
    try subject.testClassicLevelPickerUnlockGate()
    try await testContentBrowser()
    print("Content browser integration tests passed.")
    #elseif NUKE_TESTS
    try subject.testEarlyNukeEndsLevel()
    try subject.testNeoNukeMusic()
    print("Nuke music integration tests passed.")
    #elseif MUSIC_TESTS
    try subject.testMusicTransitions()
    try subject.testHandoverMusicRouting()
    let musicL2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(),
      selection: .init(tribe: 0, level: 0), recordsCampaignProgress: false)
    try musicL2.testCollectionVisitAndRetry()
    try musicL2.testInitialMusicRouting(); musicL2.stop(); musicL2.close()
    let musicL3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(),
      selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try musicL3.testInitialMusicRouting(); musicL3.stop(); musicL3.close()
    try subject.testSavedAudioAndBanks()
    try subject.testGlobalMuteAndStop()
    try await subject.testMusicPauseModes()
    try subject.testHandoverPreviousLevel()
    try await subject.testHotSeatJourneyRetry()
    print("Music integration tests passed.")
    #elseif FRAME_PERFORMANCE_TESTS
    try subject.testVariableSpeedInput()
    try subject.testVariableSimulationClock()
    do {
      let native = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), selection: .init(tribe: 0, level: 0))
      defer { native.stop(); native.close() }
      try native.testCollectionVisitAndRetry()
    }
    do {
      let native = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), selection: .init(tribe: .classic, level: 0))
      defer { native.stop(); native.close() }
      try native.testCollectionVisitAndRetry()
    }
    let cancelledPack = FileManager.default.temporaryDirectory.appendingPathComponent("cancelled-count-\(UUID().uuidString).zip")
    FanLevelLibrary.Progress.measure([cancelledPack]) {}
    FanLevelLibrary.Progress.cancelMeasurement()
    try await Task.sleep(nanoseconds: 10_000_000)
    try check(!FanLevelLibrary.Progress.isComplete(for: [cancelledPack]),
      "A cancelled fan scan published a late count during gameplay")
    try await testContentBrowser(checksFullLayout: false)
    print("Frame clocks and browser worker lifecycle integration tests passed.")
    #elseif VARIABLE_SPEED_TESTS
    try subject.testVariableSpeedInput()
    do {
      let native = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
      defer { native.stop(); native.close() }
      try native.testRidiculousSpeed()
    }
    do {
      let native = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
      defer { native.stop(); native.close() }
      try native.testRidiculousSpeed()
    }
    try subject.testPrecisionZoomWallet()
    try subject.testVariableSimulationClock()
    try subject.testSuperSpeedPresentation()
    try subject.testMenuDisplayTransition()
    try await subject.testCRTInput()
    print("Variable speed integration tests passed.")
    #elseif MENU_TESTS
    try subject.testDestinationMenus()
    #elseif RELEASE_UI_TESTS
    try subject.testPauseKeyRelease()
    let pauseL2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
    try pauseL2.testPauseKeyboard()
    let pauseL3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
    try pauseL3.testPauseKeyboard()
    try subject.testPageKeyboardContinuation()
    try subject.testDialogNavigation()
    try subject.testGamePages()
    try subject.testEarlyNukeEndsLevel()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testNeoRunRecovery()
    try await subject.testJourneyCompletionLoadsUnopenedFanPack()
    try await subject.testLearningJourneyEntriesResolve()
    try await subject.testLearningJourneySessionsStart()
    try await subject.testPlaylistSessions()
    print("PASS release UI: cursor presets, backpacks, input, dialogs, welcome, nuke, recovery, journey and cross-game sessions")
    #elseif CURSOR_INPUT_TESTS
    try subject.testPauseKeyRelease()
    try await subject.testNeoPauseKeyboard()
    try subject.testNeoRunRecovery()
    let pauseL2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
    try pauseL2.testPauseKeyboard()
    let pauseL3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
    try pauseL3.testPauseKeyboard()
    print("Cursor input integration tests passed.")
    #elseif HD_EFFECTS_TESTS
    try subject.testSuperSpeedPresentation()
    print("HD effects integration tests passed.")
    #else
    try subject.testMusicTransitions()
    try subject.testSavedAudioAndBanks()
    try subject.testGlobalMuteAndStop()
    try subject.testMenuDisplayTransition()
    try await subject.testCRTInput()
    try await subject.testInterruptedFade()
    try await subject.testVinylRetry()
    try await subject.testElapsedTimeAndAudioRecovery()
    try await testGameTypography()
    try subject.testGamePages()
    try await subject.testRestartSelection()
    try await subject.testLevelSkipResult()
    try subject.testBundledRescueTarget()
    try subject.testPortArtworkSwitching()
    try subject.testSuperSpeedPresentation()
    try await subject.testControllerQoL()
    try subject.testVariableSpeedInput()
    try subject.testVariableSimulationClock()
    try await subject.testLevelHints()
    try await subject.testHintsFromControlsHelp()
    try subject.testControllerRemapping()
    try subject.testNeoRunRecovery()
    try subject.testRunRecovery()
    try subject.testFanRunRecovery()
    try subject.testEscapeToMainMenu()
    try subject.testPauseKeyRelease()
    try subject.testEarlyNukeEndsLevel()
    try subject.testInterruptionPolicy()
    try subject.testHotSeatBoundaries()
    try subject.testHandoverPreviousLevel()
    try await subject.testHotSeatJourneyRetry()
    try subject.testSeasonalMusic()
    try await subject.testLevelBrowserRouteIntegrity()
    try await subject.testPlaylistStartRevalidatesFanSources()
    try subject.testSequenceNavigationGuards()
    try subject.testClassicLevelPickerUnlockGate()
    try await testContentBrowser()
    try await subject.testJourneyCompletionLoadsUnopenedFanPack()
    try await subject.testLearningJourneyEntriesResolve()
    try await subject.testLearningJourneySessionsStart()
    try await subject.testPlaylistSessions()
    try subject.testScrollableReleaseNotes()
    try await subject.testRetainedSolutionSwitching()
    print("App integration tests passed.")
    #endif
    exit(0)
  } catch {
    print("FAIL \(error)")
    exit(1)
  }
}
testApp.run()


extension AppDelegate {
  fileprivate func testPageKeyboardContinuation() throws {
    for code: UInt16 in [36, 76, 49] {
      var activations = 0
      let page = GameMenuPage(title: "UVA's turn", subtitle: "PASS THE CONTROLS")
      page.controllerBackButton.isHidden = true
      page.setDetail("The game will wait. Give the controls to UVA, then choose Ready.")
      page.addPrimaryAction("Ready, UVA") { activations += 1 }
      GameScreen.shared.present(page, owner: window)
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: code == 49 ? " " : "\r", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
      try check(GameScreen.shared.handleDialogKey(event) && activations == 1,
        "Handover key did not activate Ready exactly once")
      let repeated = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: " ", charactersIgnoringModifiers: " ", isARepeat: true, keyCode: code)!
      _ = GameScreen.shared.handleDialogKey(repeated)
      try check(activations == 1, "Held handover key repeated Ready")
      page.layoutSubtreeIfNeeded()
      if code == 49, let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds) {
        page.cacheDisplay(in: page.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/keyboard-handover.png"))
      }
      GameScreen.shared.dismiss(page)
    }
    print("PASS Enter, keypad Enter and Space activate Ready once; held keys do not repeat")
  }
}

@MainActor private func testTimelinePanelControls() throws {
  let controls = TimelinePanelControls()
  controls.frame = CGRect(x: 4, y: 4, width: 252, height: 30)
  var performed: [TimelinePanelControls.Action] = []
  controls.perform = { performed.append($0) }
  controls.enabled = { $0 == .forward }
  for action in TimelinePanelControls.Action.allCases {
    let box = controls.rect(for: action)
    try check(controls.click(at: CGPoint(x: box.midX, y: box.midY)), "Timeline target leaked its click")
  }
  try check(performed == [.forward], "Disabled timeline controls activated")
  let first = controls.rect(for: .rewind)
  try check(controls.click(at: CGPoint(x: first.maxX + 1, y: first.midY)), "Timeline gap leaked input")
  try check(performed.count == 1, "Timeline gap activated a neighbour")
  let directory = URL(fileURLWithPath: ".build/transport")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  for enabled in [false, true] {
    controls.enabled = { _ in enabled }
    let image = NSImage(size: CGSize(width: 260, height: 38))
    image.lockFocusFlipped(true); controls.draw(); image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(enabled ? "enabled.png" : "disabled.png"))
  }
  print("PASS timeline controls: active, unavailable, hit regions and gap capture")
}

@MainActor func validateTimelineCanvas(_ canvas: NSView, timeline: TimelinePanelControls, name: String,
                                      tick: () -> Int, paused: () -> Bool) throws {
  canvas.setFrameSize(CGSize(width: 1050, height: 680))
  canvas.layoutSubtreeIfNeeded()
  func capture(_ suffix: String) throws {
    let image = NSImage(size: canvas.bounds.size)
    image.lockFocusFlipped(true); canvas.draw(canvas.bounds); image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    print("CAPTURE \(name)\(suffix): \(canvas.bounds), timeline \(timeline.frame)")
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/transport/" + name + suffix + ".png"))
  }
  try capture("-start")
  try check(!timeline.enabled(.backward), "Fresh level enabled rewind")
  func click(_ action: TimelinePanelControls.Action) {
    let box = timeline.rect(for: action)
    let point = canvas.convert(CGPoint(x: box.midX, y: box.midY), to: nil)
    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
      windowNumber: canvas.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    canvas.mouseDown(with: event)
  }
  click(.forward)
  try check(tick() == 1 && paused(), "Forward toolbar button failed to step and pause " + name)
  click(.backward)
  try check(tick() == 0 && paused(), "Backward toolbar button failed to restore " + name)
  click(.forward)
  try check(tick() == 1 && paused(), "Forward toolbar button failed to restore history " + name)
  try capture("-paused")
  click(.rewind)
  try check(tick() == 0 && paused(), "Rewind toolbar button failed " + name)
  print("PASS " + name + " toolbar input and paused history")
}

extension AppDelegate {
  fileprivate func testTimelineToolbar() throws {
    try testTimelinePanelControls()
    buildInterface()
    settings.music = .silent
    loadContent()
    guard let gameIndex = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "Missing Classic resources")
    }
    gamePicker.selectItem(at: gameIndex); selectDataSet(); loadLevel(at: 0)
    phase = .playing; panel.isMenuMode = false
    installKeyboardShortcuts()
    if let keyboard = gameplayKeyboard {
      // The older Classic monitor runs before the shared camera handler.
      for repeated in [false, true] {
        let home = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: window.windowNumber, context: nil, characters: "h", charactersIgnoringModifiers: "h",
          isARepeat: repeated, keyCode: 4)!
        try check(handleClassicKeyboardEvent(home) != nil && !GameScreen.shared.isPresented,
          "Classic monitor stole H for hints before camera routing")
      }
      try validateCameraKeyboard(keyboard, name: "classic")
      keyboard.bind(to: window)
    }
    for tube in [false, true] {
      panel.isCRTSource = tube
      panel.frame = CGRect(x: 0, y: 0, width: tube ? 640 : 1050, height: tube ? 80 : panel.intrinsicHeight)
      panel.isMenuMode = false
      let image = NSImage(size: panel.bounds.size)
      image.lockFocusFlipped(true); panel.draw(panel.bounds); image.unlockFocus()
      let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
      try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/transport/classic-" + (tube ? "crt" : "flat") + ".png"))
      for action in TimelinePanelControls.Action.allCases {
        try check(panel.bounds.contains(panel.timeline.rect(for: action)), "Classic timeline was clipped: \(panel.timeline.frame) in \(panel.bounds)")
      }
      let before = session!.currentTick
      let forward = panel.timeline.rect(for: .forward)
      panel.handlePointerDown(at: CGPoint(x: forward.midX, y: forward.midY)); panel.handlePointerUp()
      try check(session!.currentTick == before + 1 && isPaused, "Classic forward button failed")
      let backward = panel.timeline.rect(for: .backward)
      panel.handlePointerDown(at: CGPoint(x: backward.midX, y: backward.midY)); panel.handlePointerUp()
      try check(session!.currentTick == before && isPaused, "Classic backward button failed")
    }
    let host = SpeedTestWindow(contentRect: window.frame, styleMask: [], backing: .buffered, defer: false)
    let keyboard = GameplayKeyboard(window: host)
    keyboard.active = { true }
    var hints = 0; keyboard.hints = { hints += 1 }
    for modern in [false, true] {
      keyboard.modern = { modern }
      for repeated in [false, true] {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: host.windowNumber, context: nil, characters: "/", charactersIgnoringModifiers: "/",
          isARepeat: repeated, keyCode: 44)!
        try check(keyboard.handle(event) == nil, "Slash leaked into skill selection")
      }
    }
    try check(hints == 2, "Slash repeated or failed in a control mode")
    try check(SkillShortcuts(names: ["Hopper", "Hiker"]).index(for: "h", current: 0) == nil, "Skills claimed H")
    let l2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), recordsCampaignProgress: false)
    try l2.testTimelinePanel(); l2.window?.orderOut(nil)
    let l3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), recordsCampaignProgress: false)
    try l3.testTimelinePanel(); l3.window?.orderOut(nil)
    print("PASS Slash hints and Classic flat/CRT timeline toolbar")
  }
}

@MainActor private func testL3BundledRecovery() throws {
  let root = try BundledGameResources.lemmings3()
  let fresh = try Lemmings3PlayWindow(root: root,
    selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: true)
  var freshClosed = false
  defer { if !freshClosed { fresh.stop(); fresh.close() } }
  fresh.testRecoveryAdvance(ticks: 120)
  try check(fresh.testRecoveryAssignBlocker(to: 0), "L3 recovery fixture did not accept the blocker")
  fresh.testRecoveryAdvance(ticks: 30)
  let before = fresh.testRecoverySnapshot
  try check(before.game.tick == 150 && !before.game.isComplete && before.inputs == 1,
    "L3 recovery fixture did not reach the expected live attempt")
  fresh.saveCheckpoint(immediately: true)
  fresh.stop(); fresh.close(); freshClosed = true

  let store = RunRecoveryStore()
  guard let checkpoint = try store.latest(profileID: ArcadeStore.shared.playingProfileID,
    hotSeatID: ArcadeStore.shared.hotSeatID) else {
    throw IntegrationFailure(message: "Bundled L3 run did not save a disk checkpoint")
  }
  let stateHash = L3RunRecovery.stateHash(before.game)
  try check(checkpoint.dataSetID == "lemmings3" && checkpoint.engine == RunRecovery.bundledEngine
    && !checkpoint.engine.isEmpty && checkpoint.sourcePath == root.path
    && checkpoint.runID == before.runID && checkpoint.tick == 150
    && checkpoint.stateHash == stateHash && checkpoint.selectedSkill == 1
    && checkpoint.l3?.inputs.count == 1,
    "Bundled L3 checkpoint lost its source, input, selected action or run identity")
  let checkpointURL = store.directory.appendingPathComponent(checkpoint.runID.uuidString + ".json")
  let originalBytes = try Data(contentsOf: checkpointURL)
  let encoded = try JSONEncoder().encode(checkpoint)
  func changed(_ field: String, to value: String) throws -> RunRecovery {
    var object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    object[field] = value
    return try JSONDecoder().decode(RunRecovery.self, from: JSONSerialization.data(withJSONObject: object))
  }
  do {
    _ = try Lemmings3PlayWindow(root: root, recovery: changed("levelFingerprint", to: "different-level"))
    throw IntegrationFailure(message: "L3 recovery accepted different level data")
  } catch RunRecoveryError.differentGame {}
  do {
    _ = try Lemmings3PlayWindow(root: root, recovery: changed("stateHash", to: "different-state"))
    throw IntegrationFailure(message: "L3 recovery accepted a different replay state")
  } catch RunRecoveryError.invalid {}
  try check(try Data(contentsOf: checkpointURL) == originalBytes,
    "Rejected L3 recovery changed the saved checkpoint bytes")

  var expected = before.game
  for _ in 0..<40 { expected.step() }
  let restored = try Lemmings3PlayWindow(root: root, recovery: checkpoint,
    recordsCampaignProgress: true)
  defer { restored.stop(); restored.close() }
  let resumed = restored.testRecoverySnapshot
  try check(resumed.paused && resumed.runID == before.runID && resumed.inputs == 1
    && resumed.selected == 1 && resumed.game.tick == 150
    && L3RunRecovery.stateHash(resumed.game) == stateHash,
    "Bundled L3 recovery did not restore the exact paused attempt")
  restored.testRecoveryAdvance(ticks: 40)
  let continued = restored.testRecoverySnapshot
  try check(continued.game.tick == 190
    && L3RunRecovery.stateHash(continued.game) == L3RunRecovery.stateHash(expected),
    "Bundled L3 run diverged after recovery")
  restored.saveCheckpoint(immediately: true)
  let continuedCheckpoint = try store.latest(profileID: ArcadeStore.shared.playingProfileID,
    hotSeatID: ArcadeStore.shared.hotSeatID)
  try check(continuedCheckpoint?.runID == before.runID && continuedCheckpoint?.tick == 190
    && continuedCheckpoint?.stateHash == L3RunRecovery.stateHash(expected),
    "Continued L3 run did not retain its checkpoint identity")
  print("PASS bundled L3 disk checkpoint, source guard, paused input replay and 40-tick continuation")
}

@MainActor private final class OriginalMovieAudioProbe: OriginalMovieAudio {
  var playCount = 0
  var pauseCount = 0
  var stopCount = 0
  func play() -> Bool { playCount += 1; return true }
  func pause() { pauseCount += 1 }
  func stop() { stopCount += 1 }
}

@MainActor private func testL3OpeningStory() throws {
  func shouldOpen(_ restoring: Bool, _ selectedLevel: Bool, _ records: Bool, _ hotSeat: Bool) -> Bool {
    Lemmings3StoryFlow(restoring: restoring, selectedLevel: selectedLevel,
      recordsCampaignProgress: records, hotSeat: hotSeat).playsOpeningIntroduction
  }
  try check(shouldOpen(false, false, true, false), "Fresh L3 title entry skipped the introduction")
  try check(!shouldOpen(true, false, true, false), "Recovered L3 run restarted the introduction")
  try check(!shouldOpen(false, true, true, false), "Selected L3 level started the introduction")
  try check(!shouldOpen(false, false, false, false), "L3 playlist started the introduction")
  try check(!shouldOpen(false, false, true, true), "L3 Hot Seat started the introduction")

  func shouldEnd(_ level: Int, _ survivors: Int, _ wasTribeCompleted: Bool,
                 _ wasCampaignCompleted: Bool, _ isCampaignCompleted: Bool) -> Bool {
    Lemmings3StoryFlow.playsEnding(afterLevel: level, finalLevel: 29, survivors: survivors,
      wasTribeCompleted: wasTribeCompleted, wasCampaignCompleted: wasCampaignCompleted,
      isCampaignCompleted: isCampaignCompleted)
  }
  try check(shouldEnd(29, 50, false, false, true), "Last eligible L3 tribe did not start the ending")
  try check(!shouldEnd(29, 50, true, false, true), "Repeated eligible L3 finale restarted the ending")
  try check(!shouldEnd(29, 49, false, false, true), "L3 ending accepted fewer than 50 survivors")
  try check(!shouldEnd(28, 50, false, false, true), "Earlier L3 level replay restarted the ending")
  try check(!shouldEnd(29, 50, true, true, true), "L3 finale replay restarted the ending")
  try check(!shouldEnd(29, 50, false, false, false), "L3 ending started before all tribes qualified")

  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720),
    styleMask: [], backing: .buffered, defer: false)
  host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1120, height: 720))
  let priorWindow = GameScreen.shared.gameWindow
  defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = priorWindow }
  let source = try BundledGameResources.lemmings3()
  let url = source.appendingPathComponent("MOVIE/INTRO.FLI")
  let audio = OriginalMovieAudioProbe()
  let opening = try OriginalMoviePlayer(url: url, soundtrack: audio, returnsToGameWhenFinished: true)
  var handovers = 0
  opening.onClose = { handovers += 1 }
  try check(opening.present(owner: host), "L3 introduction did not open")
  opening.layoutSubtreeIfNeeded()
  let controls = opening.subviews.compactMap { $0 as? NSButton }
  try check(controls.count == 2 && controls.contains { $0.title == "Skip" },
    "Automatic introduction did not offer Skip")
  try check(controls.allSatisfy { opening.hitTest(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) === $0 },
    "L3 introduction controls lost their input targets")
  let bitmap = opening.bitmapImageRepForCachingDisplay(in: opening.bounds)!
  opening.cacheDisplay(in: opening.bounds, to: bitmap)
  let output = URL(fileURLWithPath: ".build/l3-story")
  try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
  try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("opening.png"))
  for _ in 0..<600 where GameScreen.shared.isPresented { opening.advance(seconds: 0.25) }
  try check(opening.finished && handovers == 1 && !GameScreen.shared.isPresented,
    "Completed L3 introduction did not hand over to the game")
  try check(audio.playCount == 1 && audio.stopCount > 0, "L3 introduction audio did not stop at the handover")

  let skipAudio = OriginalMovieAudioProbe()
  let skipped = try OriginalMoviePlayer(url: url, soundtrack: skipAudio, returnsToGameWhenFinished: true)
  var skips = 0
  skipped.onClose = { skips += 1 }
  try check(skipped.present(owner: host), "Skippable L3 introduction did not open")
  let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
    windowNumber: host.windowNumber, context: nil, characters: "\u{1b}",
    charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
  try check(GameScreen.shared.handleDialogKey(escape), "Escape did not skip the L3 introduction")
  try check(skips == 1 && !GameScreen.shared.isPresented && skipAudio.stopCount > 0,
    "Skipped L3 introduction did not return to the game")

  let isolated = output.appendingPathComponent("missing-media-root")
  try? FileManager.default.removeItem(at: isolated)
  try FileManager.default.createDirectory(at: isolated, withIntermediateDirectories: true)
  for asset in try FileManager.default.contentsOfDirectory(atPath: source.path) where asset != "MOVIE" {
    try FileManager.default.createSymbolicLink(
      at: isolated.appendingPathComponent(asset), withDestinationURL: source.appendingPathComponent(asset))
  }
  let endingKeys = Lemmings3ClassicCampaign.Tribe.allCases.map { tribe in
    ArcadeStore.shared.progressKey("nativeL3\(tribe.title)Preview.v1." + isolated.standardizedFileURL.path)
  }
  let previousProgress = endingKeys.map { UserDefaults.standard.data(forKey: $0) }
  defer {
    for (key, data) in zip(endingKeys, previousProgress) {
      if let data { UserDefaults.standard.set(data, forKey: key) }
      else { UserDefaults.standard.removeObject(forKey: key) }
    }
  }
  try check(!Lemmings3PlayWindow.testHasEarnedEnding(root: isolated),
    "L3 ending opened without three tribe results")
  for (tribe, key) in zip(Lemmings3ClassicCampaign.Tribe.allCases, endingKeys) {
    var completed = Dictionary(uniqueKeysWithValues: (0..<30).map { ($0, 1) })
    completed[29] = 50
    let progress = Lemmings3ClassicCampaign.Progress(index: 29, population: 20,
      completed: completed, tribe: tribe)
    UserDefaults.standard.set(try JSONEncoder().encode(progress), forKey: key)
  }
  try check(Lemmings3PlayWindow.testHasEarnedEnding(root: isolated),
    "L3 ending rejected three complete tribes with 50 survivors each")
  var skippedProgress = Lemmings3ClassicCampaign.Progress(index: 29, population: 20,
    completed: Dictionary(uniqueKeysWithValues: (0..<30).map { ($0, 1) }), tribe: .shadow)
  skippedProgress.completed.removeValue(forKey: 15)
  skippedProgress.completed[29] = 50
  UserDefaults.standard.set(try JSONEncoder().encode(skippedProgress), forKey: endingKeys[1])
  try check(Lemmings3PlayWindow.testHasEarnedEnding(root: isolated),
    "L3 ending rejected a 50-survivor finale after an earlier level skip")
  var short = Lemmings3ClassicCampaign.Progress(index: 29, population: 20,
    completed: Dictionary(uniqueKeysWithValues: (0..<30).map { ($0, 1) }), tribe: .shadow)
  short.completed[29] = 49
  UserDefaults.standard.set(try JSONEncoder().encode(short), forKey: endingKeys[1])
  try check(!Lemmings3PlayWindow.testHasEarnedEnding(root: isolated),
    "L3 ending accepted a tribe finale with 49 survivors")
  let game = try Lemmings3PlayWindow(root: isolated, recordsCampaignProgress: false)
  defer { game.stop(); game.close() }
  var endingHandovers = 0
  try check(game.testOpenEnding { endingHandovers += 1 } == nil && endingHandovers == 1
    && !GameScreen.shared.isPresented, "Missing L3 ending blocked the completion handover")
  game.testOpenIntroduction(automatic: true)
  try check(!GameScreen.shared.isPresented, "Missing automatic introduction blocked gameplay")
  game.testOpenIntroduction(automatic: false)
  try check(GameScreen.shared.isPresented, "Missing gallery movie hid its error")
  GameScreen.shared.dismissAll()
  let movieFolder = isolated.appendingPathComponent("MOVIE")
  try FileManager.default.createDirectory(at: movieFolder, withIntermediateDirectories: true)
  try Data([0, 1, 2]).write(to: movieFolder.appendingPathComponent("INTRO.FLI"))
  try Data([0, 1, 2]).write(to: movieFolder.appendingPathComponent("THE-END.FLI"))
  try check(game.testOpenEnding { endingHandovers += 1 } == nil && endingHandovers == 2
    && !GameScreen.shared.isPresented, "Unreadable L3 ending blocked the completion handover")
  game.testOpenIntroduction(automatic: true)
  try check(!GameScreen.shared.isPresented, "Unreadable automatic introduction blocked gameplay")
  game.testOpenIntroduction(automatic: false)
  try check(GameScreen.shared.isPresented, "Unreadable gallery movie hid its error")
  GameScreen.shared.dismissAll()
  try FileManager.default.removeItem(at: movieFolder.appendingPathComponent("THE-END.FLI"))
  try FileManager.default.createSymbolicLink(at: movieFolder.appendingPathComponent("THE-END.FLI"),
    withDestinationURL: source.appendingPathComponent("MOVIE/THE-END.FLI"))
  guard let ending = game.testOpenEnding(afterDismiss: { endingHandovers += 1 }) else {
    throw IntegrationFailure(message: "Original L3 ending did not open")
  }
  for _ in 0..<900 where GameScreen.shared.isPresented { ending.advance(seconds: 0.25) }
  try check(ending.finished && endingHandovers == 3 && !GameScreen.shared.isPresented,
    "Completed L3 ending did not hand over to the library")
  let level = ArcadeLevel(id: "l3-finale-result-test", title: "Shadow 30", game: "Lemmings 3",
    rules: "native-test", total: 50, required: 1)
  let run = ArcadeRun(profileID: ArcadeStore.shared.records.activeProfileID, level: level,
    saved: 30, didWin: true, skills: [:], seconds: 42)
  guard let report = ArcadeStore.shared.previewReport(for: run) else {
    throw IntegrationFailure(message: "L3 finale result could not be prepared")
  }
  var selectedLevel = 0
  ArcadeWindow.shared.showResult(report, owner: host, retry: {}, next: { selectedLevel += 1 },
    replay: { _ in }, continueTitle: "Choose level", rewardVolume: 0,
    status: "Need 50 survivors to complete this tribe.")
  let result = ArcadeWindow.shared.arcadeView
  result.layoutSubtreeIfNeeded()
  let resultBitmap = result.bitmapImageRepForCachingDisplay(in: result.bounds)!
  result.cacheDisplay(in: result.bounds, to: resultBitmap)
  try resultBitmap.representation(using: .png, properties: [:])!.write(
    to: output.appendingPathComponent("under-50-result.png"))
  let resultControls = result.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
  guard let chooseLevel = resultControls.first(where: { $0.accessibilityLabel() == "Choose level" }) else {
    throw IntegrationFailure(message: "L3 under-50 result lost its Choose level action")
  }
  try check(resultControls.contains(where: { $0.accessibilityLabel() == "Need 50 survivors to complete this tribe." })
    && chooseLevel.accessibilityFrame().width > 0, "L3 under-50 result hid the tribe target or action")
  try check(chooseLevel.accessibilityPerformPress() && selectedLevel == 1 && !GameScreen.shared.isPresented,
    "L3 under-50 result action lost its input target")
  print("PASS L3 opening and ending policies, controls, handovers and optional-media failure paths")
}

extension AppDelegate {
  fileprivate func testDialogNavigation() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll()
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1120, height: 720))
    let oldWindow = GameScreen.shared.gameWindow
    defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = oldWindow }
    func event(_ code: UInt16, shift: Bool = false, repeatKey: Bool = false) -> NSEvent {
      NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [],
        timestamp: 0, windowNumber: host.windowNumber, context: nil,
        characters: code == 49 ? " " : code == 53 ? "\u{1b}" : "\r", charactersIgnoringModifiers: "",
        isARepeat: repeatKey, keyCode: code)!
    }
    func key(_ code: UInt16, shift: Bool = false, repeatKey: Bool = false) {
      let input = event(code, shift: shift, repeatKey: repeatKey)
      if !GameScreen.shared.handleDialogKey(input) { host.firstResponder?.keyDown(with: input) }
    }
    func capture(_ view: NSView, _ name: String) throws {
      view.layoutSubtreeIfNeeded()
      let folder = URL(fileURLWithPath: ".build/dialog-shots")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      func redraw(_ item: NSView) { item.needsDisplay = true; item.subviews.forEach(redraw) }
      redraw(view)
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: bitmap)
      guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw IntegrationFailure(message: "Could not capture dialog")
      }
      try png.write(to: folder.appendingPathComponent(name + ".png"))
    }
    var primaryCount = 0, secondaryCount = 0
    let page = GameMenuPage(title: "Keyboard controls")
    let primary = page.addPrimaryAction("Continue") { primaryCount += 1 }
    let secondary = page.addSecondaryAction("Previous") { secondaryCount += 1 }
    page.onBack = { GameScreen.shared.dismiss(page) }
    GameScreen.shared.present(page, owner: host)
    try check(host.firstResponder === primary, "Dialog did not focus its default action")
    try check(GameCursor.gameplaySuppressed && !GameCursor.hidesSystemCursor(at: .zero, inside: CGRect(x: 0, y: 0, width: 20, height: 20)), "Dialog retained the game cursor")
    key(36); key(76); key(36, repeatKey: true)
    try check(primaryCount == 2, "Return/keypad Enter/repeat handling failed")
    GameScreen.shared.keyboardNavigation.focus(secondary, in: host)
    key(36); key(76)
    try check(secondaryCount == 2 && primaryCount == 2, "Return ignored the selected button")
    let controls = GameScreen.shared.keyboardNavigation.controls(in: page)
    for _ in controls.indices { key(48) }
    try check(host.firstResponder === secondary, "Tab escaped the dialog")
    key(48, shift: true); key(48)
    try check(host.firstResponder === secondary, "Shift-Tab did not reverse focus")
    try capture(page, "focused-secondary")
    var accepted = 0
    GameScreen.shared.confirm("Restart level?", detail: "Start this level again.", actionTitle: "Restart", owner: host) { accepted += 1 }
    key(76)
    try check(accepted == 0 && GameScreen.shared.controllerPage(in: host) === page, "Confirmation did not default to Back")
    try check(host.firstResponder === secondary && GameCursor.gameplaySuppressed, "Nested dialog lost focus or restored the game cursor too soon")
    GameScreen.shared.confirm("Restart level?", detail: "Start this level again.", actionTitle: "Restart", owner: host) { accepted += 1 }
    key(48); key(36)
    try check(accepted == 1, "Deliberately selected confirmation failed")
    let children = host.accessibilityChildren() ?? []
    try check(children.count == 1 && host.isAccessibilityModal(), "Covered gameplay remained in the dialog accessibility tree")
    key(53)
    try check(!GameCursor.gameplaySuppressed, "Closing the final dialog did not restore gameplay cursor policy")

    LevelHintWindow.shared.show(.practice(title: "Practice level", skills: ["Builder"]), owner: host)
    guard let hints = LevelHintWindow.shared.page else { throw IntegrationFailure(message: "Hints did not open") }
    key(123)
    try check(LevelHintWindow.shared.revealedTier == 0, "Hints moved before the first hint")
    key(124); key(124, repeatKey: true)
    try check(LevelHintWindow.shared.revealedTier == 1, "Held arrow revealed multiple hints")
    key(124); key(124)
    try check(LevelHintWindow.shared.revealedTier == 2, "Hints moved past the last hint")
    key(123)
    try check(LevelHintWindow.shared.revealedTier == 1, "Left arrow failed to revisit a hint")
    let hintButtons = GameScreen.shared.keyboardNavigation.controls(in: hints).compactMap { $0 as? NSButton }
    guard let previous = hintButtons.first(where: { $0.accessibilityLabel() == "Previous hint" }) else { throw IntegrationFailure(message: "Previous hint button missing") }
    GameScreen.shared.keyboardNavigation.focus(previous, in: host)
    key(76)
    try check(LevelHintWindow.shared.revealedTier == 0 && !previous.isEnabled, "Previous hint button failed")
    key(124)
    try check(LevelHintWindow.shared.revealedTier == 1, "Hint arrows failed when a button had focus")
    try capture(hints, "hint-middle")
    key(53)

    let bar = ReplayBar(frame: CGRect(x: 0, y: 0, width: 1120, height: 180))
    var actions = 0, position = 0.0
    bar.onAction = { _ in actions += 1 }; bar.onSeek = { position = $0 }
    GameScreen.shared.present(bar, owner: host, focus: bar)
    key(36); key(76); key(76, repeatKey: true)
    try check(actions == 2, "Replay default Return and keypad Enter failed")
    let elements = bar.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
    try check(elements.count == 7, "Replay controls missing from accessibility tree")
    elements[0].setAccessibilityValue(NSNumber(value: 40))
    try check(position == 0.4, "Accessible replay position failed")
    try check(elements[1].accessibilityPerformPress() && actions == 3, "Accessible replay button failed")
    key(48); key(76)
    try check(actions == 4, "Replay selected button failed")
    try capture(bar, "replay-focus")
    GameScreen.shared.dismissAll()
    let movieAudio = OriginalMovieAudioProbe()
    let movie = try OriginalMoviePlayer(
      url: BundledGameResources.lemmings3().appendingPathComponent("MOVIE/INTRO.FLI"), soundtrack: movieAudio)
    try check(movie.present(owner: host), "Original movie did not open")
    try check(movieAudio.playCount == 1, "Original movie did not start its soundtrack")
    key(36)
    try check(movie.paused, "Original movie Return did not activate Pause")
    try check(movieAudio.pauseCount == 1, "Original movie did not pause its soundtrack")
    key(76)
    try check(!movie.paused, "Original movie keypad Enter did not activate Play")
    try check(movieAudio.playCount == 2, "Original movie did not resume its soundtrack")
    key(48)
    try check((host.firstResponder as? NSButton)?.title == "Back", "Movie controls were not keyboard navigable")
    try capture(movie, "original-movie")
    key(76)
    try check(!GameScreen.shared.isPresented, "Original movie selected Back failed")
    try check(movieAudio.stopCount == 1, "Original movie did not stop its soundtrack on close")
    let overlay = KeyboardOverlayView(commands: [], modern: true, hints: true)
    overlay.onClose = { GameScreen.shared.dismiss(overlay) }
    GameScreen.shared.present(overlay, owner: host)
    key(76)
    try check(!GameScreen.shared.isPresented, "Keyboard overlay default Enter failed")
    try testPageKeyboardContinuation()
    print("PASS dialog defaults, Return/keypad Enter, focus loops, confirmations, hint arrows, replay accessibility and cursor lifecycle")
  }
}

extension AppDelegate {
  fileprivate func testMusicPauseModes() async throws {
    GameScreen.shared.dismissAll()
    let root = Bundle.main.resourceURL!.appendingPathComponent("Music/lemmings_music_mod/cancan.mod")
    soundtrack.stop(); dj.stop()
    phase = .playing; session = FinalTickSession(win: true)
    playfield.startCountdown.cancel(); isPaused = false; userPausedMusic = false
    settings.music = .amigaModules; settings.musicVolume = 0; settings.pauseMusicBeatOnly = false
    _ = music.play(url: root); try music.start(); music.setVolume(0)
    defer { music.stop(); userPausedMusic = false; isPaused = false }
    togglePause()
    try check(isPaused && !music.isOutputRunning, "Classic pause did not suspend music")
    settings.pauseMusicBeatOnly = true; applyAudioSettings()
    try check(isPaused && music.isOutputRunning, "Classic beat-only pause did not keep native percussion")
    interruptGameplay()
    try check(isPaused && !userPausedMusic && !music.isOutputRunning, "An interruption kept pause percussion playing")
    togglePause()
    try check(!isPaused && music.isOutputRunning, "Classic resume did not restore the track")
    session = FinalTickSession(win: false); session?.tick(); phase = .results
    updateFailureMood()
    try await Task.sleep(nanoseconds: 250_000_000)
    try check(failureMood.amount > 0, "Classic result screen cleared funeral mood")
    phase = .briefing; updateFailureMood()
    print("PASS Classic silence/beat pause, setting changes, interruption silence, resume and funeral result")
  }
}

func validateMusicRouting(_ condition: Bool, _ message: String) throws {
    try check(condition, message)
}

@MainActor private final class BusyUpdateChecker: AppUpdateChecking {
  var canCheckForUpdates = false {
    didSet { availabilityChanged?() }
  }
  var availabilityChanged: (@MainActor () -> Void)?
  private(set) var checks = 0
  private(set) var rejectedChecks = 0
  private(set) var observations = 0
  func checkForUpdates() {
    if canCheckForUpdates { checks += 1 } else { rejectedChecks += 1 }
  }
  func observeAvailability(_ action: @escaping @MainActor () -> Void) -> NSKeyValueObservation? {
    observations += 1
    availabilityChanged = action
    return nil
  }
}

@MainActor private func testUpdateRequests() async throws {
  let nativeUpdater = SPUStandardUpdaterController(startingUpdater: false,
    updaterDelegate: nil, userDriverDelegate: nil).updater
  try check(nativeUpdater.updateCheckInterval == 3600,
    "The app's default update schedule did not use hourly checks")
  var nativeAvailabilityEvents = 0
  let nativeObservation = nativeUpdater.observeAvailability { nativeAvailabilityEvents += 1 }
  func notifyAvailability() {
    nativeUpdater.willChangeValue(forKey: "canCheckForUpdates")
    nativeUpdater.didChangeValue(forKey: "canCheckForUpdates")
  }
  notifyAvailability()
  await Task.yield()
  try await Task.sleep(nanoseconds: 20_000_000)
  try check(nativeAvailabilityEvents == 1 && nativeObservation != nil,
    "Sparkle's availability observation did not reach the main actor")
  let checker = BusyUpdateChecker()
  let updates = AppUpdates(updater: checker)
  try check(updates.responds(to: NSSelectorFromString("standardUserDriverWillFinishUpdateSession"))
    && updates.responds(to: NSSelectorFromString("updater:didFinishUpdateCycleForUpdateCheck:error:")),
    "Sparkle could not deliver session cleanup callbacks")
  let item = SUAppcastItem(dictionary: ["enclosure": ["url": "https://example.invalid/update.zip",
    "sparkle:version": "75", "sparkle:shortVersionString": "1.8.6"]])!
  try check(updates.availableVersion == nil, "An unavailable update had a reminder")
  try check(updates.responds(to: NSSelectorFromString("updater:didFindValidUpdate:")),
    "Sparkle could not deliver update discovery callbacks")
  try check(updates.standardUserDriverShouldHandleShowingScheduledUpdate(item, andInImmediateFocus: true),
    "A startup update suppressed Sparkle's visible alert")
  try check(!updates.standardUserDriverShouldHandleShowingScheduledUpdate(item, andInImmediateFocus: false),
    "A background update interrupted gameplay")
  updates.updater(nativeUpdater, didFindValidUpdate: item)
  try check(updates.availableVersion == "1.8.6" && !updates.isDownloaded && checker.checks == 0,
    "Update discovery waited for a download or opened update UI")
  updates.updater(nativeUpdater, didFinishUpdateCycleFor: .updatesInBackground, error: nil)
  try check(updates.availableVersion == "1.8.6",
    "A successful background check erased the update reminder")
  updates.updateWillBePresented(item, downloaded: true, automaticallyShowNotes: false)
  updates.updater(nativeUpdater, didFindValidUpdate: item)
  try check(updates.isDownloaded, "Repeated discovery erased the downloaded state")
  updates.updater(nativeUpdater, didFinishUpdateCycleFor: .updatesInBackground,
    error: NSError(domain: "update-test", code: 1))
  try check(updates.availableVersion == nil && !updates.isDownloaded,
    "A failed update cycle retained a stale reminder")
  updates.updater(nativeUpdater, didFindValidUpdate: item)
  updates.updaterDidNotFindUpdate(nativeUpdater)
  try check(updates.availableVersion == nil, "A no-update check retained a discovery reminder")

  // The icon followed by the menu must preserve one request during a silent download.
  var clickChanges = 0
  updates.onChange = { clickChanges += 1 }
  updates.showUpdate()
  updates.showUpdate()
  updates.start()
  try check(updates.isUpdateRequested && updates.isBusy && clickChanges == 2,
    "A busy updater did not acknowledge the icon click immediately")
  try check(checker.checks == 0 && checker.rejectedChecks == 0 && checker.observations == 1,
    "Busy update clicks were sent to Sparkle or registered duplicate observers")
  checker.canCheckForUpdates = false
  try check(checker.checks == 0, "An unrelated availability event consumed the request")
  checker.canCheckForUpdates = true
  try check(checker.checks == 1, "The icon/menu request was lost during the background download")
  checker.canCheckForUpdates = true
  try check(checker.checks == 1, "A completed request repeated without a click")
  updates.showUpdate()
  updates.showUpdate()
  try check(checker.checks == 3, "Repeated checks could not bring existing update controls forward")

  var changes = 0
  updates.onChange = { changes += 1 }
  updates.updateWillBePresented(item, downloaded: false, automaticallyShowNotes: false)
  try check(updates.availableVersion == "1.8.6" && !updates.isDownloaded && !updates.isBusy && changes == 1,
    "The ready alert did not publish its download reminder")
  updates.standardUserDriverWillFinishUpdateSession()
  try check(updates.availableVersion == nil && !updates.isDownloaded && changes == 2,
    "A dismissed, skipped or failed session left a stale icon")

  checker.canCheckForUpdates = false
  updates.updateWillBePresented(item, downloaded: true, automaticallyShowNotes: true)
  updates.updateWillBePresented(item, downloaded: true, automaticallyShowNotes: true)
  await Task.yield()
  try await Task.sleep(nanoseconds: 20_000_000)
  try check(updates.isDownloaded && checker.checks == 3 && checker.rejectedChecks == 0,
    "Automatic notes attempted to open before Sparkle became ready")
  checker.canCheckForUpdates = true
  try check(checker.checks == 4, "Downloaded notes were lost or opened more than once")

  // If a background cycle fails, the pending menu check still gets its turn.
  checker.canCheckForUpdates = false
  updates.showUpdate()
  updates.standardUserDriverWillFinishUpdateSession()
  checker.canCheckForUpdates = true
  try check(checker.checks == 5 && updates.availableVersion == nil,
    "Session cleanup discarded a player's pending retry")

  // A deferred automatic request must not outlive the dismissed update.
  updates.updateWillBePresented(item, downloaded: true, automaticallyShowNotes: true)
  updates.standardUserDriverWillFinishUpdateSession()
  await Task.yield()
  try await Task.sleep(nanoseconds: 20_000_000)
  try check(checker.checks == 5 && checker.rejectedChecks == 0,
    "Dismissed automatic notes unexpectedly started another update check")
  updates.showUpdate()
  try check(checker.checks == 6, "A check after cancellation still required an app restart")

  checker.canCheckForUpdates = false
  updates.updateWillBePresented(item, downloaded: true, automaticallyShowNotes: true)
  await Task.yield()
  try await Task.sleep(nanoseconds: 20_000_000)
  updates.standardUserDriverWillFinishUpdateSession()
  checker.canCheckForUpdates = true
  try check(checker.checks == 6, "Failed automatic notes started an unrequested retry")
  try check(updates.responds(to: NSSelectorFromString("updater:willDownloadUpdate:withRequest:"))
    && updates.responds(to: NSSelectorFromString("updater:didDownloadUpdate:"))
    && updates.responds(to: NSSelectorFromString("updater:failedToDownloadUpdate:error:"))
    && updates.responds(to: NSSelectorFromString("userDidCancelDownload:")),
    "Sparkle cannot deliver download state callbacks")
  let request = NSMutableURLRequest(url: item.fileURL!)
  updates.updater(nativeUpdater, willDownloadUpdate: item, with: request)
  try check(updates.isDownloading && updates.isBusy && !updates.isDownloaded,
    "Starting a download did not show its busy state")
  updates.showUpdate()
  try check(updates.isDownloading && updates.isBusy, "A repeat click erased active download feedback")
  updates.updater(nativeUpdater, didFindValidUpdate: item)
  try check(updates.isDownloading, "Repeated discovery erased active download feedback")
  updates.updater(nativeUpdater, didDownloadUpdate: item)
  try check(updates.isDownloaded && !updates.isBusy, "A completed download retained its busy state")
  updates.updater(nativeUpdater, willDownloadUpdate: item, with: request)
  updates.userDidCancelDownload(nativeUpdater)
  try check(!updates.isBusy && !updates.isDownloaded, "A cancelled download retained its busy state")
  updates.updater(nativeUpdater, willDownloadUpdate: item, with: request)
  updates.updater(nativeUpdater, failedToDownloadUpdate: item, error: URLError(.notConnectedToInternet))
  try check(!updates.isBusy && updates.availableVersion != nil,
    "A failed download could not return to the update action")
  updates.updater(nativeUpdater, willDownloadUpdate: item, with: request)
  updates.standardUserDriverWillFinishUpdateSession()
  try check(!updates.isBusy && updates.availableVersion == nil, "Session cleanup retained download feedback")
  print("PASS immediate click/download feedback, completion/cancellation/failure, hourly checks, busy icon/menu requests, automatic notes and session cleanup")
}


@MainActor func validateCompletionGlow(_ view: NSView, name: String, set: (CGFloat) -> Void) throws {
  let folder = URL(fileURLWithPath: ".build/celebration-renders")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  func capture(_ state: String, amount: CGFloat) throws -> CGImage {
    set(amount)
    guard let image = ReplayFrameCapture.image(size: view.bounds.size, draw: { view.draw(view.bounds) }) else {
      throw IntegrationFailure(message: name + " celebration capture failed")
    }
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name + "-" + state + ".png"))
    return image
  }
  let inactive = try capture("inactive", amount: 0), earned = try capture("earned", amount: 1)
  let a = inactive.dataProvider!.data! as Data, b = earned.dataProvider!.data! as Data
  let changed = stride(from: 0, to: a.count, by: 4).filter { a[$0..<$0 + 4] != b[$0..<$0 + 4] }.count
  try check(changed > 0 && Double(changed) / Double(a.count / 4) < 0.12,
    name + " golden rim is missing or covers too much of the game")
  _ = try capture("reset", amount: 0)
  print("PASS " + name + " native golden rim capture and restrained pixel coverage")
}

@MainActor func testPrecisionRewardResults() throws {
  let folder = URL(fileURLWithPath: ".build/precision-reward-renders")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("precision-results-\(UUID())")
  let previous = ArcadeStore.shared
  let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
  ArcadeStore.shared = store
  defer { GameScreen.shared.dismissAll(); ArcadeStore.shared = previous; try? FileManager.default.removeItem(at: directory) }
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620), styleMask: [], backing: .buffered, defer: false)
  let defaultsName = "precision-results-\(UUID())"
  let defaults = UserDefaults(suiteName: defaultsName)!
  defer { defaults.removePersistentDomain(forName: defaultsName) }
  let wallet = PrecisionZoomController(defaults: defaults)
  let player = store.records.activeProfileID
  for (index, engine) in ["lemmings", "lemmings2", "lemmings3"].enumerated() {
    let run = ArcadeRun(profileID: player, level: rewardFixtureLevel(engine), saved: 1, didWin: true, skills: [:], seconds: 10,
      telemetry: .init(released: 1))
    guard let report = store.record(run) else { throw IntegrationFailure(message: "Reward fixture could not save") }
    wallet.start(attemptID: UUID(), profileID: player)
    try check(wallet.toggle(.zoom) && wallet.remainingSuperzoom() == (index == 2 ? 1 : 0),
      engine + " could not use free Zoom or changed its earned Superzoom")
    for width in [900, 1600] {
      host.setContentSize(CGSize(width: width, height: width == 900 ? 620 : 1000))
      ArcadeWindow.shared.showResult(report, owner: host, retry: {}, next: {}, replay: { _ in }, menu: {})
      let result = ArcadeWindow.shared.arcadeView
      if result.mode == .earnedRewards { result.returnFromEarnedRewards() }
      result.finishCelebration()
      let image = ReplayFrameCapture.image(size: result.bounds.size) { ReplayFrameCapture.draw(result, in: result.bounds) }!
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
        to: folder.appendingPathComponent(engine + "-\(width).png"))
      let label = result.accessibilityLabel() ?? ""
      try check(result.mode == .result && !label.contains("+1 ZOOM"),
        engine + " result was interrupted or announced obsolete Zoom currency")
      let receipts = result.savedEarnedRewards
      try check(receipts.contains { $0.title == "+1 SUPERZOOM" } == (index == 2)
        && receipts.contains { $0.title == "+1 LEVEL SKIP" } == (index == 2),
        engine + " result hid its earned Superzoom or Level Skip receipt")
      let rewardRows = result.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }
        .filter { $0.accessibilityLabel()?.hasPrefix("Zoom ") == true }
      try check(rewardRows.isEmpty, engine + " result retained a basic Zoom balance")
      GameScreen.shared.dismissAll()
    }
  }
  let reopened = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
  let score = TrolleyCareerScore(profileID: player, attempts: reopened.records.trolley.attempts, assisted: false)
  try check(score.stars == 9 && score.threeStarLevels == 3, "Zoom career rewards did not survive reopening")
  print("PASS persisted Classic/L2/L3 three-star precision rewards, wallet balances, bitmap captions and accessibility at compact/large sizes")
}

@MainActor func rewardFixtureLevel(_ engine: String) -> ArcadeLevel {
  let conditions = TrolleyConditions(gameID: engine, packID: "sequence-reward-test", levelID: "one-survivor",
    levelFingerprint: "test", rulesetVersion: "test", physicsMode: "test", population: 1,
    rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 60)
  return .init(id: engine + "-reward", title: "Reward fixture", game: engine, rules: "test", total: 1, required: 1, conditions: conditions)
}

@MainActor func validateExitControl(_ keyboard: GameplayKeyboard, owner: NSWindow, name: String) throws {
  GameScreen.shared.dismissAll()
  let oldAction = keyboard.mainMenu, oldEscape = keyboard.escape, oldActive = keyboard.active, oldAvailable = keyboard.navigationAvailable
  let oldOwnership = keyboard.ownsController
  let oldReduction = keyboard.navigationReduceMotion
  let oldFade = keyboard.fadeMenuButton
  var exits = 0, pauseRequests = 0
  keyboard.escape = { exits += 1; pauseRequests += 1 }
  keyboard.mainMenu = { exits += 1 }; keyboard.navigationAvailable = { true }; keyboard.ownsController = { true }
  keyboard.navigationReduceMotion = { false }
  keyboard.fadeMenuButton = { true }
  defer {
    keyboard.mainMenu = oldAction; keyboard.escape = oldEscape; keyboard.active = oldActive; keyboard.navigationAvailable = oldAvailable
    keyboard.ownsController = oldOwnership; keyboard.bind(to: owner); keyboard.refreshNavigationControl()
    keyboard.navigationReduceMotion = oldReduction
    keyboard.fadeMenuButton = oldFade
  }
  let folder = URL(fileURLWithPath: ".build/exit-progress")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let sizes = [owner.minSize, CGSize(width: 900, height: 620), CGSize(width: 1600, height: 1000)]
  for size in sizes {
    owner.setContentSize(size); owner.contentView?.layoutSubtreeIfNeeded(); keyboard.refreshNavigationControl()
    let root = owner.contentView!
    guard let menu = root.subviews.compactMap({ $0 as? GameButton }).first(where: { $0.title == "Menu" && !$0.isHidden }) else {
      throw IntegrationFailure(message: name + " omitted its visible Menu")
    }
    try check(menu.frame.width >= 44 && menu.frame.height >= 44 && root.bounds.contains(menu.frame), name + " clipped Menu")
    let centre = CGPoint(x: menu.frame.midX, y: menu.frame.midY)
    try check(root.hitTest(root.convert(centre, to: root.superview)) === menu, name + " Menu lost its input target")
    let fading = menu as! GameplayMenuButton
    keyboard.active = { true }
    fading.resetAppearance()
    keyboard.refreshNavigationControl(at: 100)
    try check(fading.artworkOpacity == 1, name + " Menu did not start visible")
    keyboard.refreshNavigationControl(at: 103.3)
    try check(abs(fading.artworkOpacity - 0.5) < 0.01, name + " Menu did not fade smoothly")
    let halfway = ReplayFrameCapture.image(size: fading.bounds.size) { fading.draw(fading.bounds) }!
    try NSBitmapImageRep(cgImage: halfway).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-menu-half.png"))
    keyboard.refreshNavigationControl(at: 104)
    try check(fading.artworkOpacity == 0 && !fading.isHidden && fading.alphaValue == 1
      && root.hitTest(root.convert(centre, to: root.superview)) === fading,
      name + " faded Menu lost its hover/input target")
    let faded = ReplayFrameCapture.image(size: fading.bounds.size) { fading.draw(fading.bounds) }!
    try NSBitmapImageRep(cgImage: faded).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-menu-faded.png"))
    try check((faded.dataProvider!.data! as Data).allSatisfy { $0 == 0 }, name + " faded Menu left visible artwork")
    keyboard.fadeMenuButton = { false }
    keyboard.refreshNavigationControl(at: 105)
    try check(fading.artworkOpacity == 1 && root.hitTest(root.convert(centre, to: root.superview)) === fading,
      name + " disabling Menu fading did not restore the artwork and input target")
    keyboard.fadeMenuButton = { true }
    let hover = NSEvent.enterExitEvent(with: .mouseEntered, location: centre, modifierFlags: [], timestamp: 104,
      windowNumber: owner.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    fading.mouseEntered(with: hover)
    keyboard.refreshNavigationControl(at: 110)
    try check(fading.artworkOpacity == 1 && fading.isHovered, name + " hover did not restore Menu")
    fading.resetAppearance()
    fading.updateAppearance(at: 100, autoHide: true, reduceMotion: true)
    fading.updateAppearance(at: 103, autoHide: true, reduceMotion: true)
    try check(fading.artworkOpacity == 0, name + " reduced motion retained Menu animation")
    owner.makeFirstResponder(fading)
    fading.updateAppearance(at: 110, autoHide: true, reduceMotion: false)
    try check(fading.artworkOpacity == 1, name + " keyboard focus did not reveal Menu")
    owner.makeFirstResponder(nil)
    keyboard.active = { false }
    keyboard.refreshNavigationControl(at: 120)
    try check(fading.artworkOpacity == 1, name + " result Menu faded away")
    let control = ReplayFrameCapture.image(size: menu.bounds.size) { menu.draw(menu.bounds) }!
    try NSBitmapImageRep(cgImage: control).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-menu.png"))
    let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-\(Int(size.width)).png"))
    menu.performClick(nil)
  }
  try check(exits == sizes.count, name + " Menu did not activate")
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620), styleMask: [], backing: .buffered, defer: false)
  keyboard.bind(to: host)
  func event(_ key: String, repeatKey: Bool = false, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 1,
      windowNumber: host.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
      isARepeat: repeatKey, keyCode: key == "q" ? 12 : 53)!
  }
  for active in [false, true] {
    keyboard.active = { active }
    for key in ["q", "\u{1b}"] {
      let before = exits, previousPauses = pauseRequests
      try check(keyboard.handle(event(key)) == nil && exits == before + 1, name + " failed navigation key")
      try check(pauseRequests == previousPauses + (active && key != "q" ? 1 : 0), name + " confused Pause and Back to library")
      _ = keyboard.handle(event(key, repeatKey: true))
      try check(exits == before + 1, name + " repeated exit")
      try check(keyboard.handle(event(key, modifiers: [.command])) != nil && exits == before + 1, name + " stole app shortcut")
    }
  }
  let page = GameMenuPage(title: "Ready")
  page.addPrimaryAction("Ready") {}
  GameScreen.shared.present(page, owner: host); keyboard.refreshNavigationControl()
  try check(keyboard.navigationFrame(in: host.contentView!) == nil && keyboard.handle(event("q")) != nil,
    name + " exposed exit through a dialog or handover")
  GameScreen.shared.dismissAll()
  let text = NSTextView(frame: host.contentView!.bounds); host.contentView!.addSubview(text); host.makeFirstResponder(text)
  try check(keyboard.handle(event("q")) != nil, name + " stole text entry")
  host.makeFirstResponder(nil)
  keyboard.navigationAvailable = { false }; keyboard.active = { false }
  try check(keyboard.handle(event("q")) != nil, name + " exited while home owned input")
  print("PASS " + name + " Menu renders, targets, Q/Escape, inactive-result input, repeat and modifier/text guards")
}

extension AppDelegate {
  fileprivate func testArchivedJourneyHomeResume() throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll(); loadContent(); settings.music = .silent; settings.soundVolume = 0
    let previous = ArcadeStore.shared, oldCache = playlistStoreCache, oldRecovery = menuRecovery
    let storage = try AppStorage.temporary(named: "archived-journey-home")
    let arcade = ArcadeStore(storage: storage, bundledProofs: nil)
    ArcadeStore.shared = arcade
    defer {
      ArcadeStore.shared = previous; playlistStoreCache = oldCache; menuRecovery = oldRecovery
      storage.removeTemporaryFiles()
    }
    let guest = arcade.addProfile(initials: "PAL", portrait: 1, select: false)!
    arcade.toggleSessionProfile(guest.id)
    let selectedSeat = arcade.hotSeatID
    let entry = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "one"),
      catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Fixture",
      levelNameSnapshot: "Saved journey", levelNumberSnapshot: 1)
    let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title, entries: [entry])
    let file = storage.applicationSupport.appendingPathComponent("playlists.json")
    let store = try LevelPlaylistStore(file: file)
    try store.add(playlist)
    let journey = try LevelSequenceRun.playlist(playlist, pool: .init(id: LearningJourney.version, summary: playlist.name))
    try store.startRun(journey, hotSeatID: selectedSeat)
    let other = try LevelSequenceRun.playlist(playlist, pool: journey.pool)
    try store.startRun(other, hotSeatID: "other-session")
    let reopened = try LevelPlaylistStore(file: file)
    playlistStoreCache = (arcade.records.activeProfileID, reopened); menuRecovery = nil
    let rows = homeMenuItems()
    try check(rows.contains { if case .resumeSequence = $0.action { return true }; return false },
      "Home hid the selected Hot Seat's archived journey")
    try check(reopened.activeRun == other && arcade.hotSeatID == selectedSeat,
      "Reading Home changed the selected run or Hot Seat")
    let folder = URL(fileURLWithPath: ".build/journey-resume-renders")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for size in [CGSize(width: 640, height: 480), CGSize(width: 900, height: 620), CGSize(width: 1600, height: 1000)] {
      let probe = PlayfieldView(frame: CGRect(origin: .zero, size: size))
      probe.phase = .briefing; probe.overlayTitle = "LEMMINGS"; probe.overlayLines = rows.map(\.title)
      probe.overlayProfileInitials = arcade.sessionProfiles.map(\.initials).joined(separator: " v ")
      probe.overlayHighlight = 0
      probe.overlayHomeLeadingCount = rows.firstIndex { if case .browse = $0.action { return true }; return false } ?? rows.count
      let image = ReplayFrameCapture.image(size: size) { ReplayFrameCapture.draw(probe, in: probe.bounds) }!
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
        to: folder.appendingPathComponent("home-\(Int(size.width)).png"))
      let controls = probe.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }
      guard let button = controls.first(where: { $0.accessibilityLabel() == rows[0].title }) else {
        throw IntegrationFailure(message: "Archived journey has no accessible Home action")
      }
      try check(probe.bounds.contains(button.localFrame) && button.localFrame.height >= 44,
        "Archived journey Home target is clipped or too small")
      var selected: Int?
      probe.onSelectOverlayLine = { selected = $0 }
      probe.handleClick(at: CGPoint(x: button.localFrame.midX, y: button.localFrame.midY))
      try check(selected == 0, "Archived journey Home target activated another action")
    }
    try reopened.resumeRun(id: journey.id)
    try check(reopened.activeRun == journey && reopened.activeRunHotSeatID == selectedSeat,
      "Resume selected another session's queue")
    try check(reopened.resumableRun(hotSeatID: "other-session")?.run == other,
      "Resume discarded the other session's queue")
  }

  fileprivate func testHotSeatResumeRoster() throws {
    GameScreen.shared.dismissAll(); loadContent(); settings.music = .silent; settings.soundVolume = 0
    let previous = ArcadeStore.shared, oldCache = playlistStoreCache
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-roster-\(UUID())")
    let store = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
    ArcadeStore.shared = store; playlistStoreCache = nil
    defer {
      returnToLibrary(); ArcadeStore.shared = previous; playlistStoreCache = oldCache
      try? FileManager.default.removeItem(at: directory)
    }
    let host = store.records.activeProfileID
    let guest = store.addProfile(initials: "PAL", portrait: 1, select: false)!
    store.toggleSessionProfile(guest.id); _ = store.passSessionTurn(after: host)
    let folder = URL(fileURLWithPath: ".build/resume-roster")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for count in [2, 8] {
      while store.sessionProfiles.count < count {
        let player = store.addProfile(initials: "P0\(store.sessionProfiles.count + 1)", portrait: store.sessionProfiles.count, select: false)!
        store.toggleSessionProfile(player.id)
      }
      let roster = store.sessionProfiles.map(\.initials).joined(separator: " v ")
      for engine in [LevelSourceEngine.classic, .lemmings2, .lemmings3] {
        playlistStoreCache = nil
        if engine == .classic {
          gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
          selectDataSet(); loadLevel(at: 30); phase = .playing
        } else if engine == .lemmings2 {
          try check(openNativeL2(selection: .init(tribe: 0, level: 0)), "Missing L2 roster fixture")
        } else {
          try check(openNativeL3(selection: .init(tribe: .classic, level: 0)), "Missing L3 roster fixture")
        }
        returnToLibrary()
        try check(menuRecovery?.profileID == guest.id && menuRecovery?.hotSeatID == store.hotSeatID,
          "\(engine) Resume changed its owner or session")
        let entry = try LevelPlaylistEntry(identity: .init(engine: engine, packID: "test", levelID: "0"),
          catalogueRevision: "test", sourceRevision: "test", packNameSnapshot: "Test", levelNameSnapshot: "Test", levelNumberSnapshot: 1)
        let sequence = try LevelPlaylistStore(file: directory.appendingPathComponent("\(engine)-\(count).json"))
        let playlist = try LevelPlaylist(id: engine == .classic ? LearningJourney.playlistID : UUID(), name: "Test", entries: [entry])
        try sequence.add(playlist)
        let run = try LevelSequenceRun(source: .playlist(playlist.id),
          pool: .init(id: "test", summary: "Test"), entries: [entry])
        try sequence.startRun(run, hotSeatID: store.hotSeatID)
        playlistStoreCache = (host, sequence)
        let rows = homeMenuItems()
        let name = engine == .classic ? "JOURNEY" : "SESSION"
        try check(rows[0].title == "RESUME \(name) - " + roster && rows[1].title == "RESUME LEVEL - " + roster,
          "\(engine) Resume omitted a Hot Seat profile")
        for size in [CGSize(width: 640, height: 480), CGSize(width: 900, height: 620), CGSize(width: 1600, height: 1000)] {
          let probe = PlayfieldView(frame: CGRect(origin: .zero, size: size))
          probe.phase = .briefing
          probe.overlayTitle = "LEMMINGS"; probe.overlayLines = rows.map(\.title)
          probe.overlayHighlight = 0; probe.overlayProfileInitials = roster
          probe.overlaySavedCounts = "1,234 LEMMINGS SAVED"
          let image = ReplayFrameCapture.image(size: size) { ReplayFrameCapture.draw(probe, in: probe.bounds) }!
          try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
            to: folder.appendingPathComponent("\(engine)-\(count)-\(Int(size.width)).png"))
          let controls = probe.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }
          try check(controls.filter { $0.accessibilityLabel()?.hasPrefix("RESUME") == true || rows.map(\.title).contains($0.accessibilityLabel() ?? "") }
            .allSatisfy { probe.bounds.contains($0.localFrame) }, "Roster wrapping pushed menu targets outside the playfield")
          var selected: Int?; probe.onSelectOverlayLine = { selected = $0 }
          for index in 0..<2 {
            guard let button = controls.first(where: { $0.accessibilityLabel() == rows[index].title }) else {
              throw IntegrationFailure(message: "\(engine) roster Resume lost its accessible action")
            }
            try check(probe.bounds.contains(button.localFrame), "\(engine) roster target clipped at \(size)")
            probe.handleClick(at: CGPoint(x: button.localFrame.midX, y: button.localFrame.midY))
            try check(selected == index, "\(engine) roster Resume hit the wrong row")
          }
        }
      }
    }
    store.endHotSeat()
    try check(homeResumePlayers(hotSeatID: nil, profileID: guest.id) == "PAL",
      "Solo Resume lost its saved owner")
    print("PASS Classic/L2/L3 Resume labels show two/eight players for Journey/Session and level saves; scaled renders and mouse targets")
  }

  fileprivate func testExitAndImmediateProgress() async throws {
    if window == nil { buildInterface() }
    GameScreen.shared.dismissAll(); loadContent()
    settings.music = .silent; settings.soundVolume = 0
    guard let journey = LearningJourneyLibrary.journey else { throw IntegrationFailure(message: "Missing journey") }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("exit-progress-\(UUID())")
    let priorCache = playlistStoreCache
    defer {
      returnToLibrary(); sequencePlaylistStore = nil; playlistStoreCache = priorCache
      GameScreen.shared.dismissAll(); try? FileManager.default.removeItem(at: directory)
    }
    for engine in [LevelSourceEngine.classic, .lemmings2, .lemmings3] {
      // The shipped Journey currently contains Classic lessons. Synthetic sequel
      // entries exercise the same persistence boundary for future shared sequences.
      let entry = try journey.lessons.first(where: { $0.entry.identity.engine == engine })?.entry
        ?? LevelPlaylistEntry(identity: .init(engine: engine, packID: "test-native", levelID: "0"),
          catalogueRevision: "test", sourceRevision: "test", packNameSnapshot: "Test", levelNameSnapshot: "Test", levelNumberSnapshot: 1)
      for won in [false, true] {
        let file = directory.appendingPathComponent("\(engine)-\(won).json")
        let store = try LevelPlaylistStore(file: file); try store.add(journey.playlist())
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID), pool: .init(id: LearningJourney.version, summary: "Test"), entries: [entry])
        try store.startRun(run, hotSeatID: "same-turn")
        playlistStoreCache = (ArcadeStore.shared.records.activeProfileID, store); sequencePlaylistStore = store
        if engine == .classic {
          gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
          selectDataSet(); loadLevel(at: 30)
          flow?.selectLevel(rank: 1, position: 0); flow?.beginPlaying(); renderScreen()
          setSequencePlayingIdentity(entry.identity)
          installKeyboardShortcuts()
          try validateExitControl(gameplayKeyboard!, owner: window, name: "classic")
          try validateRecordNavigation(recordLevelChoices(), current: arcadeLevel!, owner: window, name: "classic-pack")
          session = FinalTickSession(win: won); session?.tick(); arcadeLevel = rewardFixtureLevel("lemmings"); arcadeReport = nil; arcadeRunID = UUID()
          finishSessionIfNeeded()
          try check(ArcadeStore.shared.records.trolley.attempts.contains { $0.id == arcadeRunID },
            "Classic sequence result did not persist its career stars")
          updateFailureMood()
          completionGlow.advance(at: ProcessInfo.processInfo.systemUptime + 0.7)
          try check(playfield.completionGlowAmount == (won ? 1 : 0), "Classic result celebration state is wrong")
          completionGlow.advance(at: ProcessInfo.processInfo.systemUptime + 3)
          try check(playfield.completionGlowAmount == 0, "Classic all-rescued fixture did not end its brief glow")
          try validateCompletionGlow(playfield, name: "classic-\(won)") { self.playfield.completionGlowAmount = $0 }
          playfield.completionGlowAmount = won ? 1 : 0
        } else if engine == .lemmings2 {
          try check(openNativeL2(selection: .init(tribe: 0, level: 0), sequenceRunID: run.id, sequenceIdentity: entry.identity), "L2 did not open")
          try nativeL2Window!.testExitAndSequenceResult(won: won)
        } else {
          try check(openNativeL3(selection: .init(tribe: .classic, level: 0), sequenceRunID: run.id, sequenceIdentity: entry.identity), "L3 did not open")
          try nativeL3Window!.testExitAndSequenceResult(won: won)
        }
        let reopened = try LevelPlaylistStore(file: file)
        try check(reopened.learningProgress.completed.contains(entry.identity) == won, "\(engine) did not save the actual result before Next: won=\(won), saved=\(reopened.learningProgress.completed.contains(entry.identity)), live=\(store.learningProgress.completed.contains(entry.identity)), phase=\(phase), sequence=\(sequencePlayingIdentity == entry.identity)")
        try check(reopened.activeRun == run && reopened.activeRunHotSeatID == "same-turn", "\(engine) completion advanced or changed ownership")
        if won {
          let before = try Data(contentsOf: file)
          try store.recordLearningWin(runID: run.id, level: entry.identity)
          try check(try Data(contentsOf: file) == before, "Repeated win rewrote progress")
        }
        if !won {
          let competing = try LevelPlaylistStore(file: file); try competing.recordVisit(entry)
          var conflicted = false
          do { try store.recordLearningWin(runID: run.id, level: entry.identity) } catch { conflicted = true }
          try check(conflicted && !store.learningProgress.completed.contains(entry.identity), "Failed win save was not rolled back")
        }
        var rejected = false
        do { try store.recordLearningWin(runID: UUID(), level: entry.identity) } catch { rejected = true }
        try check(rejected, "Stale result recorded a win")
        returnToLibrary()
        try check(try LevelPlaylistStore(file: file).activeRun == run, "Exit advanced the saved run")
      }
    }
    // Exercise the shared result control and its keyboard path before any continuation.
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    selectDataSet(); loadLevel(at: 30)
    var exits = 0, advances = 0
    for won in [false, true] {
      let report = ArcadeStore.shared.previewReport(for: ArcadeRun(id: UUID(), profileID: arcadeProfileID,
        level: arcadeLevel!, saved: won ? arcadeLevel!.total : 0, didWin: won, skills: [:], seconds: 20))!
      for width in [900, 1600] {
        window.setContentSize(CGSize(width: width, height: width == 900 ? 620 : 1000))
        for key in ["Back", "q", "\u{1b}"] {
          ArcadeWindow.shared.showResult(report, owner: window, retry: {}, next: { advances += 1 }, replay: { _ in }, menu: { exits += 1 })
          let result = ArcadeWindow.shared.arcadeView; result.finishCelebration()
          let image = ReplayFrameCapture.image(size: result.bounds.size) { ReplayFrameCapture.draw(result, in: result.bounds) }!
          try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/exit-progress/result-\(won)-\(width).png"))
          if key == "Back" {
            guard let button = result.accessibilityChildren()?.compactMap({ $0 as? GameAccessibleElement }).first(where: { $0.accessibilityLabel() == "Back" }) else {
              throw IntegrationFailure(message: "Result omitted Back")
            }
            try check(button.localFrame.width >= 28 && button.localFrame.height >= 28 && result.bounds.contains(button.localFrame), "Result Back target was clipped")
            let point = result.convert(CGPoint(x: button.localFrame.midX, y: button.localFrame.midY), to: nil)
            let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            result.mouseDown(with: click)
          } else {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
              windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
              isARepeat: false, keyCode: key == "q" ? 12 : 53)!
            result.keyDown(with: event)
          }
          try check(!GameScreen.shared.isPresented, "Result exit left the overlay open")
        }
      }
    }
    try check(exits == 12 && advances == 0, "Result exit advanced a level")
    print("PASS all three engine completion callbacks persist Journey wins before Next, preserve turn ownership and reject stale results; result Menu/Q/Escape exit")
  }
}

private final class MacRateCapture: @unchecked Sendable {
  private let lock = NSLock()
  private var values: [([Float], Double, Float)] = []
  func append(_ samples: [Float], _ rate: Double, _ gain: Float) {
    lock.lock(); defer { lock.unlock() }; values.append((samples, rate, gain))
  }
  var clips: [([Float], Double, Float)] { lock.lock(); defer { lock.unlock() }; return values }
}

extension AppDelegate {
  private func testClassicAppearancePreservesTerrain() throws {
    guard let index = dataSets.firstIndex(where: { $0.set.title == .lemmings }) else {
      throw IntegrationFailure(message: "The Classic appearance fixture is missing")
    }
    let originalSettings = settings
    defer { apply(originalSettings) }
    var appearance = settings
    appearance.graphics = .dosVGA
    appearance.colorDepth = .full
    appearance.display = .flat
    appearance.shuffleGraphics = false
    apply(appearance)
    gamePicker.selectItem(at: index)
    selectDataSet()
    loadLevel(at: 0)
    guard let game = session as? ClassicSession else {
      throw IntegrationFailure(message: "The Classic appearance fixture did not start")
    }
    for _ in 0..<133 { game.tick() }
    try check(game.assign(skillIndex: 7, to: 0) == nil, "The appearance fixture could not assign Dig")
    for _ in 0..<210 where game.simulation.lemmings.first?.action == .digging { game.tick() }
    try check(!game.simulation.terrain.isSolid(x: 801, y: 100), "The appearance fixture did not cut the platform")
    let runID = arcadeRunID
    let digest = ClassicDOSReplayRecorder.stateHash(of: game.simulation)
    for source in gameplayGraphics {
      for depth in ClassicColorDepth.allCases {
        appearance.graphics = source
        appearance.colorDepth = depth
        apply(appearance)
        try check((session as? ClassicSession) === game && arcadeRunID == runID
          && ClassicDOSReplayRecorder.stateHash(of: game.simulation) == digest,
          "Changing artwork or colour depth replaced the live Classic run")
      }
    }
    print("PASS Classic artwork and colour depth retain the live terrain, run identity and replay state")
  }

  fileprivate func testMacintoshFidelity() async throws {
    if window == nil { buildInterface() }
    loadContent(); GameScreen.shared.dismissAll()
    playfield.startCountdown.cancel(); settings.musicVolume = 0; settings.soundVolume = 0
    audioMuted = true; applyAudioSettings()
    defer { effects.onPlay = nil; effects.setMuted(true); music.stop(); soundtrack.stop(); dj.stop(); GameScreen.shared.dismissAll() }
    try testClassicAppearancePreservesTerrain()
    let captures = URL(fileURLWithPath: ".build/mac-fidelity/screens")
    try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
    func write(_ image: CGImage, _ name: String) throws {
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        .write(to: captures.appendingPathComponent(name + ".png"))
    }
    guard let macintoshMusic, let artworkRoot = Bundle.main.resourceURL?.appendingPathComponent("MacArtwork/lemmings") else {
      throw IntegrationFailure(message: "Missing prepared Mac fidelity assets")
    }
    let artwork = try ClassicMacArtwork(directory: artworkRoot)
    let interface = ClassicMacUserInterface(artwork: artwork)!
    try check(interface.counterGlyphs.prefix(10).allSatisfy { $0?.width == 6 && $0?.height == 9 }
      && interface.counterPanel?.width == 640, "Native counter bank did not decode")
    let renderer = MacInterfaceRenderer(interface: interface)
    let classicAssets = try ClassicMainDATAssets.load(from: Bundle.main.resourceURL!
      .appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
    let panelGraphics = classicAssets.panel!
    let classicPanel = makeImage(width: panelGraphics.width, height: panelGraphics.height,
      rgba: Array(panelGraphics.rgba(using: ClassicLemmingPalette.panelVGA)))!
    let digits = ReplayFrameCapture.image(size: CGSize(width: 520, height: 100)) {
      NSColor.black.setFill(); CGRect(x: 0, y: 0, width: 520, height: 100).fill()
      for (index, value) in ["0", "1", "99", "999", "∞"].enumerated() {
        _ = renderer.drawCounter(value, in: CGRect(x: index * 100 + 8, y: 18, width: 80, height: 36), panelScale: 4)
      }
    }!
    try write(digits, "counter-values")

    let mask = Data((0..<(320 * 96)).map { UInt8($0 / 320 >= 64 ? 1 : 0) })
    let classicTerrain = try ClassicDOSTerrain(width: 320, height: 96, solidMask: mask,
      steelMask: Data(repeating: 0, count: 320 * 96))
    let classicConfig = ClassicDOSConfiguration(totalLemmings: 10, requiredToSave: 10, timeLimitTicks: nil,
      initialReleaseRate: 50, entrances: [.init(x: 40, y: 20)],
      initialSkills: [.climber: 0, .floater: 1, .bomber: 99, .builder: 10], maximumX: 319, maximumY: 95)
    let classic = ClassicSession(simulation: try ClassicDOSSimulation(terrain: classicTerrain, configuration: classicConfig), width: 320, height: 96)
    var neoTerrain = try NeoLemmixTerrain(width: 320, height: 96)
    for x in 0..<320 { neoTerrain.setSolid(true, x: x, y: 64) }
    func neo(locked: Bool = false, allSkills: Bool = false) throws -> NeoLemmixSession {
      let skills: [NeoLemmixSkill: NeoLemmixSkillSupply] = allSkills
        ? Dictionary(uniqueKeysWithValues: NeoLemmixSkill.allCases.map { ($0, .finite(99)) })
        : [.walker: .infinite, .builder: .finite(999), .climber: .finite(1)]
      let config = try NeoLemmixConfiguration(totalLemmings: 10, requiredToSave: 10,
        spawnInterval: 50, spawnIntervalLocked: locked, entrances: [.init(id: 0, position: .init(x: 40, y: 20))], skills: skills)
      return NeoLemmixSession(simulation: try NeoLemmixSimulation(terrain: neoTerrain, configuration: config), width: 320, height: 96)
    }
    for (family, fixture) in [("classic", classic as any GameSession), ("neo", try neo()), ("neo-all", try neo(allSkills: true))] {
      for width in [640, 900, 1600] {
        let bar = PanelView(frame: CGRect(x: 0, y: 0, width: width, height: 80))
        bar.session = fixture; bar.interfaceArtwork = artwork; bar.isCRTSource = width == 640
        bar.panelImage = family == "classic" ? classicPanel : nil
        bar.frame.size.height = width == 640 ? 80 : bar.height(for: CGFloat(width), maximumScale: 3)
        let barHost = SpeedTestWindow(contentRect: bar.bounds, styleMask: [], backing: .buffered, defer: false)
        barHost.isReleasedWhenClosed = false
        barHost.contentView = bar
        var pressed: [PanelButton] = []
        bar.onButton = { pressed.append($0) }
        let controls = bar.accessibleControls(owner: bar).compactMap { $0 as? GameAccessibleElement }
        let before = controls.map { ($0.accessibilityLabel(), $0.accessibilityFrame()) }
        if width != 640 {
          let primary = controls.filter {
            let label = $0.accessibilityLabel()
            return label != L10n.text("Decrease fast speed") && label != L10n.text("Increase fast speed")
              && !TimelinePanelControls.Action.allCases.contains(where: { $0.label == label })
          }
          try check(primary.count == fixture.skills.count + 5, "Mac HUD lost a primary control")
          try check(primary.filter { $0.accessibilityLabel() == L10n.text("End run") }.count == 1,
            "Mac HUD repeated the end-run control")
          for (index, control) in primary.enumerated() {
            let frame = control.localFrame
            try check(frame.width >= 44 && frame.height >= 44 && bar.bounds.contains(frame),
              "Mac HUD control escaped the panel or fell below target size")
            try check(!primary.prefix(index).contains { $0.localFrame.intersects(frame) },
              "Mac HUD controls overlap")
            try check(!frame.intersects(bar.minimapBounds), "Mac HUD overlaps its minimap")
          }
          try check(bar.bounds.contains(bar.minimapBounds), "Mac HUD minimap escaped the panel")
        }
        for style in ClassicCounterStyle.allCases {
          bar.counterStyle = style
          let image = ReplayFrameCapture.image(size: bar.bounds.size) { bar.draw(bar.bounds) }!
          try write(image, "\(family)-\(width)-\(style.rawValue)")
          let elements = bar.accessibleControls(owner: bar).compactMap { $0 as? GameAccessibleElement }
          try check(elements.count == before.count, "Counter style changed the control count")
          for (element, previous) in zip(elements, before) {
            try check(element.accessibilityLabel() == previous.0 && element.accessibilityFrame() == previous.1,
              "Counter style changed an accessible name or target")
          }
          let climber = elements.first { $0.accessibilityLabel()?.lowercased().hasPrefix("climber,") == true }!
          let count = pressed.count
          try check(climber.accessibilityPerformPress() && pressed.count == count + 1, "Counter style blocked skill input")
          let point = CGPoint(x: climber.localFrame.midX, y: climber.localFrame.midY)
          bar.handleClick(at: point)
          try check(pressed.count == count + 2, "Counter style blocked the skill mouse target")
        }
        barHost.close()
      }
    }
    print("PASS native counter glyphs, 0/1/99/999/unlimited, Classic/Neo/21 skills, three sizes and stable accessible targets")

    guard let soundImage = BundledGameResources.macintoshSoundImage() else { throw IntegrationFailure(message: "Missing Mac sound image") }
    let volume = try ClassicHFSVolume(image: Data(contentsOf: soundImage))
    let original = ClassicMacSoundDecoder.sounds(in: try volume.resourceFork(named: "Lemmings")).first { $0.name == "MousePress" }!
    let sound = SoundEffectPlayer(voiceCount: 2)
    try sound.loadMacintoshSounds(imageURL: soundImage)
    let recorded = MacRateCapture(); sound.onPlay = { recorded.append($0, $1, $2) }
    sound.setVolume(0.5)
    for (index, rate) in [0, 1, 49, 50, 51, 52, 99].enumerated() {
      sound.playReleaseRate(rate, time: Double(index + 1))
      let clip = recorded.clips.last!
      let steps = Int(floor(Double(rate - 50) / 2))
      try check(clip.0 == original.floatSamples() && abs(clip.1 / original.sampleRate - pow(2, Double(steps) / 24)) < 0.000001,
        "Release-rate cue changed its source or native pitch")
      try check(abs(clip.2 - 0.3) < 0.000001, "Release-rate cue ignored effects volume")
    }
    sound.playReleaseRate(98, time: 7.001)
    try check(recorded.clips.count == 7, "Held rate cue bypassed its throttle")
    sound.setMuted(true); sound.playReleaseRate(90, time: 8)
    try check(recorded.clips.count == 7 && !sound.isRunning, "Muted rate cue escaped its silent fixture")
    let replay = sound.replayPlayer(); replay.setMuted(false)
    replay.onPlay = { recorded.append($0, $1, $2) }; replay.playReleaseRate(50, time: 9)
    try check(recorded.clips.count == 8 && recorded.clips.last!.0 == original.floatSamples(), "Replay lost its rate sample")

    effects.stop(); try effects.loadMacintoshSounds(imageURL: soundImage)
    let inputSound = MacRateCapture(); effects.onPlay = { inputSound.append($0, $1, $2) }
    effects.setVolume(0); effects.setMuted(false) // No engine is running; capture scheduling only.
    session = classic; panel.session = classic; phase = .playing
    handle(.rateUp)
    try check(classic.rate == 51 && inputSound.clips.count == 1, "Classic rate input did not schedule its native cue")
    classic.setRateLimit(maximum: true)
    handle(.rateUp)
    try check(classic.rate == 99 && inputSound.clips.count == 1, "Clamped rate input played a cue")
    installKeyboardShortcuts()
    try await Task.sleep(nanoseconds: 25_000_000)
    gameplayKeyboard?.rateLimit?(-1)
    try check(classic.rate == 50 && inputSound.clips.count == 2, "Keyboard rate limit lost its native cue")
    gameplayKeyboard?.rateLimit?(-1)
    try check(inputSound.clips.count == 2, "Unchanged keyboard limit played a cue")
    for locked in [false, true] {
      let fixture = try neo(locked: locked); session = fixture; panel.session = fixture
      effects.setMuted(true); effects.setMuted(false)
      handle(.rateDown)
      let before = inputSound.clips.count, oldRate = fixture.rate
      try check(pendingRateFeedback, "Neo rate input did not await its queued command")
      fixture.tick()
      // Reset timing through a fresh effects bank for deterministic scheduling checks.
      try await Task.sleep(nanoseconds: 25_000_000)
      completeRateFeedback(from: oldRate, session: fixture)
      try check(!pendingRateFeedback && inputSound.clips.count == before + (locked ? 0 : 1),
        "Queued or locked Neo rate input scheduled the wrong cue")
    }
    effects.setMuted(true)
    print("PASS original MousePress sample, 24-step octave pitches, volume/mute/throttle/replay and actual Classic/queued/locked Neo input")

    let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: macintoshMusic.root.appendingPathComponent("manifest.json"))) as! [String: Any]
    let songs = manifest["songs"] as! [[String: Any]]
    try check(songs.count == 31 && settingsOptions().music.contains(.macintoshMIDI), "Prepared Mac music was not offered")
    for song in songs {
      let url = macintoshMusic.root.appendingPathComponent(song["path"] as! String)
      let file = try AVAudioFile(forReading: url)
      try check(file.length == AVAudioFramePosition(song["frames"] as! Int) && file.processingFormat.sampleRate == 22050
        && file.processingFormat.channelCount == 2 && file.length > 22050,
        "Prepared Mac music changed length or channel layout")
      try check(try MusicLibrary.hash(url) == song["sha256"] as! String, "Mac music hash mismatch")
    }
    for title in [ClassicTitle.lemmings, .ohNoMoreLemmings, .xmasLemmings1991, .xmasLemmings1992, .holidayLemmings1993, .holidayLemmings1994] {
      guard let index = dataSets.firstIndex(where: { $0.set.title == title }) else { throw IntegrationFailure(message: "Missing Mac music campaign fixture: \(title); installed \(dataSets.map { String(describing: $0.set.title) })") }
      gamePicker.selectItem(at: index); fanPlaying = false; currentNxlvURL = nil
      picker.removeAllItems(); picker.addItems(withTitles: ["Test", "Test 2", "Test 3", "Test 4"])
      for level in 0..<4 {
        picker.selectItem(at: level); settings.music = .macintoshMIDI; levelMusic = nil
        arcadeRunID = UUID(); startedMusicIdentity = nil; applyAudioSettings(); playMusicForCurrentLevel()
        let expected = macintoshMusic.track(index: level, levelTitle: "", title: title)
        try check(soundtrack.currentURL == expected && soundtrack.isPlaying && soundtrack.muted && soundtrack.originalMix
          && !music.isRunning && !dj.isPlaying, "Mac source routed to the wrong soundtrack in \(title)")
        playMusicForCurrentLevel()
        try check(soundtrack.currentURL == expected, "Mac music refresh replaced its current song")
        soundtrack.suspendOutput(); try check(!soundtrack.isPlaying, "Mac track ignored pause")
        soundtrack.resumeOutput(); try check(soundtrack.isPlaying, "Mac track did not resume")
      }
    }
    try check(macintoshMusic.track(index: 0, levelTitle: "A Beast of a level", title: .lemmings)?.lastPathComponent == "beasti.m4a"
      && macintoshMusic.track(index: 0, levelTitle: "All the 6s (mariarti)", title: .lemmings) == nil,
      "Special Mac themes or explicit missing-theme fallback lost composition identity")
    gamePicker.selectItem(at: dataSets.firstIndex { $0.set.title == .lemmings }!)
    picker.selectItem(at: 0); arcadeRunID = UUID(); startedMusicIdentity = nil
    try testMusicTransitions()
    let recording = try recordingForCurrentLevel()
    let pausedSources: [ClassicMusicSource] = [.macintoshMIDI, .amigaModules, .adaptiveDJ,
      recording, .silent, .macintoshMIDI].compactMap { $0 }
    for explicitPause in [true, false] {
      settings.music = .silent; startedMusicIdentity = nil; levelMusic = nil
      music.stop(); soundtrack.stop(); dj.stop()
      for source in pausedSources {
        isPaused = true; userPausedMusic = explicitPause
        var updated = settings; updated.music = source; updated.pauseMusicBeatOnly = false
        apply(updated)
        try check(!music.isOutputRunning && !soundtrack.isPlaying && !dj.isPlaying,
          "Changing to \(source) restarted music during \(explicitPause ? "user" : "interruption") pause")
        isPaused = false; userPausedMusic = false
        try music.resumeOutput(); soundtrack.resumeOutput(); dj.resumeOutput()
        try check(music.isOutputRunning == (source == .amigaModules)
          && soundtrack.isPlaying == (source == .macintoshMIDI || source == recording)
          && dj.isPlaying == (source == .adaptiveDJ), "Paused source change did not resume \(source)")
      }
    }
    music.stop(); soundtrack.stop(); dj.stop()
    print("PASS music source changes retain user/interruption pause and resume the selected source")
    let l2 = try Lemmings2PlayWindow(root: BundledGameResources.lemmings2(), selection: .init(tribe: 0, level: 0), recordsCampaignProgress: false)
    try l2.testCollectionVisitAndRetry()
    try l2.testInitialMusicRouting(); l2.stop(); l2.close()
    let l3 = try Lemmings3PlayWindow(root: BundledGameResources.lemmings3(), selection: .init(tribe: .classic, level: 0), recordsCampaignProgress: false)
    try l3.testInitialMusicRouting(); l3.stop(); l3.close()
    print("PASS 31 lossless Mac files, all six campaigns, seasonal Mac cycle, special themes, pause/resume and native sequel routing")

    let oldWindow = GameScreen.shared.gameWindow
    let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [], backing: .buffered, defer: false)
    host.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
    GameScreen.shared.gameWindow = host
    defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = oldWindow }
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    func capturePage(_ name: String) throws {
      let root = host.contentView!; root.layoutSubtreeIfNeeded()
      let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
      root.displayIgnoringOpacity(root.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
      try bitmap.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent(name + ".png"))
    }
    let page = SettingsWindow(settings: ClassicSettings(), options: settingsOptions())
    page.show(); host.contentView!.layoutSubtreeIfNeeded()
    let graphics = descendants(host.contentView!).compactMap { $0 as? GameTabButton }.first { $0.title.lowercased() == "graphics" }!
    graphics.performClick(nil); host.contentView!.layoutSubtreeIfNeeded()
    let control = descendants(host.contentView!).compactMap { $0 as? GamePopUpButton }.first { $0.accessibilityLabel() == "Classic skill counters" }!
    try check(control.bounds.height >= 28 && !control.isHidden, "Counter preference lost its input target")
    try check(host.contentView!.hitTest(control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: host.contentView)) === control,
      "Counter preference mouse target was covered")
    control.performClick(nil); host.contentView!.layoutSubtreeIfNeeded(); try capturePage("counter-choices")
    let choice = descendants(host.contentView!).compactMap { $0 as? GameActionButton }.first { $0.title == "Original Macintosh" }!
    try check(choice.bounds.height >= 28, "Original counter choice lost its target")
    try check(host.contentView!.hitTest(choice.convert(CGPoint(x: choice.bounds.midX, y: choice.bounds.midY), to: host.contentView)) === choice,
      "Original counter choice mouse target was covered")
    choice.performClick(nil); try check(page.current.counterStyle == .macintosh, "Counter setting did not apply")
    try capturePage("graphics-mac-counters")
    let audio = descendants(host.contentView!).compactMap { $0 as? GameTabButton }.first { $0.title.lowercased() == "audio" }!
    audio.performClick(nil); host.contentView!.layoutSubtreeIfNeeded()
    let source = descendants(host.contentView!).compactMap { $0 as? GamePopUpButton }.first { $0.itemTitles.contains("Macintosh (original)") }!
    source.performClick(nil); host.contentView!.layoutSubtreeIfNeeded(); try capturePage("music-choices")
    descendants(host.contentView!).compactMap { $0 as? GameActionButton }.first { $0.title == "Macintosh (original)" }!.performClick(nil)
    try check(page.current.music == .macintoshMIDI, "Original Mac music setting did not apply")
    try capturePage("audio-mac-music")
    print("PASS rendered Graphics/Audio preferences, choice pages and input actions")
  }
}

@MainActor func validateRecordNavigation(_ levels: [ArcadeLevel], current: ArcadeLevel, owner: NSWindow, name: String) throws {
  guard let start = levels.firstIndex(where: { $0.boardID == current.boardID }), levels.count > 1 else {
    throw IntegrationFailure(message: name + " omitted its current level or unplayed neighbours")
  }
  let records = ArcadeStore.shared.records
  let oldSize = owner.contentView!.bounds.size
  defer { GameScreen.shared.dismissAll(); owner.setContentSize(oldSize) }
  let folder = URL(fileURLWithPath: ".build/menu-records-track-renders")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  for width in [900, 1600] {
    owner.setContentSize(CGSize(width: width, height: width == 900 ? 620 : 1000))
    ArcadeWindow.shared.showRecords(level: current, owner: owner, levels: levels)
    let view = ArcadeWindow.shared.arcadeView
    func render(_ suffix: String) throws {
      let image = ReplayFrameCapture.image(size: view.bounds.size) { view.draw(view.bounds) }!
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
        to: folder.appendingPathComponent("\(name)-\(suffix)-\(width).png"))
      if let font = view.font {
        for label in ["< Previous level", "Next level >"] {
          try check(font.width(of: MacInterfaceRenderer.menuText(label), face: .small, scale: 1) <= 220,
            name + " navigation caption exceeds its bitmap button")
        }
      }
      let frames = view.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }.map(\.localFrame)
      try check(frames.allSatisfy { view.bounds.contains($0) }, name + " clipped a records input target")
    }
    try render("current")
    let direction = start + 1 < levels.count ? 1 : -1
    let label = direction == 1 ? "Next level >" : "< Previous level"
    guard let action = view.accessibilityChildren()!.compactMap({ $0 as? GameAccessibleElement }).first(where: { $0.accessibilityLabel() == label }) else {
      throw IntegrationFailure(message: name + " disabled an available neighbour")
    }
    let centre = CGPoint(x: action.localFrame.midX, y: action.localFrame.midY)
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: view.convert(centre, to: nil), modifierFlags: [], timestamp: 1,
      windowNumber: owner.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    view.mouseDown(with: click)
    try check(view.level?.boardID == levels[start + direction].boardID, name + " Records mouse action did not change levels")
    try render("adjacent")
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: owner.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
      isARepeat: false, keyCode: direction == 1 ? 123 : 124)!
    view.keyDown(with: event)
    try check(view.level?.boardID == current.boardID, name + " Records arrow key did not return to the current level")
    view.level = levels.first; try render("first")
    try check(!view.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }.contains { $0.accessibilityLabel() == "< Previous level" }, name + " first level retained an active Previous target")
    view.level = levels.last; try render("last")
    try check(!view.accessibilityChildren()!.compactMap { $0 as? GameAccessibleElement }.contains { $0.accessibilityLabel() == "Next level >" }, name + " last level retained an active Next target")
    try check(ArcadeStore.shared.records == records, name + " records browsing changed progression or turn ownership")
    GameScreen.shared.dismissAll()
  }
  print("PASS " + name + " ordered Records neighbours, unplayed boards, pointer/key actions and disabled endpoints at compact/large sizes")
}

@MainActor func testRecordNavigationAndTrackNotice() throws {
  let previous = ArcadeStore.shared
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("records-track-\(UUID())")
  ArcadeStore.shared = ArcadeStore(file: directory.appendingPathComponent("records.json"), bundledProofs: nil)
  defer { GameScreen.shared.dismissAll(); ArcadeStore.shared = previous; try? FileManager.default.removeItem(at: directory) }
  let owner = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620), styleMask: [], backing: .buffered, defer: false)
  for engine in ["lemmings", "lemmings2", "lemmings3", "neolemmix"] {
    let c = TrolleyConditions(gameID: engine, packID: "pack", levelID: "0", levelFingerprint: "current", rulesetVersion: "test", physicsMode: "test",
      population: 1, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 60)
    let level = ArcadeLevel(id: engine, title: "Zebra first", game: engine, rules: "test", total: 1, required: 1, conditions: c)
    let choices = RecordLevelNavigation.levels(current: level, entries: [("0", "Zebra first"), ("1", "Apple second"), ("2", "Banana third")])
    try check(choices.map(\.title) == ["Zebra first", "Apple second", "Banana third"] && choices[0] == level && choices[1].conditions == nil,
      engine + " navigation sorted by name or fabricated an unplayed verified board")
    try validateRecordNavigation(choices, current: level, owner: owner, name: engine + "-unplayed")
  }
  guard let root = Bundle.main.resourceURL?.appendingPathComponent("Music"), let catalogue = SoundtrackCatalogue.load(at: root),
        let track = catalogue.track(id: "classic.awesome"), let variant = track.variants.first(where: { $0.port == "amiga" && $0.quality == "native-module" }) else {
    throw IntegrationFailure(message: "Now Playing catalogue fixture missing")
  }
  let metadata = PlayingTrackMetadata.track(url: root.appendingPathComponent(variant.path), fallbackTitle: "Wrong filename")
  try check(metadata.title == track.title && metadata.soundtrack.contains("Lemmings") && metadata.soundtrack.contains("Amiga"),
    "Now Playing did not resolve composition title and soundtrack")
  let mac = PlayingTrackMetadata.track(url: Bundle.main.resourceURL!.appendingPathComponent("MacMusic/classic/awesome.m4a"))
  try check(mac.title == track.title && mac.soundtrack == "Lemmings - Macintosh (original)",
    "The Macintosh bank did not identify its title and soundtrack")
  let remix = track.variants.first { $0.remix != "original" }!
  let remixed = PlayingTrackMetadata.track(url: root.appendingPathComponent(remix.path))
  try check(remixed.title == track.title && remixed.soundtrack != metadata.soundtrack, "A soundtrack change kept the old source caption")
  let keyboard = GameplayKeyboard(window: owner)
  keyboard.active = { true }; keyboard.navigationAvailable = { true }; keyboard.mainMenu = {}
  var selected: PlayingTrack? = metadata
  keyboard.playingTrack = { selected }
  let folder = URL(fileURLWithPath: ".build/menu-records-track-renders")
  for width in [640, 900, 1600] {
    owner.setContentSize(CGSize(width: width, height: 620))
    selected = nil; keyboard.refreshNavigationControl(at: 90)
    selected = metadata; keyboard.refreshNavigationControl(at: 100)
    let notice = owner.contentView!.subviews.compactMap { $0 as? NowPlayingNotice }.first!
    try check(notice.artworkOpacity == 0, "Now Playing appeared abruptly")
    keyboard.refreshNavigationControl(at: 100.175)
    try check(abs(notice.artworkOpacity - 0.5) < 0.01, "Now Playing did not fade in smoothly")
    keyboard.refreshNavigationControl(at: 100.35)
    try check(abs(notice.artworkOpacity - 1) < 0.01, "Now Playing never reached full opacity")
    try check(!notice.isHidden && notice.track == metadata && notice.hitTest(.zero) == nil && owner.contentView!.bounds.contains(notice.frame),
      "Now Playing was missing, clipped or intercepted gameplay")
    let image = ReplayFrameCapture.image(size: notice.bounds.size) { notice.draw(notice.bounds) }!
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("track-\(width).png"))
    try check(notice.accessibilityLabel()?.contains(metadata.title) == true && notice.accessibilityLabel()?.contains(metadata.soundtrack) == true,
      "Now Playing omitted accessible song/source names")
    let creditEnd = 100 + notice.displayDuration
    keyboard.refreshNavigationControl(at: creditEnd - 0.25)
    try check(abs(notice.artworkOpacity - 0.5) < 0.01, "Now Playing did not fade after its reading period")
    keyboard.refreshNavigationControl(at: creditEnd + 0.5)
    try check(notice.isHidden, "Now Playing remained visible")
    keyboard.refreshNavigationControl(at: creditEnd + 1.5)
    try check(notice.isHidden, "The same track repeatedly reopened its notice")
    selected = remixed; keyboard.refreshNavigationControl(at: creditEnd + 2.5)
    try check(!notice.isHidden && notice.track == remixed, "Changing soundtrack did not replace the notice")
    keyboard.showSongInfo = { false }; keyboard.refreshNavigationControl(at: creditEnd + 2.6)
    try check(notice.isHidden && notice.track == nil && !notice.isAccessibilityElement(),
      "Disabled song info retained a notice or accessible stale title")
    keyboard.showSongInfo = { true }; keyboard.refreshNavigationControl(at: creditEnd + 2.7)
    try check(!notice.isHidden && notice.artworkOpacity == 0, "Enabling song info missed the gentle fade-in")
    let renewedEnd = creditEnd + 2.7 + notice.displayDuration
    keyboard.navigationReduceMotion = { true }; keyboard.refreshNavigationControl(at: renewedEnd - 0.45)
    try check(!notice.isHidden && notice.artworkOpacity == 1, "Reduced motion animated the notice")
    keyboard.refreshNavigationControl(at: renewedEnd + 0.3)
    try check(notice.isHidden, "Reduced motion prevented expiry")
    selected = nil; keyboard.refreshNavigationControl(at: renewedEnd + 1.3)
    try check(notice.isHidden && notice.track == nil, "Silent music retained a stale title")
    keyboard.navigationReduceMotion = { false }
  }
  keyboard.removeNavigationControl()
  print("PASS catalogue song/source names, variant changes, Now Playing bitmap renders, expiry, accessibility, silence and pointer pass-through")
}

@MainActor private func testLevelSkipBadges() throws {
  let size = CGSize(width: 1440, height: 300)
  let image = ReplayFrameCapture.image(size: size) {
    NSColor.darkGray.setFill(); CGRect(origin: .zero, size: size).fill()
    for (column, active) in [nil, PrecisionZoomKind.zoom, .superzoom].enumerated() {
      for (row, count) in [0, 4, 123].enumerated() {
        let status = PrecisionZoomStatus(superzoom: count, skips: count, extraSkills: count, active: active, isEmpty: false)
        precondition(status.accessibility.contains("\(count) Level Skips"))
        let drawn = status.draw(at: CGPoint(x: 12 + column * 480, y: 12 + row * 96), scale: 2)
        precondition(drawn == status.size(scale: 2) && drawn.height == 64 && drawn.width < 460)
      }
    }
  }!
  let folder = URL(fileURLWithPath: ".build/skip-ui")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("resource-badges.png"))
  print("PASS nine native reward icon/count renders, active states, accessible balances and geometry")
}

@MainActor private func checkCompactResultActions(_ view: ArcadeView) throws {
  guard [.result, .earnedRewards, .achievement].contains(view.mode) else { return }
  let elements = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
  let scale = min(GamePageLayout.scale(in: view.bounds.size), view.bounds.height / view.pageContentHeight)
  let offset = CGPoint(x: (view.bounds.width - 1120 * scale) / 2, y: (view.bounds.height - max(720, view.pageContentHeight) * scale) / 2 + max(0, 720 - view.pageContentHeight) * scale)
  func logical(_ rect: CGRect) -> CGRect {
    CGRect(x: (rect.minX - offset.x) / scale, y: (rect.minY - offset.y) / scale, width: rect.width / scale, height: rect.height / scale)
  }
  let controls = elements.filter { $0.accessibilityRole() == .button }.map { ($0.accessibilityLabel() ?? "", logical($0.localFrame)) }
  let footerY: CGFloat
  switch view.mode {
  case .result: footerY = view.resultActionsY
  case .earnedRewards: footerY = view.earnedRewardsFooterY
  default: footerY = view.achievementFooterY
  }
  for y in [footerY, footerY - 52] {
    let row = controls.filter { abs($0.1.minY - y) < 0.5 }.sorted { $0.1.minX < $1.1.minX }
    guard !row.isEmpty else { continue }
    try check(abs(row.first!.1.minX - 64) < 0.5 && abs(row.last!.1.maxX - 1056) < 0.5, "End-of-level row has an empty edge slot")
    for index in 1..<row.count {
      try check(abs(row[index].1.minX - row[index - 1].1.maxX - 16) < 1, "End-of-level row has a navigation hole")
    }
  }
  let bottomInset = view.pageContentHeight - (footerY + 48)
  if view.mode == .result {
    try check(bottomInset == 52 && controls.contains { abs($0.1.maxY - (footerY + 48)) < 0.5 },
      "The result footer lost its action row or status margin")
  } else {
    try check(bottomInset == 38, "The reward footer changed its bottom margin")
  }
  if view.mode == .earnedRewards {
    let lastReason = elements.filter { entry in view.savedEarnedRewards.contains { $0.reason == entry.accessibilityLabel() } }.map { logical($0.localFrame).maxY }.max()!
    try check(footerY - lastReason <= 78, "Reward actions are detached from their content")
  }
}

@MainActor private func testPerkEarningStars() throws {
  let previous = ArcadeStore.shared
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("perk-stars-\(UUID())")
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620), styleMask: [], backing: .buffered, defer: false)
  defer { GameScreen.shared.dismissAll(); ArcadeStore.shared = previous; try? FileManager.default.removeItem(at: directory) }
  for before in [1, 2] {
    let store = ArcadeStore(file: directory.appendingPathComponent("\(before).json"), bundledProofs: nil)
    ArcadeStore.shared = store
    let owner = store.records.activeProfileID
    func level(_ number: Int) -> ArcadeLevel {
      let conditions = TrolleyConditions(gameID: "lemmings", packID: "perk-stars", levelID: "\(number)", levelFingerprint: "\(number)", rulesetVersion: "test", physicsMode: "test", population: 3, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 60)
      return .init(id: "\(number)", title: "Free Zoom", game: "lemmings", rules: "test", total: 3, required: 1, conditions: conditions)
    }
    for number in 0..<2 {
      try store.acceptMaximum(.init(value: 3, status: .verified, source: "Perk test", date: Date(), buildVersion: "test"), conditions: level(number).conditions!, assisted: false)
    }
    _ = store.record(.init(profileID: owner, level: level(0), saved: before, didWin: true, skills: [:], seconds: 10, telemetry: .init(released: 3)))!
    let report = store.record(.init(profileID: owner, level: level(1), saved: 3, didWin: true, skills: [:], seconds: 10, telemetry: .init(released: 3)))!
    ArcadeWindow.shared.showResult(report, owner: host, retry: {}, next: {}, replay: { _ in })
    let view = ArcadeWindow.shared.arcadeView
    view.finishCelebration()
    try check(view.celebration?.careerBefore.stars == before && view.earnedPerks.isEmpty,
      "Career stars still earned basic Zoom currency")
    for star in 0...3 {
      view.revealedStars = star
      try check(view.earnedPerks.isEmpty && view.perkCounters.allSatisfy { $0.name != "Zoom" },
        "A star stamp revealed obsolete Zoom currency")
    }
    view.finishCelebration(); host.contentView?.layoutSubtreeIfNeeded()
    let image = ReplayFrameCapture.image(size: view.bounds.size) { ReplayFrameCapture.draw(view, in: view.bounds) }!
    let folder = URL(fileURLWithPath: ".build/earned-reward-renders")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("free-zoom-career-\(before).png"))
    try checkCompactResultActions(view)
    let children = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
    try check(!children.contains { $0.accessibilityLabel()?.hasPrefix("Zoom ") == true
      || $0.accessibilityLabel() == "+1 ZOOM" }, "Result retained basic Zoom currency")

  }
  print("PASS career stars and result stamps do not advertise basic Zoom currency")
}

@MainActor private func testEarnedRewardPresentation() async throws {
  let previous = ArcadeStore.shared
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("earned-rewards-\(UUID())")
  let folder = URL(fileURLWithPath: ".build/earned-reward-renders")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let host = SpeedTestWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620), styleMask: [], backing: .buffered, defer: false)
  defer { GameScreen.shared.dismissAll(); ArcadeStore.shared = previous; try? FileManager.default.removeItem(at: directory) }
  func capture(_ name: String, settled: Bool = true) throws -> [GameAccessibleElement] {
    host.contentView?.layoutSubtreeIfNeeded()
    let view = ArcadeWindow.shared.arcadeView
    view.layoutSubtreeIfNeeded()
    if settled && view.mode == .result { view.finishCelebration() }
    let image = ReplayFrameCapture.image(size: view.bounds.size) { ReplayFrameCapture.draw(view, in: view.bounds) }!
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    try checkCompactResultActions(view)
    let children = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
    try check(children.allSatisfy { view.bounds.contains($0.localFrame) }, "Reward text or input target was clipped: " + name)
    let controls = children.filter { $0.accessibilityRole() == .button }
    for (index, control) in controls.enumerated() {
      try check(controls.dropFirst(index + 1).allSatisfy { !control.localFrame.intersects($0.localFrame) }, "Reward controls overlap: " + name)
    }
    return children
  }
  func level(_ engine: String, _ number: Int) -> ArcadeLevel {
    let c = TrolleyConditions(gameID: engine, packID: "earned-rewards", levelID: "level-\(number)",
      levelFingerprint: "reward-\(number)", rulesetVersion: "test", physicsMode: "test", population: 1,
      rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 60)
    let title = engine == "lemmings3" && number == 2
      ? "A long level title keeps every word visible while the reward cards move down and paginate below it without covering the earning reasons or the navigation controls"
      : "Reward lesson \(number)"
    return .init(id: c.levelID, title: title, game: engine, rules: "test", total: 1, required: 1, conditions: c)
  }
  for engine in ["lemmings", "lemmings2", "lemmings3"] {
    for mode in 0..<3 {
      let defaultsName = "earned-rewards-\(UUID())"
      let defaults = UserDefaults(suiteName: defaultsName)!
      defer { defaults.removePersistentDomain(forName: defaultsName) }
      let store = ArcadeStore(file: directory.appendingPathComponent("\(engine)-\(mode).json"), bundledProofs: nil, defaults: defaults)
      ArcadeStore.shared = store
      let owner = store.records.activeProfileID
      if mode > 0 {
        let guest = store.addProfile(initials: "PAL", portrait: 2, select: false)!
        store.toggleSessionProfile(guest.id)
        store.turnPolicy = mode == 1 ? .everyLevel : .atFirstFail
      }
      var report: ArcadeReport!
      for number in 0..<3 {
        try store.acceptMaximum(.init(value: 1, status: .verified, source: "Reward test",
          date: Date(timeIntervalSince1970: 500), buildVersion: "test"), conditions: level(engine, number).conditions!, assisted: false)
        report = store.record(.init(profileID: owner, level: level(engine, number), saved: 1, didWin: true,
          skills: [:], seconds: 10, telemetry: .init(released: 1)))!
      }
      let celebration = TrolleyCelebration(report: report, history: store.records.trolley)
      let rewards = ResultAwards.earnedRewards(report: report, celebration: celebration)
      try check(celebration.newAwards.contains { $0.award == .targetApprentice }, "Reward fixture did not earn its named career milestone")
      try check(!rewards.contains { $0.title == "+1 ZOOM" }, "Free Zoom still appeared as an earned currency")
      try check(rewards.contains { $0.title == "+1 SUPERZOOM" && $0.reason.contains("2 to 3") && $0.reason.contains("distinct") }, "Superzoom award lacks its reason")
      try check(rewards.contains { $0.title == "+1 LEVEL SKIP" && $0.reason.contains("without rewind, undo or a bonus skill") }, "Skip award lacks its reason")
      try check(rewards.contains { $0.title == "EVERYONE HOME" && $0.reason.contains("all 1") }, "Level award lacks the achieved rescue")
      try check(celebration.newAwards.allSatisfy { award in rewards.contains { $0.title == award.award.title && $0.reason == award.award.detail } }, "A new named career award was hidden behind a count")
      var next = 0, retries = 0
      ArcadeWindow.shared.showResult(report, owner: host, retry: { retries += 1 }, next: { next += 1 }, replay: { _ in })
      let view = ArcadeWindow.shared.arcadeView
      try check(view.mode == .result && view.celebratesNewRewards, "Saved \(engine) result did not start its own reward celebration")
      try check(view.earnedPerks.map { $0.title } == ["+1 SUPERZOOM", "+1 LEVEL SKIP"], "Result hid a new spendable perk or retained Zoom currency")
      let balanceBefore = store.records.levelSkips(profileID: owner).available
      view.startCelebration(reduceMotion: false)
      _ = try capture("\(engine)-\(mode)-stars-0", settled: false)
      try check(view.earnedPerks.allSatisfy { !view.perkIsRevealed($0) }, "Perks appeared before their earning stars")
      for _ in 0..<100 where view.celebrationTask != nil || view.perkGlowTask != nil { try await Task.sleep(nanoseconds: 20_000_000) }
      try check(view.mode == .result && view.celebrationTask == nil && view.earnedPerks.allSatisfy { view.perkIsRevealed($0) }, "Star celebration did not reveal every new perk on the result")
      try check(view.glowingPerks.isEmpty && view.perkGlowAmount == 0, "Passive count glow did not settle")
      try check(next == 0 && retries == 0 && store.playingProfileID == owner && store.records.levelSkips(profileID: owner).available == balanceBefore, "Perk celebration changed ownership, progression or balances")
      for width in [640, 900, 1600] {
        host.setContentSize(CGSize(width: width, height: width == 640 ? 480 : width == 900 ? 620 : 1000))
        for star in 0...3 {
          view.revealedStars = star; view.stampedStar = star == 0 ? nil : star
          view.glowingPerks = Set(view.earnedPerks.filter { $0.star == star }.map(\.kind))
          view.perkGlowAmount = view.glowingPerks.isEmpty ? 0 : 1
          _ = try capture("\(engine)-\(mode)-\(width)-stars-\(star)", settled: false)
          try check(view.earnedPerks.allSatisfy { view.perkIsRevealed($0) == (star >= $0.star) }, "Perk reveal does not match the earning star")
          try check(view.perkCounters.map(\.value) == (star == 3 ? [1, 1, 0] : [0, 0, 0]), "Superzoom and skip balances changed before or after the earning star")
        }
        view.finishCelebration()
      }
      view.startCelebration(reduceMotion: true)
      try check(view.earnedPerks.allSatisfy { view.perkIsRevealed($0) } && view.stampedStar == nil && view.glowingPerks.isEmpty && view.perkGlowTask == nil, "Reduced motion hid a count or started a glow")
      view.showEarnedRewards()
      for width in [640, 900, 1600] {
        host.setContentSize(CGSize(width: width, height: width == 640 ? 480 : width == 900 ? 620 : 1000))
        view.earnedRewardPage = 0
        var shown: [String] = []
        for index in view.earnedRewardPages.indices {
          view.earnedRewardPage = index
          let children = try capture("\(engine)-\(mode)-\(width)-page-\(index)")
          shown += children.compactMap { $0.accessibilityLabel() }
        }
        try check(rewards.allSatisfy { shown.contains($0.title) && shown.contains($0.reason) }, "A reward or reason was omitted from the receipt pages")
      }
      view.earnedRewardPage = 0
      _ = try capture("\(engine)-\(mode)-input")
      // Gameplay shortcuts cannot spend rewards, replay, retry or pass a turn from this page.
      for key in ["r", "k", "n", "v", "p"] {
        view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: host.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
      }
      try check(next == 0 && retries == 0 && store.playingProfileID == owner && view.mode == .earnedRewards, "Reward receipt triggered a gameplay action or handover")
      let pages = view.earnedRewardPages.count
      for _ in 0..<pages {
        let children = try capture("\(engine)-\(mode)-activation-\(view.earnedRewardPage)")
        let title = view.earnedRewardPage + 1 < pages ? "Next rewards" : "View result"
        let control = children.first { $0.accessibilityLabel() == title }!
        if mode == 0 {
          view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
            windowNumber: host.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
        } else if mode == 1 { try check(control.accessibilityPerformPress(), "Reward receipt accessible action failed") }
        else {
          let point = view.convert(CGPoint(x: control.localFrame.midX, y: control.localFrame.midY), to: nil)
          view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
            windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
      }
      try check(view.mode == .result && next == 0 && retries == 0 && store.playingProfileID == owner, "Acknowledging awards advanced the game or changed the attempt owner")
      _ = try capture("\(engine)-\(mode)-result")
      let receiptLabel = L10n.text("Rewards earned (\(view.savedEarnedRewards.count)) >")
      let link = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityRole() == .button && $0.accessibilityLabel() == receiptLabel }
      try check(link?.accessibilityPerformPress() == true && view.mode == .earnedRewards, "Result cannot reopen the reward reasons")
      view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
        windowNumber: host.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
      try check(view.mode == .result && view.celebrationTask == nil && view.revealedStars == 3, "Returning from rewards replayed or hid the star celebration")
      ArcadeWindow.shared.showResult(report, owner: host, retry: {}, next: {}, replay: { _ in })
      try check(view.mode == .result && !view.celebratesNewRewards && view.earnedPerks.allSatisfy { view.perkIsRevealed($0) }, "The same saved result announced its perks twice")
      let repeatReport = store.record(.init(profileID: owner, level: level(engine, 2), saved: 1, didWin: true,
        skills: [:], seconds: 10, telemetry: .init(released: 1)))!
      let repeated = ResultAwards.earnedRewards(report: repeatReport, celebration: .init(report: repeatReport, history: store.records.trolley))
      try check(repeated.isEmpty, "A repeated clear fabricated an award")
      let preview = store.previewReport(for: .init(profileID: owner, level: level(engine, 3), saved: 1, didWin: true,
        skills: [:], seconds: 10, telemetry: .init(released: 1)))!
      ArcadeWindow.shared.showResult(preview, owner: host, retry: {}, next: {}, replay: { _ in })
      try check(view.mode == .result && view.savedEarnedRewards.isEmpty, "An unsaved preview claimed earned rewards")
      _ = try capture("\(engine)-\(mode)-preview")
      let singleConditions = TrolleyConditions(gameID: engine, packID: "earned-rewards", levelID: "single", levelFingerprint: "single", rulesetVersion: "test", physicsMode: "test", population: 10, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 60)
      let singleLevel = ArcadeLevel(id: "single", title: "One award", game: engine, rules: "test", total: 10, required: 1, conditions: singleConditions)
      let single = store.record(.init(profileID: owner, level: singleLevel, saved: 1, didWin: true, skills: ["builder": 1, "digger": 1], seconds: 10))!
      ArcadeWindow.shared.showResult(single, owner: host, retry: {}, next: {}, replay: { _ in })
      try check(view.mode == .result && view.savedEarnedRewards.count == 1 && view.earnedPerks.isEmpty, "Single award fixture fabricated a perk")
      view.showEarnedRewards()
      _ = try capture("\(engine)-\(mode)-single-reward")
      try check((view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.filter { $0.accessibilityRole() == .button }.count == 1, "One-page reward receipt reserved a second action slot")
      let rewound = store.record(.init(profileID: owner, level: level(engine, 4), saved: 1, didWin: true,
        skills: [:], seconds: 10, assisted: true, telemetry: .init(released: 1, rewindCount: 1)))!
      let assisted = ResultAwards.earnedRewards(report: rewound, celebration: .init(report: rewound, history: store.records.trolley))
      try check(!assisted.contains { $0.title.hasPrefix("+") }, "A rewound clear announced spendable rewards")
      GameScreen.shared.dismissAll(); store.endHotSeat()
    }
  }
  print("PASS passive perk counts and brief glow: automatic once, reduced motion, actual award names and reasons, Classic/L2/L3, solo/both Hot Seat rules, three sizes, all page targets, mouse/keyboard/accessibility, no turn advance, repeats/previews/rewind guards")
}

@MainActor func validatePauseSkipPage(_ page: NSView, owner: NSWindow, name: String, enabled: Bool) throws {
  let folder = URL(fileURLWithPath: ".build/level-skip-pause")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  for size in [CGSize(width: 640, height: 480), .init(width: 900, height: 620), .init(width: 1440, height: 1000), .init(width: 1920, height: 1080)] {
    owner.setContentSize(size); owner.contentView!.layoutSubtreeIfNeeded()
    let controls = pauseSkipButtons(in: page)
    guard let skip = controls.first(where: { $0.title.hasPrefix("Skip level") || $0.title.hasPrefix("Skip as") }) else {
      throw IntegrationFailure(message: name + " pause omitted Skip")
    }
    try checkGameplayQuickControl(skip.isEnabled == enabled, name + " pause skip has wrong enabled state")
    if enabled {
      let point = skip.convert(CGPoint(x: skip.bounds.midX, y: skip.bounds.midY), to: page)
      try checkGameplayQuickControl(page.hitTest(point) === skip, name + " Skip lost its mouse target")
    }
    let frame = skip.convert(skip.bounds, to: owner.contentView!)
    try checkGameplayQuickControl(owner.contentView!.bounds.contains(frame) && frame.height >= 44,
      name + " pause skip is outside its visible target")
    let root = owner.contentView!
    func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
    invalidate(root)
    let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.displayIgnoringOpacity(root.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + "-\(Int(size.width)).png"))
  }
}

@MainActor func pauseSkipButtons(in root: NSView) -> [NSButton] {
  (root as? NSButton).map { [$0] } ?? root.subviews.flatMap { pauseSkipButtons(in: $0) }
}

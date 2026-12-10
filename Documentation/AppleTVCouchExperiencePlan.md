# Apple TV couch experience implementation plan

**Goal**

Let a player start, learn, recover, share and resume a game from the couch with
the Siri Remote.

**Design**

Use native tvOS focus for screens and controls. Use the existing pointer for
aiming in a level. Keep the game state, command handling, saves and turn
ownership in the shared frontend. Build each step into the normal Store app
entry point and use the existing stone controls and bitmap renderers.

**Baseline**

The current app has pointer aiming, native menu focus, a full Game controls
page, a shared Continue resolver and a paused Hot Seat handover. First launch
asks for initials before play. Top Shelf opens Home. The parity register
distinguishes source and offscreen evidence from physical TV acceptance.
[Current parity](PlatformFeatureParity.md) ·
[TV parity evidence](../Apps/UltimateLemmingsTV/IOSParity.md)

## Player experience and scope

I open the game and press Select on **Play Introduction**. A short playable
moment teaches me to aim, assign and pause. I pick a skill while the map is
still visible. If I miss, I get back to a useful position quickly. Later, I
pass the remote to the next player. Tomorrow, **Resume** tells us where we
left off and whose turn it is.

- Use Siri Remote touch and click-only input for the entire play loop. Keep
  controller shortcuts and remapping available.
- Keep the same engine rules and save identities across Classic, Lemmings 2,
  Lemmings 3 and supported NeoLemmix. Offer actions when the session supports
  them. Exercise shared flows on Mac, iPhone, iPad and Duo when they change.
- Keep the TV effects budget. Reuse art, sound cues and animations within that
  budget. Respect Reduce Motion, reduced flashes, VoiceOver and per-player settings.
- Keep public web addresses and other platforms' release copy out of the TV app.
  Keep private transfer addresses inside player-started import, backup and export flows.
- Complete Steps 1 and 2 as the first playable slice. Apply Step 5's readability
  checks from that slice onward. Complete Steps 3 and 4 before adding the
  Top Shelf shortcut. Keep a separate regression check for each step.

## 1. Make remote input and focus predictable

**Player outcome**

Direction moves focus in a menu and aims in a level. Returning to a screen
puts focus where I left it. One press produces one visible result.

**Code and checks**

[TV gameplay controls](../Sources/LemmingsMobileUI/MobileTVGameControls.swift) ·
[TV controller input](../Sources/LemmingsMobileUI/MobileTVControllerInput.swift) ·
[Library navigation](../Sources/LemmingsMobileUI/MobileLibraryViewController.swift) ·
[Navigation regressions](../Tests/LemmingsMobileUITests/MobileNavigationRecoveryTests.swift)

- [ ] Trace Home → Play → level preview → play → pause → settings → play.
  Record the owner of input and the focused action at each boundary.
- [ ] Add a regression for a held Select across each boundary. Assert one
  action per fresh press and zero assignments while a menu owns focus.
- [ ] Keep native focus on interactive screens. Restore the same action ID
  after Back, modal dismissal or a redraw. If it disappears, move to the
  closest enabled item in the same group or to Back when the group is empty.
- [ ] Restore aim when the playfield regains input. Use the existing neutral
  gate when switching routes or input devices. Freeze play when the active
  controller disconnects and give the Siri Remote a clear Resume action.
- [ ] Verify touch movement, ring clicks, Back and Play/Pause on the remote
  routes. Verify native focus in the Lemmings 3 tool-direction picker.

**Delight**

Focus lands where the player expects. The pointer is waiting where they left it.

## 2. Put skills and rewind next to the playfield

**Player outcome**

I can pause over a crowd, switch skills, and assign to the same lemming. I can
rewind without opening another page.

**Code and checks**

[TV game controls](../Sources/LemmingsMobileUI/MobileTVGameControls.swift) ·
[TV pointer](../Sources/LemmingsMobileUI/MobileTVPointer.swift) ·
[Target lock](../Sources/LemmingsTVCore/TVTargetLock.swift) ·
[Rewind and gameplay](../Sources/LemmingsMobileUI/MobileGameViewController.swift) ·
[TV selection tests](../Tests/LemmingsMobileUITests/MobileTVSelectionTests.swift)

- [ ] Capture a baseline for the button presses and time needed to select a
  skill and rewind. Use a crowd with overlapping lemmings and a missed assignment.
- [ ] Open a focused stone strip over the frozen playfield when Back opens
  pause. Give it one primary action, **Resume**. Put **Rewind** one Left
  press away when supported. Put **Skills** and **More controls** on the same
  strip. Keep camera, targeting, speed, replay, hint and engine-specific
  commands reachable through the existing control paths.
- [ ] Let **Skills** reveal a row of focusable skill slots while keeping the
  map visible. Start on the selected skill. Show supplies and page through
  long banks. A depleted slot must stay distinguishable from a focused slot.
- [ ] On Select, apply the skill choice and return to paused aiming without
  assigning. Preserve the pointer and actor ID. Recheck eligibility for the
  new skill. If the actor has moved out of range or disappeared, clear the
  highlight and require fresh aim. Assign only on a new Select press.
- [ ] Route Rewind through the existing seek command. Keep the level paused
  while the seek runs and after it finishes. Retain the strip and its focus.
  Make subsequent presses use the existing queued rewind policy. Close the
  strip with Back to stay paused for aiming. Choose **Resume** to start the clock.
- [ ] Test the state transitions. Back from live play opens the strip. Back
  from a child panel returns to the same strip action. Back closes an
  ordinary pause to its entry state, running or planning. Ready, interruption
  and rewind keep their explicit resume rules. Verify no carried input selects
  or assigns twice.
- [ ] Verify exact paused ticks, target IDs and undo state in all four engines.
  Cover crowded, ineligible, offscreen and missing actors, read-only replay,
  empty skills, long skill banks, L2 Fan and the L3 direction picker.

**Delight**

The lemming stays in view while I decide. A short existing assignment cue
confirms the move. Rewind shows the rescue plan coming back together where
the device budget and motion settings permit.

## 3. Start with play and make Resume trustworthy

**Player outcome**

The first highlighted action gets me into a puzzle. Later, the first
highlighted action takes me back to the run I can actually continue.

**Code and checks**

[First launch and first level](../Sources/LemmingsMobileUI/MobileWelcomePages.swift) ·
[Home continuation](../Sources/LemmingsMobileUI/MobileLibraryHome.swift) ·
[Continue resolver](../Sources/LemmingsMobileCore/ContinueResolver.swift) ·
[First-player artwork](../Sources/LemmingsGameArt/MobileCareerArt.swift)

- [ ] Put **Play Introduction** in focus on fresh Store installs with the
  bundled pack ready. Keep **Cloud Saves** reachable for returning players.
  If the game data is missing or still loading, show the actual state and
  keep the current focus. Offer **Game Data** when the player can act.
- [ ] Start the level under the existing local starter profile. Save that
  profile before play. Let players edit its name and portrait later without
  changing its ID or moving its progress. Defer optional consent. Preserve
  any recovering profile and its records if cloud discovery finishes late.
  If a new attempt is open, defer the recovery choice until the player
  returns to Home. Preserve the current attempt during that choice.
- [ ] Introduce one instruction at a time on the first suitable level.
  Reveal aim, assign and pause prompts as those actions become relevant.
  Clear each prompt when the player acts. Make the sequence skippable and
  keep **Controls Help** available. Keep prompts specific to the active input.
- [ ] Use the existing resolver for Home. Keep **Resume** as the action name
  for a valid attempt. Show its level and current Hot Seat player as context.
  Resolve archived queues within the active session and preserve their position.
  Reopen a checkpoint paused at its compatible saved state.
- [ ] Test fresh offline launch, leave and reopen mid-level, rename after
  play, optional consent skipped, late recovery, incompatible or purged
  checkpoint, and an archived queue. Check the session ID, roster, owner,
  queue position, checkpoint and completion records after each reopen.

**Delight**

The first lesson is a rescue. On return, the player recognises the puzzle
they were solving before pressing Select.

## 4. Make passing the remote part of the game

**Player outcome**

The room gets a moment to see how the turn went. The next player gets a
clear invitation and all the time they need to take the remote.

**Code and checks**

[Hot Seat navigation](../Sources/LemmingsMobileUI/MobileLibraryHotSeat.swift) ·
[Ready and result handling](../Sources/LemmingsMobileUI/MobileGameViewController.swift) ·
[Hot Seat state](../Sources/LemmingsMobileCore/MobileHotSeat.swift) ·
[Saved Hot Seat tests](../Tests/LemmingsMobileUITests/SavedHotSeatPageTests.swift)

- [ ] Keep the result on screen until the current player chooses the existing
  next action. Show the rescue result once. Keep retry and other legal actions
  available under the chosen house rules.
- [ ] Commit the turn through the existing save flow before showing the next
  player. Present their portrait, name, level and one primary **Ready** action.
  Preserve the current turn and result if the save fails.
- [ ] Keep the world frozen through held Select, controller disconnect, app
  backgrounding, return to Home and device reopen. Start only after a fresh
  Ready press. Restore the next player's settings and controller mappings.
- [ ] Test both house rules with isolated saves. Reopen from result and Ready.
  Switch to solo play and return to the saved Hot Seat. Check roster, next
  turn, run position and exact checkpoint. Exercise a failed write and an
  offline save followed by reconnect and import into a separate test library.

**Delight**

The portrait turn change makes the handover feel like an invitation. Reuse
the existing Ready cue and respect the player's audio and motion choices.

## 5. Make the game readable from the far seat

**Player outcome**

I can read the rescue goal, timer and selected skill while watching the
lemmings. Focus and eligibility are clear even when I cannot distinguish
their colours.

**Code and checks**

[UI principles](UIPrinciples.md) ·
[Bitmap HUD](../Sources/LemmingsGameArt/MobileHUDRenderer.swift) ·
[TV HUD audit](../Tools/TVHUDAudit/main.swift) ·
[Narrative direction](NarrativeDirection.md)

- [ ] Capture active, planning, paused, Ready, success, partial success,
  failure and unavailable states at 720p, 1080p and 4K. Include all three TV
  interface sizes, long translated labels and all four engines.
- [ ] Protect the useful playfield and the TV safe area. Keep skill, rescue
  goal, time and pause state visible. Move details that matter only on request
  to the existing overview or help screen.
- [ ] Use distinct shapes for focus, selection, eligible target and unavailable
  target. Keep the existing stone treatment and use the game symbols. Check
  each shape at minimum size, with reduced flashes and in greyscale.
- [ ] Give each actionable target a clear accessible name and state. Traverse
  the same tasks with VoiceOver and click-only input. Announce deliberate
  target changes, assignment outcomes and turn transitions without repeating
  a changing timer on every tick.
- [ ] Review Home, help, What's New, About and Settings for input labels,
  supported actions and language. Use the remote names on remote help.
  Keep public links out of TV screens. Show only the transfer address for
  the private transfer the player started.

**Delight**

The landscape and the lemmings dominate the screen. The interface draws
attention at the moment it matters.

## 6. Let Top Shelf lead back to the game

**Player outcome**

From the Apple TV Home Screen, I can go back to a valid solo attempt.
When a shortcut is stale or the household user has changed, Home stays useful.

**Code and checks**

[Top Shelf provider](../Apps/SharedAppleMobile/TopShelf/ContentProvider.swift) ·
[Top Shelf publishing](../Sources/LemmingsMobileUI/MobileTopShelfScenery.swift) ·
[App entry](../Apps/SharedAppleMobile/AppDelegate.swift) ·
[Apple’s Top Shelf guidance](https://developer.apple.com/design/human-interface-guidelines/top-shelf)

- [ ] Reuse the existing scenery still and optional clip. For the first pass,
  use the Top Shelf **Play** action for a valid, current-user solo checkpoint.
  Keep **More Info** pointing to Home. Keep Hot Seat resume inside the app.
- [ ] Pass a reference containing no player names, roster, records or save
  payload. Validate the product scheme, route, current profile and checkpoint
  against the shared resolver inside the app. Use generic shelf artwork when
  the current scope cannot be confirmed.
- [ ] Open a valid run paused. If the reference is stale, the relevant files
  are missing, the profile changes or setup needs attention, open Home with
  the appropriate recovery or play action in focus.
- [ ] Test cold and warm launch, profile switch, deleted checkpoint, cache
  purge, the other product's scheme and missing preview media. Verify that
  opening the shortcut never advances a tick or changes the active player.

**Delight**

The shelf gives a glimpse of the game and a useful way back in. Success feels
like walking back into the same room.

## 7. Verify the whole couch session

- [ ] Run the focused Swift checks for each change. Run
  `zsh Scripts/check-apple-ui-sdk.sh tvos` and
  `zsh Scripts/check-apple-ui-sdk.sh ios` from the matching Lemmix checkout.
  Run the Mac compile check when shared code changes. Report SDK results
  separately from device behaviour.
- [ ] Run `zsh Scripts/run-tv-console-checks.sh` for the changed menu, HUD
  and input paths. Keep all automated tests offscreen and muted. Use
  `Tools/UITestRunner/run.py` for native UI tests. Use isolated saves.
  Record any check that cannot run headlessly.
- [ ] On a physical Apple TV, hand the Siri Remote to a new player without
  coaching. Ask them to start, choose and assign a skill, rewind, pass a Hot
  Seat turn, leave, and resume. Observe where they hesitate, press the wrong
  control, or ask what will happen. Repeat with an experienced player.
- [ ] Repeat the key tasks with click-only input and a paired controller.
  Check remote handoff, controller disconnect, VoiceOver, Reduce Motion,
  the largest text size and viewing from the far seat. Check a busy level
  for pointer response and frame delivery on supported hardware.
- [ ] Compare with the baseline. From Home, one Select starts the ready
  introduction or resumes the displayed save. Starting from paused aim,
  Rewind is one Left press from the initial strip focus. Skill
  changes keep the intended actor, and focus returns to the same place.
  Nobody needs a second device for the play or handover loop.
- [ ] Record per-engine and per-platform results in the parity register.
  Record physical-device and hosted-service checks separately. Confirm
  shared-source parity on the separate release branches before release.

**Completion**

The play loop, recovery and handover work with the remote alone. A player
can complete the couch session without a prompt from the observer. The
evidence records both the successful paths and any open device checks.

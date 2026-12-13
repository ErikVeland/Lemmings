# Apple TV UX overhaul plan

Make the first couch session easy to start, understand and resume. Deliver one complete session before changing the rest of the catalogue. Then apply the same navigation and presentation rules to every TV screen and action.

This is the implementation plan for the TV overhaul. The shared redesign supplies the Continue model, Home hierarchy, transport and presentation decisions. The TV review supplies the first-session priorities, screen inventory and tests at viewing distance. Current behaviour and existing evidence live in the Apple TV experience and parity register. [Shared UX redesign](UXRedesign.md) · [Apple TV experience](AppleTVExperience.md) · [Platform feature parity](PlatformFeatureParity.md)

## Screen and action contract

Treat the rows below as the review order. On each page, exercise every enabled
action, each disabled state and all return paths. Where a page has no primary
action, start on its first enabled task. In a confirmation that can replace or
remove data, start on Cancel. For repeat visits, restore the caller's focus and
scroll position when that target still exists. Verify system sheets separately.

| Screens | Primary task and initial focus | Return and state to check |
| --- | --- | --- |
| Startup, loading, migration, Welcome, initials and portrait | Start play or restore a save. Focus Play after loading. The optional initials editor uses the system keyboard. | Cancel the keyboard or restore to Welcome with the same draft. Keep returning profiles and saves. |
| Home, Browse games and Quick play | Focus Continue or Start journey. Browse games starts at an available game. Quick play starts at an available short route. | Return to the opening tile. Omit a duplicate Main menu shortcut at direct Home destinations. |
| Official families, ranks and packs, fan folders, NeoLemmix, L2 and L3 | Choose a game, then a pack, rank or level. Search, filters and reset belong with the catalogue. | Restore folder, pack, query, filter, page and focused row. Check missing data and a cancelled keyboard. |
| Level cover, Details, favourites, add to playlist, briefing and loading | Focus the selected cover. Select activates its available Play or Resume action. Show the rescue objective and position with that level. | Restore the same level after Details, playlist edits, cancellation or play. Keep selection separate from saved route position. |
| Journey, Revisit, Techniques, progression playlists and easy puzzles | Continue the selected route or choose another available entry. Keep its name, position and any skip cost together. | A different route keeps any existing Journey. Restore the same queue and level after Leave, Retry or recovery. |
| Collections, recent levels, favourites, playlists, starter routes, creator features and shuffle | Start a selection or queue. Open editing inside that collection. Confirm removal separately. | Restore the selected row. Check empty, invalid, reordered, renamed and deleted entries. |
| Players, roster, house rule, saved Hot Seats and Ready | Select or edit a player. Choose a game or resume a named session. Focus the explicit Ready action. | Back from Ready keeps the existing checkpoint and turn. Test both rules and stale controller input. |
| Classic, L2, L3 and NeoLemmix playfields, Pause and Game controls | Keep engine-specific skills and existing transport. Pause prioritises Resume, Hint and Save and leave. | Back from Pause restores paused planning. Nested tools restore the caller. Check rate limits, L2 fan and L3 direction selection. |
| Hints, spoiler confirmation, Controls help, inspection and solution | Read the current hint or tool description. Confirm a supported solution separately. | Keep the attempt paused. Restore the same hint, passage or selected action after Back. |
| Success, partial rescue, failure, result Details, rewards, leaderboard, replay and export | Lead with Next or Retry. Show Hint on failure. Name the incoming Hot Seat player on the action that passes the turn. | Back through details and replay preserves the result. Cancel an export to its caller. Back cannot pass a turn. |
| Profile, statistics, records, record hints, achievements, Community and Game Center | Browse the selected player's progress or the selected comparison. | Preserve the player, metric, list and row. Check offline, empty and failed views and native sheets. |
| Settings tabs, language, mappings, soundtrack, privacy, Familiar names and Play Insights | Keep categories visible. Prioritise size, flashes, sound and input within their groups. Show what a preset changes. | Cancel a draft to its caller. Preserve selected settings and scroll on a change or refresh. |
| Game Data, licence, download, import and transfer | Name the data and its action. Keep the transfer address and QR code with its status and Back. | Return to the interrupted selection after success or cancellation. Check invalid, missing and incompatible content. |
| Cloud saves, device link, exact TV backup and restore | Distinguish the service's progress from the files in a TV backup. Confirm before replacing save folders. | Failed or cancelled restore keeps the prior state. Verify an archived roster, exact checkpoint and offline recovery. |
| About, What's New, support and original movies | Use stable reading pages and relevant actions. | Restore the source action or movie selector and its reading position. Check long pages and external presentation. |

## Decisions that guide every phase

- **One primary action.** Home features the selected session's resolved Continue, or Start journey when the Journey can start. Keep Browse games, Quick play and Hot Seat in stable positions. Group Profile, Community, Settings and About as secondary destinations. Keep Journey available when Continue leads to another saved route. Keep other saves reachable within their route or session.
- **Back returns.** In menus, Back restores the caller's selected item, focus and reading position. During live play, Back opens Pause. From Pause, Back closes the shelf to the paused playfield. Resume or Play/Pause starts time. Main menu is the explicit Home shortcut. On Ready, Back cancels to the caller with the existing attempt and owner intact. On results, Back retraces details or returns to browsing when it can preserve the turn. If leaving would pass the turn, keep the result open and offer the explicit handover action. Compare the proposed Pause behaviour with the current build during the first couch test.
- **Labels describe the result.** Name the level and, when ownership matters, its player or session. Distinguish an exact checkpoint from route progress. Label saving, retrying, skipping and handing over by what each action does. Keep optional flavour in portraits, assessments and detail pages. [Narrative direction](NarrativeDirection.md)
- **Native focus with game artwork.** Keep UIKit spatial focus. Light the existing stone with a bright rim, green phosphor and soft shading. Keep the selection underline or checkbox distinct. Reuse the bitmap fonts, stone controls, portraits and engine artwork. Preserve the existing skill order, TV transport and fixed status slots. Keep buttons legible and aligned to their visible and accessible input targets. Preserve the TV effects budget. [UI principles](UIPrinciples.md) · [TV presentation and input](AppleTVExperience.md#presentation-and-input) · [Apple TV design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos/) · [UIKit focus guidance](https://developer.apple.com/documentation/uikit/adding-user-focusable-elements-to-a-tvos-app)
- **One shared implementation.** Put route, save, ownership and game rules in the shared modules. Adapt layout, focus, input and transfer on TV. Check Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix wherever the flow applies. Retain each engine's supported controls and content. Check affected shared flows on Mac, iPhone, iPad and Duo as well. [TV and iOS parity](../Apps/UltimateLemmingsTV/IOSParity.md)

## 1. Lock the route and save contract

- [ ] Start with First player, Home, the level cover, Ready, play, Pause, Help, result and recovery. For each, record the entry point, initial focus, primary action, Back destination and restored state. Record each action that writes a save, changes a queue or passes a turn. Extend the same register in later phases. [Navigation](Navigation.md) · [Screen review register](InterfaceHierarchy.md#screen-review-register)
- [ ] Bind Home to the existing resolver for the selected solo or Hot Seat session. Keep the existing priority of the newest compatible mid-level attempt, then Journey, sequence and playlist. When there is no usable Continue or Journey, give the appropriate playable or import action priority. Use the resolved candidate for the label and the action. [Continue resolver](../Sources/LemmingsMobileCore/ContinueResolver.swift) · [Home routes](../Sources/LemmingsMobileUI/MobileLibraryHome.swift)
- [ ] Specify the save promises in the route register. **Save and leave** exits an active attempt after its checkpoint write succeeds. Cancellation or failure keeps the attempt, pause state and caller recoverable. **Sync progress** describes progress that the service confirms it can restore. **Restore TV backup** describes the contents of the selected backup and any compatible game data the player needs. Cover a missing roster, unavailable content, offline state and an archived Hot Seat. Starting another route preserves any existing Journey and publishes no Journey deletion. [Save recovery](SaveRecovery.md) · [Cloud saves](../Sources/LemmingsMobileUI/MobileCloudLibrary.swift) · [TV file transfer](../Sources/LemmingsMobileUI/MobileTVFileTransfer.swift)
- [ ] Record a baseline from the current build for first play, first assignment, rescue, help, retry and return after relaunch. Note wrong turns and whether a player expects the next action to advance time or change ownership.

**Acceptance.** Every first-session action has a destination and an observable outcome. A fixture with a newer solo save and an older archived Hot Seat resolves the selected session and shows its own level, roster and next player. An incomplete roster cannot produce a Synced state for a surviving Journey. [Continue resolver checks](../Tests/LemmingsMobileCoreTests/ContinueResolverTests.swift) · [Journey persistence checks](../Tests/LemmingsAppCoreTests/JourneyResumePersistenceTests.swift)

## 2. Deliver the first playable session

- [ ] Compare the existing Initials-first route with a **Play** entry that uses a stable local player from the existing profile store. Keep **Restore a save** available before play. Preserve arcade initials as the profile name format and retain existing save ownership. Defer optional initials editing, portrait and participation until a natural break. Keep service participation opt-in and retain any required licence choice. [First-launch flow](../Sources/LemmingsMobileUI/MobileWelcomePages.swift)
- [ ] Start in a proven opening level from the applicable product catalogue. Use the authored starter when the store build lacks licensed game data. Use the tested Journey opening where available. Keep the current progression and levels. If the level needs content, offer the applicable import and restore the interrupted selection. [Journey curve review](JourneyCurveReview-2026-10-26.md)
- [ ] Teach aim, select a skill and assign it in the playfield. Reuse first-use tips and show one prompt when the next action is useful. Use the active device's symbols. Dismiss the prompt on the successful action and allow players to skip or revisit help. Keep returning players and replay viewers quiet by default. [Gameplay controller](../Sources/LemmingsMobileUI/MobileGameViewController.swift) · [Gameplay hints](../Sources/LemmingsMobileUI/MobileGameHints.swift)
- [ ] Prototype the Pause return during the first session. Back closes Pause and leaves the playfield paused. Resume or Play/Pause resumes. Observe both the new and existing behaviour with a Siri Remote before applying the chosen return path across the rest of gameplay.
- [ ] Give a win a direct Next level action and a failure a direct Retry action. Keep Hint available near the failed attempt and retain the live HUD Hint target. Complete the Save and leave and cold-launch Continue route. Restore a compatible attempt at its saved tick and hold it paused until Resume.

**Acceptance.** A new player can reach the first input, make a successful assignment, rescue a lemming, get help and retry without observer coaching or a visit to Settings. After relaunch the player can identify the saved level and restore the same run paused. Compare time to first playable input, time to first successful assignment and wrong turns against the baseline. Choose the first-launch variant using those observations and the profile, licence and save checks.

## 3. Finish Pause, results and Hot Seat

- [ ] Put Resume, Hint and Save and leave on the first live Pause view. Keep secondary gameplay tools grouped by Skills, Camera, Playback, Targeting and supported release rate. Keep Controls help distinct from puzzle hints. Confirm restart and destructive end actions where required. Preserve read-only replay controls and existing speed tiers, rewind feedback and paused control focus. [TV controls and Back handler](../Sources/LemmingsMobileUI/MobileTVGameControls.swift) · [Pause artwork](../Sources/LemmingsGameArt/MobilePauseArt.swift)
- [ ] Use the same outcome hierarchy on win, failure and partial rescue. Show the rescue outcome, the primary next action and the available Retry, Hint or explicit leave choices. Keep rewards, records, leaderboard, replay and inspection details reachable. Keep the approved result music treatment. Return from help, a cancelled spoiler prompt, a solution or replay to its caller and restore the attempt or result, focus and reading position. Offer a full solution only where the engine and level have a verified solution.
- [ ] Run Hot Seat through roster, house rule, game or saved session, then Ready. Show the incoming player before any action that hands over, including result exit when the house rule advances the turn. Resume archived sessions with their own session ID, roster, next turn, queue, completion records and compatible checkpoint. Clear held input at handover and controller reconnect. Leave Ready paused until the intended player acts. [Hot Seat routes](../Sources/LemmingsMobileUI/MobileLibraryHotSeat.swift) · [Archived Journey backup checks](../Tests/LemmingsTVCoreTests/ArchivedJourneyBackupTests.swift)

**Acceptance.** Back from Pause and Hint leaves the simulation tick and owner unchanged. One explicit Resume starts time. Cancelled save, leave or handover restores a recoverable page, with no delayed exit or turn change. Check both house rules, reconnect with held input, a cancelled handover and the next player's first input. Exercise all four supported engine paths and record missing assets or engine limits. [Overlay return checks](../Tests/LemmingsMobileUITests/MobileOverlayReturnTests.swift) · [TV selection checks](../Tests/LemmingsMobileUITests/MobileTVSelectionTests.swift) · [Controller binding checks](../Tests/LemmingsTVCoreTests/TVControllerBindingsTests.swift)

## 4. Make browsing predictable

- [ ] Make Browse games lead to game, campaign or pack, then level. Make Quick play lead to the existing short-game choices. Show where an action opens a list, starts a queue or opens an editor. Place Favourites, Recents, personal playlists, curated routes, Techniques and creator features where their respective tasks start. Retain each game's campaign, practice and original media entry points. [Catalogue routes](../Sources/LemmingsMobileUI/MobileLevelCatalogue.swift) · [Collections routes](../Sources/LemmingsMobileUI/MobileLibraryCollections.swift)
- [ ] Give the focused level enough room for its title, preview, game or source, rank or pack, position, rescue target and one Play or Resume action. Keep progress markers with the focused level and detailed records one step away. Use matching list and carousel state. Make Left and Right select a level, and Select activate its visible forward action. [Level browser](../Sources/LemmingsMobileUI/MobileLevelBrowserView.swift)
- [ ] Keep Search and filters at the top of large lists. Preserve pack order and the existing completion sort. Restore the query, filter, selected level, focus and scroll when returning from Details, Play or an import. Show a clear reset from empty results. Offer missing data and its import at the game or pack that needs it. Retain one Back action where Back and Main menu lead to the same place. Keep the Home shortcut where it saves a trip.

**Acceptance.** A player can find a named level, start a short session and reopen an existing playlist. Check empty and large fan catalogues, long localised titles, compatible NeoLemmix, missing game data, and import success and cancellation. Verify that inspecting a nearby cover cannot replace a saved queue. [Catalogue model checks](../Tests/LemmingsMobileCoreTests/MobileCatalogueTests.swift) · [Catalogue UI checks](../Tests/LemmingsMobileUITests/CatalogueReviewTests.swift)

## 5. Finish settings and the screen register

- [ ] Bring menu text size, reduced flashes, sound levels and input forward within the shared settings categories. Keep tabs and navigation visible during scrolling. Put remapping, targeting and artwork options in their relevant groups. Show the values a preset changes before applying it. Audit availability against the engine and TV effects policy. [Settings artwork](../Sources/LemmingsGameArt/MobileSettingsArt.swift) · [Settings tab checks](../Tests/LemmingsMobileUITests/MobileSettingsTabsViewTests.swift)
- [ ] Keep personal records and achievements in Profile, public comparisons in Community and recovery discoverable under Cloud saves. Keep About, What's New, support, privacy and original media reachable through their existing roles. For music, help, inspection, licensing and transfer, keep enough context visible while reading. Show the existing QR code and readable address for transfers. Give empty, loading, unavailable, offline and failed states their applicable next action. Keep the existing owner reveal for Play Insights.
- [ ] Walk every entry in the screen register, including service sheets, movies and engine-specific screens. Check default, focused, selected, pressed, disabled, loading and destructive states. Render 720p and 1080p with Standard, Large and Extra Large text. Check that visible controls, accessible labels and actual input targets agree. Keep long pages in one scrolling view and preserve the reading position on Back. [Menu canvas](../Sources/LemmingsMobileUI/MobileMenuCanvas.swift) · [Scrolling](../Sources/LemmingsMobileUI/MobileMenuScrollView.swift) · [TV console audit](../Tools/TVConsoleAudit/main.swift)

**Acceptance.** Each screen has a reviewed purpose, initial focus, return path and primary action. Directional input reaches every enabled action and every passage of long text without traps. Changing a setting or size preserves the focused row, selected setting and current reading position when they still exist.

## 6. Accept the overhaul on Apple TV

- [ ] Run a first couch test at the end of phase 2. Repeat the affected journeys after each later phase. Start with five new players and two returning players, including a Hot Seat pair. Give players tasks without route names. Record where they hesitate, lose focus or misunderstand resume, save or turn ownership. Review those observations before adding guidance to a screen.
- [ ] On Apple TV, run the first session, cold-launch resume, archived Hot Seat Ready, catalogue return, long-text reading and recovery. Use a Siri Remote clickpad and touch swipes, gamepad D-pad and stick, keyboard and VoiceOver. Check held directions, fast and slow swipes, focus bounds and returning from the middle of release notes, hints, Controls help and inspection. Check viewing distance, larger text, reduced motion and reduced flashes. Record the hardware, build, input, product, engine and outcome.
- [ ] Run focused, muted, offscreen checks through the repository runner. Run `python3 Scripts/check-ux.py GROUP` once per affected group. Use `home`, `navigation`, `teaching`, `preview`, `hot-seat`, `recovery`, `catalogue`, `input`, `renders` and `sdk` as applicable. Extend the TV console and HUD audits for regressions that can run headlessly. For save work, use isolated roots for reopen, offline/reconnect, backup and cross-device import. Compare run ID, roster, next turn, queue position, completion records, tick and state hash where the engine supports it. Track the existing Classic crowd-render reference-hash mismatch with its own evidence. [Offscreen runner](../Tools/UITestRunner/run.py) · [TV HUD audit](../Tools/TVHUDAudit/main.swift)
- [ ] Record source, simulator, physical-device and hosted-service results in the parity register. Verify live sync separately from token-protected LAN backup and restore. Carry forward prior owner sign-off for the builds and scenarios it covers. Recheck affected shared paths for each applicable product and platform. Land shared work through `main` and preserve each product's assets, IDs, saves and release settings. Follow the current release order. Ultimate Lemmix owns the App Store TV release. [Platform feature parity](PlatformFeatureParity.md) · [Shared publishing](SharedPublishing.md) · [Release schedule](ReleaseSchedule.md)

**Acceptance.** Physical tests cover starting and resuming an attempt, browsing, help, Hot Seat and recovery. The register names any remaining engine, device or service gap and the evidence required to close it. A compile or bitmap render supplies evidence for its own check. Apple TV delivery follows iOS submission and does not hold the Mac release.

## Implementation record

- Welcome can start with a local profile. Restore a save opens device linking
  and TV backup. Optional initials and portrait stay available.
- Home opens Browse games, Quick play and Hot Seat. Browse games stacks its
  columns at narrow widths and large text sizes. Home and level covers use the
  existing game and route identifiers. Captions preserve whole words whenever
  they fit. An oversized word uses an ellipsis and keeps its accessible name.
- Back opens Pause and returns to paused planning from it. Resume, Hint and
  Save and leave stay together in the Pause shelf. At standard 1080p, the
  Level, Inspect, and Help and settings rows fit above it. Ready Back keeps
  the last checkpoint. Result leave names the next player when the house rule
  passes the turn. Nested details retain their caller.
- Accessibility leads with Menu text size and Reduce flashes. Presentation and
  machine presets show their changed values before Apply. Missing sequel or
  NeoLemmix data focuses its own import action.
- The offscreen tvOS Simulator test started play from Welcome, opened Pause,
  returned to paused planning, saved and left, then restored the same level
  paused after relaunch. A second test checked focus return from Browse games
  and Quick play.
- The bitmap audits checked 240 menu states and 256 HUD renders. The focus
  check verified that the rim lights up while the stone centre, adjacent
  buttons and disabled buttons keep their appearance. The isolated backup
  check restored the run ID, owner, scope and checkpoint tick.
  Physical inputs, new-player observation, hosted sync and LAN acceptance
  remain open in the parity register.

## Volumetric playfield study

Build depth into the terrain and actors while the playable face stays on the
original 2D grid. Keep the live camera orthographic. Match the current viewport
and pixel aspect so a step, gap and skill target have the same screen position.
Use the engine's terrain cells, triggers and actor IDs for all gameplay decisions.

| Layer | Geometry and material | Gameplay reference |
| --- | --- | --- |
| Terrain and construction | Extrude occupied cells into shallow chunks. Join collinear edges to reduce the mesh. Map the original pixel artwork onto the front face. Use raised stone, recessed surfaces and material light inside the 2D silhouette. | Read the current engine mask. Digs, mines and explosions remove the same cells. Bridges add the same cells. A front-face stencil keeps a one-pixel passage open and an overhang readable. |
| Lemmings | Start with a voxel mesh for each authored pose and facing direction. Use separate volumes for the head, hair, body and limbs. Compare the motion with the source animation before refining those forms. Cache each pose and instance it across the crowd. | Keep the source pose, foot anchor, frame timing and facing. Use the existing pick boxes and actor order. Show selection above the mesh, including in dense crowds. |
| Props and hazards | Keep entrances, exits, trap cues, water surfaces and one-way arrows legible on the playable face. Model each family once its depth agrees with the original draw order and trigger placement. | The trigger, waterline, steel and arrow overlays retain their existing positions. Imported art with no validated geometry can use its existing bitmap. |

Prototype one Classic level with walking, construction and destructive terrain
changes. Use the live solid mask and terrain colours that the current renderer
already exposes. Start with a static depth sample and a short replay, then
measure a playable prototype on Apple TV. Reserve a wider viewing angle for a
cover or paused inspection, where it cannot change aim. Keep Flat available.

Update affected chunks off the game loop. Rebuild them after checkpoint restore,
rewind or replay seek when the terrain state changes. Keep geometry out of saves.
Use a single bounded Metal scene pass and measure its frame time and memory on
supported TV hardware. Prefer fixed lighting with Reduce Motion and Reduce
Flashes. Review Lemmings 2, Lemmings 3 and NeoLemmix data and effects before any
shared rollout. [Current TV effects budget](../Apps/UltimateLemmingsTV/IOSParity.md#tv-effect-budget) · [Metal depth testing](https://developer.apple.com/documentation/metal/calculating-primitive-visibility-using-depth-testing)

**Acceptance.** Compare the front projection with the Flat view. Check thin
bridges, narrow tunnels, crowded assignments, liquids and trap entrances.
Play back identical inputs in both views and compare simulation state, selected
actor and terrain after edits, save, restore and rewind. Record physical TV
readability and frame pacing before using volume during live play.

## Design precedents

| Reference | Decision used in the plan |
| --- | --- |
| Classic Lemmings | Keep skill position, rescue target and familiar ranks close to play. [UI principles](UIPrinciples.md) · [Psygnosis manual archive](https://www.oldgames.sk/en/game/lemmings/download/2891) |
| Captain Toad: Treasure Tracker | Group the focused puzzle's preview and progress around its forward action. [Nintendo course-selection manual](https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/manual-WiiU-Captain_Toad_Treasure_Tracker_en?_a=BATCtdAA0#page=11) |
| The Secret of Monkey Island: Special Edition | Keep staged help beside the puzzle and preserve the return to the attempt. [LucasArts product description](https://store.steampowered.com/app/32360/The_Secret_of_Monkey_Island_Special_Edition/) |
| Apple TV | Let native focus follow a predictable spatial order, and test legibility where the player sits. [Apple TV design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos/) · [UIKit focus guidance](https://developer.apple.com/documentation/uikit/adding-user-focusable-elements-to-a-tvos-app) |

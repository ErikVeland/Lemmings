# Cross-platform feature parity

## 3.3 recovery and controls

- **Mac, iPhone, iPad, Duo and Apple TV.** A recovered records file can
  restore a missing player. Only a recorded deletion can remove a mapped
  player from the cloud. Hot Seat keeps the queue and next turn together.
  First sync keeps distinct session IDs even when the same players start
  both games. A local journey edit or completion follows the imported
  revision even when the device clock runs behind. Check signed upgrades
  and reconnects on two devices with the same product.
  A device with both legacy tester and private credentials keeps saves
  locally. It does not exchange records with either library. Check the
  two identities separately on clean test installations.
  An interrupted import retries before the next download. See
  [Cloud saves](CloudProgress.md#merge-and-safety).
- **Shared Apple gameplay.** Classic, Lemmings 2, Lemmings 3 and NeoLemmix
  keep the selected actor through assignment. The game checks the actor
  again before it spends a skill. System Reduce Motion and the game setting
  can each stop motion. Flash settings and the TV effects budget stay separate.
- **Mobile and TV.** Play accepts the default initials. Profile labels follow
  the text size and contrast settings. A missing next level leads to a choice.
  A failed suspension save allows a retry. NeoLemmix preserves the last
  accepted action when a second command fails at the same tick.
- **Store editions.** Apple TV offers file transfer for missing data.
  iPhone and iPad keep each pending Support request across launches.
  Apple TV retains Restore purchases. A pending request can remain visible
  if the store sends no decision.
- **Mac.** Ghosts and Menu keep 44-point targets in compact windows.
  Offscreen checks cover both states at widths from 640 to 1120 points.
  Confirm native mouse delivery and keyboard focus after Retry on a Mac.
  Home can reuse a verified catalogue when the content, player, session
  and progress still match. Solo and Hot Seat checks cover the checkpoint,
  owner and paused state in Classic, Lemmings 2 and Lemmings 3.
- **Lemmings 3 music.** All Apple platforms use the same file prefixes for
  the three tribes. The Mac test selects each opening track in French after
  Ready. The shared tests cover track order across 90 levels. Check audible
  transitions and output changes on each device.
- **Mobile and TV imports.** A linked parent directory no longer changes
  the content fingerprint. The importer still rejects a symbolic link at
  the content root or inside it. Check real transfers and reconnects on
  each device.

Isolated tests cover offline recovery, repeated imports, full rosters,
checkpoint failures and actor selection. Offscreen checks cover profile
controls at phone, tablet, Duo and TV sizes. The Lemmix Store simulator
opened the first puzzle on iPhone and returned Home on relaunch. The L3
direction picker handled Cancel and Up through its accessibility actions
in English and Norwegian. The iPad and TV simulators showed the first
profile screen. Physical input, VoiceOver, system termination, production
cloud sync and StoreKit still need device or service checks.

## Recovery, input and lessons in the current source

- **All five configurations.** A shared check limits a cloud library to
  200 Hot Seat sessions and 8 MiB. A host can export progress at capacity.
  The export omits names, solo records and binary checkpoints. Keep the
  original saves. A menu can read a recovery header before it opens the
  full checkpoint. Resume still checks ownership and decodes the save.
  Periodic sync stops when the library closes.
- **Mobile and Apple TV.** An interrupted content replacement keeps a
  recovery copy. After an incomplete TV restore, Retry is the only action.
  The game menu keeps the available target actions after a refresh.
  End Run waits for a decision. Cancel restores the previous pause state.
  A controller swap shows both changes before Apply. The pause menu keeps
  Resume visible at 100%, 125% and 150% text size.
  On Lemmings 2, Lemmings 3 and NeoLemmix, stepping forward while paused
  restores later commands. Play or an accepted edit clears them. A saved
  checkpoint contains only the commands through its current tick.
- **Accessible controls.** The level map reports its centre along the
  scrolling axis. When both axes scroll, adjustment moves horizontally.
  A fully visible map has no adjustment. Apple TV gives a remote hint.
  Mobile and TV show a locked NeoLemmix rate without offering a change.
- **NeoLemmix.** The catalogue checks each level against one complete
  style source. Guided play offers the next unfinished lesson or a saved
  attempt. The menu shows Introduction until it knows the lesson order.
  Replay opens a separate lesson choice. On Mac, the frame
  controls retain up to 30 keyframes within a memory limit. A new action
  or a return to play discards later moves. Counts include preplaced
  lemmings, clones and lemmings in transit. Paused interval edits accumulate.
- **Mac.** Both Classic completion paths use the same rank mapping.
  Lemmings 2 can retry a failed image update and keep the last valid image.

Isolated tests covered capacity, repeated sync, rollback and the four
gameplay engines. The iPhone simulator exercised the accessible target
actions and delayed confirmation. Offscreen checks covered both bitmap
fonts and the phone, tablet, Duo and TV control layouts. The performance
measurements used one Mac. Check a second Mac, connected controllers,
live assistive input, TV focus, physical Duo layouts and service recovery
before platform sign-off. The first-rescue study still needs participants.

## 3.4 spatial play

Ultimate Lemmix AR must ship the same approved catalogue as Ultimate
Lemmix on iPhone and iPad. The Workshop adds two puzzles; it does not replace
the Play catalogue. Player-owned conversions follow the same asset requirements
as the main app and are not part of the Store package.

Verify the two built app bundles with
`python3 Tools/Publication/verify_vision_catalogue.py --ios-app <app> --vision-app <app>`.
Use the same approved resource archives as the Store build. The check compares
the packaged game files and receipts against the approved catalogue. A matching inventory is not a gameplay or headset check.

**Place on Table** uses the live game session from Play, including Classic,
Lemmings 2, Lemmings 3 and NeoLemmix. Verify each engine from the library through
placement, input, terrain changes and resume. Check table detection,
hand input, VoiceOver and frame rate on a physical Vision Pro. The flat playfield
remains available while the spatial view loads.

Original mode keeps gameplay music at normal pitch. Pause holds the track.
Fast-forward changes gameplay speed. Modern mode retains its pitch effects
when the music motion setting is on. Check audible transitions on each device.

## Audio reserve under load

Mac, iPhone, iPad, Duo and Apple TV share the effects worker. Its first
completion requests a refill and one extra block for multi-voice playback.
The TV effects budget stays unchanged.
The [timing checks](RuntimePerformance.md) used muted Mac playback with
concurrent compiler jobs. The shared module compiled for the iOS and tvOS
simulator targets. Device wake, output changes and audible playback still
need device checks.

## Lemmings 2 and 3 character artwork

Mac, iPhone, iPad, Duo and Apple TV share the frame selection and actor
positions for the original and Macintosh-style artwork. Lemmings 2 uses
the tribe palette for faces and hair. Lemmings 3 uses the tribe's own
action frames and pupil positions. Both renderers use the same short gestures,
trap reactions and palm-strike fireball. The [animation notes](SequelMacArtwork.md#character-animation)
describe how the original frames fit the current game timing.

The offscreen Mac views and the shared mobile renderer restored the original
pixels after a switch to 2× and back in one level per tribe. This covers all
twelve Lemmings 2 tribes and all three Lemmings 3 tribes. The mobile selection
outline matched the walking, jumping, blocking and falling poses in Lemmings 3.
Physical devices and TV playback still need verification.

## NeoLemmix sprites and terrain

In 3.4, **Settings → Artwork → NeoLemmix** has separate sprite and
terrain menus on Mac, iPhone, iPad, Duo and Apple TV. The defaults are
**Macintosh** sprites and **Mac+HR** terrain. Each terrain piece uses
a matching Macintosh original, a valid HR tile or a 2× reconstruction,
in that order. Standard pixels control collisions, steel and one-way walls.

All three sprite sets use the same frame decoder and colour-coded packs
for the six permanent skills. The [artwork notes](NeoLemmixMacArtwork.md)
give the fallback rules and colours. Play shows the active player's cleared
levels and the installed level count. The count excludes duplicate packs.

Offscreen checks cover Mac and mobile controls, both sprite directions,
live switching, viewport crops and replay copies. The mixed terrain tests
check source priority and collision masks. Physical devices and TV
playback still need verification.

## Live attempt score

Classic, supported NeoLemmix, Lemmings 2 and Lemmings 3 show one points
total near the rescue counter. Mac uses the native bitmap readouts.
The Classic CRT view shows points with the playfield status.
iPhone, iPad, Duo and Apple TV use the shared status bar. Narrow phones
can place the points on a second line inside the same bar. Open Details
after an attempt to see its rescue, proximity and clear bonuses. The
rescue objective still controls clears and stars. Existing records and
leaderboards keep their scoring rules.

Each rescue starts with a value of 100 points. Each pixel of average progress
toward the nearest exit starts at one point. The average uses the starting
population. At the end of each tick, the pack earns points only for the
distance it gains beyond its best average. Movement away from an exit
offsets movement toward an exit. Each new arrival sets its starting distance.
Lost lemmings retain their last measured distance.
Unreleased and lost lemmings still count toward the average. NeoLemmix
clones earn rescue points. The proximity average uses the original roster.

Divide 120 by 120 plus the elapsed game seconds to get the award multiplier.
After two minutes, that gives half the starting value. Earned points hold
their value. The first tick that meets the rescue target adds twice the
rescue bonus at that tick. Later rescues add their own points.

The score can increase before a rescue and on a failed attempt. The
proximity bonus measures geometric distance from each lemming to the
nearest exit trigger.

Rewind and undo restore the score at the restored tick. New checkpoints
retain the score or replay the saved inputs to recover it. An older
checkpoint with only a mid-attempt state resumes without points.

The checks covered an unreachable exit, rewind, older saves and checkpoint
transfer in all four engines. The HUD check rendered 256 phone, tablet
and TV states. It checked the score and Hint target in 12 Duo layouts.
Offscreen Mac checks covered the Classic CRT readout and result details.
Physical input and VoiceOver remain open.

## 3.2.1 Golden Path music

On Mac, solo retries keep the current track position. The outgoing track
continues while the next lesson loads. A different track starts a crossfade.
The result filter clears when the next attempt takes over the decks.

On iPhone, iPad, Duo and Apple TV, the shared controller keeps the music
during loading only for a solo retry or the next lesson. The new controller
must match the journey and profile. It parks the decks until play resumes.
Hot Seat waits for Ready. Lix and Traditional Remixes use the position in
the full journey, including when a run starts with a later lesson.

The muted Mac checks cover the Classic to fan transition, interrupted
crossfades, result cleanup and a silent Hot Seat handover. The mobile tests
check journey and profile ownership. SDK checks cover compilation. Physical
devices, audio interruptions on hardware and listening remain unverified.

## 3.2.1 December logos

Mac, iPhone, iPad and Duo use the local date for the Home logo from
1 to 31 December. The original artwork uses Xmas Lemmings and switches
to Holiday Lemmings 1994 every fifth day. If one is missing, the other
takes its place. If neither is available, the usual logo remains.
Ultimate Lemmix adds a cap and snowflakes to its own logo unless the
player has restored original artwork. Apple TV keeps its existing
Top Shelf schedule through 6 January.

## 3.2 release checks, 14 December 2026

Ultimate Lemmings for Mac and Ultimate Lemmix for Mac, iPhone, iPad, Duo
and Apple TV share the same engine sources. The 47 shared platform tests
and four offscreen rendering tests passed. The iOS package serves iPhone,
iPad and Duo.

All 80 Fiat Lem! level files match by path and SHA-256 across the two Mac
editions and the iOS and tvOS packages. The 14 December build needed
imported styles. Current builds include them. The [CE comparison](LevelCollections.md#independent-ce-frame-check)
covers 229,359 ticks in each product with all required styles available.
The recordings assign 10 of 21 skills.

The replay comparison covers the recorded fields and routes. It does not
test each device. Physical touch, Duo hinges, remote focus, controllers,
VoiceOver, cloud handoff and sustained TV effects still need device or
service checks.

## Personal level progress and engine verification

Mac, iPhone, iPad, Duo and the shipped Apple TV front end share the level
selection formatter. Personal progress reads **Not played yet**, **Attempted**
or **Finished** for the selected player. A qualifying recorded win remains
Finished after later failed attempts. Recorded starts and matching, personally
owned recovery saves count as attempts. A preview whose record identity is
still loading makes no claim about personal progress.

Pack and level captions show the game, source, position and personal progress
where applicable. Engine verification stays in the internal catalogue. Menus,
window titles, level cards and accessibility labels omit verification ratings.
The browser keeps campaign locks and loading or save errors separate from
progress. An incomplete import can leave a level unavailable. The browser
keeps the pack order and omits the technical details of missing graphics.

Personal history is scoped to the selected profile or current Hot Seat player,
using the existing engine, pack and level record identities. Public proof
tables and another player's wins do not count as personal progress. Legacy
solo completion remains supported; native Mac Lemmings 2 and 3 saves are
validated against their loaded campaigns. Group campaign progress still
controls its existing unlock rules. Catalogue Cleared/Incomplete filters and
markers use personal wins, including retained attempt history. A historical
canonical-only Classic record cannot identify a fan-pack copy; that entry
needs its own recorded source or an unambiguous solo legacy clear. Sequel fan
records match the desktop member path and fingerprint or the mobile fingerprint
that binds the member path and contents. Stored records are not rewritten.

The three progress labels are available in English and all ten translated
locales. Compact pages and the touch and TV carousels announce the same
subtitle. Mac cards include personal progress and availability in their
accessible names.

Regression tests cover state precedence, profile and checkpoint ownership,
record identity, legacy native validation, catalogue filters, localisation,
accessibility values and phone, tablet, Duo and TV layout fixtures. Offscreen
renders and SDK tests do not establish physical VoiceOver, hardware controller
navigation or Siri Remote focus. Use an isolated player and saved session when
verifying any of these on-device. See the [offscreen catalogue fixtures](../Artifacts/CatalogueProgress/README.md).

## Support navigation

On iPhone, iPad and Apple TV, Leave a tip in About opens the same in-app
Support page as the Home supporter action in Ultimate Lemmix. iPhone and iPad
offer StoreKit purchases and restore. Apple TV restores existing purchases and
focuses Restore purchases when the page opens. Users make new purchases on
iPhone or iPad. Back returns to the page the player came from and restores the
previous scroll position and focus. The direct iOS edition shows its existing
support information in the app instead of opening the payment website on tap.
Mac and the direct Apple TV edition are unchanged.

## Adaptive rescue haze

Classic, supported NeoLemmix, Lemmings 2 and Lemmings 3 share the rescue cue.
Mac, iPhone, iPad and Duo show a steady gold haze at the playfield edges with
HD effects enabled and both rendering budgets at full quality at a 60 Hz
target. The faint rim takes over when the budget drops or reduced flashes is on.
The haze can return after measured recovery. Levels that require every lemming
show the cue for up to 1.5 seconds. Apple TV omits rescue lighting under its
effects budget.

Live playfields composite four cached gradient strips. Mac CRT draws the haze at
source resolution. Muted offscreen captures verify the haze, rim and reset in
Classic, Lemmings 2 and Lemmings 3. A 6K Mac bitmap check measured about 0.11 ms
of scene-side CPU draw time for each cue. The iOS and tvOS SDK checks pass.
Physical-device frame pacing and appearance checks remain open.

## Golden Path entry in 3.0

Mac, iPhone, iPad, Duo and Apple TV use **Start Golden Path** for the authored
route. A saved route uses **Resume Golden Path** with its position. The name
uses existing localised action templates. The saved playlist ID, queue and
Hot Seat ownership retain their existing format.

If progress survives without a queue, Mac and the shared touch and TV front
end start at the first unseen lesson. Deferred lessons remain in Revisit.
The existing unlock and replay behaviour can still use the whole route.

The Learning-33 candidate removes *It’s a trade off* from the shared Golden
Path and its saved queues. The original Oh No! More Lemmings pack keeps the
level. When an existing queue ends on the removed level, it resumes at the
last retained lesson and keeps the session and recorded clears. Isolated
source tests cover local reopen and an incoming saved queue.

Offscreen source checks covered the saved name, position, selected session
and normal return paths. The navigation audit checked 90 states, 2,160
layouts and 720 bitmap renders. The Lemmix iOS and tvOS SDK checks passed.
Signed device acceptance and the new authored course remain open. See the
[3.0 evidence register](ReleaseReadiness/3.0/README.md#first-implementation-slice).

## Journey breaks in 3.0

Take a break prepares up to six fresh Classic fan or supported NeoLemmix
levels around half the current Golden Path level’s difficulty. Mac, iPhone,
iPad, Duo and Apple TV use the same scoring and exclusion rules. They skip
recorded attempts and clears for the active players. If no suitable level
is ready, the current Journey stays open with its checkpoint.

## Keyboard help and gameplay control states

Mac groups the Keyboard Commands guide into Game, Audio, Menus and System.
Each page scrolls within the dialog, and shortcuts wrap in narrow windows.
The Help menu opens the guide from Classic, Lemmings 2 and Lemmings 3.
A double-click on a Classic or supported NeoLemmix release-rate arrow sets
the nearest allowed limit. A single click changes the rate by one step.

Selected gameplay controls use inset artwork on Mac and in the shared touch
and TV HUD. Input targets and selection rules stay the same.

## Community Playlists · 3.0

| Area | Mac | iPhone, iPad, Duo and Apple TV |
| --- | --- | --- |
| Browse, search, open, follow, publish, update and report | Shared hosted catalogue and profile-owned publication credentials. | Same service and local follow state. Apple TV displays a playlist code. |
| Save a copy | Keeps missing references, including Lemmings 2 and 3. Reopen after importing matching data. | Keeps the same ordered references and allows removal of unavailable entries. |
| Play | The playlist runner checks the exact revision for Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix. | Classic and supported NeoLemmix use the mobile playlist runner. Lemmings 2 and Lemmings 3 are preview only. |
| Link opening | Web preview offers both app links. The app waits for Home when a run is active. | Web preview opens the iOS app. Use Open link on Apple TV. |
| Acceptance | Local service and source checks. Production deployment and package acceptance remain open. | SDK checks and physical-device acceptance are separate. Check focus, input, link opening, missing packs and saved runs on each device. |

See [Community Playlists](CommunityPlaylists.md) for the release scope and
service contract.

## Gameplay HUD in 2.9

Classic colour Macintosh mode uses the original skill artwork and recessed
counters on Mac, iPhone, iPad, Duo and Apple TV. The shared renderer supplies
stone faces, outlines and selection states. Classic CRT, DOS and monochrome
modes retain their own artwork. The native Lemmings 2 and Lemmings 3 Mac
panels retain their authored layouts and controls. Supported NeoLemmix levels
use the shared Classic layout with the level's configured skills.

Phone portrait and landscape use different control arrangements. Landscape
iPad uses the adaptive deck. Duo updates the deck, menu and touch targets for
its current screen shape and pose. Apple TV uses the adaptive deck with
remote pointer targets and its own status presentation and effects budget.

Muted, offscreen 2.9 checks cover Mac skill artwork and counters, 30 mobile
artwork captures, 209 rounded-screen layouts and 256 phone, tablet and TV
HUD renders. The checks exercise the native Classic, Lemmings 2 and Lemmings 3
HUDs and a supported NeoLemmix fixture. Physical Duo touch and pose changes,
VoiceOver and Siri Remote input remain device checks.

## Terrain artwork in 3.0.1

Classic applies the full footprint of a dig, bash, mine or blast to native
artwork. This clears pixels in cells that have no DOS collision. DOS, Amiga,
colour and monochrome Macintosh artwork and the Custom fallback share the
same edit history on Mac, iPhone, iPad, Duo and Apple TV. Rebuilt terrain
keeps its current colour. Changing Mac artwork or colour depth keeps the live
attempt.

Rewind and new checkpoints retain the erase history. On mobile and Apple TV,
older checkpoints recover eligible cuts when their recorded moves reproduce
the saved state. A checkpoint without compatible moves still restores its
saved terrain. Replaying the skill rebuilds the erase history for that cut.

Offscreen checks reproduce the reported “Just dig!” shaft and confirm that
all 21 stray pixels clear. The mobile cache refreshes on the last sweep even
though the DOS collision mask is already empty there.

Lemmings 2 clears cuts from static and animated destructible custom terrain.
Native 2× artwork keeps its authored background colours around cuts. Cannon
rails use the same frame position on Mac, mobile and TV. Lemmings 3 draws the
authored background and traps under edited terrain in PC and Macintosh modes.
NeoLemmix clips terrain-only decals to surviving terrain after cuts. Lix imports continue to draw their exact mask.

Offscreen checks cover live edits, rewind, checkpoint loading, artwork and
display settings, and native artwork. Physical-device display acceptance
remains open. See the [3.0.1 checks](ReleaseReadiness/3.0.1/README.md).

## Apple TV menus and gameplay hints

Apple TV draws projected stone controls and recessed previews within their
existing targets. Native focus lights the control rim. Long pages include
focus stops for reading, and captions wrap at spaces. Settings scrolls beneath
the category tabs. Browse games and Quick play return to their Home actions.

On iPhone, iPad, Duo and Apple TV, the gameplay status bar offers a question-mark
button for hints where space permits. Closing a hint returns the player to
paused planning. Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix
levels share the hint action. The Apple TV pointer lights one enabled HUD
control at a time. Reduce Motion and Reduce Flashes keep this effect steady.

Muted offscreen checks cover 240 TV menu renders, 256 mobile and TV HUD
renders, and 12 Duo hint layouts across the four engines. The checks compare
focus, disabled states, captions and hit targets. The iOS and tvOS SDK checks
compile the shared source and the focused UIKit tests. Physical remote and
touch input, VoiceOver and TV frame pacing remain open.

## NeoLemmix starter pack

Ultimate Lemmix starts fresh Store installs in IchoTolot’s NeoLemmix
Introduction Pack on Mac, iPhone, iPad, Duo and Apple TV. Its 120 levels and
styles come from the pinned Store resource profile. Original Lemmings data is
optional. The normal NeoLemmix catalogue keeps the pack available after an
import. Existing NeoLemmix checkpoints use their original pack and level IDs.
A legacy starter checkpoint needs the original starter resources.

The release resources include the graphics for all four packs. The isolated
runtime check opens the 120 introductory levels and all 80 Fiat Lem! levels
without an import. The library can also use an imported pack's own graphics.
Store-installed first play, controller input, and save and reopen on physical
devices still need acceptance.

## About and version history

Mac, iPhone, iPad, Duo and Apple TV show each product's [offline release
history](Contributors.md#version-history). On Mac, select a version in the
index to read its notes alongside the list. On mobile and Apple TV, Back
returns to the selected version in the list.

**Play cracktro** starts the intro immediately on the About tab. Back stops
playback and returns to the overview. The 1.5-second delay applies only to
automatic loading screens. Both modes use the same music and motion settings.

**Watch showcase** is a separate About action next to the cracktro on Mac,
iPhone, iPad, Duo and Apple TV. It streams the matching product video on
demand using native player controls. Unconverted Store installations play
the Ultimate Lemmix reel. The standalone edition and Store installations with
a validated, activated original-resource bundle play the Ultimate Lemmings reel.
Back stops playback and returns to About; a network failure leaves the
offline About content available. Verify the hosted files and physical
controller/remote playback separately from source-level checks.

Package checks cover both histories. Shared rendering checks cover the index,
release pages and intro at phone, tablet and TV sizes. The iOS and tvOS SDK
checks compile the UI. Physical device input and audible playback need
separate verification.

## Contributor credits

About → Contributors keeps the Game Designer and Playtester credit and
Eric Lang's scoring system credit when the server or cache supplies an
older list. Both products use the same [installed music credits](Contributors.md#scoring-and-music-credits).
Mac shows all tracks in the scrolling pane. On iPhone, iPad, Duo and Apple TV,
short lists appear inline. Larger libraries have a Music index by source.
The index includes catalogued tracks used by NeoLemmix levels. A level's
reference to a music file does not establish that the file is installed.

Offscreen Mac checks cover the live and offline views with a test response.
Shared layout checks cover touch and TV targets. Physical device input
and the production contributor service still need separate verification.

## Game Center and Weekly Rescue

Rankings and solo progress share the GameKit sign-in handler. Local history
submits only under its bound Game Center account. Guests and a replacement
account can browse.

Weekly Rescue uses one recurring board. The opening rotation uses four
Introduction Pack puzzles with a fewest-skills score. Both attempt timestamps
must fall inside the same UTC week. Practice stays available without sign-in.
Mac and iOS can open Apple’s challenge composer on supported OS versions.
Apple TV can play and view ranks through the game’s own screen. Live scores
and invite handover require Apple service acceptance. The opening rotation
uses NeoLemmix.

## Cloud saves after reinstall

The shared library can restore a returning player during first-player setup
on Mac, iPhone, iPad, Duo and Apple TV. A fresh install keeps its starter
profile unassigned while it waits for existing progress. iPhone, iPad, Duo
and Apple TV can also open Cloud saves from setup to enter a code from
another device. Mac uses the Cloud Saves command in the app menu.

Isolated tests cover delayed discovery after reopening, offline reconnection,
an older archive with an empty primary player, and a restore through a second
library while the first is unavailable. Tests also cover Classic, Lemmings 2
and Lemmings 3 progress in one saved Hot Seat. Offscreen checks cover the
first-player controls on phone, iPad, Duo and TV. A signed reinstall with
production iCloud and physical devices still needs verification. See
[Cloud saves](CloudProgress.md).

## Apple TV remote controls

Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix levels share the
Apple TV pointer. Touch movement starts from where the thumb lands. The
clickpad ring moves the pointer in the pressed direction. Centre selects a
HUD control or assigns a skill. Skills is the first row in Game controls.
The Siri Remote stays available when the external gamepad setting is off.
Menus and the Lemmings 3 tool picker use native focus.

The Apple TV minimap keeps its top and bottom lines and any camera boundary
inside the level. The skill bank has a rounded end and keeps its full pointer
targets. Muted, offscreen checks cover the four aim directions, menu actions
and HUD targets. The HUD audit uses native Classic, Lemmings 2 and Lemmings 3
artwork and a NeoLemmix layout fixture. Physical Siri Remote input and response
still need a device check.

## Loading intro · 14 December 2026

Mac, iPhone, iPad, Duo and Apple TV use the shared cracktro artwork and original
MOD collection during startup checks, resource installation and longer loading
operations. The artwork appears after 1.5 seconds; completion never waits for
that threshold or for the current track. Existing navigation and cancellation
controls remain available over loading backdrops.

Mac submits the initial loading surface before checking restored resources and
scanning its Classic catalogue in background tasks. Menu and result surfaces draw
the cracktro behind their controls, including the Classic CRT presentation.
iOS and tvOS share the checking Home and the loading presentation controller.
TV migration supplies the same effective music settings as the other routes.

The 11 original MOD tunes and their unchanged credits are tracked in
`Resources/LoadingIntros`. Three files omit non-audio song-title and sample-name
labels that contained historical contact details; their sample and pattern bytes
are preserved. The manifest records original and packaged hashes. Packaging
verifies the collection and copies it into both products' app resources; widgets
omit it. The player resolves modules from the active restored resources, the
application bundle and the support/cache fallback. An older prepared mobile
resource profile without the complete collection fails packaging rather than
producing a silent intro.

Intro playback respects music enablement, menu music, mute and volume. Normal
music yields before the intro starts and resumes after it ends. App inactivity,
audio interruptions and authentication suppress playback without extending the
load. Reduced Motion, Reduced Flashes and static startup settings hold the
artwork still without changing the selected audio settings.

Focused checks cover module integrity and preserved music data, mobile package contents, restoration
export and active-resource discovery. Swift tests decode every original MOD to
in-memory audio samples; UIKit tests use fake playback to check loading/audio
lifecycle without audible output. Native compilation and test results are recorded
with the change's CI runs. Physical-device picture, input and audible playback
acceptance remain separate from those checks.

## Home background reveal

Mac, iPad, Duo and Apple TV reveal a loaded level backdrop through five
pixel sizes over about half a second. iPhone uses the same effect where
the boxed Home layout is available. The effect uses the loaded artwork
from Classic, Lemmings 2, Lemmings 3 or supported NeoLemmix levels.
Reduce Motion and Static Home Screen use the sharp image immediately.
The usual camera pan continues after the reveal. Device acceptance remains open.

## Schwizerdütsch interface draft

Ultimate Lemmings and Ultimate Lemmix register `gsw` in their Mac, iPhone,
iPad and Apple TV app bundles. The shared interface gives Duo, Classic,
NeoLemmix, Lemmings 2 and Lemmings 3 the same draft and English fallback.
Fluent-speaker review and physical-device acceptance remain open.

## Starter playlists · 26 November 2026

Mac, iPhone, iPad, Duo and Apple TV show starter collections and tiny journeys
under Collections → Playlists when all required levels are installed. The
[starter catalogue](LevelCollections.md#starter-playlists) uses Classic content,
including the levels bundled with Ultimate Lemmix. Existing personal collections
retain their Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix routes.

Starter playlists keep a fixed order and use each platform's saved playlist
flow. Mac also ignores duplicate cloud Journey snapshots that claim a run
owned by another session. The existing owner, queue position and Lemmings 2
reserves remain available. The offscreen Mac check covers menu targets, all 40
Holiday Fun levels, tiny journey launch and reopening the saved queue. The iOS
and tvOS SDK checks cover both product configurations. Physical touch and Siri
Remote acceptance still need device checks.

Starter playlists can mix official and bundled fan levels. Practical Jokes uses
the same shared route on every platform. The Mac resolves its fan packs before
it shows the playlists. A mobile catalogue test resolves all nine levels from
staged game data, checks each title and loads both fan levels.

Incomplete starter playlists stay listed with available/total and greyed
missing levels on every platform. Ultimate Lemmix offers the game asset
download as the single primary action on Mac, iPhone and iPad. Apple TV opens
Game Data instead, because it receives game data by transfer. The offscreen
Ultimate Lemmix app check renders the playlist without game data, checks the
greyed slots and the download target, and stops at the licence prompt.
On 2026-12-10 the rest of that harness did not compile. Its Settings checks
use removed APIs, and its integration hooks need helpers from the other app
tests. The starter check ran in a scratch build that stubbed those parts.
iOS and tvOS have SDK compile checks only. Physical-device acceptance is open.

## Creator Spotlight

Both products use the same monthly archive and original pack credits. Mac,
iPhone, iPad, Duo and Apple TV open each issue through **Collections →
Creator Spotlight**. Ultimate Lemmix includes the six matching Classic fan
archives for the first two issues. Ultimate Lemmings resolves those archives
from its fan library. The app checks the archive fingerprint before it
offers a level.

The Ultimate Lemmings 3.0.1 Mac Play menu has a star beside **Collections**.
It opens the same Creator Spotlight list when a published issue is available.

Clicking or tapping a neighbouring cover changes the selection. The
selected cover and Play can start the level. The existing keyboard and
controller routes remain available.

Archive identity was verified against the Store catalogue. Physical device
and App Store acceptance are recorded separately from source parity.

The February 2027 joint Spotlight uses 12 NeoLemmix levels from Fiat Lem!
on the same platforms. Each route checks the pack ID, level ID and source
revision before launch. Both products include all 80 level files. The Store
profile can use the player's NeoLemmix styles for pieces that it lacks.
Both engine builds matched the [CE frame check](LevelCollections.md#independent-ce-frame-check)
for all 80 current replays. This check used the shared simulation on Mac.
Physical-device acceptance remains separate.
See the [pack and Spotlight details](LevelCollections.md#creator-spotlight).

## Gameplay haptics

Classic, supported NeoLemmix levels and Lemmings 2 use a rising cue when the
nuke is committed, a final fuse cue when countdown timing is available, a heavy
first impact, and lighter, spaced follow-up impacts. Lemmings 3 has no global
nuke; its tool explosions use the smaller bomber cue. The building cue is a
short double tap at the existing bridge-finishing warning. A steel hit gives
a single sharp tap. Ordinary brick placement and other routine events are quiet.

A fatal landing gives a short, rounded thud; falling out of the level or
drowning does not. Positioned cues follow the visible playfield, favouring
the closest visible impact when several arrive together. A split-handle
controller steers left and right; single-actuator hardware plays a centred
version at the same distance. Offscreen events soften; very distant landings
stay silent, and the main nuke impact retains a minimum strength. The nuke
arm and fuse deliberately stay centred.

On supported iOS hardware, the built-in actuator also plays. Its strength
drops only after a controller actuator accepts the cue. A queued startup or
failed controller leaves the device cue at its normal strength. Hardware without built-in haptics
can still use a supported controller (DualSense first), including on Mac or TV. The gameplay
toggle is in Accessibility on Mac and mobile, and Audio on Apple TV. It is
local to each device and independent of sound volume and HD effects.

The cues are local presentation only. Game rules, saved inputs and replay
exports are unchanged. Rewind, pause, interruption and undo cancel an active
effect. Playback is muted during automated tests. Physical actuator feel and
controller hand-off need a device check; simulator builds do not establish feel.

## Lemmix without imported game data · 28 November 2026

On iPhone, iPad, Duo and Apple TV, bundled Journey names do not establish that
their original levels are installed. Home checks the current lesson's source
before offering it as Continue. Play keeps the Journey reachable with a No data
state; missing original sources open the existing Game Data import flow.
The authored Open Starter remains playable without original game data.

Starting or opening a Journey prepares and renders only its current entry on
the existing background worker before changing the library or preview page.
A new Journey is saved after that succeeds. Missing or damaged content leaves
the previous library and saved queue in place. Compact and wide level pages
require a successful preview before enabling Play, including cover activation.
Changing selection clears the previous preview before checking the next source.
Mac already rejects unavailable Journey entries before starting their sessions.

Fixture-free regressions cover absent and incomplete Classic sources, preserved
Journey and Hot Seat state, unsupported engines, and the authored-only starter.
Source review and whitespace checks pass. Native Swift tests, iOS/tvOS builds,
rendered unavailable states and physical-device acceptance require the Apple
build environment; they have not been run in this Linux workspace.

## Shared startup and level loading

The shared startup controller shows checking Home while resources and the
catalogue are loaded on iPhone, iPad, Duo and Apple TV. A delayed cracktro plays
behind the checking screen. The same visual/audio coordinator covers long level
preparation and installation. Completion, cancellation and errors remove the
intro and release its music ownership. See Loading intro above for the current
MOD packaging and accessibility behaviour.


## Settings navigation · 25 November 2026

Classic, supported NeoLemmix levels, Lemmings 2 and Lemmings 3 share
the category order. Mac keeps the active pane beside the category
buttons and places Back and Main menu below them. The pane scrolls
through its last setting. iPhone, iPad and Duo use grouped rows in portrait
and grouped tabs in landscape. Apple TV uses the same tab order
and keeps Previous and Next in place on paged lists.

Settings and short shared menus omit the decorative brick trim.
Short shared menus keep their navigation near the action rows.
The iPad and Duo backdrop follows the compact panel. Controls continue
to use the same frames for bitmap rendering and input. The offscreen
checks cover Mac mouse and keyboard targets, grouped rows, TV paging
and 720 navigation renders. The iOS and tvOS SDK checks pass. Physical
touch, Duo pose changes, VoiceOver and Siri Remote acceptance remain open.

## Preview, catalogue and save recovery · 25 November 2026

| Player task | Implemented behaviour | Verification boundary |
| --- | --- | --- |
| Browse then play | Campaign and collection previews inspect neighbouring levels without changing the active level. An eligible saved attempt can resume from its cover. The preview and its forward button use the same action. | Mac result footers, shared preview actions and Apple TV input geometry run headlessly. VoiceOver has owner sign-off. Physical touch has a separate check. |
| Recognise the sequel logos | The Play menu renders the original Lemmings 2 lettering at 2× resolution with a transparent background, a continuous copper stroke around the subtitle and coloured edge pixels with partial opacity. | Offscreen Play renders check both sequel targets at Mac, iPhone, iPad, Duo and Apple TV sizes. Physical-device checks remain open. |
| Find a fan level or a personal record | Fan and NeoLemmix catalogues offer search and completion filters. Profile → Statistics counts recorded attempts, distinct clears, stars and three-star levels. | Native Mac controls and shared phone, iPad, Duo and TV renderers. Legacy records contribute the information they retained. |
| Play native sequel fan packs | Choose Fan Lemmings in either sequel menu or select the game under Fan Lemmings → Browse packs. Lemmings 2 lists 408 fan levels and Lemmings 3 lists 125. All app profiles include the same 17 packs before the player installs original game data. Play requires the native game data. Players can still import additional packs. | All 533 levels loaded and advanced one tick with native assets. One checkpoint per pack reopened and rendered. The library lists each pack ID once after restoration. Signed builds, physical devices and cross-device service acceptance remain open. See the [sequel fan inventory](FanLevels.md#lemmings-2-and-3-in-30). |
| Resume a multiplayer Journey | Manual Apple TV transfer preserves an archived roster, turn, house rule, completions and a compatible mid-level checkpoint. Automatic cloud sync covers Journey progress. | Two isolated roots restored an exact Classic checkpoint. Offline and reconnect used a mock service. Physical transfers and production sync remain open. |
| Navigate while data arrives | A late preview or community total preserves the selected action. Cancelling a load prevents a delayed result reopening it. | Headless AppKit, shared bitmap geometry and portable load tests. UIKit routes compile against both SDKs. |
| Keep a focused menu action in view | VoiceOver focus on an enabled menu action is saved for the existing Back restoration. Scrollable menus anchor a width change to the visible focused row. Disabled actions can still be read. | The UIKit regression checks focus, its scroll position, the resized hit target and a late page refresh. Physical VoiceOver has owner sign-off. The Duo fold has a separate hardware check. |
| Keep focus through layout changes | The mobile HUD reuses controls by action. A closed speed chooser returns focus to the visible control after a width change. A temporary fold size preserves Ready and chooser state. | Narrow Mac pointer and accessibility actions, TV binding tests and shared HUD renders. VoiceOver and Siri Remote have owner sign-off. The physical fold has a separate check. |
| Step or rewind from Apple TV Game controls | The controls retain focus on the activated timeline action and let a pending rewind finish. Further Rewind presses can queue behind the current reconstruction while the level stays paused. Speed restores focus before the menu requests a native focus update. | A tvOS UIKit regression covers a deferred seek, queued rewind, and forward step through the shared controller. Siri Remote navigation has owner sign-off. |
| Replay moves after rewind | Off by default. Opt in under Gameplay to step forward through earlier inputs while paused. Read-only solution replay and Undo Nuke are unchanged. | The shared tests exercise default branching and opt-in replay on Classic, Lemmings 2, Lemmings 3 and NeoLemmix. |
| Resume after a fast rewind | On iPhone, iPad and Duo, Play resets to 1× and resumes on the same press. The first Pause press while running fast returns to 1×. The first rewind tip leaves the live rewind cue visible. | The iPhone simulator acceptance pass observed the corrected Play action and tip. The shared UIKit regression covers the Play and running Pause actions with four engine identifiers. Native Mac rewind-tip placement still needs visual acceptance. |
| Recognise Undo after ending a run | The shared pixel arrow fits inside the existing control on Mac and the shared touch and TV HUD. Native Mac L2 uses the same arrow and accessible action name over its Nuke target while its pre-nuke state can be restored. | The rounded HUD audit renders and checks hit targets during Undo. Check the visual state and input on physical devices. |
| Open or reposition the Duo | iOS scene geometry and reserved-region updates invalidate the current layout. Home forgets the two cached book panes when the hinge is flat, a different hinge divides the display, or the safe area or cutouts make the cached panes invalid. | The windowless regression covers same-size book-to-flat, missing hinge data, tabletop and new cutouts. The sideways simulator repro remains open for hardware acceptance. |
| Hear the Mac result and find its actions | The result announcement reports the attempt. Details opens and announces the level leaderboard. The rendered, accessible actions expose Replay when available across Classic, L2, L3 and supported fan content. | The offscreen result test checks the summary and Replay availability and activation across the three original games. Live VoiceOver has owner sign-off. |
| Read the third-star target | The star detail names the evidence when a target uses a best-known rescue or a verified maximum. Mac shows it in star help and Level goals. iPhone, iPad and Apple TV show it in Awards, as does Duo in single-pane mode. Duo split results show it in the goals pane. | Offscreen Mac and shared bitmap checks cover the labels and input targets. The single-pane navigation test typechecks for iOS and tvOS. Physical-device interaction remains open. |
| Read or hear a replay's recorded moves | Replay skill history uses each engine’s elapsed game time. A single backward step shows hundredths of a second when needed. On Mac the playfield reports the rewind distance. Touch and Apple TV also report their current rewind speed. Mac solution replay buttons expose their current action names separately from keyboard help. Touch and TV update the spoken skill history when it changes. | Checks cover clock conversion, the Mac bitmap panel and the shared UIKit history when seeking. Physical VoiceOver and Siri Remote navigation have owner sign-off. |
| Navigate a solution replay | Mac places play, move jumps, speed and a marked timeline under the Classic solution playfield. Options provides precise stepping and camera controls. iPhone, iPad, Duo and Apple TV use their existing replay controls for playback, speed, rewind and move jumps. | Offscreen Mac checks cover four window sizes, seek, restart, focus and return to the paused attempt. The continuous timeline is available on Mac. NeoLemmix and the sequels use action or movie replay viewers where available. |

The [UX checklist](UXRedesign.md) lists the repeatable checks and the remaining device observations.

### Blizzard 3 hints · 13 December 2026

The third hint for Holiday Lemmings ’93 **Check Your Hints!** gives the
release-rate clock cue and pins the Digger assignment on the level map. Mac,
iPhone, iPad, Duo and Apple TV share the checked timing and marker renderer.
The in-game and Records hint pages on touch and TV both show the marker.
The native replay saved all 80 lemmings for each tick at 5:54 on the clock.
Physical-device checks for the marked hint remain open.

## First profile, Home and gameplay HUD — 24 November 2026

| Player task | Shared behaviour | Verification |
| --- | --- | --- |
| Start or resume | Home presents one session-specific primary action and Play, Hot Seat, Profile and Community. Mac Home gives the default action a full-width row and scales the menu to 2× when space allows. Mac Play groups saved routes and game families. Play contains collections. Profile contains personal records and cloud saves. Mac Home also shows local and worldwide rescue totals immediately below the menu, refreshed on entry and local count changes; an unavailable worldwide total is shown as a dash and a known total is retained on transient refresh failure. Community shows the worldwide rescue count. | Mac offscreen bitmap renders, mouse and keyboard selection, mobile menu renders and the selected-session resolver. The 23 December muted offscreen tests verified Home at 1120×720 and 900×620, including known and unavailable totals, static accessibility text and no overlapping button targets; local rescue accounting and consent-independent read-only worldwide totals also passed. Physical Mac play acceptance remains open. |
| First play | Save the local initials and portrait, then offer participation if the service is configured and the player has no saved choice. The prompt includes an optional country team, initially No country, and a Privacy info button for the full disclosure. Changing the draft country does not enable sharing; Join commits the chosen country and Not now discards it. Either answer continues. The original game or open starter depends on the product and available assets. | An isolated Mac profile and consent page accepted initials and declined sharing with an offline transport. Reopening the stores retained both choices. Mobile profile controls were rendered at phone, iPad, Duo and TV sizes. |
| Inspect a moving level | Status fields occupy measured slots. The release-rate controls govern emergence. The transport displays the current simulation multiplier. | Classic, L2 and L3 engine-backed before/after renders. Four count snapshots per engine had identical after-rectangles. A one-skill NeoLemmix Redux level ran to tick 100 with unchanged control targets at three sizes. |
| Read the Mac gameplay counters | The flat Classic and NeoLemmix decks give the bitmap counters more height. The row doubles in size when all fields fit. | Offscreen renders check the Classic strip at 900 and 2120 points. Pointer checks cover the pause, rate and speed targets. |
| Finish an attempt | The outgoing music moves into a muffled result room over 0.6 seconds and holds until the player leaves. A new attempt waits for live play except for solo Golden Path continuity as described above. Results effects have their own output. | Muted ownership, hold and cancellation checks. Device listening is open. See [Audio coverage](AudioCoverage.md). |

The shipping Apple TV entry point uses the shared mobile frontend. TV controller bindings, focus layout and handover tests run without a physical remote. The optional controller that accepts custom TV source folders has its own menus. Mobile hardware, VoiceOver, full app launches and audible quality need separate acceptance. See [the redesign evidence](UXRedesign.md#implementation-and-verification--24-november-2026).

## Gameplay text size

Phone, iPad, Duo and Apple TV use larger bitmap captions and quantities in the
skill deck. Caption size follows the slot width. Long captions use an ellipsis
and keep their full accessible names. The Menu icon keeps the same input target.
The shared rewind and cursor counts use a 14-point bitmap at their base scale.
Replay history shows fewer rows when space is limited and keeps its text size.

Lemmings 3 on Mac draws its status fields in window coordinates. The fields
wrap to two lines in a narrow window. The cursor badge uses the 14-point base
size across the native Mac engines. The player can still select the larger badge.

Offscreen checks exercise phone, iPad, Duo and TV layouts, including narrow and
wide controls, rewind and replay states. Physical viewing distance, each language
and composited CRT remain open checks.

## First-use control tips and level maps

Classic, supported NeoLemmix levels, L2 and L3 share four brief tips for skill
assignment, returning to 1×, repeated rewind and moving the camera on the map.
Each tip appears once per local player profile and device. Profiles with an
existing run record start with tips hidden. Controls help offers Show control
tips or Hide control tips. The notices use game lettering and leave playfield
input, pause and speed under player control. Replays omit first-use tips.

| Platform | Map input and layout |
| --- | --- |
| Mac | Click or drag the level image. The flat Classic and NeoLemmix controls span the window with an eight-point inset. The L2 and L3 skill banks use the width beside their original transport artwork, which sits at the right edge at its native scale. The sequel map and timeline span the footer. Classic CRT uses its fixed source dimensions. |
| iPhone, iPad and Duo | Tap or drag a point on the map to centre both axes. Starting in a letterbox margin leaves the camera still. |
| Apple TV | Aim at a point on the map and press Select. The camera menu retains its entrance, exit and movement actions. |

The offscreen checks in `GameplayControlTipTests` verify dismissal, reopening
the preference, focus and speed. They render the shared sequel footer from
640 to 3440 points and exercise pointer and accessibility input. Native L2 and
L3 captures at 2558 points verify both edge targets and the transport size.
`MobileControlTipMapTests` verifies two-axis seeking, vertical adjustment and
camera bounds under square and non-square pixel aspect ratios. First-time
player observation, VoiceOver, touch and Siri Remote use still need hardware
acceptance.

## Speed selection and skill supply

iPhone, iPad, Duo and Apple TV show exact tiers beside the minimap when the
overview can accommodate them. Compact layouts offer a Speed chooser beside
the map when at least 120 points remain for seeking. The existing input
positions for skills, transport and the pedal stay fixed. iPhone, iPad and Duo
also offer exact speed selection from the pause menu. Apple TV
offers the same bitmap page under Game controls and restores focus to Speed on
return. Fixed mode offers the session’s normal and fast multipliers. Variable
mode offers 1×, 2×, 3×, 5× and 10×, with 25× when enabled. The shared mobile HUD
displays the chosen tier throughout the clock ramp and removes the arrow hit
targets in fixed mode. On native Mac, the wide flat Classic/NeoLemmix HUD and both sequel
footers have direct multiplier buttons. Shift-number shortcuts also reach each
tier in narrow windows and Classic CRT mode. Offscreen checks exercised the
mouse targets, accessibility actions, Shift release and the 700-point layout
boundary. Physical keyboard and VoiceOver acceptance remain open.

The live multiplier and speed tier buttons use the same Lemmings lettering and
size in the Mac and shared mobile HUDs. The renderer fits the lettering to
narrow controls and uses the compact pixel face when the font is unavailable.

Classic, L2, L3 and supported NeoLemmix use the shared mobile skill supply
state. A zero count with the unlimited flag retains full icon brightness in
the adaptive HUD. Read-only playback dims skills. Physical touch, Siri Remote
focus, VoiceOver and older-device timing require hardware acceptance.

## Mac fast-forward and skill input — 21 November 2026

Classic, supported NeoLemmix, Lemmings 2 and Lemmings 3 use the Mac effects budget.
Intel Macs start with speed trails and the full-screen speed effect off. Both
effects require full CPU and GPU quality. Late game updates count towards CPU
pressure, including delays between timer callbacks. Minimum quality disables
bloom and enhanced overlays. Classic and NeoLemmix also stop testing nearby
actors once the targeting rules identify the preferred eligible lemming.

During fast-forward, native Mac game loops draw one replay image per update.
Each image holds until the next one. Every logical tick keeps its audio and
time on the recording timeline. The replay draws the final state separately.
On the shared iPhone, iPad, Duo and Apple TV frontend, simulation continues on
callbacks that skip a visual update. Mac gameplay and solution replays use
elapsed time and the authored engine tick rate. The 25× setting applies to
the Mac solution replay controls.

Live speed controls measure delivered simulation ticks against wall time.
When a selected tier falls short over a one-second sample at steady speed,
the controls switch to the highest lower tier supported by that sample and
hide faster choices for the rest of the attempt. Starting a new attempt
allows the game to measure again. Returning to 1× clears deferred fast-forward
ticks. The shared clock and speed policy checks cover steady 25×, a limited
device and returning to 1×.

The policy check simulates sustained 25 Hz delivery on an Intel-class profile.
Actual fast-forward speed and click-to-action latency on a 2018 Mac still need
hardware measurements.

## Ultimate Lemmix restored app icon

After the game asset bundle activates the original artwork, Ultimate Lemmix
requests its restored Home Screen icon on iOS and tvOS. The app checks again
when it becomes active, including for players who already installed the bundle.
The Apple TV icon has separate layers for the lemming, Ultimate badge, logo,
shadow and background. Its icon catalogue compiles with the restored icon
registered as an alternate. Physical Apple TV parallax and switching still
need device acceptance.

## Lemmix Game Assets download — 21 November 2026

The Lemmix importer on Mac and the Game Data screen on iPhone, iPad, Duo and Apple TV
offer **Download game assets**. Each download asks the player to confirm they hold
a valid licence for the original Lemmings game on at least one platform. **Cancel**
has initial focus. **Agree and download** downloads the 253 MB pack from Archive.org. If the transfer or file verification
fails, the app tries GitHub. Build 111 uses GitHub directly.
The app checks the size and SHA-256, then installs the resources through the folder importer.
A player can cancel the transfer or retry a failed download. Audio settings
list the 18 optional soundtrack libraries once the pack is active.

The download button fills from left to right and shows the transfer percentage.
During installation, the full button reads **Importing resources**. If installation
is still running after 1.5 seconds, the cracktro starts behind the menu and stops
when installation ends.

The cracktro uses the motion and music settings. It selects a bundled original
MOD track when the player enables music and menu music.

Mac, iPhone, iPad, Duo and Apple TV share the Amiga-style copper bars, bitmap
sprites and scrolling checkerboard. On iOS and tvOS, app startup can also show
the cracktro after 1.5 seconds. Its loading message cycles through one, two and
three dots. Reduced motion holds the scene and shows three dots. Longer level
loads use the same cracktro alongside the existing loading and Back controls.

Offscreen checks cover the fill, retry reset, Cancel target and import backdrop.
Live playback and physical-device input still need checks.

On iPhone, iPad, Duo and Apple TV, a successful game-data install opens
Soundtracks when optional libraries are available. **Download All** shows
the combined download size and starts all remaining libraries. The button fills
as bytes arrive across the batch. Each library row shows its own progress and
can cancel its transfer. The Mac **Download** button shows progress for the
selected queue. Players can skip the offer or continue while downloads run.

Players can also open Soundtracks from Audio settings.

Offscreen checks cover the batch and library buttons. A local transfer reported progress through 100%.
A second transfer cancelled before installation. Physical-device acceptance
and a full hosted batch download remain outstanding.

Mac, iPhone, iPad, Duo and Apple TV refresh the DJ catalogue after each
verified install. A single-library download queues a track from that library
for the next level with music on. Apple TV scans the same cache directory
that the installer uses. See [Soundtrack journey](SoundtrackJourney.md).

On Mac, an offscreen check opened the agreement, cancelled, reopened it and accepted.
The app installed the pack and displayed all 18 soundtrack libraries. On iPhone,
iPad and folded Duo simulators, the check opened the agreement from Settings,
verified both touch targets and cancelled on two attempts. The folded Duo Home
screen places Settings clear of the camera and system status display.
A separate native check downloaded, installed and reopened all 23,001 assets.
The hosted ZIP matched the release checksum. The iOS and tvOS device builds passed.
Physical-device input and interrupted transfers still need device acceptance.
Build 110 requires manual folder import. [Game Assets release](https://github.com/ErikVeland/Lemmings/releases/tag/ultimate-lemmix-game-assets-1)

On 24 November, an iPhone simulator reproduced the build 112 import failure with
the published pack and the archived iOS app. The installer rejected the signed
inventory because it contained the new `FanRuntime` folder. The corrected importer
retained that folder, installed all 23,001 assets and verified them on reopen.
The simulator also reproduced a transfer that stayed at 0% while data arrived.
The corrected downloader reported progress through 100% from the GitHub mirror.
A separate check cancelled the Archive.org transfer at 1% before import.
iPad, Duo, Apple TV and physical devices still need this build-specific check.

## Lemmix button backgrounds — 20 November 2026

Ultimate Lemmix forbids pale blue button backgrounds. The shared Lix background
generator now uses dark stone and moss colours for normal, selected, pressed and
disabled states. Native Mac, shared bitmap and mobile adapters use this generator,
as do fallback HUD rock tiles. This covers source paths for Mac, iPhone, iPad,
Duo and Apple TV without changing engine behaviour or input rectangles.

The focused artwork check passes offscreen with muted audio. It verifies sixteen
size/state combinations, dark faces, absence of blue backing pixels, disabled
opacity, bevels and bitmap bounds. The rendered control sheet was inspected.
The old palette failed the new colour check before the fix. Full app builds,
engine suites and physical touch/remote acceptance were not run for this change.

## Rejected skill assignments — 20 November 2026

Classic, NeoLemmix, Tribes and Chronicles use shared messages for rejected
skills. Mac shows the reason in a bitmap notice. The shared iPhone, iPad, Duo
and Apple TV interface shows the reason and announces it to VoiceOver. The
existing rejection cue still plays where the input route supports a sound.

In the Mac Tribes game, a rejected input keeps the original forward-scrub
history. An accepted edit or explicit resume starts a new timeline and releases
held pointer input. Mobile and Apple TV retain their existing rewind behaviour.
Device layout and physical input acceptance remain open.

## HD effects on iPhone, iPad and Duo — 27 November 2026

Duo and Apple GPU family 7 or newer keep full visual quality with HD effects
enabled. Low Power Mode, RAM tier, routine heat and frame timings no longer
remove the enhanced overlay on these devices. A memory warning or critical heat
can still suspend the extra Metal surface temporarily. Older iOS devices retain
adaptive effects, and Apple TV retains its existing limits. Audio pressure
management stays independent of the visual policy.

The shared iOS playfield applies the policy to Classic, supported NeoLemmix,
Tribes and Chronicles. Cinematic explosions respect the app's Reduce Flashes
and both the app and system Reduce Motion settings. HDR brightness still requires
an HDR display; the cinematic explosion can render without HDR headroom.
Policy tests cover the foldable override, overload and pressure recovery. Folded and unfolded Duo playback still requires a physical check.

## Lemmix stone controls, icons and effects — 18 November 2026

Shared stone sockets now remain active with Lix characters. Home rows, gameplay
sockets and timeline controls use the same texture renderer. A generated fallback
works without imported Mac artwork. Lix skill and transport icons fit their
visible pixels instead of their transparent source cells. Input bounds stay intact.

Mac and mobile Lemmix restore added HD effects once, without clearing accessibility
reductions. Later preference changes remain intact. Apple TV keeps its existing
effects budget. Classic, Tribes and Chronicles retain the shared rewind, ghosts,
Hot Seat, hints and modern controls. Engine source is unchanged.

The local Mac packaging option `ULTIMATE_LEMMIX_LOCAL_REMIX_SOURCE` includes six
credited MandelSoft traditional and classical remixes. Their catalogue identities
remain distinct from Lix compositions. Automatic fallback can select these remixes;
an explicit Lix choice still selects Lix music. A stale Amiga music choice switches
to Adaptive DJ when its tracks are absent. Shared mobile playback supports the
same catalogue when installed. This local option does not change hosted packs or
public release approval. See [music source evidence](MusicSourceAudit.md).

Adaptive DJ plays the opening score before it rotates through installed
gameplay compositions on Mac and the shared iPhone, iPad, Duo and Apple TV
frontend. Classic and Oh No! complete the opening theme rotation. Lemmings 2
and Lemmings 3 use each tribe's opening score. NeoLemmix and Golden Path keep
their assigned music routing. Track selection uses the level position across
retries and saved runs. See [Soundtrack journey](SoundtrackJourney.md).

The arm64 Mac build and strict signature check pass. Silent offscreen captures
verify the full Home screen and compact footer targets. A focused native check
verifies icon sizes, generated stone, music selection and effects restoration.
The [local build record](ReleaseReadiness/ultimate-lemmix-2.4.2-build108/stone-hd-local.json)
identifies the app and retained evidence. Broad suites, Intel and notarisation
were skipped for this manual candidate.
Mobile touch, TV focus, physical HDR output and audible playback require manual
acceptance. Local checks remain offscreen and muted.


Source audit: 26 October 2026, Australia/Brisbane. This register describes the
working checkout. It does not establish availability in an installed release.

Applicable capabilities belong on Mac, iPhone, iPad, Duo and Apple TV. Input,
layout and file transfer may adapt to the device. An engine label, shared
protocol or visible settings choice does not prove that its implementation is
connected. Check the session, renderer, input route and persistence path.

## Level catalogue checks — 17 December 2026

The full build and the Store installation with v2 game data contain the
same campaign, Classic fan, sequel fan and NeoLemmix level files. The
installation test compared the paths and file contents in temporary storage.
It also checked the NeoLemmix styles, character sets and sounds after restoration.
Before setup, the Store app already includes the 17 sequel fan packs. The
original game data supplies the assets that both native engines need.

The [fan library](FanLevels.md#browsing) has one entry for new players,
an alphabetical pack index across engines, credited creators and a link to
collections and playlists. Search accepts pack names, creators, engines and
LLDB numbers. The sequel menus open the matching fan library. The compact
and wide mobile menus use the same action.

The five prepared resource sets have identical paths and SHA-256 hashes
for all 9,818 NeoLemmix files. The [NeoLemmix inventory](NeoLemmixBundling.md)
includes 70 styles and two additional character sets.

The shared runtime opened all 7,985 catalogue entries, advanced each simulation
and rendered a frame. The tests used temporary storage and the release data.
For Lemmings 2, the test used Skip to advance through each tribe.

| Engine | Campaign levels | Fan levels | Entries checked |
| --- | ---: | ---: | ---: |
| Classic | 352 | 6,016 | 6,368 |
| Lemmings 2 | 120 | 408 | 528 |
| Lemmings 3 | 90 | 125 | 215 |
| NeoLemmix | — | 874 | 874 |
| Total | 562 | 7,423 | 7,985 |

Set `LEMMINGS_RELEASE_RESOURCES` to the prepared app resources directory.
Run `NativeReleaseCatalogueTests` and `NeoLemmixReleaseCatalogueTests`
through `Tools/UITestRunner/run.py` with its default muted, offscreen settings.
The artwork check also rendered all 874 NeoLemmix levels in both artwork modes.
Complete solution replays, signed builds and physical device input remain
separate checks.

## Lemmix Mac launch and lettering — 18 November 2026

The local full-collection follow-up generates the starter data during packaging.
It no longer assumes that ignored DAT files exist in a fresh checkout. Native
loaders decode three starter levels, seven Classic campaigns, 120 Tribes levels
and 90 Chronicles levels. All 794 NeoLemmix levels resolve their style folders
after the local candidate adds the missing community styles. The 535 fan archives
match the local collection byte for byte. Their catalogue contains 6,020 entries
before duplicate and compatibility exclusions. These checks do not prove every
level can be completed.

Ultimate Lemmix now has an app-owned logo derived from the existing wordmark,
with Lix characters. Its character preference is separate from Ultimate Lemmings.
Mac and mobile resource imports preserve that preference. The asset-parity
fixture explicitly selects Original artwork when it compares original assets.
The shared logo frame check passes with original game data present. A separate
product probe confirms that Ultimate Lemmings retains its original logo and
character default. The Mac Home parade follows the selected character artwork.
The NeoLemmix Home count updates even when a starter or imported Classic campaign
cannot use the immutable catalogue cache. Mobile
startup-logo packaging and physical-device acceptance remain separate work.
Silent offscreen captures of the packaged Mac app show the new logo, Lix parade
and populated counts at 2560 by 1408 and 900 by 620 points. At the compact size,
scrolling exposes the profile and playlist controls with visible input targets.

Local Mac builds include the original Lemmings lettering pack. The shared
renderer retains bundled lettering after a resource import. Compact HUD labels,
countdowns and the Mac widget use the same font family. The Lix artwork choice
remains separate from typography. The two products retain separate release branches.

A silent offscreen capture verifies both original font faces at seven sizes,
including compact HUD text. A fontless imported bundle does not remove the
bundled lettering. The original 188 glyph files match their recorded pixel hash.
The packaged Mac app submits its opening page before requesting full screen.
A separate copy with isolated storage produced an offscreen opening-page capture.
The runner rejects full screen and prevents focus, so this does not verify the
physical full-screen transition.

This is a local arm64 candidate. Automated suites, release audits, Intel builds
and notarisation are skipped under the local-build policy. Physical full-screen
transitions and iPhone, iPad, Duo and Apple TV acceptance remain unverified.
Mobile and TV packaging still require separate original-font resource validation.

## PR 33 integration repair — 18 November 2026

The consolidated source had replaced current mobile controllers, HUD controls,
audio-session handling and presentation interfaces with older versions.
The repair restores these shared interfaces for iOS and tvOS and keeps the
Lix artwork adapter and TV colour effect.

The shared library owns Lix artwork types and the imported-resource state.
Classic, Tribes and Chronicles retain timeline hints. TV fine targeting can
select an already-assigned worker without changing its assignment state.
Journey revision 32 and isolated integration-test checkpoints are restored.

Local validation: 663 shared Swift regression tests and 115 release-tooling
tests pass with muted audio. The Swift checks cover isolated journey import,
reopen and offline/reconnect cases. Hosted CI validation is pending.
Rendered input targets, physical devices and hosted sync services remain
separate acceptance checks. No foreground test windows were opened.

## Ultimate Lemmix loaded assets — 17 November 2026

Build 108 retains the full 2.4.2 application with unchanged NxlvKit. Complete
owned import selects Original presentation and preserves all seven Classic
campaign identities. Exact sanitised L2/L3 data retains native checkpoint
identity without copying unused DOS drivers. Unknown or modified data remains
distinct.

Reference resources, live import and cold restoration pass the focused native
comparison. Menu/control contracts and representative Classic/Neo pixels match.
All 794 Neo catalogue entries match. Native recovery retains paused state,
roster, next turn and archived Hot Seat queue position. L2/L3 host frames and
checkpoints match. The control matrix passes 67 exact rendering comparisons.

The Store widget now receives selected owned artwork through its declared App
Group. Eighteen injected-container native clock renders match. iOS and tvOS
device-SDK builds compile as 2.4.2 (108), with the widget and Top Shelf retained.
Mac arm64 build 108 passes strict ad hoc signature verification and is in Downloads.

These checks use the current full frontend against the two resource sources.
They do not run the unmodified published executable. Physical input, audible
audio, UIKit, signed App Group access and hosted services remain separate
acceptance checks. No broad corpus or release audit ran. See the
[build 108 record](ReleaseReadiness/ultimate-lemmix-2.4.2-build108/README.md).

## Ultimate Lemmix full-game baseline — 17 November 2026

The separate Lemmix variant now starts from the full 2.4.2 application at
`b294d3b7`, with unchanged NxlvKit fingerprint `9a246f97`. Earlier 0.1 Lemmix
builds used the stale 1.8 checkout and do not establish feature parity.

The Mac build retains the full current frontend. The new iOS and tvOS targets
reuse the current mobile frontend, widgets and TV transfer routes. Licensed Lix
presentation and local owned-resource selection adapt the resource boundary.
They do not select a smaller engine or frontend. The authored starter uses the
existing Classic session without an original sprite bank. Original imports
still require their normal source data.

Mac 2.4.2 build 107 compiles, passes its ad hoc signature check and is open for
manual testing. The separate iOS and tvOS 2.4.2 build 107 targets compile against
their device SDKs, including Desk Clock and Top Shelf. The actual GameArt
package compiler receives the Store condition. These mobile outputs are unsigned.
Physical-device gameplay, import, input, audio and service acceptance remain
pending. No Simulator, automated suites or release audits ran for this candidate.
The engine source is unchanged. See [Ultimate Lemmix](UltimateLemmix.md) for
resource coverage, import behaviour and distribution limits.

## HUD target clearance — 5 November 2026

The shared mobile HUD joins controls within each clear bank. It keeps targets
outside the Duo hinge, even when the gap is less than one point. The optional
navigation rail uses the standard deck if the skill row and Nuke cannot fit.
Layout tests cover the current adaptive tablet and compact phone decks.

All 39 layout tests and 44 session and presentation tests pass. Eleven muted
offscreen renders verify the hinge and rail targets, including NeoLemmix's
21-skill bank. iOS and tvOS SDK compilation passes. Physical touch acceptance
remains a device check.

## Shared session allocation cleanup — 4 November 2026

Classic, L2, L3 and NeoLemmix now build sprite-ID and minimap-point arrays in
one pass, without temporary filtered actor arrays. Classic also scans bomb
countdowns lazily. The shared mobile/TV sessions preserve actor order and each
engine's existing visibility rules. Mac-specific session code is unchanged.
No simulation, replay, checkpoint or storage format changed.

The native Mac-hosted build and 44 focused session/presentation tests pass
with muted audio and no windows. The initial broader run found 160 existing
layout assertions failing in `MobileAdaptiveLayoutTests` and
`MobilePortraitHUDTests` before these source edits. That run was stopped before
its full content-corpus checks finished. The 5 November HUD checks close those
layout failures.
The iOS and tvOS SDK builds compile all eight shared modules and both app
entry points without a Simulator launch. Physical-device acceptance was not
repeated. Existing release receipts retain their original source limits.

## 2.4.1 Mac release and shared source — 3 November 2026

The shared worker selector retains its four-engine coverage, explicit touch and
controller choices, saved preference and checkpoint identity. Native tests now
exercise the mobile session adapters on the main actor, matching gameplay’s
execution context. The prior cooperative-pool test run overflowed L2’s native
step stack. Draft targeting labels and the retention tooltip are supplied in
all eight translated packs. Human language review remains open.

Shared cloud sync now releases cancelled lifecycle waiters and checks
cancellation before import, provider writes and a new successful status.
CloudKit and the hosted/iCloud transport check cancellation after asynchronous
preparation and account checks. An already submitted write can finish. Local
progress remains available for the next sync attempt. These shared changes apply
to Mac, iPhone, iPad, Duo and TV. Mac flushes its local checkpoint and records
before the quit decision and bounds its cloud wait to three seconds.

Mac Home caches the initial bundled L2 campaign for completion counts, then
restores current progress into a copy. Imported roots bypass this cache.
The native harness measured the repeated read at 219.0 ms before and 0.4 ms
after. This is a local unoptimised harness comparison, not a device deadline.
L3’s measured repeated read was 5.2 ms and was left unchanged.

Seventy-four focused tests pass for selection, real native-session assignments,
checkpoint identity, cancellation and isolated save merge/recovery. Native L2
runtime checks include 120 recorded campaign completions. L3 runtime and targeting,
Classic replay and Neo replay checks pass. Preserved fixture hashes match.
Mac crowd/footer, Settings and release-note render/input checks pass offscreen.
Representative captures were inspected. The published full and slim Mac apps
support Apple silicon and Intel. Both strict signatures, notarisation tickets and
Gatekeeper checks pass. Both enable CloudKit with the Production profile and
shared container entitlement. The live Production schema matches the accepted
2.4 schema. The exact release tag, seven public downloads and signed feed verify.
The earlier local arm64 development build had CloudKit disabled. That limitation
does not describe the public apps. Physical input, live cross-device sync and
physical mobile/TV acceptance remain separate. Both device archives build with
Xcode 27.1 and export with production CloudKit profiles. Apple accepted iOS build
44, then TV build 19, on 4 November. Both are Waiting for Review in TestFlight.
SDK compilation does not establish physical-device acceptance.
See the [release record](ReleaseReadiness/2.4.1-build105/README.md).

## Active-skill crowd targeting — 2 November 2026

The existing builder preference now also prefers eligible lemmings actively
using a skill over ordinary walkers within the existing pick region. This
supports transitions such as Digger to Basher without selecting a nearby walker.
Shared native-action classification covers Classic, Lemmings 2, Lemmings 3 and
supported NeoLemmix. Finishing a skill retains that actor's priority while walking
until it enters the falling state. A climber walking off its completed bridge
therefore stays favoured until it falls. Landing does not restore the flag;
another active skill does. Passive permanent abilities and carried tools alone
do not receive worker priority. NeoLemmix uses its native action instead of its
fallback sprite pose.

Mac hover, clicks and canvas targets retain the worker before approaching-crowd,
brief hover-retention or ordinary silhouette overrides. Mobile session adapters
supply the same worker information and native per-control preferences to the
shared iPhone/iPad/Duo/TV selector. The separate TV development controller also
accepts the targeting settings. Explicit held touch selections, controller actor
locks and L3 manual carriers remain authoritative. Repeat-Build and bomb-blocker
priorities remain, including the separate bomb-blocker opt-out. Native skill
eligibility, supplies, simulation rules and input bounds are unchanged.

Each actor records the preference on native action transitions, independently of
rendering and pointer queries. Copied rewind states and encoded checkpoints carry
it; native input replay reconstructs it. Missing legacy metadata decodes safely.
The metadata is excluded from gameplay equality and reflective recovery hashes,
preserving existing save validation and replay identity.

The saved `favorBuilders` key retains the player's existing choice. Settings now
describe active skilled lemmings/workers. Presentation presets continue to
preserve assistance choices. The changed labels and tooltip use English fallback
where translations are not yet supplied.

Validation in the Linux workspace: 38 focused Swift tests pass for the actual
shared selector, precision bounds, held touch selection, all four native actor
declarations and their action observers, retained worker history, checkpoint
encoding/legacy decoding and gameplay identity. Nine fixture groups also pass
for the actual L3 selector. Swift 6 syntax parsing passes for changed source and
test files. The portable harness uses Foundation geometry and extracted native
declarations with their original implementations. Recovery encoding uses an
uninstantiated type-only stand-in for an unrelated simulation type check. It is
not an Apple SDK or complete simulation build. Native Classic/L2/L3 regression
cases are added for crowd priorities, real skill transitions, bridge completion,
falling and checkpoint restoration. Their full runtime execution, rendered
settings/reticule checks and physical Mac, iPhone, iPad, Duo and Siri Remote
acceptance remain pending.

## Owner release confirmation — 1 November 2026

The owner confirmed that all release checks are complete and green. This closes
the reported audio, Duo gameplay, and rendered-state acceptance blockers for
release. The confirmation did not include separate device logs or measurements.
Older entries below retain the evidence and limits recorded when those checks
were open.

iPhone, iPad and Duo use the same mobile frontend. The normal TV application
uses that frontend with remote/controller, focus and LAN-transfer adapters.
The older standalone TV development shell is not the production parity baseline.

## Mac accessibility footer hotfix — 1 November 2026

The source correction for [issue #30](https://github.com/ErikVeland/Lemmings/issues/30)
keeps each footer action and its rendered frame together. The previous five-button
Home footer indexed a four-label accessibility array and trapped on Donate.
Typed action identities now supply the correct labels and callbacks for Home and
the four-button fallback overlay, including Leaderboards, Playlists and Donate.
Mouse, keyboard and accessibility activation share the same action dispatch.
The correction covers flat and CRT Mac presentation through their existing shared
accessibility method. It does not change the mobile/TV frontends or game engines.

Source review confirms the mapping. Test suites and test-running audits were
skipped under the non-engine Mac release policy. Native Mac compilation,
Magnet/VoiceOver acceptance and signed package publication remain pending; this
entry does not establish a released fix.

## Touch rewind and nuke states — 31 October 2026

The controller poller now releases only its own rewind chord during reset. This
preserves a held touchscreen rewind when no controller is connected. A muted,
hostless iOS test fails on every one of 180 polls with the old reset and passes
with the correction. Controller-owned and TV timeline release paths remain.

The shared HUD renderer gives Undo the Pause glyph clearance. Armed nuke uses
the full selected socket border instead of an outline at the shorter safe-area
rectangle. All 135 windowless Classic/L2/L3 state and target renders pass across
iPad and Duo poses. Native iOS compilation passes. Manual touch, TV, Mac and
supported NeoLemmix acceptance remain pending.

Gen8 build-42 audio is owner-accepted. Duo nuke audio first crackled, then sounded
clean during the USB capture. That intermittent fault remains open.

## Audio command scheduling — 31 October 2026

The physical Gen8 control is installed 2.3 build 36. The owner reports clean
level-start and nuke audio, with occasional dropped effects. Build 41 passed owner
listening checks on the Gen8 for menu music, level start,
heavy nuke, pause/resume and Home-to-saved-level Resume. The owner also reports
faster loading and correct restored state. Other devices and audio routes remain
unverified. Shared mobile/TV Resume now prepares the saved session directly, without forcing a preview render first.
Direct and cached-preview restoration preserve the tested sequel checkpoint.
Build 42 also removes per-level saved-Journey reads from browser configuration
and replaces misleading preparation controls with a loading page. Shared
iOS/tvOS source retains Back/Home cancellation, level unlock rules and Ready.
Rendered loading states and targets pass headless checks. Build-42 physical
acceptance remains pending.

Mobile effects preparation, Resume, cues and shutdown now use one ordered worker
across Classic, L2, L3 and supported NeoLemmix, including iPhone, iPad, Duo and TV.
Pause cancels pending cues. Replay export awaits its sound-library snapshot.
An operation already running still finishes before shutdown. Native Mac effects
lifecycle calls remain synchronous and are an explicit outstanding source gap.

Tracker restart preparation no longer makes Resume wait for its synthesis worker.
Recorded PCM avoids per-sample work when no loop-seam correction is active.
Those changes apply to shared Mac/mobile/TV music and DJ transports. Focused
control, recording and muted live-clock tests pass. iOS/tvOS frontend compilation
passes. These host checks do not establish physical playback. Gen8 acceptance
is separate. The original Duo long-loading report still needs device verification.
See [runtime performance](RuntimePerformance.md#resume-blocking-and-23-comparison--31-october-2026).

## Effects startup scheduling — 31 October 2026

The shared-host-time scheduling experiment crashed on the physical Gen8 in build
40. Its unsigned clock subtraction trapped during effects startup. Build 41
restores 2.3's buffer-before-player startup order and removes the host-time offset.
This shared source serves Mac, iPhone, iPad, Duo and TV, including Classic, L2, L3
and supported NeoLemmix. Spatial processing, voice budgets and pending control
fixes remain. The owner accepted the listed build-41 paths on Gen8. Duo, Mac,
iPhone and TV playback and other audio routes remain unverified.
See [runtime performance](RuntimePerformance.md#gen8-recovery-against-23--31-october-2026).

## Mobile effects responsiveness — 31 October 2026

The shared effects player no longer waits for its PCM worker when output is
already active. On iPhone, iPad, Duo and TV, active lemmings keep the effects
graph ready. An empty level can still park it, and pause and background still
suspend it. The existing device voice limits remain in force.

A muted offline check holds the worker busy and verifies that an active resume
returns without waiting. It also checks a mass-explosion mix for finite,
limited output. Simulator builds pass for iOS and tvOS. Physical-device frame
timing and power use remain unverified. The owner accepted heavy nuke playback
on Gen8 build 41; other physical devices remain unverified.

An unchanged nuke state now skips the effects worker handoff. A muted check
holds that handoff busy and verifies that the unchanged update returns. It
also verifies that nuke state changes still start the cue. This removes one
source of contention; it does not establish the cause of the reported audio
crackling. The full debug audio performance run still fails its combined
output-energy and timing assertion. Duo audio and gameplay remain release
acceptance blockers until verified on the device.

One host debug diagnostic took 165 ms for 16 blocks with the control lock held
and 151 ms without it. Both exceeded the check's 100 ms limit. This sample
does not isolate a lock wait or establish performance on a device.

The active effects resume and an unchanged camera update also skip the voice
handoff. Camera movement and pressure-limit changes still update the voices.
Tracker tempo updates use a separate short lock, so a failure or nuke
transition does not wait for a whole synthesis buffer. Muted checks reproduce
the former waits and cover the new handoffs. These changes do not establish
that the reported crackling or Duo stutter has stopped.

Vari-speed used to repeat the same voice-limit handoff during its speed ramp.
Unchanged limits now skip that handoff, while pressure and limit changes still
apply. First use of the speed or explosion light also built Metal pipelines on
the gameplay thread. The same setup took 560 ms in one muted Mac measurement.
The mobile renderer now prepares those pipelines on a background worker and
keeps a bounded queue of pending explosion effects. Cancellation discards stale
results. This can delay the first light effect while preparation finishes.
Rendered effects, Duo timing and audible playback remain unverified.

When effects output is suspended, the engine pauses before its worker stops.
The worker stop now runs in order without holding up the suspension caller.
Resume waits for that stop before restarting, so old queued effects cannot
play after a rapid return. A muted offline check holds the worker for 300 ms
and verifies both paths. Rapid resume can still wait for the worker. Screenshot
capture, folding, multitasking and audible device transitions remain unverified.
Idle music rewind cancellation no longer waits for its worker. Active rewind
cancellation and final effects graph teardown can still wait for their workers.
Repeated background notifications now share one audio-session deactivation;
a failed deactivation remains retryable. Muted checks cover both cases. No
app-specific screenshot handler was found in the source audit; that does not
establish how system screenshot capture affects playback.

## Mobile startup and Game Center audio — 31 October 2026

The iOS launch storyboard and the loading screen use the same full-view logo
geometry. The loading screen adds the hourglass. The shared startup renderer
also uses the full view on tvOS. The iOS menu and level music wait for the
initial Game Center authentication callback when cloud progress is available.
The existing menu startup delay starts after the music is allowed to play.

The iOS and tvOS simulator targets compile. The launch storyboard compiles,
and a muted, windowless artwork check covers four viewport sizes. Game Center
authentication, the launch transition and audible first-start playback still
need physical-device verification. The tvOS system launch screen currently
shows a black background before the shared loading screen.

## Duo menu obstructions — 31 October 2026

On an undivided Duo display, the library and in-game menu canvas use the full
viewport. The canvas adjusts action frames against reported obstructions as the
page scrolls. Drawing, touch and accessibility use those same frames. The level
browser and solution selector adjust their control rows around obstructions.
Fixed navigation uses the clear part of its own row. Original-media menus use
the shared scrolling path. Divided poses retain their pane layout.

The iOS and tvOS simulator targets compile. Muted, windowless geometry checks
cover representative settings and pause pages at three display sizes and text
scales. Other checks cover Home at one size and browser and selector targets at
three sizes.
The checks do not cover every page, obstruction combination or live UIKit
gesture. Home retains a clear-rectangle
fallback when its content cannot fit or its controls cannot be placed. The
shared action adjustment retains the original frame if no clear placement is
found. Physical Duo pose transitions, scrolling, touch and accessibility remain
device acceptance checks.

Opened-screen follow-up, 31 October: Fixed rows and menu actions now use UIKit's
horizontal corner clearance and per-corner display radii. Library pages, Home,
gameplay headers, pause and Ready pages, and the solution selector apply these
zones before camera and hinge obstructions. Artwork and action targets share
the adjusted frames. Original-media pages and Desk Clock content use the same
corner obstructions. iOS and tvOS SDK builds pass. Physical Duo corner fit,
poses, touch and VoiceOver remain device checks.

## Saved-level loading and preview activation — 30 October 2026

The shared iPhone/iPad/Duo/TV preparation actors use one serial worker with an
8 MiB stack. This removes the cooperative-worker stack exhaustion reproduced
while stepping L2 in the Beach resume regression. It keeps Classic, L2, L3 and
supported Neo preparation off the UI thread. L2/L3/Neo checkpoint reconstruction
checks cancellation between ticks. Wide layouts show the level detail page and
its opening preview during restoration instead of a carousel whose artwork has
already been suspended. Compatible saves retain their existing format and
identity. Mobile Journey playback remains Classic-only.

Level previews dispatch the page's existing forward action: Play, Ready,
Resume, Next or Retry, with the same availability and loading guards. The shared
mobile/TV canvas exposes the preview to touch, focus and accessibility; TV keeps
its neutral-activation guard. Full-image QR codes and original movies retain
their separate controls. Mac carousel clicks and accessibility presses select
and start the clicked level through the existing launch callback. Locked and
unavailable cards remain blocked. Native L2's briefing already starts from its
preview region.

Validation: 30 focused preparation/checkpoint/rewind checks, two shared preview
action/layout checks and two native Mac input/layout checks pass with isolated
saves, muted audio and offscreen windows. The Beach regression reopens a
2,000-tick save, matches the restored state hash, rewinds and returns to the same
state. Forty-eight native preview renders cover Classic, L2, L3 and Beach at
phone, landscape, tablet and TV sizes; representative captures were inspected.
The optional Cellbash fan fixture is unavailable and was skipped. iOS/tvOS SDK
modules and app entry points compile; the final frontend and UIKit preview input
tests typecheck for both SDKs. UIKit test execution, physical Duo touch/resume
timing, Siri Remote/VoiceOver delivery, the user's exact save and hosted sync
remain separate acceptance checks.

## Rewind responsiveness — 29 October 2026

Classic keeps a small recent cache alongside its long history. The mobile and
TV sessions for Lemmings 2, Lemmings 3 and NeoLemmix retain bounded in-memory
snapshots and reconstruct older positions from their full input logs. Snapshot
caches are not written to saved checkpoints. Saved action replay playback uses
native history where compatible and reconstructs in cancellable batches otherwise.
Classic replay reconstruction also yields between bounded batches. Actual memory use,
responsiveness and Siri Remote interaction on older Apple TV hardware remain
device checks.

The shared frontend now schedules held rewind from its game frame loop as well
as touch callbacks. Isolated TV L2 taps remain single-frame steps; rapid taps
within 650 ms increase the jump to 0.4, 0.8, 1.6 and 3.2 seconds. Holding repeats
and accelerates. Discrete Rewind presses similarly increase from 2 to 4, 8 and
16 seconds, even when each preceding seek has already completed. A longer gap or
cancelling action resets the burst. Dedicated backward-step controls stay precise. Rapid Rewind presses and backward steps accumulate against the
requested destination while one seek finishes, then reconstruct one combined next
destination. Trigger release stops adding distance and lets accepted movement
finish paused. Resume, other editing actions, menus, interruption and memory
pressure cancel the queue. This route covers Classic, L2, L3 and supported Neo,
including action replays, on iPhone, iPad, Duo and TV. Mac's existing synchronous
transport is unchanged. Physical Siri Remote/controller feel and audible continuity
remain unverified; no new TV rendering surface or input geometry is introduced.

Validation: 30 focused muted rewind/controller checks pass, including exact live
state hashes and assistance counts in Classic, L2, L3 and Neo. iOS/tvOS SDK
compilation passes. The broader portrait-HUD run still has two unrelated layout
test failures (20 assertions); the rewind change does not modify layout source.
The rapid-press follow-up passes 34 focused muted checks, including burst
acceleration across completed seeks and queued work; updated iOS/tvOS core and
frontend SDK modules compile. Physical-device timing, transport feedback and audio
acceptance remain open.

## 2.3 consolidation and parity work

The `feature/2.3` consolidation retained the crowd-shadow and native-session
work. The following routes are now connected in source. Device acceptance is
still required; these rows do not describe an installed release.

| Capability | Current mobile / TV implementation | Validation and limits |
| --- | --- | --- |
| L2 machine, chain and held aiming input | Native pointer commands precede ordinary assignment and survive checkpoint/replay reconstruction. Touch, keyboard/controller and TV adapters release held input on cancellation. | Native command replay passes. Physical input delivery remains open. |
| L2/L3/Neo attempt review and movie export | Bounded action documents drive isolated, read-only replay sessions, move history and movie export with native sound banks. | Exact command/state and outcome checks pass. Encoder, sharing and TV LAN transfer require device acceptance. |
| Saved and online action replays | Conditions select the matching engine and population; shared replay validation checks commands and outcome. Loading native review content uses isolated storage. | New practice recordings preserve ordered skills. Older practice recordings without the panel order cannot be reconstructed safely. |
| L2 practice | Four original maps, eight distinct skills, isolated progress and exact checkpoint restore. | All four maps pass restore/state checks. The Play route has its required preview loader. |
| Sequel PC/Mac artwork | L2/L3 terrain, actors, objects and sprite feedback use the shared reconstruction with native input geometry. | Render captures check doubled output dimensions, unchanged state and selection geometry. |
| Sprite afterimages and rewind echoes | Bounded native-sprite history draws on existing surfaces; rewind retains the previous sprite samples. Reduced effects and constrained devices clear the history to prioritise responsiveness. | Budget, expiry and reduced-effects checks pass. Physical CRT presentation remains open. TV gains no extra HDR surface. |
| L2 short game | The checked five-level Classic tribe opening carries survivors through an owner-scoped saved queue. | Retry and restored-next-level populations pass. A failed shared save does not advance local carry-over. L3 carried samplers remain a shared limit. |
| Original sequel media | L2 introduction, ending and gold ending; all five original L3 FLIC movies. Shared bitmap menus provide pause, back and continuation through library and game pause routes. Covered gameplay stays paused. | All eight sources decode and advance. Automatic campaign story triggers remain separate WIP below. |
| Neo extra-skill rewards | Valid finite charges retain assistance and one-use state across checkpoint/rewind. | Charge and recovery checks pass. Individual naming remains explicitly deferred for clones, preplaced actors and unlimited populations. |

## Flat Mac gameplay controls — 1 December 2026

Classic and NeoLemmix give Play/Pause, Rewind, both step controls and Hints
equal targets when they share a row. They draw over one stone face. The
release-rate signs, value and speed multiplier share a centre line. A larger
forward mark sits below the multiplier with extra clearance. The speed arrows,
forward mark and transport glyphs use 2× bitmap detail. The Hint question mark
uses the same height and grid as the step icons. The colour nuke uses the
original Macintosh toolbar artwork when it is available. The doubled sprite
dithers selected fire-colour boundaries and retains its solid light and shadow.
Classic colour Macintosh mode uses all eight icons from its original panel,
including the original black edges. Mac and the shared iPhone, iPad, Duo and
Apple TV HUD draw these icons over the current stone cells.
The colour HUD uses the original Macintosh palette with subtle diagonal grain,
angular stone facets and short fissures.
Light from the top right follows the control contours and joins. Selected
single buttons reverse the bevel. A dark halo separates symbols and lettering
from the stone.
Selected colour controls add green light around the edge. The phosphor glow
starts beyond the selected skill sprite's dark border.
Macintosh counters keep their original recessed bevel. The digits centre in
the pink face on the Mac and shared mobile HUDs.
The wide Mac deck draws a solid black shadow one display pixel wide around
themed NeoLemmix, Lix and fallback colour skill sprites. Native Mac Lemmings 2
and the shared mobile HUD use the same shadow around separate skill sprites.
Original DOS tiles, monochrome Mac sprites and the native Mac Lemmings 3 panel
keep their own presentation.

Muted offscreen checks cover mouse and accessibility targets, speed selection,
resizing and rendered states. A 2× Classic capture uses the Macintosh skill
artwork. The monochrome settings fixture stopped before its HUD checks.
Lemmings 2 and 3 retain their authored panels. Classic CRT and baked DOS skill
tiles retain their original artwork. Physical-device input remains open.

## Mac gameplay deck — 30 October 2026

The new full-width deck is implemented in the flat Classic and NeoLemmix
panel. CRT still uses its fixed 640-by-80 source panel. Lemmings 2 and
Lemmings 3 retain their separate canvas layouts and have not yet received
the new deck. These are source gaps, not platform acceptance.

The focused Mac integration app compiled, but aborted during macOS
application registration before its offscreen render or input checks ran.
The rendered deck, input targets and manual gameplay therefore remain
unverified. No foreground or secondary-display fallback was attempted.

## Mac panel navigation — 29 October 2026

The shared bitmap lettering paths and flat/Metal selection artwork now carry
the outline and directional-plumbob source changes for Classic, L2, L3 and
supported NeoLemmix. Modern selection receives direction from each engine's
actual actor; mobile Obvious selection uses its targeted actor. The bitmap CPU
probe covers left and right orange–green–orange pulse values, a fresh phase on
target and direction changes, the reduced-motion fallback and an outside overlay
outline.
Rendered platform states, CRT/Metal output, source paths outside the shared
bitmap lettering renderers, older-device cost and TV effects acceptance remain
separate validation gaps. Artwork text outlines currently skip unusually large
rasters above 262,144 pixels to bound temporary memory.
Individually drawn mobile skill artwork is centred within its count-and-label
space, including open Duo layouts; Classic and NeoLemmix Mac artwork is centred
in its skill well. A muted offscreen bitmap probe checked the rendered centre
and a 44-point skill target at three adaptive sizes, including 650×465 and
465×650. Both mobile SDKs compiled the shared interface and the final artwork
module. Authored sequel panel images still need a separate visual check where
skill pixels are baked into the panel; physical Duo input and appearance remain
device acceptance checks.

Mac Classic and supported NeoLemmix use the adaptive `PanelView` deck. Its
rewind and stepping controls sit beside speed when the window is wide enough;
narrow windows keep them above the skills. Lemmings 2 and Lemmings 3 still use
their native panel arrangements and have not received this placement or the
Classic skill-art sizing change. Their speed lettering also remains on the
existing renderer. These sequel gaps and the rendered Mac states and hit targets
need verification; the generated concept image is not a gameplay capture.

Mac `GameMenuPage` panels retain Back in their existing bottom action row and
add Main menu beside it, using the regular bitmap stone buttons. Shared Mac
full-window pages use a fixed bottom navigation row. Classic, L2, L3 and
supported NeoLemmix use this common presentation; mobile and TV retain their
fixed header navigation. Return callbacks and paused handovers are unchanged.

Validation: Apple Silicon Mac compilation passes. The existing navigation
regression now locates the footer controls through the panel hierarchy and
checks their bottom placement. Test suites and release audits were skipped
under the UI-only release policy. Native rendered layout, mouse/controller hit
targets and enlarged-page scrolling remain acceptance checks; no release was
packaged.

## Joined gameplay controls — 28 October 2026

Duo supplies the shared visual baseline for landscape iPad and Mac. Skills,
related navigation and playback controls use `GameControlGroupArt` and
`GameHUDControlGroup`: rounded outer ends, one-pixel borders/dividers and
separate rectangular activation targets. The mobile layout joins existing
gaps without moving a group's outside edges. Divided displays retain separate
banks, and landscape iPad's adaptive conversion retains the prior playfield
rectangle. Classic, L2 and L3 retain their native icons and stock semantics;
supported NeoLemmix keeps its configured skill count and scrollable banks.

Mac Classic/Neo and the native L2/L3 skill rows use the shared responsive
height. `GameplayKeyboard` reads each row's actual height for every top toolbar
group; Classic CRT converts that height through its displayed source mapping.
Native L2/L3 keep their engine-specific Fan/tool controls and panel reservations.
The shared timeline also uses joined dividers. As of 29 October, TV uses the
same adaptive grouped deck as landscape iPad, retaining its remote menu action
and TV status presentation without adding effects or HDR surfaces. TV Home
reflows its footer into wider buttons when a label needs more space.

The muted, windowless grid audit renders the TV deck for Classic, L2 and L3,
checks non-overlapping input rectangles, and checks TV Home label widths and
activation centres at three viewport widths. Siri Remote focus and physical
TV presentation remain device acceptance checks.

Validation: the Mac frontend builds, and iOS/tvOS SDK modules plus application
entry points compile; the final shared layout spacing also type-checks for both SDKs.
The muted windowless HUD check passes 108 captures across
Classic/L2/L3, nine geometries and four states. It includes two landscape iPads,
Duo main rail, book/stacked poses, selected first/last skills and Undo. It checks
complete input rectangles, activation centres, contiguous skill boundaries,
reserved regions and retained gameplay geometry. Physical touch, VoiceOver,
Siri Remote focus and composited CRT acceptance remain manual checks. Native Mac view/toolbar capture and native input acceptance remain open: the
windowless AppKit capture process could not register with the system in this
sandbox. The shared Core Graphics renderer was inspected in the mobile captures. Engine suites and release audits were skipped for this
presentation change under the release schedule; no release was packaged.

## Gameplay skill selection follow-up — 28 October 2026

The grouped adaptive HUD removes the selected green inset and underline. It
brightens the selected segment of the outer contour, draws a white/green sprite
glow, darkens and recesses the selected face, and reserves two points between
count and sprite.
Duo rail and adaptive landscape place End run separately from rate, speed and
Pause/Play. Mac Classic and NeoLemmix use the same order. L2 has no release-rate
control; L3 has its own tool actions.

The shared renderer supplies extended-linear colour values, but its current
UIKit and AppKit bitmap backing does not establish actual HDR light output.
A headroom-aware HDR presentation for the HUD remains source work, with the TV
surface budget unchanged. Mac L3's native skill tiles and Classic's fallback
baked panel icons do not yet expose an isolated alpha sprite for the glow.
Mac L2/L3 native transport remains in its authored arrangement. These gaps are
not evidence of physical-device acceptance. Native Mac offscreen capture is
blocked by AppKit registration in this environment.

## Duo bottom-corner controls — 28 October 2026

The shared HUD renderer identifies the outermost controls on Duo's lowest
visible row and extends their outside lower curves. All segments of each joined
group use the same contour, including selected borders; input and accessibility
rectangles, viewport geometry and other platforms retain their existing bounds.
The shape adapts to available group dimensions.

30 October correction: UIKit supplies each effective corner radius independently
through a concentric HUD corner configuration. The complete mobile deck shares
one inset contour, including the upper portion of a corner that crosses into
the skill row; the minimap uses the same outside inset. Player identity, counters
and Menu share the visible header's vertical centre, including accessibility
frames. The compact transport row uses existing skill-column boundaries where
its minimum input sizes permit, removing fractional Block/Build versus
speed/End run divider drift. Classic, L2 and L3 share this source; supported
NeoLemmix uses the Classic shell. Ordinary Mac and TV layouts retain their
existing treatment and TV effects policy.

Muted, windowless verification passes 36 Duo fixtures at two widths with
uniform and asymmetric corners, plus three TV HUD and three TV Home fixtures.
The wider rounded-HUD audit passes 108 captures using native Classic/L2/L3
content. Checks include shared divider coordinates, header centring, separated
input targets, reserved regions and pixel containment of the complete deck
outline across row boundaries. Representative asymmetric captures were
inspected. Final artwork and UIKit modules compile for iOS and tvOS; this is
SDK/source validation, not a signed app build. Native audit dependencies come
from the current host's debug products, without an older-macOS runtime claim.
Physical Duo corner values, pose transitions, touch and composited output
remain device checks. Engine suites and release audits were skipped because
this change is HUD presentation and target geometry only. Local evidence:
`.build/duo-hud-native/` and `.build/duo-hud-geometry-*-final.log`.

Inner-display follow-up, 30 October: `IMG_7966.jpg` and `IMG_7967.jpg` show
one continuous opened screen in portrait and landscape. The earlier synthetic
bitmap checks did not establish a physical corner match. The live iOS 26+ Duo
HUD now uses a native concentric outline and continuous UIKit mask over that
whole screen. It no longer redraws system radii as circular bitmap arcs. Actual
corner changes invalidate the cached mask, while identical geometry reuses it.
Native outline drawing is restricted to the header and deck; it adds no action
and does not frame the playfield. TV and ordinary phone/iPad rendering retain
their existing path, with no new TV effects.

The adaptive landscape deck removes gaps around tracking and Nuke. Tracking
fills the minimap's complete row height; Menu uses the same leading position
on inner and outer Duo displays. Six larger inner-screen fixtures across
Classic/L2/L3 supplement the compact grid checks, including shared row bounds,
Nuke adjacency and individually retained action targets. Bitmap fixtures check
layout; they cannot validate UIKit's device-resolved continuous mask. The
physical inner display, both rotations and cold-launch snapshot remain device
acceptance checks. Supported NeoLemmix retains the shared shell; its content
was not separately replayed. See [loading performance](LoadingPerformance.md)
for the explicit iOS launch storyboard and full-package build blocker.

### Duo inner-screen fit — 1 December 2026

UIKit supplies continuous corners for the menu overlay and the outside navigation
buttons on an undivided Duo display. The gameplay HUD uses its resolved corner
radii to fit the Menu icon and skill captions. Skill and replay transport icons
have more room around them. Nuke and Pause retain their artwork size.

The speed tiers align with the top and bottom of the minimap and sit six points
in from the right edge. The minimap and deck omit their borders beside the speed
tiers. The main speed button centres the multiplier above the chevrons.
Classic, Lemmings 2, Lemmings 3 and NeoLemmix use the shared HUD. Physical Duo
corner fit and touch remain device checks.

### Duo Macintosh 1-bit controls

The adaptive Classic HUD draws a continuous 1-bit rock surface with dithered
facets. The grain runs across joined controls. Duo clips it to the molded
controls and keeps the same touch targets. The selected skill inverts the
rock. Control outlines, labels and symbols use black and white. The adaptive
renderer also serves iPhone, iPad and Apple TV. The artwork choice applies
only when Classic loads a monochrome bank.

Muted offscreen checks cover black-and-white pixels and selection inversion in
flat, book and stacked Duo layouts. They also check that the texture crosses
control joins and breaks the old tile's repeat interval. UIKit's physical
screen contour and touch response remain device checks.

### Duo control redraw on layout changes

The shared UIKit HUD, skill strip, minimap, replay controls and menu buttons
redraw when their bounds change. On Duo, the gameplay HUD applies new artwork
and touch geometry together without a resize animation. This applies to Classic,
Lemmings 2, Lemmings 3 and supported NeoLemmix content. The same redraw behaviour
applies to iPhone, iPad and Apple TV. Mac uses its own control views.

Four muted, windowless UIKit tests on the Duo simulator passed. The checks
cover bitmap redraw, touch targets, selection and cancellation of held
controls across layout changes. Physical Duo fold and rotation transitions
remain device checks.
### Duo control redraw on layout changes

The UIKit HUD, skill strip, minimap, replay controls and menu buttons redraw
when their bounds change. On Duo, the HUD updates artwork and touch targets
together in one step.

Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix content use this HUD.
iPhone, iPad and Apple TV use the same redraw behaviour. Mac uses its own control views.

Four muted, windowless Duo simulator tests passed. They check that artwork redraws,
targets match, selection persists and held presses cancel. Physical Duo fold and
rotation transitions remain device checks.

## Remaining source work

- Automatic sequel campaign story triggers still need mobile/TV integration.
  The gallery is available, but entering a campaign and earning an ending do
  not yet invoke the matching media automatically. Mac L3 already has opening
  and earned-ending rules in `Lemmings3StoryFlow`; the previous audit incorrectly
  described that Mac implementation as incomplete. Preserve Hot Seat Ready
  boundaries and skip automatic introductions on restore or selected-level entry.
- Verified sequel solutions/checked hints and L3 carried samplers remain shared
  engine/content limits. They are not platform-specific omissions.
- Neo individual inspection/naming needs identity rules for preplaced actors,
  clones and unlimited populations before it can match the native games.

## Corrections in this audit

- Native mobile L2/L3 libraries now supply the exact primary-sprite mask and
  position to the shared selection outline and assignment pulse.
  NeoLemmix uses the same feedback state and its resolved native sprite sheets.
  Animation time follows the simulation. Reduced motion/flashes retain their
  policies. Checkpoint restore and rewind clear stale assignment feedback.
- Mobile/TV NeoLemmix now uses the shared crowd-shadow pass. The preceding fix
  connected Classic, L2 and L3. Shadows darken rear sprite ink only.
- Mobile NeoLemmix now records exact shared action commands and accepts the
  same Hot Seat ghost archive as Mac. Absolute queued spawn-interval choices
  convert to the shared command format without losing multiple changes at one
  tick. Legacy checkpoints that retain only a mid-level state cannot create a
  complete ghost and remain explicitly unsupported for that recording.
- NeoLemmix draws earlier players with the shared native-sprite tint/cache and
  blending code, behind live actors. Ghosts add no input targets or sounds.
  Hiding them leaves their archive intact. Handovers retain the existing Ready
  boundary.

## Saved Hot Seat discovery — 30 October 2026

Mac, iPhone, iPad, Duo and Apple TV list retained Hot Seats independently of
the selected solo player. Opening the saved-session list does not select a
different campaign; Resume restores the chosen session's host, roster, rule
and next turn. Mobile/TV rows include saved dates to distinguish campaigns
with the same players. Participant-scoped automatic Hot Seat selection and
journey lookup remain separate from this library-wide browser.

Mac also captures a legacy single-session pointer when its history entry is
missing, before another campaign replaces that pointer. This keeps the roster
available to the shared sync coordinator. Production saves were inspected
read-only during this correction; no recovery repair or service write ran.

Forty-five muted, offscreen checks pass: 32 cloud-library checks, one legacy
pointer regression, 11 mobile Hot Seat checks and one shared page render check.
Isolated saves cover cross-device import, an unrelated selected player, two
campaigns with the same roster, switching, next-turn retention, reopen and
offline/reconnect. The journey fixture retains Classic/L2/L3/NeoLemmix queue
identities and position; it does not run those engines or extend the separately
documented mobile journey loader. Five windowless page renders check the two
resume targets and Back at phone, Duo, iPad and TV sizes; representative images
were inspected. All eight shared modules and both application entry points
compile against the iOS and tvOS simulator SDKs; the recorded inputs match
the changed saved-session sources. Evidence: `.build/saved-hot-seat-tests.log`,
`.build/saved-hot-seat-ios-sdk.log`, `.build/saved-hot-seat-tvos-sdk.log` and
`.build/saved-hot-seats/renders/`. Physical touch, Siri Remote focus and live
provider delivery remain acceptance checks. Mid-level checkpoints remain local.

## Tester sync lifecycle — 26 October 2026

The shared `CloudLibrarySync` coordinator requests sync at startup. Both native
frontends request it on foreground activation. Mac termination now flushes local
saves and waits up to 20 seconds for a final pass. The production iPhone, iPad,
Duo and TV frontend requests UIKit background time and runs that same final pass
on background entry. It waits for active uploads and captures local progress
again, including changes made during upload. Legacy `test99` entry persists the
tester flag; existing tester credentials recover it during sync.

This applies to every player and saved Hot Seat across Classic, L2, L3 and
supported NeoLemmix completion records. Safe-menu import rules remain in place.
Mid-level checkpoints remain local on every platform. Force-quit, offline
providers and expired background time cannot guarantee completed uploads.
Physical-device lifecycle and live service acceptance remain open.

Validation: 29 `CloudLibraryTests` pass with muted audio, including repeated
lifecycle passes, an upload already in flight, changes during upload, offline
recovery and legacy tester credentials. The Mac frontend compiled in the first
successful test build. iOS/tvOS shared core SDK modules compiled. The `MobileLibraryViewController.store` access error has been corrected for
the split frontend extensions. Fresh iOS/tvOS frontend checks are recorded below.
These checks launched no app or Simulator windows.

## Shared coverage and intentional adaptations

### Journey and playlist recovery

The shared playlist store checks the latest committed backup, then the previous
backup, when it cannot read the primary file. It validates the replacement
before it preserves the damaged bytes and restores the file. This applies to
Mac and shared mobile collections. It preserves queue identity, position and
ownership across Classic, Lemmings 2, Lemmings 3 and NeoLemmix.

If both local backups fail, Mac can rebuild a Journey from locally available
sync data. Hot Seat recovery requires a known roster and an unambiguous run
owner. The sync data can restore the queue, Journey completion history and
Lemmings 2 carry-over progress. Personal playlists require a local copy.
Mobile and TV restore synced Journeys through their separate learning store.
Live service recovery and physical-device checks remain open.

### Journey resume integrity — 26 October 2026

Home entry updated 30 October: Mac and the shared iPhone/iPad/Duo/TV frontend
always show one primary Start Journey / Resume Journey (current level/total)
action for the selected session. Hot Seat, unrelated checkpoints, other playlists
and another session's active queue no longer suppress it. Journey activation uses
the existing level/paused Ready flow directly. Separate ordinary saves retain
their own resume controls. Starting the route retains the selected solo or Hot
Seat identity; viewing Home does not switch sessions.

Mobile/TV can resolve a cloud Journey snapshot without a local learning file and
recover legacy archived queues without reviving completed journeys. Mac migrates
an older snapshot imported after store initialisation before looking up the route.
This retains the existing Classic-only mobile Journey loader: identity tests for
L2, L3 and NeoLemmix do not establish route playback support for those engines.
Live EKV v UVA service propagation and physical-device acceptance remain open.

Validation for this update: five focused mobile persistence checks and 34 shared
Journey/cloud checks pass with isolated saves and muted audio. The source checks
include reopen, archived queues, cloud-only queues, turn retention, completion
markers, unrelated-route retention and offline/reconnect merges. The shared Home
renderer passes 120 layouts and 40 bitmap renders, including input bounds and one
primary Journey action. iOS and tvOS SDK modules and app entry points compile.
The Mac Journey integration executable compiles, but its offscreen run aborts
inside macOS `_RegisterApplication` during `NSApplication` initialisation, before
test execution. Native AppKit event delivery and runtime acceptance are therefore
blocked in this environment; no foreground fallback was used. The broader mobile
navigation audit also stops on an existing career-page target assertion before
rendering; the focused `--journey-home` check passes independently.

Mac Home resolves the selected session's saved queue even when another session
occupies the active slot. Activating Resume restores that queue and retains the
other session's queue. Independent checkpoints retain a separate Resume level
action on Mac and the shared iPhone/iPad/Duo/TV frontend.

Starting a different route retains the journey snapshot on Mac and mobile/TV.
Mobile also retains the displaced run when the player resumes the journey.
Only completing the journey creates its completion marker on mobile. The shared
sync coordinator keeps delivery pending when a surviving journey has no roster,
instead of reporting Synced while omitting that save. Native integration builds
now use a process-specific temporary save root, separate from production data.

Focused persistence checks cover selected-session lookup for Classic, L2, L3
and NeoLemmix queue identities, reopen, unrelated-route completion, snapshot
retention and recovery, offline merges, repeated imports and missing-roster sync
status. Queue identity coverage does not expand the Classic-only mobile journey
loader. Mid-level checkpoint transfer remains local-only. Physical device resume
and provider propagation remain separate acceptance items.

The source connects native campaign play, owner-scoped checkpoints, rewind and
single stepping, Retry/Continue, named Hot Seat choices and paused Ready
handovers across the three native games. Shared libraries also provide profiles,
collections, settings, hints/coaching, records and the main audio system.
Engine-specific controls remain explicit: L2 fan and L3 tool direction have their
own controls; L2/L3 expose no release-rate setting and L3 has no nuke.

Mobile and TV fast-forward share the same bounded simulation loop for Classic,
L2, L3 and NeoLemmix. The loop reserves time for simulation after input work and
checks completion without rebuilding the HUD snapshot on each native tick. The
frame path reuses snapshots and panel artwork and avoids duplicate pitch updates.
Replay recording, rewind and saved-run recovery remain enabled; their cost,
sustained 10× throughput and touch responsiveness still require profiling and
acceptance on older physical devices.

Classic supports artwork switching, deterministic review, verified solution
viewing and the separate solution ghost on mobile and TV. Matching verified
solution viewers and checked hints for L2/L3 remain a shared engine/content gap,
not a complete Mac feature that mobile merely hides. The learning curriculum is
also Classic-only across platforms.

| Adaptation | Reason to preserve it |
| --- | --- |
| Sparkle on Mac; App Store/TestFlight on mobile and TV | Platform distribution model |
| Mac menu bar; touch pages and keyboard discovery; TV focus/remote controls | Native input and window model. Home/End/F1 are handled by the mobile hardware-keyboard adapter despite their omission from command discovery. |
| Owner tools in Play Insights: Option or a saved token on Mac; a long press on iPhone, iPad and Apple TV | Mac has a modifier key and saves the owner token. Touch and TV have neither. Players on every platform see only this device's counts. See [UX redesign](UXRedesign.md#mac-menus-and-owner-tools). |
| iOS share sheets; TV token-protected LAN transfer | TV has no equivalent document/share picker. Capability still needs physical transfer acceptance. |
| TV omits completion glow, extra cinematic/HDR surfaces and explosion cores | Explicit owner performance instruction. Keep selection and assignment feedback. |
| Manual familiar-name entry on TV | Native contact-picker difference. Do not silently request broader contact access. |
| Duo hinge-triggered clock versus ordinary clock routes elsewhere | Device-specific hardware trigger. The shared clock remains available through platform-appropriate entry points. |

### Easy puzzles and Journey breaks

Mac, iPhone, iPad, Duo and Apple TV use the same selection rules and source
identities. Short games offers its fixed Classic pool. **Take a break** on a
Journey pause or failure screen opens one easier level from an installed Classic
fan pack or supported NeoLemmix pack. It targets half the lesson's difficulty
score and excludes previously played levels with saved history. **Resume
journey** on a win opens the saved lesson. A compatible checkpoint restores the
same attempt and player. A failed break also offers **Back to journey**.

The break has its own local checkpoint. It keeps the Journey's queue, session
and turn. Wins enter shared source progress and follow the usual sync path.
The break and set-aside choices stay on the device. On Mac, legacy native L2
and L3 Journey queues use the same break action and a metadata estimate when
there is no saved score. The mobile Journey source library supports Classic
and NeoLemmix. Physical device acceptance remains pending.

### Progress and Leaderboards — 26 October 2026

Home has two separate entries. Progress belongs to the active local player.
Leaderboards ranks players against each other.

Progress shows the player's career stars, cleared levels and three-star
levels. It opens Records, Achievements and Play Insights. Back is its only
footer action.

Leaderboards has two rows of tabs above one ranked list. The first row picks
who: World, Game Center (Mac, when available) or This device (This Mac on Mac).
The second row picks the category: Career stars, Levels cleared or Three-star
levels. The active player's row is highlighted. On iPhone, iPad, Duo and Apple
TV, Game Center opens Apple's own leaderboard screen. Share my records is a
single toggle on World. Per-level lists open from result Details and Mac level records. They rank players by Fastest 100% first, then Fastest clear,
Least skills and Most saved, from direct runs only.

| Platform | Progress | Leaderboards | Level list in result Details | Source check |
| --- | --- | --- | --- | --- |
| Mac | Records window | World, Game Center, This Mac | Yes, Classic, L2, L3 | `swift build` |
| iPhone, iPad, Duo | Shared page | World, This device, Apple Game Center | Yes | `LevelLeaderboardResultTests`; iOS SDK compile |
| Apple TV | Shared page | World, This device, Apple Game Center | Yes | tvOS SDK compile |

The current server source returns stars, cleared levels and three-star levels
for each World career entry. Older server responses return only rank, name and
the selected score. The clients show the selected score and retain the category controls. Live service deployment is not confirmed. Game Center is enabled in the
bundled catalogue for every TestFlight and
development-signed build. Developer ID and ad-hoc Mac builds still switch it
off, because Apple allows Game Center only with App Store, TestFlight or
development signing. Not yet checked: rendered captures, live service data,
physical devices and controller focus on Apple TV.

### Golden Path and rescue totals on level results

A result reads the completed journey from the attempt owner or the active
shared Hot Seat. It compares consecutive clears with the published Erik & Uva
marker only on the same manifest and rules. An offline marker is dated; an
unavailable marker is not plotted. This device counts rescues across profiles;
Worldwide is the public aggregate and shows a dash when unavailable. Opening a
result does not submit progress or change sharing settings.

- Mac: the common Classic, NeoLemmix, Lemmings 2 and Lemmings 3 result uses
  side-by-side progress and rescue counts above the action rows. The existing
  recovery fallback is unchanged when the app cannot produce a record report.
- iPhone, iPad and Duo: the panel follows the level summary and scrolls on short
  screens. A short wide split keeps the panel beside the summary and preview,
  with the achievements on their existing pane.
- Apple TV: the result fits its content in the television safe viewport at the
  largest supported interface scale that leaves the actions reachable.
- The standalone visionOS diorama workshop is a separate source target with no
  shared campaign/Hot Seat. It cannot claim a position on the authored route.

Physical playback, Apple TV controller focus and live public data remain
separate from offscreen layout and SDK compilation checks.

### Vision Pro tabletop terrain presentation

A tabletop section renders every row of the level. Broad maps still page
horizontally; the section picker, targeting and minimap share the same bounds.
Checkpoints from versions that divided a map vertically restore the original
horizontal column without changing the saved simulation.

NeoLemmix tabletop fronts use the supplied 2× display layer when available.
Collision, terrain classification and gameplay continue to use the native logic
grid. Other engines retain their own source art. Weathering sculpts the depth around
a recognised natural rock edge at the real level boundary, not along synthetic
horizontal page cuts. Egyptian and identified NeoLemmix masonry keep planar
faces and straight courses; unknown artwork does not receive added rock
weathering. Gameplay coordinates and the saved simulation are unchanged.
Physical tabletop anchoring, room lighting and comfort on a headset still
require device acceptance.

### Vision Pro tabletop skill presentation

Direct NeoLemmix tabletop levels use their authored skill sprites in the dock.
The game prepares these icons once per level, with standard-resolution artwork
as a fallback. A mirrored session continues to use its existing cursor-art
fallback until that path supplies the NeoLemmix icon data.

Classic and NeoLemmix tabletop actors receive permanent skills from the native
engine snapshot. Their backpacks use the same colours as the corresponding
2D art. The backpacks follow the torso and do not change skill eligibility,
physics or saved data. Lemmings 2 and 3 retain their own equipment. Offscreen
rendering does not verify visibility or comfort on a physical headset.

## Validation and remaining acceptance

Menu follow-up on the consolidated `feature/2.3` branch, 26 October 2026:
the shared pause/replay renderer groups tools, fills each occupied row, and
keeps return, Main menu and the primary action fixed. Eligible skip balances
remain visible, including disabled zero balances. The focused layout checks
pass 14 tests and produce 120 pause/replay captures across 20 geometries and
three lettering sizes. These include Duo book, table and outer-screen cutout
arrangements. Compact-book and wide-phone captures were inspected. Both Apple
SDK module and application-entry checks pass with input hashes matching the
current source. Nine hostless UIKit checks pass across all three game identities,
including skip balances/refunds, one header return, focus revealing tools and
text above Resume, browser rows and Duo safe navigation. Six native captures
were produced. Compact captures exposed fallback buttons drawn beneath Resume;
the corrected clipping and group headings were rerun and inspected.

The arm64 Mac compilation and focused offscreen replay check pass. Native
solution controls retain at least 44-point targets at four sizes from 640×480
to 1600×900. Keyboard focus reveals the scrolling tools. Movie controls fill
their rows at five widths from 320 to 1600, with and without header navigation.
Retained position, camera, paused returns, ghost viewing and Hot Seat ownership
also pass. Compact solution and movie captures were inspected. All runs used
muted audio and the default background runner. Physical folding, VoiceOver and
Siri Remote delivery remain device checks.

Run `Scripts/run-platform-parity-tests.sh` with the default muted, offscreen
runner. It supplies the packaged engine identity to the test hosts so ghost
archives exercise the production validation rules. Native captures are written
to `.build/platform-parity/renders`. Run both Apple SDK checks after changing
shared UI. SDK compilation verifies source coverage, not device input delivery.

Current evidence: 44 focused core tests and three render tests pass with muted
audio and offscreen execution. They cover native sequel masks and feedback,
reduced effects, exact replay, read-only review, practice restore, carried L2
population and retry, original media decoding, Neo extra charges and early end
run. Render coverage includes PC/Mac sprite geometry and 24 menu layouts at
phone, Duo-pane and TV dimensions. Representative bitmap captures were inspected.

The shared Neo early-nuke rule now completes when no active actors remain,
without counting unreleased actors as deaths. Neo result population includes
preplaced actors and clones. The replay regression checks the same final hash.

Both iOS and tvOS SDK checks pass for all eight shared modules and their
application entry points. Their recorded input hashes match the current source.
The native Apple Silicon debug build also passes. Crowd checks pass at 1–12×
zoom and 1×/2×/3× backing scale, with 36 native and 36 mobile bitmap captures.
Compilation alone cannot establish physical input or presentation acceptance.

Physical touch, Siri Remote, controller/keyboard delivery, VoiceOver, CRT/EDR,
thermal behaviour and live service/cloud journeys remain device acceptance.
Cloud library progress does not back up every mid-level checkpoint on any
platform. App Store Connect, provisioning and production service setup are
external acceptance items, not proof of absent source capabilities.

Older matrices and port checklists contain historical claims. Use this register
for the gaps above, with [iOS coverage](IOSInterfaceParity.md),
[TV adaptations](../Apps/UltimateLemmingsTV/IOSParity.md) and
[cross-game behaviour](ReleaseReadiness/CrossGameParity.md) for detailed context.

## Duo rounded controls — 26 October 2026

Duo opts into `GameControlShape.rounded` through the existing foldable/hinge
identification, including its outer display. Shared renderers round menu cards,
stone buttons, search tools, pause panels, adaptive HUD sockets and focus rings.
Classic, L2, L3 and supported NeoLemmix use the same frontend path. Mac, ordinary
iPhone/iPad and TV keep their existing square presentation. The original full
native HUD panel remains authored artwork. Rectangular touch targets, engine
input and paused handovers remain intact. Duo HUDs retain UIKit's corner-adapted
safe content vertically while drawing their header and bottom surfaces to the
screen edges. The adaptive deck fills the display width on outer and opened
screens. Skill rows and interior corners stay square. Only the last bottom
control receives the outside bottom-right curve. Header Menu stays on the right;
its curved outer surface reaches the display top while its icon stays safe.
Extended rectangular input/accessibility targets cover these visible surfaces.
Short landscape rows shrink to preserve the playfield and 44-point targets.
Camera and hinge reservations remain active. TV keeps its existing presentation.

Duo and iPad library menus draw a 90%-opaque black backdrop with Overlay blending in the same scrolling surface
as their content, with equal 12-point margins and an inset corner radius. The
background and content scroll together; navigation stays fixed. Only the background
layer uses Overlay; controls and text retain normal compositing. Mobile measurement
is reused for drawing and input targets, and drawing waits for committed geometry.
Mac page trees and release-note scroll tiling finish before presentation.
Windowless renders of What's new and Settings at outer Duo, opened Duo and iPad
sizes verify the Overlay surface and at least 44-point action targets. Mac frontend
typechecking and iOS/tvOS SDK compilation pass. Engine test suites were skipped for
this presentation-only change. Physical first-frame presentation and Core Animation
blending remain device checks.
Confirmed hinge capability is retained per device, avoiding a phone-to-Duo layout
change on subsequent launches. The first-ever hinge callback and real pose/safe-area
changes still need physical-device acceptance. Identical page assignments do not
rebuild targets. Mac nested page layout completes synchronously before display.

Portrait iOS What's new presents its measured page, navigation and input targets
without waiting for background scenery or foreground-activation callbacks.
The previous unbounded reveal gate could leave all portrait menu controls
invisible and disabled while scenery was pending. Scenery completion no longer
forces a page layout. Pose observation starts during appearance preparation,
with a post-attachment fallback; later scenery refreshes retain the visible
page and its scroll position. This shared library presentation applies to
Classic, L2, L3 and supported NeoLemmix scenery. Mac and TV had no portrait reveal
gate. The reported Duo launch white screen has not been reproduced here. First-frame
UIKit compositing and physical Duo hinge callback timing remain device checks;
CoreSimulator service access is unavailable in this environment.
After removing the gate, the shared UI module compiles against both the iOS and
tvOS simulator SDKs, and the iOS application entry point type-checks. Evidence:
`.build/duo-launch-fix/ios/compile.log`,
`.build/duo-launch-fix/tvos/compile.log` and
`.build/duo-launch-fix/ios/entrypoint.log`. Device diagnostics could not be read:
CoreDeviceService initialization timed out. No app was installed or launched,
and native rendered/input acceptance remains open. Engine suites and release
audits were skipped for this presentation-only correction.

Duo Tent Desk Clock is landscape-only in both iOS products. It requests
landscape from its own scene and, if UIKit keeps the outer display portrait
during handoff or orientation lock, uses a landscape canvas rotated as a unit
with its Close button and cutout clearance. Other Desk Clock entry points and
gameplay keep their normal orientation policy. This is iOS-only; no clock
entry or orientation policy changes on Mac or Apple TV. Physical Duo entry,
rotation lock and return to the previous game remain device acceptance checks.

The shared iOS and tvOS startup path reuses the verification record for an
unchanged restored resource bundle. Changes to the file inventory or file
metadata trigger full verification. A missing record triggers verification
and recreates the record. The signed app's data inventory determines whether
the restored bundle needs to adopt a new base. This applies to restored
Classic, Lemmings 2, Lemmings 3 and NeoLemmix resources. Physical-device
cold-launch timing remains open.

The 30 October startup change supplies a black iOS system launch surface with
the shipped logo and black iOS/TV windows. Shared iPhone, iPad, Duo and TV
startup shows a lightweight pixel logo/hourglass before constructing the
disk-backed library controller. Catalogue discovery transfers from the shared
background preparation worker. The normal TV path keeps its save migration;
iOS queues widget Desk Clock links until the library exists. Classic, L2, L3
and supported NeoLemmix share this app-level path. Mac and the explicit-source
TV diagnostic shell retain their existing startup. Final iOS/tvOS SDK modules
and application entry points compile. Seven windowless bitmap fixtures check
safe panes and separated artwork, including opened/folded Duo, with no action
targets. The off-main worker probe retains the archived app's 535 fan packs.
These are source and bitmap checks: physical cold-launch timing, native launch
composition, animation and widget delivery remain open. See
[loading performance](LoadingPerformance.md#first-visible-screen--30-october-2026).

The iOS SDK module and application-entry compilation pass, as does the shared
UIKit source check against the tvOS SDK. Nine muted,
windowless reading fixtures cover phone, Duo and iPad portrait sizes at the
top, middle and bottom, with fixed navigation hit tests and 44-point targets;
representative captures were inspected. These artwork fixtures do not exercise
the asynchronous UIKit reveal lifecycle. Engine suites were skipped for this
presentation-only change.

Muted, windowless rendering checks cover 72 Classic/L2/L3 HUD states and 120
book Home states, including focus, disabled, selected and busy controls. Their
checks cover all visible HUD targets against rounded screen masks, action sets,
touch targets and scroll reachability.
A separate control sheet checks normal, selected, focused, disabled and primary
buttons, search and passive panels, including input at transparent button corners.
Physical Duo corner clearance, pose transitions and composited output remain
unverified. Imported NeoLemmix content has shared source coverage only.
The synthetic screen-radius fixtures model the system insets. They do not
validate UIKit's reported corner geometry on physical Duo hardware.

Shared artwork compiles for Mac. Final UI modules compile against the iOS and
tvOS SDKs. Engine suites were skipped because simulation and input semantics
are unchanged. Evidence is in ignored `.build/duo-rounded/` files.

Portrait phone library, gameplay, pause, solution and original media menus
extend their scrolling viewport towards the display edges. On Duo, library and
gameplay pages keep their title above fixed navigation and begin scrolling below
that navigation. Initial and
final content positions retain clearance for system regions and fixed navigation;
the pause footer remains pinned inside that clearance. This shared presentation
covers all engines. Split displays retain separate viewports on each side of the
hinge. Physical Duo scrolling, touch and VoiceOver acceptance remain outstanding.

Apple TV Home opens About. About contains What's New and Donate.
Back from either action returns to About. Settings tabs keep their Back
action. Physical Apple TV remote and focus acceptance remain outstanding.

### Duo edge layout validation — 29 October 2026

The updated muted, windowless HUD audit covers 108 Classic/L2/L3 renders,
including outer portrait, short landscape, opened, book and tabletop fixtures.
It checks square interior corners, outside-only curves, unchanged action centres,
44-point safe targets and extended edge targets without overlap. Nine additional
Home, What’s new and Settings captures exercise the shared scrolling backdrop
at top, middle and bottom positions, equal margins and 95% opacity. Representative HUD and reading captures were
inspected. Mac compilation passes; iOS/tvOS SDK validation is recorded separately.
Native NeoLemmix
rendering, UIKit hinge delivery, first-launch stability, physical touch and exact
hardware corner matching remain device/content acceptance gaps. The shared
NeoLemmix frontend uses the same controls. No simulation code changed.

## Paused lemming hover identity — 29 October 2026

The shared UIKit gameplay controller now shows the aimed-at lemming's stable
name and complete two-line assessment while in a planning pause, with Inspect
while paused enabled. Classic, L2 and L3 use their existing inspection records.
TV remote/gamepad precision aim and iOS pointer/controller aim share the card;
touch retains its existing loupe and full inspection page. The passive bitmap
card sits opposite the pointer within a free playfield region, outside the HUD,
and receives no input. Resume, menus, Ready, read-only replay, fan mode and tool
direction selection hide it. Inspection records are cached for the paused tick;
running physics never reconstructs inspection history for hover. Neo individual
identity remains the separately documented source gap.

Both Apple SDK module builds and application entry points pass. The final shared
card renderer passes 1,280 muted offscreen renders: all 128 frozen stories,
five phone/tablet/720p/1080p/4K viewports and both pointer sides. Checks cover
text bounds, viewport containment, separation and pointer clearance; sample phone
and TV bitmaps were visually reviewed. Source inspection confirms the UIKit
view disables user interaction. These checks do not establish native UIKit hit
testing, Siri Remote/controller delivery, VoiceOver or physical TV readability.
Engine suites and release audits were skipped for this presentation-only change.

## Performance follow-up — 29 October 2026

Shared mobile/TV source now caches unchanged HUD and terrain work, avoids a
synchronous PCM-worker query during rewind, and uses bounded native-density flat
funeral composition. L2/L3/Neo live history retains sparse older snapshots within
its entry limit; saved action replay seeks reuse that history before reconstructing
from the start. Shared audio changes also apply to Mac. The native Mac rendering
and movie-composition paths were not replaced. See `RuntimePerformance.md` for
remaining architectural work and validation limits. Physical input, sustained
vari-speed, memory, thermal and mixed audible playback acceptance remain open.

Validation for this follow-up: the TV SDK modules and application entry point
compile; final shared iOS/tvOS UI sources typecheck against their simulator SDKs.
Focused native terrain/rewind/parity checks pass, including a 2,200-tick sparse
history comparison with independently reconstructed states. Opaque funeral pixel
composition passes offscreen and muted; no headless Metal device was available.
Audio performance programs compile, but runtime audio-unit creation failed, so
this is source validation and does not close audible playback acceptance.

### Viewport, input and PCM continuation — 29 October 2026

The shared iPhone/iPad/Duo/TV controller polls input at up to 60 Hz independently
of its 30/20 Hz scene budget. Pointer, touch selection and skill changes reuse
the current scene while its tick and camera coverage remain valid; controller
render requests coalesce. TV pointer movement and target cycling use that path.
Button event callbacks and existing targets remain intact.

Classic/L2/L3 and supported NeoLemmix scenes compose a tile-aligned viewport with
a guard band at their native artwork scale. The minimap uses a separate bounded
terrain thumbnail and live actor points. CRT preparation caches the camera scene
separately from overlays. L2 converts changed terrain colours incrementally;
dirty detection still scans its indexed terrain. Classic reduced-colour output
uses a lookup table over the composed viewport. Mac continues to use its current
full-scene presentation; it shares the audio and memory policy changes.

Rewind, held rewind, backward steps, replay move navigation and completed-replay
restart use private seek work with a 2 ms slice target. Cancellation discards that
work; only a complete reconstruction updates the session. One tick, initial
checkpoint/factory preparation or commit can exceed that target. Rewind and step
history are retained through command reconstruction and sparse acceleration.

The effects worker owns playback positions and reserved rescue-layer storage.
Bounded per-voice commands/status replace the shared control/library lock in the
production PCM path. Control-side voice reconciliation and retired-command cleanup
occur outside the handoff lock. The rewind history copy still has its own bounded
lock. This reduces contention without establishing the crackling cause or cure.

Optional terrain caches share an admission limit; checkpoint density responds to
memory availability and pressure. Sampled process footprint and sampled peak are
available through Points of Interest. These are not a hard process-memory ceiling:
native artwork, current images, GPU surfaces and snapshot copy-on-write still add
memory. TV retains its existing effects limits and gains no extra HDR surface.

Focused validation and remaining hardware acceptance are recorded in
`RuntimePerformance.md`. Physical input latency, sustained speed/frame delivery,
thermal behaviour, peak memory and audible mixed playback remain device checks.

## Viewport and input performance — 29 October 2026

The shared UIKit controller now separates input cadence from adaptive scene
presentation, reuses scene pixels for pointer/selection updates, and requests
viewport composition for Classic, L2, L3 and supported NeoLemmix. Sharp native/Mac
artwork, target states, world-space input mapping, ghosts and TV's effects budget
remain intact. Minimap scenery is sampled independently of current lemming positions.
CRT native scene caching, cropped pause previews and cropped loupe countdowns use
the same camera coordinates. Rewind and replay navigation reconstruct privately
in cancellable slices, including exact same-tick commands and assistance counts.

Shared effects PCM ownership and heavy pixel-cache budgets also apply to Mac.
Native Mac scene composition and synchronous seek callers remain separate paths.
No saved-run format, player ownership, Hot Seat handover or production save location
changed. Focused checks use isolated temporary saves. The current evidence and
remaining source/measurement limits are in `RuntimePerformance.md` under
“Viewport, input and audio worker optimisation”. Physical touch, Siri Remote,
VoiceOver, sustained thermal performance and audible playback remain device
acceptance; source compilation and headless pixel checks do not close them.

Source validation for this follow-up: all eight shared/application UI modules
compile against both simulator SDKs, with final controller primary-file checks
on each platform. Thirty-three focused engine/render tests, the standalone Classic
rewind suite and the engine-free audio worker-state checks pass. Full offline audio
execution remains blocked by audio-unit creation in this environment. No hosted
service, physical-device or audible acceptance is inferred from these results.

### Home audio ownership — 30 October 2026

The shared iPhone/iPad/Duo/Apple TV frontend now activates the Home music session
before playback and prevents outgoing game controllers from deactivating it or
applying stale pause/pitch state. This shared handover covers Classic, L2, L3 and
supported NeoLemmix routes. Soundtrack-name caching is invalidated on optional
library download/removal. Mac uses its existing desktop audio lifecycle and does
not use `AVAudioSession`; it is unchanged by this mobile session fix.

Silent, headless session ownership/order checks pass. iOS/tvOS SDK modules and
application entry points compile, including a final pass over the changed audio
frontend sources. Physical-device listening, Duo folding, interruptions,
output-route changes and sustained music acceptance
remain open. See `RuntimePerformance.md`, “Phone Home Screen, Duo folding and
menu handover”.

### Phone background audio and Duo folding — 30 October 2026

The shared iPhone/iPad/Duo/Apple TV frontend overrides menu spin-down when the
application enters the background, immediately parks music graphs and invalidates
pending session activations. Background requests cannot activate or configure the
session. Foreground entry grants permission without resuming a game itself.

The previous menu inactivity grace becomes a 120 ms spin-down without a reverb
tail, followed by existing spin-up on reactivation. Tracker playback includes its
existing PCM reserve before the short brake reaches the output. Pending cleanup
is cancelled on rapid fold/unfold. Menu suspension precedes scene layout work.
This menu path is shared across Classic, L2, L3 and supported NeoLemmix routes;
gameplay retains immediate suspension and player-driven Resume. Mac uses the
existing desktop lifecycle and default pause timing; the new short-brake API is
optional. The TV effects budget is unchanged.

Silent, headless session checks pass for background/foreground, activation races,
overlapping owners and rapid fold reactivation. iOS/tvOS SDK modules and app entry
points compile, as do the native audio performance and DJ programs. The muted,
offscreen offline run aborts during `AVAudioUnitEQ` creation (`comp != nullptr`),
before transport assertions execute. Installed-device listening,
actual background timing and Duo folding acceptance remain open. Recording
brakes still use main-actor rate/gain updates; this is not evidence that a blocked
UI thread can sustain the ramp. See `RuntimePerformance.md`, “Phone Home Screen,
Duo folding and menu handover”.

### Rewind presentation and audio follow-up — 31 October 2026

The shared iPhone, iPad, Duo and Apple TV gameplay controller can show recorded
frames in reverse after an exact rewind. Playback starts and stops gradually. It
does not run the game simulation again. The frame history is limited to 8 MiB on
iOS and 2 MiB on tvOS, subject to the shared cache budget. It records every third
game tick. Constrained devices, Reduce Motion, Low Power Mode, serious thermal
pressure, incomplete history or a change in frame geometry use the existing exact
seek without animation. Input ends the animation and shows the restored state.

The shared path covers Classic, Lemmings 2, Lemmings 3 and supported NeoLemmix.
The Mac renderer still uses its short rewind trail; it does not yet play the
recorded-frame sequence. A muted offscreen iPhone simulator test exercised the
Lemmings 3 animation and pointer interruption. Separate rewind tests checked the
exact destination and counts for all four engines. The other mobile renderers,
physical Duo, Apple TV and Mac still need presentation and input acceptance.

Repeated effects suspension now avoids a redundant worker handoff when output is
already stopped. Muted worker checks pass, including an unexpected engine restart.
The broader debug audio suite passed once in isolation but failed playback-position
and control-lock timing assertions in other runs. These results do not establish the cause or a cure
for the reported crackling. Duo gameplay stutter and audible playback remain open;
release 2.4 stays blocked pending resolution and verification.

## Public progress sync — 2.4, 31 October 2026

Mac, iPhone, iPad, Duo and TV share Cloud Saves, Link device and Enter code bitmap
states. Mac uses the game search-field editor; mobile and TV use the existing
system keyboard adapter. All use the same encrypted one-use link protocol and
Classic/L2/L3 archive merger, including supported fan-level completion identities.
The public page cannot join the shared tester library. Existing tester libraries
cannot create or redeem private links. Independent profiles remain independent.
Mid-level checkpoints, replay files and imported campaign files remain local.

Mac production signing requests CloudKit independently of Game Center. The
owner-supplied Developer ID profile now grants the shared iCloud container in
Production and passes signing preflight. Management access now works. Schema
exports show `ULPrivateLibrary` in Development but absent from Production.
Production schema deployment and live propagation remain release gates.
See [2.4 sync evidence](ReleaseReadiness/2.4-build104/CloudSync.md) for compilation,
rendered-state evidence and remaining physical keyboard, remote and device checks.

## Lemmix names before restoration — 18 November 2026

Mac, iPhone, iPad, Duo and Apple TV use the shared product wording rule in
`GamePresentationText`. Platform localisation adapters apply the rule after
translation. Shared bitmap layout and drawing also apply it to catalogue text.
Mobile and TV accessibility labels use the same wording. Mac window titles,
menus, level cards and native sequel text renderers also use the rule.

Ultimate Lemmings retains its names. A validated restored resource bundle enables
the original names in Ultimate Lemmix. Bundled personal-test levels do not count
as restored assets. Home omits the original sequel logos before restoration.
The native Mac Tribes menu uses a stone heading over its original title image.

The local Mac candidate has rendered-state and restoration evidence in
[the naming record](ReleaseReadiness/ultimate-lemmix-2.4.2-build108/naming-local.json).
iOS and tvOS changes have source review only. Physical-device, remote and Duo
acceptance remain open. No engine, save-format or service behaviour changed.

Original sequel story movies remain unavailable before asset restoration because
their frames contain original character names. Automatic introductions are skipped.
Ending transitions retain their completion callbacks when the movie is skipped.
The manual movie page directs the player to Restore assets. This rule also applies
to the mobile and TV original-media player.

## Ultimate Lemmix Store preparation — 18 November 2026

The clean resource profile retains current feature metadata, localization,
stone controls, HD effects, Journey, Hot Seat, saved runs, hints and replay
interfaces. It includes three authored starter puzzles. The Mac and iOS
widgets and Apple TV Top Shelf remain separate signed extensions.

The Mac starter renderer now forces Lix artwork when the current Classic scene
has no native sprite bank. It retains the saved artwork choice and existing
sprite anchors and input geometry. Mobile already uses that fallback.
The original font remains selectable after owned-asset restoration; the clean
base uses project pixel glyphs in the same fixed-cell renderer.

A reviewed source-equivalence migration preserves the existing 609 rescue
witnesses and 350 checked-hint entries. No new engine replay claims are made.
The deliberate Apple TV flash-effect exception remains unchanged.

The full restoration transport bundle passed native import and cold reopening
with 23,591 resource files. All platforms select its extracted Resources folder;
Apple TV uses the existing local browser transfer. Physical phone/tablet/TV
transfer, signed widget reload, controller acceptance and cross-device hosted
save recovery remain separate from these source and packaging checks.

See the [Store submission evidence](ReleaseReadiness/ultimate-lemmix-2.4.2-build108/store-submission/README.md)
for the final package and service state. Public redistribution of the full
restoration collection remains uncleared.

### Ultimate Lemmix on the Mac App Store

The Desk Clock widget can show the next timed calendar event after the player grants Calendar access in the Mac app menu. Build 113 shows the time only. Home and About omit external donation actions.

## Support purchases and assignment rejection

- Ultimate Lemmix offers StoreKit checkout for coffee and Monthly Support on iOS,
  including iPad and Duo layouts. The Mac and Apple TV Store builds recognise
  and restore the same verified rewards. The mug records the one-time coffee.
  Monthly Support shows the current postcard while the subscription is active.
  On Apple TV, Store builds expose Home → Support → Restore purchases even
  before StoreKit returns an entitlement. Select Restore to request a sync;
  Back returns to the originating menu and its prior focus. This is separate
  from the Developer Tip page. Apple TV does not sell the iOS support offers.
  The iOS Home shortcut in this source still requires an offer or entitlement.
  Physical Apple TV and production-identity sandbox restore still need
  verification. See [Support purchases](IOSDistribution.md#support-purchases).
- Classic and NeoLemmix pass the live action into the shared rejection formatter.
  Lemmings 2 reports supply, concurrent effect limits, water, clearance, duplicate
  skills and action conflicts from the eligibility checks. Lemmings 3 reports
  ground, existing tools, automatic tools and direction limits. These messages
  apply through the Mac and shared iOS and Apple TV gameplay entry points.

Golden Path result bars use total clears on the exact route, including clears after a gap. The next lesson and race comparison still use consecutive clears. A legacy public marker without a total does not supply a result bar.

Saved Hot Seats distinguish the running session from archives and show Golden Path clears from each session’s own pinned queue when available. Mobile and TV hide only former sessions with explicit cloud retirement records and a matching surviving roster; they do not delete save files or change the Resume cursor.


### Tabletop actor presentation

AR uses the authoritative engine action and native temporal phase, independently
of 2D sprite-strip facing offsets. The blocker is a stationary front-facing
figure with spread open palms, planted feet, alternating native-cycle hand/head
motion and independently timed left/right blocker-contact responses. Reduced
Motion preserves the readable blocking stance without the idle cycle. A stale
terrain contact cannot visually reinstate a previous work skill over blocking.
Gameplay collision, simulation position and save state remain unchanged. Physical
headset visual acceptance is separate from deterministic pose tests.

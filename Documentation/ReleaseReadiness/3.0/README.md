# 3.0 implementation readiness

Started 2 December 2026, Australia/Brisbane. Track the evidence used for the
[3.0 implementation plan](../../3.0ImplementationPlan.md). Add signed package
and device results here as they become available.

## Product baselines

The two 2.9 receipts identify what to preserve during an upgrade. The Store
receipt records submission status at the time of the check. Use the actual
installed version and build for each later upgrade test.

| Product and surface | Recorded baseline | Build source | Receipt |
| --- | --- | --- | --- |
| Ultimate Lemmings Mac | 2.9 build 118, published | `728b405d0f52d37b5df0a43e4f5b4f11bb518dce` | [Mac packages and hashes](https://github.com/ErikVeland/Lemmings/blob/aef276dc/Documentation/ReleaseReadiness/2.9-build118/MacDelivery.json) |
| Ultimate Lemmix Mac | 2.9 build 122, submitted | `8c4171e1fbdaa4fefa67783cc5c0d0c55536a97f` | [Store packages and hashes](https://github.com/ErikVeland/Lemmings/blob/a465f21b/Documentation/ReleaseReadiness/ultimate-lemmix-2.9/StoreDelivery.json) |
| Ultimate Lemmix iPhone, iPad and Duo | 2.9 build 121, submitted | `8c4171e1fbdaa4fefa67783cc5c0d0c55536a97f` | [Store packages and hashes](https://github.com/ErikVeland/Lemmings/blob/a465f21b/Documentation/ReleaseReadiness/ultimate-lemmix-2.9/StoreDelivery.json) |
| Ultimate Lemmix Apple TV | 2.9 build 121, submitted | `c559eccbcffbccbdbf7293e3df654a251aeb53dc` | [Store packages and hashes](https://github.com/ErikVeland/Lemmings/blob/a465f21b/Documentation/ReleaseReadiness/ultimate-lemmix-2.9/StoreDelivery.json) |

## Shared integration baseline

On 2 December, both product tips contained shared revision
`d075ba713471204d65fc855ee8a86c6205d3ea67`. A tree comparison found no
differences in the shared package, Sources, mobile launchers, Desk Clock widget
or Mac source inputs between `b0ac212e` and `6a5e39e1`.
Keep the product packages, tests, signing and asset decisions in their existing
release records.

The isolated 3.0 worktree merged that shared revision in `5f945c2e`. Its
guarded source matches shared main. Comparing it directly to either product
tip finds a difference only in the two release-note version constants in
`Sources/LemmingsLocal/ReleaseWelcome.swift`. Set those constants in the
appropriate candidate work before the final publication comparison.

| Work | Disposition |
| --- | --- |
| Mind Your Step | Main and both products contain `06f66f17`. The Journey excludes Classic `fan:lldb-317` / `joem1.dat#6` from existing local and synced queues. The fan pack keeps the level. Verify the affected resume and exclusion fixtures on the implementation branch. |
| DualSense music shortcut | Main and both products contain `d075ba71`. Carry it into 3.0 and check the music shortcut together with input ownership. |
| Weekly Rescue and earlier Journey breaks | Shared history contains the Weekly Rescue work and a patch-equivalent Journey breaks commit. Check the latest break behaviour separately. |
| Duo redraw, TV overhaul, TV focus and gameplay Hint | Reconcile each change against the integrated candidate. The separate branch and local evidence need source and behaviour checks before the release credits them. |
| Golden Path, public benchmark, Keep/Delete and owner review | The implementation plan defines their sequence. They need source, platform and service acceptance. |

## Acceptance matrix

For each result, record product, source and content revision, package hash,
engine, OS, layout, input, fixture or walkthrough, and evidence location.
Use a signed package to claim signed acceptance. See the
[screen and device matrix](../../3.0ImplementationPlan.md#physical-platform-and-screen-matrix).

| Check | Mode | Status |
| --- | --- | --- |
| Archive ownership, Continue, sync, recovery and exact TV backup | Offscreen, muted and isolated source tests | 57 passed at source baseline `35a9d8ac`. 85 passed at `5f945c2e` with the exclusion, checkpoint ownership and controller suites included. |
| Lemmix iOS and tvOS source compatibility | Standalone SDK typecheck using a snapshot of `6a5e39e1` with the Store profile | Passed both application entry points and UIKit regression sources. The tvOS beta SDK warns about an optional GameKit callback in Weekly Rescue. Live service and device acceptance remain pending. |
| Clean and owned installations, upgrade, cold reopen and selected Hot Seat | Signed packages on Mac, iPhone, iPad, Duo and Apple TV as applicable | Pending. |
| Classic, L2, L3 and supported NeoLemmix routes, rules, styles and replay | Current candidate resources and targeted replay checks | Pending. Recount the open bundled rows from the [closure register](../BundledClosureVelocity.md). |
| L2 and L3 fan packs and standalone levels | Offscreen native source checks, store SDK checks and signed-device acceptance | Offscreen tests imported 17 downloads and rendered, stepped and reopened one level per download. The scan constructed 533 native runtimes and restored eight auto-filler checkpoints. The stock L2 gate passed 120 routes, 70 carry-over variants and all 12 tribe chains. One archived L2 file has no exit. Fan-level winning routes, physical devices and package delivery remain open. See the [sequel fan inventory](../../FanLevels.md#lemmings-2-and-3-in-30). |
| Minimum Mac window, iPhone rotation, iPad compact and Duo poses, TV reading and focus | Rendered targets, accessible actions and actual inputs | Pending. |
| Production cloud reinstall, recovery, benchmark and voting | Signed builds and isolated test identities | Pending. |
| Performance and joy in a complete session | Hardware measurements and newcomer and veteran play | Pending. Include the first rescue, Retry, return the next day and the late Golden Path. |
| Package, update and delivery | Per-product signed receipts and installed upgrade | Pending. The [release schedule](../../ReleaseSchedule.md) governs delivery order. |

The integrated test run used the offscreen and muted runner on Apple silicon
with macOS 27.3 and Swift 6.4. Isolated suites covered archived Hot Seat backup,
legacy saves, simulated cloud recovery, Continue, the active Journey exclusion,
reopening after a slot moved and controller input. The retained local logs are
`.build/v3-baseline/save-resume.log` and
`.build/v3-baseline/integrated-regression.log`.

```sh
LEMMINGS_TEST_WINDOWS=offscreen LEMMINGS_TEST_AUDIO=muted \
  python3 Tools/UITestRunner/run.py swift test --disable-sandbox --jobs 2 \
  --filter 'JourneyResumePersistenceTests|LegacyHotSeatLearningTests|CloudLibraryTests|ContinueResolverTests|ArchivedJourneyBackupTests|MobileCheckpointOwnershipTests|MobileJourneyAvailabilityTests|MobileJourneyReturnTests|DJTouchpadShortcutTests|TVControllerBindingsTests'
```

The SDK baseline uses `zsh Scripts/check-apple-ui-sdk.sh ios` and
`zsh Scripts/check-apple-ui-sdk.sh tvos` from a snapshot of the pinned Lemmix
product source. It uses the Store compilation guard. Local SDK logs are
`.build/v3-baseline/lemmix-ios-sdk.log` and
`.build/v3-baseline/lemmix-tvos-sdk.log`.

## First implementation slice

| Check | Evidence |
| --- | --- |
| Home and saved routes | 68 targeted Swift tests passed offscreen and muted. The new tests exercised Golden Path action names and hit targets, retained a legacy saved title and position, and rebuilt a missing queue from recorded progress. |
| Shared layout and artwork | 90 navigation states, 2,160 layouts and 720 bitmap renders passed. The audit includes narrow phone, iPad, Duo and TV surfaces. |
| Store source profiles | The updated Lemmix iOS and tvOS modules, app entry points and UIKit regression sources typechecked. Real input and signed device checks remain open. |
| Localisation | The release catalogue check passed with 3,684 translation keys. |
| Rankings | 21 isolated tests passed with resource warnings treated as errors. A failing test established that the old SQLite connection stayed open after its transaction. The new check verifies commit, rollback and close. |
| Campaign fixtures | 322 campaign fixture hashes match the coverage manifest. This check verifies retained evidence. |

Local logs and captures are in `.build/v3-execution`. The Home change uses the
current authored route. The 3.0 Easy-to-Crazy course and public playtest marker
have their own acceptance work.

### Original authored course blocker

The previous curriculum generator targeted Learning-30. The app bundled
Learning-32. The generator stopped on *It's a trade off*. Its authored position
was 990 and the restored capstone range ended at 985. The playtest note flags pixel-perfect
timing. An in-memory check with the chapter bound widened exposed a second
failure. The edited course differed from the protected opening at slot 5.
The bundled route also put two seasonal levels inside that opening. The
seasonal suite reproduces this failure on the unmodified source.

The new diagnostic regressions name the failing lesson or the first differing
slot. The validation still enforces ordering and rejects invalid inputs.

### Learning-32 reproduction restored

The owner’s Learning-32 commit `a94acb359` contains matching plans for the
protected 78-lesson opening and the capstone range. A later consolidation
restored older plans alongside the new runtime manifest. Restoring the matching
plans and regenerating their review records passed the authoring check and all
nine Python tests. The 296 shipped lessons, their order and their solution file
match the previous runtime files byte for byte. This establishes the existing
route as a reproducible baseline for 3.0 curation.

### Learning-33 candidate

Learning-33 removes *It’s a trade off* from Golden Path after the owner reported
pixel-perfect timing. The Oh No! More Lemmings campaign retains the level.
The 295 remaining level entries keep their order and exact source identities.
One comparison citation on *The Next Lemeration* changed after regeneration.
The solution file matches Learning-32 byte for byte.

The curriculum check, ten Python checks and 54 focused Swift tests passed.
The Swift tests ran offscreen and muted. They cover import from Learning-30,
31 and 32, resuming past a withdrawn lesson, the former finale, an archived
Hot Seat, Home and checkpoint ownership. The final slot falls back to
*This Corrosion* and retains the saved run ID and carried data.
The campaign inventory check verified 322 fixture hashes.

The broader difficulty suite ran 43 tests. Seven failures also reproduce
against Learning-32. They cover the early full-rescue tutorial, the opening
and open-practice structure, the initial visibility of the exit in
*The Undiscovered Country*, and the pending seasonal review of
*A Block from Home*. Review these against the owner's protected opening and
seasonal scope before accepting the stage curve.

The standalone resource and replay tools now compile with the shared
Classic loaders. The resource tool verified four exact resource identities
from Ultimate Lemmings 2.9 build 118, including Classic, a fan level, a
seasonal level and the candidate finale.

On 2 December, the current Classic engine at `6d601c39` passed all 295
Learning-33 winning replays against the standard 2.9 build 118 resources.
The verifier matched each source and replay revision. It checked the exact
final state and recorded the rescue quota tick and remaining tools. The
local result is `.build/v3-publication/finale-native.json`, SHA-256
`a6410e0b63bc5f7ed1cfb24e74321545e2a0d286ebbfa29c50a2bd9b1606de04`.
This covers the authored route on the recorded Mac resources. Candidate
packaging, other bundled routes and first-play difficulty remain open.

### Combined feature candidate

Merge `bc2477b4` combines Community Playlists with native sequel fan
imports on the shared 3.0 branch. The mobile playlist loader keeps both
the portable level checks and the native sequel store. It prepares the
same queue for preview and checkpoint restore. The combined release
catalogue has 3,741 translation keys and no direct UI literals flagged.

The rankings service uses one transaction owner for playlists. All 27 local
HTTP and service tests passed, with resource warnings treated as errors.
The Golden Path checks cover anonymous read, operator publish, withdrawal,
restart and immutable snapshot IDs. The map shows one comparison and the
date of a cached marker. Continue or Resume stays primary.

The updated bitmap audit passed 90 states, 2,160 layouts and 720 renders.
The map fixtures include current and cached markers. The native Mac check
also verifies the accessibility label and button hit targets. The iOS and
tvOS Store entry points and UIKit regression sources typechecked.

The native L2 runtime checks passed. All 120 campaign levels loaded and
advanced on the standard 2.9 resource tree, and its four practice maps passed.
The longer campaign replay run stopped after 48 successful witnesses. Full
candidate replay acceptance remains open. The L3 runtime suite passed against
the same 2.9 resource tree. The focused mobile Journey and cloud checks passed
62 tests.

### Publication status

On 2 December 2026, the GlassCode rankings host deployed the service
source from `8491312a`. The online SQLite backup passed its integrity
check. Startup retained 480 ranking players, 3,761 runs and the live
completion catalogue. The installer kept a separate configuration
backup in `/var/backups/lemmings-rankings/20261202T025454Z`.

Platform HTTP checks passed through the public proxy. The rankings smoke
test uploaded and downloaded a temporary score, action replay and
movie, then removed them. The playlist smoke test verified preview,
revision updates, stale edit rejection and withdrawal. The approved
Learning-33 benchmark is live. An anonymous HTTPS read using the
native client decoded the published snapshot.

GitHub published [Ultimate Lemmings 3.0 build 120](https://github.com/ErikVeland/Lemmings/releases/tag/v3.0)
on 2 December. Both universal Mac packages passed Developer ID signature,
notarisation and Gatekeeper checks. All five direct patches rebuilt the signed
app and its notarisation ticket. GitHub's asset digests and the live Sparkle
feed match the local records. See the [Mac delivery receipt](MacDelivery.json).

The headless source gate passed 764 tests. The focused keyboard, release-rate,
localisation, Journey recovery and bundled render checks passed. The wider
local sweep reproduced existing carousel, tutorial, release-copy and Tamil
bitmap test failures on the earlier candidate. Physical-device and signed
upgrade walkthroughs remain open.

The Mac About page and updater show the 3.0 notes. The first-run What's New
page still uses the earlier controls copy. The reviewed TV depth edits are
in the original checkout. An isolated merge found conflicts in shared HUD
and menu source.

### Mac consolidation and App Store comparison

App Store Connect status on 2 December 2026, Australia/Brisbane. Ultimate
Lemmings is the GitHub Mac release. Ultimate Lemmix is the App Store product.

| App Store surface | Exact build | Work missing from that build |
| --- | --- | --- |
| Mac | 2.9 build 122, waiting for review | No 3.0 package uploaded. The first 3.0 submission still needs the Golden Path map and benchmark, Community Playlists, native sequel fan imports, the fresh Journey breaks, and the Mac keyboard and HUD changes. |
| iPhone, iPad and Duo | 2.9 build 121, waiting for review | No 3.0 package uploaded. The first 3.0 submission still needs the Golden Path map and benchmark, Community Playlists, native sequel fan imports, fresh Journey breaks and the pressed HUD controls. |
| Apple TV | 3.0 build 122, waiting for review, from `2cb5621f` | This build includes the Golden Path benchmark, Community Playlists and native sequel fan import. It still needs the fresh Journey breaks, pressed HUD artwork and the later TV overhaul. The overhaul covers depth, focus, large-text word breaks, the direct gameplay Hint control and menu flows. |

The TV 3.0 source already includes the Duo HUD redraw change in the shared
UIKit controls. Physical Duo fold and rotation checks remain open. Complete
signed upgrades, saved-route recovery, controller and remote use, VoiceOver
and production cloud checks on each applicable device.

Players can see how they compare with Erik and Uva. The service does not
accept Keep/Delete ballots yet. The owner review and route publication flow
also remains open. The authored Golden Path is playable. Generated Fresh
Journeys still need feature acceptance. The visionOS work remains a local
prototype.

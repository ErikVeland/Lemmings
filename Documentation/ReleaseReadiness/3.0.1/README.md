# 3.0.1 candidate checks

## Product baselines

Both candidates include shared main through `89e240ca` and shared changes
through `32690231`. This brings across the Journey exclusion for *Mind Your
Step*, the DualSense music shortcut and the 3.0 updater regression. The
candidates also include adaptive rescue haze, Apple TV menu and focus work,
and the gameplay Hint button. The working tree that contains the TV
first-launch, backup and transfer drafts retains that work for review.

| Product | 3.0 source | 3.0.1 candidate | Platform builds |
| --- | --- | --- | --- |
| Ultimate Lemmings | `d9a24f37` | `feature/3.0.1-ultimate-lemmings` | Mac 121 |
| Ultimate Lemmix | `a0c9e3b1` | `feature/3.0.1-ultimate-lemmix` | Mac 123, iPhone/iPad/Duo 122, Apple TV 123 |

The Lemmings manifest keeps the archival iOS build 48 and tvOS build 23.
The [3.0 readiness record](../3.0/README.md) contains the signed 3.0 evidence.

## Terrain and artwork

| Engine | Offscreen or headless verification |
| --- | --- |
| Classic | The *Just dig!* shaft clears the 21 reported pixels. The artwork matrix covers DOS, Amiga, Macintosh colour and monochrome, and Custom fallback with colour, display and effects changes. Checks cover rewind, new checkpoints and matching legacy replay history. The Mac settings check keeps the session, run ID and replay digest when artwork or colour depth changes. All 292 official replays match. |
| Lemmings 2 | Static and animated destructible tiles clear at 1× and 2×. The native Beach cut keeps its background colour, and the Circus cannon moves over fixed rails. The engine verifies all 120 native campaign routes and their recorded rescue counts and completion ticks, plus five carry-over routes. |
| Lemmings 3 | The native Macintosh Spade fixture removes the two stray 2× pixels and reveals the same background as the PC version. Native runtime checks cover terrain, traps and tools, plus the Shadow and Egyptian campaign transitions. |
| NeoLemmix | Standard and 2× renderers clip terrain-only decals to live terrain. Checks cover secondary animations, arrows, construction, Stoner and rewind. |
| Lix import | Scene checks cover source masks, transparency and 1× and 2× artwork. |

The final source gate passed 771 tests. The artwork and layout runs passed
24 checks. The TV experience gate passed 187 checks, plus menu, pointer and
gameplay renders. UI automation used the offscreen runner with audio muted.
The localisation release gate passed with 3,738 keys. See
[platform feature parity](../../PlatformFeatureParity.md) for the appearance
matrix, legacy replay limits and Apple TV effects policy.

## Remaining verification

- Lemmings 3 verifies 86 of 90 standalone campaign fixtures. Shadow 7 and
  Egyptian 6, 13 and 29 fail the replay identity check on both main and 3.0.1.
  The strict carried-route gate stops at Shadow 7. The same recorded Shadow 7
  inputs also fail to win during a refresh probe.
- The Mac appearance regression passes. The broader Mac fidelity run stops
  at an existing 44-point target assertion for the wide HUD.

## Release acceptance

Both publication checks and both directions of the shared source comparison
pass. The Lemmix iOS and tvOS SDK checks compile the Store app entry points
and typecheck the UIKit regression sources. The candidates need signed
packages, installed upgrades and physical-device display and input checks.
See the [release schedule](../../ReleaseSchedule.md).

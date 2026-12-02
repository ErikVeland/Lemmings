# 3.0.1 candidate checks

## Product baselines

Both candidates include shared main through `89e240ca`. This includes the
Journey exclusion for *Mind Your Step*, the DualSense music shortcut and
the 3.0 updater regression. The candidates also include the terrain fixes,
adaptive rescue haze and Apple TV menu, focus and Hint changes.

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

The source gate passed 771 tests before the final custom-animation check. The
artwork and layout runs passed 24 additional checks. UI automation used the
offscreen runner with audio muted. The localisation release gate passed with
3,738 keys. See [platform feature parity](../../PlatformFeatureParity.md) for
the appearance matrix, legacy replay limits and Apple TV effects policy.

## Release acceptance

The candidates need signed packages, installed upgrades and physical-device
display and input checks. Use the [release schedule](../../ReleaseSchedule.md)
and keep each product’s signing, asset policy and publication channel.

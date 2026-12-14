# Bundled NeoLemmix packs

This record preserves the approved 28 September 2026 bundling decision.
Read [release scope](ReleaseScope.md) for current coverage and platform support.

## Decision

The owner decided on 28 September 2026 to bundle the NeoLemmix CE 1.2.0 levels
in all builds, the same way the app bundles LLDB fan packs. CE `License.txt`
permits the style images to be copied only to run NeoLemmix. The owner
therefore chose to bundle only the 26 styles that `License.txt` assigns to DMA.
These styles are conversions of the original assets that the owner approved on
15 September. A background updater for community packs is a later change.

## Content

- Source: NeoLemmix CE at commit `38d0449f87501798e78ac668a9494848f4aa9649`.
  The release zip has only 12 styles, so the script reads the git checkout.
- `Scripts/prepare-neolemmix-content.sh [CE_CHECKOUT]` checks the commit and a
  clean `data/external`. Without an argument, it clones the pinned commit into
  `.build/neolemmix-ce`.
- The script copies `data/external/levels/`, the 26 DMA styles and
  `License.txt` into `Content/NeoLemmix/`. Git ignores `Content/`.
- The script excludes community styles, CE interface graphics (`gfx/`),
  executables, sound and music. The unused Stoner mask in `gfx/mask` is not
  needed: `NeoLemmixSpriteSet` accepts a missing mask.
- `manifest.json` records the commit, the style list and the level counts.

## Bundling

- `bundle-game-data.sh … all` copies `Content/NeoLemmix/` to
  `Resources/NeoLemmix/`. The build stops when the manifest is missing.
- The bundle adds about 25 MB.

### Fiat Lem!

Both products include the 80 levels from Pieuw and Dodochacalo's
[12 December 2026 update](https://www.lemmingsforums.net/index.php?topic=6708.msg111360#msg111360).
The original archive is in `Resources/CommunityPacks/fiat-lem.zip`.
The packager checks its SHA-256 and copies the level data and manifests.
The levels keep their original pack identity, author credits and rank order.

Ultimate Lemmings uses its bundled DMA styles for all four ranks. Ultimate
Lemmix retains its pinned Store style inventory. Its NeoLemmix library
checks for each required style piece and uses imported styles where needed.
The imported copy of a pack cannot replace the bundled level files.

## App behavior

- `BundledGameResources.neoLemmix(in:)` returns the bundled levels and styles.
- `NeoLemmixLibrary.discover` lists the bundled source first, then the player
  folder from **Add NeoLemmix Packs…**. A later pack with the same pack ID does
  not appear.
- The library tries the level source's styles first, then the other style
  folders. For a full style inventory, it checks the style names. For the
  partial Store inventory, it checks the pieces too. Starting a level always
  checks all required pieces.
- A level without a styles root shows as **Unavailable**. Starting it explains
  that it needs community styles.
- The home NeoLemmix entry opens the browser without a folder prompt.

## Saved runs

- Restore finds `neoPackID` and `neoLevelID` in the library first, then falls
  back to `sourcePath`. An app move or a removed CE copy does not strand a run.
- Retry keeps the styles root of the running level.
- The changed-source check stays in place.

## Measured content

The Mac bundle includes 794 CE levels and the 80 Fiat Lem! levels.

| Pack | Levels | Ready with DMA styles |
| --- | --- | --- |
| Lemmings Redux | 160 | 156 |
| NeoLemmix Introduction Pack | 120 | 65 |
| Original Lemmings | 514 | 498 |
| Fiat Lem! | 80 | 80 |
| Total | 874 | 799 |

## Tests

- `NeoLemmixLibraryTests`: bundled priority, duplicate pack IDs, per-level
  styles roots and lookup by IDs.
- `BundledGameResourcesTests`: 26 styles, the licence, four packs and all 799
  ready levels.
- `AppIntegrationTests` (`TEST_SCOPE=neo-pack`): all 12 Spotlight routes,
  original pack credits and checkpoint restore by pack and level ID.

## Original scope limits

- The community-pack updater.
- iOS and Monterey packaging.

## Rights note

CC BY-NC 4.0 does not permit commercial use. A paid release needs a separate
permission from the CE authors.

# Bundled NeoLemmix packs

Every release includes all 874 levels and their graphics. The 16 December
2026 decision replaces the September limit of 26 DMA styles. Players can
start the bundled levels without importing a pack or downloading graphics.

## Release inputs

The shared packager in `Tools/AlternativeAssets/neo_community.py` reads the
NeoLemmix folder from the verified v2 game data archive. The build caches
the archive in `.build/dependencies`. For an offline build, set
`LEMMINGS_V2_ASSET_ARCHIVE` to a local copy. The packager checks the SHA-256
before it reads the archive. It excludes the other games from this step.

The archive supplies 794 levels from CE commit
`38d0449f87501798e78ac668a9494848f4aa9649`, 70 styles, nine gadget sounds
and the CE licence. The 70 styles include the 44 community styles that the
September build omitted. Some themes also need separate character artwork
to draw lemmings and skill pickup icons. The 64 files in
`Resources/CommunityPacks/neo-characters.zip` come from the existing
`flopsy_soniclems` and `gigalem_millas` folders in `FanRuntime.zip`
(SHA-256 `5b573f15a6f3905670c6fa399f0bcd2012c40a7f6c2e5ce33db88b4bb0895a6b`).

Run `Scripts/prepare-neolemmix-content.sh` to prepare the three CE packs
for development. An optional CE checkout argument checks the revision and
local changes. Release builds add Fiat Lem! and verify the complete tree.

### Fiat Lem!

Both products include the 80 levels from Pieuw and Dodochacalo's
[12 December 2026 update](https://www.lemmingsforums.net/index.php?topic=6708.msg111360#msg111360).
The original archive is in `Resources/CommunityPacks/fiat-lem.zip`.
The packager checks its SHA-256 and copies the level data and manifests.
The levels keep their original pack identity, author credits and rank order.

## Browser

**Fan Lemmings → Browse packs → NeoLemmix** opens the four packs. Search
also finds each pack by title or creator. The NeoLemmix game menu stays
available. The library uses the first copy of each pack ID, with bundled
levels first. It checks each required piece before it enables a level.
It tries the pack's own styles folder first. A fallback folder must
contain all the required pieces. The library checks the level revision
and resolves the pieces again when the level opens.

To identify a missing piece, run the following command from the repository.
Replace the paths with the pack and styles folders. Add a second styles
folder after the first to check a fallback. The report lists the pack,
level ID, level title and first unresolved dependency for each failed level.

```sh
swift run LemmingsDataTool inspect-neolemmix Content/NeoLemmix/levels --styles Content/NeoLemmix/styles
```

## Saved runs

- Restore finds `neoPackID` and `neoLevelID` in the library first, then falls
  back to `sourcePath`. An app move or a removed CE copy does not strand a run.
- Retry keeps the styles root of the running level.
- The changed-source check stays in place.

## Measured content

| Pack | Levels | Started and rendered |
| --- | ---: | ---: |
| Lemmings Redux | 160 | 160 |
| NeoLemmix Introduction Pack | 120 | 120 |
| Original Lemmings | 514 | 514 |
| Fiat Lem! | 80 | 80 |
| Total | 874 | 874 |

## Tests

- `BundledGameResourcesTests` checks the level inventory, licence, graphics
  and style references in a built app.
- Set `LEMMINGS_RELEASE_RESOURCES` to the prepared app resources directory.
  Run `NeoLemmixReleaseCatalogueTests` through `Tools/UITestRunner/run.py`.
  The test checks all 874 levels, advances each simulation one tick and
  renders a frame without writing player progress.
- `NeoLemmixRecreatedArtworkTests --all-bundled` compares the original and
  Macintosh artwork modes. The prepared release fixture rendered 874 levels
  with no missing styles or failed renders.
- `NeoLemmixLibraryTests` covers duplicate packs and saved level IDs.

These checks establish launch and rendering coverage. A complete solution
replay requires a separate test. The [release scope](ReleaseScope.md)
records earlier rights reviews and replay coverage.

## Rights note

CC BY-NC 4.0 does not permit commercial use. A paid release needs a separate
permission from the CE authors.

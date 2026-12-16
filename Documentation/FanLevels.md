# Fan levels

The app includes the packs in `Content/LevelPacks`. Fan Levels opens this
collection directly. No folder selection or internet connection is required.
The packaging step copies the ZIP archives and a level-count index into the
signed app bundle. The index is generated with the same decoder used for play.
Configuration INI files are excluded. Binary levels with an INI extension are
recognised by their contents.

At each launch, a background task checks the newest releases in the
[Lemmings Level Database](https://lldb.camanis.net/levelpack/list). It skips
installed pack IDs and follows listing pages until it reaches a page of known
packs. Requests are sequential and spaced by 1.5 seconds. This is an additions
check, not an automatic replacement of existing packs or saved solutions.

New archives are checked for size and ZIP structure, then inspected for readable
LVL, INI or classic DAT levels. Only a pack with readable levels enters the
library. It is written to a temporary file and moved into place after validation.
Executables in an archive are never run, and archive paths are never extracted
onto the filesystem. Unsupported formats and failed downloads do not appear as
empty packs. The next launch can retry them.

Downloads live in
`~/Library/Application Support/Ultimate Lemmings/Fan Levels`.
They supplement the embedded collection and remain available offline. A failed
check leaves all installed packs and progress intact. Status appears in the fan
pack browser, without a dialog or separate window. Background additions preserve
the selected pack and do not change a running game.

File → Add Fan Level Folder remains available for an optional personal collection.
It adds to the built-in and downloaded collections. A missing personal folder
cannot hide the embedded packs. Duplicate catalogue IDs appear once.

The updater covers compatible releases in this database. It does not search forum
attachments or install engines and graphics dependencies for unsupported formats.

## Browsing

Open **Fan Lemmings** from Play or Level Select. On Apple TV, use Browse games.
The same five choices appear on every platform when the full library is installed.

- **Start here** offers Building Practice, The Unidentified Territory (TUT)
  and the NeoLemmix Introduction Pack.
- **Browse packs** opens the four engines and **All packs A-Z**. The index
  includes bundled packs, downloads and personal imports. Select a pack to
  see its levels. Use Back to return to the previous group.
- **Creators** lists packs with a known credit. The browser uses the pack
  metadata and published Creator Spotlight credits. Older archives without
  credits still appear in the index and in search.
- **Collections & playlists** opens playlists, favourites, recent levels and
  published Creator Spotlights.
- **Add packs** groups import, sequel sources and the update check.

Search the opening page by pack name, creator, engine or LLDB number.
For example, search for **Kieran** to see packs for both sequels.
Results show the engine beside each pack. Open a pack to browse its levels.
The browser groups large lists into alphabetical ranges and keeps numbered
packs in order. Each pack selection page shows at most ten choices.

Lists reflow into up to three columns when the content area has room. Narrow
phones retain one column. Labels wrap, section headings start a new row, and
incomplete final rows fill the available width. Mobile resizing keeps the visible
entry and selection. Longer Mac lists scroll inside their body while navigation
stays fixed.

Grouping changes navigation only. It preserves archive names, original pack and
level titles, catalogue IDs, progress, favourites, playlists and saved runs.
New downloads and local imports use the same rules. Unrecognised collections
remain visible under **All packs A-Z**. The shared classification lives in
`FanLevelOrganisation.swift`, including the explicit aliases for older archives.

## Lemmings 2 and 3 in 3.0

Choose **Fan Lemmings** in either sequel menu to see its packs.
From **Fan Lemmings → Browse packs**, choose **Lemmings 2** for
408 levels in 14 packs or **Lemmings 3** for
125 levels in three packs. Each release includes all 533 levels. The native
engines need the original game data to start a level. If the app asks for
game data, install it once. You do not need to import these packs.

The build checks the catalogue and all 17 archive hashes in
`Resources/CommunityPacks/SequelFanPacks`. The archives match the curated
v2 game data. The browser uses each pack ID once across bundled files,
restored data and personal imports. A different revision keeps its own ID.

To compare a full build with a restored Store build, set
`LEMMINGS_TEST_APP` to the full app, `LEMMINGS_TEST_MOBILE_RESOURCES`
to the prepared Store resources and `LEMMINGS_V2_ASSET_ARCHIVE` to the
verified archive. Run `GameAssetPackTests/testDownloadedSequelRestorationLoadsBothNativeGames`.
The test compares the paths and contents of the campaign, fan and NeoLemmix
files after installation in temporary storage.

The 3.0 scope includes the known native sequel packs and standalone levels
from both pages of the [Levels for Other Engines board](https://www.lemmingsforums.net/index.php?board=23.0).
The inventory uses the [forum's pack index](https://www.lemmingsforums.net/index.php?topic=4941.0)
and both sequel collection threads.

| Engine | Pack or download | Source check on 2 December 2026 |
| --- | --- | --- |
| Lemmings 2 | Kieran Millar — [Quest From Kieran 2](https://www.lemmingsforums.net/index.php?topic=3655.0) | 120 level files. |
| Lemmings 2 | Kieran Millar — [The Lost Tribe](https://www.lemmingsforums.net/index.php?topic=3655.0) | 10 level files in a separate archive. |
| Lemmings 2 | Kieran Millar — [Fun With Blockers](https://www.lemmingsforums.net/index.php?topic=4113.0) | 10 level files, v2. |
| Lemmings 2 | Kieran Millar — [Holiday Tribe 2017](https://www.lemmingsforums.net/index.php?topic=3604.0) | 10 level files. |
| Lemmings 2 | Kieran Millar — [Holiday Tribe 2020](https://www.lemmingsforums.net/index.php?topic=5247.0) | 10 level files, v4. |
| Lemmings 2 | Kieran Millar — [Lemmings ... In Space!](https://www.lemmingsforums.net/index.php?topic=4135.0) | 10 level files, v2. |
| Lemmings 2 | Ste Woz Ere — [Tribes of Steel](https://www.lemmingsforums.net/index.php?topic=5664.0) | 120 level files, v13.12. The author lists this as a work in progress. |
| Lemmings 2 | Chris Hodges — [Lemmings 2 Pack](https://www.lemmingsforums.net/index.php?topic=3261.0) | 33 level files in the PC archive. |
| Lemmings 2 | [Custom levels thread](https://www.lemmingsforums.net/index.php?topic=990.0) | 81 level files in the 2013 compilation, including revisions and an untitled file with no exit. |
| Lemmings 2 | weirdybeardy — [You Only Lem Twice](https://www.lemmingsforums.net/index.php?topic=990.msg32064#msg32064) | One early revision. |
| Lemmings 2 | weirdybeardy — [You Only Lem Twice and Oot 'n' Aboot!](https://www.lemmingsforums.net/index.php?topic=990.msg32520#msg32520) | Two loose DAT files from the same post. |
| Lemmings 2 | geoo — [Recycling Plant](https://www.lemmingsforums.net/index.php?topic=990.msg33027#msg33027) | One loose DAT revision. |
| Lemmings 2 | geoo — [Give-And-Take](https://www.lemmingsforums.net/index.php?topic=990.msg33063#msg33063) | One loose DAT revision. |
| Lemmings 3 | Kieran Millar — [Quest From Kieran 3](https://www.lemmingsforums.net/index.php?topic=4072.0) | 90 fan levels with referenced object data. Seven extra slots and their object files match the stock game byte for byte. |
| Lemmings 3 | Clam — [Clam Spammer's Egyptian Tribe](https://www.lemmingsforums.net/index.php?topic=897.0) | 30 level files with object data. The archive puts them in a subfolder. See the [Chronicles collection thread](https://www.lemmingsforums.net/index.php?topic=966.0) for source context. |
| Lemmings 3 | Clam — [Egyptian Tribe Demo](https://www.lemmingsforums.net/index.php?topic=897.0) | Five earlier level and object file sets. |

The source audit checked 173 DAT and archive attachments across 13 forum
topics. It found five loose L2 revisions outside the compilation. A sixth
loose file, Breeze into the Light, matches an archived revision after
decompression. Clam's demo adds five L3 entries with distinct object data.

The Swift decoders read 541 level files across 17 original downloads.
The release excludes seven stock L3 slots from Quest From Kieran 3 and
one L2 file with no exit. This leaves 533 fan levels.

For additional packs, **Fan Lemmings → Add packs** offers **Find sequel packs** and
**Import fan pack**. The source list links to the author posts.
Mac and iOS accept ZIPs, loose DAT files and folders.
On Apple TV, the existing transfer page accepts a ZIP or loose DAT file and can
open the author post on a companion device. The app reads installed sequel
assets and keeps each imported revision available offline.

Offscreen tests imported each download. They rendered, stepped and reopened
one level per download. The full scan constructed 533 native runtimes,
including all 125 L3 entries and all 12 ten-entrance Tribes of Steel finales.
It restored and replayed the opening 80 ticks of all eight L2 auto-filler
levels. The stock L2 replay gate verified 120 routes, 70 carry-over variants
and all 12 tribe chains.

New native L2 checkpoints with active fill streams reopen across processes.
Older checkpoints can still fail if their hash included a process address.

The original compilation retains `l2levels/geoo/Highland.dat`. This untitled file has
an entrance and no exit. It cannot run as a playable level.

Winning routes for the fan levels, signed packages and physical-device
checks remain open.

Show the author's current revision in Fan Levels. Retain identified older
revisions for compatible saves. Give each pack its own identity and keep its
authored order, tribe and population rules. Standalone puzzles keep their
source credit and use their own records. Distinct levels can share a DOS
filename. Only merge byte-identical records after checking all dependencies.
Include L3 object data and required asset revisions in checkpoint compatibility.

Reuse the installed sequel assets and keep the original campaigns intact.
Use the same fan library on Mac, iPhone, iPad, Duo and Apple TV. For each
product, apply its existing policy to bundling and in-app distribution.
A player can use the author's source and import a supported archive where
the product's policy calls for local import. See the
[3.0 implementation plan](3.0ImplementationPlan.md#9-finish-the-wider-library-and-optional-replayability)
and [acceptance register](ReleaseReadiness/3.0/README.md#acceptance-matrix).

## Alternate artwork

Macintosh and Amiga modes use release artwork for pieces that match the stock
ground set. Macintosh mode reconstructs changed terrain and object frames at
the native 2× artwork scale. It uses measured Macintosh colour-boundary rules
and material details from the source colours. Each source cell keeps its
opacity, and objects keep their frame order and timing.

Macintosh reconstruction also covers changed palettes, mostly custom ground
sets and changed special pictures. A stock special picture keeps its original
Macintosh art. When no release matches a custom ground set, the source style
slot selects the Macintosh sprite family and every piece uses reconstruction.
Amiga mode keeps its existing 50% match rule and doubled source-pixel fallback.

Artwork does not change collision, triggers or replays. Run
`zsh Scripts/run-mac-artwork-tests.sh` for matched and changed-piece checks.
Run `zsh Scripts/run-classic-mac-artwork-audit.sh` to check every bundled fan
level and distinct changed asset without gameplay ticks.

## Checks

`Scripts/run-fan-library-tests.sh` exercises first-run discovery, duplicate IDs,
download validation, pagination, repeat launches, offline operation and malformed
responses. Pass `--live` to also check the current public catalogue.

`FanLevelOrganisationTests` checks complete pack coverage, stable identities,
numeric and mixed-case sorting, categories, search and bounded groups.
`TEST_SCOPE=fan-library zsh Scripts/run-app-integration-tests.sh` checks every
Mac group at three window sizes, full captions, input targets and Back focus.
It also captures shared phone, tablet and TV bitmap pages. These checks run
muted and offscreen. iOS and tvOS compilation was checked from an isolated
source snapshot. Physical device and controller journeys remain manual checks.

`Scripts/build-local-app.sh` runs `Scripts/index-fan-levels.sh` before packaging,
so the first launch has an accurate total without scanning every pack.

## Reviewed pruning

The working source after beta 28 contains 6,020 Classic-format fan levels in
535 packs. The user
authorised removal of 23 empty or malformed records. No complete pack was removed.
`Tools/FanLevelCatalog/prune.py` reproduces the reviewed deletions from the original
archive hashes before indexing. Packaging checks the resulting archive hashes.

Pruned DAT archives contain `classic-section-slots.json`, mapping physical records
to their original slot numbers. Retained compressed records stay byte-for-byte
unchanged. Saved attempts keep their level identity, and restored queues omit
deleted entries. The [pruning manifest](FanLevelPruning.json) records every removal.

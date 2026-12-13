# Level collections

Open Collections from Play or the Level Select pack browser.
Favourites contains bookmarked levels. Recently Played contains the latest
50 distinct levels, newest first. Replaying a level moves it to the front.

## Starter playlists

Open Playlists to find curated routes for the game data you have installed.

| Playlist | Levels |
| --- | --- |
| First Shift | Classic Fun 1–3. Dig, float and block. |
| Permit to Build | Classic Fun 5 and 7, then Oh No! Tame 14. Bash and build. |
| Below Street Level | Oh No! Tame 4, 6, 10 and 17. Bash and mine. |
| Open Starter | Three project-authored levels from Ultimate Lemmix. |
| The Tame Shift | All 20 Tame levels from Oh No! More Lemmings. |
| Holiday Fun | Four Xmas levels each from 1991 and 1992, 16 Flurry levels from 1993, and 16 Frost levels from 1994. |
| Practical Jokes | Classic Fun 17 and Taxing 6, Oh No! Crazy 11 and Wild 10 and 12, Genesis Present 16, Holiday 1993 Blizzard 3, Holiday 1994 Hail 6 and PSP 28. |

Practical Jokes uses the levels from the Lemmings Forums thread
[Joke levels in the oficial saga](https://www.lemmingsforums.net/index.php?topic=7727.0),
in release order. Taxing 6, Compression Method 1, comes directly after its
set-up, Fun 17. Genesis Present 16 and PSP 28 come from the bundled fan
conversions. The route pins each fan archive by SHA-256. A changed archive
counts as a missing level. NES Tricky 5 is not in the bundled content.
Post-Modernism needs the ArtLems pack and its custom style.

Holiday Fun follows release order. Its 40 puzzles cover each game's first
rank and vary in difficulty. Each preset needs every level in its route.
Starting a preset creates a resumable run with a fixed level order.

### Missing levels

Every preset stays listed. A complete preset shows its level count. An
incomplete preset shows available/total, for example 2/9. Its page keeps
each missing level in place, greyed out, with its rank, number and game.
Play stays off until every level is available.

When official levels are missing in Ultimate Lemmix, the primary action is
Download game assets (253 MB). It opens the licence confirmation and then
the download. Cancel returns to the playlist. On iPhone and iPad, a finished
install returns to Playlists. On Mac, it returns to the library. Apple TV
receives game data by transfer, so its primary action opens Game Data.
Fan levels also need the Classic runtime from the game assets.

## Creator Spotlight

In either product, open **Collections → Creator Spotlight**. Choose a
creator and a level. Each level shows its original pack. The newest issue
appears first, and earlier issues stay available. Classic fan levels require
their original archive. NeoLemmix levels require the same level revision and
the styles that it uses.

| Month | Creator | Levels | Original packs |
| --- | --- | ---: | --- |
| December 2026 | [namida](https://www.lemmingsforums.net/index.php?topic=1922.0) | 13 | Lemmings Plus DOS Project, Mild, Wimpy, Medi and Danger |
| January 2027 | [mobius](https://www.lemmingsforums.net/index.php?topic=4045.0) | 10 | mobius1 and mobius05 |
| February 2027 | [Pieuw & Dodochacalo](https://www.lemmingsforums.net/index.php?topic=6708.0) | 12 | Fiat Lem! |

Add one dated issue per month to the shared spotlight catalogue. Select
at least ten verified levels from creators with a substantial body of
published work. Keep earlier issues and their level references intact.

Both products include all 80 Fiat Lem! levels. February features six levels
by each creator across the four ranks. Ultimate Lemmings for Mac includes the
required styles. The Ultimate Lemmix Store profile has part of the style set.
Import a NeoLemmix folder with the full styles to play the whole pack and
Spotlight on that profile.

The native check loaded, rendered and restored a checkpoint for all 80
levels. All 80 replays won in both the standard engine and the Store
build of the engine with full imported styles. Both runs produced the
same rescue counts and frames. Of the 80 replays, 78 matched the level
version and two came from earlier revisions.

The audit used JawaJuice's pack replays and MASTER-88's replay of Funhouse
Shmunhouse. If a replay met the rescue quota with lemmings still active,
the audit used Nuke to finish the attempt. All 12 Spotlight levels won
with matching replay versions.

Impero 13, Honey, I Shrunk the Lems, rescued 25 of 25 on frame 3993.
The crowd falls at x=946. The flipped fire trigger starts at x=949.

All 72 matching versions with a recorded rescue frame reached the quota
on that frame. Seven replays have no recorded frame. Crisis Management
uses an older replay and reached the quota on frame 979 instead of 976.
No skill assignment failed. Two replays contain position differences.
In Rooftop Run, the first two assignments were two pixels higher than
recorded. In Emeraldpunk 5047, all six were 40 pixels farther right.
Both matched their recorded rescue frames. The cause of these differences
is unconfirmed.

See the [per-level verification record](ReleaseReadiness/FiatLem-verification.tsv)
and the [replay thread](https://www.lemmingsforums.net/index.php?topic=6708.msg111364#msg111364).

To repeat the check, set `LEMMINGS_FIAT_FULL_RESOURCES` to the folder that
contains `NeoLemmix/levels/Fiat Lem!` and `NeoLemmix/styles`. Set
`LEMMINGS_FIAT_REPLAYS` to the folder with the 80 matching `.nxrp` files.
The test checks the file hashes against the verification record.

```sh
python3 Tools/UITestRunner/run.py swift test --filter FiatLemReplayTests
```

## Personal collections

The Favourite control uses the shared stone button and pixel star. An outlined
star means unsaved. A filled star means saved. Level Select and results both
provide this control. Collections use the existing level carousel and guarded
launch routes. Start opens a new attempt. Resume retains its checkpoint meaning.

Collections belong to the player taking the turn. A result bookmark belongs to
its attempt owner even when Hot Seat has queued a different player. Campaign,
fan-pack, NeoLemmix-pack, L2 and L3 levels use their typed catalogue identities.
L2 practice scenes and standalone NeoLemmix files have no catalogue route and
remain outside these collections. Collection entries grant no progress or unlocks.
Missing or changed sources remain visible and cannot start through a shortcut.

Each player's file lives under Level Collections beside the arcade records.
The playlist persistence implementation provides atomic writes, a validated
backup, invalid-file preservation, a writer lock and stale-writer rejection.
Collections do not modify playlists, saved runs or campaign namespaces.
Deleting a profile removes its collection file and backup.

Native collection checks run with `TEST_SCOPE=collections` through
`Scripts/run-app-integration-tests.sh`, using the offscreen, muted runner.

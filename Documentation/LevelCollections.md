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

### Replay verification

The standard engine and the Store engine with full imported styles reached
all 80 rescue quotas. The current set uses 76 community replays and four
[native regression recordings](../Tests/Fixtures/FiatLem). All 80 match the
level ID and revision. No assignment failed or differed in position or
direction. All 74 recorded rescue frames matched. Six community replays
have no recorded rescue frame.

The four native recordings use JawaJuice’s routes. The tests check each
assignment and rescue frame against the current level. NeoLemmix CE also
played these four recordings in the independent check below.

| Level | Revision | Saved / required | Rescue frame | Recording change |
| --- | ---: | ---: | ---: | --- |
| Scando 07, Rooftop Run | 13 | 59 / 59 | 6310 | Recorded the same inputs with current foot positions. |
| Impero 07, Crisis Management | 24 | 46 / 46 | 979 | Assigned the Builder on frame 374 instead of 375. |
| Impero 12, Emeraldpunk 5047 | 99 | 18 / 18 | 1802 | Recorded the same inputs with current foot positions. |
| Impero 18, False Happiness | 46 | 69 / 69 | 1882 | Assigned the first Climber on frame 191 instead of 186. |

Impero 13, Honey, I Shrunk the Lems, rescued 25 of 25 on frame 3993.
The crowd falls at x=946. The flipped fire trigger starts at x=949.
CE saved one more lemming and finished with 26 on frame 4041.

### Independent CE frame check

NeoLemmix CE 1.2.0 passed all 80 current recordings in Mass Replay Check.
The [reference table](ReleaseReadiness/FiatLem-CE-frames.tsv) identifies
each input by level ID and replay SHA-256. The CE report confirmed each
revision and run length. In 27 runs, CE continued past the rescue quota.
Both the standard and Store builds matched the recorded fields on all
229,359 physics ticks per product. This includes 2,327 ticks after quota.
The Store check used its own level files with the full imported styles.

The Windows executable ran under Wine in a muted, isolated virtual machine.
Its SHA-256 was `58d2fccd31e20d5513ee8d2d5eafb6d368f847d8d2cb4a152efeedcb6d4eaf36`.
A read-only QEMU observer recorded each update after CE processed gadgets.
The reference digest uses CE data alone. The native test computes a separate
SHA-256 over the same fields in tick order.

- Check the population, release interval, hatch state, Nuke state and skill counts.
- Check each lemming’s ID, foot position, direction, action, physics frame,
  ascent, fall distances, countdown, bricks, traits and transport state.
- Check the solid, steel and one-way masks. Reuse the mask digest until
  the terrain changes.

CE keeps separate artwork and physics frames. A Walker uses four physics
frames. A Digger holds the first physics frame while its artwork advances.
During teleportation, CE retains the previous action and sets a separate flag.

The recordings assign 10 of the 21 skills. These checks cover the recorded
routes and fields. They do not cover every skill interaction, internal gadget
timer, rendered frame or physical device.

### Original community recordings

The [original verification record](ReleaseReadiness/FiatLem-verification.tsv)
keeps the file hashes for [JawaJuice’s pack replays](https://www.lemmingsforums.net/index.php?topic=6708.msg111364#msg111364)
and MASTER-88’s replay of Funhouse Shmunhouse. All 80 won, including the
12 Spotlight levels. After the rescue quota, the check used Nuke if any
lemmings were still active.

The original Crisis Management replay used revision 22 and recorded frame
976. Revision 24 reached the quota on frame 979. False Happiness used
revision 43 and had no recorded rescue frame. The public replay archives
checked for these levels did not supply matching revisions.

Two original files had stale assignment coordinates. Rooftop Run’s first
two Builders stand at (108, 132) and (172, 142) on the current terrain,
two pixels above the recorded positions. Emeraldpunk’s hatch releases at
x=431. The first Basher walks right to x=470 by frame 110. The recording
says x=430. The first six assignments share this 40-pixel offset. The last
six match. Both replays reached their recorded rescue frames. The tests
check the exact offsets in the originals and all positions in the new runs.

### Repeat the replay checks

Set `LEMMINGS_FIAT_FULL_RESOURCES` to the folder that contains
`NeoLemmix/levels/Fiat Lem!` and `NeoLemmix/styles`. This enables the four
strict tests. To also check the original 80 files, set `LEMMINGS_FIAT_REPLAYS`
to the folder with the original `.nxrp` files. The same command then checks
the current 80 recordings against the CE digests. It reads the four updated
recordings from the repository.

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

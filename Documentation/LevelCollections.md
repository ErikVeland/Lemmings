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
| Holiday Lemmings 2024 | All 50 levels of the NeoLemmix pack by Bradley J (Mobiethian) and Armani: 25 Night, then 25 Daytime. |
| Practical Jokes | Classic Fun 17 and Taxing 6, Oh No! Crazy 11 and Wild 10 and 12, Holiday 1993 Blizzard 3 and Holiday 1994 Hail 6. |

Practical Jokes uses the official levels from the Lemmings Forums thread
[Joke levels in the oficial saga](https://www.lemmingsforums.net/index.php?topic=7727.0).
Taxing 6, Compression Method 1, comes directly after its set-up, Fun 17.
The route does not include levels from releases that the app does not
install: PSP, NES and the Genesis Present set. It also does not include
the fan level Post-Modernism. Mobile starter routes resolve only official
release packs.

Holiday Fun follows release order. Its 40 puzzles cover each game's first
rank and vary in difficulty. Each preset needs every level in its route.
Starting a preset creates a resumable run with a fixed level order.

## Holiday Lemmings 2024

From 1 December to 6 January, Playlists shows Holiday Lemmings 2024 after any
saved runs and before the other presets. The pack comes from the
[Lemmings Forums release thread](https://www.lemmingsforums.net/index.php?topic=6954.0).
The app does not bundle it. If the pack is not installed, the card shows
**Download** and opens the thread. Import the pack and the community styles it
uses. The card then opens the 50-level route. Outside the season the route
stays with the other presets when the pack is installed.

The route identifies the pack by its `info.nxmi` title and author. If the
authors change either line, the pack gets a new ID and the route needs an
update. Two Daytime levels share one level ID. The importer gives each of them
its path identity instead.

## Creator Spotlight

In Ultimate Lemmings, select the star in **Play** or open
**Collections → Creator Spotlight**. Choose a creator and a level. Each level shows its original pack. The newest issue
appears first, and earlier issues stay available. Install the matching source
packs to play their levels.

| Month | Creator | Levels | Original packs |
| --- | --- | ---: | --- |
| December 2026 | [namida](https://www.lemmingsforums.net/index.php?topic=1922.0) | 13 | Lemmings Plus DOS Project, Mild, Wimpy, Medi and Danger |
| January 2027 | [mobius](https://www.lemmingsforums.net/index.php?topic=4045.0) | 10 | mobius1 and mobius05 |

Add one dated issue per month to the shared spotlight catalogue. Select
at least ten verified levels from a creator with a substantial body of
published work. Keep earlier issues and their level references intact.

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

# Downloaded soundtrack source audit

Snapshot: 25 September 2026. Counts exclude the `By Track` symlink view. Package notes are evidence from the downloaded releases; historical and completeness claims below are attributed to those notes, not independent listening verification.

## Files and provenance

The folder contains **304 VGZ, 22 files named VGM, 32 OGG, 73 MOD, 12 WAV, 51 MP3 and 360 M4A files**. Converted counterparts are not additional compositions. There are **495 directly playable files**. The current [track catalogue](MusicTrackCatalogue.md) now groups all 495 files into 210 identities. Identity counts depend on classification and are not a verified count of unique compositions.

The table cites local package notes stored with ignored soundtrack inputs. These files are not in Git.

The conversion report records 359 conversions and 0 failures. See [conversion details](MusicConversion.md) for decoder validation and the finite-loop limitation.

| Source folder | Original formats | M4A counterparts/source | Package provenance |
| --- | --- | ---: | --- |
| All_New_World_of_Lemmings_(IBM_PC_AT) | 9 VGZ | 9 | MrKsoft; v1.10; local package notes |
| CoLD SToRAGE - Lemmings - the original AMIGA game audio | 12 WAV | 0 | No package readme |
| Lemmings (Mega Drive, Genesis) | 25 VGZ | 25 | 2ch-N; v1.06; local package notes |
| Lemmings 2 - The Tribes (Mega Drive, Genesis) | 16 VGZ | 16 | 2ch-N; v1.00; local package notes |
| Lemmings_(Arcade) | 18 VGZ | 18 | Paul999; v1.01; local package notes |
| Lemmings_(Atari_Lynx) | 19 VGZ | 19 | GTheGuardian; v1.00; local package notes |
| Lemmings_(FM_Towns) | 22 VGZ | 22 | GTheGuardian; v1.00; local package notes |
| Lemmings_(NEC_PC-9801) | 21 VGZ | 21 | GTheGuardian; v1.00; local package notes |
| Lemmings_(NES) | 10 VGZ | 10 | Sonic of 8!; v1.00; local package notes |
| Lemmings_(Nintendo_Game_Boy) | 9 VGZ | 9 | The789Guy; v1.00; local package notes |
| Lemmings_(Sharp_X68000) | 22 VGZ | 22 | GTheGuardian; v1.01; local package notes |
| Lemmings_(ZX_Spectrum_128) | 1 VGZ | 1 | Sonic of 8!; v1.00; local package notes |
| Lemmings_2_-_The_Tribes_(IBM_PC_AT) | 19 VGZ | 19 | MrKsoft; v1.00; local package notes |
| Lemmings_2_-_The_Tribes_(Nintendo_Game_Boy) | 15 VGZ | 15 | The789Guy; v1.00; local package notes |
| Lemmings_3D_(PC) | 38 VGZ | 38 | Valley Bell; v1.00; local package notes |
| Lemmings_Series_(IBM_PC_AT) | 31 VGZ | 31 | Valley Bell; v1.10; local package notes |
| Lemmings_Series_(Tandy_1000) | 29 VGZ | 29 | NewRisingSun; v1.02; local package notes |
| Remixes | 32 OGG, 1 MP3 | 24 | No package readme |
| holiday_lemmings_music_mod | 3 MOD | 0 | No package readme |
| lemmings_2_music_mod_tsyu | 14 MOD | 0 | No package readme |
| lemmings_3_music_mod_tsyu | 8 MOD | 0 | No package readme |
| lemmings_demo_music_mod | 20 MOD | 0 | No package readme |
| lemmings_music_mod | 22 MOD | 0 | No package readme |
| oh_no_more_lemmings_music_mod | 6 MOD | 0 | No package readme |

## Findings from package notes and track lists

- **DOS Classic / Oh No! / Xmas:** Valley Bell v1.10 has 31 tracks: 22 Classic entries including the start cue, six Oh No! themes, two new seasonal themes and a demo Can-Can. The Xmas playlist also reuses Forest Green. The notes say Holiday 1994 uses Oh No! music. Demo Can-Can is excluded from the supplied playlists. Version 1.10 reripped Tim 1; this is distinct from VGMPF's warning about its older incomplete recording. Logs came from DOSBox 0.65/0.74, with timing and loop repairs described in the readme.
- **Tandy:** NewRisingSun v1.02 has 29 entries: 21 Classic themes, six Oh No! themes and two seasonal themes. It has no separate start cue or demo Can-Can. The notes report a nonfunctional Tandy demo overlay. Version 1.02 corrected tempo and the Tim 1 loop; do not apply AdLib file numbers to Tandy tracks.
- **Lemmings 2 DOS:** 19 entries include 12 tribe themes, main and ending themes, Let's Go, three medal cues and Tribe Complete. Dullstar logged the music with DOSBox-VGM; MrKsoft trimmed, looped and tagged it. These are OPL2 renditions, not MT-32 recordings.
- **Chronicles / All New World DOS:** nine tracks add Intro to Frontend and seven tribe themes. MrKsoft v1.10 restored loops to match the original HMI files. The notes explicitly preserve long gaps before some loops. Do not label these gaps a converter failure without comparing the source. Track names follow Amiga filenames.
- **Lemmings 3D DOS:** 38 entries include rating jingles, Failed, Success, opening and ending/menu music. Each zone has three variants; the notes describe the third as a substantial rearrangement. Valley Bell used DOSBox 0.74 and a Mirsoft MIDI ordering. The readme flags source percussion bugs, including Egypt 3. This soundtrack is separate from Chronicles.
- **Mega Drive Classic:** 25 entries include 21 stage themes, Sunsoft Special, an ending and two opening variants. The package credits Hirohiko Takayama and declares a complete dump. Its history says Stage Theme 2 came from an older set. These numbered themes must not be assumed to match the Amiga rotation.
- **Mega Drive Lemmings 2:** 16 entries, credited to Matt Furniss. Beach doubles as the ending theme; Stage Clear and Unknown Track are separate entries. The readme declares a complete dump, but does not resolve the unknown track's role.
- **Arcade:** 18 YM2151 logs include four Clear cues. Paul999's notes describe slower, apparently unfinished arrangements and changing pitch in the long Mountain track. Version 1.01 removed unused OKIM6295 data. Treat this as a distinct rendition, not a fidelity replacement for Amiga or DOS.
- **Lynx:** 19 Mikey tracks, including Intro and Menace; logged using MAME 0.272 VGM mod. The file set does not contain all four named Amiga special themes.
- **FM Towns:** 22 RF5C68 tracks, including Intro and four special themes. The notes credit Takashi Ohtani for music programming and report MAME 0.244 logging.
- **PC-98:** 21 YM2203 tracks, logged with Neko Project 21/w VGM mod. The credits include Hideya Nagata. The named set lacks Doggie; that is a difference in this downloaded set, not proof of a missing rip.
- **X68000:** 22 YM2151/OKIM6258 tracks, including Intro and four specials. The credits include Akira Suzuki. Logged using XM6 2.05 VGM mod; v1.01 changed screenshot aspect ratio.
- **NES:** ten N2A03 tracks include Title Screen and an alternate Can-Can. The notes credit Jonathan Dunn for the port. Keep the alternate version distinct.
- **Game Boy Classic:** nine DMG tracks. The notes say none of Brian Johnston's pieces appear and reference a YouTube playlist for ordering. The package credits Tim Wright, Keith Tinman and traditional composers; ordering is not verified gameplay sequencing.
- **Game Boy Lemmings 2:** 15 DMG tracks, credited to Mark Cooksey. Includes story/ending, menu/credits, Level Pane, ten named tribes and two unknown tracks. The author could not identify the last two. Do not assign them to Egyptian or Polar by elimination.
- **Spectrum 128:** one AY-3-8912A track, Tim 1. A one-track package does not establish missing tracks without a platform reference.

## Remixes and existing material

The 12 November 2026 [alternative asset preparation](AlternativeAssets.md#existing-fan-remix-audit)
records the current redistribution assessment. Source presence and successful
conversion do not establish App Store permission. The separate alternative
pack includes selected CC0 Lix music and excludes these existing remix files.

The remix folder now contains 17 Original and six Oh No! MandelSoft OGG tracks, their 23 converted M4A files, a CoLD SToRAGE March of the Greentops M4A, and an Amigamer Medieval Lemmings MP3. These are installed source assets, superseding the earlier candidate-only notes. A lossless output container does not restore information lost in OGG/MP3 sources. Filename identity and catalogue grouping are not an independent authorship or permission audit.

The earlier 73 Amiga modules and 12 CoLD SToRAGE WAV recordings remain. Demo/prototype modules stay distinct from released-game music. The composer album remains a selection, not the complete Amiga score.

## Remaining gaps and validation boundaries

- The 1.9 source prepares 31 Macintosh arrangements from the supplied Classic, Oh No! and Xmas resources. They are a separate selectable bank, outside the DJ catalogue; see [Macintosh fidelity](MacintoshFidelity.md). Atari ST, C64, Game Gear, PC Engine, Windows MIDI/CD, PlayStation, 3DO and CD-i collections are not present as identified source folders. MT-32 music is also absent. These are collection gaps, not counts of missing unique compositions.
- [VengefulChip recovery](VengefulChipRecovery.md) recovered external download links only. No audio from those links has been added or confirmed available.
- The Mac Xmas bank includes a resource named Frosto. Historical Holiday edition ordering and an audible composition comparison remain unverified. Archimedes Oh No!/Lemmings 2 collections remain unavailable here. Archimedes Classic Professor Mariarti is now present as an MP3. DOS seasonal music and Oh No! arrangements are now present, so the old DOS absence claims no longer apply.
- Explicit result cues now exist in the source library. Their presence does not prove that the game routes the correct cue for every engine and state. The old “no failure track” statement applies only to the earlier library.
- Conversion verifies file integrity and decoder compatibility, not original-hardware fidelity, seamless loops, volume matching, beat grids or exact level assignments. The source readmes generally call their ordering approximate.
- Imported assets and a generated catalogue do not establish what shipped in Build 44 or 45. Check a built app's resources before claiming release inclusion. Standalone sequel packaging has separate rules.

## Further additions — 25 September 2026

| Folder | Added files | Evidence and status |
| --- | ---: | --- |
| Archimedes | 21 MP3 | Filename-labelled Archimedes recordings, including Professor Mariarti and four special themes. No package readme is included. This fills the Classic collection gap, not the separate Oh No!/Tribes gaps. |
| Lemmings (MP3) | 29 MP3 | Title Screen tags credit Tomomi Hatakeyama and dumper Dragon Fogel, consistent with the SNES set found earlier. Includes Stage Intro, Stage Clear, Failure, Intermission, Ending, Staff Roll and Trapdoor. The folder name alone does not identify platform or region; no native SPC files or package readme are present. |
| Lemmings-SMS | 22 compressed VGM | Embedded GD3 tags identify Sega Master System and Maxim. Includes Success, Failure, Let's Go! and Oh No!, plus 18 music tracks. All 22 now have verified Apple Lossless M4A counterparts. |

All 50 new MP3 files passed metadata/duration probing. All 22 SMS files passed gzip decompression and VGM/GD3 signature checks. This is not a full decode or listening test.

The SMS files have `.vgm` extensions but gzip payloads. Its readme header says v1.03 while the history includes v2.00 (6 October 2024), described as a 50 Hz rerip with revised credits. Preserve that discrepancy; the header alone cannot establish the downloaded version. The readme declares a complete dump, no FM soundtrack, and no extra prototype music. Embedded notes include level associations, but runtime mapping still needs verification.

The updated conversion report contains 349 verified outputs. All 72 additions are now playable assets and catalogue entries. MP3 recordings do not establish lossless provenance. None of these source checks establishes inclusion in a released build.

## Additional MandelSoft remixes

Nine more OGG sources are installed: `orig_special_music_mandelsoft` contains Beast I, Beast II, Menace and Awesome; `paintball_music_mandelsoft` contains five numbered `lpb_01`–`lpb_05` tracks. All nine now have Apple Lossless M4A counterparts, preserving their lossy-source classification and original OGG files.

The four named remixes join their matching Classic special identities and remain outside ordinary level music. The five Paintball remixes have separate Paintball bonus identities; their original cue names and roles are unverified. They are packaged and indexed, not substituted for Classic or sequel level themes.

All nine passed conversion, complete Apple audio decoding and catalogue/packaging checks. The current catalogue has 495 versions and 210 identities; identity totals also reflect the recent SNES/Archimedes title reconciliation, so they cannot be derived by adding new files to the earlier identity count.

## Runtime reconciliation and decoder validation

The catalogue now offers 495 playable versions across 210 identities. There are 496 files with supported audio extensions because one SNES MP3 is retained only as a source archive. Its M4A replacement is the playable version. The conversion report contains 359 verified outputs, including that repair, with zero failures.

All 81 additions have passed full Core Audio decoding through their selected playback files. The original SNES `13 As Long As You Try Your Best.mp3` raised Core Audio error -39 at the end of decoding. Its ALAC copy passed. The original file remains untouched and excluded from library selection. MP3 provenance remains lossy.

The SNES mappings use explicit collection-specific level titles. Mariarti and the four named special remixes retain special roles; Paintball retains five separate bonus identities. Generic SNES/SMS win/loss cues play once and cannot select endings, credits, intermissions or voice clips. See [the journey rules](SoundtrackJourney.md).


## Lemmix local traditional remixes — 18 November 2026

The requested local Mac build includes six MandelSoft recordings: Can-Can,
Coming Round the Mountain, Dance of the Reed Flutes, Turkish March,
Dance of the Little Swans and London Bridge Is Falling Down.
The [creator permits credited level-pack and replacement-soundtrack use](https://www.lemmingsforums.net/index.php?topic=3921.0).

`prepare_local_remixes.py` verifies each local file against the existing byte count
and SHA-256 record. It copies only the selected recordings, preserves composition
identities and records creator credit in the catalogue and bundled notice.
It runs only through the explicit local-build source option. This does not mark
the earlier public-distribution audit as approved or publish a music pack.

## zophar.net collections — 10 December 2026

Ten MP3 packs from zophar.net fill collection gaps named above and in the
[Lemmings Forums music thread](https://www.lemmingsforums.net/index.php?topic=7592.0).
All 199 music files passed a full FFmpeg decode. Sound-effect files are
excluded: Game Gear 14–15 and Game Boy Color 17–44. All new versions are
`lossy-source`. The catalogue now has 694 versions in 348 identities.

| Folder | Files | Port | Identity rule |
| --- | ---: | --- | --- |
| Lemmings_(Sega_Game_Gear) | 18 | game-gear | Unnamed; port-specific. Failure is a failure cue |
| Lemmings_(PC_Engine_CD) | 22 | pc-engine | Unnamed CD audio; port-specific |
| Lemmings_(Commodore_64) | 22 | c64 | Named; joins classic compositions. 11 SID Stereo renders |
| Lemmings_and_Oh_No_More_Lemmings_(Game_Boy_Color) | 16 | game-boy-color | 13 BGM, 3 jingles; port-specific |
| Lemmings_and_Oh_No_More_Lemmings_(PlayStation) | 15 | playstation | Unnamed; port-specific |
| 3D_Lemmings_(PlayStation) | 23 | playstation | Tracks 02–23 share identities with Saturn |
| 3D_Lemmings_(Sega_Saturn) | 23 | saturn | Tracks 02–23 share identities with PlayStation |
| Lemmings_2_-_The_Tribes_(SNES) | 22 | snes | Named; port-specific tribe themes |
| Lemmings_(PlayStation_2) | 19 | ps2 | Lemmings (2006); shares identities with PSP |
| Lemmings_(PSP) | 19 | psp | Lemmings (2006); shares identities with PS2 |

Unnamed tracks keep port-specific identities. A track number does not identify
a classic composition. Unnamed tracks under 60 seconds are cues. The C64 pack
lists both "Mind the Step" and "Tim 5". "Mind the Step" joins `classic.tim5`;
"Tim 5" stays C64-specific. Listening checks are necessary before unnamed
tracks join classic compositions.

These files are copyrighted soundtrack rips in the ignored source library.
Their presence does not permit public distribution. Timing, rhythm and
alignment data do not cover them yet. Library packs and the timing tests
need a new analysis run.

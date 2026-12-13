# Soundtrack organisation and journey

All 495 playable versions are catalogued under 210 track identities. Browse `Sources/Music/By Track` or [the track catalogue](MusicTrackCatalogue.md).

The hierarchy is **game → role → track → port → source quality → original/remix**. The browsing folders contain relative symlinks to the original asset layout. They do not consume another copy of the audio or invalidate conversion hashes. The original compressed logs and OGG files are linked beside their playable counterparts. Players and converters skip this view to prevent duplicates.

`Resources/Music/catalogue.json` is the tracked catalogue. `Sources/Music/catalogue.json` is its local runtime copy. Each version records its source path, port, source quality, arrangement, identity evidence and available credits. The game never equates tunes by file number or substring alone when a catalogue entry exists.

## Manual DJ shuffle

Audio settings offer Same track (the default) and All tracks on Mac, iOS and TV.
Same track selects another available version of the current composition. All
tracks picks a composition across installed games and seasonal libraries, then
picks a version. It puts the eight most recent All tracks picks behind fresh
choices. Both modes give more weight to community favourites from the
[Lemmings Forums music thread](https://www.lemmingsforums.net/index.php?topic=7592.0).
`SoundtrackFavourites.swift` holds the weights by composition and by version.
A favourite comes up sooner. Every candidate stays in the mix, and a
favourite does not move ahead of fresh choices. Neither mode changes the saved soundtrack, campaign position or turn
owner. Menu/result cues, unverified identities, unavailable files and the current
recording stay outside the candidate set. An unidentified or exclusive recording
continues unchanged when it has no confirmed same-track alternate.

| Platform/input | Shortcut |
| --- | --- |
| Mac or iOS keyboard | J |
| iOS touch | Two-finger swipe within the playfield |
| iOS VoiceOver | DJ shuffle custom action on the playfield |
| Mac/iOS gamepad | L2/LT + L3 |
| DualSense on Mac/iOS/TV | Touchpad click |
| TV gamepad | Create/View + L3 |

The shortcuts appear in Controls help and add no persistent HUD button. The iOS
gesture excludes HUD targets and yields to VoiceOver. Existing multi-touch
cancellation prevents a shuffle swipe from committing a skill assignment. Pinch
and pan retain their existing recognition paths.

Ordinary Mac music fades into the shared DJ player through an equal-power
handoff. Later DJ changes use its existing beat-matched transitions. Both native
sequels share the handoff helper, including paused progression and live volume.
Mute, planning, Ready, result and interruption boundaries cannot start a shuffle.
Retry/new-level routing returns to the saved soundtrack choice.

Controller and accessibility settings now persist locally per player on Mac and
the shared iOS/TV frontend. Profiles seed their choices from the legacy device
baseline. Hot Seat reloads the incoming owner's controls and accessibility.
Other device preferences remain shared. This does not add cloud transfer of
these personal preferences.

## Default DJ journey

Each completed soundtrack download joins the DJ catalogue when the app verifies
and installs it. The current track keeps playing. A single-library download
queues one track for the next level with music on, even after a relaunch. The
DJ prefers a version of the assigned tune, then another playable track from
that library.

The Now Playing notice uses the existing display setting. The app keeps the
saved music source and uses the usual selection on following levels.

- The opening score uses the original arrangements when available. Classic and Oh No! complete their regular theme rotation first. A special level that replaces an opening theme delays the wider rotation until the missing theme has its turn. Lemmings 2 opens each tribe with its own theme. Lemmings 3 plays each theme in that tribe's rotation once.
- After the opening score, each new ordinary level takes one composition from the installed catalogue. The selection alternates among games while they have unplayed choices and leads with port-exclusive themes. A composition with many arrangements takes one slot. Each later pass can use another arrangement. Tribes start at different points in the wider rotation.
- Selection depends on the campaign position and installed catalogue. Retries, direct level selection, saved-level reopening and Hot Seat handovers choose the same version. Attempts and wall-clock time do not advance the journey. Adding or removing versions can change future selections.
- Special themes, seasonal levels, NeoLemmix and Golden Path keep their assigned music routing. Turning off other soundtracks keeps the original arrangement of the assigned tune. An empty or unavailable wider selection falls back to the assigned tune.
- Ordinary gameplay, danger and nuking do not replace a tune. Meeting the rescue target permits one lift to an available version of the same composition. The theme fades out over 0.6 seconds when the attempt finishes. Paused handovers keep pending selections silent until playback resumes. A new selection after silence starts directly, without resuming the outgoing track for a crossfade. Resuming the same selection keeps its playback position.

The existing Amiga composition rotation remains the Classic score policy. Artwork selection does not imply a new platform's historical tune order. Exact native port sequencing remains a separate audit.

## Main learning playlist handover

The main learning playlist (Golden Path) selects music from each lesson's position in the full journey, including fan levels and saved runs that start partway through. It keeps the player's selected music source and style. The outgoing track continues while the next lesson loads, so the library screen does not leave a silence gap. When the next lesson selects the same audio file, playback continues from its current position. Retrying a lesson also keeps that track playing. A different selection starts at the next level and uses an immediate 2.6-second equal-power crossfade.

Golden Path and ordinary Adaptive DJ levels lift the current composition when the rescue target is secured, including levels that require every lemming. Jubilant music takes priority over decorative graphics. The available lifted arrangement starts immediately with a smooth 2.6-second crossfade, without waiting for the opening section or a bar boundary. A legacy Golden Path deck fades into the lifted arrangement without restarting its original recording. Silence and the alternates preference remain respected. Paused output defers the cue until playback resumes. Completion does not repeat an already fired cue. A player can still advance to another Golden Path lesson during an opening section; the next lesson's selection starts immediately and crossfades from the outgoing track.

## Preserve special music

Special-level themes retain separate identities. Beast I cannot become Beast II, and neither enters the ordinary rotation. Seasonal and prototype/demo material remain separate from released ordinary music. Menus, start cues, medals, milestones, endings, bonus remixes and unknown tracks have their own roles.

Reaching the rescue target selects from the current composition only. The lift
prefers a documented remix, then a composer recording. An original version can
move to either. A composer recording can move only to a remix. An existing remix
keeps playing. Port or file format alone does not establish a musical lift.
Selection remains deterministic for the score cycle.
With alternates disabled or no eligible version installed, the current theme
continues. Completing the win does not repeat the transition. A win reached
while gameplay is paused resumes the selected music on the result; the
completed simulation stays paused, and player mute still applies. Generic
victory, medal, ending and finale assets require explicit event routing and cannot
replace active level music. A completed loss keeps its current track in funeral
mood, subject to the shared post-nuke tempo recovery.

## Source fidelity and uncertain identities

Quality describes provenance: native module, chip render, composer recording or lossy source. Converting OGG/MP3 to a lossless container does not improve its source fidelity. These labels are not a subjective ranking of musical quality.

GD3 tags and the included package notes establish most named port matches. The composer album uses the established Tim aliases. MandelSoft explicitly documents DOS ordering and identifies several numbered tracks in [the release discussion](https://www.lemmingsforums.net/index.php?topic=3921.0). Its `orig_12` is Doggie; treating its filenames like the VGM package numbering would swap tunes. Oh No's Amiga/DOS numbering differs for tracks 4–6; [the numbering discussion](https://www.lemmingsforums.net/index.php?topic=4534.0) records the correspondence.

Nine identities remain excluded from automatic journeys: six numbered Oh No MandelSoft remixes, two unknown Game Boy Lemmings 2 tracks and one unknown Mega Drive Lemmings 2 track. The remix numbers need listening verification before linking them to the Amiga composition IDs. They remain browsable and playable assets. March of the Greentops stays a standalone bonus remix until its constituent themes are verified.

Mega Drive's numbered Classic stage themes retain their own identities. Lemmings 2 Game Boy and Mega Drive tribe pieces also retain port-specific identities: matching tribe labels and differing composer credits are insufficient evidence that they are the same composition. They are organised and packaged but are not silently substituted for the Amiga tribe tune.

## Regenerate and validate

```sh
python3 Tools/MusicCatalogue/build.py --links
zsh Scripts/run-music-catalogue-tests.sh
zsh Scripts/run-adaptive-dj-director-tests.sh
zsh Scripts/run-adaptive-dj-playback-tests.sh Sources/Music
```

The generator checks conflicting roles and rebuilds only links to known assets. The tests check complete asset coverage, link targets, numbering exceptions, source fidelity, deterministic selection, unavailable files, protected cues, sequel journeys and suspended playback.

Full-game packaging copies the catalogue after WAV-to-M4A encoding and rewrites those catalogue paths. Standalone Lemmings 2 and Lemmings 3 builds now copy their own catalogue entries and all available versions for that game. Browsing links and archive originals are not needed inside the app bundle.

The shared DJ uses the per-version timing audit for stable beat estimates and
whole-bar fades. Packaging includes timing entries and playback-file hashes for
each game. Regenerate timing after changing audio assets. [Music timing](MusicTiming.md)

When several versions qualify, the DJ prefers one with a matching passage. The
incoming deck enters at the same phrase. Both decks move towards the incoming
version's native tempo during the overlap. If the DJ cannot find a matching
passage, the source version continues. The fallback between different songs
uses their available beat grids or a timed fade. [Passage scan](../Tools/MusicTiming/README.md#match-passages-across-versions)

Validation on 25 September 2026: catalogue and packaging checks passed for all 495 versions. Director checks and real audio playback checks passed, including both sequel journeys, retries and paused crossfades. The full desktop app passed Swift type-checking; existing unrelated deprecation/unused-result warnings remain. No release app was rebuilt or installed.

## Recorded playback profiles

`Resources/Music/recording-playback.json` now covers 422 recorded versions.
FFmpeg's `ebur128` measurements supply a constant gain trim towards -20 LUFS,
with a -6 dBTP measured peak ceiling and a maximum boost of 6 dB. Quiet, dynamic
tracks can remain below the target. Verified VGM measurements cover the first
traversal, excluding the renderer's repeated pass and fade. Other recordings
use the complete file. The player does not compress the recording
or rewrite its samples. Runtime playback verifies the file hash before applying
the trim or loop metadata.

Of those profiles, 296 have verified VGM source loops. The conversion report pins
the original and rendered file hashes. The source header supplies exact total
and loop sample counts at 44.1 kHz. Playback plays the intro once, then repeats
only the verified loop region. The renderer's extra repeated pass and final
fade stay outside that region. Beat timing follows the source position across
loop boundaries.

Another 96 recordings have no verified source-loop metadata, and 30 VGM sources
declare no loop. Those recordings retain complete-file playback. This preserves
the source evidence without inventing loop boundaries. Audible joins, perceived
loudness across all versions, artistic rankings and original-hardware listening
remain unverified. No visual controls were added.

Regenerate profiles with `python3 Tools/MusicCatalogue/recording_profiles.py`.
`Scripts/run-music-playback-tests.sh` checks the schema, gain bounds, exact loop
segments, asset hashes, provenance and packaging, with native signal checks
through the muted offscreen runner. Packaging and optional-library tooling
carry game-specific profiles and update hashes for encoded playback copies.
Full and slim all-game metadata cover all 422 recordings; L2 has 51 profiles
and L3 has nine.

Existing immutable optional-library downloads may lack the new profiles. An
updated full bundle, or the slim download stripped from it, can supply metadata
when the installed playback file hash matches. Slim packaging validates the full
profiles against their source metadata and the pinned published-library hashes.
Other older packages need rebuilt metadata in a new library revision.
Mismatched files keep their ordinary playback, without an unverified trim or
loop.

The four MandelSoft special remixes participate only in their matching special-theme journeys. Five numbered Paintball remixes are catalogued and packaged as separate bonus material, with no inferred Classic level or result assignment.

## New port and remix playback

The 21 Archimedes recordings, 29 SNES recordings, 22 Master System renders and nine additional MandelSoft remixes are now catalogued. SNES level labels have collection-specific composition mappings. For example, its **Smile if You Love Lemmings** file is Lemming 3, while that title in the Archimedes/SMS collections identifies Tim 2. Its **Keep Your Hair** file is Tim 7, while the Archimedes/SMS title identifies Lemming 3. The SNES collection's titles, timings and dumper credits match [the published source set](https://www.zophar.net/music/nintendo-snes-spc/lemmings). Region and hardware fidelity remain unverified.

Professor Mariarti stays a special identity. Its named level can select the recording without requiring an Amiga module, including when alternate soundtracks are disabled. The four MandelSoft special remixes belong only to their matching special themes. Five Paintball remixes remain separate bonus identities with their numbered names preserved.

SNES and SMS win/loss cues retain their game-and-port identities in the
catalogue. Ordinary quota transitions use the looping same-tune lift above,
so a short result jingle cannot end the music during an active run. Staff Roll,
Intermission, Trapdoor and the SMS voice clips remain outside ordinary music
selection. Explicit one-shot cue playback does not restart a recording when it
ends, although a source render can contain repetitions within the file.

All 81 newly selected audio files passed complete Apple audio decoding. One SNES MP3, `13 As Long As You Try Your Best`, raised an end-of-file error in Core Audio. Its verified M4A replacement preserves the decoded samples and lossy provenance. The MP3 is archived through `sourcePath`, and both library scanners exclude it from playback. This does not recover any missing source audio.

Catalogue coverage, new title-collision and cue tests, all three journey playback tests, retries, paused crossfades and the recording-only special passed. The existing first-cycle, seasonal and sequel policies remain in effect.

## Music update 1.6

The main bundle carries 54 essential versions. Another 441 versions are split into 18 optional libraries. Downloaded versions join the same journeys. See [Music update 1.6](MusicUpdate1.6.md) for pause rhythms, vinyl stops, packaging and validation limits.

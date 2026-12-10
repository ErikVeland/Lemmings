# Ultimate Lemmings 2.0.6 for Macintosh

Build: 90
Release base: v2.0.4

This holiday feature and optimisation release introduces Apple TV Top Shelf
previews, main menu soundtrack rotation, tester Cloud save passwords, and
rendering optimisations for playfield minimaps and mobile HUD controls.

## Apple TV Top Shelf

Apple TV displays animated artwork and scenery directly on the tvOS Top Shelf
when Ultimate Lemmings is focused on the home screen. A clean still frame
appears instantly before the video scenery is ready.

## Menu music rotation

The main menu now rotates its title music on each launch between the classic
Amiga intro, the original Macintosh Lemming 1 theme, and title themes from
other ports (such as Arcade and NES). A new Menu Music toggle is available
in Audio settings for players who prefer a quiet menu.

## Cloud save password

Cloud saves now support an optional sync password for beta testers and multi-device
setups. This ensures shared vaults remain private across test devices.

## Audio and tracker playback

Tracker module music no longer crackles at startup. Initial audio buffer delivery
fades in smoothly on launch across all supported platforms.

## Rendering and gameplay optimisations

Minimap rendering and mobile HUD status slots now cache intermediate raster
states and reduce redundant passes during fast gameplay.

## Status text and Macintosh exits

The death counter skull preserves full-size gameplay status text across all
bitmap fonts. On Macintosh graphics, lemmings jump into the centre of the drawn
exit doorway.

## Skill panel pointer

The pointer displays the Amiga cross over skill panel buttons in every
pointer style, while retaining system arrows over menu and settings controls.

## Earlier 2.0 updates

- **2.0:** Original Macintosh 1-bit artwork with matching monochrome gameplay panel.
  Saved journey resumes paused. Optional ghost solutions and bitmap language fonts.
- **2.0.2:** Coloured Hot Seat retry ghosts. Clearer button groupings.
- **2.0.3:** Full-width language selection buttons in Settings.
- **2.0.4:** Fingerprinted worldwide leaderboards. Refined journey progression. Faster simulation.
- **2.0.5:** Zero-pause level results and background saves. Refined Chronicles Mole steel behaviour.

## Compatibility and known limits

- **macOS:** Universal build for Apple silicon and Intel, macOS 12.3 or later.
- **iOS & tvOS:** Native UIKit/Metal builds for iPhone, iPad and Apple TV.
- Classic and The Tribes retain their Complete classifications. Chronicles and
  NeoLemmix remain Beta.

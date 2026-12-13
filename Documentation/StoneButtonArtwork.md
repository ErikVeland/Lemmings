# Stone button artwork

Shared colour stone sockets use the original Macintosh **Lemmings** background
rock, `Charset2` frame 95 in `MacArtwork/lemmings`. This is the colour counterpart
of the background rock already used by the original monochrome buttons.
Its fine grain has no boulders, brick outlines or slab edges.

Every source pixel draws at one logical pixel. Button width, height and bevel
do not change the texture scale. Larger buttons continue the authored 320 × 108
background tile at the same scale. All sizes expose the same texture from the
top-left of the well, so resizing cannot zoom or replace the visible grain.

The cached bitmap keeps the source colours and grain at 35% opacity over the
existing socket colours. This keeps the surface quiet behind lettering and
preserves caller opacity for disabled controls. The renderer does not generate
grain, reconstruct terrain, enlarge pixels or add texture resource files.
Existing packaging already includes this frame on all platforms and in
standalone sequels.

Selected controls retain the green face, reversed bevel and moss underline.
On Apple TV, a rear contour and visible sidewalls give the stone a shallow
volume. Focus raises the face within the socket and adds a pale rim and green
phosphor reflection. Disabled buttons stay unlit. Passive TV panels use a
recessed frame. The original one-bit Macintosh presentation retains its own
rock and monochrome states.

## Lix fallback backgrounds

Ultimate Lemmix must not use pale blue button backgrounds. The shared Lix
background generator uses the stone socket's dark green face and olive bevel.
Selected buttons use moss green. Pressed buttons use a darker face.
Disabled buttons retain their reduced opacity. This covers mobile buttons and
fallback HUD rock tiles, plus both native and shared Lix drawing adapters.
Lix symbol colours, bitmap lettering and input rectangles stay intact.

## Gameplay controls

`GamePlayButtonArt` gives skills, rate, pause, nuke, speed and transport controls
distinct faces. General UI buttons keep the quiet surface described above.
Mac, iPhone, iPad and TV use the same gameplay face identities.

The exposed rock in Macintosh `Charset2` frame 107 supplies the palette and
grain direction. Short diagonal runs cross angular stone facets and broken
fissures. The texture grows on resize at one texture pixel per logical
pixel and preserves the existing crop. Each control identity gives its face
a distinct grain pattern.

Light comes from the top right. The highlights follow the control contour,
including the right edge of each raised cell at a join. A pressed socket
reverses the bevel. A dark halo around the icons and text separates them from
the grain. The bounded cache keeps the rendered faces in memory.

Original game sprites retain their own artwork. Pause and end-run symbols omit
their old Amiga rock background over the new faces. Pause uses the same pale
ink as Play for contrast. Native Lemmings 2 and 3 panels retain their authored
faces; their added controls and shared compact HUDs use the new gameplay faces.
The existing monochrome presentation retains its original artwork and states.

## Verification

Run `Scripts/run-stone-button-art-tests.sh`. It renders offscreen with muted
audio through the standard UI test runner. The audit compares native and shared
socket pixels at two bevel sizes, checks original rock, monochrome, clipping
and the former repeated-stamp regression, verifies identical grain pixels across
four width/height changes and bounds texture contrast, and captures menu and HUD
states with their input rectangles. Captures go to `.build/stone-button-art/renders`.
`fixed-rock-grain.png` compares 44-, 128-, 320- and 656-point buttons at the
same height.

Gameplay checks verify eighteen distinct faces, fixed grain on resize, the
Macintosh palette, diagonal grain and the top-right bevel. They also compare
native and shared renders in selected and monochrome states.
`gameplay-mac-rock.png` shows the faces and original Macintosh skill sprites.

The HUD fixtures cover Classic, Lemmings 2 and Lemmings 3 with shared snapshot
data. They verify artwork and target geometry, rather than native sequel panel
assets, engine progression or physical touch and remote event delivery.
Compile both frontends with `Scripts/check-apple-ui-sdk.sh ios` and
`Scripts/check-apple-ui-sdk.sh tvos`. These checks do not launch a Simulator.

On this host, extracting native `NSImage` symbol pixels aborts during macOS
application registration. The headless audit therefore checks their shared
source colours and the native socket adapter's bitmap output. Native `NSImage`
symbol drawing remains an in-app check.

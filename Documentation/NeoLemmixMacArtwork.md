# NeoLemmix HR and Macintosh artwork

## NeoLemmix HR

In the 3.4 branch, enable **Settings → Artwork → NeoLemmix HR** to use the
level's own 2× sprites and terrain. This option is off by default. It overrides
the other artwork choices only in NeoLemmix levels. Turn it off to restore
your previous artwork. On Mac, the graphics shortcut cycles through standard,
HR and Macintosh artwork when all three are available.

The game looks for a PNG with the same name in the resolved style's
`lemmings-hr` or `terrain-hr` directory. The file must have twice the width
and height of the standard PNG. Sprite sheets use the same frame order and
foot positions at twice the scale. If a file is missing or invalid, the
game uses the standard sprite or tile. The game installs no extra styles
when you enable HR. Gadgets retain their standard artwork.

The standard level supplies the collision masks. Digging and building update
the display at the same level coordinates in both modes.

## Macintosh artwork

On Mac, turn off **NeoLemmix HR** in **Settings → Artwork**. Choose
**Macintosh** under **Classic artwork**.
This setting also applies to NeoLemmix levels. The game uses native 2×
Macintosh artwork where the source graphic matches. For other graphics, it
recreates the detail at 2× from the original colours and shapes. Changing
artwork during play preserves the simulation and rewind history. Other
artwork settings use the level's NeoLemmix graphics.

The substitution covers the original Dirt, Fire, Marble, Pillar and Crystal
styles, and the Oh No Brick, Rock, Snow and Bubble styles. Each source graphic
must match the original decoded DOS pixels before the corresponding Mac graphic
can be used. Matching accounts for transparent border cropping, the original
VGA palette expansion and NeoLemmix's dark-yellow flame colour. Combined exit
and flame graphics are compared as a single animation. Each animation frame
retains its NeoLemmix position in the sequence.

Missing Mac pieces, changed graphics, custom styles and unmatched gadgets use
measured Macintosh colour-boundary rules. Organic terrain and objects,
architecture, mechanical objects and liquids receive different treatments. The rules
work within the source's logical opacity and keep its colours and placement.
Each recreated 2× cell keeps the source cell's alpha, including partial alpha.
The renderer recreates object animation frames separately, so adjacent frames
cannot affect one another's detail.
Uncertain patterns retain a clean 2× source block. The same rules apply to
player-supplied styles when the player adds them. Matching native Mac art never
guesses from a piece name or silhouette alone. A level can mix native Mac and
recreated art. Source artwork keeps its logical level size; Macintosh mode adds
a separate 2× display plane.

The renderer carries 2× display pixels separately through placement, cropping,
rotation, flipping, terrain groups and resizing. It also retains detailed
backgrounds, foregrounds and each object animation frame. The original
NeoLemmix image still determines solidity, steel, one-way masks and trigger
geometry. Digging, construction and rewind update the display from the live
simulation. If a native Mac silhouette leaves a whole solid logical cell
transparent, the original pixel fills that cell so walkable terrain stays
visible.

The renderer checks the dimensions, frame count and decoded pixels of each
default sheet before it selects Mac artwork. Common actions use original
Mac frames when the resources and palette match. Athletes exchange hair
and suit colours. The Floater holds the umbrella open before it starts to sway.
The Stoner shares the Bomber's initial poses and uses a green and grey burst.
If the level has no statue artwork, Mac mode shades each surviving stone cell.

Jumper, Shimmier, Slider, Swimmer, Glider, Disarmer, Platformer, Stacker,
Laserer and Fencer have their own 2× poses. These include the reach before
a shimmy and the turn before a slide. The skill bar and cursor use the same
poses. The Cloner copies the current action and reverses direction.

The new poses can change the visible outline within a frame. They keep the
original foot anchor, direction and timing. Other unmatched actions and
custom sheets use the existing 2× renderer, which retains the source outline.
Stone sockets and control glyphs also use 2× display pixels in Macintosh mode.

## Validation

`zsh Scripts/run-neolemmix-sprite-tests.sh` uses the local NeoLemmix styles
when available. It checks both directions and two palettes for 121 poses.
It also checks custom sheets, the statue and removed terrain cells. Native
frame checks need the local Mac artwork export and the Classic DOS files.

`zsh Scripts/run-neolemmix-mac-artwork-tests.sh --all-redux` compares the bundled
Redux levels' original pixels, collision masks and simulation configurations.
It also checks all eight terrain transform combinations, native-resolution
pixels, digging and restored simulation frames. The script expects a prepared
local app at `.build/local/Ultimate Lemmings.app`, or `LEMMINGS_TEST_APP`.

`zsh Scripts/run-neolemmix-recreated-artwork-tests.sh --all-bundled` checks
recreated terrain, objects, backgrounds, partial alpha and repeated renders.
It tests a terrain and object fixture for each of the 26 bundled styles. It
compares the bundled levels' source pixels, masks and simulation settings, and
reports levels whose styles the player must supply. It saves comparison images
under `.build/neolemmix-recreated-artwork/previews`.

`zsh Scripts/run-playfield-draw-tests.sh` captures the actual views offscreen,
with audio muted. It checks Mac and original artwork switching, native detail,
extra-skill and trait fallbacks, cursor-icon cache refresh and Classic controls.
The previews are in `.build/neolemmix-panel-regression`.

These changes affect NeoLemmix presentation. Classic and the sequels use their
own artwork paths. The checks run offscreen and muted.

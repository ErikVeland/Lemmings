# Vision Pro dioramas

Ultimate Lemmix Vision and Ultimate Lemmings Vision open the shared mobile
Home and game interface. The game window can display the live attempt as a
diorama or a flat playfield. A table in mixed immersion can display the same
attempt. The Workshop remains available from its own window.

The [approved woodland textile reference](VisualDirection.md) sets the
visual target for diorama artwork, characters and animation. The rendering
notes below describe the current implementation.

## Ultimate Lemmix Vision

The 3.4 Store profile contains the same approved catalogue as Ultimate Lemmix
on iPhone and iPad. The Workshop adds its own puzzles. It uses the gold-wool
puppet and the score *Meadow Sunrise* by Minim and mobius. Players can add
compatible campaigns, sprites and music through the same Game Data menu.
[Lix licence and credits](AlternativeAssets.md)

Build with `Apps/UltimateLemmixVision/build.sh`. To use an existing verified
mobile resource profile, set `LEMMIX_VISION_MOBILE_RESOURCES` to its directory.
Otherwise, the wrapper prepares a profile from `LEMMIX_VISION_ASSETS`. The
default source is `.build/approved-alternative-resources`. Use the same
approved pixel font input as the iPhone and iPad build.

### Restore owned assets

1. In Ultimate Lemmix AR, open **Settings**, then **Game Data**.
2. Choose **Download game assets** and confirm that you own the original game.
3. Keep the app open while it downloads and verifies the same conversion pack
   used on iPhone and iPad. iOS background download behaviour does not apply
   to visionOS.
4. In **Play**, open a restored campaign. The same session can move onto a table.

If you already have a prepared asset folder, select **Restore original assets**
instead and choose it in Files.

The installer retains the existing Vision import directory. It keeps the
previous active import if validation fails. The Workshop reads installed
assets and still opens bookmarked game folders.

## Play on Vision Pro

1. Open **Play** in the game window.
2. Choose a level.
3. Select a skill.
4. Look at a figure and pinch to assign the skill.
5. Select **Place on Table** to move the live attempt onto a detected table.

Tabletop supports the starter and Workshop puzzles, plus compatible imports.
We have not verified every level on a physical Vision Pro.

Use the minimap to choose another section. Spatial Options also offers section
and position controls. If figures overlap, choose the target in the paused
picker. Lemmings 2 has Fan, Aim and Machine tools. Lemmings 3 prompts for a
direction when the selected tool needs one.

Use the game window for hints, settings, Hot Seat handovers and results.
Ready still requires the incoming player. Closing the table pauses the current
attempt. Select **Flat playfield** in the pause menu to use the bitmap view.

The shared controller saves the current run with its player and session.
Resume from Home to reopen the saved attempt at its Ready screen. The
Workshop keeps its separate **Resume Saved Run** action for older Workshop
and imported-folder attempts.

## Local preservation target

1. Open `Apps/UltimateLemmingsVision/UltimateLemmingsVision.xcodeproj` in Xcode.
2. Select the UltimateLemmingsVision scheme.
3. Select a visionOS destination.
4. Run the app.
5. Open **Game Data** to import supported player-owned files.

Open **Workshop** to use the authored spatial puzzles. The local target keeps
its separate app identity and save container.

## Spatial Mac HUD

The spatial HUD uses the same bitmap stone faces, bevels, skill art and
typography as the flat HUD. Its bitmap face and input targets turn together
to face the player. A 4 mm bevelled stone backing fits inside the bitmap
outline.

The stone backing uses the existing Strata colour texture. Its brightness supplies
the height for a shallow normal map. A roughness map gives a few bright grains
quartz-like reflections. Both maps come from `Tools/DioramaArt/derive_surface_maps.py`.
The tabletop backing responds to the room-steered key light. The stand backing
uses the authored scene light. The bitmap face keeps its authored colours.

In mixed immersion, the HUD stays centred in the lower part of the player's
view. The table anchor holds the diorama. In the standalone volume, the
HUD sits below the level and faces the player.

Import Ultimate Lemmings resources that include `MacArtwork/lemmings` to
use the original Macintosh glyphs and skill icons. Other imports use their
available skill art. The HUD fits each caption to its cell. Long captions
wrap without ellipses.

Look at a skill and pinch to arm it. Then look at a lemming and pinch to
assign it. The system highlights the lemming under the player's gaze.
The paused picker marks the chosen target when figures overlap. A successful
assignment shows a brief light.

The visible Mac cells define the native button targets. The first eight skills
have number shortcuts. Space controls play and pause. The level map selects a
section. Options contain the placement and sequel controls.

Offscreen RealityKit checks cover 40 skill and speed layouts. They render
Classic, Lemmings 2, Lemmings 3 and a NeoLemmix fixture with their input targets.
Face-on renders match the flat HUD pixel for pixel under different lighting,
including two close eye positions and selected, running and Undo states.
The visionOS device and simulator builds include both HUD texture maps.
Room lighting, gaze and direct touch still need headset testing.

## Graphics and fidelity

### Engine-driven motion

The stand and table use one motion system. Each figure's target sits at the
current native foot point. During play, interpolate its model between adjacent
samples for up to one tick at the selected speed. A warp, skipped tick or terrain
contact uses the current position and pose. Pause and step show the committed
sample. Retry, rewind and section changes clear the short terrain effects.

At 1×, the time between native ticks is about 59 ms for Classic and NeoLemmix,
57 ms for Lemmings 2 and 43 ms for Lemmings 3. At 5× this gives about 9 to
12 ms between ticks. The stationary grounded accent adds up to 0.18 cells of
torso lift and 0.20 cells of depth sway. The airborne accent adds up to 0.41
cells of lift and 0.58 cells of depth sway. The torso can squash by 26% or
stretch by 22%.
Tool holds use their authored grips. The input target sits at the native
foot point throughout the motion.

The hatch eases past its final angle before it settles. A live cut can throw
clay. A new step can kick up small chips when its surface appears.
The renderer reads the trap phase, gate and button state from the native run
where the adapter exports them. Sequel skills share pose families until they
have their own artwork. Reduce Motion keeps the action and the object state
visible and removes the extra squash, sway, exit jump and particles.

[Animation plan and acceptance checks](VisionDioramaProductionPlan.md#engine-driven-cartoon-motion)

### Blocker turns

Blockers plant their boots and hold their palms toward both sides of the
route. A palm lifts when the engine turns an approaching lemming on that
side. Simultaneous turns can lift both palms. A Blocker who carries a
Chronicles tool keeps it in hand.

The redirected lemming starts its recoil at the native turn point. A walker
braces its boots and settles quickly. An airborne lemming gets more arm
sweep, lift and depth. Reduce Motion keeps the stance and the turn. Pause,
rewind and checkpoint restore use the turn recorded for the displayed tick.

### Moving machines and creatures

Tribes draws the cannon, catapult and swinging chains from the native run.
Aim and Machine show the existing rail and chain input rectangles on the
set. A catapult seat follows the rider through release. Wheels and carriage
move along the rails. The barrel and arm recoil at the native launch frame.

Chronicles uses distinct models for the Mole, Buzzard, Fatale and Potato.
The engine supplies each creature's position, facing and activity. The Buzzard
gets a wider wing beat. Grounded creatures keep their motion close to the foot
point. The Mole points its paws along the native dig direction.

Arrows, spears, stones, rockets and mortar shots use the native contact points.
Chronicles fireballs, charges and blasts follow the engine's position and
lifetime. Pause, step and restore use the current pose. Reduce Motion lowers
recoil and wing sweep and preserves the input marks, fuse state and contact cues.

### Tribes skill poses

The Thrower and Spearer draw back, release and recover from the engine's pose
frames. The Runner keeps its repeated preparation steps. The Archer draws a
wooden bow and carries the native aim sector through the release. The Roper
winds up with a brass hook. The props attach to the animated gloves. They leave
the gloves at the native release, then use the live projectile state.

The live cord follows the engine's stored points. Its hook sits at the native
tip, and a successful cast becomes solid terrain on the anchor tick. Restore
rebuilds the live cord and held equipment from the replay. Reduce Motion keeps
the contact poses and softens the torso reaction.

The Bazooka braces at the shoulder. The Mortar crouches over a low tube.
Recoil starts when the engine launches the shot. The rocket and shell follow
their native flight. The Laser Blaster grows its beam by native segments. The
Flame Thrower aims its plume along the active terrain mask. The beam and plume
can extend into an adjacent section.

The Filler tips a jug. The Sand Pourer lifts a sack, and the Glue Pourer holds
a squeeze bottle. Each outlet follows the start of the native stream. The
loose grains follow native positions until they settle or leave the level.
A blocked outlet stays dry. Reduce Motion keeps the live effects visible and
steadies their shape.

### NeoLemmix Laserer

The Laserer holds a short tool and plants its boots. The nozzle and the beam
share the start of the native diagonal. The beam stops at the recorded contact
and can continue through the edge of a section. A section shows the marker when
its visible area contains the contact.

A cut throws small clay chips. Steel and one-way terrain show a flat marker
and keep their cells. The final blocked hit stays visible on its engine tick,
even when the lemming returns to walking on that tick. A clone holds its tool
until it makes its own pass. Reduce Motion keeps the beam width steady.

### NeoLemmix utility gadgets

Brass signs show the direction of force fields and the next output of each
splitter. Short arrows show the committed routes. If two lemmings use one
splitter on the same tick, each route has its own arrow.

Wind arrows rise inside the native updraft area. A soft landing pad compresses
on contact. A splat pad has a stiff plate. Both effects use the native landing
point. A water entry that cancels the landing takes precedence.

Permanent skill gates react when the traits change. Neutral lemmings wear a
linen coat until the engine restores their normal status. A pickup keeps its
base after collection. Repeatable and one-shot vanes use the native gadget
frame. A spent one-shot vane stays folded.

Reduce Motion keeps the signs, contact marks and gadget states readable.
Pause and step show the committed state, and replay restores recent contacts.

### Tribes dances

Each of the twelve tribes has a lead dance and a follower dance. The imported
sprite banks set their periods. The Classic tribe has a 14-tick lead and a
70-tick follower dance. Circus raises both hands and Highland uses quick heel steps.
The engine sets who dances, who leads and when a lemming returns to walking.

Followers glance toward the Attractor that covers them in the current engine
state. The puppet keeps one boot planted and lifts the free boot by up to
0.85 level cells. A ledge trims the step to the available support. Reduce
Motion plants both boots and keeps smaller arm gestures.

### Tribes flight

The Magic Carpet spreads beneath the boots during its sixteen-tick setup.
The Ballooner inflates for eight ticks. It rises on the release tick and loses
the balloon when the engine reports contact. Superlem winds up, flies and
lands with a cape. The Jet Pack has two exhaust plumes. Icarus Wings sweep in
depth, and the Hang Glider and Parachuter have distinct canopies and grips.

In flight, the torso and fabric move farther. Icarus adds up to 0.76 radians
of wing sweep each way. Preparation keeps the feet close to the ground. The
engine still controls lift, direction, obstacles and landing. Reduce Motion
keeps the flight equipment and pitch while it lowers sway, wing sweep and
the pulse of the exhaust.

### Tribes Fan

The Fan marks its native pointer position. The housing compresses when the
player holds the Fan. The rotor starts to turn with the first pressure step
after eight ticks. Its speed follows the pressure. Wind curls in depth toward
the skills and chains that receive force. The chain shows that force at its
mount.

The Parachuter and Surfer show horizontal force. The Magic Carpet and Hang
Glider show vertical force. The other four skills can show both axes. Wind
acts on the tunic and yarn in the air. Grounded poses receive 26% of that load.
The selection target sits at the native foot point.

The wind can continue into the next section when the Fan is outside the view.
Release clears the wind and pause releases the pointer. Rewind and restore
rebuild the pressure and wind for the displayed tick. Reduce Motion shows
steady force marks and holds the rotor still.

### Floaters and umbrellas

Classic, the Classic tribe, Chronicles and NeoLemmix use the same canopy rig.
Each uses its own cloth colours. The canopy opens during the first four native
ticks. In Classic and the Classic tribe, the opening briefly pulls the puppet
up. NeoLemmix also accounts for an updraft. Chronicles uses its steady descent
and consumes an umbrella charge at native contact.

The handle follows the glove. The canopy stretches and banks above the puppet,
and live overhangs trim its spread and height. The airborne torso can rise by
up to 1.25 level cells. On contact, both boots plant and the torso compresses
by up to 0.22 cells. The canopy folds during that tick. With a remaining
Chronicles charge, the folded hand prop returns on the next tick.

The table and stand use the same pose. Pause, step and restore show the
recorded canopy state. Reduce Motion keeps the opening and fold, with the
boots planted at contact. Water entry clears the canopy when the native
action changes. At the NeoLemmix receiver, the canopy resumes at the native
frame.

### Step-ups, jumps and the NeoLemmix Glider

Classic and NeoLemmix use a short step pose for low ledges. The leading boot
fits the live ledge cell. The rear boot lifts when the approach is too far
below the hip. The lemming still follows the native rise.

The Tribes Hopper crouches for three ticks between hops. The Diver uses the
native wind-up, then reaches ahead and trails its boots. The Jumper in Tribes,
Chronicles and NeoLemmix changes pose as it rises, crests and falls. A Tribes
tumble rolls in clear air and steadies near the floor.

The NeoLemmix Glider opens on the native transition. The sail unfolds over
its first eight frames and keeps its grip bar between the gloves. Its pitch
follows the glide and updraft motion. Reduce Motion keeps the planted boots,
grips and deployment with a smaller tuck and a steady tumble pose.

### Tribes pole vault and Magno Boots

The Pole Vaulter carries the visible shaft along the native path. The grip
sits on a path point. The shaft can bow up to 1.59 level cells in depth.
The planted tip holds its position while the puppet stretches and swings.
A blocked tip stops at the native obstruction. The puppet shrugs when the
engine ends that approach. The pole retires on release and the recovery pose
follows the native tumble.

Magno Boots use the native contact cell and eight pose orientations. The
puppet and selection volume face away from the current surface. One boot
stays planted during a step. Levels with Magno Boots open with 12 cells of
space below the lowest terrain for the ceiling route. The stage holds that
clearance through play. The attachments retire when the engine drops contact.
Reduce Motion keeps the contact pose and flattens the shaft's depth bend.

### Wall and ceiling traversal

Classic and NeoLemmix climbers use the exposed wall and ledge. Tribes adds
rock climbing, hanging and transfers from the ceiling. The Tribes and
NeoLemmix Sliders fit the wall on their native side. Chronicles places the
Sucker and the shimmy hook on the wall and ceiling faces it probes.

Wall climbing uses up to 0.16 cells of depth sway. Ceiling traversal can
swing by up to 0.68 cells each way. An airborne reach adds up to 0.79 cells
of lift to the torso. The puppet keeps a glove, a sole or its equipment at
the active contact. The stage leaves room below ledges when a level offers
a ceiling skill. Reduce Motion keeps the grip and the committed pose.

### Tribes skis, skates and rolling

The Skier wears two runners. Their soles sample the live terrain. The
airborne pose tucks the knees and tips the runners with the native velocity.
Grounded ski sway stays within 0.20 level cells. The airborne sway can
reach 1.23 cells in either direction.

The Skater alternates its planted blade, then holds its coast. Ordinary
boots flail and recover on the same ice. Recovery retains the native holds
at frames four and nine. The ice finish stops at the native trigger bounds
and follows the current terrain. Steel keeps its material.

The Roller curls through the native spin loop. Its grounded outline fits
the live surface. A slow wall contact turns the actor. A hard wall contact
uses the stun pose. Landing uses the speed from the contact tick. Reduce
Motion holds the tuck and contact pose with less sway and squash.

### Chronicles tools

Chronicles draws each tool on the playfield and in the lemming's hand. The
world model follows the pickup's native position. Collection and drop transfer
the tool on the committed tick. A charge or fireball takes over at release.
A carried umbrella opens when the engine enters the floating state. The
swimming aid, Sucker and Shimmy equipment follow their native states.

The spade follows all eight native work directions. Bricks follow the seven
legal directions. Upward placement uses a sixteen-tick cycle. Other work
uses eight ticks. A committed edit places or clears terrain on the same tick
as the contact pose. The pose survives the last charge. A steel strike keeps
the material and the tool charge and uses a shorter recoil.

### Fuses, bursts and petrification

Classic and Tribes use their native fuse countdowns. NeoLemmix uses fuse digits
when a nuke arms its lemmings. The digits follow the head and face the player.
The grounded brace keeps the boots on the terrain. An airborne brace tucks
the knees higher and gives the torso more room to tilt.

The burst starts on the native release tick, even when the terrain has no
cells to cut. The timed Bomber's figure disappears when the burst starts.
The Tribes Blast Bomber stays visible and tumbles with the native impulse.
A separate timed fuse stays visible through the brace and rebound.
Ranged Tribes hits and Chronicles bombs and grenades use the same clay puff
at the impact or fuse position.

The NeoLemmix Stoner straightens before the short stone puff. The live terrain
mask sets the shape and finish of the stone. Later cuts remove the affected
cells. Pause, step and restore show the current phase. Reduce Motion uses a
compact puff and fades it in place.

### Water and fire

The waterline and fire bed use native hazard bounds. Classic uses its trigger
rectangles. Tribes and NeoLemmix use their hazard regions. Chronicles reads
water cells in the active section so a cut or rewind can expose or cover a
pool. The water is translucent to keep the lemming visible in the pool.
Ripples and flame tips follow the engine clock. Pause, step and Reduce Motion
hold a stable sample.

The engines keep short records of water entry, shore exits, swimming distress
and fire contact where those actions apply. Splashes use the native waterline.
The figure recoils at its committed position. A long fall throws more water.
When a swimming aid expires, a smaller disturbance marks the change. Tribes
can show a fire contact after its engine has already removed the figure.

The Tribes kayak opens, carries the lemming through the paddle strokes and
packs at the shore on native frames. The surfboard follows the Fan and clears
when the rider leaves it. Both use the waterline for their deck and wake. The
short contact history lets a paused or restored scene show the correct phase.
Reduce Motion holds the contact mark in place and removes the extra recoil,
wake and spray.

### Teleporters and portals

NeoLemmix senders and receivers have different shapes with matching inlays.
The sender charges until the transfer frame. The receiver opens when its own
animation starts. The lemming stays hidden until the engine releases it and
resumes its action. The renderer also shows the waiting state of a busy pair.

NeoLemmix portals and Tribes gates draw their riders at the current endpoint.
The model contracts before transfer and can rebound up to 1.55 level cells
on arrival. NeoLemmix portals change endpoint on native frame four. Tribes
transfers after 27 ticks and releases after 18 more. The spatial skill target
returns when visible transit ends. Reduce Motion keeps the upright rider and
shows the current endpoint and gate state with a steady mark.

The engines record the capture, transfer and release points. Recent marks
reappear after skipped renders, rewind or checkpoint replay. A transfer can
change the active endpoint to one outside the current section. The new
section shows the device and rider when the player opens it.

### Traps, buttons and exit gates

Classic and Chronicles use a press for triggered traps. Tribes shows its timed
jaws opening, holding, closing and reopening. The danger mark appears in the
lethal hold. Chronicles holds the press through each native frame delay. A brief
accent marks the point of impact, including when the actor vanishes that tick.

In NeoLemmix, a fired one-shot trap latches and raises a flag. A disarmed trap
shows a bypass pin as soon as the Disarmer starts work. The wrench follows the
native work counter. A following lemming can cross while the Disarmer works.

The button cap drops on contact. The last button swings the gate far enough
to admit the first lemming on that tick. A limited exit shows a cross beside
the arch when it accepts the last lemming. The doorway stays clear for actors
already inside. Reduce Motion uses steady poses and marks for each state.
[Apple motion guidance for visionOS](https://developer.apple.com/design/human-interface-guidelines/motion)

Current saves preserve the committed states and recent contacts. An older raw
checkpoint without contact history can omit the last brief effect. If an
older save records a disabled one-frame one-shot trap without the history of
a completed disarm, the rig shows the spent pose. The trap stays inactive.

### Tribes trampolines, launchers and valves

The trampoline flexes at the native contact point. The rider's pose uses the
recorded impulse. Centre hits give the torso a stronger stretch than edge
hits. Trampolines at the same position share a visible pad and keep separate
engine cycles.

A launcher rack has a moving piston for each trigger strip. The contacted
strip recoils on the launch tick. The piston stays retracted while a spring
launcher resets. A valve turns through nine native work frames. Its linked
launcher changes on the switch tick, even in another section. The handle and
glove use the same lever angle. Reduce Motion holds the lever at its current
stop and keeps the launch state visible.

### Terrain and puppets

The engine supplies the game-plane terrain, actor positions, poses and skill
eligibility. The mesh converter builds terrain with varying depth, front
relief, and a 2D silhouette that follows the occupied cells. Terrain edits
replace the affected chunks. Rewind applies the restored terrain and actors.

Each engine supplies a terrain contact for a worker's cut, placement or steel
strike. The record names the worker and the action frame. It also carries a
changed cell or the steel probe point. The figure holds the contact pose on
that tick, including a final stroke that ends in walking or falling. The model
and selection target use the current engine foot point as their anchor.

A placed brick appears in the live mesh as the worker releases it. Soil
chips start at edited cells. Steel has a short recoil and a small spark.
Fast play can recover a recent chip from the contact history. Reduce Motion
keeps the committed pose. Replay checks use the game state and ignore the
contact history and projectile render IDs.

Builder, Platformer, Stacker and Planter carry a brick, block or seed up to
the native placement frame. The Tribes Platformer places on frame 10, then
on frame 28 of each repeat. The Basher, Miner, Fencer, Scooper, Club Basher
and Twister use different tools and grips. Each tool aims at the recorded
cell within its reach. The Basher's handle can extend while the head keeps
its shape. The Stomper lifts both boots before the cut. Reduce Motion lowers
that hop and removes the extra twist.

The Dirt kit uses tileable clay and moss colour and normal maps, with varied
depth and embedded stones. Short grass and hanging roots grow from the terrain
mesh. New cuts expose roots on the walls. The puppet has a cloth face, separate
locks of yarn, an indigo tunic and brown boots. The woodland illustrations
guide the colours and props. The eight-frame Macintosh walk sets the timing of
the passing step, kick, plant and rebound. The fall and skill poses use their
own timing. RealityKit blends poses between engine ticks.
A planted boot holds its place as the other boot swings forward. Each boot
samples the current terrain. It can step onto a rise or lose support at a cut.
The knees bend to reach the boots. A landing compresses the puppet in
proportion to its fall speed.

The section's lowest authored terrain sets the height of its slate plinth.
Clay supports behind the play plane connect higher shelves to the plinth.
Dirt uses olive moss, rust-coloured clay and bands of ochre.

The puppet has white eyes with black pupils. The pupils grow as it approaches
a long drop and fill the eyes during a frightening fall. The brows rise as
the puppet braces and its knees tuck under it. After a safe landing, the
shoulders drop and the arms open before it settles back into the walk.

Nearby lemmings can share a glance when they have a clear view of each other.
The face looks down at work and smiles after a landing or on exit. Each
actor's ID sets its blink and glance timing. Reduce Motion suppresses
secondary body reactions, blinks and glances.

The Digger faces forward. It scoops with both hands and tosses clay left and
right on alternate cut beats, as in the Macintosh frames. Clods arc beyond
the shaft toward the nearest ledge. The miner holds the pick with both hands.
The builder releases its block on the Classic placement frame. The basher
uses a mallet. The floater opens an amber canopy.

The tunic hem and stitches deform together. Springs carry motion from steps,
turns, falls and landings into the fabric. The shoulders stay pinned. The first
16 visible figures and the selected figure use deforming tunics. The crest,
fringe and nape have separate springs that react to steps, turns and landings.
Reduce Motion disables the cloth response, hair springs and landing rebound.
Pause and frame stepping show the current engine pose. The hatch has planks,
brass fittings and twisted ropes. At the exit, the lemming turns inward,
crouches and jumps through a recessed sandstone doorway. A lantern lights
the inside of the doorway. The simulation sets the rescue time.

The material textures are in `Apps/UltimateLemmingsVision/Sources/Materials`.
`Tools/DioramaArt/prepare_textures.py` crops a four-swatch source sheet and
produces the repeatable colour and tangent-space normal maps. The colour
grade changes the dye colours of all eight swatches and preserves the surface
detail from the source normal maps. Use
`--set puppet` for the face cotton, olive yarn, boot leather and trouser
cotton sheet. The script uses ImageMagick and NumPy.

The other Classic sets retain their own surface treatments. Custom styles can
use their supplied terrain image. The spatial renderer draws selected
landmarks and uses simplified art for special gadgets, machines and creatures.
Short sounds play from the relevant game locations.

### Room light and table shadows

On the table, the diorama uses ARKit room data for visual effects only. The
engine, replays and saves never read room data.

- The key light turns toward the brightest light in the room and takes on
  its colour. `DioramaRoomLighting` reads a small mip of the environment
  probe once each second. In an evenly lit room, the authored light stays.
  The light stays at least 30 degrees above the table, so shadows fall
  near the plinth.
- A surface with `OcclusionMaterial(receivesDynamicLighting: true)` catches
  key-light shadows on the real table. When a table plane is found under
  the diorama, the surface fills that plane and stops at the table edge.
  Otherwise it covers only the plinth area.
- The plinth receives shadows, and its grounding shadow fades near real
  objects.

The room data needs world-sensing permission. If the player declines, or the
device has no light estimation or plane detection, the authored light and the
plinth-sized catcher stay. The stand view does not use room data. This is a
deliberate visionOS exception. Headset acceptance is open.

## Verification

Run the automated Mac checks offscreen with game audio muted.

```sh
python3 Tools/UITestRunner/run.py swift test --filter '(Diorama|dioramaUsesNativeExitAndHatchTimingsAcrossEngines)'
```

The focused tests exercise head-on terrain coverage, live edits, boot contact,
motion limits, playback speed, exit duration, and checkpoint restore. They
also check the supported NeoLemmix lock and button states.
A local smoke check opened
one real level in each of Classic, Lemmings 2, Lemmings 3 and NeoLemmix and
compared its terrain projection with the engine. The unsigned device and
simulator builds compile. A windowless RealityKit run checked 2,450 actor
anchors against the engine and rescued all eight lemmings in Dig Down
after a rewind. A separate 5× check used the latest pose after skipped ticks.

The Tribes and Chronicles native replay suites pass. A windowless render of
both rail machines and a Chronicles fireball checked 1,267 moving positions.
It also checked a rail input rectangle, the catapult seat at release, and
the tick when the fireball removed its target. A separate opening trace
checked the first eight ticks of all 120 Tribes and 90 Chronicles maps for
stable controls and distinct moving object IDs.

The action coverage test checks all 150 current entries from the four engine
enums. Every active entry has a gait or a pose family. A windowless Tribes run
checked four releases, 173 native positions and 60 glove attachments. Its
flight run checked seven rigs, 324 native positions and 265 equipment samples.
It covered carpet and Superlem take-off, glider landing, parachute landing and
balloon contact. The focused tests also check rewind and checkpoint replay.

The Tribes Fan audit replayed 30 installed winning routes. It checked 5,516
force samples across eight skills and chains. The offscreen run checked 1,268
pointer positions, 2,232 wind marks and 778 actor anchors. It covered both layouts,
section crossings, release, 5× playback, rewind, restore and Reduce Motion.

The Chronicles tool render checked 113 native positions and 12 contact poses.
The native runtime suite also passed its installed-level and replay checks.
Focused tests cover all eight spade directions, seven brick directions, steel
rejection, pickup and drop, and the last charge after checkpoint restore.

The offscreen charge check compared 281 spatial anchors with the four engines.
It checked the table and stand, seven rewind and restore sequences, and skipped
ticks at 5×. Focused tests also check the separate Tribes fuse, older NeoLemmix
checkpoints and the Tribes save hash format.

The offscreen jump check compared 651 actor anchors, 22 planted leading boots
and 39 Glider grip positions. It checked both layouts, Reduce Motion, six
timeline restores and skipped draws at 5×. The Tribes route audit checked
66,048 jump, hop, dive and tumble samples on 89 levels. It ran all 120 recorded
routes and 70 carry-over variants.

The offscreen canopy check compared 1,282 native anchors, 916 glove attachments
and 132 planted soles. It covered both layouts, eight timeline restores,
Reduce Motion and skipped draws at 5×. It also checked an overhang, water entry
and a landing during the opening in each layout. The focused tests passed the
NeoLemmix teleporter return and the older checkpoint hash check. The native
engine and replay suites passed. Headset play remains open.

The offscreen Blocker check compared 956 actor anchors with native samples.
It checked 922 palm poses, 952 planted soles and 30 samples on the turn tick.
Five runs covered rewind, restore, skipped ticks at 5× and Reduce Motion.
The Chronicles Blocker held its spade while the free palm stayed open.

The offscreen NeoLemmix utility check covered 13 effects. It checked 1,445
model samples, 328 contact anchors and 234 route arrows. It checked the wind
on both sides of a section edge and the neutral coat on both layouts.
Four runs covered rewind, restore, 5× playback and Reduce Motion.
The Introduction Pack check opened 11 Objects and Functions levels and two
Basic Training levels. It checked pickup and updraft placement. Seven Objects
and Functions levels need styles absent from the installed folder.

Windowless checks compared 124 hazard positions with the four native sessions.
The playfield held its hazard boundaries while surfaces moved. Pause, seek and
Reduce Motion gave stable samples. The Chronicles cut revealed water on the
committed tick, and checkpoint restore covered the pool again.

The contact and watercraft run checked 121 native positions in 250 frames.
It included a 60-cell Classic fall, a skipped render at 5×, a rewind across
the splash, both Tribes watercraft and a fire contact after actor removal.
The four native simulation suites passed. The Tribes suite used synthetic
levels for this run.

The terrain stroke run checked 182 actor targets and 11 contact marks across
258 frames. It covered a Workshop bridge, adjacent builders, a final dig
before a fall, a steel strike and vertical Chronicles bricks. At 5×, recent
marks reappeared after a skipped render. The Tribes suite also replayed all
120 recorded campaign solutions with the installed data. The Mac recovery
check rebuilt a NeoLemmix contact from an older save without scoring it as
an assisted run.

The warp run checked 116 actor samples, 198 device anchors and 14 warp cues
in 266 frames. It included a close portal pair, a keyed NeoLemmix pair, a
one-frame transfer across sections and a Tribes receiver outside its trigger.
The checks also covered rewind, checkpoint replay, skipped renders at 5×,
and the upright Reduce Motion pose at both ends.

The gadget run checked 457 actor anchors, 364 poses and 75 contact samples
in 338 frames. It covered the one-frame Classic strike, the reopening Tribes
jaws, the Chronicles frame hold, and the NeoLemmix bypass and spent states.
It also checked the last button, the gate's first admission, the final rescue,
rewind, restore, a skipped render at 5× and Reduce Motion. The four native
suites and cross-build recovery passed with the shared engine changes.

The Tribes mechanism pass checked 95 devices across 20 installed maps. The
winning routes recorded 646 trampoline contacts and 392 launcher contacts
inside their native trigger strips. These routes do not use the valve. The
offscreen fixture checked both turn directions and a linked launcher in a
different section. It checked 487 actor anchors, 430 device anchors, 81
contact marks and 19 grip samples. It also covered the launcher cooldown,
overlapping pads, rewind, restore, Reduce Motion and skipped renders at 5×.

The Tribes vault and boot audit covered 12 maps that offer these skills. It
checked 144 distinct poses reached by the recorded winning routes. Those
routes reached seven of the eight Magno orientations. The offscreen fixtures
checked all eight in both travel directions. They compared 588 actor anchors,
117 pole tips, 115 handholds and 427 boot attachments. They also checked
blocked and successful vaults, a shaft outside its actor's section, the
inverted selection shape, contact loss, restore and 5× playback.

The wall and ceiling audit replayed all 33 Tribes campaign routes that
offer Climber, Rock Climber, Shimmier or Slider. The recorded runs tested
12,510 exposed contacts. Offscreen fixtures across the four engines checked
721 actor anchors, 518 grips, 265 soles, 148 tool positions and 317 input
targets. They checked a ceiling-to-rock transfer, contact loss, rewind,
restore and 5× playback. The widest glove gap was 0.32 level cells. The
puppet's head cleared the ceiling in the sampled overhead poses.

The ski, skate and roller audit replayed nine Tribes levels with these skills
or ice. Four winning routes exercised the new motion. The audit checked
311,608 terrain contacts and 96 airborne ticks. The offscreen fixtures
checked the ski jump, skate coast, slip recovery, roller drop, rebound and
stun. They checked 352 native anchors, 349 planted feet or runners and 67
grounded rolls. The widest ground clearance of a rolled pose was 0.04 level
cells. Restore, rewind, 5× playback and Reduce Motion retained the contact.

The construction and cutting audit replayed 108 winning Tribes routes that
offer these skills. The routes produced 5,519 native contacts. Offscreen
fixtures checked 861 actor anchors, 68 tool-tip positions and 44 material
releases. The Club Basher had the widest tool-tip gap at 0.36 level cells.
The fixtures checked both layouts, rewind, restore, 5× and Reduce Motion.

The Tribes tool effects passed all 120 campaign replays and 70 carry-over
routes. Offscreen checks compared 409 outlets, 167 beam and plume spans and
9,016 live grain samples with native positions. The widest outlet gap was
0.40 level cells. The checks covered two layouts, a blocked spout, a beam
across sections, rewind, restore, skipped renders at 5× and Reduce Motion.

The dance audit checked 27 Tribes routes that offer Attractor. Four routes
used the skill and produced 118,382 follower samples. Every sample resolved
to a live Attractor. Offscreen checks covered all twelve tribes and both
layouts. They checked 6,770 actor anchors and 7,865 planted boots, including
25 dancers in the recorded Outdoor 04 route. They also checked interrupted
dances, a ledge, rewind, restore, 5× playback and Reduce Motion.

Verify seated placement, scale, timing, crowded selection, VoiceOver,
Dwell Control, 3D audio and frame rate on a Vision Pro. The whole-catalogue
visual conversion and save or sync across devices require separate checks.

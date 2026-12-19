# Handcrafted Vision Pro dioramas

Use the [approved woodland textile Lemmix](VisualDirection.md) to review
character shapes, materials, motion, environments and promotional art. Start
with this image for new work on either product. Compare gameplay views with
the reference at seated distance and in close-up.

## Classic first

Complete Classic on the mixed-reality table and the stand before resuming
NeoLemmix, Lemmings 2 or Lemmings 3 work. Start with **The Clay Cut** and
**Across the Gap**, then carry the same standard through the Classic
catalogue.

| Review | Evidence for Classic acceptance |
| --- | --- |
| Art and animation | Review every Classic material family and gameplay prop at seated distance from the front and both sides. Recognise every skill by its action. Give airborne motion more bounce and keep grounded steps tight. Check planted boots, tool grips, cut faces and contact shadows. |
| Native play | Compare identical inputs against the Classic engine from hatch to exit. Match positions, action frames, inventory, terrain edits, hazard contacts and rescue counts. Include crowded targeting, thin passages, steel, simultaneous cuts and a bridge across a section edge. |
| Playback and saves | Check 1× and fast-forward, pause, single steps and rewind. Reopen an isolated save during play and after a cut. Check the same pose, terrain and next action after restore. |
| Catalogue | List the Workshop and every advertised Classic level, style and gadget. Verify a winning replay and a visual check for every bundled level. Use representative levels for each supported Classic import format. |
| Vision Pro | Verify placement, scale, gaze and pinch, the crowded picker, section navigation and the stand fallback. Review Reduce Motion, VoiceOver and Dwell Control. Run the performance check below on the lowest supported headset. |

Record offscreen results and physical headset results for this milestone. Use
the headset review to approve the Classic art and interaction before expanding
to the other engines. [Detailed acceptance checks](#acceptance-checks)

## Feasibility

We can get close to the mockup where it matters in play. Small cloth puppets
can march from a brass hatch, open a shaft through moss and clay, and emerge by
a lantern-lit exit. They can look as if they have weight while moving on the
Macintosh sprites' timing. The exact room, sunlight and framing in the mockup
belong to a controlled shot. The tabletop scene has to hold up in ordinary
rooms, from a seated view and when a player leans in.

The craft techniques have shipped in games. Sumo used artist-built procedural
tools for most of the geometry in *Sackboy* and designed costumes and animation
around the play view. *Moss* shows how clear action and a glance can give a
small figure personality in a headset. Moonhood sculpted and scanned clay for
*The Midnight Walk*, including its PS VR2 version. These precedents support the
art approach. The work specific to Lemmings is making that craft survive live
cuts, crowded targeting and four engines.
[Sumo design director interview](https://www.unrealengine.com/developer-interviews/sackboy-a-big-adventure-remains-cute-as-a-button-in-next-gen?lang=en-US),
[Polyarc animation director](https://blog.playstation.com/2018/04/09/the-magic-of-animation-in-moss-how-polyarc-brought-quill-to-life/),
[Moonhood creative director](https://blog.playstation.com/?p=396255),
[PS VR2 release](https://store.playstation.com/en-us/concept/10009390/)

### Where the prototype falls short

- **The surface work has started.** The puppet has texture maps, shaped locks,
  planted boots, expressions and a tunic that springs with the body's motion.
  In the saved offscreen Mac captures, the puppet reads as a toy. Much of the
  turf still repeats at one scale, and sharp cut faces and weak contact shadows
  make the surrounding terrain read as blocks. These captures use a staged Mac
  camera and lights. They leave the headset appearance open.
  [Puppet and terrain pipeline](VisionDioramas.md#graphics-and-fidelity)
- **The engines supply the poses and contacts.** The scene draws terrain
  chunks and samples native actor positions and frames. The snapshot also
  carries live traps, locks, machines, creatures and NeoLemmix utility
  gadgets. The scene classifies terrain by style number and pixel colour.
  [Snapshot](../Sources/LemmingsMobileCore/MobileDioramaSnapshot.swift),
  [Terrain and props](../Apps/UltimateLemmingsVision/Sources/DioramaScene.swift)
- **Tests cover representative scenes.** The Vision notes record unsigned
  builds, offscreen Mac checks for each engine, and replay checks for imported
  campaigns. Catalogue coverage, physical placement, stereo readability,
  crowded selection and sustained headset performance remain open.
  [Current verification](VisionDioramas.md#verification)

### Renderer decision

Keep RealityKit for the first production slice. It already hosts the mixed
tabletop and movable stand. Sculpt and animate in Blender or the artist's usual
3D tools. Import a small rig and material sample through USD and Reality
Composer Pro. Check joints, weight maps, animation and texture colour before
authoring the full rig. Use Shader Graph for materials. Test `LowLevelMesh`
for terrain updates if chunk replacement proves costly. Keep native input and
the existing game sessions in the loop during these trials.
[Current target](../Apps/UltimateLemmingsVision/project.yml),
[Apple's skinned character sample](https://developer.apple.com/documentation/visionos/bot-anist),
[Reality Composer Pro materials](https://developer.apple.com/videos/play/wwdc2023/10202/),
[Interactive geometry](https://developer.apple.com/documentation/realitykit/generating-interactive-geometry-with-realitykit)

The current target declares visionOS 2. Make the first slice work with standard
physically based materials, baked material detail, simple scene lighting and
rigged secondary motion. Treat visionOS 26 mesh instancing for rigid details
and visionOS 27 cloth, baked lightmaps and soft shadows as optional experiments.
Test features behind availability checks. Consider a Compositor Services and
Metal spike only for a measured blocker after profiling comparable content.
That path supports mixed immersion, with the app responsible for stereo depth,
frame timing and passthrough composition.
[RealityKit 26](https://developer.apple.com/videos/play/wwdc2025/287/),
[RealityKit 27](https://developer.apple.com/videos/play/wwdc2026/279/),
[Metal passthrough](https://developer.apple.com/videos/play/wwdc2024/10092/)

## Art and feel

| Element | Production direction | Check at normal play distance |
| --- | --- | --- |
| Macintosh lemming | Sculpt a side-on silhouette around the swept green crest, short blue tunic and deliberate boot stride. Use the eight-frame Macintosh walk to place the contact, passing, kick and rebound poses. Give the face clear direction and save small expressions for moments when players can see them. | A moving line reads as Lemmings at a glance. The crest, hands and boots stay distinct from the tunic and the route. The gait reads in silhouette. |
| Character animation | Key anticipation, contact and recovery for each common action. Lock feet to the native terrain at contacts and fit grips to tools. Give the miner a two-handed arc, the digger a vertical crouch and the basher a sideways strike. Show the builder place a block, then let the shoulders and hem settle. | Players can distinguish skills without a label. The strike, terrain edit, block placement and sound agree with the engine's action tick. |
| Wool and denim | Model a few heavy yarn locks. Bake weave, compression and fibre sheen into the material. Tie the collar and shoulders to the rig. Give the crest, fringe and coat hem a short, damped response to turns, falls and steps. Reserve close fibre and seam detail for the inspected figure. | A boot plant has weight. Hair follows a turn, and the coat compresses and settles on landing. A crowd still has calm, legible silhouettes. |
| Sculpted terrain | Build an art kit from sculpted or selectively scanned clay, moss, grit and roots. Use broad relief and strata, broken moss edges, believable grain scale and varied roughness. Keep a distinct surface for fresh cuts and a readable material for built steps and steel. | The shaft exposes fresh clay. Moss stays on the old surface. A thin bridge, diggable wall or safe ledge remains obvious after a cut and from the permitted angles. |
| Hatch, exit and light | Author rough timber, brass and rope for the hatch. Give the exit a stone arch and warm lantern. Establish a broad side light, a soft fill and compact contact shadows under soles, props and the base. Fit the miniature to a real table and keep stable contrast across rooms. | The hatch, crossing and exit read at a glance. The base feels seated on the table. Sun, warm lamps and dimmer rooms preserve both the route and the wool colours. |
| Sound and input | Give stone, soil, metal and cloth distinct, restrained sounds where they interact. Keep existing skill and transport controls, clear eligibility states, and the paused target picker for overlapping figures. | A pinch selects the intended lemming. A clean click and a visible response mark a committed action. Reduced-motion play keeps the useful cues. |

Give the acting the game's earnest tone. A lemming can brace at a drop, tuck
its legs in the fall and resume its brisk walk after a safe landing. Keep the
expressions secondary to the player's view of the action. For the art handoff,
make a source-to-rig pose sheet, a turntable, a material swatch board and matched
views of a whole level section and a close-up. Store the editable meshes, rig,
textures, export settings and usage records in the canonical repository. Use
original or cleared art for distribution and keep player imports local.
[Macintosh-based gait](../Sources/LemmingsDiorama/DioramaPuppetPhysics.swift),
[Pixar animation principles](https://www.cs.utexas.edu/~fussell/courses/cs384g-fall2013/projects/animator/lasseter.pdf),
[Narrative direction](NarrativeDirection.md), [UI principles](UIPrinciples.md),
[Asset policy](AlternativeAssets.md#source-and-licence-scope)

## Full engine and level fidelity

Use real depth, rear and side surfaces, parallax and dynamic shading around the
native two-dimensional playfield. Each engine still owns coordinates, collision,
turns, skill eligibility and inventory, hazards, timing and results. A player
can lean around the set. Skills and paths still resolve on the native playfield.
Sample the puppet's pose using the engine action and frame. Smooth motion
between ticks, and put edit and sound cues on the tick the engine commits them.
Pause and frame-step sample the requested tick. Rewind and restore reconstruct
the same significant visual state and clear or rebuild transient effects from
engine events. Save the native checkpoint and its identity.
[Current session and checkpoint flow](../Apps/UltimateLemmingsVision/Sources/DioramaPlay.swift)

Extend the existing snapshot at the shared session boundary. Give actors and
gadgets stable IDs, typed state, visibility, and tick-stamped events. Export
visual placement, trigger bounds and selection bounds as separate data. Carry
the native solid, steel and directional masks where the engine models them, as
well as authored visual layers and observed terrain edits. Carry dirty regions
when available. Use the engine's existing art and object metadata for semantic
labels, so reflected pieces, steel and one-way walls retain their meaning.
[Classic](../Sources/LemmingsMobileCore/ClassicMobileSession.swift#L361),
[Tribes](../Sources/LemmingsMobileCore/SequelMobileSessions.swift#L221),
[Chronicles](../Sources/LemmingsMobileCore/SequelMobileSessions.swift#L868),
[NeoLemmix](../Sources/LemmingsMobileCore/SequelMobileSessions.swift#L1353)

Generate the visible terrain shell from that data. Keep the exact occupied
cells in a straight-on projection of the gameplay surface. Sculpt relief into
depth and use material variation within the silhouette. Clip new decoration
to the current terrain, and keep a clear gap around actors, entrances and
hazards. Key decoration to absolute level coordinates. When a cut or build
crosses a seam, update neighbouring chunks from the same terrain revision.
Keep the simulation running across the full map as the viewport moves. Add an
overview and section navigation for levels wider or taller than the tabletop
view. Give players a repeatable front view for narrow or hidden routes.
[Current mesher](../Sources/LemmingsDiorama/DioramaTerrain.swift),
[Current section layout](../Apps/UltimateLemmingsVision/Sources/DioramaSection.swift)

Author kits by material family and prop function. Let each style map source
pieces to the kits, with optional art overrides for standout levels. A supported
custom style with no bespoke kit can use its resolved artwork, geometric relief
and readable, stateful props. It earns playable status by preserving every
required cue and interaction. For advertised bundled levels, freeze the level,
engine and style manifest and verify one winning replay per level. For imports,
surface missing styles or unsupported rules at the library gate. Count a level
toward coverage only when it passes the corresponding content and play checks.
[Bundled and imported scope](ContentUniverseRoadmap.md#bundled-and-imported-scope),
[Vision import gate](../Apps/UltimateLemmingsVision/Sources/DioramaLibrary.swift#L60)

## Engine-driven cartoon motion

The long-term goal is a readable, playful 3D performance for every visible
actor, tool and gadget. Use the same motion on the mixed-reality table and the
stand. Keep the table, camera, terrain and input targets stable. Size motion
against the native level cells so it scales with the set.

| Beat | Frame and space budget |
| --- | --- |
| Walk, run and fall | Blend between consecutive recorded samples over at most one engine tick at the current game speed. Vary the silhouette within that span. Plant grounded boots against the current terrain. |
| Step-up and jump | Fit the leading boot to the live ledge during an ascent. Use the native wind-up and vertical motion for a jump, hop, dive or tumble. |
| Floater and umbrella | Open over the first four native ticks. Use the signed engine displacement for the opening tug. Limit the mesh with live headroom and fold at native contact. |
| Clone and infection | Start the cue at the recorded contact. Keep the clone's inherited frame and separate selection target. Give a walking zombie low steps and a distinct silhouette. |
| Turn, take-off and landing | Let the torso, hair and clothing follow through. Drive landing recoil from a grounded contact. Drive Blocker recoil from the native reversal. Keep planted boots and the selection anchor in place. |
| Dig, build and strike | Keep the edited cells exact. Start debris or a placement accent on a committed terrain change. Use the native action frame for tools and hold the contact pose at the edit. |
| Countdown, blast and stone | Show the native fuse digits. Start the burst at the native release point. Use the live terrain cells for the Stoner's shape. |
| Hatch, hazard and rescue | Use the native hatch opening or release schedule. Let a puppet crouch and spring into the doorway in depth. Fit the entire passage to the engine's exit duration. Keep water, fire and idle prop motion within their own models. |
| Teleport, pause, step and restore | Use the current sample for a warp, skipped tick or paused frame. Clear transient render effects when stepping backwards, reopening or switching sections. Rebuild landmark poses and recent native cues from the displayed tick. |

The shared airborne accent adds up to 0.41 cells of lift and 0.58 cells of
depth. The stationary grounded accent adds up to 0.18 cells of lift and 0.20
cells of depth. Those values apply to the puppet's body. For a skill with
terrain contact, the skill pose sets the limits. The Stomper lifts a boot
1.02 cells during the wind-up and drops it on the cut frame.

The Bomber keeps separate poses for a planted brace and an airborne tuck.
The table and stand draw the same burst from the native release tick. Check
the Classic and Classic tribe lead-ins, the Blast Bomber's rebound, and
NeoLemmix stone placement. Include an airborne release with no terrain cut.
Restore the burst at the same age. Step back to recover the last live pose.

Check three- and six-cell step-ups, a repeated Hopper bounce, a Diver wall
contact and a Chronicles jump. Follow the NeoLemmix Jumper into the Glider
state. Check the grip bar, the updraft and the wrap from native frame 17 to 9.
Restore during the glide and repeat with Reduce Motion.

Check all four umbrella variants. Keep the handle in the glove through the
tug and the fold. Classic repeats frames 8 to 15. NeoLemmix repeats frames 9 to
17. The Classic tribe and Chronicles continue their drift as native age advances.
Check the Chronicles charge count at contact. Check the hand prop on the next tick.
Check a short fall, an overhang and an interrupted opening in both layouts.

Check the Blocker turn in each engine. Compare a grounded turn, an airborne
turn and simultaneous turns from both sides. Check the native turn point,
the boot contacts and the selected target after a rewind. A force field uses
its own turn and leaves the Blocker pose at rest.

For NeoLemmix utility gadgets, show the next splitter direction and each
committed output. Keep wind inside the native area. Test pad contact with
water, overlapping pads and airborne traits. Compare the two native vane
cycles. Check the pickup before and after collection and the coat before and
after a neutralizer. Rewind across each state change in both layouts.

Check a clone during a walk, fall and live tool stroke. Include two clones on
one tick and a queued clone that meets a zombie. Show each infection in engine
order. Keep a trapped or hidden actor's native visibility. Check the restored
poses in both layouts and with Reduce Motion.

Use the current procedural puppet and RealityKit for the first pass. Add one
portable source of timing and motion limits. The actor root continues to carry
the native position and hit shape. The child model carries pose, depth, recoil
and secondary motion. Use the shared family poses for sequel actions during
this pass. Build bespoke silhouettes and props for distinctive skills and
machines as their native state reaches the spatial adapter.

1. Check playback at each engine rate and in fast-forward. Add coverage for
   loop boundaries, warps, pauses and the different rescue durations.
2. Add bounded bounce, turn recoil, and exit depth to the shared rig. Keep
   tool grips in their original coordinate spaces. Apply Reduce Motion to the
   extra body, doorway and scenery motion.
3. Drive hatch, terrain and supported gadget accents from native state.
   Check their poses after rewind and checkpoint restore.
4. Build the Vision app. Compare both Workshop levels at 1× and fast speed.
   Judge tool contact, crowded targeting, depth and comfort on Vision Pro.

### Moving objects in Tribes and Chronicles

Use native object state for each moving piece. Keep one visible figure for each
live object. A rail carriage and each chain link use the native position and
frame. The world marks the same rectangles the Machine and Aim tools act on.
The mechanism bends and recoils within its model. Keep the rider and the
catapult cup together while the engine reports a rider.

Use the native projectile contact point for its tip. Launch IDs keep adjacent
shots distinct during interpolation and reproduce them on checkpoint replay.
Remove a projectile on the tick it leaves the native run. A Chronicles creature
uses its native foot point, direction and activity. Give a flying creature more
follow-through than a patrol on the ground. Keep a planted Mole recognisable
while its paws work in the direction of the native cut.

1. Compare the motion snapshots with native rail, chain, launch and creature
   states. Reopen a checkpoint during a ride and while a projectile is live.
2. Build the spatial models with original materials and silhouettes. Check the
   control rectangles, take-off, contact and paused poses in a windowless render.
3. Compare normal motion with Reduce Motion. Check the sweep of wings, the
   readability of rails, and aiming and pinching from a seated headset view.

[RealityKit frame updates](https://developer.apple.com/documentation/realitykit/sceneevents/update)
[visionOS accessibility](https://developer.apple.com/documentation/visionos/improving-accessibility-support-in-your-app)

### Skill poses and equipment

Give skills a distinct silhouette at rest, during anticipation, and at contact.
Use the native pose frames for the Thrower and Spearer, including the Runner's
repeated steps. Use the Archer's committed aim sector through release. Attach
the stone, spear, arrow or hook to a glove until the engine releases it.
Show the Roper's live path along the engine's recorded points. On a successful
cast, solid terrain takes over when the engine anchors the cord.

For the Tribes Bazooka and Mortar, start recoil on an actual launch. Use the
live laser segments and flame mask to place the beam and plume. Compare the
outlet and the far end in both layouts. For a pour, draw each grain up to the
tick it settles or leaves the level. Keep any live grains after the worker
packs the container.

For the NeoLemmix Laserer, use the origin, direction and result of the native
pass. Fit the tool and glove to that line. Check the final blocked tick, a
force field that turns the next beam, two cloned Laserers and a contact in an
adjacent section. Keep protected terrain intact and use the saved tick after
rewind or restore.

Give each Tribes Attractor a lead pose and the followers an answering pose.
Use the loaded animation periods and the native attraction mask. Keep a boot
on the live terrain during each step. Check two overlapping Attractors, the
last Attractor stopping and the different follower periods after restore.

1. Compare held and launched objects on adjacent frames and after restore.
   Keep boots on the ground during a stationary wind-up or recovery.
2. Give the Tribes flight skills their own equipment and silhouettes. Keep
   turns, launches and landings tied to the native states. Use wider torso,
   cloth and equipment motion in the air.
3. Author Chronicles tool poses for each native work direction. Use the
   committed stroke for construction and cuts. Show a tool in hand while the
   actor carries it.
4. Author the remaining construction, cutting, water and equipment actions
   across the four engines. Check representative levels, Reduce Motion,
   interruptions and simultaneous actions before expanding the catalogue.

The test suite checks the native action lists against the gait and pose lookup.
Use the windowless traces to review prop attachment and release. Use seated
headset trials to review the amount of depth motion, the play scale and the
visibility of the action from both sides of the set.

### Tribes pole vault and Magno Boots

Draw the pole along its native points. Keep its planted or blocked tip at
the committed position. Let the middle of the shaft bow in depth. Use the
run-up, plant, swing and release to time the puppet's effort. Remove the pole
when the engine ends the vault. Show the shrug when a blocked approach fails.

Fit the Magno Boots to the native contact cell. Use the pose orientation for
the floor, each wall, the ceiling and the corner turns. Place the spatial hit
shape over the body at those coordinates. Set the base below the lowest
ceiling route when the section loads. Retire the boots on detachment.
Keep the normal pose and contact points with Reduce Motion enabled.

1. Compare the shaft, glove and tip with the native points. Step through a
   successful vault and a blocked approach. Restore before and after release.
2. Follow a Magno Booter around a block in both directions. Check every
   orientation, the selection shape, contact loss and checkpoint restore.
3. Compare the table and stand at normal speed and 5×. Check the visible part
   of a pole that crosses a section edge and the current pose with Reduce Motion.

### Walls, ledges and ceilings

Read the native action, frame and live terrain. Find an exposed face at the
engine's contact. Use the face for the planted glove, sole or piece of
equipment. Preserve the native actor position and skill eligibility. Fit the
spatial hit volume to the committed pose at that position.

Give ascent a short alternating pull. Keep a slider close to the wall. Fold
the legs over a ledge during a hoist. Let a shimmier swing farther in depth
under a held glove or hook. Use a higher reach and a stronger tuck in the
air. Let Reduce Motion keep the contact pose and remove the extra sway.

1. Check Classic and NeoLemmix wall and ledge transitions in both directions.
2. Follow the Tribes Rock Climber, Shimmier and Slider through a change of
   surface. Check an interrupted reach and a drop at the end of a ceiling.
3. Check the Chronicles Sucker and hook against the current wall and ceiling.
4. Compare the committed pose and input volume after a skip, rewind and restore.
   Check the underside from both sides of the table and the stand.

[RealityKit position conversion](https://developer.apple.com/documentation/realitykit/hastransform/convert(position:from:))
[RealityKit collision shape placement](https://developer.apple.com/documentation/realitykit/shaperesource/offsetby(rotation:translation:))

### Tribes skis, skates and rolling

Use the committed ground or air state for each ride. Fit the Skier's runners
to occupied terrain. Tuck the knees and tip the runners during flight. Use
the native landing speed for the squat when the Skier reaches the ground.
Draw skate blades during the Skater's push and coast. Hold the ordinary
lemming's recovery pose when the engine holds its frame on the ice.

Curl the Roller and turn it through the native sixteen-frame loop. Fit the
visible outline to the supporting terrain. Use the recorded wall reaction
to distinguish a rebound from a stun. Clear the equipment when its action
ends. Keep the selection volume tied to the committed actor position.

1. Check the skis on a slope, across a ledge and after landing.
2. Check both skate pushes, the coast, the ice boundary and the recovery holds.
3. Follow a roll across the frame wrap, in the air and into a wall at two speeds.
4. Reopen a saved landing and rewind to flight. Check both layouts at 1× and 5×.
   Compare the retained contact poses with Reduce Motion.

[RealityKit visual bounds](https://developer.apple.com/documentation/realitykit/hastransform/visualbounds(recursive:relativeto:excludeinactive:))

### Terrain strokes

Record the worker, action frame and changed cell when the engine applies a
terrain mask. Use that record to hold the worker's pose on the edit tick,
including a stroke that ends the action. Put chips at the changed cells and
use a brief, tight recoil when the engine reports steel. Keep the live mesh
and the selection target on the current terrain and foot point.

1. Compare adjacent workers with staggered strokes and with simultaneous cuts.
2. Step across a final cut and a steel strike. Check both after restore.
3. Inspect a brick placement and a dig at 1× and fast speed on the table and
   stand. Confirm that Reduce Motion keeps the contact pose readable.

### Water and fire

Keep the waterline and fire bed on the native hazard footprint. Animate the
surface and flame tips within the model. Use translucent water so a player
can follow a swimming or drowning lemming from either side of the playfield.
Read water cells in the active Chronicles section after a cut or rewind.

Tie entry and exit accents to native state changes. Check swimming, falling
into water, drowning, and fire contact on a table and a stand. Compare the
silhouette and comfort at play scale with normal motion and Reduce Motion.

Use a short native contact history to rebuild effects after seek or restore.
Keep the splash at the waterline and the hit target at the engine position.
Use the actual launch, travel and packing phases for watercraft. Test a
stationary launch, paddle strokes, Fan propulsion and removal at the bank.

### Teleporters and portals

Record capture, transfer and release at each native endpoint. Show paired
devices in the same finish. Give directional senders and receivers different
shapes. Keep the NeoLemmix teleporter's rider hidden until the engine
releases it. Squeeze the visible portal and Tribes riders into their devices
and let them rebound on arrival. Keep every offset close to its endpoint.

1. Compare the actor, device phase and skill eligibility on each native tick.
2. Rewind across transfer and reopen a checkpoint before release. Include a
   one-frame sender, both gadget update orders and two active pairs.
3. Render a close pair and a pair across sections at 1× and 5×. Check that
   Reduce Motion keeps the current endpoint and gadget state readable.

### Traps, buttons and exit gates

Place each mechanism over its native trigger footprint. Record the exact
point where a trap strikes or a button is pressed. Let the plunger, jaws or
shutters move within the mechanism. Keep Tribes opening, lethal, closing
and reopening states distinct. Use the Chronicles frame delay and pause.
Show a spent one-shot trap and a disarmed trap with different silhouettes.

Use the native button frames and the last button's unlock tick. A gate
must show safe passage as soon as the engine admits a lemming. Show when a
limited exit has used its last admission, including during the final rescue.

1. Step through a one-frame strike, a closing Tribes trap and the initial
   Chronicles pause. Compare the actor and gadget on each tick.
2. Check a NeoLemmix Disarmer with a lemming behind it. Compare the spent
   state, the disarmed state and both states after restore.
3. Check the first button, last button and final admission on the stand
   and table. Verify the phase after rewind, at 5× and with Reduce Motion.

### Tribes trampolines, launchers and valves

Use the native trigger strips for each device. Keep adjacent strips readable
as one mechanism. When two trampolines share a footprint, draw one pad and
use the most recent contact at that footprint to flex it.

Record the native contact point and impulse. Flex the pad or compress the
launcher at contact. Let a stronger impulse stretch the actor further in
the air. Keep the target on the current native foot point.

Match the valve with its launcher across sections. Show the new launcher
state on the switch tick. Use the native work frame to turn the lever and
guide the lemming's hand. Keep the piston retracted until a launcher can
fire again.

1. Compare centre and edge bounces with the native velocities. Check a
   spring launcher and a powered launcher with successive riders.
2. Step across a valve turn, rewind it and restore a checkpoint. Check the
   lever and the linked launcher when they are in different sections.
3. Render the pad, launcher and valve on the stand and table. Check the exact
   contact point, skipped renders at 5× and the Reduce Motion poses.

### Tribes Fan

Place the fan at the native pointer. Drive its rotor from the native pressure
steps. Draw wind toward the lemmings and chains that receive a force. Use the
recorded height and direction for each skill. Show the chain's force at its
mount. Let the cloth respond in the air and keep the effect close to the body
on the ground.

1. Check the charge ramp, force limits, all eight skills and chain response.
2. Check release, a moved pointer, a skipped tick and an older replay.
3. Render the same wind in both layouts and across a section edge. Reduce
   Motion holds the rotor and keeps a steady mark at each affected receiver.

## Production sequence

| Stage | Deliverable | Evidence to move on |
| --- | --- | --- |
| 1. Set the Classic baseline | Capture the Workshop renderer and a native Classic trace. Show an imported Classic level, planted boots, a live cut and contact shadows in the same mixed-reality trial. | Record the device, OS, play scale, seated distance, lighting and viewing angles on the lowest supported headset. Use those conditions for the main review. |
| 2. Prove the art in play | Build one crafted clay-and-moss kit, a rigged lemming, hatch and exit. Run **The Clay Cut** live from release through digging, drop, landing and rescue. Use **Across the Gap** for the builder's contact and a separate Miner fixture for the mockup's pick swing. | Review an uninterrupted run in mixed reality at normal size, alongside a close-up and the current renderer. Check in natural light and in a dim room. Show a win, a rewind and a restored cut. Judge the silhouette, craft and weight during play. |
| 3. Extend within Classic | Build a second, visually distinct Classic kit. Run demanding Classic levels with the busiest crowd and simultaneous terrain edits. | Verify Classic interaction and native trace parity. Profile the lowest supported headset. Check that crowded poses and targets read with reduced detail. |
| 4. Complete Classic | Fill the Classic style, action and gadget map. Review generated scenes and compose special cases where the puzzle needs clearer staging. | Pass every Classic acceptance check above. Verify winning replays for the bundled levels, plus any advertised campaign transitions. |
| 5. Extend to other engines | Apply the Classic acceptance standard to NeoLemmix, Tribes and Chronicles after Classic sign-off. | Use each engine's own fixtures, native rules and headset acceptance review. |

Start Stage 3's trace and import checks while the first rig and kit are in
production. The project owner judges whether the clay slice and second style
meet the art bar at seated play distance. Scale art production after both pass.
Allow roughly four to six focused weeks for the first playable art slice with
a real-time artist or technical artist, animation support, a Vision engineer
and regular headset access. That is a planning estimate.

Start with the Workshop and the locally available Classic content. Count the
levels, styles, action families and stateful gadgets before setting the Vision
release scope. Re-estimate the catalogue work after the inventory and the
second Classic kit. The current platform release schedule governs platform
publication.
[Workshop levels](../Sources/LemmingsMobileCore/MobileDioramaWorkshop.swift),
[Workshop tests](../Tests/LemmingsMobileCoreTests/MobileDioramaWorkshopTests.swift),
[Release schedule](ReleaseSchedule.md)

## Acceptance checks

Use the Classic cases for the first milestone. Review the other engine cases
after Classic acceptance.

| Engine | First cases beyond the art slice |
| --- | --- |
| Classic | Run the largest verified crowd and a destructive replay. Include steel, a bridge across a chunk seam, a thin or one-way passage, and a tall or wide map. |
| Lemmings 2 | Show a linked trap or teleporter and a rail machine. Check Fan, Aim and Machine input in the spatial view. |
| Lemmings 3 | Show a pickup, a moving creature or trap, and a player-steered Mole that changes terrain. |
| NeoLemmix | Show a locked exit and its buttons, a linked teleporter with restore mid-transit, and a complete custom style. Check directional and visually opaque terrain separately from solidity. |

**Engine and geometry.** Use the same inputs and timestamps in the reference
session and spatial adapter. Compare native actor state, action results,
inventory, terrain changes, gadget state and the final rescue count. Check
projected masks straight on, then check that oblique views leave critical
routes and targets readable. Reopen an isolated checkpoint after a cut and while
a gadget changes state. Use the existing offscreen, muted runner for automated
checks. If work touches shared sessions, check the applicable Mac, iPhone,
iPad, Duo and Apple TV flows and update the parity register.
[Terrain tests](../Tests/LemmingsDioramaTests/DioramaTerrainTests.swift),
[Stress selection](../Tools/PerformanceBaseline/select.py),
[Platform feature parity](PlatformFeatureParity.md#visionos-dioramas)

**Headset play.** Check placement, re-placement and scale while seated, the
stand fallback, gaze-and-pinch in a crowd, crowded pickers, section navigation,
VoiceOver, Dwell Control and Reduce Motion. Compare material and silhouette at
normal distance, the leaned view and the close view. Use video for review and
play the same scenario in stereo. Apple documents changes in rendering during
2D capture.
[Vision Pro capture](https://developer.apple.com/documentation/visionos/capturing-screenshots-and-video-from-your-apple-vision-pro-for-2d-viewing)

**Performance.** Profile a 20 to 30 minute run on the lowest supported headset. Log
missed frame deadlines, CPU and GPU time, render commits, dirty-chunk update
latency, memory and thermal state. Use the device's observed deadline. Apple's
usual 90 Hz target gives the entire frame about 11.1 ms. A proposed slice
target is under 1% missed deadlines during the repeatable stress trace, with no
sustained drop in cadence attributable to the app. Record the result with
repeated placements, major terrain edits, and the busiest expected actor count.
[RealityKit Trace](https://developer.apple.com/documentation/visionos/analyzing-the-performance-of-your-visionos-app)

Reduce rendering cost first by batching repeated terrain dressing, pooling
effects and choosing puppet detail by screen size and player selection. Use
stable detail transitions to avoid visible switching in the crowd. Keep shared
meshes and materials, reduce secondary motion and fine fibres at smaller sizes,
and preserve distinct silhouettes, tool contacts and interactive targets at
every tier. Keep these changes on the presentation side so the same crowded
replay still wins.
[Apple's RealityKit rendering guide](https://developer.apple.com/documentation/visionos/reducing-the-rendering-cost-of-realitykit-content-on-visionos)

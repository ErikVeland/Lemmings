# Classic animation for The Clay Cut

Use `feature/vision-clay-cut` as the integration branch for the Apple Vision Pro
stand and mixed-reality table. Complete the Classic catalogue before expanding
to NeoLemmix, Lemmings 2 or Lemmings 3. [Run the current slice](ClayCutVision.md)

## Starting point

The branch runs **The Clay Cut** through `ClassicMobileSession`. `DioramaPlay`
opens and restores Workshop level 0. Both layouts use `DioramaScene` for the
terrain, props and puppets. `DioramaFigure` puts the selection shape on the
actor root and animates a separate puppet. The Workshop already defines
**Across the Gap** at index 1 for builder coverage.
[Play and saves](../Apps/ClayCutVision/Sources/DioramaPlay.swift),
[Scene](../Apps/ClayCutVision/Sources/DioramaScene.swift),
[Puppet](../Apps/ClayCutVision/Sources/DioramaFigure.swift),
[Workshop levels](../Sources/LemmingsMobileCore/MobileDioramaWorkshop.swift)

## Motion limits

- **Time.** Classic runs at 17 ticks per second, about 59 ms per tick at 1×.
  Blend the visual rig between adjacent native samples during play. Scale the
  blend interval to the actual game speed. Use the exact native tick for a turn,
  assignment, contact, terrain edit or rescue. After a pause, step, rewind or
  restore, pose the rig from the current sample. Do the same if play skips a
  sample. Clear stale effects and rebuild any active cue from native state.
  [Classic clock](../Sources/NxlvKit/ClassicDOSSimulation.swift)
- **Space.** Keep the actor root, gameplay plane, target shape and trigger
  bounds tied to native coordinates. Apply stretch, tilt and depth to the
  puppet and its costume. Keep the loaded boot on the surface and the working
  end of a tool at its contact. Reduce the offset in tight passages or at
  crowded targets. [Actor and terrain snapshot](../Sources/LemmingsMobileCore/MobileDioramaSnapshot.swift)
- **First tuning pass.** Use the prototype settings for peak extra body lift.
  Start with 0.41 level cells in free air, 0.32 during a stride and 0.18 in a
  supported idle pose. Use zero extra lift at a locked contact. Give the fall
  more tuck and stretch. Settle the coat and yarn over the planted boots. Check
  the silhouette at normal table size before raising the limits. Under Reduce
  Motion, retain the action silhouette, tool contact and assignment feedback.

## Integration order

1. **Record a baseline.** Run The Clay Cut from hatch to rescue with a live
   dig. Record the native tick, actor ID, foot position, facing, action frame,
   terrain changes and result. Include a rewind through the cut and a reopened
   checkpoint. Use the existing capture harness for these comparisons.
   [Capture harness](../Tools/ClayCutCapture/Capture.swift)
2. **Bring across the locomotion pass.** Review the prototype’s
   `DioramaTickMotion` and `DioramaPuppetAccent` for `LemmingsDiorama`. Use them
   in the existing figure update for the walk, turn, fall and landing. Keep
   gait, foot fitting, cloth and yarn on the current rig. A tight stride makes
   the marching line easier to follow. A bigger air pose and a firm landing
   make the start and end of a fall clear from the side of the table.
   [Puppet physics](../Sources/LemmingsDiorama/DioramaPuppetPhysics.swift)
3. **Connect the skills and terrain.** Use the existing pose and grip logic as
   the base for the Classic portions of the prototype’s skill, traversal,
   canopy, blocker, terrain-work and bomber motion. Give each of the eight
   skills a distinct silhouette. Start with the Digger’s vertical cut, the
   Builder’s brick placement and a Miner fixture for the pick swing. Wire
   **Across the Gap** into play and restore so it exercises the same scene.
   Resolve saved levels by their existing level key and fingerprint.
   [Tool models](../Apps/ClayCutVision/Sources/DioramaPuppetTools.swift),
   [Workshop levels](../Sources/LemmingsMobileCore/MobileDioramaWorkshop.swift)
4. **Tie effects to native changes.** Expose any missing Classic contact and
   prop state through the existing session snapshot, with actor or object IDs
   and native ticks. Use that data for tool strikes, hatch release, trap and
   water reactions, bomber commitment and exit cues. Process each native event
   once, even when several ticks fall between rendered frames. Rebuild affected
   terrain chunks from the same mask revision as the cut or placement. Let crumbs,
   cloth and other secondary motion settle around that event. This makes the
   cue agree with the terrain the player can see and use.
   [Classic snapshot producer](../Sources/LemmingsMobileCore/ClassicMobileSession.swift),
   [Terrain mesher](../Sources/LemmingsDiorama/DioramaTerrain.swift)
5. **Carry the scene through the Classic catalogue.** Check the Workshop
   fixtures first, then cover the terrain kits, hazards, level dimensions and
   import formats the Classic target advertises. Keep the same scene and motion
   sampling for the stand and table. Check the view and target picker in crowded
   areas and where paths or terrain edits cross section edges.
   [UI principles](UIPrinciples.md)

## Acceptance and branch handoff

| Check | Evidence to keep |
| --- | --- |
| Engine parity | Replay the same inputs in the native session and the scene. Compare state hashes, actor samples, inventory, masks, trigger ticks and rescue results. Cover all eight skills, steel, simultaneous cuts and a bridge across a section edge. |
| Transport and saves | Compare normal play, supported fast-forward rates, pause, frame step, rewind and retry. Reopen isolated saves during a fall and around a terrain edit. Match the selected tick, the next action and the edit. |
| Classic catalogue | Record a winning replay and a visual pass per bundled level. Cover each advertised Classic style, gadget and import format. |
| Physical Vision Pro | Play on the stand and a real table. Check scale, seated and side views, gaze and pinch, crowded selection and the target picker. Verify Reduce Motion and frame timing at a large actor count. |

Run the [offscreen, muted slice checks](ClayCutVision.md#check-the-slice) for
each integration group. If shared Classic engine code changes, run the
[native replay checks](../Scripts/run-classic-dos-replay-tests.sh) and
[simulation regressions](../Scripts/run-classic-dos-simulation-regressions.sh).
Record the trace and key contact stills. Export short clips only for motion
review. Log physical Vision Pro results with the build and headset used.

Develop and review the Classic patches in the Clay Cut worktree. Route shared
package and engine changes through `main`, then bring that revision into
`feature/vision-clay-cut`. Land the visionOS figure and scene wiring on the
diorama branch as focused patches. Use the `_vision-clay-cut` save profile
for slice acceptance and follow the shared publishing workflow for product
updates. [Shared publishing](SharedPublishing.md)

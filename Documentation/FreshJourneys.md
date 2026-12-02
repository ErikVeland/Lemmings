# Fresh Journeys for v3

Proposed design, 1 December 2026. Route placement updated 2 December 2026.

**Fresh Journeys** are an optional way to play a different Classic campaign
from the available library. Each route teaches and revisits skills, gives
creators room to surprise the player, and has a finale. Once it starts, the
route is a saved campaign. [Golden Path](DifficultyProgression.md#golden-path-in-30)
is the main authored Journey and the home of the playtest comparison and votes.

The owner chose one pool for official Classic, Classic fan levels and compatible
NeoLemmix levels. Lemmings 2 and Lemmings 3 keep their native campaigns. Revisit
generated sequel Journeys when those games have substantial user-created libraries.
Difficulty and length are independent choices.

## Starting a Journey

Keep **Continue** primary when the selected session has a resumable game.
Home gives a fresh session **Start Golden Path** when its content is available.
Offer **New Journey** as a separate choice under **Play → Journey** and in
the existing Hot Seat start flow. Ask for difficulty and length on one page,
with a single **Start** action. Preselect **Fun** and **Manageable** on the
first visit. Restore the session's last choices on later visits.

| Difficulty | Opening | Middle | Finale |
| --- | --- | --- | --- |
| **Easy** | Give the first skill an immediate payoff. | Reuse familiar skills in different situations, with spare tools, time and rescue slack. | Ask for a readable plan with recovery room and a satisfying payoff. |
| **Fun** | Establish the skills the route will use. | Alternate free experiments, short deductions and tighter combinations. | Combine several familiar ideas in a sustained puzzle. |
| **Challenging** | Start with a substantial puzzle that uses familiar Classic skills. | Build towards tougher deductions, tighter stock or more demanding coordination. Follow peaks with recovery. | Require a deliberate plan that brings back techniques used earlier. |

**Fun** is the recommended middle difficulty. Easy gives each chapter
something worth discovering within its difficulty ceiling. Challenging can
assume basic Classic skills. Introduce and practise unfamiliar NeoLemmix
skills or objects before a puzzle depends on them.

| Length | Proposed playtest target | How the route develops |
| --- | ---: | --- |
| **Quick** | 12 levels | Teach a small set of ideas, develop one of them and finish with a compact finale. |
| **Manageable** | 48 levels | Cover more techniques, revisit them across chapters and give the harder combinations time to develop. |
| **Epic** | 324 levels | Use multiple chapters with distinct goals, frequent recovery and milestones. Bring earlier ideas back in new settings before the finale. |

Epic has a minimum of 300 levels. Tune the target counts with playtests and
inventory evidence. Keep an Easy Epic approachable across all its chapters.
Keep a Challenging Quick compact enough to reach a real challenge early. Each
combination needs a chapter plan that fits its length and difficulty.

The Journey map shows progress, the next level and the original creator and
pack where known. Keep **Retry**, **Hints**, **Try Later** and **Take a Break**
in their existing flows. Record deferred puzzles as unfinished, including when
the player reaches the end. An introduction gives the player a chance to
learn a technique. If they defer it, keep the route and offer hints or a return
to that lesson. Offer unfinished puzzles and a new Journey from the summary.
Use chapter names, existing pixel artwork and the completion treatment for
character. Keep actions literal and let the player start playing directly.
See [UI principles](UIPrinciples.md) and [narrative direction](NarrativeDirection.md).

## Approaches

| Approach | Trade-off |
| --- | --- |
| Rotate complete authored campaigns | Every transition can be reviewed in advance. Adding a pack takes a new campaign or an edit to an existing one, and players soon learn the complete routes. |
| Shuffle levels within score bands | Most of the catalogue is easy to admit. A single score gives weak control over discovery difficulty, prerequisites and the variety of puzzles. |
| Generate from authored chapter plans | Review the job each level can do, then choose and validate a new combination at start. One reviewed level can serve many routes. This is the selected approach. |

## One catalogue for both engines

Create one Journey candidate index from official, fan and imported packs. Keep
the original source identity, revision, creator, pack, credits and engine.
Use the native loader and rules for each level. A mixed route can move directly
from a Classic level to a NeoLemmix level and back. Players choose difficulty
and length. Every combination draws from that shared catalogue.

Before a level can enter a generated route, verify these conditions:

- The product can use the source and the required pack and styles are available.
  Check the exact source and style revisions. Keep owned imports local.
- The installed engine supports the level's required features. A winning replay
  matches the level revision and its native ruleset. Playable library entries
  without this evidence stay visible in their existing library routes.
- The level is suitable for single-player puzzle play, including a shared
  Hot Seat turn. Apply the existing Journey exclusions where relevant.
- The index has enough difficulty and technique evidence for the proposed role.
  A new concept introduction, novice opener or critical finale needs human
  review before the generator can rely on it.

Store a puzzle-family ID for verified equivalents across ports and formats.
Keep exact source IDs for launch, records and replay. Use exact state matches
where available, and review near-duplicates across engines. A title alone
establishes neither a duplicate nor a distinct puzzle. A revision with a
substantially different decision can qualify as a separate puzzle.

Extend the index when new bundled, community or owned packs become available.
Use the same admission checks for each source. Cache evidence by level, asset
and ruleset revision. Refresh only affected entries in the background. A
winning replay supplied with an import or recorded locally can qualify it for
ordinary roles after exact replay validation and difficulty analysis. Keep
novice introductions and finales in the reviewed index. Use the existing
import and replay paths. A pack addition or evidence correction can change
future draws without reordering a saved Journey. Recheck assets and
compatibility when the player reaches a level.
See the [content roadmap](ContentUniverseRoadmap.md), [NeoLemmix bundling](NeoLemmixBundling.md)
and [release scope](ReleaseScope.md#current-bundled-route-counts).

## How the generator builds a campaign

1. Take a snapshot of eligible candidates and the selected session's history.
   Use a fresh seed with a stable candidate order and a versioned generator.
2. Assign an opening, practice, challenges, recovery and a finale across the
   chapter plan. Record which concepts each slot can introduce or assume.
3. Draw from candidates that fit each slot. Weight unseen puzzle families,
   underused creators and packs, different terrain and puzzle styles. Limit
   long runs of the same creator, tileset or solution pattern. Give each
   eligible candidate a chance when it fits the constraints. Record which
   candidates the generator rarely uses so curation can address the cause.
4. Validate the entire route. Check prerequisites, adjacent difficulty changes,
   chapter peaks, recovery, repeated decisions, duplicate families and source
   availability. Resample a stretch if it fails. Use indexed metadata and
   bound retries to keep Epic generation responsive.
5. Prepare the first level. Save the resolved route before handing over to play.
   Cancellation, a failed load or a failed write leaves the previous save
   available. When the compatible pool cannot supply the selected combination,
   keep that selection visible, explain the missing coverage or assets, and
   offer another combination or the existing import route.

Compare difficulty along separate axes, including rescue quota, tool stock,
pace, concurrent groups, timing and time slack. Use engine-specific
measurements and reviewed examples to align the difficulty bands. A short
winning route can still hide a hard deduction. Use the Golden Path pressure
reviews to calibrate the ramp and add explicit evidence for discovery
difficulty. A technique used in a replay is a lead for review. It does not
establish a prerequisite.

Use editorial tags for the kind of puzzle the chapter needs, such as forgiving
practice, surprising deduction, tense execution or a breather. Use replay
evidence for execution demand and playtests for discovery, frustration and
enjoyment. Start by reviewing the high-impact slots. Use replay-backed
candidates for ordinary practice and challenges when their evidence meets
the slot's needs. Keep weak discovery estimates away from early or mandatory
peaks. Expand the eligible catalogue based on gaps in the nine combinations.
See [difficulty and progression](DifficultyProgression.md).

## Keep Easy interesting

Easy gives players time to see what happens, make a plan and recover from a
mistake. Each chapter needs a puzzle worth remembering. A single assignment
can be the highlight if deciding where to make it changes what happens or if
it produces a satisfying payoff. A short demonstration or breather earns its
place by preparing for a later puzzle or giving the player a change of pace.

- **Vary what the player decides.** A Builder can cross a gap, catch a falling
  crowd or create a route back from below. Reusing the skill lets players
  apply what they know in a new situation. A new tileset can complement that
  change.
- **Screen for routine work.** Use replays to flag repeated assignments,
  long gaps between the last assignment and the rescue quota, and similar
  action patterns in neighbouring puzzles. Review the flags in play. A single
  replay can miss the choices the player sees. A quick clear can still be
  delightful.
- **Curate examples and their neighbours.** Record the main decision or
  payoff in reviewed samples and use them to group similar candidates from
  either engine. Review the opening, each chapter's standout puzzle and the
  finale. Sample ordinary practice and recovery slots as well. Spread
  familiar techniques across different situations before repeating a task.
- **Give Epic room to develop.** Shift the main ideas and puzzle rhythms
  between chapters. Check the middle and late stretches for routine play.
  Keep this quality bar when the pool is sparse. Flag the underfilled chapter
  roles for curation and use the existing unavailable-combination flow when
  there is too little variety for a full route.

## What makes the next start fresh

Use puzzle-family history across Journey and ordinary play. In Hot Seat, prefer
puzzles that nobody in the current roster has attempted. Choose a different
opener and finale from the previous comparable route when eligible alternatives
exist. Keep compact signatures of generated puzzle-family sequences with
the session history so a new start avoids repeating a known route. Increase
freshness in the first chapter, where players feel repetition first.

Aim for a majority of new puzzle families relative to the previous Journey at
the same difficulty and length when the pool can support it. Measure first
chapter overlap separately. As players exhaust unseen candidates, reuse the
least recently encountered suitable puzzles. Keep one representative of each
family within a run. If the bounded search cannot find a suitable new route,
explain the limit and offer another length, difficulty or more compatible
content. Keep the selected count, curve and compatibility rules during search.

## Saves, results and product support

Reuse the existing sequence snapshot and session ownership model. Give
generated Journeys a source kind distinct from Golden Path and personal
playlists. Include it in Home, Journey Map, archives, completion and cloud
lookup. Save the run ID, difficulty, length, seed, generator and catalogue
versions, exact ordered level revisions, current position, deferred lessons
and completion records. Resume uses the saved order. A seed helps diagnose
generation and does not replace the saved entries.

Starting a new route archives the prior one without clearing its records,
changing its owner or publishing a deletion. Store and restore the Hot Seat
roster, next player and house rule with the owning session. Preserve the
compatible local checkpoint for that run. Every handover waits at **Ready**,
including engine changes. Record a real win under the exact source conditions.
A Journey clear counts once in the Journey and in the source collection.

Sync the saved queue, its position and progress through the Journey snapshot.
Mid-level checkpoints follow the existing local checkpoint and supported backup
rules. If a receiving device lacks exact level data or styles, retain the queue
and show the recoverable missing content at that stop. The player can install
the matching source or explicitly defer the puzzle. Never mark this as a win.
An offline conflict keeps each surviving run and its roster. Restore the
matching run after reconnect without rerolling either route.
See [cloud progress](CloudProgress.md) and [save recovery](SaveRecovery.md).

Enable the same gameplay and recovery on Mac, iPhone, iPad, Duo and Apple TV
where the product ships. Keep each product's asset policy, imports and release
channels. Check a clean installation and an owned library for each supported
product. Catalogue identity and NeoLemmix playlist launches already exist.
The documented Classic-only mobile Journey loader still needs a mixed-engine
path with the full Journey contract. Record source checks, service verification
and physical-device acceptance separately in [platform parity](PlatformFeatureParity.md).
Follow the [release schedule](ReleaseSchedule.md).

## Development and v3 acceptance

The current Easy Puzzles manifest has 38 entries. An initial screen of the
historical Classic fan analysis finds 442 playable rows with medium or high
confidence and a score below 185. The latter uses the old Easy Puzzles fan
screen for a starting point. Those rows still need exact verification,
deduplication and a review of where they fit. Neither count establishes Easy
Epic capacity. See the [Easy Puzzles manifest](../Resources/Progression/easy-puzzles.json)
and [fan evidence](../Artifacts/LearningJourney/fan-evidence.json).

1. **Audit the pool.** Count exact eligible puzzle families by role and
   difficulty. Report NeoLemmix support, missing assets and coverage by
   product. Count distinct families and different puzzle decisions across each
   Epic curve. Publish no generated mode from a count of raw catalogue rows.
2. **Prove the route design.** Build chapter plans for all nine combinations.
   Use the existing learning data and reviewed puzzles for the first trials.
   Play two generated routes at the same setting with newcomers and returning
   players. Check early stops, later difficulty walls, hint use, enjoyment and
   whether the second route feels different. In Easy playtests, ask what the
   player enjoyed working out, where play began to feel routine and which
   puzzle they would play again. Record the seed, chapter and puzzle. Revise
   and retest dull stretches. For Epic, simulate full routes and include
   middle and late chapters in end-to-end human play before acceptance. Use
   the [newcomer and veteran playtest protocol](BetaTesting.md#newcomer-and-veteran-playtests).
3. **Ship the mixed Journey flow.** Exercise all nine combinations where the
   compatible library supports them. Confirm that a reviewed new pack can add
   eligible candidates without a generator change. Verify Classic → NeoLemmix
   → Classic transitions through normal launch, retry, continuation, Hot Seat
   Ready, deferral, source credit and finale. Test sparse pools and missing or
   changed packs on otherwise valid saved routes.
4. **Verify saves and delivery.** Test cold reopen, switching saved sessions,
   upgrading from Golden Path saves, offline/reconnect and cross-device
   import with isolated saves. Render each setup and recovery state and check
   input targets, accessibility and focus. Keep automated UI checks offscreen
   and muted. Record platform and live service receipts separately.

The v3 feature acceptance record must cover all nine combinations using the
reference library for each product, including at least 300 distinct puzzle
families in each Epic run. Pin the required pack and style revisions in the
acceptance record. Build each reference library from the available bundled
content and, where required, explicit supported imports. The inventory audit
sets the exact list. A clean install exposes the combinations that its content
can supply. Show the required content before starting any other combination.
Verify at least two different seeds at each combination in the reference
library. Use a wider seed sweep for invalid transitions, route overlap,
creator diversity, repeated decisions and pool exhaustion. Easy acceptance
requires both an approachable curve and playtest evidence that the puzzles
stay interesting across the run. A clear rate alone cannot establish that.

The proposed counts, chapter themes and selection weights are tuning choices.
Preserve independent difficulty and length, a complete campaign at each
setting, one shared Classic and compatible NeoLemmix pool, and stable saved
routes. Retain the separate 3.0 content and release commitments in the
[roadmap](Roadmap.md#30-golden-path).

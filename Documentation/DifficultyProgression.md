# Difficulty and progression

## Golden Path in 3.0

Golden Path is the main authored Journey. Preserve the good opening from the
existing course and review the rest through **Easy → Fun → Challenging → Crazy**.
Each chapter gives players something new to work out and enough practice to
use it. Put a demanding puzzle where the player has the tools and knowledge
to solve it. Keep recovery puzzles between the peaks. Pick the best length for
the curve. The optional [Fresh Journeys](FreshJourneys.md) have their own
length choices.

| Stage | What earns a place |
| --- | --- |
| Easy | A visible objective, an early payoff and spare time or tools to recover. Vary the decision even when the same skill returns. |
| Fun | Varied ideas, clear feedback and satisfying discoveries. Revisit familiar skills from a different angle. |
| Challenging | Tighter budgets, longer plans and combinations the path has prepared the player to use. |
| Crazy | Demanding deductions and coordination with readable clues and an ordinary, reproducible solution. Give the finale a payoff that uses skills from earlier chapters. |

A winning replay qualifies a puzzle for review. Human play decides whether the
solution feels fair at that point in the route. Reject puzzles whose only
demonstrated win depends on a bug, an exploit, hidden information or an
unreasonable input trick. Require a repeatable, discoverable route using
supported controls. Other human reviewers can provide evidence for puzzles
that Erik and Uva have yet to reach. Revisit the placement of fair puzzles
later in the curve. **Mind Your Step** is the removal example. The owner
excluded Classic `fan:lldb-317` / `joem1.dat#6` from Journey because the
playtested solution required pixel-perfect input. It remains in its fan pack.
Learning-33 applies the same rule to *It’s a trade off*. It remains playable in
Oh No! More Lemmings.
See the [Journey exclusions](../Resources/Progression/exclusions.json).

### Playtest progress

Publish a small progress marker from Erik and Uva's designated Golden Path
Hot Seat save. Include the authored route revision, last consecutive cleared
slot, first uncleared slot and update time. The designated session can be
archived. Use its identity and completion records. Keep the rest of its save
and player data private.

On the map, show the selected solo player or Hot Seat session and
**Erik & Uva** on the same route. Show ahead, even or behind by cleared levels
in compact layouts. Use labelled markers on wider maps. Give VoiceOver the
same comparison. Keep the next level or Continue as the main action.
Compare the contiguous cleared prefix in the same route revision. Skipped,
deferred and previewed levels never move the marker. Align only the
shared prefix when a route update changes later slots. If the two positions
cannot be matched, show the player's progress and the comparison as
unavailable. Cache the last verified marker for offline use and show its
date when stale. A comparison outage leaves local play and resume available.

### Vote on a level ahead of the playtesters

Offer **Keep** and **Delete** in level review after the selected player or
Hot Seat session plays a Golden Path level beyond the playtesters' first
uncleared slot. If Erik and Uva are on level 80, a recorded attempt on level
81 can qualify. A win, a loss or a deferral after play can open the vote.
This lets players flag an unfair puzzle even if they get stuck. Simply
previewing or skipping a level does not qualify. Eligibility follows the
exact attempt, route slot and benchmark snapshot. A vote remains valid if
the playtesters reach the level later.

Keep **Next**, **Retry** or the normal Hot Seat action primary. Let players
return to review an eligible attempt from the map. Back returns to the
caller without advancing the route, restarting the attempt or passing the turn.

- **Keep** recommends the level for the Golden Path.
- **Delete** asks the curators to consider removing it from the Golden Path.
  Explain that scope in the review panel. Offer short optional reasons such
  as unfair trick, exploit, tedious play or poor placement. Keep the vote usable
  with a Siri Remote without a keyboard.

Submit only on an explicit vote action. Keep one editable ballot per solo
profile or saved Hot Seat session for the exact level and rules revision.
Keep the route slot and revision with the vote so reviewers can see its
placement. Reconcile duplicate submissions on reconnect. Hold an offline vote
with its attempt and benchmark snapshot, then show whether it was sent.
If there is no comparable cached marker, make the vote available when the
service can establish eligibility. Keep vote sharing independent of public
scores and replay sharing. Use shared vote and eligibility rules on Mac,
iPhone, iPad, Duo and Apple TV wherever each product ships.

### Review and publish route changes

Bring the player votes into the owners' review alongside Erik and Uva's
playtest notes. Reuse the exact identities, replay evidence and decisions in
`Artifacts/LearningJourney`. Give authorised reviewers a queue with Keep and
Delete totals, reasons, chapter and placement, and clear or deferral evidence
where available. Keep separate counts for revised rules or level data.
Let reviewers open the exact level and any available replay, then record one
decision and its reason.

| Decision | Effect on the next Golden Path revision |
| --- | --- |
| Keep | Keep the level in place. Record what works so nearby candidates can be judged against it. |
| Move | Change its position and verify the new neighbours. Use this for a fair puzzle that arrived too soon or too late. |
| Replace | Admit a verified puzzle that serves the same teaching or pacing purpose. Review both adjacent transitions. |
| Retire | Remove the exact level revision from future Golden Path slots. Retain its source pack, prior wins and replay records. |

The curators publish a versioned manifest after review. Use the existing
built-in Journey migration for unvisited slots. Preserve the run ID, roster,
next player, clears, past visits and any compatible checkpoint. If a retired
level has a compatible active attempt, offer to finish it or leave it
explicitly. An explicit Journey exclusion, such as Mind Your Step, advances
past that entry in existing Journey queues. Preserve completed history and
the active owner. If an entry's assets are missing, show recovery or deferral.
Keep these outcomes distinct from a clear. Reposition the published benchmark
from actual completion evidence before making the new route comparable.

For acceptance, vote after a win and after a loss beyond the playtest marker.
Follow a vote through owner decision, publication and reopen. Include a
duplicate retry, offline submission, a stale or mismatched marker, and an
archived Hot Seat with a checkpoint on the retired level. Check the map,
result, review and Back targets on each layout. Verify production marker and
vote delivery separately from local and simulator checks. Use the
[3.0 release bar](Roadmap.md#release-bar) for package acceptance.

## Meaning and scope

The Learning-33 candidate has 295 unique puzzles in 13 teaching chapters.
`Artifacts/LearningJourney/course-plan.json` and `seasonal-plan.json` pin the
order, sources, winning replays, chapter goals, learning roles and placement
reasons. Course positions give the authored order. Replay scores retain their
original measurements.

Learning-33 preserves the 78-lesson opening of Learning-32. The route still
represents all 72 official 1991–1994 Xmas/Holiday sources. Two exact-state
equivalents form the closing pair. The earlier playtest review records how
the seasonal expansion began. See the [later-curve review](JourneyCurveReview-2026-10-26.md).

The opening has 30 beginner lessons: the original skill tutorials, Cellbash,
simple native practice and all 20 Tame levels. Fifteen lessons then combine
familiar skills before tighter budgets. The course continues through generous
route planning, tool budgets, longer routes, small budgets, worker skill chains,
timed assignments, hatch coordination, strict combinations, clocks, advanced
routes and final challenges. Practice and recovery lessons sit between challenges.
`teaching-plan.json` keeps the stricter evidence checks for the opening lessons.

Simple practice requires at most two used skill types, no job changes or measured
narrow timing, spare used skills and a rescue margin. Tame supplies 20 of every
skill, release rate 1 and a 50% rescue target. Elaborate stored replays must not
push these lessons behind constrained puzzles. We all fall down supplies slow,
single-skill full-rescue practice at lesson 33. This should be a doddle! and
A ladder would be handy provide generous construction practice at 46 and 47.

The course review uses rescue fraction, available skill types and quantities,
used-tool reserves, minimum release rate, hatch count, assignments per tick and
second, distinct worker demand, worker skill chains and timing evidence. Available
tool scarcity is separate from the amount consumed by one witness. Native source
export records all hatch counts and release limits. Classic cannot reduce release
below the authored starting rate. Hatches share one global spawn clock, so extra
hatches increase coordination demand without multiplying spawn frequency.
Same-tick assignments can use Pause. They do not establish physically simultaneous
clicks or prove that the recorded execution is necessary.

The retained native replay records include the first tick that reaches the
rescue quota and the tools remaining at that tick. Successful tool consumption
must match the recorded commands before quota. The workload counts only
commands before quota.
Deadline pressure uses the quota tick rather than replay shutdown. This corrects
false deadline pressure in routes that had already won before running to timeout.

`course-review.json` records all 295 lessons across eight pressure axes:
rescue, available tool scarcity, minimum release rate, hatches, command density,
worker skill chains, precision and deadline. After the foundations, a transition
cannot raise more than two axes by over 30 points. A lesson cannot introduce more
than two peaks over the pressure already encountered twice. Earlier examples
share skills and comparable pressures. They indicate preparation, but do not
prove that a player has learned a puzzle's hidden trick. These gates catch
compound jumps. They do not certify novice discovery or special pacing.

Player-reported walls have explicit `tooHardForEarlyJourney` verdicts and later
placement floors in `route-safety.json`. They remain in the Journey, with easier
practice before them. `difficulty-walls.json` records their current positions,
warning signs and preparation gaps. Watson follows small-budget practice at 97.
PoP YoR ToP!!! follows group coordination at 165. Just A Quicky follows strict
combinations after worker routing, containment and skill-chain practice.
Time waits for no Lemming and This Corrosion remain the closing pair.

Redux provides comparison evidence. A retail rank alone must not hide useful
easy practice. Fan bridges need an exact human solution review, comparable
reference bounds and a real gap between official lessons. Machine estimates
alone cannot admit fan or NeoLemmix puzzles. Simple artwork and short replays
can conceal difficult discovery. The owner requested all unique Xmas/Holiday
puzzles on 26 October 2026. Their authored placements retain exact native routes
and explicitly await human difficulty review. All Hail and Blizzard entries
remain in advanced practice or final challenges. A short replay or a seasonal
rank name does not establish easy discovery. The owner-confirmed Cellbash practice and official
Macintosh port counterpart remain explicit exceptions.

Older built-in saved journeys restore the authored order of all unvisited lessons,
including a current puzzle that moved later. They remove unvisited retired levels
while keeping past visits, completed records, run identity and player or Hot Seat
ownership. Custom playlists and newer saved versions retain their order. The path
uses Classic mechanics. Lemmings 2 and Lemmings 3 retain their own campaigns and
queues. Mac, iOS and tvOS bundle the same current Journey data.

Winning a Golden Path lesson also completes that level in its source category.
Classic, Oh No!, Oh Yes!, festive and fan levels share these completions with
their normal level lists and cloud progress. Existing saved Journey wins receive
the same credit without replaying. Deferred lessons do not count. Repeated wins
count once, and solo profiles and Hot Seat sessions retain separate progress.
Imported Classic sources retain their exact source identity. Legacy sequel
Journey wins count as source completions without changing campaign populations,
medals or endings.

Current selection and evidence are in `Artifacts/LearningJourney`. Regenerate
with `python3 Tools/DifficultyDiagnostics/human_journey.py`. Its `--check` option
checks the manifest, curriculum, transition review and supporting outputs against
the authored inputs. Native replay checks require bundled assets. A native win
proves one route. Human insight, the easiest solution and the experience of a
novice still require playtesting.

The complete Classic replacement playlist and its per-level audit are in
`Artifacts/ClassicProgression`. This later audit includes the compressed Classic
fan archives, all official Classic campaigns, and the port-exclusive campaign.
It preserves all official anchors instead of applying the earlier 100-level cap.
The report distinguishes estimated fan placements from validated replay evidence
and lists remaining gaps.

Reproduce it with:

```sh
zsh Scripts/run-classic-progression-audit.sh \
  '.build/local/Ultimate Lemmings.app/Contents/Resources' \
  Resources/Hints/solutions.json Artifacts/ClassicProgression
```

An optional fourth argument installs the playlist for that existing player ID
through `LevelPlaylistStore`. This preserves other playlists, saved runs and
campaign progress. The script uses the existing Lemmix importer for archived fan
recordings, then requires native winning playback before treating them as evidence.

Difficulty estimates the burden of an observed solution. It is not an objective
measurement of human puzzle insight. A winning replay demonstrates one route,
not the only route or the easiest route. Human deduction cannot be perfectly
inferred mechanically.

Scores retain floating-point precision from 0 to 1000. Each 100-point interval
maps to Beginner, Easy, Moderate, Tricky, Challenging, Hard, Very Hard, Expert,
Extreme or Master. The final interval includes 1000. Grade names describe an
estimate, not a guarantee of what a player will find difficult.

This implementation provides a working analysis core and catalogue integration.
It does **not yet fulfil the entire production brief**. In particular, direct
NeoLemmix files are opened through the existing standalone loader, which has no
playlist catalogue route. The offline corpus tool analyses those files, but does
not silently convert them into Classic playlist entries in the app. Extending
that route needs sequence, recovery and Hot Seat tests before it can ship.

## Human calibration priority — 19 October 2026

Follow the [newcomer playtest protocol](BetaTesting.md#newcomer-and-veteran-playtests)
before another broad reorder or expansion. Keep hard original puzzles and free
Try later. Observe the first assignment, direction, pause, free magnification,
recovery, hint discovery and next-day resume. Teach through existing playable
lessons instead of adding mandatory text or technology choices before play.
Human-author exact-level hint reasoning at observed walls, and clearly separate
general coaching when no checked hint exists. L2/L3 teaching sequences need
native route and carry-over evidence; the Classic course is not sequel acceptance.
No new human calibration is claimed by this plan.

## Easy puzzles

In the Journey, **Take a break** opens one easier level from an installed
Classic fan pack or supported NeoLemmix pack. It looks near half the current
lesson's estimated difficulty, then checks other easier levels. The search
skips levels the player or Hot Seat group has started, cleared or set aside.
If no fresh level is available, the current lesson stays open.

After a win, **Resume journey** returns to the saved lesson and its compatible
checkpoint. A failed break offers **Retry** and **Back to journey**. The break
keeps the Journey's queue and Hot Seat turn. Wins count towards source progress
and any matching Journey lesson.

**Easy puzzles** in Short games draws from a fixed pool of 38 Classic levels.
It offers up to six levels and ends after three wins or when the queue runs out.
**Another puzzle** sets the current puzzle aside. **Done for tonight** ends the
run.

The Classic break catalogue uses checked winning replays. NeoLemmix estimates
use the available level metadata. First-time human playtesting still needs to
check discovery difficulty.

Regenerate both catalogues with
`python3 Tools/DifficultyDiagnostics/easy_puzzles.py`. The `--check` option
compares the bundled manifests with the replay evidence.

## Components and evidence

`DifficultyProfile` is Codable. It contains the precise score, confidence,
components, source rank, observed concepts, prerequisite hints, critical action
identifiers, probe outcomes and explanations.

| Component | Weight | Current evidence |
| --- | ---: | --- |
| Technique burden | 25% | Successfully assigned skills and supported observed interactions |
| Solution complexity | 22% | Distinct used skills, changes in a worker's assigned skill, distinct worker skill chains, logarithmically discounted repetition |
| Execution precision | 20% | Timing failures, sampled tolerance, nonlinear penalty for multiple narrow actions; nearby target probes where available |
| Concurrency | 13% | Spatially separated groups of overlapping skilled workers and rapid assignments in distant regions |
| Constraints | 13% | Remaining instances of used skills, rescue ratio and time slack |
| Deduction proxy | 7% | Same-worker skill chains, unused choices and object systems |

Weights and calibration terms live in `DifficultyModel`, `DifficultyCalibration`
and `ProgressionWeights`. The model deliberately gives repeated actions little
weight. Multiple narrow actions and simultaneous new advanced concepts incur
nonlinear penalties. No distribution target is used to tune these constants.

The deduction proxy has weaker evidence than measured execution. Profile
confidence does not turn this proxy into a measurement of human insight.

## Technique detection

`DifficultyTechniques.definitions` is an extensible catalogue with explicit
evidence requirements and prerequisite hints. All 21 currently supported
NeoLemmix assignment skills have basic definitions. Advanced observations include
skill cancellation, simultaneous skilled workers, release interval changes,
pickup events, unlock button events, trap disarming and teleportation.

The trace records **use**, not necessity. Pickup and button interactions do not
claim a proven dependency. A nearby terrain mask does not establish pixel-perfect
execution. Spearer, grenader and timebomber are not implemented by this NeoLemmix
simulator and are not reported as supported skills.

Worker isolation/recovery, staircase interception/extension, modification
ownership, destructive intersections, route branching, fall/landing plans,
necessary sacrifice, blocker causality and crowd dependencies still need
reliable trace detectors. The current same-worker skill-change count is a
complexity proxy, not a causal dependency graph. Terrain modifications and
meaningful action transitions are not yet traced into a causal solution graph.
The blocker-turnaround definition is reserved; no adapter emits it without
causal evidence.

## Replay validation and probes

NeoLemmix analysis first verifies the level ID/version and replays the solution
with `NxrpReplayPlayback`. Complete source state checks use strict playback.
Older compatible replays retain medium confidence. Classic uses
`ClassicDOSReplayPlayer`, including its initial-state and final-outcome checks.
An optional observer exposes simulation states without changing command timing.

Timing probes test -1/+1, -2/+2, -4/+4, -8/+8 and -16/+16 frames. A round-robin
budget visits actions before spending more probes on the same action. The
default ceiling is 160 simulations per solution. NeoLemmix runs stop at 30,600
frames and use the source checker's five-minute tail after the last action or
recorded finish frame. Two inconclusive runs stop further timing work. Classic
retains the replay player's existing ceiling. Cancellation is
checked between probes and during simulation.

Classic probes only skill inputs that succeeded in the baseline playback.
Rejected legacy assignments and commands after completion do not consume the
probe budget. Rate changes are detected for both legacy and live input timing.
These corrections use analyser version `difficulty-3`. Older stored corpus
profiles remain historical evidence until reanalysed.

A perturbation may finish earlier or later than its reference solution. Its
recorded completion frame is therefore removed; baseline validation remains
strict. Invalid target assignments can fail. A simulation timeout is unknown,
not a demonstrated timing failure, and does not discard a validated baseline.

The reported tolerance is a **sampled usable tolerance on either side**, not a proven
continuous assignment window. A broad one-sided window is forgiving even if the recorded click is at its
boundary. The median and narrowest values retain this meaning. Untested offsets never become failures. Several narrow actions add a
superlinear burden. Where NeoLemmix offers nearby eligible targets, a bounded
part of the run budget tests them. Coordinate sensitivity remains unavailable:
these replay APIs assign skills to identifiers, not to arbitrary pointer pixels.
Assignment ordering experiments are not implemented yet.

## Confidence and no-replay levels

- **High:** exact validated replay, with complete scheduled timing probes.
- **Medium:** winning replay with partial probes or compatible source checks.
- **Low:** resource and object metadata only.

Low-confidence levels remain eligible. Available skills never become detected
required concepts. Their scores are weak priors and can substantially understate
hard puzzles. An unknown execution component is not evidence of forgiving play;
the Low Precision policy adds an uncertainty penalty.

Classic and NeoLemmix have replay adapters. Lemmings 2 and Lemmings 3 use their
native metadata loaders only. L2 metadata assumes a full 60-lemming tribe and
uses the gold rescue target. L3 metadata assumes the campaign's 20-lemming start
and one-survivor completion rule. Carryover populations, tool dependencies and
sequel replay precision are not calibrated. No controls, handover rules or
saved-run formats are changed.

## Corpus evidence

`DifficultyCorpusStatistics` stores concept frequency, co-occurrence, pack/rank
occurrence and prerequisite-like edges. Edges require at least five joint
observations, at least 90% conditional occurrence and at least twice as many
occurrences of the prerequisite. Strict frequency growth prevents cycles.
These are correlations, not logical requirements. Rarity alone never adds
score. Pack ranks are preserved. An adapter may supply a small numeric metadata
prior, but rank names are not parsed into difficulty scores.

## Playlist graph and policies

`ProgressionGenerator` traverses an implicit directed graph over cached profiles.
Edge cost includes score jumps, component jumps, new concepts, missing
prerequisites, repetition, pack diversity and the uncertainty of both analyses. The cumulative concept set affects
each choice. At most two initial exposures justify a plateau or regression;
otherwise the curriculum must advance rather than exhaust hundreds of identical
metadata estimates.

Candidate order is canonical by engine, pack and level identity. Cost ties use
that identity. Near-best choices prefer confidence, then a bounded official
bonus. The bonus is capped at five cost units and the near-best band at ten.
Neither can buy a materially worse transition. The selected order and diagnostic
reasons are deterministic. Saved playlist UUIDs and creation dates retain the
existing persistence behaviour.

- **Smooth Progression:** advances while introducing and reinforcing concepts.
- **Original+ Progression:** preserves the official anchor order and considers
  community levels that bridge a substantial score or concept gap to the next
  anchor, without overshooting it.
- **Low Precision:** penalises measured precision, concurrency and unknown precision.
- **Execution Challenge:** permits demanding execution with a bounded preference.
- **Technique Curriculum:** filters demonstrated concepts and their prerequisites.

Official provenance comes from `ClassicDataSet` and the native sequel campaign
routes. It is never guessed from a level filename. Imported NXLV diagnostics
without authoritative provenance remain community/unverified.

Generated playlists use `LevelPlaylist` and the existing editor and run flow.
Current unlock and availability rules still apply. The app explicitly analyses
available catalogue entries, including resolved fan packs, in a utility task.
Back cancels analysis. Opening the playlist screen does not run simulations.
The policy menu reuses game bitmap controls. Low-confidence badges say Estimate.
Technique Curriculum reports when no validated local solution demonstrates the
chosen concept.

Each selected level has a diagnostic reason, score, transition cost and introduced
concepts. These stay out of the normal player UI. The current greedy traversal
is bounded to 100 levels by default. It does not guarantee coverage through
Master when the corpus lacks suitable evidence or intermediate steps.

## Persistence and invalidation

Analysis files are separate from campaign saves and playlist documents:
`Application Support/Ultimate Lemmings/Difficulty/` contains `profiles.json`,
`concepts.json`, `analysis-failures.json` and per-policy selection diagnostics.
Writes are atomic. Profiles use full level identity/revision, replay revision,
asset revision, analyser version and simulation version. Pack source revisions
come from the existing catalogue. Classic replay assets include the initial
simulation fingerprint and bundled engine fingerprint.

Change `DifficultyModel.version` when detectors, scoring or probe policy change.
Change `simulationVersion` when relevant simulation semantics change. External
callers must include style/mask revisions and non-default probe configuration in
their cache keys. Corpus statistics reuse requires the same full profile-key set.
Saved game compatibility never depends on the analyser version.

Multi-process merging of the disposable cache is not provided. A cancelled first
analysis may lose newly computed cache entries, but cannot corrupt a saved run.

## Validation and audit

Run `swift test`. The difficulty tests cover grades, mechanical ordering,
constraints, concurrency, technique combinations, confidence, caching,
determinism, official preference, community bridges, policy filtering and
real-simulator timing sensitivity. `ProgressionMenuTests` renders the policy page
and checks focus and pointer targets. Set `LEMMINGS_PROGRESSION_SCREENSHOT` to
save its render.

The offline corpus command uses the existing parsers, style resolver, renderers
and simulators. It snapshots its compilation inputs and writes a checksum
manifest so concurrent engine work cannot invalidate an in-progress build:

```sh
Scripts/run-difficulty-diagnostics.sh \
  /path/to/levels /path/to/replays /path/to/styles \
  .build/difficulty-corpus 10 \
  Content/lemming1.pc Resources/Hints/solutions.json
```

The last two arguments are optional and add an official Classic campaign audit.
For policy changes, regenerate diagnostics from cached profiles without rerunning
physics:

```sh
Scripts/run-difficulty-playlist-diagnostics.sh \
  .build/difficulty-corpus/combined/profiles.json Content/lemming1.pc \
  .build/difficulty-corpus/combined/playlist-report.json
```

Reports include confidence percentages, grade counts split by provenance,
technique frequencies, scores, largest official score jumps and both progression
orders. `profiles.json` and `concepts.json` retain inspectable evidence. A budget
of ten probes is an audit configuration, not complete precision analysis.

See `DifficultyProgressionAudit.md` for the local results and remaining release
gaps. Passing tests does not establish human difficulty calibration, complete
technique inference or NeoLemmix playlist/Hot Seat support.

## Solo progression eligibility

All generated policies reject competitive Versus and known two-player fan packs
through the same eligibility rule as the teaching Journey. This includes
There can be only one. A winning one-player replay cannot override that rule.
Saved Mac sequence queues and mobile/TV learning queues remove competitive
entries on load. A mixed queue advances to its next solo entry. Run identity,
session ownership and completion records remain intact. An entirely competitive
queue has no resumable solo run. New Mac sequence starts apply the same filter.
Standalone source libraries retain their authored levels.

Low-confidence fan estimates have a placement floor of 300 in generated solo
progression. The measured score stays unchanged. Reviewed teaching lessons keep
their authored placement. This floor is conservative and does not certify that
a fan puzzle is suitable for beginners. Progression generation uses version 5.

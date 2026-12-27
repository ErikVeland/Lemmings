# Forum Daily Challenges

## Goal and source policies

The [Challenges board](https://www.lemmingsforums.net/index.php?board=7.0) covers four pages of community challenge concepts. Its [rules explanation](https://www.lemmingsforums.net/index.php?topic=4469.0) separates DOS/Lemmix, NeoLemmix, Amiga, Genesis, and other physics/editions. The application must preserve those distinctions. A result proved in one engine is not a result for another. These are original in-app adaptations of rule ideas, with direct attribution and no copied forum solutions, attachments, bulk forum records or third-party copyrighted assets. The current 34 entries independently pass the current Ultimate Lemmings Classic engine using locally available DOS assets and already present replay fixtures. They are not submissions to, or verified world records in, the forum.

## Initial rule families

| Rule | Source | Exact meaning |
|---|---|---|
| One assignment per lemming | [namida](https://www.lemmingsforums.net/index.php?topic=1050.0) | Each successful skill assignment consumes that target's one use, including repeated same skill; failed assignments do not. |
| One of every skill | [Dullstar](https://www.lemmingsforums.net/index.php?topic=1000.0) | Deliberately substitute one of each original Classic skill in a challenge copy. This forum variant edits supply, not just a cap on original stock. |
| Only one type | [namida](https://www.lemmingsforums.net/index.php?topic=1034.0) | Original inventory stays in force; first successful assignment chooses the single permitted type. |
| Facing one direction | [Clam](https://www.lemmingsforums.net/index.php?topic=1317.0) | Select only a lemming facing that direction at actual assignment time; automatic turns remain permitted. |
| Instant release 99 | [Minim](https://www.lemmingsforums.net/index.php?topic=1038.0) | Fixed rate from start, no later changes. Other usual skill supply remains. |
| Under one minute | [LemSteven](https://www.lemmingsforums.net/index.php?topic=1005.0) | Hard 1,020 simulation ticks for original DOS at 17Hz; no wall-clock frame-rate dependency. |
| Save a specified number | [LemSteven](https://www.lemmingsforums.net/index.php?topic=1383.0) | Actual number, at least native required minimum; claimed target is replay-proven, not asserted as an optimal record. |

Further families: total and distinct skill budgets, maximum repetitions, no-pause and no other assist tools ([WillLem](https://www.lemmingsforums.net/index.php?topic=4746.0)), fixed original release, terrain damage/undamaged variants, no turning, and Lemmings 2 gold with minimum skill uses ([Simon](https://www.lemmingsforums.net/index.php?topic=1223.0)). They need separate, exact engine semantics and native acceptance. The initial policy additionally supports total/type/cap limits and optional no-rewind; no-pause is **not implemented yet**, since replay ticks alone cannot prove pauses didn't occur. Do not conflate Chronicles with 3D Lemmings.

## Verified foundation (27 December 2026)

- Optional immutable rules installed only in a pristine Classic simulation. Original level source fingerprint retained; edited stock/deadline/release rate operate in the challenge copy. Exact assignment probes and all assignment paths including scheduled replay enforce limits; successful assignments alone advance the per-target and skill counters. Challenge disables nuke and extra-skill rewards; optional no-rewind blocks both prepared and direct backward seeks. The unmodified normal game uses no challenge rules or counters.
- Separate rule fingerprint walks canonical skill order and all policy fields, never unordered dictionary/set JSON. Replay verifier starts from exact source identity, replays only accepted real engine commands, validates rule trace, rejects unconsumed/ignored/rejected inputs, forbids bonus and nuke, and requires an actual win with the necessary rescued count. This proves solvability, not human execution without pause/rewind.
- `Classic-catalogue-v1.json`: 34 real verified descriptors, 7 families, all four ranks. Ordinary replay verification also passed for every accepted candidate. Three proposals (Tricky 20 right-only, Fun 8 and Fun 20 instant 99) did not validate against the selected replay and were excluded; that is not a claim that the levels themselves are impossible. No solution commands copied into the catalogue. The source and exact rule hash bind each entry. The catalogue is an undated pool; no active schedule or release yet.
- `ClassicForumChallengeCalendar` selects an immutable ordered catalogue by UTC day, with a release-set epoch and version; repeated existing days must not change when later packs arrive. Ends the finite window without silently wrapping. Result IDs bind date, engine, level, and rule hash. Native test checks both sides of UTC midnight, duplicate IDs, rule fingerprints and actual manifest validity. Nine focused native tests pass. Real proof and build logs remain in Games scratch.

## Integration and release gates

1. Add versioned challenge session envelope and separate local per-profile challenge result/attempt ledger, including UTC event identity, source and rule hashes, successful replay, result, assisted/disqualified markers. Exact same daily identity on all Apple platforms. Never count daily play toward campaign progression, Golden Path, normal leaderboard, aggregate rescue totals, or extra-skill rewards without a separate explicit policy. Never publish solutions by default; optional local practice and shareable proof with user consent. Challenge start must disable standard recovery/save reuse, hints, assists and incompatible controls as applicable; restart truly resets both board/rules and attempt. Preserve ordinary game saves and runtime behavior.

2. Route through existing Play entry and shared game pages, not an external web page. Today card with actual level name, engine badge, explicit rules, target, completion status and source credits link; archive/history, retry and optional practice. Show effective skill inventory, clear spent-target marker for per-lemming cap, proper rescue target/time, locked release controls, explicit restriction feedback and no nuke/bonus. When source conversion is missing, direct to existing import/convert action; never silently replace a level or treat a mismatched port as equivalent. Challenge keyboard, controller, touch, AR and TV controls must share the same authority; no pause/rewind race or hidden alternate input. Pause-free variant must enforce real UI/runtime clocks, interruption policy (system interruptions safely invalidate rated attempt), not trust replay tick counts.

3. Implement analogous typed policy adapters inside actual Lemmings 2 (slots resolve to canonical skill and actual gold result), Chronicles (tool pickup and skill-use semantics distinct) and NeoLemmix (permanent traits, directional and skill IDs), all preserving replay determinism. Curate verified levels from owned data, including Classic expansions, all four games, diverse difficulty, holidays and fan pack only if available and authorised. Every published variant requires real fresh native solution proof; no blind forum-record import. Support optional ruleset-specific allowances only with evidence. No starter-only claim or pretend parity.

4. Verify normal gameplay regressions and legacy checkpoint compatibility, challenge-specific saving, exact successful/blocked input and all platforms using same rule IDs, date boundary, offline operation, catalogue integrity, physical/input QA where accessible. No global submission or public update until actual verified feature and proper user-approved release. Keep pending store review binaries intact.


## Complete board inventory and extended native foundations

[BoardCoverage-2026-12-27.md](BoardCoverage-2026-12-27.md) indexes all 77 distinct board topics, distinguishes specific rules from general discussion and records, and identifies incompatible engines, exact pack/rank versions and multi-level event requirements. Anthology threads still need a per-subchallenge audit: a topic count is not a playable-level count.

Additional Classic rule policies enforce actual successful target-recipient count, genuine direction changes, original collision-terrain provenance (including removals later rebuilt), remaining constructed terrain at completion, a lower safe fall distance, and an explicitly altered rescue threshold. These are independent of the original source fingerprint and preserve old catalogue rule hashes when the extensions are absent. The expanded qualification tool uses only existing local native replay fixtures and re-simulates each candidate; it cannot assert a forum record is achievable on a different engine or that a witnessed bound is globally optimal.

`ClassicForumChallengeRotationSchedule` uses explicit fixed, append-only date periods. Each season contains an ordered independently certified pool; round-robin family interleaving keeps variety. After every entry has appeared a new dated cycle may repeat the pool. A subsequent season can append new entries without remapping any prior date, challenge ID, or leaderboard.

`ClassicForumChallengeSession` is a separate native attempt authority. It starts a pristine, pinned challenge, exposes read-only simulation state, and records only current accepted commands. A checkpoint contains event ID, date, mode, local attempt ID, tick and action log, never a normal campaign slot. Restore replays the exact source through the claimed tick and rejects a wrong event, ignored or forbidden action. Restart resets all rule counters. A finish independently verifies the replay and exact native final state before changing the local challenge ledger. Existing ordinary campaign/result/Golden Path/store code is not invoked by this authority. Frontend integration and application-level save isolation remain separate release gates.

### Individual challenge standings: app/verifier contract

`ClassicForumChallengeLeaderboard` selects an immutable metric policy from each certified event family (e.g. rescues, skill count, distinct types, highest repeat, capped skill, completion ticks, or balanced builders/bashers). Comparisons use native simulation ticks and actual accepted assignments, not client-claimed display time. A leaderboard is bound to UTC day, edition/cycle, exact engine/level/rule identities and ranking revision. Results for the same repeated puzzle on two dates do not meet in the same board. All tied metrics share a competition rank; one participant can retain only their best independently verified score.

No leaderboard upload occurs in this checkout. The local, separate challenge ledger permits an event-specific opt-in; only then can its verified best replay generate a transport request containing the precise event identity, action evidence and a random event-local participant token. It does not contain a profile name, country, Apple/account identifiers, hardware identifiers or ordinary campaign records. A user may opt out of one challenge without touching other events or local play; the former token is retained only as a pending anonymous removal request until an eventual backend acknowledges removal. Re-opt-in cannot submit while a previous removal is pending. Public rows expose only pseudonymous event-specific labels and verified score metrics, not private deletion tokens or raw replays. A future backend must enforce request limits and abuse prevention (including token issuance) separately, deny malformed/cross-event submissions, independently replay the exact approved level/rules, retain one best per valid token and support deletion. Mere random tokens are not anti-Sybil authentication.

Use a separate daily challenge endpoint/store, not the existing normal hosted-ranking or country-rescue paths; source assets must already be authorised/available to the independent verifier, not uploaded from a user's library as part of submission. Keep proof traffic private, discard unneeded server evidence and avoid joining it to ordinary analytics. Add platform-visible opt-in/removal and public score UI only once the native session and backend are both qualified. Replay-only proofs explicitly cannot rank no-pause or no-rewind variants; they need qualified live controls rather than a self-asserted client flag. Practice is local and unranked. No live backend, public score submission, or App Store change has been made.

### Independently certified expanded pool (27 December, 14:33 Brisbane)

- **99** certified Classic DOS event descriptors across **28** rule families and all four original ranks. Original 34/37 requalified exactly, with unchanged source/rule/final-state evidence and original manifest bytes. Added 59/100 expanded and 6/35 targeted recovery successes. All 99 source-plus-rule combinations are distinct. Rejected or unconsumed routes were excluded; this is not proof of impossibility.
- Five independently recovered left-facing-only cases (Fun 11, 18, 28; Tricky 26, 28). Taxing 23 now has a verified fixed-release-rate-40 route saving all 80 lemmings; this is an achievable trial rate, not the forum maximum.
- `Classic-catalogue-v2.json` interleaves all 28 families in the first round and retains every previously certified v1 descriptor unchanged semantically. No solution inputs, original game assets or participant scores are in the catalogue. It is an undated candidate pool until an explicit schedule release is shipped. Multi-level, expansion and alternate-engine challenge adapters, separately verified live assistance policies, exact authored-pack and anthology items remain outstanding.

### Mixed and expansion candidate (27 December, 16:05 Brisbane)

The 336-variant candidate comprises 156 prior mixed entries, 170 Classic
expansion variants and ten named historical Classic/ONML challenges. 25
Chronicles variants are app-native, not historical 3D Lemmings. 60 Holiday
variants use native converted Macintosh-source assets, not Macintosh physics.
The expansion qualification checked 172 existing native completion fixtures.
Ten of 41 sampled historical first-page constraints qualified.

FORUM_MIXED_CHALLENGES=1 stages the existing v1 calendar. The expanded
candidate takes an explicit release-owner UTC cutover day in
FORUM_MIXED_EXPANSIONS_CUTOVER_UTC_DAY (20815–21438). Only choose a day
not published under a prior schedule. All earlier dates, event IDs and
leaderboards are preserved; all 336 unique variants rotate before repeating.
All platforms require the same activation/cutover. Conflicting markers,
invalid cutover or changed manifest bytes fail closed. This is candidate
packaging, not a production rollout.

Native regression verifies ONML Tame 2 (49 saved/2928 ticks), Xmas 1991 #1
(50/4866), Holiday 1993 Flurry 1 (10/1156), and Holiday 1994 Frost 1
(50/3147), matching certified final-state hashes and independent event
records. All four existing engine routes also passed native regression.
See BoardCoverage-2026-12-27.md for source topics and outstanding rules.
No complete 77-topic implementation or worldwide service is claimed.

## Private online-ranking candidate transport (not deployed)

The separate daily ranking namespace is /lemmings-challenges/v1:
- POST /submissions: proof (replayVersion, canonicalChallengeID, utcDay,
  edition, catalogueHash, sourceHash, rulesHash, proofDigest, finalTick,
  typed actionLog); claimSecret (canonical lowercase UUID, per board);
  initials (one to three uppercase ASCII letters); country (ISO alpha-2 or
  explicit JSON null). The authoritative server must choose the exact
  date/edition/source/rule hashes from its approved calendar, reconstruct
  the independently verified engine action log, reject missing assets,
  and compute every score field itself, never trust client counts.
- POST /withdrawals: challengeID and claimSecret, idempotently withdraw and
  tombstone the claim. An in-flight late submission must never resurrect a
  withdrawn claim. Acknowledge only the matching queued operation and
  response (accepted / unchanged / withdrawn / revoked).
- GET /boards/{challengeID} worldwide, and /boards/{challengeID}/country/{ISO}
  for separately ranked country boards. The same explicit 248-code ISO list
  as Felt or Flight excludes IL. No region, location, account or profile
  inference. Global rows remain eligible with country=null. Public rows
  contain only rank, opaque board-local token, initials, optional country
  and engine-specific verified result metrics; never return replay data or
  deletion secrets. Equal metric tuples share competition rank.

The private local candidate client persists consent separately from rescue
counts, captures only new verified daily completions after opt-in, holds
first evidence until initials/country are explicitly selected, then queues
all new eligible proof-only submissions automatically. No retroactive bulk
score uploads. Country is optional. Queue retries are idempotent, existing
claims are board-local, withdrawal survives restart and blocks submission
until acknowledged; opt-out immediately clears unsent evidence and identity.
The private JSON outbox disallows stale consent backup fallback; a corrupt
outbox fails closed. It is excluded from backup and is not cloud-shared.

There is deliberately no URLSession, remote endpoint/base URL or live
score submission. Candidate-gated first-launch consent and first verified
finish initials/country selection use the actual shared native Mac and
mobile menu paths; there is always a private-play or later choice. Public
worldwide and separately ranked country views accept a typed board response
of {challengeID, standings:[{rank, anonymousEntrantID, initials, country,
score:{engine, metrics}}]}; country views reject worldwide-rank reuse.
Production menus show explicitly unavailable standings until a qualified
service is configured. Test fixtures are not public rows.
Remote endpoint deployment, independent server replay qualification,
physical platform UI/interaction QA, tvOS cache-eviction durable secret
recovery, deletion and abuse/privacy QA remain release gates. No person
is automatically opted in.

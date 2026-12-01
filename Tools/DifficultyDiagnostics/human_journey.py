"""Build a community-anchored journey; replay complexity is not human difficulty.

Redux provides an ordinal reference, not equal-sized difficulty measurements.
Classic counterparts remain different variants. Replay-backed fan placements
use explicit uncertainty bounds and remain candidates for human review.
"""
from __future__ import annotations
import argparse
import collections
import hashlib
from itertools import zip_longest
import json
import math
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / 'Artifacts/LearningJourney'
REFERENCE = ROOT / 'Content/NeoLemmix/levels/Lemmings_Redux'
SOURCE = 'https://www.lemmingsforums.net/index.php?topic=4374.0'
RANKS = ['Gentle', 'Quirky', 'Zany', 'Manic', 'Lunatic']
BASIC = {'climber', 'floater', 'bomber', 'blocker', 'builder', 'basher', 'miner', 'digger'}
POLICY = 'teaching-curriculum-3'
VERSION = 'learning-30'
MAINLINE_PACKS = {'lemmings-LEVEL-120', 'ohNoMoreLemmings-DLVEL-100',
                  'ohYesMoreLemmings-OHYES-60'}
# An explicit counterpart with a changed title, not a fuzzy fan-level match.
ALIASES = {'ataskforbombers': 'ataskforblockersandbombers'}


def read(path):
    return json.loads(path.read_text())


def write(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + '\n')


def key(row):
    return json.dumps(row.get('identity', row.get('entry', {}).get('identity')), sort_keys=True)


def normalized(title):
    return re.sub('[^a-z0-9]', '', title.lower())


def redux_reference(root=REFERENCE):
    result = []
    for rank_index, rank in enumerate(RANKS):
        folder = root / rank
        names = [line.strip()[6:] for line in (folder / 'levels.nxmi').read_text().splitlines()
                 if line.strip().startswith('LEVEL ')]
        for index, name in enumerate(names):
            data = (folder / name).read_bytes()
            values, skills = {}, {}
            in_skills = False
            for line in data.decode('utf-8-sig').splitlines():
                parts = line.strip().split(maxsplit=1)
                if not parts or parts[0].startswith('#'):
                    continue
                if parts[0] == '$SKILLSET':
                    in_skills = True
                elif parts[0] == '$END':
                    in_skills = False
                elif len(parts) == 2:
                    if in_skills:
                        skills[parts[0].lower()] = int(parts[1])
                    elif parts[0] in ('TITLE', 'AUTHOR', 'ID', 'LEMMINGS', 'SAVE_REQUIREMENT', 'MAX_SPAWN_INTERVAL', 'TIME_LIMIT'):
                        values[parts[0]] = parts[1]
            result.append({'reference': rank + '/' + name, 'rank': rank, 'rankIndex': rank_index,
                           'number': index + 1, 'ordinal': rank_index * 32 + index + 1,
                           'title': values['TITLE'], 'author': values.get('AUTHOR'), 'sourceURL': SOURCE,
                           'sha256': hashlib.sha256(data).hexdigest(), 'skills': skills,
                           'population': int(values['LEMMINGS']), 'required': int(values['SAVE_REQUIREMENT']),
                           'spawnInterval': int(values.get('MAX_SPAWN_INTERVAL', 4)),
                           'timeLimitSeconds': int(values['TIME_LIMIT']) if 'TIME_LIMIT' in values else None})
    assert len(result) == 160 and len({r['reference'] for r in result}) == 160
    return result


def replay_digest(replay):
    # Match JSONEncoder [.prettyPrinted, .sortedKeys], including empty objects
    # and escaped slashes. Verified against the native encoder's entire corpus.
    encoded = json.dumps(replay, indent=2, separators=(',', ' : '), sort_keys=True, ensure_ascii=False).replace('/', '\\/')
    encoded = re.sub(r'(?m)^(\s*[^\n]* : )(\{\}|\[\])',
                     lambda m: m[1] + m[2][0] + '\n\n' + re.match(r' *', m[1])[0] + m[2][1], encoded)
    return hashlib.sha256(encoded.encode()).hexdigest()


def valid_witness(row, replay):
    expected = (replay or {}).get('expected', {})
    return bool(replay and row['profile']['key']['replayRevision'].removeprefix('SHA256 digest: ') == replay_digest(replay)
                and expected.get('didWin') and expected.get('ticks', 0) > 0
                and replay.get('initialStateHash') == row.get('initialHash')
                and not replay.get('sourceRules')
                and all((0 if e.get('afterTick') else 1) <= e['tick'] <= expected['ticks'] for e in replay['events']))


def solution_context(row, replay, resource, quota=None):
    """Keep execution, spare resources and unknown discovery separate."""
    quota_tick = quota.get('firstQuotaTick') if quota else None
    def before_quota(event):
        return quota_tick is None or event['tick'] < quota_tick or event['tick'] == quota_tick and not event.get('afterTick')
    events = sorted((e for e in replay['events'] if before_quota(e)), key=lambda e: (e['tick'], e.get('afterTick', False)))
    relevant_sequences = {index for index, event in enumerate(replay['events']) if before_quota(event)}
    assignments = [e for e in events if 'assign' in e['action']]
    counts = collections.Counter(e['action']['assign']['skill'] for e in assignments)
    workers = collections.defaultdict(list)
    for e in assignments:
        action = e['action']['assign']; workers[action['lemmingID']].append(action['skill'])
    changes = sum(sum(a != b for a, b in zip(chain, chain[1:])) for chain in workers.values())
    skills = resource['skills']
    spare = {skill: skills.get(skill, 0) - count for skill, count in counts.items()}
    # 99 skills is effectively unrestricted in the Classic level format.
    finite = [skill for skill in counts if skills.get(skill, 0) < 99]
    exhausted = [skill for skill in finite if spare[skill] == 0]
    ticks = replay['expected']['ticks']
    useful_ticks = quota_tick if quota_tick is not None else ticks
    deadline = resource['timeLimitTicks'] or None
    precision = row['profile'].get('precision') or {}
    burst = max((sum(e['tick'] <= other['tick'] < e['tick'] + 34 for other in assignments)
                 for e in assignments), default=0)
    per_tick = collections.Counter(e['tick'] for e in assignments)
    per_second = max((sum(e['tick'] <= other['tick'] < e['tick'] + 17 for other in assignments)
                      for e in assignments), default=0)
    distinct_workers = max((len({other['action']['assign']['lemmingID'] for other in assignments
                                if e['tick'] <= other['tick'] < e['tick'] + 17})
                            for e in assignments), default=0)
    rate = resource['releaseRate']
    minimum_rate = resource.get('minimumReleaseRate', min(99, max(0, rate)))
    hatch_ticks = 4 + (99 - min(99, max(0, rate))) // 2
    available = [count for count in skills.values() if count > 0]
    source_scarcity = (1 - min(20, sum(available) / max(1, len(available))) / 20) * 65 + sum(count <= 2 for count in available) / max(1, len(available)) * 35
    if quota:
        assert counts == {skill: skills.get(skill, 0) - remaining for skill, remaining in quota['toolsRemainingAtQuota'].items()
                          if skills.get(skill, 0) > remaining}, 'Recorded commands disagree with native successful tool use before quota'
    return {'assignments': len(assignments), 'workers': len(workers), 'jobChanges': changes,
            'usedSkills': dict(sorted(counts.items())), 'spareUsedSkills': spare,
            'exhaustedUsedSkills': exhausted, 'peakAssignmentsInTwoSeconds': burst,
            'peakAssignmentsPerTick': max(per_tick.values(), default=0),
            'ticksWithMultipleAssignments': sum(count > 1 for count in per_tick.values()),
            'peakAssignmentsPerSecond': per_second, 'peakDistinctWorkersPerSecond': distinct_workers,
            'availableSkillTypes': sum(count > 0 for count in skills.values()),
            'totalAvailableSkills': sum(min(99, max(0, count)) for count in skills.values()),
            'scarceAvailableSkills': sorted(skill for skill, count in skills.items() if 0 < count <= 2),
            'usedSkillUtilisation': {skill: counts[skill] / max(1, skills.get(skill, 0)) for skill in sorted(counts)},
            'sourceToolScarcity': round(source_scarcity, 3),
            'assignmentDemandEvidence': 'Native-verified successful assignments before the rescue quota' if quota else 'Recorded witness commands; quota timing is unmeasured',
            'population': resource['population'], 'required': resource['required'],
            'allowedLosses': resource['population'] - resource['required'],
            'savedAboveRequirement': replay['expected']['saved'] - resource['required'],
            'rescueFraction': resource['required'] / max(1, resource['population']),
            'startingReleaseRate': rate, 'initialHatchIntervalSeconds': hatch_ticks / 17,
            'minimumReleaseRate': minimum_rate, 'maximumReleaseRate': resource.get('maximumReleaseRate', 99),
            'slowestHatchIntervalSeconds': (4 + (99 - minimum_rate) // 2) / 17,
            'canSlowReleaseBelowStartingRate': minimum_rate < rate,
            'hatchCount': resource.get('hatchCount'),
            'completionSeconds': ticks / 17,
            'firstQuotaTick': quota_tick, 'quotaTimingVerified': quota_tick is not None,
            'remainingSeconds': (deadline - useful_ticks) / 17 if deadline else None,
            'remainingSecondsAtReplayEnd': (deadline - ticks) / 17 if deadline else None,
            'timingProbeComplete': precision.get('completed', False),
            'probedAssignments': sum(action['sequence'] in relevant_sequences for action in precision.get('actions', [])),
            'narrowActions': sum(sequence in relevant_sequences for sequence in row['profile'].get('criticalActions', [])),
            'spatialToleranceMeasured': bool(precision.get('selectionOutcomes')),
            'discoveryDifficulty': 'unknown from replay',
            'replayRevision': row['profile']['key']['replayRevision']}


def risks(context):
    result = []
    if not context['timingProbeComplete']:
        result.append('incomplete timing probes')
    if not context['spatialToleranceMeasured']:
        result.append('spatial tolerance unmeasured')
    if context['narrowActions']:
        result.append('narrow measured timing')
    if context['remainingSeconds'] is not None and context['remainingSeconds'] < 30:
        result.append('less than 30 seconds spare on the witness')
    if context['exhaustedUsedSkills']:
        result.append('witness exhausts at least one used skill')
    if context['peakAssignmentsInTwoSeconds'] >= 4:
        result.append('four or more assignments within two seconds')
    return result


def variant_differences(resource, reference, context):
    result = ['Classic mechanics differ from NeoLemmix; title correspondence is not variant equivalence']
    if resource['population'] != reference['population']:
        result.append('different population')
    if resource['required'] / max(1, resource['population']) != reference['required'] / reference['population']:
        result.append('different rescue fraction')
    if any(resource['skills'].get(s, 0) != reference['skills'].get(s, 0) for s in BASIC):
        result.append('different skill inventory')
    if resource['timeLimitTicks'] and reference['timeLimitSeconds'] is None:
        result.append('Classic retains a time limit')
    if 'bomber' in context['usedSkills']:
        result.append('Classic bomber countdown needs additional execution review')
    return result


def counterpart_review_reasons(resource, reference, context):
    """Materially harder variants cannot inherit the reference's position."""
    result = []
    if context['rescueFraction'] > reference['required'] / reference['population'] + .10:
        result.append('Classic rescue fraction exceeds Redux by more than ten percentage points')
    scarce = [skill for skill in context['usedSkills']
              if min(99, resource['skills'].get(skill, 0)) < min(99, reference['skills'].get(skill, 0))]
    if scarce:
        result.append('Classic has fewer available solution skills than Redux: ' + ', '.join(sorted(scarce)))
    return result


def review_approved(review, row, context, references):
    """A review must identify the exact variant and an ordinary human solution."""
    if review.get('status') != 'approved' or not review.get('reviewer') or not review.get('sourceURL', '').startswith('https://'):
        return False
    if review.get('sourceRevision') != row['entry']['sourceRevision'] or review.get('replayRevision') != context['replayRevision']:
        return False
    if not review.get('ordinarySolution') or not review.get('discoveryNotes') or not review.get('resourceNotes'):
        return False
    lower = references.get(review.get('afterReference'))
    upper = references.get(review.get('beforeReference'))
    return bool(lower and upper and 0 < upper['ordinal'] - lower['ordinal'] <= 4
                and review.get('hiddenInformation') is False)


def distance(a, b):
    # Compare the demands of actual routes, not rescue percentage or stock alone.
    value = sum(weight * abs(math.log1p(a[k]) - math.log1p(b[k])) for k, weight in
                [('assignments', 1.4), ('workers', .8), ('jobChanges', 1.2),
                 ('peakAssignmentsInTwoSeconds', 1.0), ('narrowActions', 1.0)])
    value += .45 * len(set(a['usedSkills']) ^ set(b['usedSkills']))
    def pressure(c):
        scarcity = sum(n / max(1, n + max(0, c['spareUsedSkills'][skill]))
                       for skill, n in c['usedSkills'].items()) / max(1, len(c['usedSkills']))
        # A high quota matters more when the recorded route has little recovery room.
        rescue = c['rescueFraction'] / (1 + c['savedAboveRequirement'])
        crowd = min(1, c['peakAssignmentsInTwoSeconds'] / 6) / max(.2, c['initialHatchIntervalSeconds'])
        return scarcity, rescue, crowd
    value += sum(abs(x-y)*w for x,y,w in zip(pressure(a), pressure(b), [.8, .5, .3]))
    return value


def estimate(context, anchors):
    nearest = sorted(anchors, key=lambda a: (distance(context, a['context']), a['reference']['ordinal']))[:5]
    weighted = sorted([(a['placement']['position'], 1 / (.2 + distance(context, a['context']))**2)
                       for a in nearest])
    def quantile(fraction):
        total = sum(w for _, w in weighted); accumulated = 0
        for position, weight in weighted:
            accumulated += weight
            if accumulated >= fraction * total: return position
        return weighted[-1][0]
    centre = quantile(.6)
    # Discovery is not measured. Leave room after the references for uncertain
    # routes, rather than calling a short replay an easy puzzle.
    uncertainty = 15 + (10 if not context['timingProbeComplete'] else 0)
    value = min(800, max(40, centre + uncertainty))
    lower, upper = max(35, quantile(.1) - uncertainty), min(850, quantile(.9) + uncertainty)
    return value, min(lower, value), max(upper, value), nearest


def stage(value):
    return 'Fun' if value < 180 else 'Intermediate' if value < 360 else 'Difficult' if value < 600 else 'Expert'


def seasonal(row):
    metadata = row['entry']['identity']['packID'] + ' ' + row['entry']['packNameSnapshot']
    return bool(re.search(r'xmas|christmas|holiday', metadata, re.I))


def official_rank_floor(row):
    # Retail rank is a conservative floor for unmatched official variants.
    rank = (row['profile'].get('sourceRank') or '').lower().split(' ')[0]
    return {'fun': 0, 'tame': 0, 'tricky': 180, 'crazy': 600, 'taxing': 360,
            'wild': 600, 'wicked': 600, 'mayhem': 600, 'havoc': 600}.get(rank, 360)


def teaching_floor(entry):
    """Protect practice from retail puzzle ranks, including Redux counterparts."""
    identity = entry['identity']
    pack, level = identity['packID'], identity['levelID']
    if pack == 'fan:lldb-547' and level == 'Ji Hoon Heaven 1.DAT#5':
        return 0  # Owner-confirmed Cellbash lesson.
    parts = level.split(':')
    if pack == 'lemmings-LEVEL-120' and len(parts) > 1:
        if level == '37:Tricky:8:4:7': return 345
        if level == '74:Taxing:15:0:1': return 355
        if parts[1] == 'Fun':
            return 0 if int(parts[0]) in [0, 1, 2, 3, 4, 5, 6, 18, 24] else 180
        return {'Tricky': 360, 'Taxing': 480, 'Mayhem': 600}.get(parts[1], 600)
    if pack == 'ohNoMoreLemmings-DLVEL-100' and len(parts) > 1:
        return {'Tame': 0, 'Crazy': 360, 'Wild': 420, 'Wicked': 600, 'Havoc': 600}.get(parts[1], 600)
    if pack == 'ohYesMoreLemmings-OHYES-60':
        return 600
    return 180


def early_pressure_warnings(context):
    """Reasons to defer an uncertain route, not proof that its demands are necessary."""
    warnings = []
    types = len(context['usedSkills'])
    near_full = context['rescueFraction'] >= .9
    exhausted = len(context['exhaustedUsedSkills'])
    scarce = len(context['scarceAvailableSkills'])
    if near_full and types >= 3 and exhausted >= 2:
        warnings.append('near-full rescue with several exhausted used skill stocks')
    if near_full and context['jobChanges'] >= 3:
        warnings.append('near-full rescue with repeated worker skill changes')
    if near_full and context['narrowActions'] >= 2:
        warnings.append('near-full rescue with multiple measured narrow actions')
    if context['remainingSeconds'] is not None and context['remainingSeconds'] < 30 and types >= 3 and exhausted:
        warnings.append('little deadline margin with combined skills and exhausted stock')
    if context['minimumReleaseRate'] >= 75 and ((context.get('hatchCount') or 0) > 1 or context['rescueFraction'] >= .8 or scarce):
        warnings.append('fast minimum release rate with no slower crowd-management option')
    if (context.get('hatchCount') or 0) >= 2 and (types >= 3 or context['peakDistinctWorkersPerSecond'] >= 2) and (context['rescueFraction'] >= .75 or exhausted):
        warnings.append('multiple hatches with combined work and little rescue or tool margin')
    if (context['peakAssignmentsPerTick'] >= 2 or context['peakAssignmentsPerSecond'] >= 3) and (near_full or exhausted or context['narrowActions']):
        warnings.append('dense assignment workload with limited recovery margin')
    if context['totalAvailableSkills'] <= 8 and context['availableSkillTypes'] >= 2 and (context['rescueFraction'] >= .8 or context['minimumReleaseRate'] >= 50):
        warnings.append('very few tools with high rescue or release pressure')
    return warnings


def pressure_dimensions(context):
    """Comparable pressure axes for transition ordering, not a discovery score."""
    return [context['rescueFraction'] * 100,
            context['sourceToolScarcity'],
            context['minimumReleaseRate'],
            max(0, (context.get('hatchCount') or 1) - 1) * 100 / 3,
            min(100, max(0, context['peakAssignmentsPerTick'] - 1) * 35
                + max(0, context['peakAssignmentsPerSecond'] - 1) * 10),
            min(100, context['jobChanges'] * 10),
            min(100, context['narrowActions'] * 25),
            max(0, 120 - context['remainingSeconds']) * 100 / 120 if context['remainingSeconds'] is not None else 0]


def apply_teaching_plan(selected, candidates, contexts, resources, references):
    """Pin generous practice before puzzles; never infer easy discovery from clicks."""
    # A teaching boundary must not rewrite a human review's certified bounds.
    selected = [item for item in selected if item['placement']['basis'] not in ['reviewedFan', 'reviewedVariant']
                or item['placement']['position'] >= teaching_floor(item['row']['entry'])]
    plan = read(OUT / 'teaching-plan.json')['lessons']
    by_id = {key(item['row']): item for item in selected}
    for lesson in plan:
        ident = key(lesson)
        assert ident in candidates, f'Missing teaching source or exact winning route: {lesson["title"]}'
        row, context, source = candidates[ident], contexts[ident], resources[ident]
        assert row['entry']['sourceRevision'] == lesson['sourceRevision']
        assert context['replayRevision'] == lesson['replayRevision']
        assert row['official'] and not seasonal(row)
        assert source['interactiveVisibility'] and all(v['visibleFraction'] >= .2 for v in source['interactiveVisibility'])
        if lesson['phase'] in ['simplePractice', 'openPractice']:
            assert context['rescueFraction'] <= .75 and context['savedAboveRequirement'] > 0
            assert all(source['skills'].get(s, 0) >= 20 for s in BASIC)
            assert all(v > 0 for v in context['spareUsedSkills'].values())
        if lesson['phase'] == 'simplePractice':
            assert len(context['usedSkills']) <= 2 and context['jobChanges'] == 0
            assert context['narrowActions'] == 0 and context['peakAssignmentsInTwoSeconds'] <= 3
        if lesson['phase'] == 'openPractice':
            assert source['releaseRate'] == 1 and context['rescueFraction'] == .5
        if lesson['phase'] == 'combinations':
            assert all(source['skills'].get(s, 0) >= 20 for s in context['usedSkills'])
        if lesson['phase'] == 'bridgePractice':
            assert set(context['usedSkills']) == {'builder'} and context['jobChanges'] == 0
            assert context['narrowActions'] == 0 and context['peakAssignmentsInTwoSeconds'] <= 2
            assert context['spareUsedSkills']['builder'] >= 4 and context['savedAboveRequirement'] > 0
            assert context['rescueFraction'] <= .8 and context['remainingSeconds'] >= 60
        item = by_id.get(ident)
        if item is not None and item.get('reportedWall'):
            continue  # Negative player feedback overrides an older teaching-plan placement.
        if item is None:
            reference = next((r for r in references.values()
                              if normalized(r['title']) == normalized(lesson['title'])), references['Gentle/Just_dig!.nxlv'])
            item = {'row': row, 'context': context, 'reference': reference, 'variantDifferences': []}
            selected.append(item)
        previous = item.get('placement', {})
        value = lesson['position']
        item['placement'] = dict(basis='teachingCurriculum', reference=item['reference']['reference'],
            sourceURL=SOURCE, sourceRevision=lesson['sourceRevision'], replayRevision=lesson['replayRevision'],
            position=value, lower=value, upper=value, adjustment=lesson['reason'],
            previousBasis=previous.get('basis'), previousPosition=previous.get('position'))
        item['teaching'] = lesson
    for item in selected:
        placement = item['placement']
        item['tiePosition'] = placement['position']
        pressure = early_pressure_warnings(item['context']) if not item.get('teaching') and placement['basis'] not in ['reviewedFan', 'reviewedVariant'] else []
        floor = max(teaching_floor(item['row']['entry']), 600 + min(100, 15 * (len(pressure) - 1)) if pressure else 0)
        if placement['position'] < floor:
            previous = placement.copy()
            placement.update(position=floor, upper=max(floor, placement['upper']))
            if placement['basis'] != 'solutionEstimate':
                placement.update(lower=floor, upper=floor,
                    basis='userPlaytest' if previous['basis'] == 'userPlaytest' else 'teachingCurriculum')
            placement.update(previousBasis=previous['basis'], previousPosition=previous['position'],
                adjustment=previous.get('adjustment', '') + ' Teaching policy: restricted puzzle ranks follow generous practice; Redux position cannot bypass this boundary.')
        if pressure:
            placement['pressureWarnings'] = pressure
    # Recheck bridges against the final teaching order, after practice moved earlier.
    return [item for item in selected if item['placement']['basis'] != 'reviewedFan'
            or fills_reviewed_gap(item, selected)]


def fills_reviewed_gap(item, selected):
    """Admit a fan bridge only inside a real gap, within its reviewed bounds."""
    official = sorted((r for r in selected if r['row']['official']),
                      key=lambda r: r['placement']['position'])
    placement = item['placement']
    return any(right['placement']['position'] - left['placement']['position'] > 10
               and left['placement']['position'] <= placement['lower']
               and placement['upper'] <= right['placement']['position']
               and set(item['context']['usedSkills']) <= set().union(
                   *(set(r['context']['usedSkills']) for r in official
                     if r['placement']['position'] <= left['placement']['position']))
               for left, right in zip(official, official[1:]))


def apply_course_plan(selected):
    """Apply the reviewed whole-course order, including deliberate recovery lessons."""
    course = read(OUT / 'course-plan.json')
    by_id = {key(item['row']): item for item in selected}
    chapters = {chapter['id']: chapter for chapter in course['chapters']}
    entries = course['lessons']
    assert len(entries) == len({key(entry) for entry in entries})
    result = []
    visited_chapters = set()
    for lesson in entries:
        assert key(lesson) in by_id, f'Missing reviewed course lesson: {lesson["title"]}'
        item = by_id[key(lesson)]
        assert item['row']['entry']['sourceRevision'] == lesson['sourceRevision']
        assert item['context']['replayRevision'] == lesson['replayRevision']
        assert item['context']['quotaTimingVerified'], f'Missing native quota timing: {lesson["title"]}'
        chapter = chapters[lesson['chapter']]
        assert set(chapter['requires']) <= visited_chapters
        assert chapter['start'] <= lesson['position'] <= chapter['end'], (
            f"{lesson['title']} at {lesson['position']} falls outside chapter {chapter['id']} "
            f"({chapter['start']} to {chapter['end']})")
        assert lesson['role'] in {'introduction', 'practice', 'recovery', 'challenge'}
        assert lesson['reason'].strip()
        assert lesson['position'] >= teaching_floor(item['row']['entry'])
        if item.get('reportedWall'):
            assert lesson['position'] >= item['reportedWall']['minimumDemand'], f'Player wall moved too early: {lesson["title"]}'
        placement = item['placement']
        previous = placement.copy()
        placement.update(position=lesson['position'], lower=lesson['position'], upper=lesson['position'],
            basis='userPlaytest' if placement['basis'] == 'userPlaytest' else 'teachingCurriculum',
            adjustment=lesson['reason'], comparisonPlacement=previous,
            courseChapter=lesson['chapter'], learningRole=lesson['role'])
        item['course'] = lesson
        item['chapter'] = chapters[lesson['chapter']]
        result.append(item)
        visited_chapters.add(lesson['chapter'])
    # New estimates remain review candidates until a course role and transition are authored.
    return result


def apply_seasonal_plan(selected, candidates, contexts):
    """Include the owner's seasonal scope without claiming a human difficulty review."""
    course = read(OUT / 'seasonal-plan.json')
    original = selected[:]
    prefix = course['preservedOpening']
    opening = [item['row']['entry']['identity'] for item in original[:len(prefix)]]
    for slot, (expected, found) in enumerate(zip_longest(prefix, opening), 1):
        assert expected == found, f'Protected opening differs at slot {slot}. Expected {expected}, found {found}.'
    chapters = {chapter['id']: chapter for chapter in read(OUT / 'course-plan.json')['chapters']}
    by_id = {key(item['row']): item for item in original}
    for lesson in course['lessons']:
        ident = key(lesson)
        assert ident not in by_id and ident in candidates, f'Missing seasonal source: {lesson["title"]}'
        row, context = candidates[ident], contexts[ident]
        assert row['official'] and seasonal(row)
        assert row['entry']['sourceRevision'] == lesson['sourceRevision']
        assert context['replayRevision'] == lesson['replayRevision'] and context['quotaTimingVerified']
        chapter = chapters[lesson['chapter']]
        assert chapter['start'] <= lesson['position'] <= chapter['end']
        assert lesson['position'] > original[len(prefix) - 1]['placement']['position']
        assert lesson['humanReviewPending'] is True and lesson['reason'].strip()
        if row['entry']['identity']['levelID'].split(':')[1] in ['Blizzard', 'Hail']:
            assert lesson['position'] >= chapters['advanced-routes']['start']
        reference = min(original, key=lambda item: distance(context, item['context']))['reference']
        item = {'row': row, 'context': context, 'reference': reference, 'variantDifferences': [
            'Exact Classic seasonal source; Redux is comparison evidence only.',
            'Owner requested all unique Xmas/Holiday puzzles. Human discovery and placement remain unmeasured.'],
            'placement': {'basis': 'seasonalCurriculum', 'sourceURL': SOURCE,
                'sourceRevision': lesson['sourceRevision'], 'replayRevision': lesson['replayRevision'],
                'position': lesson['position'], 'lower': lesson['position'], 'upper': lesson['position'],
                'reference': reference['reference'], 'adjustment': lesson['reason'],
                'humanReviewPending': True, 'courseChapter': lesson['chapter'], 'learningRole': lesson['role']},
            'course': lesson, 'chapter': chapter}
        by_id[ident] = item
    result = sorted(by_id.values(), key=lambda item: item['placement']['position'])
    assert result[:len(prefix)] == original[:len(prefix)], 'The tested opening changed'
    return result


def course_transition_review(plan):
    """Expose every transition and its earlier rehearsals without claiming human playtests."""
    rows = plan['lessons']
    result = []
    for index, lesson in enumerate(rows):
        axes = lesson['humanPressureAxes']
        earlier = rows[:index]
        previous = earlier[-1]['humanPressureAxes'] if earlier else dict.fromkeys(axes, 0)
        rises = {axis: round(max(0, value - previous[axis]), 3) for axis, value in axes.items()}
        # A single high-pressure tutorial is not repeated practice of that pressure.
        practised = {axis: sorted((row['humanPressureAxes'][axis] for row in earlier), reverse=True)[1]
                     if len(earlier) >= 2 else 0 for axis in axes}
        new = sorted(axis for axis, value in axes.items() if value > practised[axis] + 20)
        skills = set(lesson['context']['usedSkills'])
        def preparation_cost(pair):
            i, row = pair
            overlap = len(skills & set(row['context']['usedSkills'])) / max(1, len(skills))
            distance = sum(abs(axes[axis] - row['humanPressureAxes'][axis]) for axis in sorted(axes))
            return (-overlap, distance, index - i)
        candidates = sorted(enumerate(earlier), key=preparation_cost)
        examples = [{'step': i + 1, 'identity': row['identity'], 'level': row['level']}
                    for i, row in candidates[:3]]
        if index >= 30:
            assert len(new) <= 2, f'Too many new pressure peaks at once: {lesson["level"]}: {new}'
            assert sum(rise > 30 for rise in rises.values()) <= 2, f'Compound pressure jump before {lesson["level"]}: {rises}'
        result.append({'step': index + 1, 'identity': lesson['identity'], 'level': lesson['level'],
            'chapter': lesson['courseChapter']['id'], 'role': lesson['learningRole'],
            'goal': lesson['courseChapter']['goal'], 'placementReason': lesson['placementReason'],
            'preparationExamples': examples, 'pressureRises': rises, 'newPressurePeaks': new,
            'pressureAxes': axes, 'quotaTimingVerified': lesson['context']['quotaTimingVerified'],
            'discoveryAssessment': 'Seasonal placement is provisional; human discovery remains unmeasured'
                if lesson['placement']['basis'] == 'seasonalCurriculum' else
                'Editorial chapter and role; novice discovery remains unmeasured'})
    return result


def course_review_document(manifest, plan):
    return {'version': 'course-review-1', 'journeyVersion': manifest['version'],
        'meaning': 'A complete editorial review with measured pressure and earlier practice examples. Course positions are ordinal. Small numerical position gaps do not prove human difficulty. Novel discovery and special pacing remain explicit human validation gaps.',
        'chapters': read(OUT / 'course-plan.json')['chapters'], 'lessons': course_transition_review(plan)}


def seasonal_coverage(manifest):
    """Account for every official seasonal source, with exact-state duplicate evidence."""
    course = read(OUT / 'seasonal-plan.json')
    audit = read(ROOT / 'Artifacts/ClassicProgression/audit.json')
    rows = {key(row): row for row in audit}
    selected = {key(lesson): lesson for lesson in manifest['lessons']}
    aliases = {key(alias): alias for alias in course['exactStateAliases']}
    proofs = {key(proof): proof for proof in read(OUT / 'seasonal-native-validation.json')}
    coverage = []
    for row in audit:
        if not row['official'] or not seasonal(row):
            continue
        ident = key(row)
        represented = row['entry']['identity'] if ident in selected else aliases[ident]['representedBy']
        canonical = rows[key({'identity': represented})]
        assert key(canonical) in selected and canonical['initialHash'] == row['initialHash']
        proof = proofs[ident]
        assert proof['passed'] and proof['sourceRevision'] == row['entry']['sourceRevision']
        assert proof['replayRevision'] == row['profile']['key']['replayRevision']
        coverage.append({'identity': row['entry']['identity'], 'title': row['entry']['levelNameSnapshot'],
            'sourceRevision': row['entry']['sourceRevision'], 'representedBy': represented,
            'initialStateHash': row['initialHash'], 'nativeReplayPassed': True,
            'step': next(i + 1 for i, lesson in enumerate(manifest['lessons']) if key(lesson) == key(canonical)),
            'humanReviewPending': True})
    return {'journeyVersion': manifest['version'], 'sourceEntries': len(coverage),
            'uniqueSeasonalSourcesAdded': len(course['lessons']), 'exactStateAliases': len(aliases),
            'meaning': 'Every source has an exact native winning replay. Alias sources share the complete initial simulation state. Human difficulty remains unmeasured.',
            'levels': coverage}


def build(pool, witnesses, resources, reference, reviews):
    additions = read(OUT / 'required-additions.json')
    required = {key(r) for r in additions}
    required_candidates = {}
    resource_by_id = {key(r): r for r in resources}
    exclusions = read(ROOT / 'Resources/Progression/exclusions.json')
    excluded = {key(r) for r in exclusions}
    references = {r['reference']: r for r in reference}
    quota_proofs = {key(proof): proof for proof in read(OUT / 'native-replay-validation.json')
                    if proof['passed'] and proof.get('firstQuotaTick') is not None}
    rejected = {(key(r), r['sourceRevision'], r['replayRevision']) for r in read(OUT / 'replay-rejections.json')}
    by_title = collections.defaultdict(list)
    contexts, candidates, pending, selected, variant_holds = {}, {}, [], [], {}
    reviewed_bridges = []
    for row in pool:
        ident = key(row)
        witness = witnesses.get(row['profile']['key']['replayRevision']) or witnesses.get(row.get('initialHash'))
        source = resource_by_id.get(ident)
        if (ident, row['entry']['sourceRevision'], row['profile']['key']['replayRevision']) in rejected:
            pending.append({'identity': row['entry']['identity'], 'title': row['entry']['levelNameSnapshot'],
                            'status': 'exact native replay failed; retained in replay-rejections.json'})
            continue
        if ident in excluded or not source or source['sourceRevision'] != row['entry']['sourceRevision'] or not valid_witness(row, witness):
            pending.append({'identity': row['entry']['identity'], 'title': row['entry']['levelNameSnapshot'],
                            'status': 'excluded or missing exact source/winning replay evidence'})
            continue
        proof = quota_proofs.get(ident)
        if proof and (proof['sourceRevision'] != row['entry']['sourceRevision']
                      or proof['replayRevision'] != row['profile']['key']['replayRevision']):
            proof = None
        context = solution_context(row, witness, source, proof)
        if any(value < 0 for value in context['spareUsedSkills'].values()):
            pending.append({'identity': row['entry']['identity'], 'title': row['entry']['levelNameSnapshot'],
                            'status': 'replay assignment count exceeds inventory; successful-input audit required'})
            continue
        if ident in required:
            required_candidates[ident] = (row, context)
            continue
        contexts[ident], candidates[ident] = context, row
        if row['official'] and not seasonal(row):
            by_title[normalized(row['entry']['levelNameSnapshot'])].append(row)
    matched = set()
    for anchor in reference:
        title = ALIASES.get(normalized(anchor['title']), normalized(anchor['title']))
        options = by_title.get(title, [])
        if len(options) != 1:
            continue
        row = options[0]; ident = key(row); context = contexts[ident]
        if ident in matched:
            continue
        hold = counterpart_review_reasons(resource_by_id[ident], anchor, context)
        visibility = resource_by_id[ident].get('interactiveVisibility')
        if visibility is None or any(v['visibleFraction'] < .2 for v in visibility):
            hold.append('Initial exit/trap visibility is missing or mostly concealed')
        if hold:
            variant_holds[ident] = hold
            continue
        matched.add(ident)
        # Keep the community's ordering, not a ranking of polished replay clicks.
        # The first seven reference positions are explicit basic teaching levels.
        value = anchor['ordinal'] * 5.0
        selected.append({'row': row, 'context': context, 'reference': anchor,
                         'placement': {'basis': 'reduxClassicCounterpart', 'reference': anchor['reference'],
                                       'sourceURL': SOURCE, 'position': value, 'lower': max(0, value - 10),
                                       'upper': min(1000, value + 10), 'sourceRevision': row['entry']['sourceRevision'],
                                       'replayRevision': context['replayRevision']},
                         'variantDifferences': variant_differences(resource_by_id[ident], anchor, context)})
    anchor_rows = list(selected)
    reviewed = {key(r): r for r in reviews}
    for ident, row in sorted(candidates.items()):
        if ident in matched:
            continue
        context = contexts[ident]; review = reviewed.get(ident, {})
        if review_approved(review, row, context, references):
            lower, upper = references[review['afterReference']], references[review['beforeReference']]
            value = (lower['ordinal'] + upper['ordinal']) * 2.5
            reviewed_bridges.append({'row': row, 'context': context, 'reference': lower,
                             'placement': {'basis': 'reviewedVariant' if row['official'] else 'reviewedFan', 'reference': lower['reference'],
                                           'sourceURL': review['sourceURL'], 'position': value,
                                           'lower': lower['ordinal'] * 5, 'upper': upper['ordinal'] * 5,
                                           'sourceRevision': row['entry']['sourceRevision'],
                                           'replayRevision': context['replayRevision']},
                             'variantDifferences': [], 'review': review})
        nearest = sorted(anchor_rows, key=lambda a: (distance(context, a['context']), a['reference']['ordinal']))[:3]
        value, lower, upper, neighbours = estimate(context, anchor_rows)
        pending.append({'identity': row['entry']['identity'], 'sourceRevision': row['entry']['sourceRevision'],
                        'title': row['entry']['levelNameSnapshot'], 'pack': row['entry']['packNameSnapshot'],
                        'status': 'seasonal level withheld pending exact human difficulty review' if seasonal(row)
                            else 'needs human discovery/variant review', 'context': context,
                        'risks': risks(context) + variant_holds.get(ident, [])
                            + ([] if row['official'] else ['short or simple-looking solutions can hide difficult discovery']),
                        'diagnosticEstimate': {'position': value, 'lower': lower,
                            'upper': upper if row['official'] else 1000,
                            'meaning': 'Official route comparison with unknown discovery' if row['official'] else
                                'Execution comparison only; a replay cannot bound fan puzzle discovery difficulty',
                            'eligibleForGoldenPath': row['official'] and not seasonal(row)},
                        'comparisons': [{'reference': a['reference']['reference'], 'level': a['row']['entry']['levelNameSnapshot'],
                                         'ordinal': a['reference']['ordinal'], 'executionDistance': round(distance(context, a['context']), 3)}
                                        for a in nearest]})
    # Mainline official levels form the path. A fixed size must never force
    # unreviewed fan puzzles or seasonal levels into beginner practice.
    calibration_errors = sorted(abs(estimate(a['context'], [b for b in anchor_rows if b is not a])[0]
                                    - a['placement']['position']) for a in anchor_rows)
    calibration_deviation = calibration_errors[len(calibration_errors)//2]
    extras = []
    for ident, row in sorted(candidates.items()):
        if any(key(item['row']) == ident for item in selected): continue
        if not row['official'] or row['entry']['identity']['packID'] not in MAINLINE_PACKS:
            continue
        context = contexts[ident]
        visibility = resource_by_id[ident].get('interactiveVisibility')
        if visibility is None or not any(v['effect'] == 1 for v in visibility) or any(v['visibleFraction'] < .2 for v in visibility):
            continue
        if context['assignments'] > 40 or context['usedSkills'].get('builder', 0) > 24:
            continue  # Avoid padding the journey with long repetitive witnesses.
        value, lower, upper, neighbours = estimate(context, anchor_rows)
        lower = min(lower, max(0, value - calibration_deviation))
        upper = max(upper, min(1000, value + calibration_deviation))
        # Unknown official variants use the cautious bound, never the easiest
        # comparable replay. Keep the underlying measured score unchanged.
        value = max(upper, official_rank_floor(row))
        upper = max(upper, value)
        if value < 180 and (context['narrowActions'] or len(context['usedSkills']) > 3
                or context['jobChanges'] > 1
                or (len(context['usedSkills']) > 1 and context['exhaustedUsedSkills'] and context['savedAboveRequirement'] == 0)):
            continue  # Uncertain beginner placement needs a more forgiving route.
        extras.append({'row': row, 'context': context, 'reference': neighbours[0]['reference'],
            'placement': {'basis': 'solutionEstimate', 'reference': neighbours[0]['reference']['reference'],
                'sourceURL': SOURCE, 'position': value, 'lower': lower, 'upper': upper,
                'sourceRevision': row['entry']['sourceRevision'], 'replayRevision': context['replayRevision']},
            'variantDifferences': variant_holds.get(ident, []),
            'comparisons': [{'reference': n['reference']['reference'], 'position': n['placement']['position'],
                'distance': round(distance(context, n['context']), 4)} for n in neighbours]})
    selected.extend(extras)
    assert not any(key(item['row']) in excluded for item in selected)
    # Preserve the official port counterpart and promised official additions.
    # These do not authorise other fan levels with matching titles.
    for addition in additions:
        ident = key(addition)
        assert ident in required_candidates, f'Missing exact evidence for required addition: {ident}'
        row, context = required_candidates[ident]
        visibility = resource_by_id[ident].get('interactiveVisibility')
        assert visibility and any(v['effect'] == 1 for v in visibility)
        assert all(v['visibleFraction'] >= .2 for v in visibility)
        if addition['basis'] == 'userPlaytest':
            reference = references[addition['reference']]
            value = addition['minimumDemand']
            lower = upper = value
            neighbours = []
        elif addition['basis'] == 'reduxPortCounterpart':
            reference = references[addition['reference']]
            assert normalized(row['entry']['levelNameSnapshot']) == normalized(reference['title'])
            value = reference['ordinal'] * 5.0
            lower, upper = max(0, value - 10), min(1000, value + 10)
            neighbours = []
        else:
            assert addition['basis'] == 'solutionEstimate'
            value, lower, upper, neighbours = estimate(context, anchor_rows)
            lower = min(lower, max(0, value - calibration_deviation))
            upper = max(upper, min(1000, value + calibration_deviation))
            assert row['official'] and not seasonal(row), 'Unreviewed fan additions cannot enter the golden path'
            value = max(upper, official_rank_floor(row))
            upper = max(upper, value)
            reference = neighbours[0]['reference']
        placement = {'basis': addition['basis'], 'reference': reference['reference'],
            'sourceURL': SOURCE, 'position': value, 'lower': lower, 'upper': upper,
            'sourceRevision': row['entry']['sourceRevision'], 'replayRevision': context['replayRevision']}
        item = {'row': row, 'context': context, 'reference': reference, 'placement': placement,
            'variantDifferences': addition.get('variantDifferences', []),
            'comparisons': [{'reference': n['reference']['reference'], 'position': n['placement']['position'],
                'distance': round(distance(context, n['context']), 4)} for n in neighbours]}
        selected.append(item)
        pending.append({'identity': row['entry']['identity'], 'sourceRevision': row['entry']['sourceRevision'],
            'title': row['entry']['levelNameSnapshot'], 'pack': row['entry']['packNameSnapshot'],
            'status': 'included with port counterpart evidence; human variant review still needed'
                if addition['basis'] == 'reduxPortCounterpart' else 'included with an estimated grade; human review still needed',
            'context': context, 'risks': risks(context) + item['variantDifferences'],
            'comparisons': item['comparisons'], 'placement': placement})
    calibration = []
    for anchor in anchor_rows:
        predicted, _, _, _ = estimate(anchor['context'], [a for a in anchor_rows if a is not anchor])
        calibration.append(abs(predicted - anchor['placement']['position']))
    # User playtest, 2026-10-11: Cellbash needs only one basher. Put it second,
    # immediately after Just Dig. This is a placement correction, not a
    # claim that the full human discovery-review checklist has been completed.
    cellbash = next({'row': row, 'context': contexts[key(row)], 'placement': {},
                     'variantDifferences': [], 'reference': {}} for row in candidates.values()
                    if row['entry']['identity'] == {
                        'engine': 'classic', 'packID': 'fan:lldb-547',
                        'levelID': 'Ji Hoon Heaven 1.DAT#5'})
    assert cellbash['row']['entry']['sourceRevision'] == '8d2daffec1cf660515ad4680e015d48b923b81b70afa10956729a179c81e3971'
    assert set(cellbash['context']['usedSkills']) == {'basher'}
    after = references['Gentle/Just_dig!.nxlv']
    cellbash['reference'] = after
    cellbash['placement'].update(basis='userPlaytest', sourceURL=SOURCE,
        sourceRevision=cellbash['row']['entry']['sourceRevision'],
        replayRevision=cellbash['context']['replayRevision'], position=7.5, lower=5.0, upper=10.0,
        reference=after['reference'],
        adjustment='User playtest 2026-10-11: single-basher practice as lesson 2, after Just Dig.')
    selected.append(cellbash)
    # The owner found the retail bridge route too tricky at journey lesson 32.
    # Keep its exact native witness, but defer it to established combination practice.
    careful = next(item for item in selected if item['row']['entry']['identity'] == {
        'engine': 'classic', 'packID': 'lemmings-LEVEL-120', 'levelID': '26:Fun:27:4:6'})
    careful['placement'].update(basis='userPlaytest', position=287.5, lower=280.0, upper=295.0,
        adjustment="User playtest 2026-10-14: Let's be careful out there is too tricky at lesson 32; move to later Intermediate combination practice.")
    # The owner also found Patience and Rainbow Island too early in Fun.
    # Keep their native routes and place them after more combination practice.
    for level_id, title, value in [
            ('11:Fun:12:0:7', 'Patience', 237.5),
            ('58:Tricky:29:2:0', 'Rainbow Island', 257.5),
            ('59:Tricky:30:1:7', 'The Crankshaft', 377.5)]:
        item = next(item for item in selected if item['row']['entry']['identity'] == {
            'engine': 'classic', 'packID': 'lemmings-LEVEL-120', 'levelID': level_id})
        item['placement'].update(basis='userPlaytest', position=value, lower=value - 7.5, upper=value + 7.5,
            adjustment=f'User playtest 2026-10-14: {title} is too early in Fun; move to {"Difficult" if value >= 360 else "Intermediate"} after more combination practice.')
    clicking = next(item for item in selected if item['row']['entry']['identity'] == {
        'engine': 'classic', 'packID': 'lemmings-LEVEL-120', 'levelID': '34:Tricky:5:3:1'})
    clicking['placement'].update(basis='userPlaytest', position=337.5, lower=330.0, upper=345.0,
        adjustment='User playtest 2026-10-15: Careless clicking costs lives is too early at lesson 15; move to late Intermediate practice.')
    separate = next(item for item in selected if item['row']['entry']['identity'] == {
        'engine': 'classic', 'packID': 'fan:lldb-48', 'levelID': 'lm_set08.dat#5'})
    separate['placement'].update(basis='userPlaytest', position=317.5, lower=310.0, upper=325.0,
        adjustment='User playtest 2026-10-15: Going their separate ways is too early at lesson 17; move to late Intermediate after more combination practice.')
    pop = next(item for item in selected if item['row']['entry']['identity'] == {
        'engine': 'classic', 'packID': 'ohNoMoreLemmings-DLVEL-100', 'levelID': '40:Wild:1:9:2'})
    pop['placement'].update(basis='userPlaytest', position=397.5, lower=390.0, upper=405.0,
        adjustment='User playtest 2026-10-15: PoP YoR ToP!!! is much too hard at lesson 17; move to Difficult after more combination practice.')
    watson = next(item for item in selected if item['row']['entry']['identity'] == {
        'engine': 'classic', 'packID': 'lemmings-LEVEL-120', 'levelID': '47:Tricky:18:9:5'})
    watson['placement'].update(basis='userPlaytest', position=437.5, lower=430.0, upper=445.0,
        adjustment="User playtest 2026-10-15: It's Lemmingentry Watson is far too early at lesson 17; defer its restricted-stock puzzle to established Difficult practice.")
    # The user's reported advanced routes cannot use an early estimated grade.
    # Match known variants and exact starting states, not a shared level title.
    safety = read(OUT / 'route-safety.json')['reportedLevels']
    by_identity = {key(row): row for row in safety}
    by_state = {row['initialHash']: row for row in safety}
    for item in selected:
        row = item['row']
        report = by_identity.get(key(row)) or by_state.get(row.get('initialHash'))
        if report:
            value = max(report['minimumDemand'], item['placement']['position'])
            item['placement'].update(basis='userPlaytest', position=value, lower=value, upper=value,
                adjustment=report['reason'])
            item['reportedWall'] = report
    for item in reviewed_bridges:
        if item['row']['official'] or fills_reviewed_gap(item, selected):
            selected = [r for r in selected if key(r['row']) != key(item['row'])] + [item]
    selected = apply_teaching_plan(selected, candidates, contexts, resource_by_id, references)
    selected = apply_course_plan(selected)
    selected = apply_seasonal_plan(selected, candidates, contexts)
    assert sum(item['row']['official'] for item in selected) >= .8 * len(selected), 'The golden path must remain official-heavy'
    assert not any(not item['row']['official'] and item['placement']['basis'] == 'solutionEstimate' for item in selected)
    admitted = {key(item['row']): item for item in selected}
    for row in pending:
        if key(row) in admitted:
            item = admitted[key(row)]
            row['status'] = 'included with exact human review' if item['placement']['basis'] in ['reviewedFan', 'reviewedVariant'] else (
                'included from owner playtest' if item['placement']['basis'] == 'userPlaytest' else
                'included in authored teaching curriculum; novice playtesting outstanding' if item['placement']['basis'] == 'teachingCurriculum' else
                'included by owner seasonal scope; human difficulty review outstanding' if item['placement']['basis'] == 'seasonalCurriculum' else
                'included with port counterpart evidence; human variant review still needed' if item['placement']['basis'] == 'reduxPortCounterpart' else
                'included official variant with cautious estimated placement; human review still needed')
            row['placement'] = item['placement']
    assert all(a['placement']['position'] <= b['placement']['position'] for a, b in zip(selected, selected[1:]))
    assert selected and selected[0]['reference']['ordinal'] == 1, 'The tutorial opening must not silently disappear'
    lessons, curriculum, transitions = [], [], []
    practiced = set()
    for i, item in enumerate(selected):
        row, placement, context = item['row'], item['placement'], item['context']
        value = placement['position']
        delta = value - lessons[-1]['demand'] if lessons else 0
        assert 0 <= delta <= 65, f'Unbridged community-order gap before {row["entry"]["levelNameSnapshot"]}'
        concepts = sorted(set(context['usedSkills']))
        new = sorted(set(concepts) - practiced)
        focus = item.get('teaching', {}).get('focus') or ('Discover: ' if new else 'Practise: ') + ' + '.join(s.capitalize() for s in (new or concepts)[:2])
        objective = 'community:' + item['reference']['reference'] if placement['basis'] in ['reduxClassicCounterpart', 'reduxPortCounterpart'] else 'placement:' + key(row)
        lesson = {'entry': row['entry'], 'objective': objective, 'score': row['profile']['overallScore'],
                  'intrinsicDemand': row['profile']['overallScore'], 'demand': value, 'stage': stage(value),
                  'preparationGaps': new if len(concepts) > 1 and item['reference']['ordinal'] > 7 else [], 'concepts': concepts, 'introduced': new, 'focus': focus,
                  'needsSupport': bool(context['narrowActions'] or delta > 35 or item.get('reportedWall') or placement.get('pressureWarnings') or placement['basis'] in ['solutionEstimate', 'reduxPortCounterpart', 'seasonalCurriculum']), 'placement': placement}
        lessons.append(lesson)
        curriculum.append({'identity': row['entry']['identity'], 'objective': objective, 'lesson': focus,
                           'level': row['entry']['levelNameSnapshot'], 'purpose': 'Authored teaching practice with an exact native winning witness' if item.get('teaching') else 'Later puzzle practice with community and variant evidence',
                           'teachingPhase': item.get('teaching', {}).get('phase'),
                           'difficultyVerdict': item.get('reportedWall', {}).get('verdict'),
                           'requiredPreparation': item.get('reportedWall', {}).get('requiredPreparation', []),
                           'courseChapter': item['chapter'], 'learningRole': item['course']['role'],
                           'placementReason': item['course']['reason'],
                           'humanPressureAxes': dict(zip(['rescue', 'availableToolScarcity', 'minimumReleaseRate', 'hatches', 'assignmentDensity', 'skillChains', 'precision', 'quotaDeadline'], pressure_dimensions(context))),
                           'reference': item['reference'], 'placement': placement, 'context': context,
                           'variantDifferences': item['variantDifferences'], 'risks': risks(context),
                           'comparisons': item.get('comparisons', [])})
        transitions.append({'step': i + 1, 'level': row['entry']['levelNameSnapshot'], 'demand': value,
                            'referenceStep': delta / 5, 'rawReplayScore': row['profile']['overallScore'],
                            'rawReplayScoreChange': row['profile']['overallScore'] - lessons[-2]['score'] if i else 0,
                            'newSkills': new, 'risks': risks(context), 'variantDifferences': item['variantDifferences']})
        transitions[-1]['reportedTooHard'] = bool(item.get('reportedWall'))
        transitions[-1]['pressureWarnings'] = placement.get('pressureWarnings', [])
        practiced.update(concepts)
    manifest = {'version': VERSION, 'placementPolicy': POLICY, 'lessons': lessons}
    plan = {'version': 'curriculum-13', 'poolSize': len(pool), 'targetSize': len(selected),
            'calibration': {'method': 'leave-one-reference-out', 'samples': len(calibration),
                'medianAbsolutePositionError': sorted(calibration)[len(calibration)//2],
                'meaning': 'Diagnostic error against community order; not a human playtest pass.'}, 'lessons': curriculum,
            'selectionPolicy': 'Every retained lesson has a pinned chapter, learning role and placement reason in the complete course plan. Skills, generous combinations, tool budgets, worker routes, precision and separate entrances prepare the later combined pressures, clocks and capstones. Required rescue timing and successful tool use come from exact native playback. Player-reported walls retain later floors. New estimates cannot silently enter the authored course. No fixed-size padding.',
            'limits': 'Course positions are editorial ordinals, not measured difficulty scores. Every transition has a measured pressure review and earlier practice examples, but insight and special pacing still need novice playtesting. An elaborate witness need not be the easiest route. Native quota timing removes replay shutdown delay; it does not prove a fastest solution.'}
    pending.sort(key=lambda r: key(r))
    return manifest, plan, pending, transitions


def report(manifest, plan, pending, transitions):
    lessons = manifest['lessons']
    summary = {'version': manifest['version'], 'placementPolicy': POLICY,
               'candidatePool': plan['poolSize'], 'levels': len(lessons),
               'official': sum(not l['entry']['identity']['packID'].startswith('fan:') for l in lessons),
               'fan': sum(l['entry']['identity']['packID'].startswith('fan:') for l in lessons),
               'stages': dict(collections.Counter(l['stage'] for l in lessons)),
               'reportedWalls': sum(bool(goal['difficultyVerdict']) for goal in plan['lessons']),
               'pressureFlaggedRoutes': sum(bool(goal['placement'].get('pressureWarnings')) for goal in plan['lessons']),
               'chapters': len(read(OUT / 'course-plan.json')['chapters']),
               'editorialCoursePlacements': sum(goal['placement']['basis'] == 'teachingCurriculum' for goal in plan['lessons']),
               'nativeQuotaTimings': sum(goal['context']['quotaTimingVerified'] for goal in plan['lessons']),
               'seasonalPlacementsPendingHumanReview': sum(l['placement']['basis'] == 'seasonalCurriculum' for l in lessons),
               'pendingReview': len(pending), 'estimatedPlacements': sum(l['placement']['basis'] == 'solutionEstimate' for l in lessons),
               'largestReferenceGap': max(t['referenceStep'] for t in transitions),
               'limits': plan['limits']}
    write(OUT / 'summary.json', summary)
    corpus = read(OUT / 'corpus-coverage.json')
    for campaign in corpus['campaigns']:
        campaign['selected'] = sum(l['entry']['packNameSnapshot'] == campaign['pack'] for l in lessons)
        if any(token in campaign['pack'].lower() for token in ['xmas', 'holiday']):
            coverage = seasonal_coverage(manifest)
            campaign['coveredUniqueSources'] = sum(level['identity']['packID'].split('-')[0].lower()
                == campaign['pack'].replace(' ', '').lower() for level in coverage['levels'])
    corpus['eligiblePool'] = plan['poolSize']
    corpus['selectionPolicy'] = 'Authored beginner practice, restricted puzzle boundaries and exact-variant evidence; campaign size is not a quota.'
    write(OUT / 'corpus-coverage.json', corpus)
    write(OUT / 'oh-no-placements.json', [{'step': i + 1, 'level': l['entry']['levelNameSnapshot'],
        'objective': l['objective']} for i, l in enumerate(lessons)
        if l['entry']['packNameSnapshot'] == 'Oh No! More Lemmings'])
    write(OUT / 'difficulty-walls.json', {
        'version': 'difficulty-walls-1', 'journeyVersion': manifest['version'],
        'meaning': 'Player reports are authoritative negative difficulty feedback. Pressure flags are cautious route evidence, not a human assessment or proof that the observed route is necessary.',
        'easierPractice': [{'identity': goal['identity'], 'level': goal['level'], 'phase': goal['teachingPhase']}
            for goal in plan['lessons'] if goal['teachingPhase'] in ['simplePractice', 'bridgePractice']],
        'lessons': [{'identity': goal['identity'], 'level': goal['level'], 'step': i + 1,
            'stage': lessons[i]['stage'], 'verdict': goal['difficultyVerdict'],
            'pressureWarnings': goal['placement'].get('pressureWarnings', []),
            'requiredPreparation': goal['requiredPreparation']}
            for i, goal in enumerate(plan['lessons'])
            if goal['difficultyVerdict'] or goal['placement'].get('pressureWarnings')]
    })

    write(OUT / 'validation.json', {'policy': POLICY, 'checks': [
        'Exact source revisions and native winning replay identities required',
        'Redux file hashes and comparison order pinned; counterpart positions cannot bypass teaching boundaries',
        'Authored teaching lessons pin exact source and replay revisions',
        'Simple practice requires at most two used skills, no job changes or narrow timing, and spare skills and rescues',
        'Tame practice requires 20 of every skill, release rate 1 and a 50% rescue target',
        'Native source export records hatch count and actual minimum/maximum release rates',
        'Every context records rescue fraction, tool availability and reserves, assignments per tick/second and simultaneous worker demand',
        'All lessons have pinned source/replay revisions, chapter goals, learning roles and individual placement reasons',
        'Every winning replay measures first rescue quota and verifies successful tool use before it',
        'No post-foundation transition raises more than two measured pressure axes by over 30 points',
        'No post-foundation lesson introduces more than two new measured pressure peaks at once',
        'Player-reported early walls keep explicit too-hard verdicts and later placement floors',
        'Scarce tools, high rescue targets, fast minimum rates and demanding execution require earlier practice',
        'At least 80% official levels; no fixed-size padding',
        'Unreviewed fan estimates never enter the golden path',
        'All unique official seasonal puzzles are included after the preserved 80-lesson opening, with human difficulty review explicitly pending',
        'Hail and Blizzard remain in advanced practice or capstones; exact-state aliases avoid duplicate puzzles',
        'Reviewed fan bridges stay inside a real gap without introducing unpractised skills',
        'Original measured replay scores remain unchanged; teaching placements are explicit editorial decisions',
        'Adjacent teaching position gaps are checked; passing does not establish human difficulty'],
        'limits': plan['limits']})
    lines = ['# Oh My! All Lemmings! progression', '',
        f"{len(lessons)} Classic-mechanics lessons: {summary['official']} official levels and {summary['fan']} entries from fan archives.", '',
        f'All {len(lessons)} lessons have an authored place in 13 teaching chapters. `course-plan.json` and `seasonal-plan.json` pin each source, winning route, chapter, learning role and placement reason. `course-review.json` records every transition, measured pressures and earlier practice examples. The opening has 30 beginner lessons, followed by 15 lessons that combine familiar skills before tighter budgets. The first 80 lessons retain their complete learning-29 data after the owner reported a good curve through approximately 80 lessons with Uva.', '',
        'The simple practice routes use at most two skill types, no worker job changes or measured narrow actions, and retain spare used skills and a rescue margin. Every Tame level supplies 20 of all eight skills, starts at release rate 1 and requires 25 of 50 lemmings. Their elaborate stored replays no longer push these practice levels behind hard puzzles.', '',
        f"[Redux's community order]({SOURCE}) remains comparison evidence. Its edited NeoLemmix counterparts do not certify beginner suitability in Classic. A retail rank alone must not hide useful easier practice. The course brings generous construction routes forward, introduces small budgets before complex combinations, and reserves clocks and the hardest combinations for later chapters. Original measured replay scores remain unchanged. Course positions are editorial ordinals, not measurements of human difficulty.", '',
        'The path has no level-count quota. Unreviewed fan and NeoLemmix levels remain in the review queue, even when their artwork or winning replay looks easy. A short solution cannot establish how hard the trick is to discover. Reviewed fan bridges must fit between nearby official lessons, stay within their human-reviewed difficulty bounds and use previously practised skills. They fill real gaps rather than add variety.', '',
        'The owner requested every unique Xmas/Holiday puzzle on 26 October 2026. Seventy seasonal sources enter after the tested opening. The other two Xmas 1991 sources have exact initial-state matches in the existing closing pair, so they do not repeat. `seasonal-coverage.json` accounts for all 72 sources, each with a current native winning replay. Hail and Blizzard remain in advanced practice or capstones. Seasonal placements are editorial and explicitly await human difficulty review. Seasonal rank names, visual simplicity and short replays cannot establish easy discovery.', '',
        'Cellbash remains lesson 2 from the owner’s single-basher playtest. Going their separate ways is the official Macintosh exclusive delivered through a Classic fan archive. Its Redux counterpart and conversion differences are recorded. Neither exception authorises unrelated fan estimates.', '',
        'Every owner-reported wall is explicitly marked too hard for early teaching in `route-safety.json` and `difficulty-walls.json`. Patience, Let’s be careful out there and Careless clicking costs lives follow the full teaching section in Difficult. Going their separate ways, Rainbow Island, The Crankshaft, PoP YoR ToP!!!, It’s Lemmingentry Watson and Just A Quicky are in Expert. Time waits for no Lemming and This Corrosion retain their late-Expert floors. All retained levels and winning routes remain available.', '',
        'The course uses introductions, repeated practice, recovery lessons and chapter challenges. We all fall down introduces slow, single-skill full rescue at lesson 33. This should be a doddle! and A ladder would be handy supply generous route-planning practice at 46 and 47. Watson follows small-budget practice, PoP YoR ToP!!! follows group coordination, and Just A Quicky follows strict-budget combinations. The current table includes the added seasonal practice.', '',
        'Human pressure is tracked across rescue percentage, available tool types and quantities, used-tool reserves, starting and minimum release rate, hatch count, assignments per tick and second, distinct workers needing commands, and skill chains. Classic cannot reduce release below the authored starting rate. The native exporter verified hatch counts and rate limits for all source levels. Hatches share the global spawn clock; their count is a coordination demand, not a multiplier on spawn frequency. Same-tick commands can be separated with Pause and are not labelled physically simultaneous clicks.', '',
        f'All {len(lessons)} exact native replay records include the first tick that reaches the rescue quota and the tools left at that tick. Commands after that point do not inflate the useful workload. Deadline pressure uses time left when the quota is reached, not when the replay shuts down. Tool scarcity uses the available inventory separately from witness reserves. The 72 seasonal source routes were rerun for learning-30. Existing non-seasonal proof records are retained.', '',
        'Eight measured pressure axes cover rescue, tool scarcity, minimum release rate, hatches, command density, worker skill chains, precision and deadline. After the foundations, no transition raises more than two axes by over 30 points. No lesson introduces more than two peaks over the pressure already seen twice. These checks catch compound jumps; they do not measure the difficulty of discovering a trick.', '',
        '## Teaching chapters', '', '| Lessons | Chapter | Goal |', '| --- | --- | --- |']
    for chapter in read(OUT / 'course-plan.json')['chapters']:
        steps = [i + 1 for i, goal in enumerate(plan['lessons']) if goal['courseChapter']['id'] == chapter['id']]
        lines.append(f"| {min(steps)}–{max(steps)} | {chapter['title']} | {chapter['goal']} |")
    lines += ['',
        '## Evidence limits', '',
        'Every lesson requires exact source resources and a matching winning replay. A native win proves one route, not novice discovery or the easiest solution. Official estimates remain uncertain. The curriculum records leave-one-reference-out calibration error and variant differences. These diagnostics do not certify a smooth human difficulty curve.', '',
        'For fan or seasonal review, record the exact source and replay revisions, an ordinary human completion, discovery notes, hints, retries and recovery resources. Compare nearby reference levels played by the same person. Do not infer a human review from machine analysis.', '',
        '## Saved journeys', '',
        'Older built-in queues restore the teaching order of every unvisited lesson, including an unreported current wall. Past visits, completed records, ownership and run identity remain intact. The learning-30 expansion preserves the first 80 lessons and inserts seasonal practice into the unvisited tail. Custom playlists and newer saved versions remain unchanged.', '',
        'The bundled path uses Classic mechanics. Lemmings 2 and Lemmings 3 keep their existing campaigns and saved queues. Direct NeoLemmix playlist routing remains unsupported. No untested bridge is substituted for that gap.', '',
        'Regenerate with `zsh Scripts/generate-learning-journey.sh BUNDLED_RESOURCES`. Check with `python3 Tools/DifficultyDiagnostics/human_journey.py --check`.', '',
        '## Current order', '', '| Step | Comparison reference | Level | Chapter | Role | Stage | Evidence |', '| ---: | --- | --- | --- | --- | --- | --- |']
    for i, (lesson, goal) in enumerate(zip(lessons, plan['lessons']), 1):
        ref = goal['reference']
        lines.append(f"| {i} | {ref['rank']} {ref['number']} | {lesson['entry']['levelNameSnapshot'].replace('|', '/')} | {goal['courseChapter']['title']} | {goal['learningRole']} | {lesson['stage']} | {lesson['placement']['basis']} |")
    (OUT / 'README.md').write_text('\n'.join(lines) + '\n')


def load_pool(resources):
    # Reconstruct exported candidates from tracked evidence so checks do not
    # depend on a stale ignored pool file or a developer's build directory.
    identities = {key(r) for r in resources}
    rows = {key(r): r for r in read(ROOT / 'Artifacts/ClassicProgression/audit.json') if key(r) in identities}
    for candidate in read(OUT / 'fan-evidence.json'):
        original = rows.get(key(candidate))
        if not original or original['official'] or candidate['profile']['confidence'] == 'low':
            continue
        if (candidate['entry']['sourceRevision'] != original['entry']['sourceRevision']
                or candidate['initialHash'] != original['initialHash']):
            continue
        if original['profile']['confidence'] == 'low' or candidate['profile']['overallScore'] < original['profile']['overallScore']:
            rows[key(candidate)] = dict(candidate)
    assert set(rows) == identities, 'Resource evidence is missing its source profile'
    return [rows[k] for k in sorted(rows)]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--reference-root', type=pathlib.Path, default=REFERENCE)
    args = parser.parse_args()
    resources = read(OUT / 'source-resources.json')
    pool = load_pool(resources)
    witnesses = read(OUT / 'candidate-solutions.json')
    witnesses.update(read(ROOT / 'Resources/Hints/solutions.json'))
    manifest, plan, pending, transitions = build(pool, witnesses, resources,
                                               redux_reference(args.reference_root), read(OUT / 'human-reviews.json')['reviews'])
    bundled = read(ROOT / 'Resources/Progression/solutions.json')
    by_identity = {key(r): r for r in pool}
    for lesson in manifest['lessons']:
        row = by_identity[key(lesson)]
        replay = witnesses.get(row['profile']['key']['replayRevision']) or witnesses[row['initialHash']]
        bundled[row['initialHash']] = replay
    outputs = {ROOT / 'Resources/Progression/learning.json': manifest,
               ROOT / 'Resources/Progression/solutions.json': bundled, OUT / 'curriculum.json': plan,
               OUT / 'human-review-queue.json': pending, OUT / 'transitions.json': transitions,
               OUT / 'course-review.json': course_review_document(manifest, plan),
               OUT / 'seasonal-coverage.json': seasonal_coverage(manifest),
               OUT / 'redux-reference.json': {'sourceURL': SOURCE, 'levels': redux_reference(args.reference_root)}}
    if args.check:
        for path, value in outputs.items():
            assert read(path) == value, f'Stale output: {path}'
    else:
        for path, value in outputs.items(): write(path, value)
        report(manifest, plan, pending, transitions)
    print(f'{len(manifest["lessons"])} teaching-ordered lessons; {len(pending)} candidates in the review queue (including selected estimates).')

if __name__ == '__main__':
    main()

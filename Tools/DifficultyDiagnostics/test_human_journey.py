"""Regression checks for admission evidence, independent of native UI or audio."""
import unittest
from unittest.mock import patch
import copy

import human_journey as journey


def item(position, lower=None, upper=None, skills=('basher',), official=True):
    return {'row': {'official': official}, 'context': {'usedSkills': dict.fromkeys(skills, 1)},
            'placement': {'position': position, 'lower': lower if lower is not None else position,
                          'upper': upper if upper is not None else position}}


class GoldenPathAdmissionTests(unittest.TestCase):
    def test_checked_in_authoring_inputs_match_the_bundled_journey(self):
        manifest = journey.read(journey.ROOT / 'Resources/Progression/learning.json')
        course = journey.read(journey.OUT / 'course-plan.json')
        seasonal = journey.read(journey.OUT / 'seasonal-plan.json')
        chapters = {chapter['id']: chapter for chapter in course['chapters']}

        self.assertEqual(journey.VERSION, manifest['version'])
        prefix = seasonal['preservedOpening']
        self.assertEqual([lesson['identity'] for lesson in course['lessons'][:len(prefix)]], prefix)
        self.assertEqual([lesson['entry']['identity'] for lesson in manifest['lessons'][:len(prefix)]], prefix)
        for lesson in course['lessons']:
            with self.subTest(lesson=lesson['title']):
                chapter = chapters[lesson['chapter']]
                self.assertLessEqual(chapter['start'], lesson['position'])
                self.assertLessEqual(lesson['position'], chapter['end'])

    def test_reported_timing_variant_is_retired_only_from_the_journey(self):
        identity = {'engine': 'classic', 'packID': 'ohNoMoreLemmings-DLVEL-100',
                    'levelID': '32:Crazy:13:0:4'}
        progression = journey.ROOT / 'Resources/Progression'
        exclusions = journey.read(progression / 'exclusions.json')
        manifest = journey.read(progression / 'learning.json')
        library = journey.read(journey.ROOT / 'Artifacts/ClassicProgression/audit.json')

        self.assertIn(identity, [row['identity'] for row in exclusions])
        self.assertNotIn(identity, [lesson['entry']['identity'] for lesson in manifest['lessons']])
        self.assertIn(identity, [row['entry']['identity'] for row in library])
        self.assertEqual(manifest['lessons'][-1]['entry']['levelNameSnapshot'], 'This Corrosion')

    def test_authoring_reports_the_lesson_outside_its_chapter(self):
        identity = {'engine': 'classic', 'packID': 'pack', 'levelID': 'late'}
        lesson = {'title': 'Final puzzle', 'identity': identity, 'sourceRevision': 'source',
                  'replayRevision': 'replay', 'chapter': 'capstones', 'position': 990}
        chapter = {'id': 'capstones', 'start': 940, 'end': 985, 'requires': []}
        selected = {'row': {'entry': {'identity': identity, 'sourceRevision': 'source'}},
                    'context': {'replayRevision': 'replay', 'quotaTimingVerified': True}}
        with patch.object(journey, 'read', return_value={'chapters': [chapter], 'lessons': [lesson]}):
            with self.assertRaisesRegex(AssertionError, r'Final puzzle.*990.*capstones.*940.*985'):
                journey.apply_course_plan([selected])

    def test_authoring_reports_the_first_conflict_in_the_protected_opening(self):
        expected = {'engine': 'classic', 'packID': 'pack', 'levelID': 'expected'}
        changed = dict(expected, levelID='changed')
        selected = [{'row': {'entry': {'identity': changed}}}]
        with patch.object(journey, 'read', return_value={'preservedOpening': [expected]}):
            with self.assertRaisesRegex(AssertionError, r'Protected opening.*slot 1.*expected.*changed'):
                journey.apply_seasonal_plan(selected, {}, {})

    def test_bridge_must_fit_reviewed_bounds_inside_an_actual_gap(self):
        spine = [item(100), item(130)]
        self.assertTrue(journey.fills_reviewed_gap(item(115, 105, 125, official=False), spine))
        self.assertFalse(journey.fills_reviewed_gap(item(115, 95, 125, official=False), spine))
        self.assertFalse(journey.fills_reviewed_gap(item(115, 105, 135, official=False), spine))
        self.assertFalse(journey.fills_reviewed_gap(item(105, 100, 110, official=False), [item(100), item(110)]))

    def test_bridge_cannot_introduce_an_unpractised_skill(self):
        spine = [item(100), item(130, skills=('builder',))]
        self.assertFalse(journey.fills_reviewed_gap(item(115, 105, 125, skills=('builder',), official=False), spine))
        self.assertTrue(journey.fills_reviewed_gap(item(115, 105, 125, skills=('basher',), official=False), spine))

    def test_human_review_requires_exact_variant_and_discovery_evidence(self):
        row = {'entry': {'sourceRevision': 'source'}}
        context = {'replayRevision': 'replay'}
        references = {'before': {'ordinal': 10}, 'after': {'ordinal': 12}}
        review = {'status': 'approved', 'reviewer': 'Human', 'sourceURL': 'https://example.com/review',
                  'sourceRevision': 'source', 'replayRevision': 'replay', 'ordinarySolution': True,
                  'discoveryNotes': 'Played without hints', 'resourceNotes': 'Recovery available',
                  'afterReference': 'before', 'beforeReference': 'after', 'hiddenInformation': False}
        self.assertTrue(journey.review_approved(review, row, context, references))
        for field, value in [('sourceRevision', 'different'), ('replayRevision', 'different'),
                             ('discoveryNotes', ''), ('hiddenInformation', True), ('reviewer', '')]:
            with self.subTest(field=field):
                self.assertFalse(journey.review_approved(dict(review, **{field: value}), row, context, references))

    def test_seasonal_source_is_detected_even_with_a_simple_title(self):
        for pack, name in [('xmasLemmings1992-LEVEL-4', 'Easy'), ('fan:example', 'Holiday Pack'),
                           ('fan:example', 'Christmas')]:
            self.assertTrue(journey.seasonal({'entry': {'identity': {'packID': pack}, 'packNameSnapshot': name}}))

    def test_every_seasonal_source_has_current_native_evidence_and_unique_coverage(self):
        manifest = journey.read(journey.ROOT / 'Resources/Progression/learning.json')
        result = journey.seasonal_coverage(manifest)
        self.assertEqual(result['sourceEntries'], 72)
        self.assertEqual(result['uniqueSeasonalSourcesAdded'], 70)
        self.assertEqual(result['exactStateAliases'], 2)
        opening = journey.read(journey.OUT / 'seasonal-plan.json')['preservedOpening']
        self.assertTrue(all(level['nativeReplayPassed'] and level['step'] > len(opening) for level in result['levels']))
        total = len(manifest['lessons'])
        self.assertEqual({level['step'] for level in result['levels'] if level['identity'] != level['representedBy']},
                         {total - 1, total})

    def test_a_duplicate_title_cannot_replace_an_exact_state_alias(self):
        manifest = journey.read(journey.ROOT / 'Resources/Progression/learning.json')
        original_read = journey.read
        course = copy.deepcopy(original_read(journey.OUT / 'seasonal-plan.json'))
        course['exactStateAliases'][0]['representedBy'] = manifest['lessons'][0]['entry']['identity']
        def read(path):
            return course if path == journey.OUT / 'seasonal-plan.json' else original_read(path)
        with patch.object(journey, 'read', side_effect=read), self.assertRaises(AssertionError):
            journey.seasonal_coverage(manifest)


if __name__ == '__main__':
    unittest.main()

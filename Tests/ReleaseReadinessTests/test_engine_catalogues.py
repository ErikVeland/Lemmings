"""Check the engine revision that the packager writes to the app."""
import json
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]


class EngineCatalogueTests(unittest.TestCase):
    def test_sequel_targets_cover_campaign_starts_and_retained_populations(self):
        path = ROOT / 'Resources/Trolley/verified-maxima.json'
        levels = json.loads(path.read_text())['levels']
        tribes = {(row['conditions']['levelID'], row['population'])
                  for row in levels if row['gameID'] == 'lemmings2'}
        chronicles = {row['conditions']['levelID']
                      for row in levels if row['gameID'] == 'lemmings3'}
        starts = {(f'{tribe}:{level}', 60) for tribe in range(12) for level in range(10)}
        starts.update({('2:5', 2), ('5:9', 4)})
        expected = {str(tribe * 100 + level) for tribe in range(3) for level in range(1, 31)}
        with self.subTest(campaign='Tribes'):
            self.assertFalse(starts - tribes)
        with self.subTest(campaign='Chronicles'):
            self.assertFalse(expected - chronicles)

    def test_bundled_targets_and_hints_match_the_source_engine(self):
        engine = subprocess.check_output(
            [sys.executable, ROOT / 'Tools/TrolleyVerification/catalogue.py', 'fingerprint'],
            text=True,
        ).strip()
        resources = ROOT / 'Resources'
        proofs = resources / 'Trolley'
        for path, key in (
            (proofs / 'engine-fingerprint.txt', None),
            (proofs / 'verified-maxima.json', 'engineSourceFingerprint'),
            (resources / 'Hints/classic.json', 'engineFingerprint'),
        ):
            with self.subTest(resource=path.name):
                contents = path.read_text()
                actual = json.loads(contents)[key] if key else contents.strip()
                self.assertEqual(actual, engine)

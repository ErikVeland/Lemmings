"""Keep presentation edits separate from replay-engine changes."""
from hashlib import sha256
import tempfile
import unittest
from pathlib import Path
import catalogue


class FingerprintTests(unittest.TestCase):
    def test_presentation_is_ignored_but_engine_changes_retire_proofs(self):
        previous = catalogue.PROJECT
        try:
            with tempfile.TemporaryDirectory() as directory:
                catalogue.PROJECT = Path(directory)
                sources = catalogue.PROJECT / 'Sources/NxlvKit'
                sources.mkdir(parents=True)
                engine = sources / 'ClassicDOSSimulation.swift'
                engine.write_text('engine version one')
                baseline = catalogue.fingerprint()
                for name in sorted(catalogue.PRESENTATION_FILES | catalogue.LEGACY_PRESENTATION_HASHES.keys()):
                    (sources / name).write_text('new presentation preference or input binding')
                    self.assertEqual(catalogue.fingerprint(), baseline)
                engine.write_text('changed simulation')
                self.assertNotEqual(catalogue.fingerprint(), baseline)
                engine.write_text('engine version one')
                (sources / 'NewPhysics.swift').write_text('new simulation dependency')
                self.assertNotEqual(catalogue.fingerprint(), baseline)
        finally:
            catalogue.PROJECT = previous

    def test_reviewed_mixed_source_requires_exact_hash(self):
        previous = catalogue.PROJECT
        previous_policy = catalogue.REVIEWED_PRESENTATION_EQUIVALENCES
        try:
            with tempfile.TemporaryDirectory() as directory:
                catalogue.PROJECT = Path(directory)
                sources = catalogue.PROJECT / "Sources/NxlvKit"
                sources.mkdir(parents=True)
                renderer = sources / "NxlvRenderer.swift"
                old = b"old renderer"
                reviewed = b"old renderer plus sidecar"
                renderer.write_bytes(old)
                baseline = catalogue.fingerprint()
                catalogue.REVIEWED_PRESENTATION_EQUIVALENCES = {
                    renderer.name: {"reviewed": sha256(reviewed).hexdigest(),
                                    "equivalent": sha256(old).hexdigest()}
                }
                renderer.write_bytes(reviewed)
                self.assertEqual(catalogue.fingerprint(), baseline)
                renderer.write_bytes(reviewed + b" changed simulation")
                self.assertNotEqual(catalogue.fingerprint(), baseline)
        finally:
            catalogue.PROJECT = previous
            catalogue.REVIEWED_PRESENTATION_EQUIVALENCES = previous_policy


if __name__ == '__main__':
    unittest.main()

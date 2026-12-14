import copy
import json
import unittest

from library import ROOT, is_main, published_catalogue


class PublicationTests(unittest.TestCase):
    def setUp(self):
        root = ROOT / 'Resources/Music'
        self.catalogue = json.loads((root / 'catalogue.json').read_bytes())
        self.timing = json.loads((root / 'timing.json').read_bytes())

    def test_public_update_keeps_existing_libraries_and_excludes_local_tracks(self):
        public = published_catalogue(self.catalogue, self.timing)
        files = [(t, v) for t in public['tracks'] for v in t['variants']]
        self.assertEqual(len(files), 495)
        self.assertEqual(sum(is_main(t, v) for t, v in files), 54)
        self.assertFalse(any(v['port'] == 'psp' for t, v in files))
        libraries = json.loads((ROOT / 'Resources/Music/libraries.json').read_bytes())
        paths = {f['path'] for pack in libraries['packs'] for f in pack['files']}
        self.assertTrue(all(is_main(t, v) or 'Music/' + v['path'] in paths for t, v in files))

    def test_replaced_or_missing_source_fails(self):
        track = published_catalogue(self.catalogue, self.timing)['tracks'][0]
        variant = track['variants'][0]
        altered = copy.deepcopy(self.timing)
        next(r for r in altered['variants'] if r['variantID'] == variant['id'])['sourceSHA256'] = '0' * 64
        with self.assertRaises(ValueError):
            published_catalogue(self.catalogue, altered)
        with self.assertRaises(ValueError):
            published_catalogue({'tracks': []}, self.timing)


if __name__ == '__main__':
    unittest.main()

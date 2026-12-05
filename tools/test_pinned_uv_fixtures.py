import json,unittest
from pathlib import Path
from make_pinned_uv_fixtures import build,PINNED
from verify_uv_fixture import inspect

class Pinned(unittest.TestCase):
    def test_exact_contract(self):
        exp=json.loads(Path(__file__).with_name('expected-pinned-manifest.json').read_text())['files']
        for name,(size,sha) in PINNED.items():
            with self.subTest(name=name):
                got=inspect(build(name))
                self.assertEqual((got['bytes'],got['pmx_sha256']),(size,sha))
                self.assertEqual(got,exp[f'uv-{name}.pmx'])
                self.assertEqual(got['additional_uv'],2)
                self.assertEqual(got['restore_counts'][0],0)

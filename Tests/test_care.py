"""Exercise shortcut wiring and the actual verified-wheel path without a network."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import types
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / 'Scripts'), str(ROOT / 'App')]
import shortcut

sys.modules['playdrop_native'] = types.ModuleType('playdrop_native')
import engine_loader

class CareTests(unittest.TestCase):
    def test_shortcut(self):
        signed = (ROOT / 'Shortcuts/Playdrop Care.shortcut').read_bytes()
        self.assertTrue(signed.startswith(b'AEA1') and len(signed) > 4000)
        for team in ['', 'EXAMPLE123']:
            actions = shortcut.workflow(team)['WFWorkflowActions']
            actions = [x for x in actions if not x['WFWorkflowActionIdentifier'].endswith('.comment')]
            self.assertEqual([a['WFWorkflowActionIdentifier'].split('.')[-1] for a in actions],
                             ['StartLocalDevVPNIntent', 'delay', 'RefreshAllAppsIntent',
                              'PreparePlaydropUpdate', 'conditional', 'InstallIPAIntent', 'conditional',
                              'StopLocalDevVPNIntent'])
            params = [a['WFWorkflowActionParameters'] for a in actions]
            self.assertEqual(params[4]['WFCondition'], 100)
            self.assertEqual(params[4]['GroupingIdentifier'], params[6]['GroupingIdentifier'])
            self.assertEqual(params[4]['WFInput']['Variable'], params[5]['ipaFile'])
            self.assertEqual(params[5]['ipaFile']['Value']['OutputUUID'], params[3]['UUID'])
            for i in (2, 3, 5):
                descriptor = params[i]['AppIntentDescriptor']
                self.assertEqual(descriptor.get('TeamIdentifier',''), team)
                self.assertTrue(descriptor['BundleIdentifier'].endswith(team))
        with self.assertRaises(ValueError):
            shortcut.workflow('a-password')

    def test_engine_update(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            config = json.loads(Path(os.getenv('PLAYDROP_PLAN', ROOT / 'Scripts/version.json')).read_text())
            digest = 'a' * 64
            package = root / digest
            package.mkdir()
            wheels = []
            for name, version, expected in config['packages'][:2]:
                source = ROOT / '.build/wheels' / (name.replace('-', '_') + '-' + version + '-py3-none-any.whl')
                self.assertEqual(hashlib.sha256(source.read_bytes()).hexdigest(), expected)
                shutil.copyfile(source, package / source.name)
                wheels.append(dict(name=name, version=version, sha256=expected))
            metadata = dict(commit='trusted', engine=wheels[0]['version'], wheels=wheels, sha256=digest)
            index = root / 'active.json'
            index.write_text(json.dumps(metadata))
            adapter = engine_loader.load(root, 'trusted', '2001.1.1')
            self.assertIn('.whl/', adapter.yt_dlp.__file__)
            with adapter.yt_dlp.YoutubeDL(adapter._options()) as ydl:
                youtube = ydl.get_info_extractor('Youtube')
                youtube.initialize()
                self.assertIn('console.log', youtube._jsc_director.providers['Apple']._construct_stdin('', False, []))
            self.assertTrue(index.exists())

    def test_corrupt(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            index = root / 'active.json'
            wheels = [dict(name=name, version='2099.1.2', sha256='b' * 64) for name in ('yt-dlp', 'yt-dlp-ejs')]
            digest = 'f' * 64
            (root / digest).mkdir()
            (root / digest / 'yt_dlp-2099.1.2-py3-none-any.whl').write_bytes(b'wrong file')
            index.write_text(json.dumps(dict(commit='trusted', engine='2099.1.2', sha256=digest, wheels=wheels)))
            # Use a separate process to avoid caching the bundled modules before the good candidate test.
            import subprocess
            subprocess.run([sys.executable, '-B', '-c', """
from pathlib import Path
import sys, types
sys.modules['playdrop_native'] = types.ModuleType('playdrop_native')
import engine_loader
engine = engine_loader.load(Path(sys.argv[1]), 'trusted', '2001.1.1')
assert '.whl/' not in engine.yt_dlp.__file__
""", work], check=True)
            self.assertFalse(index.exists())
            self.assertEqual((root / 'rejected').read_text(), digest)


if __name__ == '__main__':
    unittest.main()

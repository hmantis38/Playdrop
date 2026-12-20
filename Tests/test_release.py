import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Scripts'))
import release


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.packages = copy.deepcopy(release.BASE['packages'])
        self.first = release.plan([], self.packages, 'abc')
        self.latest = dict(version=self.first['version'], engine=self.packages[0][1],
                           buildVersion=self.first['build'], commit='abc')

    def test_skip_unchanged(self):
        self.assertIsNone(release.plan([self.latest], self.packages, 'abc'))

    def test_downloader_update(self):
        self.packages[0][1] = '2099.2.3'
        update = release.plan([self.latest], self.packages, 'abc')
        self.assertGreater(release.numbers(update['version']), release.numbers(self.first['version']))
        self.assertGreater(int(update['build']), int(self.first['build']))
        self.assertEqual(update['previous'][0], self.latest)
        self.assertIn('2099.2.3', update['notes'])

    def test_app_update(self):
        self.assertIsNotNone(release.plan([self.latest], self.packages, 'def'))

    def test_refuse_regression_and_prerelease(self):
        for version in ('2021.12.1', '2099.1.1rc1'):
            self.packages[0][1] = version
            with self.assertRaises(ValueError):
                release.plan([self.latest], self.packages, 'def')

    def test_numeric_versions(self):
        self.assertGreater(release.numbers('1.1.10'), release.numbers('1.1.9'))


if __name__ == '__main__':
    unittest.main()

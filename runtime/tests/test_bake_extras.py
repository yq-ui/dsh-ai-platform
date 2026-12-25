"""bake_extras manifest 版本对齐：内置插件在打包时必须按当前 DSH 版本放行。"""

import importlib.util
import json
import os
import tempfile
import unittest
from unittest import mock

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SPEC = importlib.util.spec_from_file_location('bake_extras', os.path.join(ROOT, 'ci', 'bake_extras.py'))
bake = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bake)


class CurrentDshVersionTest(unittest.TestCase):
    def test_reads_build_runtime_default(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop('DSH_VERSION', None)
            version = bake.current_dsh_version()
        self.assertIsInstance(version, str)
        self.assertTrue(version)
        self.assertTrue(os.path.isdir(os.path.join(ROOT, 'runtime', 'locks', 'dsh-' + version)))

    def test_environment_override_wins(self):
        with mock.patch.dict(os.environ, {'DSH_VERSION': '9.9.9-rc.1'}):
            self.assertEqual(bake.current_dsh_version(), '9.9.9-rc.1')


class BakeBundledPluginsTest(unittest.TestCase):
    def _manifest(self, keep, drop):
        def entry(name):
            return {'name': name, 'version': '1.0.0'}
        return {
            'dshVersion': '0.3.0-rc.1',
            'bundles': [entry(name) for name in sorted(keep['bundles'])] + [entry(name) for name in drop['bundles']],
            'nonBundles': [entry(name) for name in sorted(keep['nonBundles']) if name != 'dshcard']
                         + [entry(name) for name in drop['nonBundles']],
            'nativePlugins': sorted(keep['native']),
            'compat': {f'{name}@1.0.0': ['0.3.0-rc.1'] for name in sorted(keep['bundles'] | keep['nonBundles'] | drop['bundles'] | drop['nonBundles']) if name != 'junk-non-bundle'},
            'removed': [],
        }

    def test_builtin_yeqiu_armor_preset_is_kept(self):
        # 叶秋破甲 Agent 预设随包分发，不能在被剔除名单里
        self.assertIn('yeqiu-armor', bake.KEEP_BUNDLES)

    def test_rewrites_dsh_version_and_adds_exemption_for_every_kept_plugin(self):
        keep = {
            'bundles': set(bake.KEEP_BUNDLES),
            'nonBundles': set(bake.KEEP_NON_BUNDLES),
            'native': set(bake.KEEP_NATIVE_PLUGINS),
        }
        drop = {
            'bundles': {'junk-bundle'},
            'nonBundles': {'junk-non-bundle'},
            'native': set(),
        }
        with tempfile.TemporaryDirectory() as tmp:
            target = os.path.join(tmp, 'bundled')
            modules = os.path.join(target, 'node_modules')
            os.makedirs(modules)
            bundles = self._manifest(keep, drop)
            for entry in bundles['bundles'] + bundles['nonBundles']:
                directory = os.path.join(modules, entry['name'])
                os.makedirs(directory, exist_ok=True)
                with open(os.path.join(directory, 'package.json'), 'w', encoding='utf-8') as f:
                    json.dump({'name': entry['name'], 'version': entry['version']}, f)
            removed = bake.bake_bundled_plugins(target, os.path.join(tmp, 'no-overrides'), bundles, '0.3.0-rc.2')

        self.assertEqual(bundles['dshVersion'], '0.3.0-rc.2')
        self.assertEqual(removed, {'junk-bundle', 'junk-non-bundle'} | bake.REMOVED_LOCAL_PLUGINS)
        self.assertIn('junk-bundle', bundles['removed'])
        self.assertNotIn('junk-bundle@1.0.0', bundles['compat'])
        for entry in bundles['bundles'] + bundles['nonBundles']:
            versions = bundles['compat'][f"{entry['name']}@{entry['version']}"]
            self.assertIn('0.3.0-rc.2', versions, entry['name'])
            self.assertIn('0.3.0-rc.1', versions, entry['name'])


if __name__ == '__main__':
    unittest.main()

import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { installBundledContent } from '../boot/bundled-content.mjs';

async function fixture() {
  const base = await mkdtemp(join(tmpdir(), 'dsh-bundled-'));
  const home = join(base, 'root/.dsh');
  const bundle = join(base, 'bundle');
  const profile = join(home, 'profiles/web');
  await mkdir(join(bundle, 'skills/alpha'), { recursive: true });
  await writeFile(join(bundle, 'skills/alpha/SKILL.md'), '---\nname: alpha\n---\nok\n');
  for (const name of ['pkg-a', 'pkg-b', 'bad-pkg']) {
    await mkdir(join(bundle, 'node_modules', name), { recursive: true });
    await writeFile(join(bundle, 'node_modules', name, 'package.json'), JSON.stringify({ name, version: '1.0.0' }));
  }
  for (const dir of ['rea', 'dshcard', 'craft-anything', 'browser', 'openmotion']) {
    await mkdir(join(bundle, dir), { recursive: true });
  }
  await writeFile(join(bundle, 'manifest.json'), JSON.stringify({
    dshVersion: '0.3.0-rc.1',
    bundles: [{ name: 'pkg-a', version: '1.0.0' }, { name: 'bad-pkg', version: '1.0.0' }],
    nonBundles: [{ name: 'pkg-b', version: '2.0.0' }],
    nativePlugins: ['pkg-a'],
    compat: { 'pkg-a@1.0.0': ['0.3.0-rc.1'], 'bad-pkg@1.0.0': ['0.3.0-rc.1'] },
  }));
  await mkdir(profile, { recursive: true });
  // DSH 生成的初始 profile：package.json 带 bundles，cordis.patch.yml 是注释 + []
  await writeFile(join(profile, 'package.json'), JSON.stringify({
    name: 'dsh-profile-web', private: true,
    dependencies: { '@deepseek-ai/dsh-base': '0' },
    dsh: { profile: { bundles: ['@deepseek-ai/dsh-base'] } },
  }));
  await writeFile(join(profile, 'cordis.patch.yml'), '# Your patch layer for this dsh profile\n[]\n');
  return { base, home, bundle, profile };
}

test('bundled content installs skills, registers bundles, and keeps cordis.patch.yml a valid single YAML array', async () => {
  const f = await fixture();
  try {
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    const pkg = JSON.parse(await readFile(join(f.profile, 'package.json'), 'utf8'));
    assert.deepEqual(pkg.dsh.profile.bundles, ['@deepseek-ai/dsh-base', 'pkg-a']);
    assert.ok(pkg.dependencies['pkg-a'].startsWith('link:'));
    assert.ok(pkg.dependencies['pkg-b'].startsWith('link:'));
    const compat = JSON.parse(await readFile(join(f.profile, 'compatibility.json'), 'utf8'));
    assert.deepEqual(compat['pkg-a@1.0.0'], ['0.3.0-rc.1']);
    assert.equal(compat['bad-pkg@1.0.0'], undefined);
    assert.match(await readFile(join(f.home, 'skills/alpha/SKILL.md'), 'utf8'), /ok/);
    const patch = await readFile(join(f.profile, 'cordis.patch.yml'), 'utf8');
    assert.match(patch, /dsh-ai-platform bundled plugins/);
    // 初始的 `[]` 根节点必须先被剥掉，否则 DSH 解析出两个根，启动直接失败
    assert.equal(patch.split('\n').some((l) => l.trim() === '[]'), false);
    // 再次执行：不重复加 bundle，也不重复加 patch 块
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    const again = JSON.parse(await readFile(join(f.profile, 'package.json'), 'utf8'));
    assert.deepEqual(again.dsh.profile.bundles, ['@deepseek-ai/dsh-base', 'pkg-a']);
    const patch2 = await readFile(join(f.profile, 'cordis.patch.yml'), 'utf8');
    assert.equal(patch2.split('# >>> dsh-ai-platform bundled plugins').length, 2);
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('known-bad plugin is moved out of enabled bundles and recorded', async () => {
  const f = await fixture();
  try {
    // 模拟上一版（坏插件仍在 bundles 里）的用户 profile
    const pkgPath = join(f.profile, 'package.json');
    const pkg = JSON.parse(await readFile(pkgPath, 'utf8'));
    pkg.dsh.profile.bundles.push('ds-bot', 'dsh-ops');
    await writeFile(pkgPath, JSON.stringify(pkg));
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['ds-bot', 'test'], ['dsh-ops', 'test']]) });
    const after = JSON.parse(await readFile(pkgPath, 'utf8'));
    assert.equal(after.dsh.profile.bundles.includes('ds-bot'), false);
    assert.equal(after.dsh.profile.bundles.includes('dsh-ops'), false);
    const disabled = JSON.parse(await readFile(join(f.profile, 'bundled-disabled.json'), 'utf8'));
    assert.equal(typeof disabled.bad['ds-bot'], 'string');
    assert.equal(typeof disabled.bad['dsh-ops'], 'string');
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('user-owned skill and existing real plugin directory are kept', async () => {
  const f = await fixture();
  try {
    await mkdir(join(f.home, 'skills/alpha'), { recursive: true });
    await writeFile(join(f.home, 'skills/alpha/SKILL.md'), 'mine');
    await mkdir(join(f.profile, 'node_modules/pkg-a'), { recursive: true });
    await writeFile(join(f.profile, 'node_modules/pkg-a/package.json'), '{"name":"pkg-a"}');
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    assert.equal(await readFile(join(f.home, 'skills/alpha/SKILL.md'), 'utf8'), 'mine');
    assert.equal((await readFile(join(f.profile, 'node_modules/pkg-a/package.json'), 'utf8')).includes('"pkg-a"'), true);
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

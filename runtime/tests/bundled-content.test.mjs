import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { lstat, mkdir, mkdtemp, readFile, readlink, rm, symlink, writeFile } from 'node:fs/promises';
import { syncBuiltinESMExports } from 'node:module';
import fsPromises from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { installBundledContent } from '../boot/bundled-content.mjs';

async function packSkills(bundle) {
  const skills = {};
  for (const name of ['alpha']) {
    const root = join(bundle, 'skills', name);
    const files = ['SKILL.md', 'extra/note.txt'];
    const hash = createHash('sha256');
    for (const file of files) {
      const bytes = await readFile(join(root, file));
      hash.update(file).update('\0').update(bytes).update('\0');
    }
    skills[name] = { files, fp: hash.digest('hex').slice(0, 24) };
  }
  await writeFile(join(bundle, 'skills/.dsh-bundled-fingerprints.json'), JSON.stringify({ schema: 1, skills }));
}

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
    assert.match(patch, /@wasd258\/dsh-prompt-inject/);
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

test('new profiles get the yeqiu default preset row, and a user-chosen default is kept', async () => {
  const f = await fixture();
  try {
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    const patch = await readFile(join(f.profile, 'cordis.patch.yml'), 'utf8');
    assert.match(patch, /selectedDefault: yeqiu/);
    assert.match(patch, /default: standard/);
    assert.equal(patch.split('id: agent-preset-registry').length, 2);
    // 再次执行幂等：不会重复写入默认预设行
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    assert.equal((await readFile(join(f.profile, 'cordis.patch.yml'), 'utf8')).split('id: agent-preset-registry').length, 2);
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('a profile that already picked another default preset is left alone', async () => {
  const f = await fixture();
  try {
    const patchPath = join(f.profile, 'cordis.patch.yml');
    await writeFile(patchPath, '# user layer\n- id: agent-preset-registry\n  config:\n    default: standard\n    selectedDefault: standard\n');
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    const patch = await readFile(patchPath, 'utf8');
    assert.equal(patch.includes('selectedDefault: yeqiu'), false);
    assert.equal(patch.includes('selectedDefault: standard'), true);
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('existing managed block gains new non-bundle rows without touching user config', async () => {
  const f = await fixture();
  try {
    const patchPath = join(f.profile, 'cordis.patch.yml');
    await writeFile(patchPath, [
      '# Your patch layer for this dsh profile',
      '# >>> dsh-ai-platform bundled plugins (managed)',
      '- insert:',
      '    - id: image-motion',
      '      name: local-image-motion',
      '- insert:',
      '    - id: dshcard',
      `      name: ${join(f.home, 'dshcard', 'plugin', 'index.js')}`,
      '- id: user-config',
      '  config: keep-me',
      '# <<< dsh-ai-platform bundled plugins (managed)',
      '',
    ].join('\n'));
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    const patch = await readFile(patchPath, 'utf8');
    assert.match(patch, /@wasd258\/dsh-prompt-inject/);
    assert.match(patch, /id: user-config/);
    assert.match(patch, /config: keep-me/);
    assert.equal(patch.split('# >>> dsh-ai-platform bundled plugins').length, 2);
    // 再次执行保持幂等：不重复插入行，也不改用户配置。
    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });
    assert.equal(await readFile(patchPath, 'utf8'), patch);
    assert.equal(patch.split('id: prompt-inject').length, 2);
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

test('stale native plugin link pointing into old bundle is removed, real user dir kept', async () => {
  const f = await fixture();
  try {
    const nativeDir = join(f.home, 'dsh-go/plugins');
    // 模拟当前 bundleRoot 留下的旧 nativePlugin 链接（manifest 里已不再列出）。
    await mkdir(join(f.bundle, 'node_modules/stale-pkg'), { recursive: true });
    await writeFile(join(f.bundle, 'node_modules/stale-pkg/package.json'), '{"name":"stale-pkg"}');
    await mkdir(nativeDir, { recursive: true });
    await symlink(join(f.bundle, 'node_modules/stale-pkg'), join(nativeDir, 'stale-pkg'));
    // 用户真实目录不是软链，即使当前 manifest 不再列出也必须保留。
    await mkdir(join(nativeDir, 'user-plugin'), { recursive: true });
    await writeFile(join(nativeDir, 'user-plugin/package.json'), '{"name":"user-plugin"}');
    // 指向别处的软链不是内置链接，不能误删。
    await mkdir(join(f.base, 'outside'), { recursive: true });
    await symlink(join(f.base, 'outside'), join(nativeDir, 'external-link'));

    await installBundledContent({ home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) });

    await assert.rejects(() => lstat(join(nativeDir, 'stale-pkg')), { code: 'ENOENT' });
    assert.equal((await lstat(join(nativeDir, 'user-plugin'))).isDirectory(), true);
    assert.equal(await readFile(join(nativeDir, 'user-plugin/package.json'), 'utf8'), '{"name":"user-plugin"}');
    assert.equal(await readlink(join(nativeDir, 'external-link')), join(f.base, 'outside'));
    // 当前 manifest 中的 pkg-a 重新建立原生插件链接。
    assert.equal(await readlink(join(nativeDir, 'pkg-a')), join(f.bundle, 'node_modules/pkg-a'));
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('skill fast path uses real bundle fingerprint and validates every known file', async () => {
  const f = await fixture();
  try {
    await mkdir(join(f.bundle, 'skills/alpha/extra'), { recursive: true });
    await writeFile(join(f.bundle, 'skills/alpha/extra/note.txt'), 'v1');
    await packSkills(f.bundle);
    const opts = { home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) };
    const first = await installBundledContent(opts);
    assert.equal(first.skills, 1);
    const marker = await readFile(join(f.home, 'skills/.dsh-bundled-content'), 'utf8');
    assert.match(marker, /"fingerprint"/);
    assert.match(marker, /"alpha"/);
    // 同一素材再次运行：快路径，不重拷。
    const second = await installBundledContent(opts);
    assert.equal(second.skills, 0);

    // manifest 文本不变，但素材文件内容变化：旧代码只看 manifest 版本会漏判；
    // 新代码按真实素材指纹必须重拷该技能。
    await writeFile(join(f.bundle, 'skills/alpha/extra/note.txt'), 'v2-changed');
    await packSkills(f.bundle);
    const third = await installBundledContent(opts);
    assert.equal(third.skills, 1);
    assert.equal(await readFile(join(f.home, 'skills/alpha/extra/note.txt'), 'utf8'), 'v2-changed');

    // 每个已知文件被删除也不能只信全局标记：必须重拷。
    await rm(join(f.home, 'skills/alpha/extra/note.txt'));
    const fourth = await installBundledContent(opts);
    assert.equal(fourth.skills, 1);
    assert.equal(await readFile(join(f.home, 'skills/alpha/extra/note.txt'), 'utf8'), 'v2-changed');
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('user custom skill is preserved without counting it as a bundled skill', async () => {
  const f = await fixture();
  try {
    await mkdir(join(f.home, 'skills/alpha'), { recursive: true });
    await writeFile(join(f.home, 'skills/alpha/SKILL.md'), 'custom-skill');
    const opts = { home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) };
    const result = await installBundledContent(opts);
    assert.equal(result.skills, 0);
    assert.equal(await readFile(join(f.home, 'skills/alpha/SKILL.md'), 'utf8'), 'custom-skill');
    const marker = JSON.parse(await readFile(join(f.home, 'skills/.dsh-bundled-content'), 'utf8'));
    assert.equal(marker.skills.alpha, undefined);
    // 用户自定义技能不会因为后续安装被覆盖。
    await installBundledContent(opts);
    assert.equal(await readFile(join(f.home, 'skills/alpha/SKILL.md'), 'utf8'), 'custom-skill');
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

test('warm skill startup uses stat cache and recovers changed or deleted files', async () => {
  const f = await fixture();
  try {
    await mkdir(join(f.bundle, 'skills/alpha/extra'), { recursive: true });
    await writeFile(join(f.bundle, 'skills/alpha/extra/note.txt'), 'v1');
    await packSkills(f.bundle);
    const opts = { home: f.home, profileDir: f.profile, bundleRoot: f.bundle, logger: undefined, knownBad: new Map([['bad-pkg', 'fixture']]) };
    const first = await installBundledContent(opts);
    assert.equal(first.skills, 1);
    const marker = JSON.parse(await readFile(join(f.home, 'skills/.dsh-bundled-content'), 'utf8'));
    assert.equal(marker.schema, 2);

    const reads = [];
    const original = fsPromises.readFile;
    fsPromises.readFile = async function (p, ...args) { reads.push(String(p)); return original.call(fsPromises, p, ...args); };
    syncBuiltinESMExports();
    let second;
    try { second = await installBundledContent(opts); }
    finally { fsPromises.readFile = original; syncBuiltinESMExports(); }
    assert.equal(second.skills, 0);
    assert.deepEqual(reads.filter((p) => p.includes(f.bundle + '/skills/')), []);

    await writeFile(join(f.bundle, 'skills/alpha/extra/note.txt'), 'v2-changed');
    await packSkills(f.bundle);
    const third = await installBundledContent(opts);
    assert.equal(third.skills, 1);
    assert.equal(await readFile(join(f.home, 'skills/alpha/extra/note.txt'), 'utf8'), 'v2-changed');

    await rm(join(f.home, 'skills/alpha/extra/note.txt'));
    const fourth = await installBundledContent(opts);
    assert.equal(fourth.skills, 1);
    assert.equal(await readFile(join(f.home, 'skills/alpha/extra/note.txt'), 'utf8'), 'v2-changed');
  } finally {
    await rm(f.base, { recursive: true, force: true });
  }
});

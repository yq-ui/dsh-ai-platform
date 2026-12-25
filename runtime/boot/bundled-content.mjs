// 把 APK 里随引擎层内置的技能、插件与工具接到客体的用户目录上。
//
// 素材在 /opt/dsh-go/bundled（引擎层，App 升级时整体替换）：
//   skills/          全部内置技能；首次启动（或升级后）复制到 $DSH_HOME/skills
//   node_modules/    内置 Cordis 插件及其依赖（已去掉宿主绝对链接）
//   rea/ dshcard/ craft-anything/ browser/ openmotion/  插件运行时数据
//   tools/           逆向与 Android 工具（ghidra/jadx/frida/r2/apktool/aapt/ffmpeg/chrome）
//
// 本模块只做文件接线，不执行任何插件代码。所有操作幂等；用户自己改过的技能目录
// （没有 .dsh-bundled 标记）不会被覆盖，用户自己装的同名插件目录也不会被替换。
//
// 针对 DSH 0.3.x（在 0.3.0-rc.2 上验证）的两条硬要求：
//   1. profile 的 cordis.patch.yml 必须是顶层 YAML 数组，不能出现两个根节点；
//      生成器的初始内容是「注释 + 空数组 []」，直接把 `- insert:` 接在 [] 后面会
//      让启动解析失败并连败两次进入安全模式，所以这里先剥掉空数组行再写受管块。
//   2. 旧插件在新 API 下可能在加载期抛错：D0 里 onBronze 已实测确认有一个坏插件
//      （@cocofhu/anime-find 导入已移除的 settings API）会让 profile 报
//      "did not activate"。把用户上报的坏插件留在启用位会让每次启动都失败，所以
//      记到 profile 的 bundled-disabled.json 里，下次启动自动从 bundles 移出并记录原因。
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { chmod, cp, lstat, mkdir, readFile, readdir, readlink, rename, rm, stat, symlink, unlink, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

/// 内置素材默认跟着引擎层走：设备上是 /opt/dsh-go/bundled，测试/其他安装前缀下
/// 则是本文件所在目录旁的 bundled/。写死绝对路径会在别的安装前缀里读到宿主或
/// 不存在的目录，测试也会被宿主环境污染。
const DEFAULT_BUNDLE_ROOT = join(dirname(fileURLToPath(import.meta.url)), 'bundled');

const BLOCK_BEGIN = '# >>> dsh-ai-platform bundled plugins (managed)';
const BLOCK_END = '# <<< dsh-ai-platform bundled plugins (managed)';
const SKILL_MARKER = '.dsh-bundled';
const DISABLED_FILE = 'bundled-disabled.json';
const SKILL_CACHE_SCHEMA = 2;

// home 不写死 /root/.dsh：iOS/鸿蒙与测试的 DSH_HOME 可能不同。
// 每一行都是非 bundle 插件的插入块；升级时按 key 检测缺哪行补哪行，
// 不重写整个受管区，避免动到 DSH 之后插进同一段落的用户配置。
function nonBundleRows(home) {
  return [
    { key: 'name: local-image-motion', lines: ['- insert:', '    - id: image-motion', '      name: local-image-motion'] },
    {
      key: `name: ${join(home, 'dshcard', 'plugin', 'index.js')}`,
      lines: ['- insert:', '    - id: dshcard', `      name: ${join(home, 'dshcard', 'plugin', 'index.js')}`],
    },
    {
      key: '@wasd258/dsh-prompt-inject',
      lines: ['- insert:', '    - id: prompt-inject', "      name: '@wasd258/dsh-prompt-inject'"],
    },
  ];
}

function nonBundlePatch(home) {
  return `${BLOCK_BEGIN}\n${nonBundleRows(home).map((row) => row.lines.join('\n')).join('\n')}\n${BLOCK_END}\n`;
}

/// 叶秋破甲 Agent 预设（yeqiu-armor bundle 自带的 cordis.patch.yml 已声明 preset-yeqiu）。
/// 这里把新会话默认预设指向它；用户自己改过 selectedDefault 就不再覆盖。
const YEQIU_DEFAULT_ROW = {
  key: 'selectedDefault: yeqiu',
  lines: [
    '# 叶秋破甲：设为新会话默认 Agent 预设（dsh-ai-platform 内置）',
    '- id: agent-preset-registry',
    '  config:',
    '    default: standard',
    '    selectedDefault: yeqiu',
  ],
};

async function present(path) {
  try {
    await lstat(path);
    return true;
  } catch {
    return false;
  }
}

async function skillFiles(dir) {
  const out = [];
  async function walk(current, prefix) {
    let entries;
    try {
      entries = await readdir(current, { withFileTypes: true });
    } catch {
      return;
    }
    entries.sort((a, b) => a.name.localeCompare(b.name));
    for (const entry of entries) {
      if (entry.name === SKILL_MARKER) continue;
      const rel = prefix ? `${prefix}/${entry.name}` : entry.name;
      const full = join(current, entry.name);
      if (entry.isDirectory()) await walk(full, rel);
      else out.push(rel);
    }
  }
  await walk(dir, '');
  return out;
}

// 一个技能只读一遍：逐文件 hash 与整技能指纹由同一批内容产生。
async function skillFingerprint(dir, files) {
  const aggregate = createHash('sha256');
  const fileFps = {};
  for (const file of files) {
    const perFile = createHash('sha256');
    aggregate.update(file); aggregate.update('\0');
    let data = null;
    try { data = await readFile(join(dir, file)); } catch {}
    if (data === null) { aggregate.update('<missing>'); fileFps[file] = '<missing>'; }
    else { perFile.update(data); aggregate.update(data); fileFps[file] = perFile.digest('hex').slice(0, 24); }
    aggregate.update('\0');
  }
  return { fp: aggregate.digest('hex').slice(0, 24), fileFps };
}

function statSignature(st) {
  return { type: st.isFile() ? 'file' : st.isDirectory() ? 'dir' : st.isSymbolicLink() ? 'symlink' : 'other', size: st.size, mtimeMs: st.mtimeMs, ctimeMs: st.ctimeMs };
}

function statMatchesValue(actual, expected) {
  return Boolean(expected && actual.type === expected.type && actual.size === expected.size && Math.abs(actual.mtimeMs - expected.mtimeMs) <= 2 && Math.abs(actual.ctimeMs - expected.ctimeMs) <= 2);
}

async function statFiles(dir, files) {
  const out = {};
  for (const file of files) {
    let st;
    try { st = await stat(join(dir, file)); } catch { return null; }
    out[file] = statSignature(st);
  }
  return out;
}

async function statMatches(dir, info) {
  if (!info.stat) return false;
  for (const file of info.files) {
    let st;
    try { st = await stat(join(dir, file)); } catch { return false; }
    if (!statMatchesValue(statSignature(st), info.stat[file])) return false;
  }
  return true;
}

function markerTextFor(fp, contentVersion) {
  return '由 dsh-ai-platform 内置（' + contentVersion + '）；sha256=' + fp + '；修改可能被新版本覆盖\n';
}

async function skillMarkerMatches(dst, info, contentVersion) {
  let current;
  try { current = await readFile(join(dst, SKILL_MARKER), 'utf8'); } catch { return false; }
  return current.trim() === markerTextFor(info.fp, contentVersion).trim() && statMatches(dst, info);
}

function cachedSkill(saved, name, info) {
  const entry = saved?.skills?.[name];
  return entry && typeof entry === 'object' && entry.fp === info.fp ? entry : null;
}

/** 目标不存在才建软链；已存在同名软链且目标不同则改指；真实目录/文件保持不动。 */
async function linkOrKeep(dest, target) {
  await mkdir(dirname(dest), { recursive: true });
  let st;
  try {
    st = await lstat(dest);
  } catch {
    await symlink(target, dest);
    return 'linked';
  }
  if (!st.isSymbolicLink()) return 'kept';
  const current = await readlink(dest);
  if (current === target) return 'unchanged';
  await unlink(dest);
  await symlink(target, dest);
  return 'relinked';
}

function precomputedSkills(bundleRoot) {
  try {
    const raw = JSON.parse(readFileSync(join(bundleRoot, 'skills', '.dsh-bundled-fingerprints.json'), 'utf8'));
    if (!raw || raw.schema !== 1 || !raw.skills || typeof raw.skills !== 'object') return null;
    const out = new Map();
    for (const [name, item] of Object.entries(raw.skills)) {
      if (!item || typeof item.fp !== 'string' || !Array.isArray(item.files) || item.files.length === 0) return null;
      const files = item.files.map((f) => typeof f === 'string' ? f : f && f.path);
      if (files.some((f) => typeof f !== 'string')) return null;
      out.set(name, { files, fp: item.fp });
    }
    return out;
  } catch { return null; }
}

async function copySkills(home, bundleRoot, contentVersion) {
  const srcRoot = join(bundleRoot, 'skills');
  if (!existsSync(srcRoot)) return 0;
  const dstRoot = join(home, 'skills');
  await mkdir(dstRoot, { recursive: true });
  const versionMarker = join(dstRoot, '.dsh-bundled-content');
  let savedVersion = null;
  try { savedVersion = JSON.parse(await readFile(versionMarker, 'utf8')); } catch {}
  const packed = precomputedSkills(bundleRoot);
  const skillDirs = [];
  for (const entry of await readdir(srcRoot, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    if (existsSync(join(srcRoot, entry.name, 'SKILL.md'))) skillDirs.push(entry.name);
  }
  skillDirs.sort();
  const expected = new Map();
  const bundleFingerprint = createHash('sha256').update('dsh-bundled-skills\0').update(contentVersion).update('\0');
  for (const name of skillDirs) {
    const src = join(srcRoot, name);
    const packedInfo = packed?.get(name);
    // The bundle is immutable while DSH runs; its build-time inventory is the
    // authoritative list. Without it (source/dev checkouts) scan and hash once.
    const files = packedInfo ? packedInfo.files : await skillFiles(src);
    const built = packedInfo ?? await skillFingerprint(src, files);
    const info = { files, fp: built.fp };
    expected.set(name, info);
    bundleFingerprint.update(name).update('\0').update(info.fp).update('\0').update(files.join('\0')).update('\0');
  }
  const bundleFp = bundleFingerprint.digest('hex').slice(0, 32);
  if (savedVersion && savedVersion.schema === SKILL_CACHE_SCHEMA && savedVersion.version === contentVersion && savedVersion.fingerprint === bundleFp && savedVersion.skills && typeof savedVersion.skills === 'object') {
    let allKnown = true;
    for (const [name, info] of expected) {
      const entry = cachedSkill(savedVersion, name, info);
      if (!entry || !(await skillMarkerMatches(join(dstRoot, name), { ...info, stat: entry.stat }, contentVersion))) { allKnown = false; break; }
    }
    if (allKnown) return 0;
  }
  let copied = 0;
  const skillsRecord = {};
  for (const name of skillDirs) {
    const src = join(srcRoot, name);
    const dst = join(dstRoot, name);
    const marker = join(dst, SKILL_MARKER);
    const info = expected.get(name);
    if (await present(dst)) {
      let current = null;
      try { current = await readFile(marker, 'utf8'); } catch {}
      if (current === null) continue;
      const entry = cachedSkill(savedVersion, name, info);
      if (entry && current.trim() === markerTextFor(info.fp, contentVersion).trim() &&
          await statMatches(dst, { ...info, stat: entry.stat })) {
        skillsRecord[name] = entry;
        continue;
      }
      await rm(dst, { recursive: true, force: true });
    }
    await cp(src, dst, { recursive: true, dereference: true, force: true });
    await writeFile(marker, markerTextFor(info.fp, contentVersion));
    const copiedStat = await statFiles(dst, info.files);
    skillsRecord[name] = { fp: info.fp, stat: copiedStat };
    copied += 1;
  }
  try { await writeFile(versionMarker, JSON.stringify({ schema: SKILL_CACHE_SCHEMA, version: contentVersion, fingerprint: bundleFp, skills: skillsRecord }) + '\n'); } catch {}
  return copied;
}

async function readJson(file, fallback) {
  try {
    return JSON.parse(await readFile(file, 'utf8'));
  } catch {
    return fallback;
  }
}

async function writeJsonIfChanged(file, before, after) {
  const next = JSON.stringify(after, null, 1) + '\n';
  if (JSON.stringify(before) === JSON.stringify(after)) return false;
  // 保留原文件权限（profile 的 package.json 常是 0640），不能写回成 umask 默认值。
  let mode;
  try { mode = (await stat(file)).mode & 0o777; } catch { /* new file: default mode */ }
  const tmp = `${file}.dsh-bundled.tmp`;
  await writeFile(tmp, next, mode === undefined ? undefined : { mode });
  // umask 会削掉 writeFile 的 mode（如 0077 把 0640 变成 0600），显式 chmod 保住原权限。
  if (mode !== undefined) await chmod(tmp, mode);
  await rename(tmp, file);
  return true;
}

// 已知在当前 DSH 0.3.0-rc.1 下加载即失败的插件（实测复现）：
//   @cocofhu/anime-find 0.1.12 导入已不存在的 @deepseek-ai/dsh-settings 导出
//   ds-bot / dsh-ops 读取 ctx.root 缺 inject 约束，属于加载期 Error
// 这些在打包阶段已从 manifest.bundles 剔除；这个表兜底旧包/用户快照。
const KNOWN_BAD = new Map([
  ['@cocofhu/anime-find', '导入 @deepseek-ai/dsh-settings 已移除的导出 installSettingsSection（0.3.0-rc.1）'],
  ['ds-bot', 'cordis 0.3 下读取 ctx.root 需要 inject，加载期抛错'],
  ['dsh-ops', 'cordis 0.3 下读取 ctx.root 需要 inject，加载期抛错'],
]);

// 用户在插件列表中明确划掉、不再内置的插件。旧安装的 profile 仍可能指向它们，
// 启动时需要从 bundles / dependencies 中剔除，避免加载已删除的目录。
const REMOVED_PLUGINS = new Set([
  'dsh-transcript-import',
  'dsh-wechat-claw',
  'local-ai-group',
  'local-bot-team',
  'local-hubcodex-balance',
  'local-team-prompt',
  '@cocofhu/anime-find',
  'ds-bot',
  'dsh-ops',
  'local-thinking-mode',
  'local-long-memory',
  'local-model-policy',
]);

// 只清理由 bundleRoot 指向的软链；用户真实目录/文件不删除。
function isBundleTarget(target, bundleRoot) {
  const root = bundleRoot.endsWith('/') ? bundleRoot : `${bundleRoot}/`;
  return target === bundleRoot || target.startsWith(root);
}

async function unlinkBundledLink(dest, bundleRoot) {
  try {
    const st = await lstat(dest);
    if (!st.isSymbolicLink()) return false;
    const target = await readlink(dest);
    if (!isBundleTarget(target, bundleRoot)) return false;
    await unlink(dest);
    return true;
  } catch {
    return false;
  }
}

async function registerPlugins(profileDir, bundleRoot, manifest, knownBad = KNOWN_BAD) {
  const modules = join(profileDir, 'node_modules');
  await mkdir(modules, { recursive: true });
  const pkgFile = join(profileDir, 'package.json');
  const before = await readJson(pkgFile, null);
  const pkg = before === null
    ? { name: 'dsh-profile-web', private: true, dependencies: {}, dsh: { profile: { bundles: [] } } }
    : structuredClone(before);
  pkg.dependencies ??= {};
  pkg.dsh ??= {};
  pkg.dsh.profile ??= {};
  pkg.dsh.profile.bundles ??= [];

  const disabledFile = join(profileDir, DISABLED_FILE);
  const disabled = await readJson(disabledFile, null);
  const bad = new Map(knownBad);
  for (const name of manifest.removed ?? []) {
    if (!bad.has(name)) bad.set(name, '已在构建时按要求移除');
  }
  for (const name of REMOVED_PLUGINS) {
    if (!bad.has(name)) bad.set(name, '已在构建时按要求移除');
  }
  for (const [name, reason] of Object.entries(disabled?.bad ?? {})) {
    if (!bad.has(name)) bad.set(name, String(reason));
  }
  const removed = [];
  pkg.dsh.profile.bundles = pkg.dsh.profile.bundles.filter((name) => {
    if (!bad.has(name)) return true;
    removed.push(name);
    return false;
  });
  for (const name of bad.keys()) {
    if (Object.hasOwn(pkg.dependencies, name)) delete pkg.dependencies[name];
  }
  for (const name of bad.keys()) {
    await unlinkBundledLink(join(modules, name), bundleRoot);
  }

  const registered = [];
  const register = async (entry, asBundle) => {
    if (bad.has(entry.name)) return;
    const target = join(bundleRoot, 'node_modules', entry.name);
    if (!existsSync(target)) return;
    await linkOrKeep(join(modules, entry.name), target);
    const spec = `link:${target}`;
    const current = pkg.dependencies[entry.name];
    if (typeof current !== 'string' || current.startsWith('link:')) pkg.dependencies[entry.name] = spec;
    if (asBundle && !bad.has(entry.name) && !pkg.dsh.profile.bundles.includes(entry.name)) {
      pkg.dsh.profile.bundles.push(entry.name);
    }
    registered.push(entry.name);
  };
  for (const entry of manifest.bundles ?? []) await register(entry, true);
  for (const entry of manifest.nonBundles ?? []) await register(entry, false);

  if (before || removed.length) await writeJsonIfChanged(pkgFile, before, pkg);
  else await writeJsonIfChanged(pkgFile, null, pkg);

  if (removed.length) {
    const badOut = { ...(disabled?.bad ?? {}) };
    for (const name of removed) badOut[name] = bad.get(name) ?? '在引擎中激活失败';
    await writeJsonIfChanged(disabledFile, disabled, { schema: 1, bad: badOut, removedAt: new Date().toISOString() });
  }

  const compatFile = join(profileDir, 'compatibility.json');
  const compatBefore = await readJson(compatFile, null);
  const compat = compatBefore === null ? {} : structuredClone(compatBefore);
  let compatChanged = false;
  for (const [key, versions] of Object.entries(manifest.compat ?? {})) {
    const at = key.lastIndexOf('@');
    const name = at > 0 ? key.slice(0, at) : key;
    if (bad.has(name)) continue;
    const list = Array.isArray(compat[key]) ? compat[key] : [];
    for (const version of versions) {
      if (!list.includes(version)) {
        list.push(version);
        compatChanged = true;
      }
    }
    if (list.length) compat[key] = list;
  }
  if (compatChanged || (compatBefore === null && Object.keys(compat).length)) {
    await writeJsonIfChanged(compatFile, compatBefore, compat);
  }
  return registered;
}

async function materialize(home, bundleRoot, manifest) {
  const root = dirname(home); // /root
  const links = [
    [join(root, '.rea', 'dsh'), join(bundleRoot, 'rea')],
    [join(home, 'dshcard'), join(bundleRoot, 'dshcard')],
    [join(home, 'plugins-data', 'craft-anything'), join(bundleRoot, 'craft-anything')],
    [join(root, '.local', 'share', 'openmotion'), join(bundleRoot, 'openmotion')],
    [join(root, 'workspace', 'browser'), join(bundleRoot, 'browser')],
  ];
  for (const [dest, target] of links) {
    if (existsSync(target)) await linkOrKeep(dest, target);
  }
  await mkdir(join(root, 'workspace', 'image-motion'), { recursive: true });
  const nativeDir = join(home, 'dsh-go', 'plugins');
  // 先清掉已不在当前 manifest 的原生插件旧链接；只删由 bundleRoot 指向的软链，用户真目录保留。
  const keepNative = new Set(manifest.nativePlugins ?? []);
  if (existsSync(nativeDir)) {
    for (const entry of await readdir(nativeDir, { withFileTypes: true })) {
      if (keepNative.has(entry.name)) continue;
      await unlinkBundledLink(join(nativeDir, entry.name), bundleRoot);
    }
  }
  for (const name of keepNative) {
    const target = join(bundleRoot, 'node_modules', name);
    if (existsSync(target)) await linkOrKeep(join(nativeDir, name), target);
  }
}

async function ensureNonBundleRows(profileDir, home) {
  const file = join(profileDir, 'cordis.patch.yml');
  const text = existsSync(file) ? await readFile(file, 'utf8') : '';
  // 默认预设行：已有任何 selectedDefault（用户自己选过）就不再覆盖，只补缺失的。
  const wantsYeqiu = !text.includes('selectedDefault');
  const rows = [...nonBundleRows(home), ...(wantsYeqiu ? [YEQIU_DEFAULT_ROW] : [])];
  const missing = rows.filter((row) => !text.includes(row.key));
  if (missing.length === 0) return false;
  const chunk = missing.map((row) => row.lines.join('\n')).join('\n');
  let merged;
  if (text.includes(BLOCK_BEGIN)) {
    // 旧版受管块里补上新增的插入行。只插在 BEGIN 行后，已有行和用户配置原样保留。
    const at = text.indexOf(BLOCK_BEGIN);
    const lineEnd = text.indexOf('\n', at);
    merged = lineEnd < 0 ? `${text}\n${chunk}\n` : `${text.slice(0, lineEnd + 1)}${chunk}\n${text.slice(lineEnd + 1)}`;
  } else {
    // DSH 生成的初始 patch 文件是注释 + 空数组 `[]`；直接追加 `- insert:` 会让 YAML
    // 变成两个根节点导致启动解析失败。去掉空数组行再追加受管块。
    const lines = text.split(/\r?\n/);
    const kept = lines.filter((line) => {
      const t = line.trim();
      return !(t === '[]' || t === '---' || t === '...');
    });
    const base = kept.join('\n').replace(/\s*$/, '');
    merged = base
      ? `${base}\n${BLOCK_BEGIN}\n${chunk}\n${BLOCK_END}\n`
      : `${BLOCK_BEGIN}\n${chunk}\n${BLOCK_END}\n`;
  }
  if (!merged.endsWith('\n')) merged += '\n';
  if (merged === text) return false;
  await writeFile(file, merged, { mode: 0o600 });
  return true;
}

/**
 * @param {object} options
 * @param {string} options.home       客体 DSH_HOME（如 /root/.dsh）
 * @param {string} options.profileDir 当前 profile 目录（如 /root/.dsh/profiles/web）
 * @param {string} [options.bundleRoot] 内置素材根目录
 * @returns {Promise<{skipped?: boolean, skills?: number, plugins?: number}>}
 */
export async function installBundledContent({
  home,
  profileDir,
  bundleRoot = DEFAULT_BUNDLE_ROOT,
  logger = console,
  knownBad = KNOWN_BAD,
}) {
  const manifestPath = join(bundleRoot, 'manifest.json');
  if (!existsSync(manifestPath)) return { skipped: true };
  const manifestText = await readFile(manifestPath, 'utf8');
  const manifest = JSON.parse(manifestText);
  const contentVersion = createHash('sha256').update(manifestText).digest('hex').slice(0, 16);
  const skills = await copySkills(home, bundleRoot, contentVersion);
  const plugins = await registerPlugins(profileDir, bundleRoot, manifest, knownBad);
  await materialize(home, bundleRoot, manifest);
  await ensureNonBundleRows(profileDir, home);
  logger?.log?.(`[dsh-app] bundled content: ${skills} skills, ${plugins.length} plugins`);
  return { skills, plugins: plugins.length };
}

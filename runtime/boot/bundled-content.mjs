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
// 针对 DSH 0.3.0-rc.1 的两条硬要求：
//   1. profile 的 cordis.patch.yml 必须是顶层 YAML 数组，不能出现两个根节点；
//      生成器的初始内容是「注释 + 空数组 []」，直接把 `- insert:` 接在 [] 后面会
//      让启动解析失败并连败两次进入安全模式，所以这里先剥掉空数组行再写受管块。
//   2. 旧插件在新 API 下可能在加载期抛错：D0 里 onBronze 已实测确认有一个坏插件
//      （@cocofhu/anime-find 导入已移除的 settings API）会让 profile 报
//      "did not activate"。把用户上报的坏插件留在启用位会让每次启动都失败，所以
//      记到 profile 的 bundled-disabled.json 里，下次启动自动从 bundles 移出并记录原因。
import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { cp, lstat, mkdir, readFile, readdir, readlink, rename, rm, symlink, unlink, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';

const BLOCK_BEGIN = '# >>> dsh-ai-platform bundled plugins (managed)';
const BLOCK_END = '# <<< dsh-ai-platform bundled plugins (managed)';
const SKILL_MARKER = '.dsh-bundled';
const DISABLED_FILE = 'bundled-disabled.json';

// home 不写死 /root/.dsh：iOS/鸿蒙与测试的 DSH_HOME 可能不同。
function nonBundlePatch(home) {
  return `${BLOCK_BEGIN}
- insert:
    - id: image-motion
      name: local-image-motion
- insert:
    - id: dshcard
      name: ${join(home, 'dshcard', 'plugin', 'index.js')}
${BLOCK_END}
`;
}

async function present(path) {
  try {
    await lstat(path);
    return true;
  } catch {
    return false;
  }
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

async function copySkills(home, bundleRoot, contentVersion) {
  const srcRoot = join(bundleRoot, 'skills');
  if (!existsSync(srcRoot)) return 0;
  const dstRoot = join(home, 'skills');
  await mkdir(dstRoot, { recursive: true });
  // 快路径：同一份内置素材已经复制过时不再逐目录 lstat/readFile（388 个技能在
  // PRoot 下每次启动都要做几百次路径陷阱）。素材版本变化会自动全量校验。
  const versionMarker = join(dstRoot, '.dsh-bundled-content');
  try {
    if ((await readFile(versionMarker, 'utf8')).trim() === contentVersion) return 0;
  } catch {}
  // 标记里带上素材版本：同一版本每次启动不再重拷全部技能（388 个目录很慢）。
  const markerText = `由 dsh-ai-platform 内置（${contentVersion}）；修改可能被新版本覆盖\n`;
  let copied = 0;
  for (const entry of await readdir(srcRoot, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    const src = join(srcRoot, entry.name);
    if (!existsSync(join(src, 'SKILL.md'))) continue;
    const dst = join(dstRoot, entry.name);
    const marker = join(dst, SKILL_MARKER);
    if (await present(dst)) {
      let current = null;
      try {
        current = await readFile(marker, 'utf8');
      } catch {
        current = null;
      }
      if (current === null) continue; // 用户自己的同名技能，不动
      if (current === markerText) continue; // 已是最新内置版本
      await rm(dst, { recursive: true, force: true });
    }
    await cp(src, dst, { recursive: true, dereference: true, force: true });
    await writeFile(marker, markerText);
    copied += 1;
  }
  try { await writeFile(versionMarker, contentVersion + '\n'); } catch {}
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
  const tmp = `${file}.dsh-bundled.tmp`;
  await writeFile(tmp, next);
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
]);

async function unlinkBundledLink(dest, bundleRoot) {
  try {
    const st = await lstat(dest);
    if (!st.isSymbolicLink()) return false;
    const target = await readlink(dest);
    if (!target.startsWith(bundleRoot)) return false;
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
  for (const name of manifest.nativePlugins ?? []) {
    const target = join(bundleRoot, 'node_modules', name);
    if (existsSync(target)) await linkOrKeep(join(home, 'dsh-go', 'plugins', name), target);
  }
}

async function ensureNonBundleRows(profileDir, home) {
  const file = join(profileDir, 'cordis.patch.yml');
  let text = existsSync(file) ? await readFile(file, 'utf8') : '';
  if (text.includes(BLOCK_BEGIN)) return false;
  const patch = nonBundlePatch(home);
  // DSH 生成的初始 patch 文件是注释 + 空数组 `[]`；直接追加 `- insert:` 会让 YAML
  // 变成两个根节点导致启动解析失败。去掉空数组行再追加受管块。
  const lines = text.split(/\r?\n/);
  const kept = lines.filter((line) => {
    const t = line.trim();
    return !(t === '[]' || t === '---' || t === '...');
  });
  const base = kept.join('\n').replace(/\s*$/, '');
  const merged = base ? `${base}\n${patch}` : patch;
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
  bundleRoot = '/opt/dsh-go/bundled',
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

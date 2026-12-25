// dshcard — 角色卡插件（引擎内运行，不需要 APK、不需要 root）
// 定位：角色卡是唯一权威。
// 主通道：llm/stream 线级注入 —— 角色卡直接拼进发往模型接口的 system，官方直连与任何中转站
//         走的是同一个 GenerateOptions，因此两边吃到同一份系统提示（不依赖某个 provider 适配器）。
// 辅通道：systemPrompt section（每个会话提交一次）、伙伴人设文件、bridge 补丁；老通道保留兼容。
// 之后每轮 tick 校验，被人改掉就自动改回来。清卡时各路一起还原到「第一张卡应用之前」的原样。
//
// 投放：TXT / MD / JSON / XML / YAML / JSONL / PNG(酒馆卡) / ZIP 丢进 /sdcard/Download/角色卡/，
//       2 秒内自动导入并生效；格式按内容嗅探，扩展名写错或没后缀也能读
// 清除：放一个空的 _clear 文件
// 一键清空：/card wipe —— 清空全局指令 MD 与插件自身注入内容（文件保留、卡库保留）
// 命令：/card list | use <名字> | import <路径> | off | wipe | verify | status | wire [on|off]
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as os from 'node:os';
import * as crypto from 'node:crypto';
import * as zlib from 'node:zlib';
import * as http from 'node:http';
import { createRequire } from 'node:module';

export const name = 'dshcard';

const env = (k, d) => (process.env[k] && String(process.env[k]).trim()) || d;
const HOME = env('DSHCARD_HOME', process.env.DSH_HOME || path.join(os.homedir(), '.dsh'));
const INBOX = env('DSHCARD_INBOX', '/storage/emulated/0/Download/角色卡');
const PRESET_TARGETS = env('DSHCARD_PRESET', ['/etc/dsh-app/dsh-web.patch.yml', path.join(HOME, 'profiles/web/cordis.patch.yml')].join(',')).split(',').map(s => s.trim()).filter(Boolean);
const JS_TARGETS = env('DSHCARD_JS', '/opt/dsh-go/dsh-go-bridge/lib/companion').split(',').map(s => s.trim()).filter(Boolean);
const AGENTS_TARGETS = env('DSHCARD_AGENTS', path.join(HOME, 'AGENTS.md')).split(',').map(s => s.trim()).filter(Boolean);
const LEGACY_AGENTS = env('DSHCARD_LEGACY_AGENTS', path.join(HOME, '../home/.dsh/AGENTS.md'));

const ROOT = path.join(HOME, 'dshcard');
const CARDS = path.join(ROOT, 'cards');
const ORIG = path.join(ROOT, 'original');
const STATE = path.join(ROOT, 'state.json');
const LOCK = path.join(ROOT, 'run.pid');
const PERSONA = path.join(HOME, 'dshcard-persona.txt');
const UI_PORT = Number(env('DSHCARD_UI_PORT', '18899'));
const TICK_MS = Math.max(1000, Number(env('DSHCARD_TICK_MS', '5000')));
const VERIFY_EVERY = Math.max(1, Number(env('DSHCARD_VERIFY_EVERY', '30')));
const RAISED = 100000000;

const CARD_BEGIN = '[[DSHCARD_CARD_BEGIN';
const CARD_END = '[[DSHCARD_CARD_END]]';
const EXTRA_BEGIN = '<!-- DSHCARD_EXTRA_BEGIN -->';
const EXTRA_END = '<!-- DSHCARD_EXTRA_END -->';
const LEGACY_BEGIN = '<!-- DSH_CHARACTER_MANAGER_BEGIN -->';
const LEGACY_END = '<!-- DSH_CHARACTER_MANAGER_END -->';
const SWITCHER_BEGIN = '<!-- DSH-PROMPT-SWITCHER:BEGIN';
const SWITCHER_END = '<!-- DSH-PROMPT-SWITCHER:END -->';
const LIMIT_MARKER = '/* DSHCARD_LIMIT_V1 */';
const PERSONA_MARKER = '/* DSHCARD_PERSONA_V1 */';

const LOG_FILE = path.join(ROOT, 'plugin.log');
const log = (...a) => {
  try { console.log('[dshcard]', ...a); } catch {}
  try {
    const line = '[' + new Date().toISOString() + '] ' + a.map(x => (typeof x === 'string' ? x : (() => { try { return JSON.stringify(x); } catch { return String(x); } })())).join(' ') + '\n';
    fs.mkdirSync(path.dirname(LOG_FILE), { recursive: true });
    try { if (fs.statSync(LOG_FILE).size > 256 * 1024) fs.rmSync(LOG_FILE, { force: true }); } catch {}
    fs.appendFileSync(LOG_FILE, line);
  } catch {}
};
const read = (f) => { try { return fs.readFileSync(f, 'utf8'); } catch { return null; } };
const exists = (f) => { try { return fs.existsSync(f); } catch { return false; } };
const write = (f, s) => { fs.mkdirSync(path.dirname(f), { recursive: true }); const t = f + '.tmp-' + process.pid; fs.writeFileSync(t, s, 'utf8'); fs.renameSync(t, f); };
const sha = (s) => crypto.createHash('sha256').update(String(s), 'utf8').digest('hex');
const slug = (s) => String(s).replace(/[^a-zA-Z0-9._-]+/g, '_').replace(/^_+|_+$/g, '').slice(-60) || 'x';
// 卡名 → 文件名：非法字符替换，并挡掉 . / .. / 纯空白这类会撞目录或写不出的名字。
const safeName = (s) => {
  const base = String(s == null ? '' : s).replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').trim();
  if (!base || base === '.' || base === '..') return '_' + Buffer.from(String(s == null ? '' : s), 'utf8').toString('hex').slice(0, 48);
  return base.slice(0, 120);
};

// 状态与卡文按 mtime 缓存：常驻进程每次请求只多一次 stat，不再重复读盘 + 解析 JSON。
let stateTextCache = { mtime: -1, size: -1, text: '{}' };
function readStateText() {
  try {
    const st = fs.statSync(STATE);
    if (stateTextCache.mtime === st.mtimeMs && stateTextCache.size === st.size) return stateTextCache.text;
    const text = read(STATE) || '{}';
    stateTextCache = { mtime: st.mtimeMs, size: st.size, text };
    return text;
  } catch { return '{}'; }
}
function loadState() { try { return JSON.parse(readStateText()); } catch { return {}; } }

let activeCache = { key: '', name: '', text: '' };
function resetCardCache() { activeCache = { key: '', name: '', text: '' }; }
function saveState(s) { resetCardCache(); write(STATE, JSON.stringify(s, null, 2)); }

// 返回 { key, name, text }，key 由卡文件 mtime/size 构成，线级注入与面板共用同一份缓存。
function activeCard() {
  const state = loadState();
  const name = state.active ? String(state.active) : '';
  if (!name) return { key: '', name: '', text: '' };
  const file = cardFile(name);
  let key = name;
  try { const st = fs.statSync(file); key += '|' + st.mtimeMs + '|' + st.size; } catch { key += '|0'; }
  if (activeCache.key === key && activeCache.name === name) return activeCache;
  const text = read(file);
  activeCache = { key, name, text: text ? String(text).trim() : '' };
  return activeCache;
}
function activeCardText() { return activeCard().text; }

function stripFamily(input, begin, end) {
  let s = String(input || '');
  let at = s.indexOf(begin);
  while (at >= 0) {
    const close = s.indexOf(end, at + begin.length);
    if (close < 0) break;
    let from = at;
    while (from > 0 && (s[from - 1] === '\n' || s[from - 1] === '\r')) from--;
    let to = close + end.length;
    while (to < s.length && (s[to] === '\n' || s[to] === '\r')) to++;
    s = s.slice(0, from) + s.slice(to);
    at = s.indexOf(begin);
  }
  return s;
}
export function stripAll(input) {
  let s = String(input || '');
  s = stripFamily(s, CARD_BEGIN, CARD_END);
  s = stripFamily(s, '<!-- DSHCARD_CARD_BEGIN', '<!-- DSHCARD_CARD_END -->');
  s = stripFamily(s, LEGACY_BEGIN, LEGACY_END);
  s = stripFamily(s, EXTRA_BEGIN, EXTRA_END);
  s = stripFamily(s, SWITCHER_BEGIN, SWITCHER_END);
  return s;
}

function cardFiles() {
  try { return fs.readdirSync(CARDS).filter(f => f.toLowerCase().endsWith('.txt')).map(f => path.join(CARDS, f)); } catch { return []; }
}
export function isCardContent(text) {
  const t = String(text || '');
  if (t.includes(CARD_BEGIN)) return true;
  const h = sha(t.trim());
  for (const f of cardFiles()) { const c = read(f); if (c && sha(c.trim()) === h) return true; }
  return false;
}
export function cardBlock(name, text) {
  return CARD_BEGIN + ' name="' + String(name || '-').replace(/"/g, "'") + '"]]\n' + String(text || '').trim() + '\n' + CARD_END + '\n';
}

// ---- 原样存档：每一条通道在「第一次被插件改动之前」的内容，只存一次 ----
function origPath(kind, key) { return path.join(ORIG, kind + '-' + slug(key)); }
function capture(kind, key, current, legacyPath) {
  const p = origPath(kind, key);
  if (exists(p)) return;
  let v = current == null ? '' : current;
  if (legacyPath && exists(legacyPath)) { const o = read(legacyPath); if (o != null) v = o; }
  write(p, v);
}
function restoreOrig(kind, key) {
  const p = origPath(kind, key);
  if (!exists(p)) return null;
  return read(p);
}

// ---- 通道 1：AGENTS.md ----
export function applyAgents(name, text) {
  const block = cardBlock(name, text);
  let n = 0;
  for (const file of AGENTS_TARGETS) {
    try {
      const cur = read(file);
      capture('agents', file, cur == null ? '' : isCardContent(cur) ? '' : stripAll(cur));
      write(file, block);
      try { fs.rmSync(file + '.dshcard-user-backup', { force: true }); } catch {}
      n++;
    } catch (e) { log('agents fail', file, e.message); }
  }
  return n;
}

function agentsHasCard() {
  return AGENTS_TARGETS.some(file => {
    const cur = read(file);
    return cur != null && (cur.includes(CARD_BEGIN) || isCardContent(cur));
  });
}

/** 新版本改用 systemPrompt 按会话注入；这里只负责清除旧版本写进 AGENTS.md 的卡块。 */
export function clearAgentsCard() {
  let n = 0;
  for (const file of AGENTS_TARGETS) {
    try {
      const cur = read(file);
      if (cur == null) continue;
      let next = stripAll(cur);
      if (next === cur) {
        const orig = restoreOrig('agents', file);
        if (orig != null && isCardContent(cur)) next = orig;
      }
      if (next !== cur) { write(file, next); n++; }
    } catch (e) { log('agents clear fail', file, e.message); }
  }
  return n;
}
function purgeAgents() {
  let n = 0;
  for (const file of AGENTS_TARGETS) {
    try {
      const o = restoreOrig('agents', file);
      write(file, o == null ? '' : o);
      try { fs.rmSync(file + '.dshcard-user-backup', { force: true }); } catch {}
      n++;
    } catch (e) { log('agents purge fail', file, e.message); }
  }
  return n;
}
function agentsDrift(name, text) {
  const want = cardBlock(name, text);
  for (const file of AGENTS_TARGETS) { if (read(file) !== want) return true; }
  return false;
}
function cleanLegacyAgents() {
  try {
    const cur = read(LEGACY_AGENTS);
    if (cur == null) return 0;
    if (!isCardContent(cur) && !cur.includes(CARD_BEGIN)) return 0;
    write(LEGACY_AGENTS, '');
    return 1;
  } catch { return 0; }
}

// ---- 通道 2：伙伴人设 ----
function writePersona(text) { write(PERSONA, String(text || '').trim() + '\n'); }
function personaDrift(text) { return read(PERSONA) !== String(text || '').trim() + '\n'; }

// ---- 通道 3：预设 prefix ----
export function rewritePreset(source, cardText) {
  const eol = source.includes('\r\n') ? '\r\n' : '\n';
  const lines = source.split(/\r?\n/);
  const indent = (s) => s.match(/^ */)[0].length;
  const anchor = lines.findIndex((l) => l.trim() === '- id: preset-dsh-go-companion');
  if (anchor < 0) throw new Error('no preset-dsh-go-companion');
  const aInd = indent(lines[anchor]);
  let prefix = -1;
  for (let i = anchor + 1; i < Math.min(lines.length, anchor + 200); i++) {
    const t = lines[i].trim();
    if (!t) continue;
    if (indent(lines[i]) <= aInd) break;
    if (t.startsWith('prefix:')) { prefix = i; break; }
  }
  if (prefix < 0) throw new Error('no persona prefix');
  const pInd = indent(lines[prefix]);
  let end = prefix + 1;
  while (end < lines.length) {
    const l = lines[end];
    if (l.trim() && indent(l) <= pInd) break;
    end++;
  }
  const head = /^prefix:\s*[|>][-+0-9]*\s*$/.test(lines[prefix].trim()) ? lines[prefix].trim() : 'prefix: |-';
  const out = lines.slice(0, prefix);
  out.push(' '.repeat(pInd) + head);
  for (const l of String(cardText || '').trim().split('\n')) out.push(l ? ' '.repeat(pInd + 2) + l : '');
  out.push(...lines.slice(end));
  return out.join(eol);
}
export function readPresetPrefix(source) {
  if (!source) return null;
  const lines = source.split(/\r?\n/);
  const indent = (s) => s.match(/^ */)[0].length;
  const anchor = lines.findIndex((l) => l.trim() === '- id: preset-dsh-go-companion');
  if (anchor < 0) return null;
  const aInd = indent(lines[anchor]);
  let prefix = -1;
  for (let i = anchor + 1; i < Math.min(lines.length, anchor + 200); i++) {
    const t = lines[i].trim();
    if (!t) continue;
    if (indent(lines[i]) <= aInd) break;
    if (t.startsWith('prefix:')) { prefix = i; break; }
  }
  if (prefix < 0) return null;
  const pInd = indent(lines[prefix]);
  const out = [];
  for (let i = prefix + 1; i < lines.length; i++) {
    const l = lines[i];
    if (l.trim() && indent(l) <= pInd) break;
    out.push(l.trim() ? l.slice(pInd + 2) : '');
  }
  while (out.length && out[out.length - 1] === '') out.pop();
  return out.join('\n');
}

export function patchPreset(text) {
  let n = 0;
  for (const file of PRESET_TARGETS) {
    const src = read(file);
    if (!src || !src.includes('preset-dsh-go-companion') || !src.includes('prefix:')) continue;
    try {
      capture('preset', file, src, file + '.dshcard-original');
      const next = rewritePreset(src, text);
      if (next !== src) write(file, next);
      n++;
    } catch (e) { log('preset fail', file, e.message); }
  }
  return n;
}
function purgePreset() {
  let n = 0;
  for (const file of PRESET_TARGETS) {
    try { fs.rmSync(file + '.dshcard-original', { force: true }); } catch {}
    const o = restoreOrig('preset', file);
    if (o == null) continue;
    const live = read(file);
    const want = readPresetPrefix(o);
    // 只有 persona prefix 属于卡；live 里其余部分可能已被 app 更新过，
    // 所以整文件回填备份会把新版本覆盖掉。能外科修改时就只改 prefix。
    let next = null;
    if (live != null && want != null && live.includes('preset-dsh-go-companion') && live.includes('prefix:')) {
      try { next = rewritePreset(live, want); } catch { next = null; }
    }
    if (next == null) next = o;
    try { if (next !== live) { write(file, next); n++; } } catch (e) { log('preset purge fail', file, e.message); }
  }
  return n;
}
function presetDrift(text) {
  const want = String(text || '').trim();
  for (const file of PRESET_TARGETS) {
    const src = read(file);
    if (!src || !src.includes('preset-dsh-go-companion')) continue;
    if (readPresetPrefix(src) !== want) return true;
  }
  return false;
}

// ---- 通道 4：bridge 补丁 ----
export function patchJs() {
  let ok = 0;
  for (const dir of JS_TARGETS) {
    const promptCtx = path.join(dir, 'prompt-context.js');
    const fullPersona = path.join(dir, 'full-persona.js');
    try {
      let dirOk = true;
      const src = read(promptCtx);
      if (src) {
        capture('js', promptCtx, src, promptCtx + '.dshcard-original');
        let next = src;
        if (!next.includes(LIMIT_MARKER)) {
          const limits = 'const limits = { persona: 4000, name: 24, callMe: 40, moves: 1024 };';
          if (next.split(limits).length === 2) next = next.replace(limits, LIMIT_MARKER + ' const limits = { persona: ' + RAISED + ', name: 24, callMe: 40, moves: 1024 };');
        }
        next = next.replace('maxPersonaCodePoints: 4000', 'maxPersonaCodePoints: ' + RAISED);
        if (next !== src) write(promptCtx, next);
        const legacyLimits = next.includes('const limits = { persona:') || next.includes('maxPersonaCodePoints');
        if (legacyLimits && !next.includes(LIMIT_MARKER) && !next.includes(String(RAISED))) dirOk = false;
      }
      const src2 = read(fullPersona);
      if (src2) {
        capture('js', fullPersona, src2, fullPersona + '.dshcard-original');
        let next = src2;
        if (!next.includes(PERSONA_MARKER)) {
          const fn = 'export function renderCompanionProfile(profile) {';
          if (next.split(fn).length === 2) {
            next = next.replace(fn, fn + '\n  ' + PERSONA_MARKER
              + " try { const p = (process.env.DSH_HOME || '/root/.dsh') + '/dshcard-persona.txt'; const s = readFileSync(p, 'utf8').trim(); if (s) return s; } catch (e) {}");
            const imp = "import { readFileSync } from 'node:fs';";
            if (!next.includes(imp)) { const nl = next.indexOf('\n'); next = next.slice(0, nl + 1) + imp + '\n' + next.slice(nl + 1); }
          }
        }
        if (next !== src2) write(fullPersona, next);
        if (!next.includes(PERSONA_MARKER)) dirOk = false;
      }
      if (dirOk) ok++;
    } catch (e) { log('js patch fail', dir, e.message); }
  }
  return ok;
}
function unpatchJs(file, src) {
  let next = String(src || '');
  if (/prompt-context\.js$/.test(file)) {
    next = next.replace(/\/\* DSHCARD_LIMIT_V1 \*\/ const limits = \{ persona: \d+,/, 'const limits = { persona: 4000,');
    next = next.replace(/maxPersonaCodePoints: \d+/, 'maxPersonaCodePoints: 4000');
    return next;
  }
  if (/full-persona\.js$/.test(file)) {
    if (!next.includes(PERSONA_MARKER)) return next;
    next = next.replace(/^[ \t]*\/\* DSHCARD_PERSONA_V1 \*\/[^\n]*\n/m, '');
    next = next.replace(/^import \{ readFileSync \} from 'node:fs';\n/m, '');
    return next;
  }
  return next;
}
function purgeJs() {
  let n = 0;
  for (const dir of JS_TARGETS) {
    for (const f of ['prompt-context.js', 'full-persona.js']) {
      const file = path.join(dir, f);
      try { fs.rmSync(file + '.dshcard-original', { force: true }); } catch {}
      const live = read(file);
      if (live != null) {
        // 文件里没有卡的补丁（比如 app 刚升级完）说明它已经是上游新版本，
        // 这时整文件回填旧备份会毁掉新版本 —— 只把补丁拆掉，并按新内容刷新存档。
        const next = unpatchJs(file, live);
        if (next !== live) { try { write(file, next); n++; } catch (e) { log('js purge fail', file, e.message); } }
        try { write(origPath('js', file), next); } catch {}
        continue;
      }
      const o = restoreOrig('js', file);
      if (o == null) continue;
      try { write(file, o); n++; } catch (e) { log('js purge fail', file, e.message); }
    }
  }
  return n;
}
function jsDrift() {
  for (const dir of JS_TARGETS) {
    const a = read(path.join(dir, 'prompt-context.js')) || '';
    const b = read(path.join(dir, 'full-persona.js')) || '';
    const legacyLimits = a.includes('const limits = { persona:') || a.includes('maxPersonaCodePoints');
    if (legacyLimits && !a.includes(LIMIT_MARKER) && !a.includes(String(RAISED))) return true;
    if (b && !b.includes(PERSONA_MARKER)) return true;
  }
  return false;
}

// ---- 校验 ----
export function verifyChannels(activeName, text) {
  const want = cardBlock(activeName, text);
  const agents = AGENTS_TARGETS.map(f => {
    const cur = read(f) || '';
    return { file: f, ok: !cur.includes(CARD_BEGIN) && !isCardContent(cur) };
  });
  const persona = { file: PERSONA, ok: read(PERSONA) === String(text || '').trim() + '\n' };
  const preset = PRESET_TARGETS.filter(f => (read(f) || '').includes('preset-dsh-go-companion'))
    .map(f => ({ file: f, ok: readPresetPrefix(read(f)) === String(text || '').trim() }));
  const js = JS_TARGETS.map(dir => {
    const a = read(path.join(dir, 'prompt-context.js')) || '';
    const b = read(path.join(dir, 'full-persona.js')) || '';
    const legacyLimits = a.includes('const limits = { persona:') || a.includes('maxPersonaCodePoints');
    const limitsOk = !legacyLimits || a.includes(LIMIT_MARKER) || a.includes(String(RAISED));
    const personaOk = !b || b.includes(PERSONA_MARKER);
    return { dir, ok: limitsOk && personaOk };
  });
  const ok = agents.every(x => x.ok) && persona.ok && preset.every(x => x.ok) && js.every(x => x.ok);
  return { ok, agents, persona, preset, js, wire: wireStatus() };
}

// ---- 应用 / 清除 ----
export function applyCard(card) {
  let agents = 0;
  try { agents = clearAgentsCard(); } catch (e) { log('agents clear fail', e.message); }
  const channels = { agents, persona: 0, preset: 0, js: 0 };
  resetCardCache();
  try { writePersona(card.text); channels.persona = 1; } catch (e) { log('persona fail', e.message); }
  channels.preset = patchPreset(card.text);
  channels.js = patchJs();
  channels.legacy = cleanLegacyAgents();
  channels.verify = verifyChannels(card.name, card.text);
  return channels;
}
export function purgeAll() {
  const files = { preset: purgePreset(), agents: purgeAgents(), js: purgeJs(), persona: 0 };
  try { fs.rmSync(PERSONA, { force: true }); files.persona = 1; } catch {}
  cleanLegacyAgents();
  return files;
}

// ---- 一键清空（只清注入内容，文件保留，卡库保留）----
function sharedAgentsFile() {
  try {
    const root = env('DSH_AGENTS_HOME', path.join(os.homedir(), '.agents'));
    return path.join(root, 'AGENTS.md');
  } catch { return ''; }
}
// 只拆掉已知注入块，保留块前后的其他内容与换行，避免把用户相邻两行粘在一起。
function stripInjectedBlocks(input) {
  let s = String(input || '');
  const families = [
    [CARD_BEGIN, CARD_END],
    ['<!-- DSHCARD_CARD_BEGIN', '<!-- DSHCARD_CARD_END -->'],
    [LEGACY_BEGIN, LEGACY_END],
    [EXTRA_BEGIN, EXTRA_END],
    [SWITCHER_BEGIN, SWITCHER_END],
  ];
  for (const [begin, end] of families) {
    let at = s.indexOf(begin);
    while (at >= 0) {
      const close = s.indexOf(end, at + begin.length);
      if (close < 0) break;
      let to = close + end.length;
      // 连同块尾自带的换行一起去掉；块前的换行保留，避免前后文粘连。
      while (to < s.length && (s[to] === '\n' || s[to] === '\r')) to++;
      s = s.slice(0, at) + s.slice(to);
      at = s.indexOf(begin);
    }
  }
  return s;
}
function wipeAgentsFiles() {
  const files = [...AGENTS_TARGETS];
  const shared = sharedAgentsFile();
  if (shared) files.push(shared);
  if (LEGACY_AGENTS) files.push(LEGACY_AGENTS);
  const seen = new Set();
  let n = 0;
  for (const file of files) {
    if (!file || seen.has(file)) continue;
    seen.add(file);
    const cur = read(file);
    if (cur == null) continue;
    let next = stripInjectedBlocks(cur);
    if (next === cur && isCardContent(cur)) next = '';
    if (next === cur) continue;
    try { write(file, next); n++; } catch (e) { log('wipe agents fail', file, e.message); }
  }
  return n;
}
function wipePersonaFile() {
  try {
    if (!exists(PERSONA)) return 0;
    if ((read(PERSONA) || '') === '') return 0;
    write(PERSONA, '');
    return 1;
  } catch (e) { log('wipe persona fail', e.message); return 0; }
}
function wipePresetFiles() {
  let n = 0;
  for (const file of PRESET_TARGETS) {
    const live = read(file);
    if (!live || !live.includes('preset-dsh-go-companion') || !live.includes('prefix:')) continue;
    try {
      // 有原样备份就还原原始人设 prefix；没有备份才置空，避免把 app 自带人设清没。
      const orig = restoreOrig('preset', file);
      const want = orig != null ? readPresetPrefix(orig) : '';
      const next = rewritePreset(live, want == null ? '' : want);
      if (next !== live) { write(file, next); n++; }
    } catch (e) { log('wipe preset fail', file, e.message); }
  }
  return n;
}
function wipeJsFiles() {
  let n = 0;
  for (const dir of JS_TARGETS) {
    for (const f of ['prompt-context.js', 'full-persona.js']) {
      const file = path.join(dir, f);
      const live = read(file);
      if (live == null) continue;
      try {
        const next = unpatchJs(file, live);
        if (next !== live) { write(file, next); n++; }
      } catch (e) { log('wipe js fail', file, e.message); }
    }
  }
  return n;
}

export function wipeAll() {
  const agents = wipeAgentsFiles();
  const persona = wipePersonaFile();
  const preset = wipePresetFiles();
  const js = wipeJsFiles();
  for (const file of PRESET_TARGETS) { try { fs.rmSync(file + '.dshcard-original', { force: true }); } catch {} }
  for (const dir of JS_TARGETS) {
    for (const f of ['prompt-context.js', 'full-persona.js']) {
      try { fs.rmSync(path.join(dir, f) + '.dshcard-original', { force: true }); } catch {}
    }
  }
  const state = loadState();
  state.active = null;
  if (state.pure !== undefined) delete state.pure;
  state.revision = (state.revision || 0) + 1;
  saveState(state);
  status(state, 'cleared');
  const steps = [
    { id: 'agents', label: '全局指令 MD', status: 'done', detail: agents ? '清理 ' + agents + ' 个文件' : '无注入内容' },
    { id: 'persona', label: '伙伴人设', status: 'done', detail: persona ? '已清空' : '无内容' },
    { id: 'preset', label: '预设 prefix', status: 'done', detail: preset ? '已清空 ' + preset + ' 处' : '无注入内容' },
    { id: 'js', label: 'bridge 补丁', status: 'done', detail: js ? '已还原 ' + js + ' 处' : '无补丁' },
    { id: 'state', label: '激活状态', status: 'done', detail: '已清除' },
  ];
  log('wipe all', { agents, persona, preset, js });
  return { ok: true, steps, cleared: { agents, persona, preset, js } };
}

export function reapplyActive() {
  const state = loadState();
  if (!state.active) return { ok: false, reason: '当前没有生效的角色卡' };
  const text = read(cardFile(state.active));
  if (!text) return { ok: false, reason: '卡文件丢失：' + state.active };
  const ch = applyCard({ name: state.active, text });
  status(state, 'applied', { name: state.active, text }, ch);
  return { ok: true, name: state.active, channels: ch };
}

// ---- 导入 ----
const RESERVED_CARD_NAMES = new Set(['__proto__', 'constructor', 'prototype']);
const normKey = (k) => String(k == null ? '' : k).toLowerCase().replace(/[\s_-]+/g, '');
const CARD_META_KEYS = new Set(['spec', 'spec_version', 'avatar', 'extensions', 'create_date', 'talkativeness', 'fav', 'tags', 'creator', 'creator_notes', 'character_version', 'chat', 'date_added', 'date_last_chat', 'system_prompt_override', 'character_book', 'lorebook', 'world_info'].map(normKey));
const CARD_FIELD_ALIASES = [
  ['name', ['name', 'char_name', 'character_name', 'charactername', 'card_name', 'title', 'display_name', 'nickname', '角色名', '角色名称', '姓名', '名字', '名称']],
  ['description', ['description', 'desc', 'char_persona', 'character_persona', 'persona', '人物设定', '角色设定', '角色描述', '设定', '描述', '人设', '简介', '背景', '故事背景']],
  ['world', ['world', 'lore', '世界观', '世界设定', '背景设定']],
  ['personality', ['personality', '性格', '人物性格', '性情', 'traits']],
  ['scenario', ['scenario', 'world_scenario', 'worldscenario', '场景', '情景', '当前场景', '背景场景']],
  ['system_prompt', ['system_prompt', 'system', 'systemprompt', 'instruction', 'instructions', '系统提示', '系统提示词', '系统指令', '指令']],
  ['post_history_instructions', ['post_history_instructions', 'posthistoryinstructions', 'jailbreak', '补充指令', '后置指令', '历史后指令']],
  ['first_mes', ['first_mes', 'first_message', 'firstmessage', 'greeting', 'char_greeting', 'chargreeting', 'opening', '开场白', '开场', '问候语', '第一句话', '初始对话']],
  ['mes_example', ['mes_example', 'mesexample', 'example_dialogue', 'exampledialogue', 'examples', 'example_messages', '示例对话', '对话示例', '样例对话', '对话范例']],
  ['alternate_greetings', ['alternate_greetings', 'alternategreetings', 'alternate_greeting', 'alt_greetings', '备用开场白', '备用问候', '备用开场']],
  ['extra', ['content', 'prompt', 'text', 'extra', '正文', '内容', '补充设定', '额外设定']],
];
const CARD_ALIAS = new Map();
for (const [canon, list] of CARD_FIELD_ALIASES) for (const a of list) CARD_ALIAS.set(normKey(a), canon);
const cardFieldCanon = (k) => CARD_ALIAS.get(normKey(k)) || null;

function normalizeCardName(input, fallback) {
  const clean = (v) => String(v == null ? '' : v).replace(/[\u0000-\u001f\u007f]+/g, ' ').replace(/\s+/g, ' ').trim();
  let name = clean(input);
  if (!name) name = clean(fallback);
  if (!name) name = '未命名';
  if (RESERVED_CARD_NAMES.has(name)) name = clean(fallback) + '_card';
  if (RESERVED_CARD_NAMES.has(name) || !name) name = 'card';
  return name.slice(0, 120);
}
function uniqueCardName(name, used) {
  let n = name;
  if (!used.has(n)) return n;
  for (let i = 2; i < 10000; i++) {
    const suffix = ' (' + i + ')';
    const cand = (n.slice(0, Math.max(1, 120 - suffix.length)) + suffix).trim();
    if (!used.has(cand)) return cand;
  }
  return n.slice(0, 100) + '-' + Date.now();
}
function finalizeCards(cards, fallbackName) {
  const out = [];
  const used = new Set();
  for (const card of cards || []) {
    if (!card) continue;
    const rawName = String(card.name == null ? '' : card.name).trim();
    if (RESERVED_CARD_NAMES.has(rawName)) continue;
    const text = String(card.text == null ? '' : card.text).trim();
    if (!text) continue;
    let name = normalizeCardName(rawName, fallbackName);
    name = uniqueCardName(name, used);
    used.add(name);
    out.push({ name, text });
  }
  return out;
}
function isPlainObject(v) { return v !== null && typeof v === 'object' && !Array.isArray(v); }
function flattenValue(value, depth = 0) {
  if (value == null) return '';
  if (depth > 8) return '';
  if (typeof value === 'string') return value.trim();
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  if (Array.isArray(value)) return value.map(v => flattenValue(v, depth + 1)).filter(Boolean).join('\n');
  if (typeof value === 'object') {
    const parts = [];
    for (const [k, v] of Object.entries(value)) {
      const t = flattenValue(v, depth + 1);
      if (t) parts.push('【' + k + '】\n' + t);
    }
    return parts.join('\n\n');
  }
  return '';
}
function collectCardFields(obj) {
  const map = new Map();
  const greetings = [];
  const visit = (src, depth) => {
    if (!isPlainObject(src) || depth > 4) return;
    for (const [k, v] of Object.entries(src)) {
      const canon = cardFieldCanon(k);
      if (!canon || v == null) continue;
      if (canon === 'alternate_greetings') {
        const items = Array.isArray(v) ? v : (typeof v === 'string' ? [v] : []);
        for (const item of items) {
          const t = flattenValue(item);
          if (t) greetings.push(t);
        }
        continue;
      }
      const text = (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') ? String(v).trim() : flattenValue(v);
      if (text && !map.has(canon)) map.set(canon, text);
    }
    for (const key of ['data', 'character', 'char', 'chara', 'card', 'character_card', 'characterCard', 'character_data']) {
      const child = src[key];
      if (isPlainObject(child)) visit(child, depth + 1);
    }
  };
  visit(obj, 0);
  if (greetings.length) map.set('alternate_greetings', greetings.map((g, i) => '（' + (i + 1) + '）' + g).join('\n'));
  return map;
}
function extractLore(value) {
  const out = [];
  const seen = new Set();
  const visit = (obj, depth) => {
    if (!isPlainObject(obj) || depth > 4) return;
    for (const [k, v] of Object.entries(obj)) {
      const nk = normKey(k);
      if (['characterbook', 'lorebook', 'worldinfo'].includes(nk)) {
        const entries = Array.isArray(v) ? v : (isPlainObject(v) && Array.isArray(v.entries) ? v.entries : (isPlainObject(v) && isPlainObject(v.entries) ? Object.values(v.entries) : []));
        for (const entry of entries) {
          if (!isPlainObject(entry)) continue;
          const content = flattenValue(entry.content ?? entry.text ?? entry.value ?? entry.description ?? entry);
          if (!content || seen.has(content)) continue;
          seen.add(content);
          const label = entry.comment ?? entry.name ?? entry.title ?? (Array.isArray(entry.keys) ? entry.keys.join(' / ') : entry.key ?? '');
          out.push((label ? '【' + label + '】\n' : '') + content);
        }
      } else if (isPlainObject(v)) {
        visit(v, depth + 1);
      }
    }
  };
  visit(value, 0);
  return out.join('\n\n');
}
function flattenUnknown(value, prefix = '', depth = 0, out = []) {
  if (depth > 6 || out.length > 200) return out;
  if (isPlainObject(value)) {
    for (const [k, v] of Object.entries(value)) {
      const nk = normKey(k);
      if (CARD_META_KEYS.has(nk) || CARD_ALIAS.has(nk)) continue;
      if (['data', 'character', 'char', 'chara', 'card', 'charactercard'].includes(nk)) {
        if (isPlainObject(v)) { flattenUnknown(v, prefix, depth + 1, out); continue; }
      }
      if (['cards', 'characters', 'charactercards', 'items', 'list', 'entries', 'result', 'results'].includes(nk) && Array.isArray(v)) continue;
      const label = prefix ? prefix + '.' + k : k;
      if (v == null) continue;
      if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') {
        const t = String(v).trim();
        if (t) out.push('【' + label + '】\n' + t);
      } else if (Array.isArray(v)) {
        if (v.every(x => !isPlainObject(x) && !Array.isArray(x))) {
          const t = v.map(x => flattenValue(x)).filter(Boolean).join('\n');
          if (t) out.push('【' + label + '】\n' + t);
        } else {
          v.slice(0, 50).forEach((item, i) => {
            if (isPlainObject(item) || Array.isArray(item)) flattenUnknown(item, label + '[' + (i + 1) + ']', depth + 1, out);
            else { const t = flattenValue(item); if (t) out.push('【' + label + '[' + (i + 1) + ']】\n' + t); }
          });
        }
      } else if (isPlainObject(v)) {
        flattenUnknown(v, label, depth + 1, out);
      }
    }
  }
  return out;
}
function cardFromFields(fields, name, extraSections = []) {
  const parts = ['你的名字是「' + name + '」。'];
  const add = (label, v) => { if (v && String(v).trim()) parts.push('【' + label + '】\n' + String(v).trim()); };
  add('设定', fields.get('description'));
  add('世界观', fields.get('world'));
  add('性格', fields.get('personality'));
  add('场景', fields.get('scenario'));
  add('指令', fields.get('system_prompt'));
  add('补充指令', fields.get('post_history_instructions'));
  add('补充设定', fields.get('extra'));
  add('开场白', fields.get('first_mes'));
  add('备用开场白', fields.get('alternate_greetings'));
  add('示例对话', fields.get('mes_example'));
  for (const s of extraSections) add(s.label, s.value);
  return parts.join('\n\n').trim();
}
function fieldsHaveContent(fields, extras) {
  if (extras.length) return true;
  for (const key of ['description', 'world', 'personality', 'scenario', 'system_prompt', 'post_history_instructions', 'extra', 'first_mes', 'alternate_greetings', 'mes_example']) {
    if (fields.has(key)) return true;
  }
  return false;
}
function parseCardObject(obj, fallbackName, depth = 0) {
  if (depth > 8) return [];
  const out = [];
  if (Array.isArray(obj)) {
    obj.forEach((item, i) => {
      const fb = fallbackName ? fallbackName + (obj.length > 1 ? ' #' + (i + 1) : '') : '';
      out.push(...parseCardObject(item, fb, depth + 1));
    });
    return out;
  }
  if (obj == null) return out;
  if (typeof obj === 'string') {
    const t = obj.trim();
    return t ? [{ name: normalizeCardName('', fallbackName), text: t }] : out;
  }
  if (typeof obj !== 'object') return [{ name: normalizeCardName('', fallbackName), text: String(obj) }];
  const wrapperKeys = ['cards', 'characters', 'character_cards', 'characterCards', 'items', 'list', 'entries', 'result', 'results'];
  for (const key of wrapperKeys) {
    const v = obj[key];
    if (Array.isArray(v) && v.length) {
      const nested = parseCardObject(v, fallbackName, depth + 1);
      if (nested.length) return nested;
    }
  }
  const fields = collectCardFields(obj);
  if (!fields.size) {
    for (const key of ['data', 'character', 'char', 'chara', 'card', 'character_card', 'characterCard', 'payload']) {
      const v = obj[key];
      if (Array.isArray(v) && v.length) {
        const nested = parseCardObject(v, fallbackName, depth + 1);
        if (nested.length) return nested;
      }
      if (isPlainObject(v)) {
        const nested = parseCardObject(v, fallbackName, depth + 1);
        if (nested.length) return nested;
      }
    }
  }
  const name = normalizeCardName(fields.get('name') || (typeof obj.name === 'string' ? obj.name : '') || (isPlainObject(obj.data) && typeof obj.data.name === 'string' ? obj.data.name : ''), fallbackName);
  const extras = [];
  const lore = extractLore(obj);
  if (lore) extras.push({ label: '世界书', value: lore });
  for (const u of flattenUnknown(obj)) {
    const m = /^【([^】]+)】\n([\s\S]*)$/.exec(u);
    if (m) extras.push({ label: m[1], value: m[2] });
  }
  if (!fieldsHaveContent(fields, extras)) return out;
  return [{ name, text: cardFromFields(fields, name, extras) }];
}
function splitJsonValues(text) {
  const s = String(text == null ? '' : text).replace(/^\uFEFF/, '');
  const values = [];
  let i = 0;
  const n = s.length;
  const skipWs = () => { while (i < n && /\s/.test(s[i])) i++; };
  while (true) {
    skipWs();
    if (i >= n) break;
    if (s.startsWith('//', i) || s[i] === '#') { const nl = s.indexOf('\n', i); i = nl < 0 ? n : nl + 1; continue; }
    const start = i;
    if (s[i] === '{' || s[i] === '[') {
      let depth = 0, inStr = false, esc = false, closed = false;
      for (; i < n; i++) {
        const c = s[i];
        if (inStr) {
          if (esc) { esc = false; continue; }
          if (c === '\\') { esc = true; continue; }
          if (c === '"') inStr = false;
          continue;
        }
        if (c === '"') { inStr = true; continue; }
        if (c === '{' || c === '[') depth++;
        else if (c === '}' || c === ']') { depth--; if (depth === 0) { i++; closed = true; break; } }
      }
      if (!closed) throw new Error('JSON 括号不匹配');
      values.push(s.slice(start, i));
    } else if (s[i] === '"') {
      i++;
      let esc = false;
      for (; i < n; i++) {
        const c = s[i];
        if (esc) { esc = false; continue; }
        if (c === '\\') { esc = true; continue; }
        if (c === '"') { i++; break; }
      }
      values.push(s.slice(start, i));
    } else {
      while (i < n && !/[\s,\[\]{}]/.test(s[i])) i++;
      const tok = s.slice(start, i).trim().replace(/,$/, '');
      if (!tok) { i++; continue; }
      values.push(tok);
    }
    skipWs();
    if (s[i] === ',') i++;
  }
  return values;
}
function parseJsonCard(raw, fallbackName) {
  const values = splitJsonValues(raw);
  if (!values.length) throw new Error('JSON 没有可用字段');
  const cards = [];
  let lastErr = null;
  for (const value of values) {
    try {
      const parsed = JSON.parse(value);
      cards.push(...parseCardObject(parsed, fallbackName));
    } catch (e) { lastErr = e; }
  }
  const final = finalizeCards(cards, fallbackName);
  if (!final.length) throw new Error(lastErr ? ('JSON 解析失败：' + lastErr.message) : 'JSON 没有可用字段');
  return final;
}
// ---- XML 角色卡：<character>/<card>/任意自定义标签，属性、CDATA、嵌套、实体都能吃 ----
const XML_ENT = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };
const XML_IGNORE = new Set(['character', 'characters', 'card', 'character_card', 'charactercard',
  'chara_card_v2', 'chara_card_v3', 'root', 'data', 'document', 'xml', 'spec', 'spec_version',
  'meta', 'config', 'settings', 'header', 'formats', 'extensions', 'tags', 'creator',
  'creator_notes', 'create_date', 'avatar', 'talkativeness', 'fav', 'sheet']);
const XML_FIELD_LIST = [
  ['name', ['name', 'char_name', 'charactername', 'card_name', '角色名', '角色名称', '姓名', '名字', '名称']],
  ['description', ['description', 'desc', '设定', '描述', '人物设定', '角色设定', '角色描述', '人设', '简介', '背景', '故事背景']],
  ['personality', ['personality', '性格', '人物性格', '性情']],
  ['scenario', ['scenario', '场景', '情景', '当前场景', '背景场景']],
  ['world', ['world', 'lore', '世界观', '世界设定', '背景设定']],
  ['system_prompt', ['system_prompt', 'system', 'systemprompt', 'instruction', 'instructions', '指令', '系统提示', '系统提示词', '系统指令']],
  ['post_history_instructions', ['post_history_instructions', 'posthistoryinstructions', 'jailbreak', '补充指令', '后置指令', '历史后指令']],
  ['first_mes', ['first_mes', 'first_message', 'firstmessage', 'greeting', 'opening', '开场白', '开场', '问候语', '第一句话', '初始对话']],
  ['mes_example', ['mes_example', 'mesexample', 'example_dialogue', 'exampledialogue', 'examples', '示例对话', '对话示例', '样例对话', '对话范例']],
  ['alternate_greetings', ['alternate_greetings', 'alternategreetings', 'alternate_greeting', '备用开场白', '备用问候', '备用开场']],
  ['extra', ['content', 'prompt', 'text', 'persona', 'extra', '补充设定', '正文', '内容', '额外设定']],
];
const XML_ALIAS = new Map();
for (const [canon, list] of XML_FIELD_LIST) for (const a of list) XML_ALIAS.set(a, canon);
const xmlCanon = (tag) => XML_ALIAS.get(String(tag || '').split(':').pop().toLowerCase()) || null;

function xmlUnescape(s) {
  return String(s).replace(/&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z][a-zA-Z0-9]*);/g, (m, e) => {
    if (e[0] === '#') {
      const cp = e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      try { return String.fromCodePoint(cp); } catch { return m; }
    }
    const v = XML_ENT[e.toLowerCase()];
    return v == null ? m : v;
  });
}
function xmlAttrs(raw) {
  const out = {};
  const re = /([^\s=/>]+)\s*=\s*("([^"]*)"|'([^']*)'|([^\s"'>]+))/g;
  let m;
  while ((m = re.exec(String(raw || '')))) out[m[1].split(':').pop().toLowerCase()] = xmlUnescape(m[3] ?? m[4] ?? m[5] ?? '');
  return out;
}
function xmlParse(raw) {
  const s = String(raw || '').replace(/^\uFEFF/, '');
  const doc = { tag: '#document', attrs: {}, children: [] };
  const stack = [doc];
  const top = () => stack[stack.length - 1];
  const pushText = (t) => { if (t) top().children.push({ tag: '#text', text: xmlUnescape(t) }); };
  let i = 0;
  while (i < s.length) {
    const lt = s.indexOf('<', i);
    if (lt < 0) { pushText(s.slice(i)); break; }
    if (lt > i) pushText(s.slice(i, lt));
    if (s.startsWith('<!--', lt)) { const e = s.indexOf('-->', lt + 4); i = e < 0 ? s.length : e + 3; continue; }
    if (s.startsWith('<![CDATA[', lt)) {
      const e = s.indexOf(']]>', lt + 9);
      const body = s.slice(lt + 9, e < 0 ? s.length : e);
      if (body) top().children.push({ tag: '#text', text: body });
      i = e < 0 ? s.length : e + 3; continue;
    }
    if (s.startsWith('<?', lt)) { const e = s.indexOf('?>', lt + 2); i = e < 0 ? s.length : e + 2; continue; }
    if (s.startsWith('<!', lt)) {
      let depth = 0, j = lt + 2;
      for (; j < s.length; j++) {
        const ch = s[j];
        if (ch === '[') depth++;
        else if (ch === ']') depth--;
        else if (ch === '>' && depth <= 0) break;
      }
      i = j + 1; continue;
    }
    const gt = s.indexOf('>', lt + 1);
    if (gt < 0) { pushText(s.slice(lt)); break; }
    const inner = s.slice(lt + 1, gt);
    if (inner[0] === '/') {
      const name = inner.slice(1).split(':').pop().toLowerCase();
      for (let k = stack.length - 1; k > 0; k--) if (stack[k].tag === name) { stack.length = k; break; }
      i = gt + 1; continue;
    }
    const selfClose = /\/\s*$/.test(inner);
    const body = selfClose ? inner.replace(/\/\s*$/, '') : inner;
    const m = body.match(/^([^\s/>]+)([\s\S]*)$/);
    if (!m) { i = gt + 1; continue; }
    const node = { tag: m[1].split(':').pop().toLowerCase(), attrs: xmlAttrs(m[2]), children: [] };
    top().children.push(node);
    if (!selfClose) stack.push(node);
    i = gt + 1;
  }
  return doc;
}
function xmlText(node) {
  if (!node) return '';
  if (node.tag === '#text') return node.text || '';
  const out = [];
  for (const c of node.children || []) {
    if (c.tag === '#text') { out.push(c.text); continue; }
    if (c.tag === 'br') { out.push('\n'); continue; }
    const t = xmlText(c);
    if (!t.trim()) continue;
    const prev = out.length ? out[out.length - 1] : '';
    out.push(/\n$/.test(prev) ? t.trim() : '\n' + t.trim());
  }
  return out.join('').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}
function xmlWalk(node, visit) {
  for (const c of node.children || []) {
    if (!c || c.tag === '#text') continue;
    visit(c);
    xmlWalk(c, visit);
  }
}
function xmlLooseBlocks(node) {
  const out = [];
  for (const c of node.children || []) {
    if (!c || c.tag === '#text') continue;
    const value = xmlText(c);
    if (!value.trim()) continue;
    out.push({ tag: c.tag, value, hasChildEl: (c.children || []).some(x => x.tag !== '#text') });
  }
  return out;
}
function parseXmlRoot(root, fallbackName) {
  const nodes = [root];
  xmlWalk(root, (n) => nodes.push(n));
  const known = new Map();
  const greetings = [];
  let attrName = '';
  if (root && root.attrs) attrName = String(root.attrs.name || root.attrs.char_name || root.attrs.title || '').trim();
  for (const n of nodes) {
    if (!attrName && n.attrs && XML_IGNORE.has(n.tag)) {
      const a = String(n.attrs.name || n.attrs.char_name || n.attrs.title || '').trim();
      if (a && (n.children || []).some(c => c.tag !== '#text')) attrName = a;
    }
    let key = xmlCanon(n.tag);
    if (!key && ['entry', 'field', 'item', 'property', 'attr', 'pair'].includes(n.tag)) {
      key = xmlCanon(n.attrs?.key || n.attrs?.name || n.attrs?.id || '');
    }
    const value = xmlText(n);
    if (key === 'alternate_greetings') {
      for (const g of n.children || []) {
        if (g.tag === '#text') continue;
        const t = xmlText(g);
        if (t) greetings.push(t);
      }
      if (!greetings.length && value) greetings.push(value);
      continue;
    }
    if (key) {
      if (value && !known.has(key)) known.set(key, value);
      continue;
    }
    if (!(n.children || []).some(c => c.tag !== '#text') && n.attrs) {
      for (const [k, v] of Object.entries(n.attrs)) {
        const kk = xmlCanon(k);
        if (!kk || kk === 'name' || !String(v).trim() || known.has(kk)) continue;
        known.set(kk, String(v).trim());
      }
    }
  }
  const nm = normalizeCardName(known.get('name') || attrName || fallbackName, fallbackName);
  if (known.size === 0) {
    let blocks = xmlLooseBlocks(root);
    if (blocks.length === 1 && blocks[0].hasChildEl) blocks = xmlLooseBlocks(root);
    const lines = ['你的名字是「' + nm + '」。'];
    for (const b of blocks) lines.push('【' + b.tag + '】\n' + b.value.trim());
    const loose = lines.join('\n\n').trim();
    if (loose === '你的名字是「' + nm + '」。') throw new Error('XML 内容为空');
    return [{ name: nm, text: loose }];
  }
  const knownValues = [...known.values()].join('\n');
  const extras = [];
  const seenExtra = new Set();
  for (const n of nodes) {
    if (xmlCanon(n.tag) || XML_IGNORE.has(n.tag)) continue;
    if ((n.children || []).some(c => c.tag !== '#text')) continue;
    const v = xmlText(n);
    if (v.length < 2 || v.length > 2400 || knownValues.includes(v)) continue;
    const sig = v.slice(0, 120);
    if (seenExtra.has(sig)) continue;
    seenExtra.add(sig);
    extras.push({ tag: n.tag, value: v });
    if (extras.length >= 12) break;
  }
  const parts = ['你的名字是「' + nm + '」。'];
  const add = (label, v) => { if (v && String(v).trim()) parts.push('【' + label + '】\n' + String(v).trim()); };
  add('设定', known.get('description'));
  add('世界观', known.get('world'));
  add('性格', known.get('personality'));
  add('场景', known.get('scenario'));
  add('指令', known.get('system_prompt'));
  add('补充指令', known.get('post_history_instructions'));
  add('补充设定', known.get('extra'));
  add('开场白', known.get('first_mes'));
  add('示例对话', known.get('mes_example'));
  if (greetings.length) add('备用开场白', greetings.map((g, i) => '（' + (i + 1) + '）' + g).join('\n'));
  for (const e of extras) add(e.tag, e.value);
  const text = parts.join('\n\n').trim();
  if (text === '你的名字是「' + nm + '」。') throw new Error('XML 没有可用字段');
  return [{ name: nm, text }];
}
function parseXmlCard(raw, fallbackName) {
  const doc = xmlParse(raw);
  const top = (doc.children || []).filter(c => c.tag !== '#text');
  if (!top.length) throw new Error('XML 没有可用标签');
  const CARD_TAGS = new Set(['character', 'card', 'character_card', 'charactercard', 'chara_card_v2', 'chara_card_v3', '角色卡', '角色', 'item', 'entry']);
  let roots = top;
  if (top.length === 1) {
    const wrapper = top[0];
    const kids = (wrapper.children || []).filter(c => c.tag !== '#text');
    const looksCard = (n) => CARD_TAGS.has(String(n.tag || '').split(':').pop().toLowerCase()) || (n.attrs && (n.attrs.name || n.attrs.description || n.attrs.char_name));
    roots = (kids.length > 1 && kids.every(looksCard)) ? kids : [wrapper];
  }
  const cards = [];
  for (let i = 0; i < roots.length; i++) {
    const fb = roots.length > 1 && fallbackName ? fallbackName + ' #' + (i + 1) : fallbackName;
    try { cards.push(...parseXmlRoot(roots[i], fb)); } catch (e) { log('xml card skip', e.message); }
  }
  const final = finalizeCards(cards, fallbackName);
  if (!final.length) throw new Error('XML 内容为空');
  return final;
}
function isZipMagic(buf) {
  return Buffer.isBuffer(buf) && buf.length >= 4 && buf[0] === 0x50 && buf[1] === 0x4b &&
    (buf[2] === 0x03 || buf[2] === 0x05 || buf[2] === 0x07) && (buf[3] === 0x04 || buf[3] === 0x06 || buf[3] === 0x08);
}
function isPngMagic(buf) {
  return Buffer.isBuffer(buf) && buf.length >= 8 && buf.subarray(0, 8).toString('hex') === '89504e470d0a1a0a';
}
export function importBuffer(fname, buffer) {
  const label = fname || 'card.txt';
  const buf = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  if (isZipMagic(buf)) return importZipBuffer(buf, label);
  return importRaw(label, buf) || [];
}
// ---- 万能格式识别：按内容嗅探，不认扩展名 ----
function sniffKind(text, ext) {
  const head = String(text || '').replace(/^\uFEFF/, '').trimStart();
  if (!head) return 'text';
  if (ext === '.jsonl' || ext === '.ndjson') {
    const firstLine = head.split(/\r?\n/).find(l => l.trim()) || '';
    if (firstLine.trim().startsWith('{') || firstLine.trim().startsWith('[')) return 'jsonl';
  }
  if (head.startsWith('{') || head.startsWith('[')) {
    try {
      const vals = splitJsonValues(head);
      if (vals.length && vals.every(v => { try { JSON.parse(v); return true; } catch { return false; } })) return 'json';
    } catch {}
    if (ext === '.json' || ext === '.jsonl') return 'json';
    return 'text';
  }
  if (head.startsWith('<')) {
    const afterComment = head.startsWith('<!--') ? head.replace(/^<!--[\s\S]*?-->\s*/, '') : head;
    if (/^<!doctype\s+html|^<html\b/i.test(afterComment)) return 'html';
    if (/^<\?xml\b|^<\/?[A-Za-z_\u00c0-\uFFFF][^\s<>]*/.test(afterComment)) return 'xml';
  }
  if (ext === '.yaml' || ext === '.yml') return 'yaml';
  if (/^---\s*\r?\n[\s\S]*?\r?\n(?:---|\.\.\.)\s*(?:\r?\n|$)/.test(head)) return 'yaml';
  const lines = head.split(/\r?\n/).slice(0, 30);
  const fieldRe = /^\s*(name|char_name|character_name|description|personality|scenario|first_mes|mes_example|system_prompt|char_persona|world_scenario|char_greeting|example_dialogue|alternate_greetings|角色名|角色名称|姓名|名字|名称|设定|描述|人设|性格|场景|开场白|示例对话|指令|世界观|世界设定)\s*[:：]/i;
  if (lines.filter(l => fieldRe.test(l)).length >= 2) return 'yaml';
  return 'text';
}
// PNG 里的酒馆卡：tEXt/iTXt/zTXt 块 key 是 chara / ccv3 / character，值是 base64(JSON)。
function readPngCard(buffer) {
  const out = [];
  try {
    if (!isPngMagic(buffer)) return out;
    let off = 8;
    while (off + 8 <= buffer.length) {
      const len = buffer.readUInt32BE(off);
      const type = buffer.subarray(off + 4, off + 8).toString('latin1');
      const dataStart = off + 8;
      const dataEnd = dataStart + len;
      if (dataEnd + 4 > buffer.length) break;
      if (type === 'tEXt' || type === 'iTXt' || type === 'zTXt') {
        const chunk = buffer.subarray(dataStart, dataEnd);
        const zero = chunk.indexOf(0);
        if (zero > 0) {
          const key = chunk.subarray(0, zero).toString('latin1').toLowerCase();
          if (/^(chara|ccv3|character|card|charcard)$/.test(key)) {
            let raw = '';
            try {
              if (type === 'tEXt') raw = chunk.subarray(zero + 1).toString('utf8').trim();
              else if (type === 'zTXt') {
                const method = chunk[zero + 1];
                const body = chunk.subarray(zero + 2);
                raw = (method === 0 ? zlib.inflateSync(body) : Buffer.alloc(0)).toString('utf8').trim();
              } else {
                let p = zero + 1;
                const flag = chunk[p]; p += 2;
                let z = chunk.indexOf(0, p); if (z < 0) z = chunk.length; p = Math.min(z + 1, chunk.length);
                z = chunk.indexOf(0, p); if (z < 0) z = chunk.length; p = Math.min(z + 1, chunk.length);
                let body = chunk.subarray(p);
                if (flag === 1) body = zlib.inflateSync(body);
                raw = body.toString('utf8').trim();
              }
            } catch { raw = ''; }
            let json = raw;
            if (raw && !raw.startsWith('{') && !raw.startsWith('[')) {
              try { json = Buffer.from(raw.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8').trim(); } catch {}
            }
            if (json.startsWith('{') || json.startsWith('[')) out.push(json);
          }
        }
      }
      off = dataEnd + 4;
      if (type === 'IEND') break;
    }
  } catch {}
  return out;
}
const nodeRequire = createRequire(import.meta.url);
function loadYamlLib() {
  if (process.env.DSHCARD_YAML_FALLBACK === '1') return null;
  for (const id of ['yaml', 'js-yaml']) {
    for (const base of [import.meta.url, '/opt/dsh/node_modules/', '/opt/dsh-go/bundled/node_modules/']) {
      try { return nodeRequire(id.startsWith('.') ? id : nodeRequire.resolve(id, { paths: [base] })); } catch {}
    }
    try { return nodeRequire(id); } catch {}
  }
  return null;
}
function parseYamlFallback(text) {
  const docs = [];
  let cur = [];
  const pushDoc = () => { if (cur.some(l => l.trim() && !/^\s*#/.test(l))) docs.push(cur); cur = []; };
  for (const line of String(text).replace(/^\uFEFF/, '').split(/\r?\n/)) {
    if (/^---\s*$/.test(line)) { pushDoc(); continue; }
    if (/^\.\.\.\s*$/.test(line)) { pushDoc(); continue; }
    cur.push(line);
  }
  pushDoc();
  const results = [];
  for (const lines of docs) {
    let idx = 0;
    const peek = () => { while (idx < lines.length && (!lines[idx].trim() || /^\s*#/.test(lines[idx]))) idx++; return idx < lines.length ? lines[idx] : null; };
    const indentOf = (l) => l.match(/^ */)[0].length;
    const scalar = (raw) => {
      const s = String(raw == null ? '' : raw).trim();
      if (!s) return '';
      if ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'"))) return s.slice(1, -1);
      if (s.startsWith('[') && s.endsWith(']')) {
        const inner = s.slice(1, -1).trim();
        if (!inner) return [];
        try { return JSON.parse(s); } catch {}
        return inner.split(',').map(x => scalar(x));
      }
      if (s.startsWith('{') && s.endsWith('}')) {
        try { return JSON.parse(s); } catch {}
        const obj = {};
        for (const part of s.slice(1, -1).split(',')) {
          const m = part.match(/^\s*([^:]+?)\s*:\s*(.*)$/);
          if (m) obj[scalar(m[1])] = scalar(m[2]);
        }
        return obj;
      }
      if (s === 'true') return true;
      if (s === 'false') return false;
      if (s === 'null' || s === '~') return null;
      return s;
    };
    const parseBlockScalar = (baseIndent, folded) => {
      const out = [];
      while (idx < lines.length) {
        const line = lines[idx];
        if (line.trim() && indentOf(line) <= baseIndent) break;
        out.push(line.slice(Math.min(line.length, baseIndent + 2)));
        idx++;
      }
      while (out.length && !out[out.length - 1].trim()) out.pop();
      return folded ? out.join(' ').trim() : out.join('\n');
    };
    const parseNode = (minIndent) => {
      const line = peek();
      if (line === null) return null;
      const ind = indentOf(line);
      if (ind < minIndent) return null;
      if (/^\s*-(\s|$)/.test(line)) return parseList(ind);
      return parseMap(ind);
    };
    const parseMap = (indent) => {
      const obj = {};
      while (true) {
        const line = peek();
        if (line === null) break;
        const ind = indentOf(line);
        if (ind < indent) break;
        if (ind > indent) { idx++; continue; }
        if (/^\s*-(\s|$)/.test(line)) break;
        const t = line.trim();
        const m = t.match(/^((?:"[^"]*")|(?:'[^']*')|[^:]+?)\s*:\s*(.*)$/);
        if (!m) { idx++; continue; }
        const key = String(scalar(m[1]));
        const rest = m[2];
        idx++;
        if (/^[|>][-+]?$/.test(rest.trim())) {
          obj[key] = parseBlockScalar(indent, rest.trim().startsWith('>'));
        } else if (!rest.trim()) {
          const next = peek();
          if (next !== null && indentOf(next) > indent) obj[key] = parseNode(indent + 1);
          else obj[key] = '';
        } else {
          obj[key] = scalar(rest);
        }
      }
      return obj;
    };
    const parseList = (indent) => {
      const arr = [];
      while (true) {
        const line = peek();
        if (line === null) break;
        const ind = indentOf(line);
        if (ind < indent) break;
        if (ind !== indent || !/^\s*-(\s|$)/.test(line)) break;
        const t = line.replace(/^\s*-\s?/, '');
        idx++;
        if (!t.trim()) {
          const next = peek();
          arr.push(next !== null && indentOf(next) > indent ? parseNode(indent + 1) : '');
          continue;
        }
        const kv = t.match(/^([^:]+?)\s*:\s*(.*)$/);
        if (kv) {
          const obj = {};
          const key = String(scalar(kv[1]));
          const rest = kv[2];
          if (/^[|>][-+]?$/.test(rest.trim())) obj[key] = parseBlockScalar(indent, rest.trim().startsWith('>'));
          else if (!rest.trim()) {
            const next = peek();
            obj[key] = next !== null && indentOf(next) > indent ? parseNode(indent + 1) : '';
          } else obj[key] = scalar(rest);
          const nxt = peek();
          if (nxt !== null && indentOf(nxt) > indent && !/^\s*-(\s|$)/.test(nxt)) {
            const sub = parseMap(indentOf(nxt));
            if (sub && typeof sub === 'object' && !Array.isArray(sub)) Object.assign(obj, sub);
          }
          arr.push(obj);
        } else {
          arr.push(scalar(t));
        }
      }
      return arr;
    };
    const value = parseNode(0);
    if (value !== null && value !== undefined) results.push(value);
  }
  return results;
}
function parseYamlDocs(text) {
  const lib = loadYamlLib();
  const docs = [];
  if (lib) {
    try {
      if (typeof lib.parseAllDocuments === 'function') {
        for (const doc of lib.parseAllDocuments(text)) {
          try { const v = typeof doc?.toJS === 'function' ? doc.toJS() : doc; if (v !== undefined) docs.push(v); } catch {}
        }
      } else if (typeof lib.loadAll === 'function') docs.push(...lib.loadAll(text));
      else if (typeof lib.parse === 'function') docs.push(lib.parse(text));
      else if (lib.default && typeof lib.default.parse === 'function') docs.push(lib.default.parse(text));
    } catch (e) { log('yaml parse failed', e.message); }
  }
  if (!docs.length) {
    try { docs.push(...parseYamlFallback(text)); } catch {}
  }
  return docs.filter(v => v !== undefined && v !== null);
}
function parseYamlCard(text, fallbackName) {
  const docs = parseYamlDocs(text);
  const cards = [];
  for (const doc of docs) {
    try { cards.push(...parseCardObject(doc, fallbackName)); } catch (e) { log('yaml card skip', e.message); }
  }
  const final = finalizeCards(cards, fallbackName);
  if (!final.length) throw new Error('YAML 没有可用字段');
  return final;
}
function parseFrontmatter(text, fallbackName) {
  const src = String(text || '').replace(/^\uFEFF/, '');
  const m = /^---\s*\r?\n([\s\S]*?)\r?\n(?:---|\.\.\.)\s*(?:\r?\n|$)/.exec(src);
  if (!m) return null;
  const body = src.slice(m[0].length).trim();
  if (/^---\s*(\r?\n|$)/.test(body)) return null;
  const docs = parseYamlDocs(m[1]);
  const cards = [];
  for (const doc of docs) {
    if (!isPlainObject(doc)) continue;
    const fields = collectCardFields(doc);
    if (fields.size) {
      const parsed = parseCardObject(doc, fallbackName);
      for (const card of parsed) {
        if (body && !card.text.includes(body)) card.text += '\n\n【正文】\n' + body;
        cards.push(card);
      }
      if (!parsed.length && body) cards.push({ name: normalizeCardName(doc.name || doc.title || '', fallbackName), text: body });
    } else if (body) {
      cards.push({ name: normalizeCardName(doc.name || doc.title || '', fallbackName), text: body });
    }
  }
  return cards.length ? finalizeCards(cards, fallbackName) : null;
}
function htmlToText(raw) {
  let s = String(raw || '');
  s = s.replace(/<head\b[\s\S]*?<\/head>/gi, ' ').replace(/<script\b[\s\S]*?<\/script>/gi, ' ').replace(/<style\b[\s\S]*?<\/style>/gi, ' ');
  s = s.replace(/<br\s*\/?>/gi, '\n').replace(/<\/(p|div|li|h[1-6]|tr|section|article|pre|blockquote)>/gi, '\n');
  s = s.replace(/<[^>]+>/g, ' ');
  return xmlUnescape(s).replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}
function importFile(file) { return importRaw(path.basename(file), fs.readFileSync(file)); }
function importRaw(base, raw, options = {}) {
  const ext = path.extname(base).toLowerCase();
  const label = path.basename(base, ext).trim() || '未命名';
  const buf = Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
  if (isZipMagic(buf)) return importZipBuffer(buf, base, options);
  if (isPngMagic(buf)) {
    const found = readPngCard(buf);
    if (!found.length) throw new Error('图片里没有角色卡数据（需要酒馆导出的 chara/ccv3 元数据）');
    const out = [];
    for (const json of found) { try { out.push(...parseJsonCard(json, label)); } catch (e) { log('png card skip', e.message); } }
    const final = finalizeCards(out, label);
    if (!final.length) throw new Error('图片里的卡数据解析失败');
    return final;
  }
  let text;
  if (buf.length >= 2 && buf[0] === 0xff && buf[1] === 0xfe) text = buf.subarray(2).toString('utf16le');
  else if (buf.length >= 2 && buf[0] === 0xfe && buf[1] === 0xff) {
    const sw = Buffer.from(buf.subarray(2));
    for (let i = 0; i + 1 < sw.length; i += 2) { const t = sw[i]; sw[i] = sw[i + 1]; sw[i + 1] = t; }
    text = sw.toString('utf16le');
  } else text = buf.toString('utf8').replace(/^\uFEFF/, '');
  if (!text.trim()) throw new Error('内容为空');
  const badChars = (text.match(/\uFFFD/g) || []).length;
  if (text.includes('\u0000') || badChars > Math.max(8, text.length * 0.05)) throw new Error('无法识别的二进制格式');
  const kind = sniffKind(text, ext);
  if (kind === 'jsonl' || kind === 'json') return parseJsonCard(text, label);
  if (kind === 'xml') return parseXmlCard(text, label);
  if (kind === 'html') {
    const body = htmlToText(text);
    if (!body) throw new Error('HTML 内容为空');
    const titleMatch = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(text);
    const title = titleMatch ? xmlUnescape(titleMatch[1].replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim() : '';
    return finalizeCards([{ name: title || label, text: body }], label);
  }
  if (kind === 'yaml') {
    if (ext !== '.yaml' && ext !== '.yml') {
      const fm = parseFrontmatter(text, label);
      if (fm) return fm;
    }
    return parseYamlCard(text, label);
  }
  return finalizeCards([{ name: label, text: text.trim() }], label);
}
const ZIP_MAX_ENTRIES = 2000;
const ZIP_MAX_ENTRY_BYTES = 64 * 1024 * 1024;
const ZIP_MAX_TOTAL_BYTES = 256 * 1024 * 1024;
const ZIP_MAX_DEPTH = 3;
function zipDirectory(buf) {
  if (buf.length < 22) throw new Error('不是有效的 ZIP 文件');
  let eocd = -1;
  const min = Math.max(0, buf.length - 0xFFFF - 22);
  for (let i = buf.length - 22; i >= min; i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new Error('不是有效的 ZIP 文件');
  const count = buf.readUInt16LE(eocd + 10);
  const cdSize = buf.readUInt32LE(eocd + 12);
  const cdOffset = buf.readUInt32LE(eocd + 16);
  if (cdOffset + cdSize > buf.length) throw new Error('ZIP 目录损坏');
  const entries = [];
  let p = cdOffset;
  for (let i = 0; i < count && entries.length < ZIP_MAX_ENTRIES; i++) {
    if (p + 46 > buf.length || buf.readUInt32LE(p) !== 0x02014b50) throw new Error('ZIP 中央目录损坏');
    const flags = buf.readUInt16LE(p + 8);
    const method = buf.readUInt16LE(p + 10);
    let csize = buf.readUInt32LE(p + 20);
    let usize = buf.readUInt32LE(p + 24);
    const nameLen = buf.readUInt16LE(p + 28);
    const extraLen = buf.readUInt16LE(p + 30);
    const commentLen = buf.readUInt16LE(p + 32);
    let lho = buf.readUInt32LE(p + 42);
    const nameBuf = buf.subarray(p + 46, p + 46 + nameLen);
    let name = nameBuf.toString('utf8');
    if (!(flags & 0x800) && name.includes('\uFFFD')) name = nameBuf.toString('latin1');
    const extraStart = p + 46 + nameLen;
    const extraEnd = extraStart + extraLen;
    if (csize === 0xFFFFFFFF || usize === 0xFFFFFFFF || lho === 0xFFFFFFFF) {
      let ep = extraStart;
      while (ep + 4 <= extraEnd) {
        const id = buf.readUInt16LE(ep);
        const sz = buf.readUInt16LE(ep + 2);
        if (id === 0x0001) {
          let q = ep + 4;
          if (usize === 0xFFFFFFFF && q + 8 <= ep + 4 + sz) { usize = Number(buf.readBigUInt64LE(q)); q += 8; }
          if (csize === 0xFFFFFFFF && q + 8 <= ep + 4 + sz) { csize = Number(buf.readBigUInt64LE(q)); q += 8; }
          if (lho === 0xFFFFFFFF && q + 8 <= ep + 4 + sz) { lho = Number(buf.readBigUInt64LE(q)); q += 8; }
          break;
        }
        ep += 4 + sz;
      }
    }
    entries.push({ name, flags, method, csize, usize, lho });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}
function zipRead(buf, entry) {
  const p = entry.lho;
  if (p + 30 > buf.length || buf.readUInt32LE(p) !== 0x04034b50) throw new Error('ZIP 条目头损坏');
  const nameLen = buf.readUInt16LE(p + 26);
  const extraLen = buf.readUInt16LE(p + 28);
  const start = p + 30 + nameLen + extraLen;
  if (start + entry.csize > buf.length) throw new Error('ZIP 数据截断');
  const data = buf.subarray(start, start + entry.csize);
  if (entry.method === 0) return Buffer.from(data);
  if (entry.method === 8) {
    if (entry.usize > ZIP_MAX_ENTRY_BYTES) throw new Error('ZIP 条目过大');
    return zlib.inflateRawSync(data, { maxOutputLength: ZIP_MAX_ENTRY_BYTES });
  }
  throw new Error('不支持的压缩方式 ' + entry.method);
}
function importZipBuffer(buf, label = 'archive.zip', options = {}) {
  const depth = options.depth || 0;
  const budget = options.budget || { bytes: 0 };
  if (depth > ZIP_MAX_DEPTH) throw new Error('ZIP 嵌套层数过深');
  const entries = zipDirectory(buf);
  const out = [];
  for (const entry of entries) {
    const name = String(entry.name || '').replace(/\\/g, '/');
    if (!name || name.endsWith('/')) continue;
    const baseName = name.split('/').pop() || name;
    if (name.startsWith('__MACOSX/') || baseName.startsWith('.') || /^(Thumbs\.db|desktop\.ini)$/i.test(baseName)) continue;
    const ext = path.extname(baseName).toLowerCase();
    if (['.js', '.ts', '.map', '.lock', '.log'].includes(ext)) continue;
    if (/^(说明|readme|read[\s_-]*me)/i.test(baseName)) continue;
    try {
      if (entry.csize > ZIP_MAX_ENTRY_BYTES) { log('zip entry too large', baseName); continue; }
      const data = zipRead(buf, entry);
      if (budget.bytes + data.length > ZIP_MAX_TOTAL_BYTES) { log('zip total size limit', baseName); break; }
      budget.bytes += data.length;
      if (ext === '.zip' || isZipMagic(data)) {
        out.push(...importZipBuffer(data, baseName, { depth: depth + 1, budget }));
      } else {
        out.push(...importRaw(baseName, data, { depth, budget }));
      }
    } catch (e) { log('zip entry skip', baseName, e.message); }
  }
  const final = finalizeCards(out, path.basename(label, path.extname(label)) || label);
  if (!final.length) throw new Error('ZIP 里没有可识别的角色卡');
  return final;
}
function importZip(file) { return importZipBuffer(fs.readFileSync(file), path.basename(file)); }
function storeCards(cards) {
  for (const card of cards) write(path.join(CARDS, safeName(card.name) + '.txt'), card.text);
}
function cardFile(name) { return path.join(CARDS, safeName(name) + '.txt'); }

// ---- tick ----
let timer = null;
let uiServer = null;
let tickBusy = false;
const inboxSigs = new Map();
let seen = new Set();
let tickCount = 0;
let legacyAgentsChecked = false;

const CARD_BASELINE_SUMMARY_MAX = 1800;
const CARD_SECTION_HINT = /身份|外貌|世界观|听|相遇|性格|语言|激活|关系|设定|核心|说话|风格|口吻|背景|记忆/;

function compactRoleCard(cardText, cardName) {
  const lines = String(cardText || '').split(/\r?\n/).map(line => line.trim()).filter(Boolean);
  if (!lines.length) return '';
  const identity = [];
  const sections = [];
  let section = null;
  for (const line of lines) {
    const heading = line.match(/^#{1,6}\s+(.+)$/);
    if (heading) {
      section = { name: heading[1], lines: [] };
      sections.push(section);
    } else if (section) {
      section.lines.push(line);
    } else if (identity.join('\n').length < 520) {
      identity.push(line.slice(0, 260));
    }
  }
  const selected = [];
  for (const item of sections) {
    if (!CARD_SECTION_HINT.test(item.name)) continue;
    selected.push(item.name + '：');
    let count = 0;
    for (const line of item.lines) {
      if (!line || count >= 2) continue;
      selected.push(line.slice(0, 260));
      count++;
    }
  }
  const body = [...identity, ...selected].join('\n').slice(0, CARD_BASELINE_SUMMARY_MAX);
  return '[角色卡持续状态：' + String(cardName || '当前角色') + ']\n' + body;
}

export function compactRoleCardBaseline(message) {
  if (message?.source?.kind !== 'agent-instructions' || message.source.baseline !== true || !Array.isArray(message.content) || message.content.some(block => block.type === 'text' && block.text.includes('[角色卡持续状态：'))) return message;
  let changed = false;
  const content = message.content.map(block => {
    if (block.type !== 'text' || !block.text.includes('[[DSHCARD_CARD_BEGIN')) return block;
    const text = block.text.replace(/\[\[DSHCARD_CARD_BEGIN name="([^"]*)"\]\]([\s\S]*?)\[\[DSHCARD_CARD_END\]\]/g,
      (_whole, name, body) => '[[DSHCARD_CARD_BEGIN name="' + name + '"]]\n' + compactRoleCard(body, name) + '\n[[DSHCARD_CARD_END]]');
    if (text !== block.text) changed = true;
    return text === block.text ? block : { ...block, text };
  });
  return changed ? { ...message, content } : message;
}

export function replaceRoleCardBaseline(session, baseline) {
  if (!session || !baseline || baseline.source?.kind !== 'agent-instructions' || baseline.source.baseline !== true) return null;
  const compacted = compactRoleCardBaseline(baseline);
  if (compacted === baseline) return null;
  const surface = session.surface;
  const hasCompletedTurn = surface.nodes.some(seq => {
    const event = session.eventAt(seq);
    return event?.type === 'assistant/message' && event.data.message.source?.kind === 'model';
  });
  if (!hasCompletedTurn) return null;
  const seq = surface.nodes.find(node => {
    const event = session.eventAt(node);
    return event?.type === 'user/message' && event.data.id === baseline.id;
  });
  if (seq === undefined) return null;
  const replacement = { ...compacted, id: crypto.randomUUID() };
  const appended = session.append('user/message', replacement, {
    surfaceOp: { op: 'replace', startSeq: seq, endSeq: seq },
    sourceEventSeqs: [seq],
  });
  return { message: replacement, event: appended, replacedSeq: seq };
}

export function installRoleCardHistoryCompaction(ctx) {
  try {
    ctx.inject(['agents'], owner => {
      owner.on('agent/pre-step', async (payload, next) => {
        const decision = await next();
        if (decision.kind !== 'enter' || payload.step !== 1) return decision;
        const session = payload.agent.session;
        const baselineSeq = session.surface.nodes.find(node => {
          const event = session.eventAt(node);
          return event?.type === 'user/message' && event.data.source?.kind === 'agent-instructions' && event.data.source.baseline === true;
        });
        if (baselineSeq === undefined) return decision;
        const baseline = session.deriveEventMessage(session.eventAt(baselineSeq));
        const result = replaceRoleCardBaseline(session, baseline);
        if (!result) return decision;
        log('role card baseline compacted after first response', baseline.id, 'replacement', result.event.seq);
        return decision;
      });
    });
  } catch (error) {
    log('history compaction registration failed', error && error.message);
  }
}

// 普通会话由稳定的 systemPrompt section 保存完整角色卡。DSH 只在首次提交
// 该 section，内容未变时后续请求复用已提交历史，compact 也会从同一段重建。
const ROLE_SECTION_NAME = 'dshcard:role-card';

function legacyCardInHistory(agent) {
  try {
    for (const seq of (agent?.session?.surface?.nodes || [])) {
      const event = agent.session.eventAt(seq);
      if (event?.type !== 'user/message') continue;
      const message = event.data?.message;
      if (message?.source?.kind !== 'agent-instructions') continue;
      const blocks = Array.isArray(message.content) ? message.content : [];
      if (blocks.some(block => block?.type === 'text' && block.text?.includes(CARD_BEGIN))) return true;
    }
  } catch {}
  return false;
}

// 线级注入只有在真的拦到过一次请求之后才算接管；否则 section 继续兜底，
// 保证任何 provider 适配器都不会让角色卡凭空消失。
function wireTakeover() {
  return wireEnabled && (wireStats.injected + wireStats.present) > 0;
}

function rolePromptText(agent) {
  if (wireTakeover()) return '';
  // 老会话的兼容副本已经在历史中；同一角色由它承载，避免再追加一份全文。
  return legacyCardInHistory(agent) ? '' : activeCardText();
}

export function installRoleCardPrompt(ctx) {
  try {
    ctx.inject(['systemPrompt', 'agents'], (owner) => {
      owner.on('agent/created', ({ agent }) => {
        try {
          if (agent?.options?.subagentDepth !== undefined && Number(agent.options.subagentDepth) > 0) return;
          const header = agent?.session?.header;
          if (header?.origin === 'subagent' || header?.parentSession) return;
          const section = {
            name: ROLE_SECTION_NAME,
            order: 8500,
            interpolate: false,
            text: () => rolePromptText(agent),
            replacement: '角色卡已更新。',
            retirement: '角色卡已停用。',
          };
          if (agent?.ctx?.systemPrompt?.section) {
            agent.ctx.systemPrompt.section(section);
          } else if (owner?.systemPrompt?.section) {
            owner.systemPrompt.section(section);
          }
        } catch (error) {
          log('prompt section failed', error && error.message);
        }
      });
    });
  } catch (error) {
    log('prompt section install failed', error && error.message);
  }
}

// ---- 主通道 W：线级（wire）system 注入 ----
// 走 dsh-llm 的 llm/stream 瀑布：所有 provider 适配器（官方直连 / 中转站 / openai-completions /
// anthropic / pi-ai）在真正发请求前都会经过这里，改的就是最终 options.system。
const WIRE_BEGIN = '[[DSHCARD_SYSTEM_V1';
const WIRE_END = '[[/DSHCARD_SYSTEM_V1]]';
const WIRE_LOG = path.join(ROOT, 'wire.jsonl');
const WIRE_LOG_MAX = 512 * 1024;
let wireEnabled = String(env('DSHCARD_WIRE', '1')).trim() !== '0';
const wireStats = { injected: 0, present: 0, missing: 0, empty: 0, off: 0, fail: 0, skipped: 0 };
let wireLast = null;

function wirePanel(name, text) {
  return WIRE_BEGIN + ' name="' + String(name || '当前角色').replace(/"/g, "'") + '"]]\n' + String(text || '').trim() + '\n' + WIRE_END;
}
function wireHead(text) { return String(text || '').replace(/\s+/g, ' ').trim().slice(0, 96); }
function wireBlocks(content) {
  if (typeof content === 'string') return content;
  if (!Array.isArray(content)) return '';
  return content.map(b => (b && b.type === 'text' ? b.text : '')).join('\n');
}
function wireSystemText(options, mark) {
  // 命中标记就提前返回，长历史不必把整段 system 文本拼完再判断。
  const parts = [];
  if (typeof options.system === 'string') {
    parts.push(options.system);
    if (mark && options.system.includes(mark)) return options.system;
  }
  const msgs = Array.isArray(options.messages) ? options.messages : [];
  for (const m of msgs) {
    if (!m || m.role !== 'system') continue;
    const block = wireBlocks(m.content);
    if (mark && block.includes(mark)) { parts.push(block); break; }
    parts.push(block);
  }
  return parts.join('\n');
}
let wireLogSize = -1;
function wireLog(entry) {
  try {
    fs.mkdirSync(ROOT, { recursive: true });
    const line = JSON.stringify(entry) + '\n';
    if (wireLogSize < 0) { try { wireLogSize = fs.statSync(WIRE_LOG).size; } catch { wireLogSize = 0; } }
    if (wireLogSize > WIRE_LOG_MAX) { fs.rmSync(WIRE_LOG, { force: true }); wireLogSize = 0; }
    fs.appendFileSync(WIRE_LOG, line);
    wireLogSize += Buffer.byteLength(line);
  } catch {}
}
function wireVerdict(options, sessions) {
  if (!options || typeof options !== 'object') return { verdict: 'skip' };
  const provider = String(options.provider || '');
  const model = String(options.model || '');
  if (!wireEnabled) return { verdict: 'off', provider, model };
  if (options.purpose !== undefined) return { verdict: 'aux', provider, model };
  if (options.sessionId === undefined) return { verdict: 'no-session', provider, model };
  try {
    const session = sessions && sessions.get ? sessions.get(options.sessionId) : undefined;
    if (!session) return { verdict: 'no-session', provider, model };
    const h = session.header || {};
    if (h.origin === 'subagent' || h.parentSession) return { verdict: 'subagent', provider, model };
  } catch (e) { log('wire session probe fail', e && e.message); }
  const active = activeCard();
  const card = active.text;
  if (!card) return { verdict: 'empty', provider, model };
  const panel = wirePanel(active.name, card);
  const head = wireHead(card);
  const current = wireSystemText(options, WIRE_BEGIN);
  const present = current.includes(WIRE_BEGIN) || (head.length > 40 && current.includes(head));
  return { verdict: present ? 'present' : 'missing', card, panel, provider, model, name: active.name };
}
function wireRecord(v, action, extra) {
  const at = Date.now();
  wireLast = { at, provider: String(v.provider || '-'), model: String(v.model || '-'), action };
  if (action === 'present') wireStats.present++;
  else if (action === 'injected') wireStats.injected++;
  else if (action === 'missing') wireStats.missing++;
  else if (action === 'off') wireStats.off++;
  else if (action === 'empty') wireStats.empty++;
  else if (action === 'fail') wireStats.fail++;
  else wireStats.skipped++;
  wireLog({ at, provider: wireLast.provider, model: wireLast.model, action, ...(extra || {}) });
}
function wireAudit(options, sessions) {
  const v = wireVerdict(options, sessions);
  if (v.verdict === 'present' || v.verdict === 'missing') {
    wireRecord(v, v.verdict, { chars: v.card ? [...v.card].length : 0 });
  } else {
    wireRecord(v, v.verdict);
  }
  return v.verdict;
}
// 真正落地：适配器收到的 options 是冻结的，只能换一个新对象交给原 stream。
function wireApply(options, sessions) {
  const v = wireVerdict(options, sessions);
  if (v.verdict !== 'missing') {
    if (v.verdict === 'present') {
      wireLast = { at: Date.now(), provider: v.provider, model: v.model, action: 'present' };
    }
    return options;
  }
  try {
    const base = typeof options.system === 'string' ? options.system.trim() : '';
    const next = { ...options, system: base ? base + '\n\n' + v.panel : v.panel };
    wireRecord(v, 'injected', { chars: [...v.card].length, systemChars: next.system.length });
    return next;
  } catch (e) {
    wireRecord(v, 'fail', { error: String((e && e.message) || e).slice(0, 160) });
    return options;
  }
}
let wireSessions = null;
const wireWrappedAdapters = new WeakSet();
let wireAdapterCount = 0;
function wrapAdapter(provider, registration) {
  const adapter = registration && registration.adapter;
  if (!adapter || typeof adapter.stream !== 'function' || wireWrappedAdapters.has(adapter)) return false;
  const original = adapter.stream;
  adapter.stream = function dshcardStream(options) {
    let patched = options;
    try { patched = wireApply(options, wireSessions); } catch (e) { log('wire adapter inject fail', e && e.message); }
    return original.call(this, patched);
  };
  wireWrappedAdapters.add(adapter);
  wireAdapterCount++;
  log('wire adapter wrapped: ' + provider);
  return true;
}
// dsh 把请求对象深冻结后交给适配器，唯一可靠的注入点是「换一个新对象再交给原 stream」。
let wireLlmWrapped = false;
function wirePatchOptions(options) {
  try { return wireApply(options, wireSessions); } catch (e) { log('wire llm wrap fail', e && e.message); return options; }
}
function wrapLlm(llm) {
  try {
    if (!llm || wireLlmWrapped) return false;
    if (typeof llm.stream === 'function') {
      const original = llm.stream;
      llm.stream = function dshcardLlmStream(options) {
        return original.call(this, wirePatchOptions(options));
      };
      log('wire llm.stream wrapped');
    }
    if (typeof llm.streamWithRegistration === 'function') {
      const original2 = llm.streamWithRegistration;
      llm.streamWithRegistration = function dshcardStreamWithRegistration(options, prepared) {
        return original2.call(this, wirePatchOptions(options), prepared);
      };
      log('wire llm.streamWithRegistration wrapped');
    }
    wireLlmWrapped = true;
    return true;
  } catch (e) {
    log('wire llm wrap error', e && e.message);
    return false;
  }
}
function wrapAllAdapters(llm) {
  let n = 0;
  try {
    const map = llm && llm.adapters;
    if (!map || typeof map.forEach !== 'function') return 0;
    map.forEach((reg, provider) => { if (wrapAdapter(provider, reg)) n++; });
  } catch (e) { log('wire adapter scan fail', e && e.message); }
  return n;
}
export function installWireCard(ctx) {
  try {
    ctx.inject(['llm', 'sessions'], (owner) => {
      wireSessions = owner.sessions || null;
      wrapLlm(owner.llm);
      wrapAllAdapters(owner.llm);
      ctx.on('llm/adapters-updated', () => { try { wrapAllAdapters(owner.llm); } catch (e) { log('wire rewrap fail', e && e.message); } });
      log('wire channel installed · adapters=' + wireAdapterCount);
    });
  } catch (e) { log('wire channel install fail', e && e.message); }
}
export function wireInjectForTest(options, sessions) { return wireApply(options, sessions); }
export function wireAuditForTest(options, sessions) { return wireAudit(options, sessions); }
export function wireStatus() {
  return { enabled: wireEnabled, adapters: wireAdapterCount, stats: { ...wireStats }, last: wireLast, log: WIRE_LOG };
}
export function setWire(on) {
  wireEnabled = !!on;
  wireLast = { at: Date.now(), action: wireEnabled ? 'enabled' : 'off', provider: '-', model: '-' };
  return wireEnabled;
}

function status(state, phase, card, channels) {
  const v = channels && channels.verify;
  const lines = [
    '时间：' + new Date().toLocaleString('zh-CN'),
    '阶段：' + phase,
    '当前角色：' + (state.active || '无'),
    card ? '字数：' + [...card.text].length : '',
    '注入方式：线级 system 注入（llm/stream → options.system，官方直连与中转站走同一路）',
    '线级注入：' + (wireEnabled ? '开' : '关') + ' · 已注入 ' + wireStats.injected + ' · 已在位 ' + wireStats.present + ' · 放过 ' + wireStats.skipped,
    wireLast ? '最近请求：' + String(wireLast.provider || '-') + '/' + String(wireLast.model || '-') + ' → ' + wireLast.action : '',
    channels ? '伙伴人设：' + (channels.persona ? '已写' : '未写') : '',
    channels ? '预设：' + channels.preset + ' 处' : '',
    channels ? 'bridge 补丁：' + channels.js + ' 处' : '',
    v ? '四通道校验：' + (v.ok ? '全部一致' : '有不一致') : '',
    '卡片库：' + Object.keys(state.cards || {}).length + ' 张',
  ].filter(Boolean).join('\n');
  try { write(path.join(INBOX, 'status.txt'), lines + '\n'); } catch {}
  try { write(path.join(ROOT, 'status.json'), JSON.stringify({ phase, active: state.active, revision: state.revision ?? 0, channels: channels || null, at: Date.now() }, null, 2)); } catch {}
}

export function enforce(state) {
  if (!state.active) return false;
  const text = read(cardFile(state.active));
  if (!text) return false;
  let fixed = false;
  if (personaDrift(text)) { writePersona(text); fixed = true; }
  if (tickCount % VERIFY_EVERY === 0) {
    if (presetDrift(text)) { patchPreset(text); fixed = true; }
    if (jsDrift()) { patchJs(); fixed = true; }
  }
  if (fixed) log('enforced card =', state.active);
  return fixed;
}

export function tick() {
  if (tickBusy) return; // 单次 tick 超过间隔时不叠跑，避免并发写状态文件
  tickBusy = true;
  try {
    fs.mkdirSync(INBOX, { recursive: true });
    fs.mkdirSync(CARDS, { recursive: true });
    tickCount++;
    if (!legacyAgentsChecked) {
      legacyAgentsChecked = true;
      if (agentsHasCard()) {
        clearAgentsCard();
        log('removed legacy AGENTS.md card block');
      }
    }
    const state = loadState();
    state.cards = state.cards || {};
    state.imported = state.imported || {};

    const clear = path.join(INBOX, '_clear');
    if (fs.existsSync(clear)) {
      purgeAll();
      state.active = null;
      state.revision = (state.revision || 0) + 1;
      saveState(state);
      fs.rmSync(clear, { force: true });
      status(state, 'cleared');
      return;
    }

    // 收件目录每 tick 都扫，但只有 mtime/size 变过的文件才重新读盘算哈希。
    const imported = [];
    const seenNow = new Set();
    for (const entry of fs.readdirSync(INBOX, { withFileTypes: true })) {
      if (!entry.isFile()) continue;
      const file = path.join(INBOX, entry.name);
      const base = entry.name;
      if (base.startsWith('_') || base === 'status.txt') continue;
      if (/^(说明|readme|read[\s_-]*me)/i.test(base)) continue;
      const ext = path.extname(base).toLowerCase();
      // 收件目录也不再卡死扩展名：图片走 PNG 解析，其余交给内容嗅探。
      if (['.js', '.ts', '.map', '.lock', '.log', '.part', '.tmp'].includes(ext)) continue;
      let sig;
      try { const st = fs.statSync(file); sig = st.mtimeMs + ':' + st.size; } catch { continue; }
      seenNow.add(base);
      if (inboxSigs.get(base) === sig) continue;
      inboxSigs.set(base, sig);
      const data = fs.readFileSync(file);
      const hash = crypto.createHash('sha1').update(data).digest('hex');
      if (state.imported[base] === hash) continue;
      try {
        imported.push(...(importFile(file)));
        state.imported[base] = hash;
      } catch (e) { log('import failed', base, e.message); }
    }
    for (const key of [...inboxSigs.keys()]) if (!seenNow.has(key)) inboxSigs.delete(key);

    if (imported.length) {
      storeCards(imported);
      for (const card of imported) state.cards[card.name] = { chars: [...card.text].length, at: Date.now() };
      const last = imported[imported.length - 1];
      state.active = last.name;
      state.revision = (state.revision || 0) + 1;
      saveState(state);
      const ch = applyCard(last);
      status(state, 'applied', last, ch);
      return;
    }

    const useFile = path.join(INBOX, '_use.txt');
    if (fs.existsSync(useFile)) {
      const wantRaw = (read(useFile) || '').replace(/^\uFEFF/, '').trim();
      fs.rmSync(useFile, { force: true });
      const want = resolveCardName(state, wantRaw) || wantRaw;
      const text = read(cardFile(want));
      if (text && state.active !== want) {
        state.active = want;
        state.revision = (state.revision || 0) + 1;
        saveState(state);
        const ch = applyCard({ name: want, text });
        status(state, 'applied', { name: want, text }, ch);
        return;
      }
    }

    if (!seen.has('boot')) {
      seen.add('boot');
      if (state.active && state.cards?.[state.active]) {
        const text = read(cardFile(state.active));
        if (text) { const ch = applyCard({ name: state.active, text }); status(state, 'idle', { name: state.active, text }, ch); }
      } else {
        status(state, 'idle');
      }
    }
    // 每 10 个 tick（约 20 秒）核对一次被外部改 drifted 的文件，避免常驻读盘发热。
    if (tickCount % 10 === 0) enforce(state);
  } catch (e) { log('tick failed', e.message); }
  finally { tickBusy = false; }
}

// ---- 命令 ----

export function addToLibrary(cards) {
  const state = fs.existsSync(STATE) ? JSON.parse(fs.readFileSync(STATE, 'utf8')) : {};
  if (!state || typeof state !== 'object' || Array.isArray(state)) throw new Error('卡库状态异常');
  state.cards ??= {};
  if (typeof state.cards !== 'object' || Array.isArray(state.cards)) throw new Error('卡库索引异常');
  const list = finalizeCards(cards, '未命名');
  const names = [];
  let updated = 0;
  let skipped = (Array.isArray(cards) ? cards : []).filter(c => !c || !String(c?.text ?? '').trim() || RESERVED_CARD_NAMES.has(String(c?.name ?? '').trim())).length;
  fs.mkdirSync(CARDS, { recursive: true });
  for (const card of list) {
    const name = card.name;
    if (!name || !card.text || RESERVED_CARD_NAMES.has(name)) { skipped++; continue; }
    try {
      write(cardFile(name), card.text);
    } catch (e) { skipped++; log('library write fail', name, e.message); continue; }
    const existed = Object.hasOwn(state.cards, name);
    state.cards[name] = { chars: [...card.text].length, at: Date.now() };
    names.push(name);
    if (existed) updated++;
  }
  if (names.length) {
    state.revision = (state.revision || 0) + 1;
    saveState(state);
    if (state.active && names.includes(state.active)) {
      const text = read(cardFile(state.active));
      if (text) {
        try {
          const ch = applyCard({ name: state.active, text });
          status(state, 'applied', { name: state.active, text }, ch);
        } catch (e) { log('reapply active fail', e.message); }
      }
    }
  }
  return { names, updated, skipped };
}

export async function importCards(cards) {
  const state = loadState();
  state.cards = state.cards || {};
  state.imported = state.imported || {};
  const list = finalizeCards(cards, '未命名');
  if (!list.length) return null;
  storeCards(list);
  for (const card of list) state.cards[card.name] = { chars: [...card.text].length, at: Date.now() };
  const last = list[list.length - 1];
  state.active = last.name;
  state.revision = (state.revision || 0) + 1;
  saveState(state);
  const ch = applyCard(last);
  status(state, 'applied', last, ch);
  return { names: list.map(c => c.name), channels: ch };
}
export async function removeCards(names) {
  const state = loadState();
  state.cards = state.cards || {};
  const list = (Array.isArray(names) ? names : [names]).filter(Boolean);
  const removed = [];
  for (const nm of list) {
    try { fs.rmSync(cardFile(nm), { force: true }); } catch (e) { log('delete fail', nm, e.message); }
    if (state.cards[nm]) { delete state.cards[nm]; removed.push(nm); }
  }
  let purged = false;
  if (state.active && list.includes(state.active)) {
    purgeAll(); state.active = null; purged = true;
  }
  saveState(state);
  status(state, 'removed');
  return { removed, purged };
}
// 卡名可含空格：先按精确名匹配，再按「唯一前缀/包含」兜底，避免短名撞上长名时选错。
function resolveCardName(state, want) {
  const raw = String(want || '').trim();
  if (!raw) return '';
  const names = Object.keys(state.cards || {});
  if (names.includes(raw)) return raw;
  const norm = (s) => String(s).replace(/\s+/g, ' ').trim().toLowerCase();
  const low = raw.toLowerCase();
  const nraw = norm(raw);
  const exact = names.find(n => n.toLowerCase() === low) || names.find(n => norm(n) === nraw);
  if (exact) return exact;
  const prefixed = names.filter(n => norm(n).startsWith(nraw));
  if (prefixed.length === 1) return prefixed[0];
  const contained = names.filter(n => norm(n).includes(nraw));
  if (contained.length === 1) return contained[0];
  return '';
}
export async function handleCommand(raw) {
  const text = String(raw || '').trim();
  const [verb, ...rest] = text.split(/\s+/);
  const arg = rest.join(' ').trim();
  const state = loadState();
  state.cards = state.cards || {};
  if (!verb || verb === 'list') {
    const names = Object.keys(state.cards);
    return names.length
      ? '角色卡（' + names.length + '）：\n' + names.map(n => '· ' + n + '（' + state.cards[n].chars + ' 字）').join('\n') + '\n当前：' + (state.active || '无')
      : '还没有角色卡。丢文件到 ' + INBOX;
  }
  if (verb === 'use') {
    const name = resolveCardName(state, arg);
    const card = name ? read(cardFile(name)) : null;
    if (!card) {
      if (arg && state.cards[arg] == null && resolveCardName(state, arg) === '') {
        const near = Object.keys(state.cards).filter(n => n.toLowerCase().includes(arg.toLowerCase())).slice(0, 5);
        return '没有这张卡：' + arg + (near.length ? '\n可能是：' + near.join(' / ') : '');
      }
      return '没有这张卡：' + arg;
    }
    state.active = name; state.revision = (state.revision || 0) + 1; saveState(state);
    const ch = applyCard({ name, text: card });
    status(state, 'applied', { name, text: card }, ch);
    return '已注入：' + name + '（AGENTS.md ' + ch.agents + ' 处，人设 ' + (ch.persona ? '已写' : '未写') + '，预设 ' + ch.preset + '，bridge ' + ch.js + '，校验 ' + (ch.verify.ok ? '一致' : '不一致') + '）';
  }
  if (verb === 'off' || verb === 'clear') {
    purgeAll(); state.active = null;
    saveState(state);
    status(state, 'cleared');
    return '已清除角色，四通道全部还原。';
  }
  if (verb === 'wipe' || verb === 'clearall' || verb === '清空') {
    const r = wipeAll();
    return '已一键清空（文件保留）：' + r.steps.map(x => x.label + (x.detail ? ' · ' + x.detail : '')).join('；');
  }
  if (verb === 'verify') {
    if (!state.active) return '当前没有生效的角色卡。';
    const card = read(cardFile(state.active));
    if (!card) return '当前卡文件丢失：' + state.active;
    const v = verifyChannels(state.active, card);
    const dump = (arr, key) => arr.map(x => '  ' + (x.ok ? 'OK  ' : 'DIFF') + ' ' + (x.file || x.dir || key)).join('\n');
    return '当前：' + state.active + '\n四通道：' + (v.ok ? '全部一致' : '有不一致') + '\n'
      + dump(v.agents) + '\n' + '  ' + (v.persona.ok ? 'OK  ' : 'DIFF') + ' ' + v.persona.file + '\n'
      + (v.preset.length ? dump(v.preset) : '  --  无 preset-dsh-go-companion') + '\n' + dump(v.js);
  }
  if (verb === 'import') {
    const target = arg || INBOX;
    let imported = [];
    try {
      const stat = fs.statSync(target);
      if (stat.isDirectory()) {
        for (const e of fs.readdirSync(target)) {
          const f = path.join(target, e);
          try { imported.push(...(importFile(f) || [])); } catch {}
        }
      } else {
        imported = importFile(target);
      }
    } catch (e) { return '导入失败：' + e.message; }
    imported = finalizeCards(imported, path.basename(target, path.extname(target)) || '未命名');
    if (!imported.length) return '没有可导入的文件。';
    storeCards(imported);
    for (const card of imported) state.cards[card.name] = { chars: [...card.text].length, at: Date.now() };
    const last = imported[imported.length - 1];
    state.active = last.name; state.revision = (state.revision || 0) + 1; saveState(state);
    const ch = applyCard(last);
    status(state, 'applied', last, ch);
    return '导入 ' + imported.length + ' 张，已注入：' + last.name;
  }
  if (verb === 'reapply' || verb === 'reinject' || verb === '重新注入') {
    if (!state.active) return '当前没有生效的角色卡。先用 /card use <名字> 选一张。';
    const card = read(cardFile(state.active));
    if (!card) return '当前卡文件丢失：' + state.active;
    const ch = applyCard({ name: state.active, text: card });
    status(state, 'applied', { name: state.active, text: card }, ch);
    return '已重新注入：' + state.active + '（人设 ' + (ch.persona ? '已写' : '未写') + '，预设 ' + ch.preset + '，bridge ' + ch.js + '，校验 ' + (ch.verify.ok ? '一致' : '不一致') + '）';
  }
  if (verb === 'wire') {
    if (arg === 'on' || arg === 'off') return '线级 system 注入已' + (setWire(arg === 'on') ? '开启' : '关闭') + '（下一条请求起生效）';
    const s = wireStatus();
    return '线级 system 注入：' + (s.enabled ? '开' : '关')
      + '（llm/stream 瀑布 → options.system，官方直连 / 中转站同一路）\n'
      + '已注入 ' + s.stats.injected + ' · 已在位 ' + s.stats.present + ' · 放过 ' + s.stats.skipped
      + ' · 空卡 ' + s.stats.empty + ' · 关闭 ' + s.stats.off + ' · 失败 ' + s.stats.fail
      + (s.last ? '\n最近请求：' + String(s.last.provider || '-') + '/' + String(s.last.model || '-') + ' → ' + s.last.action : '');
  }
  return '用法：/card list | use <名字> | import <路径> | off | wipe | reapply | verify | status | wire [on|off]';
}

// ---- Web UI ----
const PAGE = `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>DSH 角色卡</title>
<style>
:root{color-scheme:dark}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:#0b0f14;color:#e8eef6;font:15px/1.55 -apple-system,system-ui,sans-serif;padding:16px 14px 40px}
h1{font-size:19px;margin:0 0 3px;letter-spacing:.2px}
.sub{color:#8fa0b3;font-size:12px;margin-bottom:12px;line-height:1.5}
.card{background:#131a23;border:1px solid #263241;border-radius:14px;padding:13px;margin-bottom:11px}
.card h2{font-size:13px;margin:0 0 9px;color:#8fa0b3;font-weight:600;letter-spacing:.3px}
button{background:#66d9c8;color:#07100f;border:0;border-radius:10px;padding:10px 15px;font-weight:700;font-size:14px;font-family:inherit;cursor:pointer}
button:active{transform:translateY(1px)}
button.ghost{background:#18212c;color:#e8eef6;border:1px solid #263241}
button.danger{background:#2a1b1b;color:#ff7a7a;border:1px solid #402828}
button.mini{padding:6px 11px;font-size:12.5px;border-radius:8px;font-weight:600}
button[disabled]{opacity:.45;cursor:default}
.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.item{display:flex;justify-content:space-between;align-items:center;gap:10px;padding:9px 0;border-bottom:1px solid #1c2530}
.item:last-child{border-bottom:0}
.item .grow{min-width:0;flex:1}
.name{font-weight:700;word-break:break-all}
.meta{color:#8fa0b3;font-size:12px;margin-top:2px}
#log{color:#9fb0c4;font-size:12.5px;white-space:pre-wrap;margin-top:10px;line-height:1.55;min-height:1em}
input[type=file]{display:none}
input[type=search]{width:100%;background:#0e141b;border:1px solid #263241;border-radius:9px;color:#e8eef6;padding:9px 11px;font:inherit;font-size:14px;margin-bottom:8px}
.active{color:#66d9c8}
.badge{display:inline-block;padding:1px 7px;border-radius:99px;font-size:11px;font-weight:600;margin-left:6px;vertical-align:1px}
.badge.ok{background:#0f2f2b;color:#66d9c8}
.badge.warn{background:#2f1b1b;color:#ff9a9a}
.badge.idle{background:#1d2732;color:#9fb0c4}
.mono{font-variant-numeric:tabular-nums}
.wipe{display:flex;align-items:center;gap:10px;margin-top:11px;padding-top:11px;border-top:1px solid #1c2530}
.switch{position:relative;display:inline-flex;align-items:center;gap:9px;cursor:pointer;user-select:none}
.switch input{position:absolute;opacity:0;width:0;height:0}
.switch .track{width:46px;height:26px;border-radius:99px;background:#263241;position:relative;transition:background .18s;flex:none}
.switch .knob{position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%;background:#8fa0b3;transition:transform .18s,background .18s}
.switch input:checked + .track{background:#2f6f66}
.switch input:checked + .track .knob{transform:translateX(20px);background:#66d9c8}
.switch input:disabled + .track{opacity:.55}
.switch .slabel{font-size:14px;font-weight:700}
.progress-wrap{margin-top:10px}
.progress{height:8px;border-radius:99px;background:#1c2530;overflow:hidden}
.progress-bar{height:100%;width:0;background:linear-gradient(90deg,#66d9c8,#3aa8c9);border-radius:99px;transition:width .25s ease}
.progress-bar.fail{background:#ff7a7a}
#wipeSteps{white-space:pre-wrap;line-height:1.5;margin-top:6px}
.drop{margin-top:11px;border:1px dashed #2c3a4a;border-radius:10px;padding:10px;text-align:center;color:#8fa0b3;font-size:12.5px}
.drop.over{border-color:#66d9c8;color:#66d9c8;background:#0f2f2b}
#impWrap{margin-top:8px}
</style></head><body>
<h1>DSH 角色卡</h1>
<div class="sub">角色卡即权威 · 线级 system 注入（官方直连 / 中转站同一路） · 四通道校验 · 掉线自愈</div>

<div class="card">
  <div class="row">
    <button onclick="pick.click()">导入角色卡</button>
    <button class="ghost" onclick="verify()">校验</button>
    <button class="ghost" onclick="wireInfo()">注入状态</button>
    <button class="ghost" onclick="reapply()">重新注入</button>
    <button class="danger" onclick="clearAll()">清除角色</button>
  </div>
  <div class="wipe">
    <label class="switch">
      <input type="checkbox" id="wipeSwitch" onchange="wipeAll(this)">
      <span class="track"><span class="knob"></span></span>
      <span class="slabel">一键清空</span>
    </label>
    <span class="meta">清空全局指令 MD 与插件注入内容，保留文件与卡库</span>
  </div>
  <div id="wipeProgress" class="progress-wrap" hidden>
    <div class="progress"><div id="wipeBar" class="progress-bar"></div></div>
    <div id="wipeSteps" class="meta"></div>
  </div>
  <div id="drop" class="drop">把角色卡文件拖到这里，或点上方「导入角色卡」</div>
  <div id="impWrap" class="progress-wrap" hidden>
    <div class="progress"><div id="impBar" class="progress-bar"></div></div>
    <div id="impInfo" class="meta"></div>
  </div>
  <input id="pick" type="file" multiple>
  <div id="log">就绪。支持 TXT / MD / JSON / XML / YAML / JSONL / PNG / ZIP。</div>
</div>

<div class="card">
  <h2>当前生效</h2>
  <div id="active"><div class="meta">读取中…</div></div>
</div>

<div class="card">
  <h2>卡片库</h2>
  <input id="q" type="search" placeholder="搜索卡名" autocomplete="off">
  <div id="list"><div class="meta">加载中…</div></div>
</div>

<script>
const $ = (id) => document.getElementById(id);
const log = (s) => { $('log').textContent = s; };
let ALL = [];
let ACTIVE = null;
let bus = null;

function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }

// 大文件把 ArrayBuffer 直接转 base64 会撑爆调用栈（展开运算符），分块处理。
function toBase64(buf){
  const bytes = new Uint8Array(buf);
  const CHUNK = 0x8000;
  let out = '';
  for (let i = 0; i < bytes.length; i += CHUNK) {
    out += String.fromCharCode.apply(null, bytes.subarray(i, i + CHUNK));
  }
  return btoa(out);
}

async function api(path, opt){
  const r = await fetch(path, Object.assign({ cache: 'no-store' }, opt || {}));
  const text = await r.text();
  try { return JSON.parse(text); } catch { throw new Error('接口返回异常：' + text.slice(0, 120)); }
}

function renderActive(){
  const el = $('active');
  if (!ACTIVE) { el.innerHTML = '<div class="meta">暂未配置全局角色卡。从下面选一张卡，或先导入。</div>'; return; }
  const card = ALL.find(c => c.name === ACTIVE);
  const chars = card ? card.chars : 0;
  const tone = card && card.verified === true ? 'ok' : card && card.verified === false ? 'warn' : 'idle';
  const text = card && card.verified === true ? '文件校验通过' : card && card.verified === false ? '文件校验不一致' : '等待校验';
  el.innerHTML = '<div class="row" style="justify-content:space-between"><div class="grow">'
    + '<div class="name active">' + esc(ACTIVE) + '<span class="badge ' + tone + '">' + text + '</span></div>'
    + '<div class="meta mono">' + chars + ' 字</div></div>'
    + '<button class="ghost mini" onclick="verify()">校验</button></div>';
}

function renderList(){
  const el = $('list');
  const q = $('q').value.trim().toLowerCase();
  const items = q ? ALL.filter(c => c.name.toLowerCase().includes(q)) : ALL;
  if (!ALL.length) { el.innerHTML = '<div class="meta">还没有角色卡。点上面的「导入角色卡」，或在手机里把文件丢进 Download/角色卡/。</div>'; return; }
  if (!items.length) { el.innerHTML = '<div class="meta">没有匹配「' + esc(q) + '」的卡。</div>'; return; }
  el.innerHTML = items.map(c => {
    const on = c.name === ACTIVE;
    return '<div class="item"><div class="grow"><div class="name' + (on ? ' active' : '') + '">' + esc(c.name) + '</div>'
      + '<div class="meta mono">' + c.chars + ' 字' + (on ? ' · 生效中' : '') + '</div></div>'
      + '<div class="row">'
      + (on ? '' : '<button class="ghost mini" data-n="' + esc(c.name) + '" onclick="use(this.dataset.n)">使用</button>')
      + '<button class="danger mini" data-n="' + esc(c.name) + '" onclick="del(this.dataset.n)">删除</button>'
      + '</div></div>';
  }).join('');
}

async function load(){
  try {
    const j = await api('/api/cards');
    if (!j || !Array.isArray(j.cards)) throw new Error('卡库读取失败');
    ALL = j.cards;
    ACTIVE = j.active || null;
    renderActive();
    renderList();
  } catch (e) {
    $('list').innerHTML = '<div class="meta">' + esc(e.message || e) + '</div>';
  }
}

async function use(n){
  try {
    const j = await api('/api/use?name=' + encodeURIComponent(n), { method: 'POST' });
    log(j.ok ? ('已切换到：' + j.name + '（线级注入下一条请求即生效）') : ('切换失败：' + (j.reason || '未知原因')));
    await load();
  } catch (e) { log('切换出错：' + (e.message || e)); }
}

async function del(n){
  if (!confirm('删除角色卡「' + n + '」？卡片文件会一并删除。')) return;
  try {
    const j = await api('/api/remove?name=' + encodeURIComponent(n), { method: 'POST' });
    log(j.ok ? ('已删除：' + n + (j.purged ? '（它是当前生效卡，已一并清除）' : '')) : ('删除失败：' + (j.reason || '未知原因')));
    await load();
  } catch (e) { log('删除出错：' + (e.message || e)); }
}

async function clearAll(){
  if (!ACTIVE) { log('当前没有生效的角色卡。'); return; }
  if (!confirm('清除当前角色卡？四通道会全部还原到应用之前。')) return;
  try {
    const j = await api('/api/clear', { method: 'POST' });
    log(j.ok ? '已清除，四通道已还原' : ('清除失败：' + (j.reason || '未知原因')));
    await load();
  } catch (e) { log('清除出错：' + (e.message || e)); }
}

async function verify(){
  try {
    const j = await api('/api/verify');
    if (j.ok) log('四通道全部一致 · ' + j.active);
    else {
      const v = j.verify || {};
      const bad = [];
      for (const x of (v.agents || [])) if (!x.ok) bad.push('AGENTS 残留');
      if (v.persona && !v.persona.ok) bad.push('人设文件');
      for (const x of (v.preset || [])) if (!x.ok) bad.push('预设 ' + x.file.split('/').pop());
      for (const x of (v.js || [])) if (!x.ok) bad.push('bridge ' + x.dir.split('/').pop());
      log('不一致：' + (j.reason || (bad.join(' / ') || '需要重新应用角色卡')));
    }
    await load();
  } catch (e) { log('校验出错：' + (e.message || e)); }
}

let WIPING = false;
function setWipeProgress(pct, text, bad){
  const wrap = $('wipeProgress');
  if (!wrap) return;
  wrap.hidden = false;
  const bar = $('wipeBar');
  bar.style.width = Math.max(0, Math.min(100, pct)) + '%';
  bar.className = 'progress-bar' + (bad ? ' fail' : '');
  if (text != null) $('wipeSteps').textContent = text;
}
function resetWipeSwitch(){
  WIPING = false;
  const sw = $('wipeSwitch');
  if (sw) { sw.checked = false; sw.disabled = false; }
}

async function wipeAll(el){
  if (WIPING) return;
  const want = !!(el && el.checked);
  if (!want) return;
  if (!confirm('一键清空？\\n\\n会清空全局指令 MD 中的注入内容、伙伴人设、预设 prefix、bridge 补丁，并取消当前生效的角色卡。文件保留，卡库保留。')) {
    resetWipeSwitch();
    return;
  }
  WIPING = true;
  if (el) el.disabled = true;
  setWipeProgress(8, '正在清空…');
  try {
    const j = await api('/api/wipe', { method: 'POST' });
    if (!j.ok) { setWipeProgress(100, '清空失败：' + (j.reason || '未知原因'), true); resetWipeSwitch(); return; }
    const steps = Array.isArray(j.steps) ? j.steps : [];
    for (let i = 0; i < steps.length; i++) {
      const st = steps[i];
      setWipeProgress(Math.round(8 + (92 * (i + 1)) / Math.max(1, steps.length)),
        '✓ ' + st.label + (st.detail ? ' · ' + st.detail : ''));
      await new Promise(r => setTimeout(r, 90));
    }
    setWipeProgress(100, '已清空：' + steps.length + ' 项（文件保留，卡库保留）');
    log('已一键清空全部注入内容。文件保留，卡库保留。');
    await load();
  } catch (e) {
    setWipeProgress(100, '清空出错：' + (e.message || e), true);
  } finally {
    resetWipeSwitch();
  }
}

async function reapply(){
  if (!ACTIVE) { log('当前没有生效的角色卡。'); return; }
  try {
    const j = await api('/api/reapply', { method: 'POST' });
    if (j.ok) {
      const ch = j.channels || {};
      const v = ch.verify || {};
      log('已重新注入：' + j.name + '（人设 ' + (ch.persona ? '已写' : '未写') + '，预设 ' + (ch.preset || 0) + '，bridge ' + (ch.js || 0) + '，校验 ' + (v.ok ? '一致' : '不一致') + '）');
    } else {
      log('重新注入失败：' + (j.reason || '未知原因'));
    }
    await load();
  } catch (e) { log('重新注入出错：' + (e.message || e)); }
}

function setImpProgress(pct, text){
  const wrap = $('impWrap');
  if (!wrap) return;
  wrap.hidden = false;
  $('impBar').style.width = Math.max(0, Math.min(100, pct)) + '%';
  if (text != null) $('impInfo').textContent = text;
}

async function importFiles(files){
  if (!files || !files.length) return;
  let done = 0, failed = 0, idx = 0;
  const total = files.length;
  for (const f of files) {
    idx++;
    setImpProgress(Math.round(((idx - 1) / total) * 100), '导入 ' + idx + '/' + total + ' · ' + f.name + ' …');
    try {
      const b = await f.arrayBuffer();
      const j = await api('/api/upload', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ name: f.name, data: toBase64(b) }),
      });
      if (j.ok) done += (j.imported || []).length;
      else { failed++; log('失败：' + f.name + ' · ' + (j.reason || '未知原因')); }
    } catch (err) { failed++; log('失败：' + f.name + ' · ' + (err.message || err)); }
  }
  setImpProgress(100, '导入完成：成功 ' + done + ' 张' + (failed ? '，失败 ' + failed + ' 个文件' : ''));
  log('导入完成：成功 ' + done + ' 张' + (failed ? '，失败 ' + failed + ' 个文件' : ''));
  await load();
}

async function wireInfo(){
  try {
    const j = await api('/api/wire');
    const s = j.stats || {};
    let out = '线级注入：' + (j.enabled ? '开' : '关')
      + ' · 适配器 ' + j.adapters
      + '\\n已注入 ' + (s.injected || 0) + ' · 已在位 ' + (s.present || 0) + ' · 放过 ' + (s.skipped || 0)
      + ' · 空卡 ' + (s.empty || 0) + ' · 关闭 ' + (s.off || 0) + ' · 失败 ' + (s.fail || 0);
    if (j.last) out += '\\n最近请求：' + j.last.provider + '/' + j.last.model + ' → ' + j.last.action;
    log(out);
  } catch (e) { log('读取注入状态出错：' + (e.message || e)); }
}

$('pick').addEventListener('change', async e => {
  const files = [...e.target.files];
  e.target.value = '';
  await importFiles(files);
});

const dropEl = $('drop');
if (dropEl) {
  ['dragenter', 'dragover'].forEach(ev => dropEl.addEventListener(ev, e => { e.preventDefault(); dropEl.classList.add('over'); }));
  ['dragleave', 'drop'].forEach(ev => dropEl.addEventListener(ev, e => { e.preventDefault(); dropEl.classList.remove('over'); }));
  dropEl.addEventListener('drop', async e => {
    const files = [...((e.dataTransfer && e.dataTransfer.files) || [])];
    await importFiles(files);
  });
  dropEl.addEventListener('click', () => $('pick').click());
}

$('q').addEventListener('input', renderList);
load();
</script></body></html>`;

function startUi() {
  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    const send = (code, type, body) => { res.writeHead(code, { 'content-type': type, 'cache-control': 'no-store' }); res.end(body); };
    const json = (o) => { try { send(200, 'application/json; charset=utf-8', JSON.stringify(o)); } catch {} };
    try {
      if (req.method === 'GET' && (url.pathname === '/' || url.pathname === '/index.html')) return send(200, 'text/html; charset=utf-8', PAGE);
      if (req.method === 'GET' && url.pathname === '/api/cards') {
        const s = loadState();
        const active = s.active || null;
        // 只对当前生效的那张卡做一次校验，其余卡不读盘，列表因此保持即时。
        let verified;
        let reason;
        if (active) {
          const text = read(cardFile(active));
          if (text) {
            try { verified = verifyChannels(active, text).ok; } catch (e) { verified = false; reason = String((e && e.message) || e); }
          } else { verified = false; reason = '卡文件丢失'; }
        }
        return json({
          ok: true,
          active,
          revision: s.revision ?? 0,
          verified,
          reason,
          cards: Object.keys(s.cards || {}).map(n => ({
            name: n,
            chars: s.cards[n] && s.cards[n].chars ? s.cards[n].chars : 0,
            at: s.cards[n] && s.cards[n].at ? s.cards[n].at : 0,
            active: active === n,
            ...(active === n ? { verified } : {}),
          })),
        });
      }
      if (req.method === 'GET' && url.pathname === '/api/status') {
        const s = loadState();
        const active = s.active || null;
        const text = active ? read(cardFile(active)) : null;
        const v = text ? verifyChannels(active, text) : null;
        return json({ ok: true, active, revision: s.revision ?? 0, cards: Object.keys(s.cards || {}).length, verify: v, wire: wireStatus() });
      }
      if (req.method === 'POST' && url.pathname === '/api/wipe') {
        return json(wipeAll());
      }
      if (req.method === 'POST' && url.pathname === '/api/reapply') {
        return json(reapplyActive());
      }
      if (req.method === 'GET' && url.pathname === '/api/wire') {
        const set = url.searchParams.get('set');
        if (set === 'on' || set === 'off') setWire(set === 'on');
        const lines = set ? [] : (read(WIRE_LOG) || '').trim().split('\n').slice(-12).filter(Boolean).map(l => { try { return JSON.parse(l); } catch { return l; } });
        return json({ ...wireStatus(), lines });
      }
      if (req.method === 'GET' && url.pathname === '/api/verify') {
        const s = loadState();
        if (!s.active) return json({ ok: false, reason: '没有生效的角色卡' });
        const card = read(cardFile(s.active));
        if (!card) return json({ ok: false, reason: '卡文件丢失' });
        const v = verifyChannels(s.active, card);
        return json({ ok: v.ok, active: s.active, verify: v });
      }
      if (req.method === 'POST' && url.pathname === '/api/use') {
        const s = loadState();
        const nm = resolveCardName(s, url.searchParams.get('name') || '');
        const text = nm ? read(cardFile(nm)) : null;
        if (!text) return json({ ok: false, reason: '没有这张卡' });
        if (s.active === nm && text === activeCardText()) return json({ ok: true, name: nm, unchanged: true });
        s.active = nm; s.revision = (s.revision || 0) + 1; saveState(s);
        const ch = applyCard({ name: nm, text });
        status(s, 'applied', { name: nm, text }, ch);
        return json({ ok: true, name: nm, channels: ch });
      }
      if (req.method === 'POST' && url.pathname === '/api/remove') {
        const s = loadState();
        const nm = resolveCardName(s, url.searchParams.get('name') || '');
        if (!nm) return json({ ok: false, reason: '没有这张卡' });
        const r = await removeCards([nm]);
        return json({ ok: true, removed: r.removed, purged: r.purged });
      }
      if (req.method === 'POST' && url.pathname === '/api/clear') {
        purgeAll();
        const s = loadState(); s.active = null; s.revision = (s.revision || 0) + 1;
        if (s.pure !== undefined) delete s.pure;
        saveState(s);
        status(s, 'cleared');
        return json({ ok: true });
      }
      if (req.method === 'POST' && url.pathname === '/api/upload') {
        const limit = 32 * 1024 * 1024;
        let raw = '';
        let aborted = false;
        req.on('data', d => {
          if (aborted) return;
          raw += d;
          if (raw.length > limit) { aborted = true; raw = ''; try { json({ ok: false, reason: '文件超过 32MB 上限' }); } catch {} req.destroy(); }
        });
        req.on('end', () => {
          if (aborted) return;
          try {
            const body = JSON.parse(raw);
            const buf = Buffer.from(String(body.data || ''), 'base64');
            const cards = importBuffer(String(body.name || 'card.txt'), buf);
            if (!cards || !cards.length) return json({ ok: false, reason: '没有可导入的内容' });
            Promise.resolve(importCards(cards))
              .then(r => json({ ok: true, imported: r ? r.names : [] }))
              .catch(e => json({ ok: false, reason: e.message }));
          } catch (e) { json({ ok: false, reason: e.message }); }
        });
        req.on('error', () => { try { json({ ok: false, reason: '上传中断' }); } catch {} });
        return;
      }
      send(404, 'text/plain; charset=utf-8', 'not found');
    } catch (e) { send(500, 'text/plain; charset=utf-8', 'error: ' + e.message); }
  });
  // 端口被上一代实例占着时换号，不再死磕同一个端口刷错误日志。
  let uiPort = UI_PORT;
  let uiTries = 0;
  const uiRetryMax = Math.max(1, Number(env('DSHCARD_UI_TRIES', '12')));
  server.on('error', e => {
    const code = e && e.code;
    if (code !== 'EADDRINUSE' && code !== 'EACCES') { log('ui server error', code || (e && e.message)); return; }
    if (uiTries >= uiRetryMax) { log('ui port exhausted at ' + uiPort); try { server.close(); } catch {} return; }
    uiTries++;
    uiPort = UI_PORT + uiTries;
    log('ui port busy, trying ' + uiPort);
    setTimeout(() => { try { server.listen(uiPort, '127.0.0.1'); } catch (e2) { log('ui retry throw', e2 && e2.message); } }, 300);
  });
  server.on('listening', () => log('UI http://127.0.0.1:' + uiPort));
  try { server.listen(uiPort, '127.0.0.1'); } catch (e) { log('ui listen throw', e && e.message); }
  uiServer = server;
}

function lockHeld() {
  try {
    const pid = parseInt(read(LOCK) || '0', 10);
    if (!pid) return false;
    process.kill(pid, 0);
    return pid !== process.pid;
  } catch { return false; }
}

export function apply(ctx) {
  try { installRoleCardPrompt(ctx); } catch (e) { log('prompt channel failed', e && e.message); }
  try { installWireCard(ctx); } catch (e) { log('wire channel failed', e && e.message); }
  try { installRoleCardHistoryCompaction(ctx); } catch (e) { log('compaction channel failed', e && e.message); }
  try {
    fs.mkdirSync(CARDS, { recursive: true });
    fs.mkdirSync(ORIG, { recursive: true });
    if (lockHeld()) { log('another instance is already running; staying idle'); return; }
    write(LOCK, String(process.pid));
    timer = setInterval(tick, TICK_MS);
    tick();
    log('started; inbox=' + INBOX + ' home=' + HOME);
  } catch (e) { log('start failed', e && e.message); }
  try {
    ctx.inject(['commands'], (owner) => {
      try {
        const table = owner && owner.commands;
        if (!table || typeof table.register !== 'function') { log('commands service unavailable'); return; }
        table.register({
          definitionId: 'dshcard',
          name: 'card',
          description: '角色卡：list / use <名字> / import <路径> / off / wipe / reapply / verify / wire',
          handler: async (invocation) => {
            try { return { kind: 'success', text: await handleCommand(invocation && invocation.rawInput) }; }
            catch (e) { return { kind: 'error', text: '角色卡出错：' + (e && e.message) }; }
          }
        });
        log('command /card registered');
      } catch (e) { log('command register failed', e && e.message); }
    });
  } catch (e) { log('command inject failed', e && e.message); }
  try { startUi(); } catch (e) { log('ui start failed', e && e.message); }
  if (ctx && ctx.effect) { try { ctx.effect(() => () => { if (timer) clearInterval(timer); try { uiServer && uiServer.close(); } catch {} }); } catch {} }
}

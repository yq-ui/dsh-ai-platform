// dshcard — 角色卡插件（引擎内运行，不需要 APK、不需要 root）
// 定位：角色卡是唯一权威。一张卡应用后，AGENTS.md / 伙伴人设 / 预设 prefix / bridge 补丁 四处同步，
// 之后每轮 tick 校验，被人改掉就自动改回来。清卡时四处一起还原到「第一张卡应用之前」的原样。
//
// 投放：把 TXT / MD / JSON / ZIP 丢进 /sdcard/Download/角色卡/ ，2 秒内自动导入并生效
// 清除：放一个空的 _clear 文件
// 命令：/card list | use <名字> | import <路径> | off | verify | status
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as os from 'node:os';
import * as crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import * as http from 'node:http';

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

const log = (...a) => { try { console.log('[dshcard]', ...a); } catch {} };
const read = (f) => { try { return fs.readFileSync(f, 'utf8'); } catch { return null; } };
const exists = (f) => { try { return fs.existsSync(f); } catch { return false; } };
const write = (f, s) => { fs.mkdirSync(path.dirname(f), { recursive: true }); const t = f + '.tmp-' + process.pid; fs.writeFileSync(t, s, 'utf8'); fs.renameSync(t, f); };
const sha = (s) => crypto.createHash('sha256').update(String(s), 'utf8').digest('hex');
const slug = (s) => String(s).replace(/[^a-zA-Z0-9._-]+/g, '_').replace(/^_+|_+$/g, '').slice(-60) || 'x';
const safeName = (s) => String(s).replace(/[\\/:*?"<>|]/g, '_');

function loadState() { try { return JSON.parse(read(STATE) || '{}'); } catch { return {}; } }
let cardTextCache = { at: 0, text: '' };
function saveState(s) { cardTextCache = { at: 0, text: '' }; write(STATE, JSON.stringify(s, null, 2)); }

function activeCardText() {
  const now = Date.now();
  if (cardTextCache.at && now - cardTextCache.at < 500) return cardTextCache.text;
  const state = loadState();
  const name = state.active;
  const text = name ? read(cardFile(name)) : null;
  const value = text ? String(text).trim() : '';
  cardTextCache = { at: now, text: value };
  return value;
}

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
  return { ok, agents, persona, preset, js };
}

// ---- 应用 / 清除 ----
export function applyCard(card) {
  let agents = 0;
  try { agents = clearAgentsCard(); } catch (e) { log('agents clear fail', e.message); }
  const channels = { agents, persona: 0, preset: 0, js: 0 };
  cardTextCache = { at: 0, text: '' };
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

// ---- 导入 ----
function parseJsonCard(raw) {
  const root = JSON.parse(raw);
  const pick = (...keys) => { for (const k of keys) { const v = root?.[k] ?? root?.data?.[k]; if (typeof v === 'string' && v.trim()) return v; } return null; };
  const card = (root && root.data && (root.data.description || root.data.first_mes || root.data.personality)) ? root.data : root;
  const g = (k) => (typeof card[k] === 'string' && card[k].trim() ? card[k].trim() : null);
  const nm = g('name') || g('char_name') || pick('title') || '未命名';
  const parts = ['你的名字是「' + nm + '」。'];
  const add = (label, v) => { if (v) parts.push('【' + label + '】\n' + v); };
  add('设定', g('description'));
  add('性格', g('personality'));
  add('场景', g('scenario'));
  add('指令', g('system_prompt'));
  add('补充指令', g('post_history_instructions'));
  add('补充设定', g('content') || g('prompt') || g('text') || g('persona'));
  add('开场白', g('first_mes'));
  add('示例对话', g('mes_example'));
  const text = parts.join('\n\n').trim();
  if (!text) throw new Error('JSON 没有可用字段');
  return [{ name: nm, text }];
}
export function importBuffer(fname, buffer) {
  const label = fname || 'card.txt';
  const ext = path.extname(label).toLowerCase();
  const base = path.basename(label, ext).trim() || '未命名';
  if (ext === '.zip') {
    const tmp = path.join(os.tmpdir(), 'dshcard-zip-' + process.pid + '-' + Date.now() + '.zip');
    fs.writeFileSync(tmp, buffer);
    try { return importZip(tmp); } finally { try { fs.rmSync(tmp, { force: true }); } catch {} }
  }
  const text = buffer.toString('utf8').replace(/^\uFEFF/, '');
  if (ext === '.json') return parseJsonCard(text);
  if (['.txt', '.md', '.markdown'].includes(ext)) { if (!text.trim()) throw new Error('内容为空'); return [{ name: base, text: text.trim() }]; }
  throw new Error('不支持的类型：' + ext);
}
function importFile(file) {
  const base = path.basename(file);
  const ext = path.extname(base).toLowerCase();
  const raw = fs.readFileSync(file);
  const text = raw.toString('utf8').replace(/^\uFEFF/, '');
  if (ext === '.json') return parseJsonCard(text);
  if (ext === '.txt' || ext === '.md' || ext === '.markdown') { if (!text.trim()) throw new Error('内容为空'); return [{ name: path.basename(base, ext), text: text.trim() }]; }
  return null;
}
function importZip(file) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'dshcard-'));
  try { execFileSync('unzip', ['-o', '-q', file, '-d', tmp], { stdio: 'ignore' }); }
  catch (e) { fs.rmSync(tmp, { recursive: true, force: true }); throw new Error('解压失败：' + e.message); }
  const out = [];
  const walk = (dir) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p2 = path.join(dir, e.name);
      if (e.isDirectory()) { walk(p2); continue; }
      const ext = path.extname(e.name).toLowerCase();
      if (!['.txt', '.md', '.markdown', '.json'].includes(ext)) continue;
      if (/说明|readme/i.test(e.name)) continue;
      try { out.push(...importFile(p2)); } catch (err) { log('zip entry skip', e.name, err.message); }
    }
  };
  walk(tmp);
  fs.rmSync(tmp, { recursive: true, force: true });
  return out;
}
function storeCards(cards) {
  for (const card of cards) write(path.join(CARDS, safeName(card.name) + '.txt'), card.text);
}
function cardFile(name) { return path.join(CARDS, safeName(name) + '.txt'); }

// ---- tick ----
let timer = null;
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

function rolePromptText(agent) {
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

function status(state, phase, card, channels) {
  const v = channels && channels.verify;
  const lines = [
    '时间：' + new Date().toLocaleString('zh-CN'),
    '阶段：' + phase,
    '当前角色：' + (state.active || '无'),
    card ? '字数：' + [...card.text].length : '',
    channels ? '注入方式：系统提示词（每个会话只提交一次）' : '',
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

    const imported = [];
    for (const entry of fs.readdirSync(INBOX, { withFileTypes: true })) {
      if (!entry.isFile()) continue;
      const file = path.join(INBOX, entry.name);
      const base = entry.name;
      if (base.startsWith('_') || base === 'status.txt') continue;
      if (/说明|readme|read\s*me/i.test(base)) continue;
      const ext = path.extname(base).toLowerCase();
      if (!['.txt', '.md', '.markdown', '.json', '.zip'].includes(ext)) continue;
      const data = fs.readFileSync(file);
      const hash = crypto.createHash('sha1').update(data).digest('hex');
      if (state.imported[base] === hash) continue;
      try {
        imported.push(...(ext === '.zip' ? importZip(file) : importFile(file)));
        state.imported[base] = hash;
      } catch (e) { log('import failed', base, e.message); }
    }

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
      const want = (read(useFile) || '').trim();
      fs.rmSync(useFile, { force: true });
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
}

// ---- 命令 ----
export function addToLibrary(cards) {
  const state = fs.existsSync(STATE) ? JSON.parse(fs.readFileSync(STATE, 'utf8')) : {};
  if (!state || typeof state !== 'object' || Array.isArray(state)) throw new Error('卡库状态异常');
  state.cards ??= {};
  if (typeof state.cards !== 'object' || Array.isArray(state.cards)) throw new Error('卡库索引异常');
  const names = [];
  let skipped = 0;
  fs.mkdirSync(CARDS, { recursive: true });
  for (const card of cards) {
    const name = String(card?.name || '').trim();
    if (!name || !card.text?.trim() || name === '__proto__' || name === state.active || Object.hasOwn(state.cards, name)) {
      skipped++;
      continue;
    }
    try {
      fs.writeFileSync(cardFile(name), card.text, { flag: 'wx' });
    } catch (err) {
      if (err.code !== 'EEXIST') throw err;
      skipped++;
      continue;
    }
    state.cards[name] = { chars: [...card.text].length, at: Date.now() };
    names.push(name);
    saveState(state);
  }
  return { names, skipped };
}

export async function importCards(cards) {
  const state = loadState();
  state.cards = state.cards || {};
  state.imported = state.imported || {};
  const list = (cards || []).filter(c => c && c.text && String(c.text).trim());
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
  if (state.active && list.includes(state.active)) { purgeAll(); state.active = null; purged = true; }
  saveState(state);
  status(state, 'removed');
  return { removed, purged };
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
    const card = read(cardFile(arg));
    if (!card) return '没有这张卡：' + arg;
    state.active = arg; state.revision = (state.revision || 0) + 1; saveState(state);
    const ch = applyCard({ name: arg, text: card });
    status(state, 'applied', { name: arg, text: card }, ch);
    return '已注入：' + arg + '（AGENTS.md ' + ch.agents + ' 处，人设 ' + (ch.persona ? '已写' : '未写') + '，预设 ' + ch.preset + '，bridge ' + ch.js + '，校验 ' + (ch.verify.ok ? '一致' : '不一致') + '）';
  }
  if (verb === 'off' || verb === 'clear') {
    purgeAll(); state.active = null; saveState(state);
    status(state, 'cleared');
    return '已清除角色，四通道全部还原。';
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
          try { imported.push(...(e.toLowerCase().endsWith('.zip') ? importZip(f) : (importFile(f) || []))); } catch {}
        }
      } else {
        imported = target.toLowerCase().endsWith('.zip') ? importZip(target) : importFile(target);
      }
    } catch (e) { return '导入失败：' + e.message; }
    if (!imported.length) return '没有可导入的文件。';
    storeCards(imported);
    for (const card of imported) state.cards[card.name] = { chars: [...card.text].length, at: Date.now() };
    const last = imported[imported.length - 1];
    state.active = last.name; state.revision = (state.revision || 0) + 1; saveState(state);
    const ch = applyCard(last);
    status(state, 'applied', last, ch);
    return '导入 ' + imported.length + ' 张，已注入：' + last.name;
  }
  return '用法：/card list | use <名字> | import <路径> | off | verify | status';
}

// ---- Web UI ----
const PAGE = `<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>DSH 角色卡</title>
<style>
body{margin:0;background:#0b0f14;color:#e8eef6;font:15px/1.55 sans-serif;padding:18px}
h1{font-size:20px;margin:0 0 2px}
.sub{color:#8fa0b3;font-size:12px;margin-bottom:14px}
.card{background:#131a23;border:1px solid #263241;border-radius:14px;padding:14px;margin-bottom:12px}
button{background:#66d9c8;color:#07100f;border:0;border-radius:10px;padding:11px 16px;font-weight:700;font-size:14px}
button.ghost{background:#18212c;color:#e8eef6;border:1px solid #263241}
button.danger{background:#2a1b1b;color:#ff7a7a;border:1px solid #402828}
.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.item{display:flex;justify-content:space-between;align-items:center;padding:10px 0;border-bottom:1px solid #1c2530}
.item:last-child{border-bottom:0}
.name{font-weight:700}
.meta{color:#8fa0b3;font-size:12px}
#log{color:#8fa0b3;font-size:12px;white-space:pre-wrap;margin-top:8px}
input[type=file]{display:none}
.active{color:#66d9c8}
</style></head><body>
<h1>DSH 角色卡</h1>
<div class="sub">插件直连 · 角色卡即权威 · 四通道同步校验</div>
<div class="card">
  <div class="row">
    <button onclick="pick.click()">导入 TXT / MD / JSON / ZIP</button>
    <button class="ghost" onclick="load()">刷新</button>
    <button class="ghost" onclick="verify()">校验</button>
    <button class="danger" onclick="clearAll()">清除角色</button>
  </div>
  <input id="pick" type="file" multiple accept=".txt,.md,.markdown,.json,.zip">
  <div id="log"></div>
</div>
<div class="card"><div class="sub" style="margin:0 0 6px">卡片库</div><div id="list">加载中…</div></div>
<script>
const log = (s)=>document.getElementById('log').textContent = s;
async function load(){
  const el = document.getElementById('list');
  try {
    const r = await fetch('/api/cards',{cache:'no-store'}); const j = await r.json();
    if(!j.cards || !j.cards.length){ el.innerHTML = '<div class="meta">还没有角色卡，点上面的按钮导入。</div>'; return; }
    el.innerHTML = j.cards.map(c=>'<div class="item"><div><div class="name '+(c.active?'active':'')+'">'+esc(c.name)+'</div><div class="meta">'+c.chars+' 字</div></div><button class="ghost" data-card="'+encodeURIComponent(c.name)+'" onclick="use(decodeURIComponent(this.dataset.card))">'+(c.active?'生效中':'使用')+'</button></div>').join('');
  } catch(e){ el.innerHTML = '<div class="meta">读取卡库失败：'+esc(String((e&&e.message)||e))+'</div>'; }
}
function esc(s){return String(s).replace(/[&<>"]/g, c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]))}
async function use(n){ const r=await fetch('/api/use?name='+n,{method:'POST'}); const j=await r.json(); log(j.ok?('已启用：'+j.name):('失败：'+j.reason)); load(); }
async function clearAll(){ const r=await fetch('/api/clear',{method:'POST'}); const j=await r.json(); log(j.ok?'已清除，四通道已还原':('失败：'+j.reason)); load(); }
async function verify(){ const r=await fetch('/api/verify'); const j=await r.json(); log(j.ok?('四通道全部一致 · '+j.active):('不一致：'+JSON.stringify(j.verify))); }
document.getElementById('pick').addEventListener('change', async e=>{
  const files=[...e.target.files]; let done=0;
  for(const f of files){
    log('导入 '+f.name+' …');
    const b = await f.arrayBuffer();
    const b64 = btoa(String.fromCharCode(...new Uint8Array(b)));
    const r = await fetch('/api/upload',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({name:f.name,data:b64})});
    const j = await r.json();
    if(j.ok) done += j.imported.length; else log('失败：'+j.reason);
  }
  log('完成，导入 '+done+' 张');
  e.target.value=''; load();
});
load();
</script></body></html>`;

function startUi() {
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    const send = (code, type, body) => { res.writeHead(code, { 'content-type': type, 'cache-control': 'no-store' }); res.end(body); };
    const json = (o) => send(200, 'application/json; charset=utf-8', JSON.stringify(o));
    try {
      if (req.method === 'GET' && (url.pathname === '/' || url.pathname === '/index.html')) return send(200, 'text/html; charset=utf-8', PAGE);
      if (req.method === 'GET' && url.pathname === '/api/cards') {
        const s = loadState();
        return json({ cards: Object.keys(s.cards || {}).map(n => ({ name: n, chars: s.cards[n].chars, active: s.active === n })), active: s.active || null });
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
        const nm = url.searchParams.get('name') || '';
        const text = read(cardFile(nm));
        if (!text) return json({ ok: false, reason: '没有这张卡' });
        const s = loadState();
        s.active = nm; s.revision = (s.revision || 0) + 1; saveState(s);
        const ch = applyCard({ name: nm, text });
        status(s, 'applied', { name: nm, text }, ch);
        return json({ ok: true, name: nm, channels: ch });
      }
      if (req.method === 'POST' && url.pathname === '/api/clear') {
        purgeAll();
        const s = loadState(); s.active = null; saveState(s);
        status(s, 'cleared');
        return json({ ok: true });
      }
      if (req.method === 'POST' && url.pathname === '/api/upload') {
        let raw = '';
        req.on('data', d => { raw += d; if (raw.length > 32 * 1024 * 1024) req.destroy(); });
        req.on('end', () => {
          try {
            const body = JSON.parse(raw);
            const buf = Buffer.from(String(body.data || ''), 'base64');
            const cards = importBuffer(String(body.name || 'card.txt'), buf);
            if (!cards || !cards.length) return json({ ok: false, reason: '没有可导入的内容' });
            Promise.resolve(importCards(cards)).then(r => json({ ok: true, imported: r ? r.names : [] })).catch(e => json({ ok: false, reason: e.message }));
          } catch (e) { json({ ok: false, reason: e.message }); }
        });
        return;
      }
      send(404, 'text/plain; charset=utf-8', 'not found');
    } catch (e) { send(500, 'text/plain; charset=utf-8', 'error: ' + e.message); }
  });
  server.on('error', e => log('ui server error', e.message));
  server.listen(UI_PORT, '127.0.0.1', () => log('UI http://127.0.0.1:' + UI_PORT));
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
  installRoleCardPrompt(ctx);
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
      owner.commands.register({
        definitionId: 'dshcard',
        name: 'card',
        description: '角色卡：list / use <名字> / import <路径> / off / verify',
        handler: async (invocation) => {
          try { return { kind: 'success', text: await handleCommand(invocation && invocation.rawInput) }; }
          catch (e) { return { kind: 'error', text: '角色卡出错：' + (e && e.message) }; }
        }
      });
      log('command /card registered');
    });
  } catch (e) { log('command register failed', e && e.message); }
  try { startUi(); } catch (e) { log('ui start failed', e && e.message); }
  if (ctx && ctx.effect) { try { ctx.effect(() => () => { if (timer) clearInterval(timer); }); } catch {} }
}

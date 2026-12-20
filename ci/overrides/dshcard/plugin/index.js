// dshcard — 角色卡插件（引擎内运行，不需要 APK、不需要 root）
// 定位：角色卡是唯一权威。
// 主通道：llm/stream 线级注入 —— 角色卡直接拼进发往模型接口的 system，官方直连与任何中转站
//         走的是同一个 GenerateOptions，因此两边吃到同一份系统提示（不依赖某个 provider 适配器）。
// 辅通道：systemPrompt section（每个会话提交一次）、伙伴人设文件、bridge 补丁；老通道保留兼容。
// 之后每轮 tick 校验，被人改掉就自动改回来。清卡时各路一起还原到「第一张卡应用之前」的原样。
//
// 投放：把 TXT / MD / JSON / XML / ZIP 丢进 /sdcard/Download/角色卡/ ，2 秒内自动导入并生效
// 清除：放一个空的 _clear 文件
// 命令：/card list | use <名字> | import <路径> | off | verify | status | wire [on|off]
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
  return { ok, agents, persona, preset, js, wire: wireStatus() };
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
function parseXmlCard(raw, fallbackName) {
  const doc = xmlParse(raw);
  const nodes = [];
  xmlWalk(doc, (n) => nodes.push(n));
  if (!nodes.length) throw new Error('XML 没有可用标签');
  const known = new Map();
  const greetings = [];
  let attrName = '';
  const rootEl = (doc.children || []).find(c => c.tag !== '#text');
  if (rootEl && rootEl.attrs) attrName = String(rootEl.attrs.name || rootEl.attrs.char_name || rootEl.attrs.title || '').trim();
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
  const nm = String(known.get('name') || attrName || String(fallbackName || '').trim() || '未命名').trim().slice(0, 60);
  if (known.size === 0) {
    let blocks = xmlLooseBlocks(doc);
    if (blocks.length === 1 && blocks[0].hasChildEl) {
      const only = (doc.children || []).find(c => c.tag !== '#text');
      if (only) blocks = xmlLooseBlocks(only);
    }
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
  if (ext === '.xml') return parseXmlCard(text, base);
  if (['.txt', '.md', '.markdown'].includes(ext)) { if (!text.trim()) throw new Error('内容为空'); return [{ name: base, text: text.trim() }]; }
  throw new Error('不支持的类型：' + ext);
}
function importFile(file) {
  const base = path.basename(file);
  const ext = path.extname(base).toLowerCase();
  const raw = fs.readFileSync(file);
  const text = raw.toString('utf8').replace(/^\uFEFF/, '');
  if (ext === '.json') return parseJsonCard(text);
  if (ext === '.xml') return parseXmlCard(text, path.basename(base, ext));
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
      if (!['.txt', '.md', '.markdown', '.json', '.xml'].includes(ext)) continue;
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
let uiServer = null;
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
function wireSystemText(options) {
  const parts = [];
  if (typeof options.system === 'string') parts.push(options.system);
  const msgs = Array.isArray(options.messages) ? options.messages : [];
  for (const m of msgs) if (m && m.role === 'system') parts.push(wireBlocks(m.content));
  return parts.join('\n');
}
function wireLog(entry) {
  try {
    fs.mkdirSync(ROOT, { recursive: true });
    try { if (fs.statSync(WIRE_LOG).size > WIRE_LOG_MAX) fs.rmSync(WIRE_LOG, { force: true }); } catch {}
    fs.appendFileSync(WIRE_LOG, JSON.stringify(entry) + '\n');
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
  const card = activeCardText();
  if (!card) return { verdict: 'empty', provider, model };
  const state = loadState();
  const panel = wirePanel(state.active, card);
  const head = wireHead(card);
  const current = wireSystemText(options);
  const present = current.includes(WIRE_BEGIN) || (head.length > 40 && current.includes(head));
  return { verdict: present ? 'present' : 'missing', card, panel, provider, model };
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
      if (!['.txt', '.md', '.markdown', '.json', '.xml', '.zip'].includes(ext)) continue;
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
  if (verb === 'wire') {
    if (arg === 'on' || arg === 'off') return '线级 system 注入已' + (setWire(arg === 'on') ? '开启' : '关闭') + '（下一条请求起生效）';
    const s = wireStatus();
    return '线级 system 注入：' + (s.enabled ? '开' : '关')
      + '（llm/stream 瀑布 → options.system，官方直连 / 中转站同一路）\n'
      + '已注入 ' + s.stats.injected + ' · 已在位 ' + s.stats.present + ' · 放过 ' + s.stats.skipped
      + ' · 空卡 ' + s.stats.empty + ' · 关闭 ' + s.stats.off + ' · 失败 ' + s.stats.fail
      + (s.last ? '\n最近请求：' + String(s.last.provider || '-') + '/' + String(s.last.model || '-') + ' → ' + s.last.action : '');
  }
  return '用法：/card list | use <名字> | import <路径> | off | verify | status | wire [on|off]';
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
<div class="sub">插件直连 · 角色卡即权威 · 线级 system 注入（官方/中转同一路） · 四通道校验</div>
<div class="card">
  <div class="row">
    <button onclick="pick.click()">导入 TXT / MD / JSON / XML / ZIP</button>
    <button class="ghost" onclick="load()">刷新</button>
    <button class="ghost" onclick="verify()">校验</button>
    <button class="ghost" onclick="wireInfo()">线级注入</button>
    <button class="danger" onclick="clearAll()">清除角色</button>
  </div>
  <input id="pick" type="file" multiple accept=".txt,.md,.markdown,.json,.xml,.zip">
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
async function wireInfo(){ const r=await fetch('/api/wire',{cache:'no-store'}); const j=await r.json();
  log('线级 system 注入：'+(j.enabled?'开':'关')+' · 已注入 '+j.stats.injected+' · 已在位 '+j.stats.present+' · 放过 '+j.stats.skipped+(j.last?('\n最近：'+j.last.provider+'/'+j.last.model+' → '+j.last.action):'')); }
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
      if (req.method === 'GET' && url.pathname === '/api/wire') {
        const s = wireStatus();
        if (url.searchParams.get('set') === 'on' || url.searchParams.get('set') === 'off') setWire(url.searchParams.get('set') === 'on');
        return json({ ...wireStatus(), lines: (read(WIRE_LOG) || '').trim().split('\n').slice(-12).filter(Boolean).map(l => { try { return JSON.parse(l); } catch { return l; } }) });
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
          description: '角色卡：list / use <名字> / import <路径> / off / verify / wire',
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

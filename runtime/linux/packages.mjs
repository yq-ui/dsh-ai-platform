/**
 * 客体软件包操作：只构造 apt 命令与解析输出，不直接执行。
 * 包名严格校验，杜绝命令注入。
 */
export const PKG_NAME = /^[a-z0-9][a-z0-9+.-]{0,63}$/i;

export const AptAction = Object.freeze({
  UPDATE: 'update',
  SEARCH: 'search',
  INSTALL: 'install',
  REMOVE: 'remove',
  UPGRADE: 'upgrade',
  LIST: 'list',
});

const BASE = 'DEBIAN_FRONTEND=noninteractive apt-get';

export function aptCommand({ action, packages = [], term } = {}) {
  if (!Object.values(AptAction).includes(action)) return { ok: false, reason: 'unknown_action' };
  if (action === AptAction.UPDATE) return { ok: true, command: `${BASE} update` };
  if (action === AptAction.UPGRADE) return { ok: true, command: `${BASE} upgrade -y` };
  if (action === AptAction.LIST) return { ok: true, command: 'dpkg-query -W -f="${Package}\\t${Version}\\n"' };
  if (action === AptAction.SEARCH) {
    const termText = typeof term === 'string' ? term.trim() : '';
    if (!/^[a-z0-9+.-]{1,64}$/i.test(termText)) return { ok: false, reason: 'invalid_term' };
    return { ok: true, command: `apt-cache search --names-only ${termText}` };
  }
  if (!Array.isArray(packages) || packages.length === 0 || packages.length > 50) {
    return { ok: false, reason: 'packages_invalid' };
  }
  for (const pkg of packages) {
    if (typeof pkg !== 'string' || !PKG_NAME.test(pkg)) return { ok: false, reason: `invalid_package:${pkg}` };
  }
  const flag = action === AptAction.INSTALL ? 'install -y --no-install-recommends' : 'remove -y';
  return { ok: true, command: `${BASE} ${flag} ${packages.join(' ')}` };
}

/** 解析 .desktop 文件：只取标题/Exec/Icon/Categories，忽略本地化与非关键键。 */
export function parseDesktopEntry(text) {
  if (typeof text !== 'string') return null;
  let inEntry = false;
  const out = { name: '', exec: '', icon: '', categories: [], terminal: false, type: 'Application' };
  for (const raw of text.split('\n')) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    if (line.startsWith('[')) { inEntry = line === '[Desktop Entry]'; continue; }
    if (!inEntry) continue;
    const idx = line.indexOf('=');
    if (idx <= 0) continue;
    const key = line.slice(0, idx).trim();
    const value = line.slice(idx + 1).trim();
    if (key === 'Name') out.name = value;
    else if (key === 'Exec') out.exec = value;
    else if (key === 'Icon') out.icon = value;
    else if (key === 'Categories') out.categories = value.split(';').filter(Boolean);
    else if (key === 'Terminal') out.terminal = value.toLowerCase() === 'true';
    else if (key === 'Type') out.type = value;
  }
  if (!out.name || !out.exec || out.type !== 'Application') return null;
  return out;
}

export function parseAptSearch(text) {
  if (typeof text !== 'string') return [];
  return text.split('\n').filter(Boolean).map((line) => {
    const [name, ...rest] = line.split(' - ');
    return { name: (name || '').trim(), description: rest.join(' - ').trim() };
  }).filter((p) => p.name);
}

/**
 * Linux 会话：参数构造与会话状态机。
 * 只负责「怎么启动」与「现在什么状态」，进程创建由 Kotlin 执行器完成。
 */
import { checkHostBind } from './runtime-policy.mjs';

export const SessionState = Object.freeze({
  STARTING: 'starting',
  RUNNING: 'running',
  STOPPED: 'stopped',
  FAILED: 'failed',
});

export function prootArgv({ prootBin, rootfs, binds = [], cwd = '/root', argv, appPrivateRoot }) {
  if (typeof prootBin !== 'string' || !prootBin.startsWith('/')) {
    throw new TypeError('prootArgv: prootBin must be an absolute path');
  }
  if (typeof rootfs !== 'string' || !rootfs.startsWith('/')) {
    throw new TypeError('prootArgv: rootfs must be an absolute path');
  }
  if (!Array.isArray(argv) || argv.length === 0 || argv.some((a) => typeof a !== 'string')) {
    throw new TypeError('prootArgv: argv must be a nonempty string array');
  }
  const args = [prootBin, '--kill-on-exit', '--link2symlink', '--sysvipc', '-L', '-0',
    `--rootfs=${rootfs}`, `--cwd=${cwd}`];
  for (const bind of binds) {
    const verdict = checkHostBind(bind.host, appPrivateRoot);
    if (!verdict.allowed) {
      throw new Error(`prootArgv: bind refused (${verdict.reason}): ${bind.host}`);
    }
    args.push('-b', `${bind.host}:${bind.guest}`);
  }
  args.push(...argv);
  return args;
}

export function chrootArgv({ rootfs, argv, unshare = true }) {
  if (typeof rootfs !== 'string' || !rootfs.startsWith('/')) {
    throw new TypeError('chrootArgv: rootfs must be an absolute path');
  }
  if (!Array.isArray(argv) || argv.length === 0 || argv.some((a) => typeof a !== 'string')) {
    throw new TypeError('chrootArgv: argv must be a nonempty string array');
  }
  return unshare ? ['unshare', '-m', 'chroot', rootfs, ...argv] : ['chroot', rootfs, ...argv];
}

/** 内存态会话表：id 唯一，状态只能按 starting→running/failed、running→stopped 迁移。 */
export function createSessionStore() {
  const sessions = new Map();
  function create(id) {
    if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{4,64}$/.test(id)) {
      return { ok: false, reason: 'invalid_id' };
    }
    if (sessions.has(id)) return { ok: false, reason: 'duplicate_id' };
    sessions.set(id, { id, state: SessionState.STARTING, startedAt: null, endedAt: null });
    return { ok: true, session: sessions.get(id) };
  }
  function transition(id, next) {
    const s = sessions.get(id);
    if (!s) return { ok: false, reason: 'unknown_session' };
    const allowed = {
      [SessionState.STARTING]: [SessionState.RUNNING, SessionState.FAILED, SessionState.STOPPED],
      [SessionState.RUNNING]: [SessionState.STOPPED, SessionState.FAILED],
      [SessionState.FAILED]: [],
      [SessionState.STOPPED]: [],
    }[s.state] || [];
    if (!allowed.includes(next)) return { ok: false, reason: 'invalid_transition' };
    s.state = next;
    if (next === SessionState.RUNNING) s.startedAt = Date.now();
    else s.endedAt = Date.now();
    return { ok: true, session: s };
  }
  return { create, transition, get: (id) => sessions.get(id) ?? null, all: () => [...sessions.values()] };
}

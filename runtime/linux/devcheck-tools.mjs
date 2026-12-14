import { registerLinuxTools } from './tools.mjs';
import { createExecutor } from './executor.mjs';

const registered = [];
const ctx = { tools: { register(d) { registered.push(d); return () => {}; } } };

// 客体内部：直接跑 /usr/bin/env 作为启动器
const executor = createExecutor({ launcher: ['/usr/bin/env'], rootfs: '/' });
registerLinuxTools(ctx, {
  executor,
  read: async ({ path }) => ({ ok: true, code: 'ok', data: path }),
  write: async ({ path }) => ({ ok: true, code: 'ok', data: path }),
  list: async () => ({ ok: true, code: 'ok', entries: [] }),
});

const call = (n) => registered.find((d) => d.name === n);

const results = [];
const check = (name, cond, detail = '') => results.push({ name, pass: !!cond, detail });

check('registered-7', registered.length === 7);
check('desc-present', registered.every((d) => typeof d.description === 'string' && d.parameters.type === 'object'));

const e1 = await call('linux.exec').execute({ command: 'printf tool-ok' });
check('exec-stdout', e1.ok && e1.stdout === 'tool-ok', e1.stdout);

const e2 = await call('linux.exec').execute({ command: 'uname -m' });
check('exec-arch', e2.ok && e2.stdout.trim() === 'aarch64', e2.stdout.trim());

const e3 = await call('linux.exec').execute({});
check('exec-invalid-args', e3.ok === false && e3.code === 'invalid_args');

const e4 = await call('linux.read').execute({ path: '/../../etc/shadow' });
check('read-escape-rejected', e4.ok === false && e4.code === 'path_escapes_root', e4.code);

const e5 = await call('linux.exec').execute({ command: 'exit 4' });
check('exec-exitcode', e5.ok === false && e5.exitCode === 4, String(e5.exitCode));

const failed = results.filter((r) => !r.pass);
import { writeFileSync } from 'node:fs';
writeFileSync('/root/linuxmod/out.json', JSON.stringify({ total: results.length, passed: results.length - failed.length, failed }, null, 2));
process.exit(failed.length ? 1 : 0);

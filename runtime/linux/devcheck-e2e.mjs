import { createExecutor } from './executor.mjs';

const ROOTFS = process.env.ROOTFS;
const ex = createExecutor({ launcher: ['/system/bin/chroot', ROOTFS], rootfs: ROOTFS });

const a = await ex.run({ command: 'uname -m' });
const b = await ex.run({ command: '. /etc/os-release; printf "%s %s" "$ID" "$VERSION_ID"' });
const c = await ex.run({ command: 'exit 9' });
const d = await ex.run({ command: 'ls /', cwd: '/root' });

const report = {
  arch: { ok: a.ok, out: a.stdout.trim() },
  release: { ok: b.ok, out: b.stdout.trim() },
  nonZero: { ok: c.ok, exitCode: c.exitCode },
  lsRoot: { ok: d.ok, firstLine: (d.stdout.split('\n')[0] ?? '').trim() },
};
console.log(JSON.stringify(report, null, 2));
const pass = a.ok && a.stdout.trim() === 'aarch64' && b.ok && b.stdout.includes('ubuntu 24.04') && c.ok === false && c.exitCode === 9 && d.ok;
process.exit(pass ? 0 : 1);

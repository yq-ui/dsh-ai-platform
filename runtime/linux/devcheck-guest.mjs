import { createExecutor } from './executor.mjs';
const ex = createExecutor({ launcher: ['/usr/bin/env'], rootfs: '/' });
const a = await ex.run({ command: 'uname -m' });
const b = await ex.run({ command: '. /etc/os-release; printf "%s %s" "$ID" "$VERSION_ID"' });
const c = await ex.run({ command: 'exit 9' });
const out = {
  arch: a.stdout.trim(), archOk: a.ok,
  release: b.stdout.trim(), releaseOk: b.ok,
  exitCode: c.exitCode, nonZeroOk: c.ok === false,
};
console.log(JSON.stringify(out));
process.exit(out.archOk && out.arch === 'aarch64' && out.release.includes('ubuntu') && out.nonZeroOk && out.exitCode === 9 ? 0 : 1);

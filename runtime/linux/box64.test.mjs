import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isX8664Elf, box64Argv, suggestLaunch } from './box64.mjs';

function elf(machine, cls = 2) {
  const b = new Uint8Array(64);
  b.set([0x7f, 0x45, 0x4c, 0x46], 0);
  b[4] = cls; b[5] = 1;
  b[18] = machine & 0xff; b[19] = (machine >> 8) & 0xff;
  return b;
}

test('识别 x86_64 ELF', () => {
  assert.equal(isX8664Elf(elf(62)), true);
  assert.equal(isX8664Elf(elf(183)), false);
  assert.equal(isX8664Elf(elf(62, 1)), false);
});

test('截断或非 ELF 返回 false', () => {
  assert.equal(isX8664Elf(new Uint8Array(10)), false);
  assert.equal(isX8664Elf(new Uint8Array(64)), false);
});

test('box64Argv 构造与校验', () => {
  assert.deepEqual(box64Argv({ target: '/opt/app/bin', args: ['--version'] }),
    ['/usr/local/bin/box64', '/opt/app/bin', '--version']);
  assert.throws(() => box64Argv({ target: 'app' }));
  assert.throws(() => box64Argv({ target: '/opt/app', args: [1] }));
});

test('suggestLaunch 按架构给建议', () => {
  assert.equal(suggestLaunch(elf(62), { box64Available: true }).kind, 'box64');
  assert.equal(suggestLaunch(elf(62), { box64Available: false }).kind, 'unsupported');
  assert.equal(suggestLaunch(elf(183)).kind, 'native');
  assert.match(suggestLaunch(elf(3)).reason, /elf_machine_3/);
});

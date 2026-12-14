import { test } from 'node:test';
import assert from 'node:assert/strict';
import { prootArgv, chrootArgv, createSessionStore, SessionState } from './session.mjs';

const PRIV = '/data/user/0/app';
const ROOTFS = `${PRIV}/files/linux/debian13/rootfs`;

test('prootArgv 生成既有 PRoot 风格参数', () => {
  const args = prootArgv({
    prootBin: '/lib/libproot.so', rootfs: ROOTFS, appPrivateRoot: PRIV,
    argv: ['/usr/bin/env', '-i', 'PATH=/usr/bin:/bin', '/bin/bash'],
  });
  assert.equal(args[0], '/lib/libproot.so');
  assert.ok(args.includes('--kill-on-exit'));
  assert.ok(args.includes(`--rootfs=${ROOTFS}`));
  assert.equal(args.at(-1), '/bin/bash');
});

test('prootArgv 拒绝越界 bind', () => {
  assert.throws(() => prootArgv({
    prootBin: '/lib/libproot.so', rootfs: ROOTFS, appPrivateRoot: PRIV,
    binds: [{ host: '/system', guest: '/mnt/system' }], argv: ['/bin/sh'],
  }), /bind refused/);
});

test('prootArgv 拒绝非绝对路径与空 argv', () => {
  assert.throws(() => prootArgv({ prootBin: 'libproot.so', rootfs: ROOTFS, argv: ['/bin/sh'] }));
  assert.throws(() => prootArgv({ prootBin: '/lib/libproot.so', rootfs: ROOTFS, argv: [] }));
});

test('chrootArgv 默认带 mount namespace', () => {
  assert.deepEqual(chrootArgv({ rootfs: ROOTFS, argv: ['/bin/sh'] }), ['unshare', '-m', 'chroot', ROOTFS, '/bin/sh']);
  assert.deepEqual(chrootArgv({ rootfs: ROOTFS, argv: ['/bin/sh'], unshare: false }), ['chroot', ROOTFS, '/bin/sh']);
});

test('会话状态机只允许合法迁移', () => {
  const store = createSessionStore();
  assert.equal(store.create('s_abc1').ok, true);
  assert.equal(store.create('s_abc1').ok, false);
  assert.equal(store.transition('s_abc1', SessionState.RUNNING).ok, true);
  assert.equal(store.transition('s_abc1', SessionState.STOPPED).ok, true);
  assert.equal(store.transition('s_abc1', SessionState.RUNNING).ok, false);
  assert.equal(store.transition('nope', SessionState.STOPPED).reason, 'unknown_session');
});

test('非法会话 id 被拒绝', () => {
  const store = createSessionStore();
  assert.equal(store.create('a b').reason, 'invalid_id');
  assert.equal(store.create('x').reason, 'invalid_id');
});

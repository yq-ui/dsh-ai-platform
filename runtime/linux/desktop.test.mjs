import { test } from 'node:test';
import assert from 'node:assert/strict';
import { desktopEnvironment, desktopStartCommand, chooseRenderer } from './desktop.mjs';

test('图形环境变量统一提供', () => {
  const env = desktopEnvironment({ rootfs: '/data/user/0/app/files/linux/debian13/rootfs' });
  assert.equal(env.DISPLAY, ':0');
  assert.equal(env.XDG_RUNTIME_DIR, '/run/user/0');
  assert.match(env.DBUS_SESSION_BUS_ADDRESS, /run\/user\/0\/bus/);
  assert.equal(env.XKB_DEFAULT_LAYOUT, 'us');
});

test('非法 display 与 rootfs 被拒绝', () => {
  assert.throws(() => desktopEnvironment({ rootfs: 'rel' }));
  assert.throws(() => desktopEnvironment({ rootfs: '/x', display: '0' }));
  assert.throws(() => desktopStartCommand({ display: 'bad' }));
});

test('启动命令设置 DISPLAY 并启动 XFCE', () => {
  const cmd = desktopStartCommand({ display: ':1' });
  assert.match(cmd, /DISPLAY=:1/);
  assert.match(cmd, /startxfce4/);
});

test('GPU 识别与软件渲染回退', () => {
  assert.equal(chooseRenderer('Adreno (TM) 750').renderer, 'adreno');
  assert.equal(chooseRenderer('Mali-G715').renderer, 'mali');
  assert.equal(chooseRenderer('PowerVR Rogue').renderer, 'powervr');
  const fallback = chooseRenderer('unknown-gpu');
  assert.equal(fallback.renderer, 'software');
  assert.equal(fallback.env.LIBGL_ALWAYS_SOFTWARE, '1');
});

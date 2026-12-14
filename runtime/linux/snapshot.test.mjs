import { test } from 'node:test';
import assert from 'node:assert/strict';
import { snapshotPaths, describeSnapshot } from './snapshot.mjs';

test('快照路径在应用私有目录内', () => {
  const p = snapshotPaths('/data/user/0/app', 'work-1');
  assert.equal(p.dir, '/data/user/0/app/files/linux/snapshots/work-1');
  assert.equal(p.manifest, '/data/user/0/app/files/linux/snapshots/work-1/manifest.json');
});

test('非法快照名被拒绝', () => {
  assert.throws(() => snapshotPaths('/data/user/0/app', '../escape'));
  assert.throws(() => snapshotPaths('/data/user/0/app', 'a/b'));
  assert.throws(() => snapshotPaths('/data/user/0/app', ''));
  assert.throws(() => snapshotPaths('rel', 'ok'));
});

test('描述字段齐全', () => {
  const d = describeSnapshot({ name: 's1', createdAt: 1, bytes: 10, rootfsVersion: 'r16' });
  assert.deepEqual(d, { schema: 1, name: 's1', createdAt: 1, bytes: 10, rootfsVersion: 'r16' });
});

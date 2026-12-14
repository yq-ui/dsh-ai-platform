import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkManifest, installPaths, planInstall, REQUIRED_OS, LOADER_PATH } from './rootfs.mjs';

const good = {
  schema: 1, distribution: 'debian', version: '13', abi: 'arm64-v8a',
  sha256: 'a'.repeat(64), bytes: 1000, requiredFiles: ['etc/os-release'],
};

test('合法清单通过', () => {
  assert.deepEqual(checkManifest(good), { ok: true, problems: [] });
  assert.equal(REQUIRED_OS.distribution, 'debian');
  assert.equal(LOADER_PATH, 'usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1');
});

test('清单缺字段与非法值逐项报出', () => {
  const r = checkManifest({ schema: 2, distribution: 'ubuntu', version: '24.04', abi: 'x86_64', sha256: 'xyz', bytes: 0, requiredFiles: [] });
  assert.equal(r.ok, false);
  assert.ok(r.problems.includes('schema_unsupported'));
  assert.ok(r.problems.includes('sha256_invalid'));
  assert.ok(r.problems.includes('bytes_invalid'));
  assert.ok(r.problems.includes('distribution_invalid'));
  assert.ok(r.problems.includes('version_invalid'));
  assert.ok(r.problems.includes('abi_invalid'));
  assert.ok(r.problems.includes('required_files_missing'));
});

test('非对象清单直接拒绝', () => {
  assert.equal(checkManifest(null).ok, false);
});

test('installPaths 生成私有目录内路径', () => {
  const p = installPaths('/data/user/0/app', 'abc123');
  assert.equal(p.staging, '/data/user/0/app/files/linux/debian13.staging.abc123');
  assert.equal(p.rootfs, '/data/user/0/app/files/linux/debian13/rootfs');
  assert.equal(p.existingUbuntu, '/data/user/0/app/files/runtime/rootfs');
});

test('installPaths 拒绝相对路径与非法 nonce', () => {
  assert.throws(() => installPaths('relative', 'abc123'));
  assert.throws(() => installPaths('/data/user/0/app', 'a b'));
  assert.throws(() => installPaths('/data/user/0/app', 'x'));
});

test('planInstall 接受合规归档', () => {
  const r = planInstall({
    manifest: good, archiveSha256: 'a'.repeat(64),
    availableBytes: 9e9, requiredBytes: 4e9,
  });
  assert.equal(r.accepted, true);
  assert.equal(r.staging.keepExisting, true);
});

test('planInstall 拒绝摘要不匹配与越界路径', () => {
  const bad = planInstall({
    manifest: good, archiveSha256: 'b'.repeat(64),
    unsafePaths: ['../evil'], availableBytes: 9e9, requiredBytes: 4e9,
  });
  assert.equal(bad.accepted, false);
  assert.ok(bad.reasons.includes('sha256_mismatch'));
  assert.ok(bad.reasons.includes('unsafe_archive_paths'));
});

/**
 * RootFS 快照：名称校验与路径计算。实际复制由 Android 侧完成。
 */
const NAME = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$/;

export function snapshotPaths(appPrivateRoot, name) {
  if (typeof appPrivateRoot !== 'string' || !appPrivateRoot.startsWith('/') ||
      appPrivateRoot.replace(/\/+$/, '') === '') {
    throw new TypeError('snapshotPaths: appPrivateRoot must be absolute');
  }
  if (typeof name !== 'string' || !NAME.test(name)) {
    throw new TypeError('snapshotPaths: invalid snapshot name');
  }
  const root = appPrivateRoot.replace(/\/+$/, '');
  return {
    name,
    dir: `${root}/files/linux/snapshots/${name}`,
    manifest: `${root}/files/linux/snapshots/${name}/manifest.json`,
    rootfs: `${root}/files/linux/snapshots/${name}/rootfs`,
  };
}

export function describeSnapshot({ name, createdAt, bytes, rootfsVersion }) {
  return { schema: 1, name, createdAt, bytes, rootfsVersion };
}

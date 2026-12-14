/**
 * RootFS 清单与安装计划：把「要不要装、装到哪、怎么切」算清楚。
 * 纯函数；文件读写留给 Kotlin 安装器。
 */
import { validateInstall } from './runtime-policy.mjs';

export const REQUIRED_OS = Object.freeze({ distribution: 'debian', version: '13' });
export const LOADER_PATH = 'usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1';

/** 校验安装清单本身是否可用：字段齐全、哈希是 64 位十六进制、必需文件非空。 */
export function checkManifest(manifest) {
  const problems = [];
  if (!manifest || typeof manifest !== 'object') {
    return { ok: false, problems: ['manifest_missing'] };
  }
  if (manifest.schema !== 1) problems.push('schema_unsupported');
  if (typeof manifest.sha256 !== 'string' || !/^[0-9a-f]{64}$/i.test(manifest.sha256)) {
    problems.push('sha256_invalid');
  }
  if (!Number.isInteger(manifest.bytes) || manifest.bytes <= 0) problems.push('bytes_invalid');
  if (manifest.distribution !== REQUIRED_OS.distribution) problems.push('distribution_invalid');
  if (manifest.version !== REQUIRED_OS.version) problems.push('version_invalid');
  if (manifest.abi !== 'arm64-v8a') problems.push('abi_invalid');
  if (!Array.isArray(manifest.requiredFiles) || manifest.requiredFiles.length === 0) {
    problems.push('required_files_missing');
  }
  return { ok: problems.length === 0, problems };
}

/**
 * 计算安装目标路径。staging 与正式目录都在应用私有根内，且包含一次性的 nonce，
 * 避免两次安装互相踩到。
 */
export function installPaths(appPrivateRoot, nonce) {
  if (typeof appPrivateRoot !== 'string' || !appPrivateRoot.startsWith('/') ||
      appPrivateRoot.replace(/\/+$/, '') === '') {
    throw new TypeError('installPaths: appPrivateRoot must be an absolute directory');
  }
  if (typeof nonce !== 'string' || !/^[A-Za-z0-9_-]{4,64}$/.test(nonce)) {
    throw new TypeError('installPaths: nonce must be 4-64 word characters');
  }
  const root = appPrivateRoot.replace(/\/+$/, '');
  return {
    staging: `${root}/files/linux/debian13.staging.${nonce}`,
    target: `${root}/files/linux/debian13`,
    rootfs: `${root}/files/linux/debian13/rootfs`,
    existingUbuntu: `${root}/files/runtime/rootfs`,
  };
}

/** 把 RootFS 静态检查结果转成安装器判定。 */
export function planInstall({ manifest, archiveSha256, unsafePaths = [], duplicatePaths = [], availableBytes, requiredBytes }) {
  const m = checkManifest(manifest);
  if (!m.ok) return { accepted: false, reasons: m.problems };
  return validateInstall({
    archiveSha256,
    expectedSha256: manifest.sha256,
    abi: manifest.abi,
    releaseId: manifest.distribution,
    versionId: manifest.version,
    unsafePaths,
    duplicatePaths,
    availableBytes,
    requiredBytes,
  });
}

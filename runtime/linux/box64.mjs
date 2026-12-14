/**
 * Box64 兼容层：ELF 架构识别与启动参数构造。
 * Box64 不是虚拟机；这里只负责判断目标与拼 argv。
 */
const ELF_MAGIC = [0x7f, 0x45, 0x4c, 0x46];
const EM_X86_64 = 62;

export function isX8664Elf(bytes) {
  if (!bytes || bytes.length < 20) return false;
  for (let i = 0; i < 4; i++) if (bytes[i] !== ELF_MAGIC[i]) return false;
  if (bytes[4] !== 2 || bytes[5] !== 1) return false; // 64-bit little-endian
  const machine = bytes[18] | (bytes[19] << 8);
  return machine === EM_X86_64;
}

export function box64Argv({ box64Bin = '/usr/local/bin/box64', target, args = [] } = {}) {
  if (typeof box64Bin !== 'string' || !box64Bin.startsWith('/')) {
    throw new TypeError('box64Argv: box64Bin must be absolute');
  }
  if (typeof target !== 'string' || !target.startsWith('/')) {
    throw new TypeError('box64Argv: target must be absolute');
  }
  if (!Array.isArray(args) || args.some((a) => typeof a !== 'string')) {
    throw new TypeError('box64Argv: args must be strings');
  }
  return [box64Bin, target, ...args];
}

/** 根据 ELF 机器类型给出建议：x86_64 走 box64，aarch64 原生。 */
export function suggestLaunch(header, { box64Available = false } = {}) {
  if (!header || header.length < 20) return { kind: 'unknown', reason: 'short_header' };
  if (isX8664Elf(header)) {
    return box64Available ? { kind: 'box64' } : { kind: 'unsupported', reason: 'x86_64_without_box64' };
  }
  const machine = header[18] | (header[19] << 8);
  if (machine === 183) return { kind: 'native' };
  return { kind: 'unsupported', reason: `elf_machine_${machine}` };
}

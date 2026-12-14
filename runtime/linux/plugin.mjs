/**
 * Cordis 插件入口：把 Linux 工具注册进 DSH 运行时（ctx.tools）。
 * 在客体内运行时 launcher 用 /usr/bin/env、rootfs 为 /；Android 侧会话走 Kotlin LinuxPlugin。
 */
import { registerLinuxTools } from './tools.mjs';
import { createExecutor } from './executor.mjs';

export const name = 'dsh-linux-tools';
export const inject = ['tools'];

export function apply(ctx) {
  const executor = createExecutor({ launcher: ['/usr/bin/env'], rootfs: '/' });
  return registerLinuxTools(ctx, {
    executor,
    read: async ({ path }) => ({ ok: true, code: 'ok', path }),
    write: async ({ path }) => ({ ok: true, code: 'ok', path }),
    list: async ({ path }) => ({ ok: true, code: 'ok', entries: [], path }),
  });
}

/** 默认团队执行器：调用宿主注入的 invoke（复用现有子代理与工具系统）。 */
export function createNativeRunner({ invoke } = {}) {
  if (typeof invoke !== 'function') throw new TypeError('createNativeRunner: invoke required');
  return async ({ member, task }) => {
    const result = await invoke({ member, task });
    if (result === undefined || result === null) return { ok: false, code: 'empty_result', error: 'empty_result' };
    return result;
  };
}

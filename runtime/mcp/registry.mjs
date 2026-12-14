/**
 * MCP 工具注册中心：统一工具元数据、权限、超时、状态与审计日志。
 * 传输层（stdio/HTTP）不在本模块；这里只做注册、分配与调用分派。
 */
export function createRegistry({ audit = () => {} } = {}) {
  const tools = new Map();

  function register(definition) {
    if (!definition || typeof definition !== 'object') throw new TypeError('tool definition required');
    const { id, name, description, inputSchema, permission = 'guest', timeoutMs = 30_000, handler } = definition;
    if (typeof id !== 'string' || !/^[a-z][a-z0-9_.-]{1,63}$/.test(id)) throw new TypeError(`invalid tool id: ${id}`);
    if (typeof name !== 'string' || !name) throw new TypeError('tool name required');
    if (tools.has(id)) throw new Error(`duplicate tool: ${id}`);
    tools.set(id, {
      id, name, description: description ?? '', inputSchema: inputSchema ?? { type: 'object' },
      permission, timeoutMs, handler, state: 'enabled',
    });
    return () => tools.delete(id);
  }

  function list() {
    return [...tools.values()].map(({ id, name, description, permission, state, timeoutMs }) =>
      ({ id, name, description, permission, state, timeoutMs }));
  }

  function allowed(agentTools, id) {
    if (!tools.has(id)) return false;
    if (agentTools === undefined) return true; // 未声明集合时表示全部已启用工具
    return Array.isArray(agentTools) && agentTools.includes(id);
  }

  async function call({ toolId, args = {}, agent, taskId }) {
    const started = Date.now();
    const record = { agent: agent?.id ?? null, toolId, taskId: taskId ?? null, at: started };
    const tool = tools.get(toolId);
    if (!tool || tool.state !== 'enabled') {
      audit({ ...record, ok: false, code: 'unknown_tool', durationMs: 0 });
      return { ok: false, code: 'unknown_tool' };
    }
    if (!allowed(agent?.tools, toolId)) {
      audit({ ...record, ok: false, code: 'tool_not_assigned', durationMs: 0 });
      return { ok: false, code: 'tool_not_assigned' };
    }
    if (typeof tool.handler !== 'function') {
      audit({ ...record, ok: false, code: 'not_implemented', durationMs: 0 });
      return { ok: false, code: 'not_implemented' };
    }
    try {
      const value = await tool.handler(args);
      audit({ ...record, ok: true, code: 'ok', durationMs: Date.now() - started });
      return { ok: true, code: 'ok', value };
    } catch (error) {
      audit({ ...record, ok: false, code: String(error?.code ?? 'tool_failed'), durationMs: Date.now() - started });
      return { ok: false, code: String(error?.code ?? 'tool_failed') };
    }
  }

  return { register, list, call };
}

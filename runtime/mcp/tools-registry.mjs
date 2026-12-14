/**
 * 规划第十一章的首批工具注册：agent.* / team.* / model.* / skill.*。
 * 只定义元数据与分派，真正动作由注入的 deps 实现；权限与审计在 registry 层。
 */
export const TOOL_DEFINITIONS = Object.freeze([
  { id: 'agent.create', name: '创建 Agent', schema: { type: 'object', required: ['id', 'name'], properties: { id: { type: 'string' }, name: { type: 'string' } } } },
  { id: 'agent.delete', name: '删除 Agent', schema: { type: 'object', required: ['id'], properties: { id: { type: 'string' } } } },
  { id: 'agent.assign', name: '分配 Agent 任务', schema: { type: 'object', required: ['id', 'task'], properties: { id: { type: 'string' }, task: { type: 'string' } } } },
  { id: 'agent.delegate', name: '委派 Agent', schema: { type: 'object', required: ['from', 'to', 'task'], properties: { from: { type: 'string' }, to: { type: 'string' }, task: { type: 'string' } } } },
  { id: 'agent.message', name: 'Agent 消息', schema: { type: 'object', required: ['to', 'text'], properties: { to: { type: 'string' }, text: { type: 'string' } } } },
  { id: 'agent.pause', name: '暂停 Agent', schema: { type: 'object', required: ['id'], properties: { id: { type: 'string' } } } },
  { id: 'agent.resume', name: '恢复 Agent', schema: { type: 'object', required: ['id'], properties: { id: { type: 'string' } } } },
  { id: 'agent.stop', name: '停止 Agent', schema: { type: 'object', required: ['id'], properties: { id: { type: 'string' } } } },
  { id: 'team.create', name: '创建团队', schema: { type: 'object', required: ['name'], properties: { name: { type: 'string' } } } },
  { id: 'team.add_member', name: '添加成员', schema: { type: 'object', required: ['team', 'member'], properties: { team: { type: 'string' }, member: { type: 'string' } } } },
  { id: 'team.remove_member', name: '移除成员', schema: { type: 'object', required: ['team', 'member'], properties: { team: { type: 'string' }, member: { type: 'string' } } } },
  { id: 'team.dispatch', name: '分派任务', schema: { type: 'object', required: ['team', 'task'], properties: { team: { type: 'string' }, task: { type: 'string' } } } },
  { id: 'team.status', name: '团队状态', schema: { type: 'object', required: ['team'], properties: { team: { type: 'string' } } } },
  { id: 'team.history', name: '团队历史', schema: { type: 'object', required: ['team'], properties: { team: { type: 'string' } } } },
  { id: 'model.list', name: '列出模型', schema: { type: 'object', properties: {} } },
  { id: 'model.configure', name: '配置模型', schema: { type: 'object', required: ['model'], properties: { model: { type: 'string' } } } },
  { id: 'model.test', name: '测试模型', schema: { type: 'object', required: ['model'], properties: { model: { type: 'string' } } } },
  { id: 'model.switch', name: '切换模型', schema: { type: 'object', required: ['model'], properties: { model: { type: 'string' } } } },
  { id: 'skill.list', name: '列出 Skill', schema: { type: 'object', properties: {} } },
  { id: 'skill.install', name: '安装 Skill', schema: { type: 'object', required: ['name'], properties: { name: { type: 'string' } } } },
  { id: 'skill.enable', name: '启用 Skill', schema: { type: 'object', required: ['name'], properties: { name: { type: 'string' } } } },
  { id: 'skill.disable', name: '禁用 Skill', schema: { type: 'object', required: ['name'], properties: { name: { type: 'string' } } } },
]);

/** 在 registry 中注册上述工具；deploy 未提供对应处理器时 handler 返回 not_implemented。 */
export function registerPlatformTools(registry, deps = {}) {
  if (!registry || typeof registry.register !== 'function') throw new TypeError('registry required');
  const disposers = [];
  for (const definition of TOOL_DEFINITIONS) {
    const handler = deps[definition.id];
    disposers.push(registry.register({
      id: definition.id,
      name: definition.name,
      description: definition.name,
      inputSchema: definition.schema,
      permission: 'guest',
      timeoutMs: 60_000,
      handler: typeof handler === 'function' ? handler : async () => { throw Object.assign(new Error('not implemented'), { code: 'not_implemented' }); },
    }));
  }
  return () => disposers.forEach((d) => d());
}

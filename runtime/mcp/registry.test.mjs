import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRegistry } from './registry.mjs';

test('注册与列出工具', () => {
  const reg = createRegistry();
  reg.register({ id: 'linux.exec', name: 'Linux 执行', handler: async () => 'ok' });
  const list = reg.list();
  assert.equal(list.length, 1);
  assert.equal(list[0].id, 'linux.exec');
  assert.equal(list[0].state, 'enabled');
});

test('重复 id 与非法 id 拒绝', () => {
  const reg = createRegistry();
  reg.register({ id: 'linux.exec', name: 'x', handler: async () => 1 });
  assert.throws(() => reg.register({ id: 'linux.exec', name: 'y' }));
  assert.throws(() => reg.register({ id: 'BAD ID', name: 'z' }));
});

test('调用成功走 handler 并写审计', async () => {
  const events = [];
  const reg = createRegistry({ audit: (e) => events.push(e) });
  reg.register({ id: 'linux.exec', name: '执行', handler: async (args) => ({ echo: args.cmd }) });
  const r = await reg.call({ toolId: 'linux.exec', args: { cmd: 'ls' }, agent: { id: 'a1' }, taskId: 't1' });
  assert.equal(r.ok, true);
  assert.deepEqual(r.value, { echo: 'ls' });
  assert.equal(events[0].ok, true);
  assert.equal(events[0].agent, 'a1');
});

test('未分配工具被拒绝且不执行', async () => {
  let called = false;
  const reg = createRegistry();
  reg.register({ id: 'linux.exec', name: '执行', handler: async () => { called = true; } });
  const r = await reg.call({ toolId: 'linux.exec', agent: { tools: ['linux.read'] } });
  assert.equal(r.ok, false);
  assert.equal(r.code, 'tool_not_assigned');
  assert.equal(called, false);
});

test('未知工具与 handler 失败均返回错误码', async () => {
  const reg = createRegistry();
  assert.equal((await reg.call({ toolId: 'nope' })).code, 'unknown_tool');
  reg.register({ id: 'linux.exec', name: '执行', handler: async () => { const e = new Error('x'); e.code = 'boom'; throw e; } });
  assert.equal((await reg.call({ toolId: 'linux.exec' })).code, 'boom');
});

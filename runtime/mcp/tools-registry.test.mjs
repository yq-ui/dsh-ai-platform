import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRegistry } from './registry.mjs';
import { registerPlatformTools, TOOL_DEFINITIONS } from './tools-registry.mjs';

test('首批工具 22 个且 id 唯一', () => {
  assert.equal(TOOL_DEFINITIONS.length, 22);
  assert.equal(new Set(TOOL_DEFINITIONS.map((t) => t.id)).size, 22);
});

test('注册后可经 registry 调用', async () => {
  const reg = createRegistry();
  registerPlatformTools(reg, { 'team.status': async () => ({ ok: true }) });
  const r = await reg.call({ toolId: 'team.status', args: { team: 't1' } });
  assert.equal(r.ok, true);
  assert.deepEqual(r.value, { ok: true });
  assert.equal(reg.list().length, 22);
});

test('未实现工具返回 not_implemented', async () => {
  const reg = createRegistry();
  registerPlatformTools(reg, {});
  const r = await reg.call({ toolId: 'model.list' });
  assert.equal(r.ok, false);
  assert.equal(r.code, 'not_implemented');
});

test('返回的 dispose 可撤销', () => {
  const reg = createRegistry();
  const dispose = registerPlatformTools(reg, {});
  assert.equal(reg.list().length, 22);
  dispose();
  assert.equal(reg.list().length, 0);
});

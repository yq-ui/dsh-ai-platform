import { test } from 'node:test';
import assert from 'node:assert/strict';
import { name, inject, apply } from './plugin.mjs';

test('插件声明 name 与 inject 并能注册工具', () => {
  assert.equal(name, 'dsh-linux-tools');
  assert.deepEqual(inject, ['tools']);
  const registered = [];
  const ctx = { tools: { register(d) { registered.push(d); return () => {}; } } };
  const dispose = apply(ctx);
  assert.equal(registered.length, 18);
  assert.equal(typeof dispose, 'function');
  dispose();
});

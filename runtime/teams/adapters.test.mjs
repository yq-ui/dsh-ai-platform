import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createNativeRunner } from './native-orchestrator.mjs';
import { buildCrewaiCommand, parseCrewaiOutput, createCrewaiRunner } from './crewai-adapter.mjs';
import { createCamelRunner } from './camel-adapter.mjs';

const member = { id: 'm1', role: 'programmer', goal: 'code', model: 'x' };
const task = { id: 't1', title: 'do it' };

test('原生 runner 调用注入函数并校验空结果', async () => {
  const runner = createNativeRunner({ invoke: async ({ task: t }) => ({ ok: true, output: t.id }) });
  assert.deepEqual(await runner({ member, task }), { ok: true, output: 't1' });
  const empty = createNativeRunner({ invoke: async () => null });
  assert.equal((await empty({ member, task })).code, 'empty_result');
  assert.throws(() => createNativeRunner({}));
});

test('CrewAI 命令与输出解析', () => {
  const cmd = buildCrewaiCommand({ timeoutSec: 120 });
  assert.match(cmd, /^timeout 120 python3 \/root\/team\/crewai_runner\.py$/);
  assert.throws(() => buildCrewaiCommand({ python: 'py; id' }));
  assert.deepEqual(parseCrewaiOutput('noise\n{"ok":true,"output":"x"}\n'), { ok: true, output: 'x' });
  assert.equal(parseCrewaiOutput('no json').code, 'invalid_output');
});

test('CrewAI runner 把 payload 送入命令并返回结果', async () => {
  let seen = '';
  const runner = createCrewaiRunner({ exec: async ({ command }) => { seen = command; return { ok: true, stdout: '{"ok":true,"output":"done"}' }; } });
  const result = await runner({ member, task });
  assert.equal(result.output, 'done');
  assert.match(seen, /do it/);
  assert.match(seen, /programmer/);
});

test('CrewAI 执行失败透传错误', async () => {
  const runner = createCrewaiRunner({ exec: async () => ({ ok: false, code: 'timeout', stderr: 't' }) });
  const result = await runner({ member, task });
  assert.equal(result.ok, false);
  assert.equal(result.code, 'timeout');
});

test('CAMEL 未安装返回不可用', async () => {
  const runner = createCamelRunner({ exec: async () => ({ ok: true }) });
  const r = await runner({ member, task });
  assert.equal(r.code, 'camel_unavailable');
});

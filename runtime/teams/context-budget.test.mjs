import { test } from 'node:test';
import assert from 'node:assert/strict';
import { truncateOutput, summarizeDependencies } from './context-budget.mjs';

test('truncateOutput 短文本原样返回，非字符串安全处理', () => {
  assert.equal(truncateOutput('hello', 20), 'hello');
  assert.equal(truncateOutput(null, 20), '');
  assert.equal(truncateOutput(undefined, 20), '');
  assert.equal(truncateOutput(12345, 20), '12345');
  assert.equal(truncateOutput({ a: 1 }, 20), '{"a":1}');
  const circular = {};
  circular.self = circular;
  assert.equal(typeof truncateOutput(circular, 20), 'string');
  assert.equal(truncateOutput('hello', 0), '');
});

test('truncateOutput 保留头尾并标记省略字符数，总长不超预算', () => {
  const text = 'HEAD' + 'x'.repeat(1000) + 'TAIL';
  const out = truncateOutput(text, 80);
  assert.ok(out.length <= 80, `len=${out.length}`);
  assert.ok(out.startsWith('HEAD'));
  assert.ok(out.endsWith('TAIL'));
  const match = out.match(/\n…\[已截断 (\d+) 字符\]…\n/);
  assert.ok(match, out);
  const omitted = Number(match[1]);
  const kept = out.replace(match[0], '').length;
  assert.equal(kept + omitted, text.length);
});

test('truncateOutput 极小预算只保留头部', () => {
  assert.equal(truncateOutput('abcdefghij', 4), 'abcd');
});

test('summarizeDependencies 只给依赖任务限长摘要', () => {
  const long = 'A'.repeat(100) + 'B'.repeat(100);
  const tasks = new Map([
    ['t1', { id: 't1', title: 'T1', state: 'done', output: long, error: null }],
    ['t2', { id: 't2', title: 'T2', state: 'done', output: 'unrelated' }],
  ]);
  const deps = summarizeDependencies(tasks, ['t1', 'missing'], 60);
  assert.equal(deps.length, 2);
  assert.equal(deps[0].id, 't1');
  assert.equal(deps[0].title, 'T1');
  assert.equal(deps[0].state, 'done');
  assert.ok(deps[0].output.length <= 60);
  assert.match(deps[0].output, /已截断/);
  assert.deepEqual(deps[1], { id: 'missing', title: 'missing', state: 'missing', output: '', error: null });
  assert.deepEqual(summarizeDependencies(tasks, null, 60), []);
  const arr = summarizeDependencies([{ id: 't1', state: 'done', output: 'ok' }], ['t1'], 60);
  assert.equal(arr[0].output, 'ok');
});

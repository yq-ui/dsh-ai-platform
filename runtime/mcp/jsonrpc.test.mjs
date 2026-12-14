import { test } from 'node:test';
import assert from 'node:assert/strict';
import { encodeMessage, decodeMessages, request, response, errorResponse } from './jsonrpc.mjs';

test('编码请求与响应', () => {
  assert.equal(encodeMessage(request(1, 'tools/list')), '{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n');
  assert.match(encodeMessage(response(1, { ok: true })), /"result"/);
  assert.match(encodeMessage(errorResponse(1, -32601, 'nf')), /-32601/);
});

test('解码多行并收集坏行', () => {
  const text = `${JSON.stringify(request(1, 'a'))}\nnot json\n${JSON.stringify(response(2, 1))}\n`;
  const { messages, errors } = decodeMessages(text);
  assert.equal(messages.length, 2);
  assert.equal(errors.length, 1);
});

test('非对象或非 2.0 消息拒绝编码', () => {
  assert.throws(() => encodeMessage(null));
  assert.throws(() => encodeMessage({ jsonrpc: '1.0', id: 1 }));
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Protocol, buildRequest, parseResponse } from './models.mjs';

const messages = [{ role: 'system', content: 'sys' }, { role: 'user', content: 'hi' }];
const tools = [{ name: 'linux.exec', description: 'run', parameters: { type: 'object' } }];

test('Chat Completions 请求结构', () => {
  const body = buildRequest({ protocol: Protocol.CHAT, model: 'm1', messages, tools });
  assert.equal(body.model, 'm1');
  assert.deepEqual(body.messages[0], { role: 'system', content: 'sys' });
  assert.equal(body.tools[0].type, 'function');
  assert.equal(body.tools[0].function.name, 'linux.exec');
});

test('Responses API 请求结构：system 映射为 developer，tools 平铺', () => {
  const body = buildRequest({ protocol: Protocol.RESPONSES, model: 'm1', messages, tools });
  assert.equal(body.input[0].role, 'developer');
  assert.equal(body.tools[0].type, 'function');
  assert.equal(body.tools[0].name, 'linux.exec');
  assert.equal(body.tools[0].function, undefined);
});

test('解析 Chat Completions 响应与工具调用', () => {
  const r = parseResponse({ protocol: Protocol.CHAT, body: {
    choices: [{ message: { content: 'hello', tool_calls: [{ id: 'c1', function: { name: 'linux.exec', arguments: '{}' } }] } }],
    usage: { total_tokens: 5 },
  } });
  assert.equal(r.text, 'hello');
  assert.equal(r.toolCalls[0].name, 'linux.exec');
  assert.equal(r.usage.total_tokens, 5);
});

test('解析 Responses API 响应', () => {
  const r = parseResponse({ protocol: Protocol.RESPONSES, body: {
    output: [
      { type: 'message', content: [{ type: 'output_text', text: 'world' }] },
      { type: 'function_call', call_id: 'fc1', name: 'linux.exec', arguments: '{"cmd":"ls"}' },
    ],
    usage: { total_tokens: 7 },
  } });
  assert.equal(r.text, 'world');
  assert.equal(r.toolCalls[0].id, 'fc1');
  assert.equal(r.toolCalls[0].name, 'linux.exec');
});

test('未知协议与空响应不猜', () => {
  assert.throws(() => buildRequest({ protocol: 'x', model: 'm', messages }));
  assert.equal(parseResponse({ protocol: Protocol.CHAT, body: null }).error, 'empty_response');
  assert.equal(parseResponse({ protocol: Protocol.RESPONSES, body: {} }).text, null);
  assert.equal(parseResponse({ protocol: 'unknown', body: {} }).error, 'unknown_protocol');
});

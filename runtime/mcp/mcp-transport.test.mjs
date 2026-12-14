import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRegistry } from './registry.mjs';
import { createMcpServer } from './mcp-server.mjs';
import { encodeCall, parseReply } from './mcp-client.mjs';

test('tools/list 返回注册工具', async () => {
  const reg = createRegistry();
  reg.register({ id: 'linux.exec', name: '执行', handler: async () => 'ok' });
  const srv = createMcpServer({ registry: reg });
  const out = await srv.handleLine('{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n');
  const msg = JSON.parse(out);
  assert.equal(msg.result.tools.length, 1);
  assert.equal(msg.result.tools[0].id, 'linux.exec');
});

test('tools/call 经 registry 调用', async () => {
  const reg = createRegistry();
  reg.register({ id: 'linux.exec', name: '执行', handler: async (a) => ({ echo: a.cmd }) });
  const srv = createMcpServer({ registry: reg });
  const out = await srv.handleLine(encodeCall(2, 'linux.exec', { cmd: 'ls' }));
  const reply = parseReply(out);
  assert.equal(reply.ok, true);
  assert.deepEqual(reply.result.value, { echo: 'ls' });
});

test('未知方法返回 -32601', async () => {
  const srv = createMcpServer({ registry: createRegistry() });
  const out = await srv.handleLine('{"jsonrpc":"2.0","id":3,"method":"nope"}\n');
  assert.equal(JSON.parse(out).error.code, -32601);
});

test('initialize 返回协议版本', async () => {
  const srv = createMcpServer({ registry: createRegistry() });
  const out = await srv.handleLine('{"jsonrpc":"2.0","id":4,"method":"initialize"}\n');
  assert.match(JSON.parse(out).result.protocolVersion, /^2024-/);
});

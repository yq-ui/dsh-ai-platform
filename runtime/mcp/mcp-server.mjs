/**
 * MCP stdio 服务端：按 JSON-RPC 2.0 行分帧接收请求，经 registry 校验后调用工具。
 * 不直接执行工具；所有权限与审计由 registry 负责。
 */
import { encodeMessage, decodeMessages, response, errorResponse } from './jsonrpc.mjs';

export function createMcpServer({ registry, listTools }) {
  if (!registry || typeof registry.call !== 'function') throw new TypeError('registry required');
  return {
    /** 处理一行输入，返回要写回的行（可能为空字符串）。 */
    async handleLine(line) {
      const { messages } = decodeMessages(line);
      const out = [];
      for (const msg of messages) {
        if (msg.method === 'tools/list') {
          const tools = listTools ? await listTools() : (registry.list ? registry.list() : []);
          out.push(encodeMessage(response(msg.id, { tools })));
          continue;
        }
        if (msg.method === 'tools/call') {
          const params = msg.params ?? {};
          const result = await registry.call({ toolId: params.name, args: params.arguments ?? {}, agent: params.agent, taskId: params.taskId });
          out.push(encodeMessage(response(msg.id, result)));
          continue;
        }
        if (msg.method === 'initialize') {
          out.push(encodeMessage(response(msg.id, { protocolVersion: '2024-11-05', serverInfo: { name: 'dsh-linux', version: '0.1.0' } })));
          continue;
        }
        out.push(encodeMessage(errorResponse(msg.id ?? null, -32601, `method not found: ${msg.method}`)));
      }
      return out.join('');
    },
  };
}

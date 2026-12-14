/**
 * MCP 客户端：把一次调用编码为 JSON-RPC 行，解析服务端响应。
 */
import { encodeMessage, decodeMessages, request } from './jsonrpc.mjs';

export function encodeCall(id, toolId, args, extra = {}) {
  return encodeMessage(request(id, 'tools/call', { name: toolId, arguments: args, ...extra }));
}

export function parseReply(text) {
  const { messages, errors } = decodeMessages(text);
  if (errors.length && messages.length === 0) return { ok: false, code: 'bad_reply' };
  const msg = messages[0];
  if (!msg) return { ok: false, code: 'empty_reply' };
  if (msg.error) return { ok: false, code: 'rpc_error', error: msg.error };
  return { ok: true, result: msg.result };
}

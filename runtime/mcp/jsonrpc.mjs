/**
 * MCP 传输的 JSON-RPC 2.0 行分帧编解码。
 * 只做协议层，不执行代码。
 */
export function encodeMessage(message) {
  if (!message || typeof message !== 'object') throw new TypeError('message object required');
  if (message.jsonrpc !== '2.0') throw new Error('jsonrpc must be 2.0');
  if (typeof message.method !== 'string' && message.id === undefined) throw new Error('message needs method or id');
  return JSON.stringify(message) + '\n';
}

export function decodeMessages(text) {
  if (typeof text !== 'string') return { messages: [], errors: ['not_text'] };
  const messages = [];
  const errors = [];
  for (const raw of text.split('\n')) {
    const line = raw.trim();
    if (!line) continue;
    try {
      const parsed = JSON.parse(line);
      if (parsed && parsed.jsonrpc === '2.0') messages.push(parsed);
      else errors.push('not_jsonrpc');
    } catch {
      errors.push('bad_json');
    }
  }
  return { messages, errors };
}

export function request(id, method, params) {
  return { jsonrpc: '2.0', id, method, ...(params === undefined ? {} : { params }) };
}

export function response(id, result) {
  return { jsonrpc: '2.0', id, result };
}

export function errorResponse(id, code, message) {
  return { jsonrpc: '2.0', id, error: { code, message } };
}

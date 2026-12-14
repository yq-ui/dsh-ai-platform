/**
 * 模型协议适配：Responses API 与 Chat Completions 分开构造与解析。
 * 不合并两种数据结构；调用方按配置显式选择协议。
 */
export const Protocol = Object.freeze({
  RESPONSES: 'responses',
  CHAT: 'chat-completions',
});

function normalizeContent(message) {
  if (typeof message.content === 'string') return message.content;
  if (Array.isArray(message.content)) return message.content;
  return '';
}

/** 构造请求体。两种协议的 messages→input 映射不同，不互相套用。 */
export function buildRequest({ protocol, model, messages = [], tools = [], stream = false }) {
  if (typeof model !== 'string' || !model) throw new TypeError('model required');
  if (!Array.isArray(messages) || messages.length === 0) throw new TypeError('messages required');
  if (protocol === Protocol.CHAT) {
    return {
      model,
      messages: messages.map((m) => ({ role: m.role, content: normalizeContent(m) })),
      tools: tools.map((t) => ({ type: 'function', function: { name: t.name, description: t.description ?? '', parameters: t.parameters ?? { type: 'object' } } })),
      stream,
    };
  }
  if (protocol === Protocol.RESPONSES) {
    return {
      model,
      input: messages.map((m) => {
        if (m.role === 'system' || m.role === 'developer') return { role: 'developer', content: normalizeContent(m) };
        return { role: m.role, content: typeof m.content === 'string' ? m.content : m.content };
      }),
      tools: tools.map((t) => ({ type: 'function', name: t.name, description: t.description ?? '', parameters: t.parameters ?? { type: 'object' } })),
      stream,
    };
  }
  throw new Error(`unknown protocol: ${protocol}`);
}

/** 解析响应体。返回 { text, toolCalls, usage }；无法识别的结构给出 null 而不是猜。 */
export function parseResponse({ protocol, body }) {
  if (!body || typeof body !== 'object') return { text: null, toolCalls: [], usage: null, error: 'empty_response' };
  if (protocol === Protocol.CHAT) {
    const choice = body.choices?.[0];
    const message = choice?.message;
    if (!message) return { text: null, toolCalls: [], usage: body.usage ?? null, error: 'no_message' };
    const toolCalls = Array.isArray(message.tool_calls)
      ? message.tool_calls.map((c) => ({ id: c.id, name: c.function?.name, arguments: c.function?.arguments }))
      : [];
    return { text: typeof message.content === 'string' ? message.content : null, toolCalls, usage: body.usage ?? null };
  }
  if (protocol === Protocol.RESPONSES) {
    const output = Array.isArray(body.output) ? body.output : [];
    const textPart = output.find((o) => o.type === 'message');
    const content = textPart?.content;
    let text = null;
    if (Array.isArray(content)) {
      const out = content.find((c) => c.type === 'output_text' || c.type === 'text');
      text = out?.text ?? null;
    }
    const toolCalls = output.filter((o) => o.type === 'function_call')
      .map((o) => ({ id: o.call_id ?? o.id, name: o.name, arguments: o.arguments }));
    return { text, toolCalls, usage: body.usage ?? null };
  }
  return { text: null, toolCalls: [], usage: null, error: 'unknown_protocol' };
}

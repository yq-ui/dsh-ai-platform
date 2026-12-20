/**
 * 团队上下文预算：截断长输出与依赖摘要，避免长会话把历史输出全量带进 runner。
 */
const DEFAULT_MAX_CHARS = 4000;
const DEFAULT_DEPENDENCY_CHARS = 2000;

function markerFor(omitted) {
  return `\n…[已截断 ${omitted} 字符]…\n`;
}

function isHighSurrogate(code) {
  return code >= 0xd800 && code <= 0xdbff;
}

function isLowSurrogate(code) {
  return code >= 0xdc00 && code <= 0xdfff;
}

/**
 * 保留头尾、中间插入截断标记；非字符串先安全转成文本。结果不超过 maxChars。
 */
export function truncateOutput(text, maxChars = DEFAULT_MAX_CHARS) {
  if (text === null || text === undefined) return '';
  let value;
  if (typeof text === 'string') {
    value = text;
  } else if (typeof text === 'object') {
    try {
      value = JSON.stringify(text);
    } catch {
      value = String(text);
    }
  } else {
    value = String(text);
  }
  const limit = Math.floor(Number(maxChars));
  if (!Number.isFinite(limit) || limit <= 0) return '';
  if (value.length <= limit) return value;

  let kept = Math.max(0, limit - markerFor(value.length).length);
  let marker = markerFor(value.length - kept);
  kept = Math.max(0, limit - marker.length);
  marker = markerFor(value.length - kept);
  if (kept < 2) return value.slice(0, limit);

  let headLen = Math.ceil(kept / 2);
  let tailLen = kept - headLen;
  if (isHighSurrogate(value.charCodeAt(headLen - 1))) headLen -= 1;
  if (isLowSurrogate(value.charCodeAt(value.length - tailLen))) tailLen -= 1;
  const omitted = value.length - headLen - tailLen;
  marker = markerFor(omitted);
  const head = value.slice(0, headLen);
  const tail = tailLen > 0 ? value.slice(value.length - tailLen) : '';
  return `${head}${marker}${tail}`;
}

/**
 * 把依赖任务的输出压成限长摘要（tasks 可为 Map 或数组）。只保留 id/title/state/output/error。
 */
export function summarizeDependencies(tasks, dependsOn, maxChars = DEFAULT_DEPENDENCY_CHARS) {
  const ids = Array.isArray(dependsOn) ? dependsOn : [];
  const byId = tasks instanceof Map ? tasks : null;
  const list = Array.isArray(tasks) ? tasks : null;
  return ids.map((id) => {
    const task = byId ? byId.get(id) : list?.find((item) => item && item.id === id);
    if (!task) return { id, title: id, state: 'missing', output: '', error: null };
    return {
      id,
      title: task.title ?? id,
      state: task.state ?? 'unknown',
      output: truncateOutput(task.output, maxChars),
      error: task.error ?? null,
    };
  });
}

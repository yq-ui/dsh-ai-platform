/**
 * CrewAI 适配器：在客体里运行 crewai_runner.py，解析 JSON 结果。
 * 客体未安装 CrewAI 时返回 crewai_unavailable，由调用方降级到原生编排。
 */
export function buildCrewaiCommand({ python = 'python3', script = '/root/team/crewai_runner.py', timeoutSec = 300 } = {}) {
  if (typeof python !== 'string' || !/^[A-Za-z0-9_/.-]{1,128}$/.test(python)) throw new TypeError('invalid python');
  if (typeof script !== 'string' || !script.startsWith('/')) throw new TypeError('script must be absolute');
  return `timeout ${Math.max(10, Math.floor(timeoutSec))} ${python} ${script}`;
}

export function parseCrewaiOutput(stdout) {
  if (typeof stdout !== 'string') return { ok: false, code: 'invalid_output' };
  const lines = stdout.trim().split('\n').reverse();
  for (const line of lines) {
    try {
      const value = JSON.parse(line);
      if (value && typeof value === 'object') return value;
    } catch { /* 非 JSON 行忽略 */ }
  }
  return { ok: false, code: 'invalid_output' };
}

export function createCrewaiRunner({ exec, python = 'python3', script = '/root/team/crewai_runner.py' } = {}) {
  if (typeof exec !== 'function') throw new TypeError('createCrewaiRunner: exec required');
  return async ({ member, task }) => {
    const payload = JSON.stringify({
      task: task.title, taskId: task.id,
      role: member.role, goal: member.goal, model: member.model,
    });
    const command = `printf '%s' '${payload.replace(/'/g, `'\\\\''`)}' | ${buildCrewaiCommand({ python, script })}`;
    const result = await exec({ command });
    if (!result || result.ok === false) return { ok: false, code: result?.code ?? 'exec_failed', error: result?.stderr ?? '' };
    return parseCrewaiOutput(result.stdout ?? '');
  };
}

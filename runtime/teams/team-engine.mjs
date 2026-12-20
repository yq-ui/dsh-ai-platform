/**
 * BOT 团队引擎：统一成员/任务/调度接口。
 * 具体执行交给注入的 runner（原生编排或 CrewAI/CAMEL 适配器）。
 */
import { truncateOutput, summarizeDependencies } from './context-budget.mjs';

export const PRESET_ROLES = Object.freeze([
  { id: 'commander', name: '总指挥', goal: '拆解目标、分配任务、整合结果' },
  { id: 'linux-admin', name: 'Linux 管理员', goal: '管理 Linux 客体环境与软件' },
  { id: 'programmer', name: '高级程序员', goal: '实现与修改代码' },
  { id: 'researcher', name: '技术研究员', goal: '查证资料与技术方案' },
  { id: 'reverser', name: '逆向工程师', goal: '分析二进制与协议' },
  { id: 'tester', name: '测试工程师', goal: '设计并执行验证' },
  { id: 'security', name: '安全审查员', goal: '审查权限与安全边界' },
  { id: 'quality', name: '质量总审查员', goal: '对照标准做最终审查' },
]);

const ID = /^[A-Za-z0-9_-]{2,64}$/;

const DEFAULT_CONTEXT_BUDGET = Object.freeze({
  maxHistory: 100,
  maxOutputChars: 20000,
  dependencyOutputChars: 4000,
});

function resolveContextBudget(budget) {
  const source = budget && typeof budget === 'object' ? budget : {};
  const pick = (value, fallback, min) => (Number.isInteger(value) && value >= min ? value : fallback);
  return {
    maxHistory: pick(source.maxHistory, DEFAULT_CONTEXT_BUDGET.maxHistory, 1),
    maxOutputChars: pick(source.maxOutputChars, DEFAULT_CONTEXT_BUDGET.maxOutputChars, 1),
    dependencyOutputChars: pick(source.dependencyOutputChars, DEFAULT_CONTEXT_BUDGET.dependencyOutputChars, 1),
  };
}

export function createTeamEngine({ runner, maxParallel = 2, contextBudget } = {}) {
  if (typeof runner !== 'function') throw new TypeError('createTeamEngine: runner required');
  const budget = resolveContextBudget(contextBudget);
  const members = new Map();
  const tasks = new Map();
  const history = [];
  let paused = false;
  let stopped = false;
  let running = 0;

  function addMember(member) {
    if (!member || typeof member.id !== 'string' || !ID.test(member.id)) return { ok: false, code: 'invalid_member' };
    if (members.has(member.id)) return { ok: false, code: 'duplicate_member' };
    if (typeof member.name !== 'string' || !member.name) return { ok: false, code: 'missing_name' };
    members.set(member.id, {
      id: member.id, name: member.name, role: member.role ?? 'member',
      goal: member.goal ?? '', model: member.model ?? null, tools: member.tools ?? [], state: 'idle',
    });
    return { ok: true, member: members.get(member.id) };
  }

  function removeMember(id) {
    if (!members.has(id)) return { ok: false, code: 'unknown_member' };
    members.delete(id);
    return { ok: true };
  }

  function addTask(task) {
    if (!task || typeof task.id !== 'string' || !ID.test(task.id)) return { ok: false, code: 'invalid_task' };
    if (tasks.has(task.id)) return { ok: false, code: 'duplicate_task' };
    if (!members.has(task.memberId)) return { ok: false, code: 'unknown_member' };
    tasks.set(task.id, {
      id: task.id, title: task.title ?? task.id, memberId: task.memberId,
      dependsOn: Array.isArray(task.dependsOn) ? [...task.dependsOn] : [],
      state: 'pending', output: null, error: null,
    });
    return { ok: true, task: tasks.get(task.id) };
  }

  function ready() {
    return [...tasks.values()].filter((t) => t.state === 'pending' &&
      t.dependsOn.every((dep) => tasks.get(dep)?.state === 'done'));
  }

  function blocked() {
    return [...tasks.values()].some((t) => t.state === 'pending' &&
      t.dependsOn.some((dep) => !tasks.has(dep) || tasks.get(dep).state === 'failed'));
  }

  function pause() { paused = true; return { ok: true, paused }; }
  function resume() { paused = false; return { ok: true, paused }; }
  function stop() { stopped = true; return { ok: true, stopped }; }

  function recordHistory(entry) {
    history.push(entry);
    while (history.length > budget.maxHistory) history.shift();
  }

  // runner 只拿精简视图：依赖输出走限长摘要，任务表只带元数据，避免全量旧输出进上下文。
  function taskView(task) {
    return {
      id: task.id, title: task.title, memberId: task.memberId,
      dependsOn: [...task.dependsOn], state: task.state, error: task.error,
      dependencies: summarizeDependencies(tasks, task.dependsOn, budget.dependencyOutputChars),
    };
  }

  function tasksView() {
    return new Map([...tasks.values()].map((t) => [t.id, {
      id: t.id, title: t.title, memberId: t.memberId,
      dependsOn: [...t.dependsOn], state: t.state, error: t.error,
    }]));
  }

  async function dispatch() {
    const started = Date.now();
    while (!stopped && !paused) {
      const readyTasks = ready();
      if (readyTasks.length === 0) break;
      const wave = [];
      while (running + wave.length < maxParallel && readyTasks.length > 0) {
        const task = readyTasks.shift();
        task.state = 'running';
        wave.push(runTask(task));
        running++;
      }
      const done = await Promise.all(wave);
      for (const id of done) {
        const t = tasks.get(id);
        if (t?.state === 'failed') { recordHistory({ id, at: Date.now(), error: t.error }); }
      }
      for (const task of [...tasks.values()]) {
        if (task.state === 'running') { recordHistory({ id: task.id, at: Date.now(), state: task.state }); }
      }
    }
    return status(Date.now() - started);
  }

  async function runTask(task) {
    const member = members.get(task.memberId);
    try {
      member.state = 'busy';
      const result = await runner({ member, task: taskView(task), tasks: tasksView() });
      if (result && result.ok === false) throw Object.assign(new Error(result.error ?? 'task_failed'), { code: result.code ?? 'task_failed' });
      const raw = result?.output ?? result ?? null;
      task.output = typeof raw === 'string' ? truncateOutput(raw, budget.maxOutputChars) : raw;
      task.state = 'done';
      return task.id;
    } catch (error) {
      task.error = String(error?.code ?? error?.message ?? 'task_failed');
      task.state = 'failed';
      return task.id;
    } finally {
      running = Math.max(0, running - 1);
      member.state = 'idle';
    }
  }

  function status(durationMs) {
    return {
      paused, stopped, durationMs: durationMs ?? 0,
      members: [...members.values()].map((m) => ({ ...m })),
      tasks: [...tasks.values()].map((t) => ({ ...t })),
      history: [...history],
    };
  }

  return { addMember, removeMember, addTask, dispatch, pause, resume, stop, status };
}

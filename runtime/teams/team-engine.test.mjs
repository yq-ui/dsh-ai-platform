import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createTeamEngine, PRESET_ROLES } from './team-engine.mjs';

test('8 个预设角色齐全且 id 唯一', () => {
  assert.equal(PRESET_ROLES.length, 8);
  assert.equal(new Set(PRESET_ROLES.map((r) => r.id)).size, 8);
  assert.deepEqual(PRESET_ROLES.map((r) => r.name),
    ['总指挥', 'Linux 管理员', '高级程序员', '技术研究员', '逆向工程师', '测试工程师', '安全审查员', '质量总审查员']);
});

test('必须提供 runner', () => {
  assert.throws(() => createTeamEngine({}), TypeError);
});

test('成员增删与任务调度', async () => {
  const seen = [];
  const engine = createTeamEngine({ runner: async ({ member, task }) => { seen.push(`${member.id}:${task.id}`); return { output: task.id }; }, maxParallel: 2 });
  assert.equal(engine.addMember({ id: 'm1', name: 'A', role: 'programmer' }).ok, true);
  assert.equal(engine.addMember({ id: 'm1', name: 'dup' }).ok, false);
  assert.equal(engine.addMember({ id: 'm2', name: 'B' }).ok, true);
  engine.addTask({ id: 't1', title: 'T1', memberId: 'm1' });
  engine.addTask({ id: 't2', title: 'T2', memberId: 'm2', dependsOn: ['t1'] });
  const s = await engine.dispatch();
  assert.equal(s.tasks.find((t) => t.id === 't1').state, 'done');
  assert.equal(s.tasks.find((t) => t.id === 't2').state, 'done');
  assert.deepEqual(seen, ['m1:t1', 'm2:t2']);
});

test('依赖任务按顺序执行', async () => {
  const order = [];
  const engine = createTeamEngine({ runner: async ({ task }) => { order.push(task.id); } });
  engine.addMember({ id: 'm1', name: 'A' });
  engine.addTask({ id: 't2', memberId: 'm1', dependsOn: ['t1'] });
  engine.addTask({ id: 't1', memberId: 'm1' });
  await engine.dispatch();
  assert.deepEqual(order, ['t1', 't2']);
});

test('任务失败会阻塞依赖它的任务', async () => {
  const engine = createTeamEngine({ runner: async ({ task }) => { if (task.id === 't1') throw new Error('boom'); } });
  engine.addMember({ id: 'm1', name: 'A' });
  engine.addTask({ id: 't1', memberId: 'm1' });
  engine.addTask({ id: 't2', memberId: 'm1', dependsOn: ['t1'] });
  const s = await engine.dispatch();
  assert.equal(s.tasks.find((t) => t.id === 't1').state, 'failed');
  assert.equal(s.tasks.find((t) => t.id === 't2').state, 'pending');
});

test('暂停后不执行任何任务，恢复后继续', async () => {
  const seen = [];
  const engine = createTeamEngine({ runner: async ({ task }) => { seen.push(task.id); } });
  engine.addMember({ id: 'm1', name: 'A' });
  engine.addTask({ id: 't1', memberId: 'm1' });
  engine.pause();
  await engine.dispatch();
  assert.equal(seen.length, 0);
  engine.resume();
  await engine.dispatch();
  assert.deepEqual(seen, ['t1']);
});

test('停止后任务保持 pending', async () => {
  const engine = createTeamEngine({ runner: async () => {} });
  engine.addMember({ id: 'm1', name: 'A' });
  engine.addTask({ id: 't1', memberId: 'm1' });
  engine.stop();
  const s = await engine.dispatch();
  assert.equal(s.tasks[0].state, 'pending');
});

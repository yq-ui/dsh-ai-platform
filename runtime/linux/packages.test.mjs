import { test } from 'node:test';
import assert from 'node:assert/strict';
import { aptCommand, AptAction, parseDesktopEntry, parseAptSearch } from './packages.mjs';

test('apt 基本动作命令正确', () => {
  assert.equal(aptCommand({ action: AptAction.UPDATE }).command, 'DEBIAN_FRONTEND=noninteractive apt-get update');
  assert.equal(aptCommand({ action: AptAction.UPGRADE }).command, 'DEBIAN_FRONTEND=noninteractive apt-get upgrade -y');
  assert.equal(aptCommand({ action: AptAction.INSTALL, packages: ['git', 'curl'] }).command,
    'DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git curl');
  assert.equal(aptCommand({ action: AptAction.REMOVE, packages: ['git'] }).command,
    'DEBIAN_FRONTEND=noninteractive apt-get remove -y git');
});

test('非法包名与注入被拒绝', () => {
  assert.equal(aptCommand({ action: AptAction.INSTALL, packages: ['git; rm -rf /'] }).ok, false);
  assert.equal(aptCommand({ action: AptAction.INSTALL, packages: ['$(id)'] }).ok, false);
  assert.equal(aptCommand({ action: AptAction.INSTALL, packages: [] }).ok, false);
  assert.equal(aptCommand({ action: AptAction.SEARCH, term: 'x; id' }).ok, false);
});

test('未知动作与非法搜索词拒绝', () => {
  assert.equal(aptCommand({ action: 'nope' }).reason, 'unknown_action');
  assert.equal(aptCommand({ action: AptAction.SEARCH, term: '' }).reason, 'invalid_term');
});

test('解析 .desktop 只取 Desktop Entry 段', () => {
  const text = '[Desktop Entry]\nType=Application\nName=Firefox\nExec=firefox %u\nIcon=firefox\nCategories=Network;WebBrowser;\nTerminal=false\n[Desktop Action new]\nName=ignore\n';
  const entry = parseDesktopEntry(text);
  assert.equal(entry.name, 'Firefox');
  assert.equal(entry.exec, 'firefox %u');
  assert.deepEqual(entry.categories, ['Network', 'WebBrowser']);
  assert.equal(entry.terminal, false);
});

test('缺 Name/Exec 或类型不对返回 null', () => {
  assert.equal(parseDesktopEntry('[Desktop Entry]\nType=Link\nName=x\nExec=y\n'), null);
  assert.equal(parseDesktopEntry('[Desktop Entry]\nType=Application\nName=x\n'), null);
});

test('解析 apt-cache search 输出', () => {
  const list = parseAptSearch('git - fast, scalable, distributed revision control system\ncurl - command line tool for transferring data\n');
  assert.equal(list.length, 2);
  assert.equal(list[0].name, 'git');
  assert.match(list[0].description, /revision control/);
});

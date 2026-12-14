/**
 * 依据设备实测结果选择 Linux 运行模式。
 * 输入来自只读探测：uid、ns 隔离、chroot 可执行性、SELinux。
 */
import { chooseMode, planSession, Mode } from './runtime-policy.mjs';

const caps = {
  rootAvailable: true,
  mountNamespaceIsolated: true,
  pidNamespaceAvailable: false,
  userNamespaceAvailable: false,
  chrootExecWorks: true,
  selinuxEnforcing: true,
};

const choice = chooseMode(caps);
const plan = planSession({
  mode: choice.mode,
  rootfs: '/data/user/0/io.github.ccch1mneyyy.dsh_app/files/runtime/rootfs',
  appPrivateRoot: '/data/user/0/io.github.ccch1mneyyy.dsh_app',
  workdir: '/root',
});

console.log(JSON.stringify({
  deviceCapabilities: caps,
  selectedMode: choice.mode,
  degraded: choice.degraded,
  reasons: choice.reasons,
  sessionIsolation: plan.ok ? plan.isolation : null,
  chrootClaimed: choice.mode === Mode.CHROOT,
}, null, 2));

if (choice.mode !== Mode.PROOT) {
  console.error('设备隔离条件不完整，不得宣称 chroot 隔离');
  process.exit(1);
}

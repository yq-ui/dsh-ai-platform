import { chooseMode, checkHostBind, validateInstall, planSession, Mode } from './runtime-policy.mjs';
import { linuxTools, validateLinuxArgs, checkGuestPath } from './tool-catalog.mjs';
import { createExecutor } from './executor.mjs';

const results = [];
const ok = (name, cond, detail='') => results.push({ name, pass: !!cond, detail });

// 策略层
ok('no-root=>proot', chooseMode({rootAvailable:false}).mode===Mode.PROOT);
const c = chooseMode({rootAvailable:true,mountNamespaceIsolated:true,pidNamespaceAvailable:true,userNamespaceAvailable:true,chrootExecWorks:true,selinuxEnforcing:true});
ok('full-cap=>chroot', c.mode===Mode.CHROOT);
const d = chooseMode({rootAvailable:true,mountNamespaceIsolated:true,pidNamespaceAvailable:false,userNamespaceAvailable:false,chrootExecWorks:true,selinuxEnforcing:true});
ok('missing-ns=>proot+degraded', d.mode===Mode.PROOT && d.degraded && d.reasons.includes('no_pid_namespace'));
ok('block /system', checkHostBind('/system','/data/user/0/io.x').allowed===false);
ok('block other app', checkHostBind('/data/user/0/com.other/files','/data/user/0/io.x').allowed===false);
ok('allow private', checkHostBind('/data/user/0/io.x/files/root','/data/user/0/io.x').allowed===true);
const good = validateInstall({archiveSha256:'a'.repeat(64),expectedSha256:'a'.repeat(64),abi:'arm64-v8a',releaseId:'debian',versionId:'13',availableBytes:9e9,requiredBytes:4e9});
ok('install-accept', good.accepted===true && good.staging.keepExisting===true);
ok('install-reject-sha', validateInstall({archiveSha256:'b'.repeat(64),expectedSha256:'a'.repeat(64),abi:'arm64-v8a',releaseId:'debian',versionId:'13',availableBytes:9e9,requiredBytes:4e9}).accepted===false);
ok('bind-forbidden-plan', planSession({mode:Mode.CHROOT,rootfs:'/data/user/0/io.x/files/rootfs',appPrivateRoot:'/data/user/0/io.x',hostBinds:[{host:'/boot',guest:'/mnt'}]}).ok===false);

// 工具目录
ok('7-tools', linuxTools.length===7);
ok('exec-needs-command', validateLinuxArgs('linux.exec',{}).some(e=>e.message==='required'));
ok('exec-reject-extra', validateLinuxArgs('linux.exec',{command:'ls',sudo:true}).some(e=>e.message==='unexpected'));
ok('path-escape', checkGuestPath('/../etc')==='escapes_root');
ok('path-nul', checkGuestPath('/a\u0000b')==='nul_byte');

// 执行器：真实运行本机命令
const ex = createExecutor({ launcher: ['/usr/bin/env'], rootfs: '/tmp/rootfs' });
const r1 = await ex.run({ command: 'printf hi' });
ok('exec-stdout', r1.ok && r1.stdout==='hi');
const r2 = await ex.run({ command: 'exit 5' });
ok('exec-exitcode', r2.ok===false && r2.exitCode===5);
const r3 = await ex.run({ command: '' });
ok('exec-empty-reject', r3.code==='empty_command');

const failed = results.filter(r=>!r.pass);
console.log(JSON.stringify({total:results.length, passed:results.length-failed.length, failed, failedCount:failed.length}, null, 2));
process.exit(failed.length?1:0);

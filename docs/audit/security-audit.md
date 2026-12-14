# 安全审计（Phase 0）

## 实测安全边界

| 项 | 结果 |
|---|---|
| 设备 | Android 16、arm64-v8a、SELinux `Enforcing` |
| root | uid=0（Shizuku 通道）；APK 的 root 授权走 `su` 弹窗 |
| mount namespace | `unshare -m` 成功，子进程 mnt:[4026536104] 与父 mnt:[4026532864] 不同 |
| PID/user namespace | `unshare -p/-U` 返回 `Invalid argument` |
| chroot | 可用（Ubuntu 24.04 rootfs 内 `uname`/`bash`/`id` 成功） |
| 共享存储 | chroot 内看不到 `/sdcard`（仅客体内路径） |

## 现有保护

- `RootStarter` 只启动固定 `PrivilegedDisplayMain`，Bundle IPC 白名单操作；超时/取消/断开清理已实现。
- `checkHostBind`（新）：只允许应用私有根内路径，拒绝 `/system`、`/vendor`、`/boot`、`/dev/block`、`/data/app` 等。
- `rootfs_audit.py`：拒绝越界符号链接、重复路径、坏压缩；不执行归档内程序。

## 规划强制要求（实施约束）

- 禁止 `setenforce 0`、改 boot/system/vendor/recovery、刷内核。
- Root Helper 独立接口与白名单；Agent 不直接拼宿主 shell；MCP 不绕过权限系统。
- 客体数据只在应用私有目录；默认不挂共享存储/块设备；不暴露宿主敏感路径。
- 密钥加密保存；敏感参数/文件内容不写普通日志；操作写审计。
- 设备无法提供可靠隔离时，受限模式或独立 VM，不谎称 CHROOT 为安全虚拟机。

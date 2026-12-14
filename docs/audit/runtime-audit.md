# 运行时审计（Phase 0）

## 现有 PRoot 运行时

- `runtime/build-runtime.sh` 生成 `runtime/out/arm64-v8a/`：rootfs 归档、manifest、4 个 proot 相关 `.so`（`libproot.so`、`libproot-loader.so`、`libtalloc.so`、`libandroid-shmem.so`）。
- 启动方式：`libproot.so --kill-on-exit --link2symlink --sysvipc -L -0 --rootfs=<rootfs> --cwd=/root ...`（见 `TawcrootLaunch.kt` 的 prefix）；另有 direct/tawcroot 模式。
- 安装/升级：`RuntimeInstaller.kt` 用 `TarExtractor.kt` 流式解压 `.tar.xz` 到 staging 后原子切换，保留 `/root`；`RuntimeController` 管理启动/停止/恢复。

## 现有 Root 授权

- `RootStarter.kt`：通过 `su -c` 启动固定 `PrivilegedDisplayMain`（app_process），Bundle IPC，30s 超时，支持取消；仅限固定操作集（`PrivilegedDisplayCore`），不是任意 shell。

## 新增（已在本轮前完成）

- `runtime/linux/runtime-policy.mjs`：`chooseMode`（root、mount/pid/user namespace、chroot 可执行、SELinux 判定）、`validateInstall`、`checkHostBind`、`planSession`。
- `runtime/linux/tool-catalog.mjs`、`executor.mjs`、`tools.mjs`：7 个 Linux 工具 schema、参数校验、命令执行与 `ctx.tools.register` 注册。
- 测试：`node --test runtime/linux/*.test.mjs` 51 项通过；设备客体 `devcheck` 17/17、`devcheck-tools` 7/7 通过（记录在 `平台源码/.ds-ledger.tsv`）。

## Debian RootFS 静态检查

- `tools/rootfs_audit.py`：检查 sha256、tar 路径安全与符号链接越界、Debian 13、arm64 dpkg 元数据、关键文件、ELF64 LE loader（e_machine=183）。
- 实测：`archive_checks_passed=true`；`eligible_for_install=false`（无独立可信来源/签名认证）。
- 设备实测：`chroot <rootfs> /usr/bin/uname -m` 输出 `aarch64`；`id` 输出 `uid=0`；`/etc/os-release` 为 Ubuntu 24.04。Debian RootFS 尚未解压安装到设备。

## 未验证/限制

- 设备无 PID/user namespace（`unshare -p/-U` 返回 `Invalid argument`），CHROOT 只能受限使用，不能宣称完整隔离。
- 设备 guest 的 DNS 与共享存储映射在 chroot 下不可见（`/sdcard` 不在客体根内），需由启动器显式挂载或走文件传输。

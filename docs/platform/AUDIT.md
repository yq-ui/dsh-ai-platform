# 初始源码与设备适配审计

## 已实测

- 规划文档：`/storage/emulated/0/MT2/ding智能开发/项目开发规划.md`，SHA-256 `69f8b0d334774a4346dbde2d15e11b4e19c2bf5e7557f8142a023679bb851c91`。
- DSH Go 源目录可读，约 505 MB，无 `.git` 元数据。项目源码直接位于本目录（原 项目根目录 已提升为项目根），完整基线哈希记录在 `source-baseline.sha256`。
- 源工程文档确认主技术栈为 Flutter/Dart + Android Kotlin + Node DSH Engine，Android 已有 PRoot/direct/tawcroot 本地 runtime、RootFS installer 与生命周期控制。
- Root 授权实现：`RootStarter` 通过 `su -c` 启动固定 app_process 服务；启动前由用户动作/受控入口触发，采用超时、连接状态和取消机制。服务当前公开的是固定 `PrivilegedDisplayCore` 协议，并非 shell 命令执行入口。
- RootFS：`debian_13_rootfs.tar.xz` 80 多 MB，tar.xz 完整遍历成功；SHA-256 `13e29f6099c3b805e84694507ede460c03886ffb364c03317272691cf84e6803`。只读检查得到 Debian 13 `trixie`，dpkg 状态含 arm64 包，`/etc/os-release`、`/bin/bash`、apt-get 和 dpkg status 均能沿安全 symlink 找到；无路径穿越成员或重复成员。
- 摘要值虽可与本地文件一致，但尚未通过独立 Debian 发布渠道核验，不能据此确认官方来源。
- 构建工具：本机有 Java、Node/npm、Python3、clang、tar；无 flutter、dart、gradle、adb、proot。副本没有 `gradlew`。
- Android 执行通道由 Android shell 子代理报告 `shizukuStopped`，REA 未找到 adb。APK 的 root 获权与本会话执行工具的 Shizuku/ADB 通道是不同状态。

## 已执行检查

- `python3 -I tools/rootfs_audit.py <archive> --expected-sha256 <digest>`：归档格式/哈希/版本/架构/路径及关键文件检查通过，退出 0；`eligible_for_install` 明确为 false，因为发布者来源尚未认证。
- `python3 tools/test_rootfs_audit.py`：5 项检查通过，覆盖 ARM64 Debian、内部符号链接解析、链接越界拒绝、重复成员拒绝、哈希不匹配和坏压缩数据拒绝。
- `python3 -m py_compile tools/rootfs_audit.py tools/test_rootfs_audit.py`：通过。
- `sha256sum -c source-baseline.sha256`：副本主工程基线通过。
- `tar -tJf <archive> >/dev/null`：完整遍历通过，退出 0。
- `node --test dsh-Go-main/runtime/tests/direct-runtime-boundaries.test.mjs`：失败，测试入口因缺少 `DSH_PREFIX` 断言退出；尚未补齐主工程的测试环境，不计为通过。

## 重要限制

- 未运行 archive 内程序；未解压 RootFS。
- 未执行 su、chroot、mount 或任何 Android 宿主命令。
- 未构建 APK、未在手机上验证。
- 其他参考项目仅有目录存在性线索，详细架构、代码、许可证兼容性待审计。

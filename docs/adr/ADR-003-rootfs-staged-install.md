# ADR-003 RootFS 暂存安装与原子切换

- 状态：已采纳（2026-12-14）
- 背景：规划 5.2 要求校验、staging、原子切换、不覆盖在用系统。
- 决策：
  1. 校验归档 sha256（`runtime/rootfs/debian13.json` 固定值）、路径安全、Debian 13、arm64 ELF 加载器、关键文件。
  2. 解压到 `files/linux/debian13.staging.<nonce>`，校验后原子重命名为 `files/linux/debian13/rootfs`。
  3. 保留现有 `files/runtime/rootfs`（Ubuntu 24.04）不覆盖；失败清理 staging。
- 后果：安装失败不影响当前可用系统；升级路径后续复用同一机制。

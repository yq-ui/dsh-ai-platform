# ADR-001 Linux 双运行模式（PRoot / Root CHROOT）

- 状态：已采纳（2026-12-14）
- 背景：规划第五章要求优先 Root CHROOT、无 Root 保留 PRoot，并可自动检测与降级。
- 决策：
  1. 保留现有 PRoot 为无 Root 与默认兼容模式。
  2. Root 模式经独立 Root Helper 启动 chroot；仅在探测到 `unshare -m` 成功且满足隔离条件时启用“完整隔离”标记，否则提供受限 CHROOT 显式选项并标注非完整隔离。
  3. 任何隔离条件不满足时默认自动降级 PRoot，状态如实显示原因码。
  4. 设备实测：Android 16 上 `unshare -m` 成功、`unshare -p/-U` 失败，因此本机默认 PRoot、CHROOT 受限。
- 后果：`runtime/linux/runtime-policy.mjs` 的 `chooseMode` 是唯一模式判定入口；Dart/Kotlin 不另写判定规则。

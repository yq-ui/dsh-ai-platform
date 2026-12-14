# 安全说明

- Root Helper 通过 `su -c app_process` 启动固定服务，仅允许 `probe` 与 `exec`（rootfs 必须在应用私有目录，禁止 `..`）。
- 不执行 `setenforce 0`，不修改 system/vendor/boot/recovery。
- 默认不挂载共享存储与块设备；Linux 数据只在 `files/linux/`。
- 密钥沿用现有加密存储；日志脱敏。
- CHROOT 隔离条件不满足时自动降级 PRoot 并如实显示。

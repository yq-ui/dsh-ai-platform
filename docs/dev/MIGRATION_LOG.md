# 迁移记录

- 本工程为 DSH Go 扩展，不改数据库结构。
- Linux 数据根 `files/linux/`；现有 `files/runtime/rootfs`（Ubuntu 24.04）保持不变，不迁移不覆盖。
- Debian 13 安装使用独立 staging 与目标目录，不动既有运行时。

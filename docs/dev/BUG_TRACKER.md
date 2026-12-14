# BUG TRACKER

| ID | 状态 | 描述 | 处理 |
|---|---|---|---|
| B1 | 已修 | 上游 `runtime/linux` 测试中 `linux.exec` 参数校验缺 command 校验 | 已加 |
| B2 | 已修 | rootfs 审计未校验符号链接越界 | `safe_link_target` 已加并有测试 |
| B3 | 已修 | CI 首次构建 runtime 失败：proot `5.1.107.102` 404 | 升级 `5.1.107.105` |
| B4 | 已修 | CI Maven 429 | 加 Gradle 阿里云镜像 init 脚本 |
| B5 | 已修 | release 发布步骤 `GH_REPO` 指旧 mirror 仓库 | 改本仓库 |
| B6 | 已修 | `settings_screen.dart` 新 tile 的 `title` 用了 Widget | 改为 String |

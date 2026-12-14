# 构建报告

- 源仓库：`yq-ui/dsh-ai-platform`（非 fork，Actions 可用）
- 工作流：`.github/workflows/build-apk.yml`（自包含：Flutter 3.47.7、Maven 阿里云镜像 init、runtime 构建、side debug arm64、release 发布）
- 已知修复：proot 升 5.1.107.105；Gradle 插件仓库重定向；`GH_REPO` 指向本仓库
- 产物：`apk-20261214-49301936979/app-arm64-debug.apk`（375,546,662 字节）
- 本轮新增代码已推送（待构建验证）：完整工具目录、MCP 平台工具、团队适配器、桌面/软件/快照页面

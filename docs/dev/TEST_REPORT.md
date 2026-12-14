# 测试报告（持续更新）

## 本机自动化

| 命令 | 结果 |
|---|---|
| `node --test runtime/linux/*.test.mjs runtime/mcp/*.test.mjs runtime/teams/*.test.mjs runtime/agents/*.test.mjs` | 110 项通过，0 失败 |
| `python3 tools/test_rootfs_audit.py` | 5 项通过 |
| `python3 -I tools/rootfs_audit.py debian_13_rootfs.tar.xz --expected-sha256 13e29f60...6803` | archive checks passed；来源未认证 |

## 云端构建

| run | 结果 |
|---|---|
| 49301936979 | runtime 构建成功；`build side debug arm64` 成功；产物 375 MB（Linux Kotlin/Dart 首次编译通过） |

## 真机（规划 15.1–15.5）

尚未执行，逐项待验证。已知设备能力：Android 16 arm64、root uid=0、SELinux Enforcing、`unshare -m` 可用、PID/user ns 不可用。

- [ ] Debian 13 RootFS 安装与校验
- [ ] PRoot 模式运行
- [ ] CHROOT 受限模式/降级
- [ ] APT 安装、Python/GCC/Git/Node
- [ ] XFCE 启动与输入
- [ ] Box64
- [ ] MCP 工具调用
- [ ] BOT 团队
- [ ] 回归（聊天/模型/插件/Skill/手机操控/远程）

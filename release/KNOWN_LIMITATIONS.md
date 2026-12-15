# 已知限制

1. 完整 Debian 13 rootfs 不随 APK 打包，需在工作台从 `debian_13_rootfs.tar.xz` 安装一次（校验 SHA-256、大小、Debian 13、arm64 加载器与关键文件后原子切换）。
2. CHROOT 模式要求 root、mount/PID/user namespace 与 chroot 内 `/proc`、`/dev/null` 都可用；任一项不满足自动退回 PRoot。PRoot 提供完整 Debian 用户空间，但不是内核级隔离。
3. 桌面是 Xvfb 截图流 + xdotool 注入，不是原生 X11 嵌入；客体需先联网安装 xfce4/xvfb/xdotool/imagemagick 等包。
4. 客体里的 systemd 不作为 init 启动，服务不由 systemd 管理；apt、systemd 单元文件与完整用户空间可用。
5. Box64 仍是工作台手动「安装 Box64」到客体；未接线自动运行 Windows 程序的入口。
6. 团队/智能体：原生编排可用；CrewAI、CAMEL 适配器需在客体里另装对应运行时。
7. 工作台、完整 Linux 安装、CHROOT 会话与桌面流在真机上尚未完成端到端验证（手机操控通道曾被中断提示锁定）。
8. CI 里 `downloads` HTTP 断言与 phone 测试 fixture 中止是长期存在的失败项，与本项目 Linux 改动无关。

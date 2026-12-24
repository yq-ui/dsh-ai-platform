# 已知限制

1. 完整 Debian 13 rootfs（242,424,776 字节，已预装 XFCE/Xvfb/xdotool/ImageMagick/procps/中文字体）已打在 APK 里，进入工作台/桌面时自动解压；手动归档安装移入高级选项作兜底。APK 因此增加约 242 MB。
2. CHROOT 模式要求 root、mount/PID/user namespace 与 chroot 内 `/proc`、`/dev/null` 都可用；任一项不满足自动退回 PRoot。PRoot 提供完整 Debian 用户空间，但不是内核级隔离。
3. 桌面是 Xvfb 截图流 + xdotool 注入，不是原生 X11 嵌入；XFCE、Xvfb、xdotool、ImageMagick 已随完整版 rootfs 内置，进入 Linux 桌面页会自动准备完整版、启动会话与 XFCE，无需联网 apt；只有旧 rootfs 缺少组件时才走 apt 兜底。
4. 客体里的 systemd 不作为 init 启动，服务不由 systemd 管理；apt、systemd 单元文件与完整用户空间可用。原生版会话使用 App 自带 Ubuntu rootfs，改动它可能影响 DSH 引擎。
5. Box64 仍是工作台手动「安装 Box64」到客体；未接线自动运行 Windows 程序的入口。
6. 团队/智能体：原生编排可用；CrewAI、CAMEL 适配器需在客体里另装对应运行时。
7. 内置的 22 个 Cordis 插件与 5 个 dsh-go 原生插件按用户当前运行环境已装版本打包，其余 extras 插件在打包时移除；部分插件为 DSH 0.2.x 编写，bake 时按 `runtime/build-runtime.sh` 的 `DSH_VERSION`（当前 0.3.0-rc.2）为全部保留插件写入 profile 的 compatibility.json 版本豁免，若某个插件在 0.3 API 下运行失败只能在真机排查。
8. 内置技能 388 个（宿主 389 个，site-login-playbook 的 SKILL.md 是悬空软链被跳过）。
9. 工作台、完整 Linux 安装、CHROOT 会话与桌面流在真机上尚未完成端到端验证（手机操控通道曾被中断提示锁定）。桌面已修复 Debian 13 ImageMagick 7 无 `/usr/bin/import` 的误判、PRoot `--kill-on-exit` 杀后台桌面进程的问题；就绪检测改由客体内 watcher 写标记，失败会显示 XFCE/Xvfb 日志。
10. CI 里 `downloads` HTTP 断言、`Generated files` 与 phone 测试 fixture 中止是长期存在的失败项，与本项目 Linux 改动无关。

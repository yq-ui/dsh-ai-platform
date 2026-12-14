# 图形审计（Phase 0）

## 现状

- 主工程没有 Android 上的 Linux 桌面/X11 实现；`app/lib/ui/engine/linux_section.dart` 仅 iOS Alpine 参考页面。
- 参考工程：
  - `fluxlinux-main`：Android Kotlin/Compose；`terminal-emulator`、`termux-x11` 模块被 Gradle include；X11 原生组件依赖 termux-packages 子模块/外部构建；appId 与 bootstrap 绑定。
  - `magicdesk-main`：Android Java/C++；`x11-runtime`、`terminal-runtime` 为 Android library（API 34+）；`native/shroot`、`magicdesk-x11`、`shrootkit` 为子模块，当前为空；README 明确同 UID 下 Linux 不是不可信代码隔离边界。

## 规划要求

- 第一版优先：XFCE4 + X11 + Xwayland（后续）、PulseAudio、Mesa、设备 GPU 驱动、字体与中文输入法。
- 统一管理 `DISPLAY`、`WAYLAND_DISPLAY`、`XDG_RUNTIME_DIR`、`DBUS_SESSION_BUS_ADDRESS`、`XKB`、图形服务进程、音频连接、应用窗口。
- 独立窗口不得与完整桌面重复启动图形服务。
- GPU：识别 Adreno/Mali/PowerVR；Turnip/VirGL/Zink 不盲目加载；不兼容回退软件渲染并写日志。

## 实施要点

- 客体内用 APT 安装 XFCE4 与 X11 组件（不预置进包）；Android 侧移植 X11 Surface 模块（x11-runtime 或 termux-x11），Flutter 以 AndroidView 渲染。
- 先做完整 XFCE 桌面，再考虑独立应用窗口；图形服务只允许一个实例。

# ADR-009 Linux 桌面显示：Xvfb 截屏流替代 X11 原生嵌入

- 状态：已采纳（2026-12-15）
- 背景：规划第六章要求 Linux 桌面显示在 APK 内。参考工程 fluxlinux 的 `termux-x11` 原生依赖包含 16 个外部子模块（xserver、pixman、libx11、xorgproto 等），当前快照中为空目录，需额外拉取子模块并接入 NDK 29、bison、patch 才能构建，风险高且不满足“立即交付可用桌面”。
- 决策：
  1. 客体用 `Xvfb :0` 提供无头 X 服务并启动 XFCE（`startxfce4`）。
  2. 宿主通过 `import -window root` 截图（JPEG）读取客体 rootfs 内 `/tmp/dsh-frame.jpg`，经 MethodChannel 返回字节，Flutter 以 `Image.memory` 轮询显示（约 2.5fps）。
  3. 触摸坐标按 1280x720 缩放后经 `xdotool mousemove/click` 注入；文本经 `xdotool type` 注入。
  4. 依赖包由 `runtime/linux/guest-packages.sh` 安装：xfce4、xvfb、xdotool、imagemagick、中文字体等。
- 影响：不引入 NDK/X11 原生模块，不依赖外部子模块；帧率与输入延迟高于原生 X11 嵌入，作为后续升级项记录在 KNOWN_LIMITATIONS.md。

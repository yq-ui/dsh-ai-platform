#!/bin/bash
# 在 Debian 客体内安装 XFCE/X11 桌面与中文支持所需的软件包。
# 由宿主在会话中执行（如：/bin/bash /root/guest-packages.sh）；需要网络。
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
PKGS=(
  xfce4 xfce4-terminal dbus-x11 xauth x11-utils x11-xserver-utils
  xvfb xdotool imagemagick
  fontconfig fonts-noto-cjk mesa-utils pulseaudio
)
apt-get update
apt-get install -y --no-install-recommends "${PKGS[@]}"
echo "guest desktop packages installed"

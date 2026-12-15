/// 客体里跑 XFCE 桌面所需的包，和 runtime/linux/guest-packages.sh 保持一致。
const desktopPackages = <String>[
  'xfce4', 'xfce4-terminal', 'dbus-x11', 'xauth', 'x11-utils', 'x11-xserver-utils',
  'xvfb', 'xdotool', 'imagemagick', 'fontconfig', 'fonts-noto-cjk', 'mesa-utils', 'pulseaudio',
];

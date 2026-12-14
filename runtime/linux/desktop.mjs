/**
 * Linux 图形桌面：统一环境变量与 XFCE/X11 启动参数，GPU 识别与软件渲染回退。
 * 进程启动由 Android 侧会话执行；这里只产出参数与判定。
 */
export const DISPLAY_DEFAULT = ':0';

export function desktopEnvironment({ rootfs, display = DISPLAY_DEFAULT, layout = 'us' }) {
  if (typeof rootfs !== 'string' || !rootfs.startsWith('/')) throw new TypeError('rootfs must be absolute');
  if (!/^:[0-9]{1,2}$/.test(display)) throw new TypeError('display must look like :0');
  return {
    DISPLAY: display,
    XDG_RUNTIME_DIR: '/run/user/0',
    DBUS_SESSION_BUS_ADDRESS: `unix:path=/run/user/0/bus`,
    XKB_DEFAULT_LAYOUT: layout,
    HOME: '/root',
    LANG: 'C.UTF-8',
  };
}

/** XFCE 启动命令（在客体内运行）。 */
export function desktopStartCommand({ display = DISPLAY_DEFAULT } = {}) {
  if (!/^:[0-9]{1,2}$/.test(display)) throw new TypeError('display must look like :0');
  return `export DISPLAY=${display}; export XDG_RUNTIME_DIR=/run/user/0; ` +
    `dbus-launch --exit-with-session startxfce4`;
}

/** 根据设备 GPU 标识选择渲染模式；不兼容时回退软件渲染。 */
export function chooseRenderer(gpuInfo) {
  const text = String(gpuInfo ?? '').toLowerCase();
  if (!text) return { renderer: 'software', reason: 'gpu_unknown', env: { LIBGL_ALWAYS_SOFTWARE: '1' } };
  if (text.includes('adreno')) return { renderer: 'adreno', reason: 'matched_adreno', env: {} };
  if (text.includes('mali')) return { renderer: 'mali', reason: 'matched_mali', env: {} };
  if (text.includes('powervr')) return { renderer: 'powervr', reason: 'matched_powervr', env: {} };
  return { renderer: 'software', reason: 'gpu_unrecognized', env: { LIBGL_ALWAYS_SOFTWARE: '1' } };
}

/** 停止图形桌面（只结束桌面会话进程，不杀其它进程）。 */
export function desktopStopCommand() {
  return 'pkill -f startxfce4 2>/dev/null; pkill -f xfce4-session 2>/dev/null; true';
}

/** 从探测输出解析桌面状态：进程存在与 DISPLAY 是否已设置。 */
export function parseDesktopState({ processes = '', display = '' } = {}) {
  const hasXfce = /xfce4-session|xfce4-panel|xfwm4/.test(String(processes));
  const normalized = String(display || '').trim();
  return {
    running: hasXfce && normalized.startsWith(':'),
    display: normalized.startsWith(':') ? normalized : null,
    hasXfce,
  };
}

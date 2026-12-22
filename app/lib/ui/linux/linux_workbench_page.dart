import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../linux/linux_state.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'linux_desktop_page.dart';
import 'linux_graphics_settings_page.dart';
import 'linux_logs_page.dart';
import 'linux_permissions_page.dart';
import 'linux_snapshot_page.dart';
import 'linux_software_page.dart';

/// Linux 工作台：顶部一眼看清当前跑的是不是完整版 Debian 13；
/// 一个按钮自动完成解压、起会话，其他功能分按钮直接进。
class LinuxWorkbenchPage extends ConsumerStatefulWidget {
  const LinuxWorkbenchPage({super.key});

  @override
  ConsumerState<LinuxWorkbenchPage> createState() => _LinuxWorkbenchPageState();
}

class _LinuxWorkbenchPageState extends ConsumerState<LinuxWorkbenchPage> {
  final _command = TextEditingController();
  final _archive = TextEditingController();
  Timer? _poll;
  double? _ratio;
  bool _advanced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_autoPrepare());
    });
  }

  /// 进入页面即自动准备完整版：已有完整版会话直接复用，否则自动解压/起会话，
  /// 不再要求用户点按钮；root 能力探测放到后台，不挡住启动。失败原因留在 error 里。
  Future<void> _autoPrepare() async {
    final controller = ref.read(linuxProvider.notifier);
    if (ref.read(linuxProvider).installing) {
      // 首页预热/其他页面已经启动：等待同一个 Future，同时把解压百分比显示出来。
      await _withProgress(() => controller.ensureFull());
    } else {
      await controller.loadInfo();
      if (!mounted) return;
      if (ref.read(linuxProvider).session == null) {
        await _startFull();
        if (!mounted) return;
      }
    }
    unawaited(controller.loadCapabilities());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _command.dispose();
    _archive.dispose();
    super.dispose();
  }

  /// 解压/启动期间轮询进度，按钮变灰，避免重复点。
  Future<T> _withProgress<T>(Future<T> Function() action) async {
    _poll?.cancel();
    // 停止后仍在飞行的 installProgress 回调不能把 _ratio 再写回来，
    // 否则操作结束后进度条会永远停在屏幕上（看起来一直“正在解压”）。
    var active = true;
    _poll = Timer.periodic(const Duration(milliseconds: 600), (_) async {
      try {
        final r = await ref.read(linuxBridgeProvider).installProgress();
        final read = r['read'];
        final total = r['total'];
        if (active && mounted && read is num && total is num && total > 0) {
          setState(() => _ratio = read / total);
        }
      } catch (_) {
        // 进度只用于显示，读不到不影响启动。
      }
    });
    try {
      return await action();
    } finally {
      active = false;
      _poll?.cancel();
      _poll = null;
      if (mounted) setState(() => _ratio = null);
    }
  }

  Future<void> _startFull() async {
    await _withProgress(() => ref.read(linuxProvider.notifier).startFull());
    if (!mounted) return;
    final v = ref.read(linuxProvider);
    if (v.error == null && v.session != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已进入完整版：${v.activeOs.isEmpty ? 'Debian 13' : v.activeOs}',
          ),
        ),
      );
    }
  }

  Future<void> _startNative() async {
    await ref.read(linuxProvider.notifier).startNative();
    if (!mounted) return;
    final v = ref.read(linuxProvider);
    if (v.error == null && v.session != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已进入原生版：${v.activeOs.isEmpty ? 'Ubuntu 24.04' : v.activeOs}',
          ),
        ),
      );
    }
  }

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(linuxProvider);
    final controller = ref.read(linuxProvider.notifier);
    final caps = view.capabilities;
    final active = view.session != null;
    final preparing = view.installing && !active;
    final scheme = Theme.of(context).colorScheme;

    final en = AppLocale.isEnglish;
    return AppPage.list(
      title: en ? 'Linux workspace' : 'Linux 工作台',
      actions: [
        GlassIconButton(
          tooltip: en ? 'Refresh' : '刷新',
          onPressed: view.busy ? null : () => unawaited(_autoPrepare()),
          icon: AppIcons.refresh,
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          if (view.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(view.error!, style: TextStyle(color: scheme.error)),
            ),
          SettingsSection(
            title: en ? 'Current system' : '当前系统',
            margin: const EdgeInsets.only(bottom: 16),
            children: [Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: active
                              ? Colors.green
                              : (preparing ? Colors.orange : scheme.outline),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          active
                              ? (view.activeFull
                                    ? '完整版 · Debian 13'
                                    : '原生版 · Ubuntu 24.04')
                              : (preparing ? '正在准备完整版 Debian 13…' : '未启动'),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    active
                        ? '运行中（${view.activeMode.isEmpty ? 'proot' : view.activeMode}）· 完整版标识：${view.activeFull ? '是' : '否'}'
                        : (preparing
                              ? '正在后台自动准备：解压内置 rootfs 并启动会话，完成后直接可用，无需任何点击。'
                              : '进入此页面会自动准备并启动完整版 Linux；首次会解压内置 rootfs，完成后直接可用。'),
                  ),
                  if (view.activeOs.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText('系统标识：${view.activeOs}'),
                  ],
                  if (view.installing || _ratio != null) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: _ratio),
                    const SizedBox(height: 4),
                    Text(
                      _ratio == null
                          ? '正在解压内置 Debian 13…'
                          : '正在解压内置 Debian 13… ${(_ratio! * 100).round()}%',
                    ),
                  ],
                ],
              ),
            )],
          ),
          FilledButton.icon(
            onPressed: view.busy || (active && view.activeFull)
                ? null
                : () => unawaited(_startFull()),
            icon: const Icon(AppIcons.terminal),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                active && view.activeFull
                    ? '完整版 Linux 已就绪'
                    : (view.busy && view.installing
                          ? '正在准备完整版…'
                          : '一键启动完整版 Linux（Debian 13）'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: view.busy ? null : () => unawaited(_startNative()),
            child: const Text('用原生版（App 自带 Ubuntu，不含桌面）'),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '没有 root 也能用完整版：自动退回 PRoot，功能一样，只是隔离方式不同。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 16),
            ],
          ),
        ),
        SettingsSection(
          title: en ? 'Tools' : '其他功能',
          children: [
            SettingsTile(
              icon: AppIcons.computer,
              title: en ? 'Linux desktop' : 'Linux 桌面',
              onTap: () => _open(const LinuxDesktopPage()),
            ),
            SettingsTile(
              icon: AppIcons.plugin,
              title: en ? 'Software' : '软件中心',
              onTap: () => _open(const LinuxSoftwarePage()),
            ),
            SettingsTile(
              icon: AppIcons.image,
              title: en ? 'Graphics' : '图形设置',
              onTap: () => _open(const LinuxGraphicsSettingsPage()),
            ),
            SettingsTile(
              icon: AppIcons.document,
              title: en ? 'Logs' : '日志',
              onTap: () => _open(const LinuxLogsPage()),
            ),
            SettingsTile(
              icon: AppIcons.systemAccess,
              title: en ? 'Permissions' : '权限',
              onTap: () => _open(const LinuxPermissionsPage()),
            ),
            SettingsTile(
              icon: AppIcons.archive,
              title: en ? 'Snapshots' : '快照',
              onTap: () => _open(const LinuxSnapshotPage()),
            ),
          ],
        ),
          _Section(
            title: en ? 'Run a command' : '执行命令',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _command,
                        decoration: const InputDecoration(
                          labelText: '在完整版 Linux 里执行的命令',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: view.session == null
                          ? null
                          : () async {
                              final cmd = _command.text.trim();
                              if (cmd.isEmpty) return;
                              await controller.exec(cmd);
                            },
                      child: const Text('执行'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (view.output.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    color: scheme.surfaceContainerHighest,
                    child: SelectableText(view.output),
                  ),
              ],
            ),
          ),
          _Section(
            title: en ? 'Device capabilities and advanced options' : '设备能力与高级选项',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() => _advanced = !_advanced),
                  child: Text(_advanced ? '收起' : '展开诊断与手动选项'),
                ),
                if (_advanced) ...[
                  const SizedBox(height: 8),
                  _Row(
                    'Root',
                    caps == null ? '—' : (caps.rootAvailable ? '可用' : '不可用'),
                  ),
                  _Row(
                    'Root 通道',
                    caps == null || caps.rootChannel.isEmpty
                        ? '—'
                        : caps.rootChannel,
                  ),
                  _Row(
                    'SELinux',
                    caps == null
                        ? '—'
                        : (caps.selinuxEnforcing ? 'Enforcing' : '未强制'),
                  ),
                  _Row(
                    'Mount namespace',
                    caps == null
                        ? '—'
                        : (caps.mountNamespaceIsolated ? '可用' : '不可用'),
                  ),
                  _Row(
                    'PID namespace',
                    caps == null
                        ? '—'
                        : (caps.pidNamespaceAvailable ? '可用' : '不可用'),
                  ),
                  _Row(
                    'User namespace',
                    caps == null
                        ? '—'
                        : (caps.userNamespaceAvailable ? '可用' : '不可用'),
                  ),
                  _Row(
                    'CHROOT 可执行',
                    caps == null ? '—' : (caps.chrootExecWorks ? '是' : '否'),
                  ),
                  _Row('推荐模式', caps?.selectedMode ?? '—'),
                  if (caps != null && caps.rootError.isNotEmpty)
                    _Row('Root 探测错误', caps.rootError),
                  if (caps != null && caps.rootAttempts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SelectableText(
                        caps.rootAttempts,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: view.busy
                        ? null
                        : () => unawaited(controller.refreshCapabilities()),
                    child: const Text('刷新 Root 检测（重试全部通道）'),
                  ),
                  _Row(
                    '会话',
                    view.session == null
                        ? '未启动'
                        : '${view.session!.id} (${view.session!.mode})',
                  ),
                  if (view.session != null)
                    OutlinedButton(
                      onPressed: view.busy
                          ? null
                          : () => unawaited(controller.stop()),
                      child: const Text('停止会话'),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    '手动安装归档（只有诊断时用，正常用上面的一键启动）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _archive,
                          decoration: const InputDecoration(
                            labelText: 'debian_13_rootfs.tar.xz 路径',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: view.busy
                            ? null
                            : () {
                                const known = [
                                  '/storage/emulated/0/Download/debian_13_rootfs.tar.xz',
                                  '/storage/emulated/0/MT2/ding智能开发/debian_13_rootfs.tar.xz',
                                ];
                                for (final path in known) {
                                  if (File(path).existsSync()) {
                                    _archive.text = path;
                                    return;
                                  }
                                }
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      '没有找到 debian_13_rootfs.tar.xz，请手动填写完整路径',
                                    ),
                                  ),
                                );
                              },
                        child: const Text('自动查找'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  FilledButton.tonal(
                    onPressed: view.busy
                        ? null
                        : () async {
                            final path = _archive.text.trim();
                            if (path.isEmpty) return;
                            final r = await _withProgress(() async {
                              final res = await ref
                                  .read(linuxBridgeProvider)
                                  .installRootfs(path);
                              await controller.initPage();
                              return res;
                            });
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    r['ok'] == true
                                        ? 'Debian 13 已安装'
                                        : '安装失败：${r['code']}',
                                  ),
                                ),
                              );
                            }
                          },
                    child: const Text('手动安装'),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: view.session == null
                        ? null
                        : () async {
                            final r = await ref
                                .read(linuxBridgeProvider)
                                .installBox64();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    r['ok'] == true
                                        ? 'Box64 已安装到客体'
                                        : 'Box64 安装失败：${r['code']}',
                                  ),
                                ),
                              );
                            }
                          },
                    child: const Text('安装 Box64'),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: title,
    children: [Padding(padding: const EdgeInsets.all(16), child: child)],
  );
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(width: 140, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

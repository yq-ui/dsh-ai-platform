import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../linux/linux_state.dart';
import '../theme/app_icons.dart';
import 'linux_desktop_page.dart';
import 'linux_graphics_settings_page.dart';
import 'linux_logs_page.dart';
import 'linux_permissions_page.dart';
import 'linux_snapshot_page.dart';
import 'linux_software_page.dart';

/// Linux 工作台：能力探测、Debian RootFS 安装状态、会话启停与命令执行。
class LinuxWorkbenchPage extends ConsumerStatefulWidget {
  const LinuxWorkbenchPage({super.key});

  @override
  ConsumerState<LinuxWorkbenchPage> createState() => _LinuxWorkbenchPageState();
}

class _LinuxWorkbenchPageState extends ConsumerState<LinuxWorkbenchPage> {
  final _command = TextEditingController();
  final _archive = TextEditingController();
  StreamSubscription<Map<Object?, Object?>>? _progress;
  double? _ratio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(linuxProvider.notifier).ensureSystem());
      _progress = ref.read(linuxBridgeProvider).progress().listen((event) {
        if (event['event'] != 'installProgress') return;
        final read = event['read'];
        final total = event['total'];
        if (read is num && total is num && total > 0 && mounted) {
          setState(() => _ratio = read / total);
        }
      });
    });
  }

  @override
  void dispose() {
    _progress?.cancel();
    _command.dispose();
    _archive.dispose();
    super.dispose();
  }

  /// 用户已放在手机上的 Debian 13 归档，常见位置逐个看一眼。
  static const _knownArchives = [
    '/storage/emulated/0/Download/debian_13_rootfs.tar.xz',
    '/storage/emulated/0/MT2/ding智能开发/debian_13_rootfs.tar.xz',
  ];

  void _findArchive() {
    for (final path in _knownArchives) {
      if (File(path).existsSync()) {
        _archive.text = path;
        return;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('没有在常见位置找到 debian_13_rootfs.tar.xz，请手动填写完整路径'),
      ));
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Linux 工作台'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: view.busy ? null : () => unawaited(controller.ensureSystem()),
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (view.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(view.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          _Section(
            title: '系统版本',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'native', label: Text('原生版')),
                    ButtonSegment(value: 'full', label: Text('完整版')),
                  ],
                  selected: {view.system},
                  onSelectionChanged: view.busy
                      ? null
                      : (selection) => unawaited(controller.selectSystem(selection.first)),
                ),
                const SizedBox(height: 8),
                Text(
                  view.system == 'native'
                      ? '原生版：App 自带的 Ubuntu 24.04，DSH 引擎就在里面跑；不含桌面组件。'
                      : '完整版：内置 Debian 13（trixie），首次打开自动解压安装，systemd、apt、sudo 都在。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (view.installing)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(value: _ratio),
                        const SizedBox(height: 4),
                        Text(_ratio == null
                            ? '正在解压内置 Debian 13…'
                            : '正在解压内置 Debian 13… ${(_ratio! * 100).round()}%'),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _Section(
            title: '设备能力',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row('Root', caps == null ? '—' : (caps.rootAvailable ? '可用' : '不可用')),
                _Row('Root 通道', caps == null || caps.rootChannel.isEmpty ? '—' : caps.rootChannel),
                _Row('SELinux', caps == null ? '—' : (caps.selinuxEnforcing ? 'Enforcing' : '未强制')),
                _Row('Mount namespace', caps == null ? '—' : (caps.mountNamespaceIsolated ? '可用' : '不可用')),
                _Row('PID namespace', caps == null ? '—' : (caps.pidNamespaceAvailable ? '可用' : '不可用')),
                _Row('User namespace', caps == null ? '—' : (caps.userNamespaceAvailable ? '可用' : '不可用')),
                _Row('CHROOT 可执行', caps == null ? '—' : (caps.chrootExecWorks ? '是' : '否')),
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
                  onPressed: view.busy ? null : () => unawaited(controller.refreshCapabilities()),
                  child: const Text('刷新 Root 检测（重试全部通道）'),
                ),
              ],
            ),
          ),
          _Section(
            title: '完整版 · Debian 13',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row('状态', view.rootfs == null ? '—' : (view.rootfs!.installed ? '已安装 ${view.rootfs!.version ?? ''}' : '未安装')),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _archive,
                        decoration: const InputDecoration(
                          labelText: 'RootFS 归档路径（.tar.xz）',
                          hintText: '/sdcard/.../debian_13_rootfs.tar.xz',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: view.busy ? null : () async {
                        final path = _archive.text.trim();
                        if (path.isEmpty) return;
                        final r = await ref.read(linuxBridgeProvider).installRootfs(path);
                        await controller.refresh();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(r['ok'] == true ? 'Debian 13 已安装' : '安装失败：${r['code']}'),
                          ));
                        }
                      },
                      child: const Text('手动安装'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: view.busy ? null : _findArchive,
                      child: const Text('自动查找'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _Section(
            title: '进入完整系统',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(onPressed: () => _open(const LinuxDesktopPage()), child: const Text('Linux 桌面')),
                OutlinedButton(onPressed: () => _open(const LinuxSoftwarePage()), child: const Text('软件中心')),
                OutlinedButton(onPressed: () => _open(const LinuxGraphicsSettingsPage()), child: const Text('图形设置')),
                OutlinedButton(onPressed: () => _open(const LinuxLogsPage()), child: const Text('日志')),
                OutlinedButton(onPressed: () => _open(const LinuxPermissionsPage()), child: const Text('权限')),
                OutlinedButton(onPressed: () => _open(const LinuxSnapshotPage()), child: const Text('快照')),
              ],
            ),
          ),
          _Section(
            title: 'Linux 会话',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row('会话', view.session == null ? '未启动' : '${view.session!.id} (${view.session!.mode})'),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: view.busy ? null : () => unawaited(controller.start()),
                      child: const Text('启动会话'),
                    ),
                    OutlinedButton(
                      onPressed: view.busy ? null : () async {
                        final r = await ref.read(linuxBridgeProvider).installBox64();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(r['ok'] == true ? 'Box64 已安装到客体' : 'Box64 安装失败：${r['code']}'),
                          ));
                        }
                      },
                      child: const Text('安装 Box64'),
                    ),
                    OutlinedButton(
                      onPressed: view.session == null ? null : () => unawaited(controller.stop()),
                      child: const Text('停止'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _Section(
            title: '执行命令',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _command,
                        decoration: const InputDecoration(labelText: '命令'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: view.session == null ? null : () async {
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
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: SelectableText(view.output),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        child,
      ],
    ),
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

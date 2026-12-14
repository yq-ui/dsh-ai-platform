import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../linux/linux_state.dart';
import '../theme/app_icons.dart';

/// Linux 工作台：能力探测、Debian RootFS 安装状态、会话启停与命令执行。
class LinuxWorkbenchPage extends ConsumerStatefulWidget {
  const LinuxWorkbenchPage({super.key});

  @override
  ConsumerState<LinuxWorkbenchPage> createState() => _LinuxWorkbenchPageState();
}

class _LinuxWorkbenchPageState extends ConsumerState<LinuxWorkbenchPage> {
  final _command = TextEditingController();
  final _archive = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(linuxProvider.notifier).refresh());
    });
  }

  @override
  void dispose() {
    _command.dispose();
    _archive.dispose();
    super.dispose();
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
            onPressed: view.busy ? null : () => unawaited(controller.refresh()),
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
            title: '设备能力',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row('Root', caps == null ? '—' : (caps.rootAvailable ? '可用' : '不可用')),
                _Row('SELinux', caps == null ? '—' : (caps.selinuxEnforcing ? 'Enforcing' : '未强制')),
                _Row('Mount namespace', caps == null ? '—' : (caps.mountNamespaceIsolated ? '可用' : '不可用')),
                _Row('PID namespace', caps == null ? '—' : (caps.pidNamespaceAvailable ? '可用' : '不可用')),
                _Row('User namespace', caps == null ? '—' : (caps.userNamespaceAvailable ? '可用' : '不可用')),
                _Row('CHROOT 可执行', caps == null ? '—' : (caps.chrootExecWorks ? '是' : '否')),
                _Row('推荐模式', caps?.selectedMode ?? '—'),
              ],
            ),
          ),
          _Section(
            title: 'Debian 13 RootFS',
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
                        await ref.read(linuxBridgeProvider).installRootfs(path);
                        await controller.refresh();
                      },
                      child: const Text('安装'),
                    ),
                  ],
                ),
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

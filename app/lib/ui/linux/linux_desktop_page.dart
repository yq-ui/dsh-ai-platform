import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

class LinuxDesktopPage extends ConsumerStatefulWidget {
  const LinuxDesktopPage({super.key});
  @override
  ConsumerState<LinuxDesktopPage> createState() => _LinuxDesktopPageState();
}

class _LinuxDesktopPageState extends ConsumerState<LinuxDesktopPage> {
  Map<Object?, Object?> _status = const {};
  bool _busy = false;

  Future<void> _call(String action) async {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    setState(() => _busy = true);
    try {
      final r = action == 'status'
          ? await ref.read(linuxBridgeProvider).desktopAction('status', session.id)
          : await ref.read(linuxBridgeProvider).desktopAction(action, session.id);
      if (mounted) setState(() => _status = r);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(linuxProvider).session;
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 桌面')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(session == null ? '请先在 Linux 工作台启动会话' : '会话 ${session.id}'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            FilledButton(onPressed: _busy || session == null ? null : () => _call('start'), child: const Text('启动 XFCE')),
            OutlinedButton(onPressed: _busy || session == null ? null : () => _call('stop'), child: const Text('停止')),
            OutlinedButton(onPressed: _busy || session == null ? null : () => _call('status'), child: const Text('刷新状态')),
          ]),
          const SizedBox(height: 12),
          Text('状态：${_status["running"] == true ? "运行中" : "未运行"}  DISPLAY=${_status["display"] ?? "—"}'),
          const SizedBox(height: 8),
          const Text('X11 画面嵌入需要 Android 侧 X11 Surface 模块；当前页面只控制客体 XFCE 进程。', style: TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

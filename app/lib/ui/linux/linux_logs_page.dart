import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

class LinuxLogsPage extends ConsumerWidget {
  const LinuxLogsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(linuxProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 运行日志')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (view.error != null) Text('错误：${view.error}'),
        SelectableText(view.output.isEmpty ? '（暂无输出）' : view.output),
      ]),
    );
  }
}

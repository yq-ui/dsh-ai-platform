import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

class LinuxGraphicsSettingsPage extends ConsumerWidget {
  const LinuxGraphicsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final caps = ref.watch(linuxProvider).capabilities;
    return Scaffold(
      appBar: AppBar(title: const Text('图形设置')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('设备 ABI：${caps?.abi ?? "—"}'),
        Text('Android：${caps?.androidRelease ?? "—"}'),
        Text('推荐运行模式：${caps?.selectedMode ?? "—"}'),
        const SizedBox(height: 12),
        const Text('图形服务（X11 / Wayland / XFCE）通过 Linux 桌面页面控制。'),
        const Text('GPU 渲染回退：不识别 GPU 时使用 LIBGL_ALWAYS_SOFTWARE=1。'),
      ]),
    );
  }
}

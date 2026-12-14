import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

class LinuxPermissionsPage extends ConsumerWidget {
  const LinuxPermissionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final caps = ref.watch(linuxProvider).capabilities;
    Widget row(String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [SizedBox(width: 160, child: Text(k)), Expanded(child: Text(v))]));
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 权限')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        row('Root 可用', caps?.rootAvailable == true ? '是' : '否'),
        row('SELinux', caps?.selinuxEnforcing == true ? 'Enforcing' : '未强制'),
        row('Mount namespace', caps?.mountNamespaceIsolated == true ? '可用' : '不可用'),
        row('PID namespace', caps?.pidNamespaceAvailable == true ? '可用' : '不可用'),
        row('User namespace', caps?.userNamespaceAvailable == true ? '可用' : '不可用'),
        const SizedBox(height: 12),
        const Text('Root Helper 只允许固定操作（probe / exec），rootfs 必须在应用私有目录；不修改 Android 系统分区。'),
      ]),
    );
  }
}

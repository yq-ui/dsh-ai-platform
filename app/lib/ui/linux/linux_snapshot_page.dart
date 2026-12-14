import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

class LinuxSnapshotPage extends ConsumerStatefulWidget {
  const LinuxSnapshotPage({super.key});
  @override
  ConsumerState<LinuxSnapshotPage> createState() => _LinuxSnapshotPageState();
}

class _LinuxSnapshotPageState extends ConsumerState<LinuxSnapshotPage> {
  final _name = TextEditingController();
  String _msg = '';

  Future<void> _run(bool create) async {
    final session = ref.read(linuxProvider).session;
    final r = await ref.read(linuxBridgeProvider).snapshot(session?.id ?? '', _name.text.trim(), create: create);
    if (mounted) setState(() => _msg = '${r["ok"] == true ? "成功" : "失败：${r["code"]}"}');
  }

  @override
  void dispose() { _name.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 备份与恢复')),
      body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: '快照名')),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          FilledButton(onPressed: () => _run(true), child: const Text('创建快照')),
          OutlinedButton(onPressed: () => _run(false), child: const Text('恢复快照')),
        ]),
        if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg)),
      ])),
    );
  }
}

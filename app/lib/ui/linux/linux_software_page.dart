import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_packages.dart';
import '../../linux/linux_state.dart';

class LinuxSoftwarePage extends ConsumerStatefulWidget {
  const LinuxSoftwarePage({super.key});
  @override
  ConsumerState<LinuxSoftwarePage> createState() => _LinuxSoftwarePageState();
}

class _LinuxSoftwarePageState extends ConsumerState<LinuxSoftwarePage> {
  final _term = TextEditingController();
  final _install = TextEditingController();
  String _output = '';

  Future<void> _run(Future<Map<Object?, Object?>> Function() call) async {
    final r = await call();
    if (!mounted) return;
    final out = '${r["stdout"] ?? ""}'.trim();
    final err = '${r["stderr"] ?? ""}'.trim();
    final code = '${r["code"] ?? ""}'.trim();
    // apt 失败原因在 stderr 或稳定错误码里，不能只看 stdout。
    final parts = [out, err].where((s) => s.isNotEmpty).toList();
    setState(() => _output = parts.isNotEmpty ? parts.join('\n') : code);
  }

  Future<void> _installDesktop(String session) async {
    await _run(() => ref.read(linuxBridgeProvider).packages(session, 'update'));
    await _run(() => ref.read(linuxBridgeProvider).packages(session, 'install', packages: desktopPackages));
  }

  @override
  void dispose() { _term.dispose(); _install.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(linuxProvider).session;
    final bridge = ref.read(linuxBridgeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 软件中心')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (session == null) const Text('请先在 Linux 工作台启动会话'),
        Row(children: [
          Expanded(child: TextField(controller: _term, decoration: const InputDecoration(labelText: '搜索软件包'))),
          const SizedBox(width: 8),
          FilledButton(onPressed: session == null ? null : () => _run(() => bridge.packages(session.id, 'search', term: _term.text)), child: const Text('搜索')),
        ]),
        Row(children: [
          Expanded(child: TextField(controller: _install, decoration: const InputDecoration(labelText: '包名（安装）'))),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: session == null
                ? null
                : () {
                    final names = _install.text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
                    if (names.isEmpty) return;
                    _run(() => bridge.packages(session.id, 'install', packages: names));
                  },
            child: const Text('安装'),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: session == null ? null : () => _run(() => bridge.packages(session.id, 'update')), child: const Text('更新源')),
        ]),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: session == null ? null : () => _installDesktop(session.id),
          child: const Text('一键安装桌面组件（XFCE/Xvfb/xdotool，需联网）'),
        ),
        const SizedBox(height: 12),
        if (_output.isNotEmpty) SelectableText(_output),
      ]),
    );
  }
}

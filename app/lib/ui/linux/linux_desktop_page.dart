import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../linux/linux_state.dart';

/// Linux 桌面：客体 Xvfb + XFCE 的画面轮询显示，触摸点击与文本注入。
class LinuxDesktopPage extends ConsumerStatefulWidget {
  const LinuxDesktopPage({super.key});
  @override
  ConsumerState<LinuxDesktopPage> createState() => _LinuxDesktopPageState();
}

class _LinuxDesktopPageState extends ConsumerState<LinuxDesktopPage> {
  static const _guestWidth = 1280;
  static const _guestHeight = 720;
  Timer? _timer;
  Uint8List? _frame;
  bool _busy = false;
  final _text = TextEditingController();

  Future<void> _call(String action) async {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(linuxBridgeProvider).desktopAction(action, session.id);
      if (action == 'start') _startPolling();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      final session = ref.read(linuxProvider).session;
      if (session == null) return;
      final r = await ref.read(linuxBridgeProvider).desktopFrame(session.id);
      final bytes = r['bytes'];
      if (bytes is Uint8List && mounted) setState(() => _frame = bytes);
    });
  }

  Future<void> _tap(int x, int y) async {
    final session = ref.read(linuxProvider).session;
    if (session == null || _frame == null) return;
    await ref.read(linuxBridgeProvider).desktopTap(session.id, x, y);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(linuxProvider).session;
    return Scaffold(
      appBar: AppBar(title: const Text('Linux 桌面')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(spacing: 8, children: [
              FilledButton(
                onPressed: _busy || session == null ? null : () => _call('start'),
                child: const Text('启动 XFCE'),
              ),
              OutlinedButton(
                onPressed: _busy || session == null ? null : () => _call('stop'),
                child: const Text('停止'),
              ),
            ]),
          ),
          if (session == null)
            const Padding(padding: EdgeInsets.all(16), child: Text('请先在 Linux 工作台启动会话')),
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final frame = _frame;
              if (frame == null) {
                return const Center(child: Text('未收到画面（先启动 XFCE，客体需安装 xvfb、xdotool、imagemagick）'));
              }
              final scale = constraints.maxWidth / _guestWidth;
              final height = _guestHeight * scale;
              return GestureDetector(
                onTapDown: (d) {
                  final x = (d.localPosition.dx / scale).round().clamp(0, _guestWidth - 1);
                  final y = (d.localPosition.dy / scale).round().clamp(0, _guestHeight - 1);
                  _tap(x, y);
                },
                child: SizedBox(
                  width: constraints.maxWidth,
                  height: height,
                  child: Image.memory(frame, fit: BoxFit.fill, gaplessPlayback: true),
                ),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  decoration: const InputDecoration(labelText: '向客体注入文本'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: session == null ? null : () async {
                  await ref.read(linuxBridgeProvider).desktopType(session.id, _text.text);
                  _text.clear();
                },
                child: const Text('发送'),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

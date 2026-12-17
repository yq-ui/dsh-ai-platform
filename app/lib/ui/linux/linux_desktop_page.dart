import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../linux/linux_bridge.dart';
import '../../linux/linux_packages.dart';
import '../../linux/linux_state.dart';

/// Linux 桌面：一键自动准备完整版 Debian + XFCE，画面按截屏流显示，点击/文本经 xdotool 注入。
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
  bool _polling = false;
  int _frameFails = 0;
  String _status = '';
  final _text = TextEditingController();
  String? _captureSession;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_autoEnter());
    });
  }

  /// 进入页面即自动准备好完整版会话与 XFCE，不用再点“一键进入桌面”；
  /// 桌面组件已随完整版 rootfs 内置，正常路径不需要联网安装。
  Future<void> _autoEnter() async {
    if (!ref.read(linuxProvider).installing) {
      await ref.read(linuxProvider.notifier).loadInfo();
      if (!mounted) return;
    }
    await _start();
  }

  /// 一键进入桌面：没有完整版会话就先解压+起会话，缺 XFCE/Xvfb 时用内置组件兜底
  /// （旧 rootfs 才需要 apt 安装），最后启动 XFCE。
  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在准备完整版 Debian 13…';
    });
    // 解压期间同步显示百分比（首页预热进度也能看到）。
    var progressActive = true;
    final progress = Timer.periodic(const Duration(milliseconds: 600), (_) async {
      try {
        final p = await ref.read(linuxBridgeProvider).installProgress();
        final read = p['read'];
        final total = p['total'];
        if (progressActive && mounted && read is num && total is num && total > 0) {
          final pct = (read * 100 / total).round();
          if (pct > 0 && pct < 100) {
            setState(() => _status = '正在解压内置 Debian 13… $pct%');
          }
        }
      } catch (_) {
        // 进度仅用于显示。
      }
    });
    try {
      final controller = ref.read(linuxProvider.notifier);
      final ok = await controller.ensureFull();
      progressActive = false;
      progress.cancel();
      if (!mounted) return;
      if (!ok) {
        final err = ref.read(linuxProvider).error ?? '完整版系统没有就绪';
        setState(() => _status = err);
        return;
      }
      final session = ref.read(linuxProvider).session;
      if (session == null) {
        setState(() => _status = '没有会话，请回 Linux 工作台重试');
        return;
      }
      final bridge = ref.read(linuxBridgeProvider);
      setState(() => _status = '正在启动 XFCE…');
      var r = await bridge.desktopAction('start', session.id);
      if (r['ok'] != true && r['code'] == 'desktop_packages_missing') {
        final missing = '${r['missing'] ?? ''}'.trim();
        if (mounted) {
          setState(
            () => _status =
                '首次进入桌面：正在安装 XFCE、Xvfb、xdotool、ImageMagick 等（约 500 MB，需联网，可能十几分钟）'
                '${missing.isEmpty ? '' : '；缺少：$missing'}…',
          );
        }
        final update = await bridge.packages(session.id, 'update');
        if (!mounted) return;
        if (update['ok'] != true) {
          setState(() => _status = '更新 Debian 软件源失败：${_brief(update)}');
          return;
        }
        final install = await bridge.packages(
          session.id,
          'install',
          packages: desktopPackages,
        );
        if (!mounted) return;
        if (install['ok'] != true) {
          setState(() => _status = '安装桌面组件失败：${_brief(install)}');
          return;
        }
        if (mounted) setState(() => _status = '组件装完，正在启动 XFCE…');
        r = await bridge.desktopAction('start', session.id);
      }
      if (!mounted) return;
      if (r['ok'] == true || r['code'] == 'already_running') {
        // 页面在的时候才开常驻抓帧循环；离开页面 dispose 时停掉，不在后台空转。
        try {
          await bridge.desktopAction('startCapture', session.id);
          if (!mounted) {
            unawaited(bridge.desktopAction('stopCapture', session.id));
            return;
          }
          _captureSession = session.id;
        } catch (_) {
          // 抓帧循环起不来时 frame() 还有单次抓帧兜底，不影响桌面启动。
        }
        if (!mounted) return;
        _startPolling();
        setState(() => _status = '桌面已启动');
      } else {
        final missing = '${r['missing'] ?? ''}'.trim();
        final extra = missing.isEmpty ? '' : '（缺少：$missing）';
        final log = _briefLog('${r['log'] ?? ''}');
        setState(
          () => _status =
              '启动失败：${r['code']}$extra${log.isEmpty ? '' : ' · $log'}',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _status = '启动失败：$e');
    } finally {
      progressActive = false;
      progress.cancel();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// XFCE/Xvfb 日志只保留最后两行，直接显示启动失败原因。
  String _briefLog(String text) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '';
    final tail = lines.sublist(lines.length > 2 ? lines.length - 2 : 0).join(' / ');
    return tail.length > 180 ? '${tail.substring(tail.length - 180)}…' : tail;
  }

  /// 只取 apt 输出最后几行，太长会把界面顶没。
  String _brief(Map<Object?, Object?> r) {
    final err = '${r['stderr'] ?? ''}'.trim();
    final out = '${r['stdout'] ?? ''}'.trim();
    final text = err.isNotEmpty ? err : out;
    final code = '${r['code'] ?? ''}'.trim();
    if (text.isEmpty) return code.isEmpty ? '未知错误' : code;
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final tail = lines
        .sublist(lines.length > 4 ? lines.length - 4 : 0)
        .join(' / ');
    return code.isEmpty ? tail : '$code $tail';
  }

  Future<void> _stop() async {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(linuxBridgeProvider).desktopAction('stop', session.id);
      _captureSession = null;
      _timer?.cancel();
      _timer = null;
      if (mounted) {
        setState(() {
          _frame = null;
          _status = '桌面已停止';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _frameFails = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (_polling) return;
      final session = ref.read(linuxProvider).session;
      if (session == null) return;
      _polling = true;
      try {
        final r = await ref.read(linuxBridgeProvider).desktopFrame(session.id);
        if (!mounted) return;
        final bytes = r['bytes'];
        if (bytes is Uint8List) {
          final recovered = _frameFails > 0;
          _frameFails = 0;
          setState(() {
            _frame = bytes;
            if (recovered) _status = '桌面已启动';
          });
        } else {
          _frameFails += 1;
          if (_frameFails == 8) {
            setState(() => _status = '桌面已启动，但还没截到画面（${r['code'] ?? '无画面'}）');
          }
        }
      } catch (_) {
        _frameFails += 1;
      } finally {
        _polling = false;
      }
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
    final sid = _captureSession;
    _captureSession = null;
    if (sid != null) {
      // 停止常驻抓帧 PRoot；桌面本身保持运行，下次进页面 startCapture 再恢复。
      unawaited(LinuxBridge().desktopAction('stopCapture', sid));
    }
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(linuxProvider);
    final session = view.session;
    final title = view.activeFull
        ? '完整版 Debian 13'
        : (session != null ? '原生版 Ubuntu' : '未准备');

    return Scaffold(
      appBar: AppBar(title: const Text('Linux 桌面')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: _busy ? null : () => unawaited(_start()),
                  child: const Text('一键进入桌面（自动准备系统与 XFCE）'),
                ),
                OutlinedButton(
                  onPressed: _busy || session == null
                      ? null
                      : () => unawaited(_stop()),
                  child: const Text('停止'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text(
                  '当前：$title',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (view.activeOs.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      view.activeOs,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(_status),
            ),
          if (session == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('点上面的按钮即可：会自动解压完整版 Debian 13 并启动 XFCE，不用自己去工作台安装。'),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final frame = _frame;
                if (frame == null) {
                  return Center(
                    child: Text(
                      session == null
                          ? '正在自动准备完整版 Linux 与桌面…'
                          : '正在启动桌面，稍候画出第一帧…（XFCE、Xvfb、xdotool、ImageMagick 已内置）',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                // 画面按 16:9 等比缩放并居中；横屏/分屏时受高度约束，不再溢出。
                final scale = (constraints.maxWidth / _guestWidth)
                    .clamp(0.0, constraints.maxHeight / _guestHeight)
                    .toDouble();
                return Center(
                  child: GestureDetector(
                    onTapDown: (d) {
                      final x = (d.localPosition.dx / scale).round().clamp(
                        0,
                        _guestWidth - 1,
                      );
                      final y = (d.localPosition.dy / scale).round().clamp(
                        0,
                        _guestHeight - 1,
                      );
                      _tap(x, y);
                    },
                    child: SizedBox(
                      width: _guestWidth * scale,
                      height: _guestHeight * scale,
                      child: Image.memory(
                        frame,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    decoration: const InputDecoration(labelText: '向桌面注入文本'),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: session == null
                      ? null
                      : () async {
                          await ref
                              .read(linuxBridgeProvider)
                              .desktopType(session.id, _text.text);
                          _text.clear();
                        },
                  child: const Text('发送'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

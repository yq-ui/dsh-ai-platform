import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../linux/linux_bridge.dart';
import '../../linux/linux_packages.dart';
import '../../linux/linux_state.dart';
import '../theme/app_icons.dart';

/// Linux 桌面：自动准备完整版 Debian + XFCE，画面按截屏流显示；
/// 下方提供「键盘」「鼠标」工具栏，输入经 xdotool 注入（FIFO 常驻循环，不每次重启 PRoot）。
class LinuxDesktopPage extends ConsumerStatefulWidget {
  const LinuxDesktopPage({super.key});

  @override
  ConsumerState<LinuxDesktopPage> createState() => _LinuxDesktopPageState();
}

class _LinuxDesktopPageState extends ConsumerState<LinuxDesktopPage> with WidgetsBindingObserver {
  static const _guestWidth = 1280;
  static const _guestHeight = 720;
  Timer? _timer;
  Uint8List? _frame;
  bool _busy = false;
  bool _polling = false;
  int _frameFails = 0;
  String _status = '';
  String? _captureSession;
  bool _desktopRunning = false;
  bool _routeEnabled = true;
  bool _appResumed = true;
  bool get _captureActive => _routeEnabled && _appResumed;

  // 屏幕键盘
  bool _showKeyboard = false;
  bool _shift = false;
  bool _symbols = false;
  Timer? _spaceTimer;
  DateTime? _lastSpaceTap;

  // 鼠标模式
  bool _mouseMode = false;
  Offset? _pointer;
  Timer? _moveTimer;
  int _pendingDx = 0;
  int _pendingDy = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_autoEnter());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode turns off once another route covers this page.
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled != _routeEnabled) {
      _routeEnabled = enabled;
      _syncCaptureLifecycle();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed != _appResumed) {
      _appResumed = resumed;
      _syncCaptureLifecycle();
    }
  }

  /// The guest screenshot loop is expensive; stop it when the page is covered
  /// or the app is backgrounded, and start it again when both are visible.
  void _syncCaptureLifecycle() {
    if (!_captureActive) {
      _timer?.cancel();
      _timer = null;
      final sid = _captureSession;
      _captureSession = null;
      if (sid != null) unawaited(LinuxBridge().desktopAction('stopCapture', sid));
      return;
    }
    final session = ref.read(linuxProvider).session;
    if (!_desktopRunning) return;
    if (session == null || _captureSession == session.id) return;
    unawaited(_resumeCapture(session.id));
  }

  Future<void> _resumeCapture(String sessionId) async {
    final bridge = LinuxBridge();
    final r = await bridge.desktopAction('startCapture', sessionId);
    if (!mounted || !_captureActive || !_desktopRunning) {
      unawaited(bridge.desktopAction('stopCapture', sessionId));
      return;
    }
    if (r['ok'] == true) {
      _captureSession = sessionId;
      setState(() => _status = '桌面已启动');
      _startPolling();
    }
  }

  /// 进入页面即自动准备好完整版会话与 XFCE，不用再点“一键进入桌面”。
  Future<void> _autoEnter() async {
    if (!ref.read(linuxProvider).installing) {
      await ref.read(linuxProvider.notifier).loadInfo();
      if (!mounted) return;
    }
    await _start();
  }

  /// 一键进入桌面：没有完整版会话就先解压+起会话，缺 XFCE/Xvfb 时用内置组件兜底，
  /// 最后启动 XFCE。
  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在准备完整版 Debian 13…';
    });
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
        _desktopRunning = true;
        // 页面在的时候才开常驻抓帧循环；离开页面 dispose 时停掉，不在后台空转。
        try {
          if (!_captureActive) {
            setState(() => _status = '桌面已启动');
            return;
          }
          await bridge.desktopAction('startCapture', session.id);
          if (!mounted || !_captureActive) {
            unawaited(bridge.desktopAction('stopCapture', session.id));
            if (mounted) setState(() => _status = '桌面已启动');
            return;
          }
          _captureSession = session.id;
        } catch (_) {
          // 抓帧循环起不来时 frame() 还有单次抓帧兜底，不影响桌面启动。
        }
        if (!mounted || !_captureActive) return;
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
    _desktopRunning = false;
      _captureSession = null;
      _timer?.cancel();
      _timer = null;
      _moveTimer?.cancel();
      _moveTimer = null;
      _pendingDx = 0;
      _pendingDy = 0;
      _spaceTimer?.cancel();
      _spaceTimer = null;
      _lastSpaceTap = null;
      if (mounted) {
        setState(() {
          _frame = null;
          _status = '桌面已停止';
          _mouseMode = false;
          _pointer = null;
          _showKeyboard = false;
          _shift = false;
          _symbols = false;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _frameFails = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (_polling) return;
      final session = ref.read(linuxProvider).session;
      if (session == null) return;
      _polling = true;
      try {
        if (!_captureActive) return;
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

  // ---------------- 键盘 ----------------

  void _typeText(String text) {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    unawaited(ref.read(linuxBridgeProvider).desktopType(session.id, text));
  }

  void _sendKey(String key) {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    unawaited(ref.read(linuxBridgeProvider).desktopKey(session.id, key));
  }

  /// 普通空格有 380ms 延迟发送：期间再点一次空格 = 双击退出键盘，不产生多余空格。
  void _flushPendingSpace() {
    if (_spaceTimer != null) {
      _spaceTimer!.cancel();
      _spaceTimer = null;
      _lastSpaceTap = null;
      _typeText(' ');
    }
  }

  void _onSpace() {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    final now = DateTime.now();
    final last = _lastSpaceTap;
    if (last != null && now.difference(last) <= const Duration(milliseconds: 380)) {
      _spaceTimer?.cancel();
      _spaceTimer = null;
      _lastSpaceTap = null;
      if (mounted) {
        setState(() {
          _showKeyboard = false;
          _shift = false;
          _symbols = false;
        });
      }
      return;
    }
    _lastSpaceTap = now;
    _spaceTimer?.cancel();
    _spaceTimer = Timer(const Duration(milliseconds: 380), () {
      _spaceTimer = null;
      _lastSpaceTap = null;
      _typeText(' ');
    });
  }

  void _onChar(String ch) {
    _flushPendingSpace();
    _typeText(ch);
    if (_shift) setState(() => _shift = false);
  }

  void _onSpecial(String key) {
    _flushPendingSpace();
    _sendKey(key);
  }

  void _toggleKeyboard() {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    if (_showKeyboard) _flushPendingSpace();
    setState(() {
      _showKeyboard = !_showKeyboard;
      if (!_showKeyboard) {
        _shift = false;
        _symbols = false;
      }
    });
    if (!_showKeyboard) {
      _spaceTimer?.cancel();
      _spaceTimer = null;
      _lastSpaceTap = null;
    }
  }

  // ---------------- 鼠标 ----------------

  Future<void> _enterMouseMode() async {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    var p = const Offset(_guestWidth / 2, _guestHeight / 2);
    try {
      final r = await ref.read(linuxBridgeProvider).desktopPointer(session.id);
      final x = r['x'];
      final y = r['y'];
      if (x is num && y is num) p = Offset(x.toDouble(), y.toDouble());
    } catch (_) {
      // 读不到指针位置就先从屏幕中心开始。
    }
    if (!mounted) return;
    setState(() {
      _mouseMode = true;
      _pointer = Offset(
        p.dx.clamp(0.0, _guestWidth - 1.0),
        p.dy.clamp(0.0, _guestHeight - 1.0),
      );
    });
  }

  void _exitMouseMode() {
    _moveTimer?.cancel();
    _moveTimer = null;
    _pendingDx = 0;
    _pendingDy = 0;
    if (_mouseMode && mounted) setState(() => _mouseMode = false);
  }

  void _mouseClick(int button) {
    final session = ref.read(linuxProvider).session;
    if (session == null) return;
    unawaited(ref.read(linuxBridgeProvider).desktopClick(session.id, button));
  }

  void _onMousePanUpdate(DragUpdateDetails details, double scale) {
    final p = _pointer;
    if (p == null || scale <= 0) return;
    final nx = (p.dx + details.delta.dx / scale).clamp(0.0, _guestWidth - 1.0);
    final ny = (p.dy + details.delta.dy / scale).clamp(0.0, _guestHeight - 1.0);
    final dx = (nx - p.dx).round();
    final dy = (ny - p.dy).round();
    if (dx == 0 && dy == 0) return;
    setState(() => _pointer = Offset(p.dx + dx, p.dy + dy));
    _pendingDx += dx;
    _pendingDy += dy;
    if (_moveTimer != null) return;
    _moveTimer = Timer(const Duration(milliseconds: 50), () {
      _moveTimer = null;
      final session = ref.read(linuxProvider).session;
      final dx = _pendingDx;
      final dy = _pendingDy;
      _pendingDx = 0;
      _pendingDy = 0;
      if (session == null || !_mouseMode || (dx == 0 && dy == 0)) return;
      unawaited(ref.read(linuxBridgeProvider).desktopMove(session.id, dx, dy));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _moveTimer?.cancel();
    _spaceTimer?.cancel();
    final sid = _captureSession;
    _captureSession = null;
    if (sid != null) {
      // 停止常驻抓帧 PRoot；桌面本身保持运行，下次进页面 startCapture 再恢复。
      unawaited(LinuxBridge().desktopAction('stopCapture', sid));
    }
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
                final scale = (constraints.maxWidth / _guestWidth)
                    .clamp(0.0, constraints.maxHeight / _guestHeight)
                    .toDouble();
                final screenWidth = _guestWidth * scale;
                final screenHeight = _guestHeight * scale;
                final image = Image.memory(
                  frame,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                );
                final p = _pointer;
                return Center(
                  child: SizedBox(
                    width: screenWidth,
                    height: screenHeight,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: _mouseMode
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _mouseClick(1),
                                  onLongPress: () => _mouseClick(3),
                                  onPanUpdate: (d) =>
                                      _onMousePanUpdate(d, scale),
                                  child: image,
                                )
                              : GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (d) {
                                    final x = (d.localPosition.dx / scale)
                                        .round()
                                        .clamp(0, _guestWidth - 1);
                                    final y = (d.localPosition.dy / scale)
                                        .round()
                                        .clamp(0, _guestHeight - 1);
                                    _tap(x, y);
                                  },
                                  child: image,
                                ),
                        ),
                        if (_mouseMode && p != null)
                          Positioned(
                            left: (p.dx * scale)
                                .clamp(0.0, screenWidth - 20 < 0 ? 0.0 : screenWidth - 20)
                                .toDouble(),
                            top: (p.dy * scale)
                                .clamp(0.0, screenHeight - 26 < 0 ? 0.0 : screenHeight - 26)
                                .toDouble(),
                            child: IgnorePointer(
                              child: CustomPaint(
                                size: const Size(20, 26),
                                painter: _CursorPainter(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_mouseMode)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Text(
                '鼠标模式：拖动画面移动箭头 · 点按=左键 · 长按画面=右键 · 长按「鼠标」按钮退出',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11),
              ),
            ),
          if (_showKeyboard) _buildKeyboard(context),
          _buildToolbar(context, session != null),
        ],
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, bool enabled) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: _ToolButton(
                icon: AppIcons.keyboard,
                label: '键盘',
                active: _showKeyboard,
                enabled: enabled,
                onTap: _toggleKeyboard,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ToolButton(
                icon: AppIcons.pointer,
                label: '鼠标',
                active: _mouseMode,
                enabled: enabled,
                onTap: () => unawaited(_enterMouseMode()),
                onLongPress: _exitMouseMode,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _keyButton(
    String label,
    VoidCallback onTap, {
    int flex = 1,
    bool highlighted = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 1.5),
        child: Material(
          color: highlighted
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: SizedBox(
              height: 34,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: highlighted
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _charRow(String chars) => [
    for (final c in chars.split('')) _keyButton(c, () => _onChar(c)),
  ];

  Widget _keyRow(List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 0),
    child: Row(children: children),
  );

  Widget _buildKeyboard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    if (!_symbols) {
      rows.add(_keyRow(_charRow('1234567890')));
      rows.add(_keyRow(_charRow(_shift ? 'QWERTYUIOP' : 'qwertyuiop')));
      rows.add(
        _keyRow([
          const SizedBox(width: 12),
          ..._charRow(_shift ? 'ASDFGHJKL' : 'asdfghjkl'),
          const SizedBox(width: 12),
        ]),
      );
      rows.add(
        _keyRow([
          _keyButton(
            '⇧',
            () => setState(() => _shift = !_shift),
            highlighted: _shift,
          ),
          ..._charRow(_shift ? 'ZXCVBNM' : 'zxcvbnm'),
          _keyButton('⌫', () => _onSpecial('BackSpace')),
        ]),
      );
      rows.add(
        _keyRow([
          _keyButton(
            '?123',
            () => setState(() {
              _symbols = true;
              _shift = false;
            }),
            flex: 2,
          ),
          _keyButton('Tab', () => _onSpecial('Tab')),
          _keyButton('空格', _onSpace, flex: 4),
          _keyButton('↵', () => _onSpecial('Return')),
        ]),
      );
      rows.add(
        _keyRow([
          _keyButton('Esc', () => _onSpecial('Escape')),
          _keyButton('←', () => _onSpecial('Left')),
          _keyButton('↑', () => _onSpecial('Up')),
          _keyButton('↓', () => _onSpecial('Down')),
          _keyButton('→', () => _onSpecial('Right')),
        ]),
      );
    } else {
      rows.add(_keyRow(_charRow(r'!@#$%^&*()')));
      rows.add(_keyRow(_charRow(r'-_=+/\|~`')));
      rows.add(_keyRow(_charRow("[]{}:;\"'<>")));
      rows.add(
        _keyRow([
          _keyButton(
            'ABC',
            () => setState(() => _symbols = false),
            flex: 2,
          ),
          ..._charRow(',.?'),
          _keyButton('⌫', () => _onSpecial('BackSpace')),
        ]),
      );
      rows.add(
        _keyRow([
          _keyButton('Tab', () => _onSpecial('Tab')),
          _keyButton('空格', _onSpace, flex: 4),
          _keyButton('↵', () => _onSpecial('Return')),
        ]),
      );
      rows.add(
        _keyRow([
          _keyButton('Esc', () => _onSpecial('Escape')),
          _keyButton('←', () => _onSpecial('Left')),
          _keyButton('↑', () => _onSpecial('Up')),
          _keyButton('↓', () => _onSpecial('Down')),
          _keyButton('→', () => _onSpecial('Right')),
        ]),
      );
    }
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = active ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final fg = active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    return Material(
      color: enabled ? bg : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? onTap : null,
        onLongPress: enabled ? onLongPress : null,
        child: SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: enabled ? fg : scheme.outline),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: enabled ? fg : scheme.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CursorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..moveTo(2, 2)
      ..lineTo(2, size.height - 2)
      ..lineTo(size.width * 0.32, size.height * 0.68)
      ..lineTo(size.width * 0.52, size.height - 2)
      ..lineTo(size.width * 0.72, size.height * 0.9)
      ..lineTo(size.width * 0.53, size.height * 0.6)
      ..lineTo(size.width - 2, size.height * 0.55)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

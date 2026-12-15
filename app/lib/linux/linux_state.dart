import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'linux_bridge.dart';
import 'linux_models.dart';

final linuxBridgeProvider = Provider<LinuxBridge>((ref) => LinuxBridge());

class LinuxView {
  const LinuxView({
    this.busy = false,
    this.installing = false,
    this.system = 'full',
    this.capabilities,
    this.rootfs,
    this.session,
    this.output = '',
    this.error,
  });

  final bool busy;
  final bool installing;

  /// 'full' = 完整版 Debian 13（内置归档，首次自动解压）；'native' = App 自带 Ubuntu 24.04。
  final String system;
  final LinuxCapabilities? capabilities;
  final LinuxRootfsStatus? rootfs;
  final LinuxSession? session;
  final String output;
  final String? error;

  LinuxView copyWith({
    bool? busy,
    bool? installing,
    String? system,
    LinuxCapabilities? capabilities,
    LinuxRootfsStatus? rootfs,
    Object? session = _unset,
    String? output,
    Object? error = _unset,
  }) => LinuxView(
    busy: busy ?? this.busy,
    installing: installing ?? this.installing,
    system: system ?? this.system,
    capabilities: capabilities ?? this.capabilities,
    rootfs: rootfs ?? this.rootfs,
    session: identical(session, _unset) ? this.session : session as LinuxSession?,
    output: output ?? this.output,
    error: identical(error, _unset) ? this.error : error as String?,
  );
}

const Object _unset = Object();

class LinuxController extends Notifier<LinuxView> {
  LinuxBridge get _bridge => ref.read(linuxBridgeProvider);

  @override
  LinuxView build() => const LinuxView();

  Future<void> refresh() async {
    state = state.copyWith(busy: true, error: null);
    try {
      final rootfs = await _bridge.rootfsStatus();
      final capabilities = await _bridge.capabilities(rootfs: rootfs.installed ? rootfs.rootfs : null);
      state = state.copyWith(busy: false, rootfs: rootfs, capabilities: capabilities);
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  /// 重新探测 root：不沿用上次结果，把每条 su 通道再走一遍。
  Future<void> refreshCapabilities() async {
    state = state.copyWith(busy: true, error: null);
    try {
      final rootfs = await _bridge.rootfsStatus();
      final capabilities = await _bridge.refreshRoot(rootfs: rootfs.installed ? rootfs.rootfs : null);
      state = state.copyWith(busy: false, rootfs: rootfs, capabilities: capabilities);
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  /// 准备当前选中的系统并自动起会话：完整版缺安装就先解压内置归档，原生版直接用自带 rootfs。
  Future<void> ensureSystem() async {
    final system = state.system;
    await refresh();
    if (!ref.mounted) return;
    if (system == 'native') {
      final caps = state.capabilities;
      if (caps == null || !caps.nativeReady) {
        state = state.copyWith(error: 'native_not_ready');
        return;
      }
      if (state.session == null) await _startNative();
      return;
    }
    if (state.rootfs?.installed != true) {
      await _installBundled();
      if (!ref.mounted) return;
    }
    if (state.rootfs?.installed == true && state.session == null) await start();
  }

  /// 切换系统：停掉旧会话，准备新系统，自动起会话。
  Future<void> selectSystem(String value) async {
    if (state.system == value || state.busy) return;
    if (state.session != null) await stop();
    state = state.copyWith(system: value, session: null, error: null, output: '');
    await ensureSystem();
  }

  Future<void> _installBundled() async {
    state = state.copyWith(busy: true, installing: true, error: null);
    try {
      final r = await _bridge.installBundledRootfs();
      if (r['ok'] != true) {
        state = state.copyWith(busy: false, installing: false, error: 'install_failed:${r['code']}');
        return;
      }
    } catch (e) {
      state = state.copyWith(busy: false, installing: false, error: e.toString());
      return;
    }
    await refresh();
    state = state.copyWith(installing: false);
  }

  Future<void> _startNative() async {
    final caps = state.capabilities;
    if (caps == null || !caps.nativeReady) {
      state = state.copyWith(error: 'native_not_ready');
      return;
    }
    state = state.copyWith(busy: true, error: null);
    try {
      final session = await _bridge.startSession(mode: 'proot', rootfs: caps.nativeRootfs);
      state = session == null
        ? state.copyWith(busy: false, error: 'session_start_failed')
        : state.copyWith(busy: false, session: session);
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  Future<void> start({String mode = 'auto'}) async {
    if (state.system == 'native') {
      await _startNative();
      return;
    }
    final rootfs = state.rootfs ?? await _bridge.rootfsStatus();
    if (!rootfs.installed) {
      state = state.copyWith(error: 'rootfs_not_installed');
      return;
    }
    state = state.copyWith(busy: true, error: null);
    try {
      final session = await _bridge.startSession(mode: mode, rootfs: rootfs.rootfs);
      state = session == null
        ? state.copyWith(busy: false, error: 'session_start_failed')
        : state.copyWith(busy: false, session: session);
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  Future<void> stop() async {
    final session = state.session;
    if (session == null) return;
    try {
      await _bridge.stopSession(session.id);
    } finally {
      state = state.copyWith(session: null);
    }
  }

  Future<LinuxExecResult?> exec(String command) async {
    final session = state.session;
    if (session == null) {
      state = state.copyWith(error: 'no_session');
      return null;
    }
    final result = await _bridge.exec(session.id, command);
    state = state.copyWith(output: result.stdout + (result.stderr.isEmpty ? '' : '\n${result.stderr}'));
    return result;
  }
}

final linuxProvider = NotifierProvider<LinuxController, LinuxView>(LinuxController.new);

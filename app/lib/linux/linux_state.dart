import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'linux_bridge.dart';
import 'linux_models.dart';

final linuxBridgeProvider = Provider<LinuxBridge>((ref) => LinuxBridge());

class LinuxView {
  const LinuxView({
    this.busy = false,
    this.capabilities,
    this.rootfs,
    this.session,
    this.output = '',
    this.error,
  });

  final bool busy;
  final LinuxCapabilities? capabilities;
  final LinuxRootfsStatus? rootfs;
  final LinuxSession? session;
  final String output;
  final String? error;

  LinuxView copyWith({
    bool? busy, LinuxCapabilities? capabilities, LinuxRootfsStatus? rootfs,
    LinuxSession? session, String? output, String? error,
  }) => LinuxView(
    busy: busy ?? this.busy, capabilities: capabilities ?? this.capabilities,
    rootfs: rootfs ?? this.rootfs, session: session ?? this.session,
    output: output ?? this.output, error: error ?? this.error,
  );
}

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

  Future<void> start({String mode = 'auto'}) async {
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

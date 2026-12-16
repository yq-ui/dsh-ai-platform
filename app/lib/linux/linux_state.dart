import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'linux_bridge.dart';
import 'linux_models.dart';

final linuxBridgeProvider = Provider<LinuxBridge>((ref) => LinuxBridge());

class LinuxView {
  const LinuxView({
    this.busy = false,
    this.installing = false,
    this.activeOs = '',
    this.activeFull = false,
    this.activeMode = '',
    this.capabilities,
    this.rootfs,
    this.session,
    this.output = '',
    this.error,
  });

  final bool busy;
  final bool installing;

  /// 当前会话实际跑的系统：PRETTY_NAME（/etc/os-release），例如 Debian GNU/Linux 13 (trixie)。
  final String activeOs;

  /// 当前会话是不是完整版 Debian 13。
  final bool activeFull;
  final String activeMode;
  final LinuxCapabilities? capabilities;
  final LinuxRootfsStatus? rootfs;
  final LinuxSession? session;
  final String output;
  final String? error;

  LinuxView copyWith({
    bool? busy,
    bool? installing,
    String? activeOs,
    bool? activeFull,
    String? activeMode,
    LinuxCapabilities? capabilities,
    LinuxRootfsStatus? rootfs,
    Object? session = _unset,
    String? output,
    Object? error = _unset,
  }) => LinuxView(
    busy: busy ?? this.busy,
    installing: installing ?? this.installing,
    activeOs: activeOs ?? this.activeOs,
    activeFull: activeFull ?? this.activeFull,
    activeMode: activeMode ?? this.activeMode,
    capabilities: capabilities ?? this.capabilities,
    rootfs: rootfs ?? this.rootfs,
    session: identical(session, _unset)
        ? this.session
        : session as LinuxSession?,
    output: output ?? this.output,
    error: identical(error, _unset) ? this.error : error as String?,
  );
}

const Object _unset = Object();

class LinuxController extends Notifier<LinuxView> {
  LinuxBridge get _bridge => ref.read(linuxBridgeProvider);

  @override
  LinuxView build() => const LinuxView();

  /// 打开页面时刷新：rootfs 状态、root/设备能力、当前会话实际系统。
  Future<void> initPage() async {
    await refresh();
    await restoreSession();
  }

  Future<void> refresh() async {
    state = state.copyWith(busy: true, error: null);
    try {
      final rootfs = await _bridge.rootfsStatus();
      final capabilities = await _bridge.capabilities(
        rootfs: rootfs.installed ? rootfs.rootfs : null,
      );
      state = state.copyWith(
        busy: false,
        rootfs: rootfs,
        capabilities: capabilities,
      );
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  /// 重新探测 root：不沿用上次结果，把每条 su 通道再走一遍。
  Future<void> refreshCapabilities() async {
    state = state.copyWith(busy: true, error: null);
    try {
      final rootfs = await _bridge.rootfsStatus();
      final capabilities = await _bridge.refreshRoot(
        rootfs: rootfs.installed ? rootfs.rootfs : null,
      );
      state = state.copyWith(
        busy: false,
        rootfs: rootfs,
        capabilities: capabilities,
      );
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
    }
  }

  /// 应用重启后页面能认出上次的会话，并显示它实际是哪套系统。
  Future<void> restoreSession() async {
    try {
      final info = await _bridge.sessionInfo();
      final id = info['session'];
      if (id is! String || id.isEmpty) {
        // Kotlin 侧已经没有会话（App 重启/会话被停）：清掉可能残留的旧会话。
        if (state.session != null) {
          state = state.copyWith(
            session: null,
            activeOs: '',
            activeFull: false,
            activeMode: '',
          );
        }
        return;
      }
      final mode = info['mode'] is String ? info['mode'] as String : 'proot';
      final rootfs = info['rootfs'] is String ? info['rootfs'] as String : '';
      state = state.copyWith(
        session: LinuxSession(id: id, mode: mode, rootfs: rootfs),
        activeOs: info['os'] is String ? info['os'] as String : '',
        activeFull: info['full'] == true,
        activeMode: mode,
      );
    } catch (_) {
      // 读不到也不影响页面，只是显示未启动。
    }
  }

  /// 一键完整版：没装就解压内置 Debian 13（不用填路径/点安装），再起会话并回报真实 OS 名。
  Future<void> startFull() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, installing: true, error: null);
    try {
      final r = await _bridge.readyFull();
      if (!r.ok || r.sessionId.isEmpty) {
        state = state.copyWith(
          busy: false,
          installing: false,
          session: null,
          activeOs: '',
          activeFull: false,
          activeMode: '',
          error: _describe('完整版', r.code),
        );
        return;
      }
      state = state.copyWith(
        busy: false,
        installing: false,
        session: LinuxSession(
          id: r.sessionId,
          mode: r.mode,
          rootfs: r.rootfs,
        ),
        activeOs: r.os,
        activeFull: r.full,
        activeMode: r.mode,
      );
    } catch (e) {
      state = state.copyWith(
        busy: false,
        installing: false,
        error: _describe('完整版', e.toString()),
      );
    }
  }

  /// 一键原生版：App 自带的 Ubuntu 24.04，不装任何东西，起会话即用。
  Future<void> startNative() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, installing: false, error: null);
    try {
      final r = await _bridge.readyNative();
      if (!r.ok || r.sessionId.isEmpty) {
        state = state.copyWith(
          busy: false,
          session: null,
          activeOs: '',
          activeFull: false,
          activeMode: '',
          error: _describe('原生版', r.code),
        );
        return;
      }
      state = state.copyWith(
        busy: false,
        session: LinuxSession(
          id: r.sessionId,
          mode: r.mode,
          rootfs: r.rootfs,
        ),
        activeOs: r.os,
        activeFull: r.full,
        activeMode: r.mode,
      );
    } catch (e) {
      state = state.copyWith(
        busy: false,
        error: _describe('原生版', e.toString()),
      );
    }
  }

  /// 需要完整版时确保它有会话；已有完整版会话时直接复用。
  Future<bool> ensureFull() async {
    if (state.session != null && state.activeFull) return true;
    await startFull();
    return state.session != null && state.activeFull;
  }

  Future<LinuxExecResult?> exec(String command) async {
    final session = state.session;
    if (session == null) {
      state = state.copyWith(error: '还没有启动系统，先点「一键启动完整版 Linux」');
      return null;
    }
    final result = await _bridge.exec(session.id, command);
    state = state.copyWith(
      output:
          result.stdout + (result.stderr.isEmpty ? '' : '\n${result.stderr}'),
    );
    return result;
  }

  Future<void> stop() async {
    final session = state.session;
    if (session == null) return;
    try {
      await _bridge.stopSession(session.id);
    } finally {
      state = state.copyWith(
        session: null,
        activeOs: '',
        activeFull: false,
        activeMode: '',
      );
    }
  }

  String _describe(String kind, String code) {
    switch (code) {
      case 'no_su_channel':
        return '$kind启动失败：没有可用的 root 通道（系统设置里给本应用授予 root 后重试）';
      case 'native_not_ready':
        return '原生版还没就绪：先让 App 引擎启动完成（DSH 自己的 Ubuntu 环境就绪后再试）';
      case 'chroot_unverified':
        return '$kind启动失败：chroot 校验未通过，换 proot 也不行（可点刷新 Root 检测）';
      case 'install_failed':
      case 'sha256_mismatch':
      case 'size_mismatch':
      case 'archive_missing':
        return '内置完整版解压失败（$code），可点页面下方「设备能力与高级选项」里的手动安装兜底';
      default:
        return '$kind启动失败：$code';
    }
  }
}

final linuxProvider = NotifierProvider<LinuxController, LinuxView>(
  LinuxController.new,
);

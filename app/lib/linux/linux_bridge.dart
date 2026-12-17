import 'package:flutter/services.dart';

import 'linux_models.dart';

/// 与 Kotlin `LinuxPlugin` 的 MethodChannel 桥。
class LinuxBridge {
  static const _methods = MethodChannel('dsh/linux');
  static const _events = EventChannel('dsh/linux/events');

  /// 客体安装进度等事件（Kotlin 侧直接发 Map）。
  Stream<Map<Object?, Object?>> progress() => _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .map((e) => (e as Map).cast<Object?, Object?>());

  Future<LinuxCapabilities> capabilities({String? rootfs}) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'capabilities',
      {'rootfs': rootfs},
    );
    return LinuxCapabilities.fromMap(raw ?? const {});
  }

  /// 清掉缓存过的 su 通道，重新把所有 root 通道试一遍。
  Future<LinuxCapabilities> refreshRoot({String? rootfs}) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'refreshRoot',
      {'rootfs': rootfs},
    );
    return LinuxCapabilities.fromMap(raw ?? const {});
  }

  Future<LinuxRootfsStatus> rootfsStatus() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'rootfsStatus',
    );
    return LinuxRootfsStatus.fromMap(raw ?? const {});
  }

  Future<Map<Object?, Object?>> installRootfs(String archive) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'installRootfs',
      {'archive': archive},
    );
    return raw ?? const {};
  }

  /// 解压 APK 自带的 Debian 13 归档，不用用户提供路径或存储权限。
  Future<Map<Object?, Object?>> installBundledRootfs() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'installBundledRootfs',
    );
    return raw ?? const {};
  }

  /// 一键进入完整版：没装就解压内置归档、起会话，返回实际 OS 名与模式。
  Future<LinuxReady> readyFull() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('readyFull');
    return LinuxReady.fromMap(raw ?? const {});
  }

  /// 一键进入原生版：用 App 自带 Ubuntu 起会话。
  Future<LinuxReady> readyNative() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('readyNative');
    return LinuxReady.fromMap(raw ?? const {});
  }

  /// 当前会话的实时状态（含 OS 名），用于界面显示“当前运行：…”。
  Future<Map<Object?, Object?>> sessionInfo() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('sessionInfo');
    return raw ?? const {};
  }

  /// 内置归档解压进度（read / total 字节），由 Kotlin 侧记录。
  Future<Map<Object?, Object?>> installProgress() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'installProgress',
    );
    return raw ?? const {};
  }

  Future<LinuxSession?> startSession({
    String mode = 'auto',
    required String rootfs,
  }) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'sessionStart',
      {'mode': mode, 'rootfs': rootfs},
    );
    if (raw == null || raw['ok'] != true) return null;
    return LinuxSession.fromMap(raw);
  }

  Future<void> stopSession(String session) async {
    await _methods.invokeMethod<Object?>('sessionStop', {'session': session});
  }

  Future<LinuxExecResult> exec(
    String session,
    String command, {
    int timeoutMs = 30000,
  }) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('exec', {
      'session': session,
      'command': command,
      'timeoutMs': timeoutMs,
    });
    return LinuxExecResult.fromMap(raw ?? const {});
  }

  Future<Map<Object?, Object?>> desktopAction(
    String action,
    String session,
  ) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktop${action[0].toUpperCase()}${action.substring(1)}',
      {'session': session},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> packages(
    String session,
    String action, {
    List<String>? packages,
    String? term,
  }) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('packages', {
      'session': session,
      'action': action,
      'packages': ?packages,
      'term': ?term,
    });
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> box64Status(String session) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'box64Status',
      {'session': session},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> snapshot(
    String session,
    String name, {
    required bool create,
  }) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      create ? 'snapshot' : 'restore',
      {'name': name},
    );
    return raw ?? const {};
  }

  Future<List<Map<String, String>>> platformTools() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'platformTools',
    );
    final list = raw?['tools'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map) {'id': '${item['id']}', 'name': '${item['name']}'},
    ];
  }

  Future<Map<Object?, Object?>> installBox64() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'installBox64',
    );
    return raw ?? const {};
  }

  Future<List<Map<String, String>>> teamPresets() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('teamPresets');
    final list = raw?['roles'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map) {'id': '${item['id']}', 'name': '${item['name']}'},
    ];
  }

  Future<Map<Object?, Object?>> desktopFrame(String session) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopFrame',
      {'session': session},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopTap(String session, int x, int y) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('desktopTap', {
      'session': session,
      'x': x,
      'y': y,
    });
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopType(String session, String text) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopType',
      {'session': session, 'text': text},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopKey(String session, String key) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopKey',
      {'session': session, 'key': key},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopMove(
    String session,
    int dx,
    int dy,
  ) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopMove',
      {'session': session, 'dx': dx, 'dy': dy},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopClick(String session, int button) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopClick',
      {'session': session, 'button': button},
    );
    return raw ?? const {};
  }

  Future<Map<Object?, Object?>> desktopPointer(String session) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>(
      'desktopPointer',
      {'session': session},
    );
    return raw ?? const {};
  }
}

import 'package:flutter/services.dart';

import 'linux_models.dart';

/// 与 Kotlin `LinuxPlugin` 的 MethodChannel 桥。
class LinuxBridge {
  static const _methods = MethodChannel('dsh/linux');

  Future<LinuxCapabilities> capabilities({String? rootfs}) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('capabilities', {'rootfs': rootfs});
    return LinuxCapabilities.fromMap(raw ?? const {});
  }

  Future<LinuxRootfsStatus> rootfsStatus() async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('rootfsStatus');
    return LinuxRootfsStatus.fromMap(raw ?? const {});
  }

  Future<Map<Object?, Object?>> installRootfs(String archive) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('installRootfs', {'archive': archive});
    return raw ?? const {};
  }

  Future<LinuxSession?> startSession({String mode = 'auto', required String rootfs}) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('sessionStart', {'mode': mode, 'rootfs': rootfs});
    if (raw == null || raw['ok'] != true) return null;
    return LinuxSession.fromMap(raw);
  }

  Future<void> stopSession(String session) async {
    await _methods.invokeMethod<Object?>('sessionStop', {'session': session});
  }

  Future<LinuxExecResult> exec(String session, String command, {int timeoutMs = 30000}) async {
    final raw = await _methods.invokeMapMethod<Object?, Object?>('exec',
      {'session': session, 'command': command, 'timeoutMs': timeoutMs});
    return LinuxExecResult.fromMap(raw ?? const {});
  }
}

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';
import 'context_saver_state.dart';
import 'thinking_mode_state.dart';

/// Mirrors the app's 思考模式 master switch and 自动压缩 setting into the
/// Host's shared `context-policy.json` (`/dsh-go/v1/context-policy`), which the
/// local-thinking-mode and local-auto-compact host plugins read on each step.
/// A host without that bridge route answers 404; nothing else changes.
final contextPolicySyncProvider = Provider<void>((ref) {
  Timer? timer;
  var sending = false;
  var pending = false;

  Future<void> post() async {
    if (sending) {
      pending = true;
      return;
    }
    sending = true;
    try {
      do {
        pending = false;
        final conn = ref.read(activeConnectionProvider).value;
        final client = conn?.client;
        if (client == null) break;
        final carrier = client.carrier;
        if (carrier is! DshHttpCarrier) break;
        final mode = ref.read(thinkingModeProvider);
        final saver = ref.read(contextSaverProvider);
        final ratio = (saver.thresholdPercent / 100).clamp(0.2, 0.9).toDouble();
        final retain = (ratio * 0.18).clamp(0.05, 0.5).toDouble();
        try {
          await carrier.connection.postJson(
            '/dsh-go/v1/context-policy',
            {
              'thinking': {'enabled': mode.enabled, 'level': mode.level.name},
              'context': {
                'enabled': saver.autoCompact,
                'ratio': ratio,
                'retainRatio': retain < ratio ? retain : ratio - 0.01,
              },
            },
            timeout: const Duration(seconds: 3),
          );
        } catch (_) {
          // A host without the bridge route, or a dropped connection: the next
          // settings change or reconnect retries.
        }
      } while (pending);
    } finally {
      sending = false;
    }
  }

  void schedule() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 250), () => unawaited(post()));
  }

  ref.listen(thinkingModeProvider, (_, _) => schedule());
  ref.listen(contextSaverProvider, (_, _) => schedule());
  ref.listen(activeConnectionProvider, (_, _) => schedule());
  ref.onDispose(() => timer?.cancel());
  schedule();
});


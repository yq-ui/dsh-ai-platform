import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_state.dart';

/// Threshold choices offered by the usage sheet, in percent of the context window.
const contextSaverThresholds = [50, 60, 70, 80, 90];

class ContextSaver {
  const ContextSaver({this.autoCompact = true, this.thresholdPercent = 70});

  final bool autoCompact;
  final int thresholdPercent;

  double get threshold => thresholdPercent / 100;

  ContextSaver copyWith({bool? autoCompact, int? thresholdPercent}) => ContextSaver(
    autoCompact: autoCompact ?? this.autoCompact,
    thresholdPercent: thresholdPercent ?? this.thresholdPercent,
  );

  String toStorage() => '$autoCompact;$thresholdPercent';

  static ContextSaver fromStorage(String raw) {
    final parts = raw.split(';');
    if (parts.length != 2) return const ContextSaver();
    final percent = int.tryParse(parts[1]);
    return ContextSaver(
      autoCompact: parts[0] == 'true',
      thresholdPercent: percent == null ? 70 : percent.clamp(50, 90),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ContextSaver && other.autoCompact == autoCompact && other.thresholdPercent == thresholdPercent;

  @override
  int get hashCode => Object.hash(autoCompact, thresholdPercent);
}

class ContextSaverController extends Notifier<ContextSaver> {
  static const preferenceKey = 'context_saver_v1';

  @override
  ContextSaver build() {
    unawaited(_restore());
    return const ContextSaver();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(preferenceKey);
      if (raw == null || raw.isEmpty) return;
      final restored = ContextSaver.fromStorage(raw);
      if (restored != state) state = restored;
    } catch (_) {
      // Defaults stay when preferences are unavailable.
    }
  }

  Future<void> setAutoCompact(bool enabled) => _write(state.copyWith(autoCompact: enabled));

  Future<void> setThresholdPercent(int percent) =>
      _write(state.copyWith(thresholdPercent: percent.clamp(50, 90)));

  Future<void> _write(ContextSaver next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceKey, next.toStorage());
    } catch (_) {
      // The in-memory choice still applies to this run.
    }
  }
}

final contextSaverProvider = NotifierProvider<ContextSaverController, ContextSaver>(ContextSaverController.new);

/// True when an idle session is at or above the configured threshold.
bool shouldAutoCompact(ContextSaver saver, SessionUsage usage, {required bool running}) {
  if (!saver.autoCompact || running) return false;
  if (usage.contextWindow == null) return false;
  final fraction = usage.contextFraction;
  if (fraction == null) return false;
  return fraction >= saver.threshold;
}

/// Tokens a session must gain after a compaction before it compacts again:
/// 8% of its window, at least 1024 tokens. Keeps a compaction that barely
/// shrinks an oversized system prompt from looping.
int autoCompactGrowth(int window) => math.max(1024, (window * 0.08).round());

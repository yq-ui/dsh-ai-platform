import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'agents_state.dart';
import 'connection_state.dart';
import 'models_state.dart';
import 'sessions_state.dart';

/// Master thinking levels offered by the app-wide 思考模式 control.
enum ThinkingLevel { low, medium, high, xhigh, max }

/// Rank of an adapter effort id, used to map a [ThinkingLevel] onto whatever a
/// model offers. -1 for ids this app does not know.
int effortRank(String id) => switch (id.toLowerCase()) {
  'off' || 'none' => 0,
  'minimal' => 1,
  'low' => 2,
  'medium' => 3,
  'high' => 4,
  'xhigh' || 'extra-high' || 'extra_high' => 5,
  'max' => 6,
  _ => -1,
};

const _targetRank = {
  ThinkingLevel.low: 2,
  ThinkingLevel.medium: 3,
  ThinkingLevel.high: 4,
  ThinkingLevel.xhigh: 5,
  ThinkingLevel.max: 6,
};

/// Closest effort [model] offers to [level]; the stronger tier wins a tie
/// (DeepSeek's low/high around medium -> high). Null when there is no effort.
String? resolveThinkingEffort(ThinkingLevel level, ModelInfo? model) {
  final efforts = model?.efforts ?? const <ReasoningEffort>[];
  if (efforts.isEmpty) return null;
  final target = _targetRank[level]!;
  String? best;
  var bestDiff = 1 << 30;
  var bestRank = -1;
  for (final entry in efforts) {
    final rank = effortRank(entry.id);
    if (rank < 0) continue;
    final diff = (rank - target).abs();
    if (diff < bestDiff || (diff == bestDiff && rank > bestRank)) {
      best = entry.id;
      bestDiff = diff;
      bestRank = rank;
    }
  }
  return best;
}

/// [selection] with its effort replaced by the master level's mapped effort.
/// Models without a selectable effort are left untouched.
ModelSelection applyThinkingMode(ModelSelection selection, ModelInfo? model, ThinkingMode mode) {
  if (!mode.enabled) return selection;
  final effort = resolveThinkingEffort(mode.level, model);
  if (effort == null) return selection;
  return ModelSelection(provider: selection.provider, model: selection.model, reasoningEffort: effort);
}

class ThinkingMode {
  const ThinkingMode({this.enabled = false, this.level = ThinkingLevel.high});

  final bool enabled;
  final ThinkingLevel level;

  ThinkingMode copyWith({bool? enabled, ThinkingLevel? level}) =>
      ThinkingMode(enabled: enabled ?? this.enabled, level: level ?? this.level);

  String toStorage() => '$enabled;${level.name}';

  static ThinkingMode fromStorage(String raw) {
    final parts = raw.split(';');
    if (parts.length != 2) return const ThinkingMode();
    return ThinkingMode(
      enabled: parts[0] == 'true',
      level: ThinkingLevel.values.firstWhere((l) => l.name == parts[1], orElse: () => ThinkingLevel.high),
    );
  }

  @override
  bool operator ==(Object other) => other is ThinkingMode && other.enabled == enabled && other.level == level;

  @override
  int get hashCode => Object.hash(enabled, level);
}

class ThinkingModeController extends Notifier<ThinkingMode> {
  static const preferenceKey = 'thinking_mode_v1';

  @override
  ThinkingMode build() {
    unawaited(_restore());
    return const ThinkingMode();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(preferenceKey);
      if (raw == null || raw.isEmpty) return;
      final restored = ThinkingMode.fromStorage(raw);
      if (restored != state) state = restored;
    } catch (_) {
      // Preferences are best-effort; the default (off) stays.
    }
  }

  Future<void> setEnabled(bool enabled) => _write(state.copyWith(enabled: enabled));

  Future<void> setLevel(ThinkingLevel level) => _write(state.copyWith(level: level));

  Future<void> _write(ThinkingMode next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceKey, next.toStorage());
    } catch (_) {
      // The in-memory choice still applies to this run.
    }
  }
}

final thinkingModeProvider = NotifierProvider<ThinkingModeController, ThinkingMode>(ThinkingModeController.new);

/// Sends the master effort to one session when it differs from the session's
/// next model. [attempted] keeps one signature from being sent again until
/// the session's model or the master level changes.
bool _syncSession(
  DshClient client,
  ModelCatalog catalog,
  ThinkingMode mode,
  String sessionId,
  ModelSelection selection,
  Map<String, String> attempted,
) {
  final model = findModel(catalog, selection);
  final desired = applyThinkingMode(selection, model, mode);
  if (desired.reasoningEffort == selection.reasoningEffort) return false;
  final signature = '${desired.provider}/${desired.model}/${desired.reasoningEffort}';
  if (attempted[sessionId] == signature) return false;
  attempted[sessionId] = signature;
  unawaited(() async {
    try {
      await client.setModelResult(
        sessionId,
        provider: desired.provider,
        model: desired.model,
        reasoningEffort: desired.reasoningEffort,
      );
    } catch (_) {
      // Retry on a later list frame; a busy or closed session is not an error here.
      if (attempted[sessionId] == signature) attempted.remove(sessionId);
    }
  }());
  return true;
}

/// Keeps every listed session on the master level: chats, team leads and any
/// subagent session that appears in the session list. A member spawned by a
/// team lead snapshots the lead's selection, so setting the lead first also
/// covers members that never appear here.
final thinkingModeApplierProvider = Provider<void>((ref) {
  final mode = ref.watch(thinkingModeProvider);
  if (!mode.enabled) return;
  final attempted = <String, String>{};

  void sync() {
    final mode = ref.read(thinkingModeProvider);
    if (!mode.enabled) {
      attempted.clear();
      return;
    }
    final conn = ref.read(activeConnectionProvider).value;
    final catalog = ref.read(modelCatalogProvider).value;
    final rows = ref.read(sessionsProvider).value;
    if (conn == null || catalog == null || rows == null) return;
    final seen = <String>{};
    for (final row in rows) {
      seen.add(row.sessionId);
      if (row.blank) continue;
      final selection = row.projections.nextModel;
      if (selection == null) continue;
      _syncSession(conn.client, catalog, mode, row.sessionId, selection, attempted);
    }
    attempted.removeWhere((id, _) => !seen.contains(id));
  }

  ref.listen(sessionsProvider, (_, _) => sync());
  ref.listen(modelCatalogProvider, (_, _) => sync());
  ref.listen(activeConnectionProvider, (_, _) => sync());
  sync();
});

/// Applies the master level to every member of [leadId]'s team, including
/// members absent from the top-level session list. Watched by the team page.
final teamThinkingModeProvider = Provider.autoDispose.family<void, String>((ref, leadId) {
  final mode = ref.watch(thinkingModeProvider);
  if (!mode.enabled) return;
  final attempted = <String, String>{};

  void sync() {
    final mode = ref.read(thinkingModeProvider);
    if (!mode.enabled) {
      attempted.clear();
      return;
    }
    final conn = ref.read(activeConnectionProvider).value;
    final catalog = ref.read(modelCatalogProvider).value;
    final board = ref.read(teamPanelProvider(leadId)).value;
    if (conn == null || catalog == null || board == null) return;
    final sessions = ref.read(hostSessionsProvider);
    for (final member in board.members) {
      final selection = sessions[member.id]?.projections.nextModel;
      if (selection == null) continue;
      _syncSession(conn.client, catalog, mode, member.id, selection, attempted);
    }
  }

  ref.listen(teamPanelProvider(leadId), (_, _) => sync());
  ref.listen(modelCatalogProvider, (_, _) => sync());
  ref.listen(hostSessionsProvider, (_, _) => sync());
  sync();
});

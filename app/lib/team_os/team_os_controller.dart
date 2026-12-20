import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/connection_state.dart';
import '../state/context_saver_state.dart';
import '../state/features_state.dart';
import '../state/models_state.dart';
import '../state/new_chat_modes.dart';
import '../state/sessions_state.dart';
import '../state/thinking_mode_state.dart';
import '../state/usage_state.dart';
import 'brain_modes.dart';
import 'team_models.dart';

final teamOsProvider = NotifierProvider<TeamOsController, TeamOsState>(TeamOsController.new);

class _TeamTask {
  const _TeamTask({required this.member, required this.messageId, required this.text});
  final TeamMemberSpec member;
  final String messageId;
  final String text;
}

/// The main chat settings a member session is created from. The agent preset
/// is the one that carries the role-card system prompt into a fresh session;
/// the team never substitutes a prompt of its own for it.
class _MainChatProfile {
  const _MainChatProfile({this.agentPreset, this.permission, this.model, this.cwd});
  final String? agentPreset;
  final String? permission;
  final TeamModelBinding? model;
  final String? cwd;
}

/// The group chat runtime. Every enabled member owns a stable DSH session
/// created under the same agent preset as the main chat, so the role-card
/// system prompt is injected by the Host exactly as it is there. Model
/// bindings only choose the model for that member's next call.
class TeamOsController extends Notifier<TeamOsState> {
  static const storageKey = 'team_os_state_v1';
  static const maxConcurrent = 4;
  static const maxMessages = 400;

  final List<_TeamTask> _queue = [];
  final Set<String> _busyMembers = {};
  int _active = 0;
  Future<void>? _loading;
  Timer? _persistTimer;
  final Map<String, DateTime> _progressAt = {};
  final Map<String, int> _autoCompactMark = {};

  @override
  TeamOsState build() {
    ref.onDispose(_dispose);
    unawaited(_ensureLoaded());
    return TeamOsState(members: defaultTeamMembers());
  }

  Future<void> _ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null) {
        final parsed = TeamOsState.fromJson(jsonDecode(raw));
        if (parsed != null && ref.mounted) state = parsed;
      }
    } catch (_) {
      // Reading a broken preference must not block the team workspace.
    } finally {
      if (ref.mounted && !state.loaded) state = state.copyWith(loaded: true);
    }
  }

  void _schedulePersist() {
    if (!state.loaded) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 220), () {
      unawaited(_persist());
    });
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(state.toJson()));
    } catch (_) {
      // Persistence failure leaves the live workspace usable.
    }
  }

  void _dispose() {
    _persistTimer?.cancel();
    _queue.clear();
  }

  // ---------------------------------------------------------------------------
  // Identity / brain / model binding

  void updateMember(String id, TeamMemberSpec Function(TeamMemberSpec member) transform) {
    final next = [for (final m in state.members) m.id == id ? transform(m) : m];
    state = state.copyWith(members: next);
    _schedulePersist();
  }

  void setModelBinding(String id, TeamModelBinding? binding) {
    updateMember(id, (m) => m.copyWith(binding: binding, clearBinding: binding == null));
  }

  void setMode(String id, String modeId) {
    updateMember(id, (m) => m.copyWith(modeId: modeId));
  }

  void setMemberEnabled(String id, bool enabled) {
    updateMember(id, (m) => m.copyWith(enabled: enabled));
  }

  bool addMember({required String name, String? title, TeamRole role = TeamRole.member, String? modeId}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || state.byName(trimmed) != null) return false;
    final member = TeamMemberSpec(
      id: newTeamId('member'),
      name: trimmed,
      role: role,
      title: title?.trim().isNotEmpty == true ? title!.trim() : role.label,
      department: role == TeamRole.admin ? '管理' : '扩展成员',
      description: '用户添加的群成员。',
      modeId: modeId ?? BrainModes.fallbackId,
      builtIn: false,
    );
    state = state.copyWith(members: [...state.members, member]);
    _schedulePersist();
    return true;
  }

  void removeMember(String id) {
    final member = state.byId(id);
    if (member == null || member.role == TeamRole.lead) return;
    state = state.copyWith(members: [for (final m in state.members) if (m.id != id) m]);
    _schedulePersist();
  }

  void resetRoster() {
    state = state.copyWith(members: defaultTeamMembers());
    _schedulePersist();
  }

  void clearMessages() {
    state = state.copyWith(messages: const []);
    _schedulePersist();
  }

  // ---------------------------------------------------------------------------
  // Group chat and @ routing

  TeamMentionMatch resolveMentions(String text) => resolveTeamMentions(text, state.members);

  Future<void> sendGroupMessage(String text, {String? importedContext}) async {
    await _ensureLoaded();
    final clean = text.trim();
    if (clean.isEmpty) return;
    final mention = resolveTeamMentions(clean, state.members);
    var targets = mention.members.where((m) => m.enabled).toList();
    if (targets.isEmpty) {
      final lead = state.lead ?? state.enabled.firstOrNull;
      if (lead != null) targets = [lead];
    }
    if (targets.isEmpty) return;

    final userText = importedContext == null
        ? clean
        : '【从普通会话带入的上下文】\n$importedContext\n\n【群聊指令】\n$clean';
    final now = DateTime.now();
    final userMessage = TeamChatMessage(
      id: newTeamId('msg'),
      senderId: 'user',
      senderName: '我',
      kind: TeamMessageKind.user,
      text: userText,
      createdAt: now,
      role: TeamRole.lead,
    );
    final placeholders = <TeamChatMessage>[];
    final tasks = <_TeamTask>[];
    for (final member in targets) {
      final placeholder = TeamChatMessage(
        id: newTeamId('msg'),
        senderId: member.id,
        senderName: member.name,
        kind: TeamMessageKind.assistant,
        text: '',
        createdAt: now,
        role: member.role,
        status: TeamMessageStatus.running,
        sessionId: state.memberSessions[member.id],
      );
      placeholders.add(placeholder);
      // The member receives the message the person actually wrote. The role
      // card and every other instruction come from the session's agent preset.
      tasks.add(_TeamTask(member: member, messageId: placeholder.id, text: userText));
    }
    state = state.copyWith(messages: _capped([...state.messages, userMessage, ...placeholders]));
    _schedulePersist();
    for (final task in tasks) {
      _queue.add(task);
    }
    _drainQueue();
  }

  List<TeamChatMessage> _capped(List<TeamChatMessage> messages) =>
      messages.length <= maxMessages ? messages : messages.sublist(messages.length - maxMessages);

  void _drainQueue() {
    while (_active < maxConcurrent) {
      final idx = _queue.indexWhere((t) => !_busyMembers.contains(t.member.id));
      if (idx < 0) return;
      final task = _queue.removeAt(idx);
      _busyMembers.add(task.member.id);
      _active++;
      unawaited(
        _runMemberTask(task).whenComplete(() {
          _busyMembers.remove(task.member.id);
          _active--;
          _drainQueue();
        }),
      );
    }
  }

  /// Settings read fresh at dispatch. When a main conversation is open, its
  /// agent preset (the role-card prompt), permission, next model and cwd are
  /// the only source. With no open conversation, use the new-chat picks.
  Future<_MainChatProfile> _readMainChatProfile(DshClient client) async {
    final current = ref.read(currentSessionProvider);
    if (current != null) {
      final projections = await client.projections(current);
      final sessions = ref.read(sessionsProvider).value ?? const <SessionSummary>[];
      SessionSummary? summary;
      for (final s in sessions) {
        if (s.sessionId == current) {
          summary = s;
          break;
        }
      }
      final next = projections?.nextModel;
      return _MainChatProfile(
        agentPreset: projections?.agentPreset ?? summary?.projections.agentPreset,
        permission: projections?.permissionPreset ?? summary?.projections.permissionPreset,
        model: next == null
            ? null
            : TeamModelBinding(provider: next.provider, model: next.model, reasoningEffort: next.reasoningEffort),
        cwd: summary?.cwd,
      );
    }
    final picks = ref.read(pendingNewChatModesProvider);
    final pendingModel = ref.read(pendingModelProvider);
    return _MainChatProfile(
      agentPreset: _resolvePendingPreset(),
      permission: picks.permission,
      model: pendingModel == null
          ? null
          : TeamModelBinding(
              provider: pendingModel.provider,
              model: pendingModel.model,
              reasoningEffort: pendingModel.reasoningEffort,
            ),
    );
  }

  String? _resolvePendingPreset() {
    final all = ref.read(agentPresetsProvider).value;
    final picked = ref.read(pendingNewChatModesProvider).preset;
    if (all == null) return picked;
    final presets = newChatPresets(all);
    if (picked != null && presets.any((p) => p.id == picked && p.broken == null)) return picked;
    if (presets.any((p) => p.isDefault)) return null;
    final fallback = defaultPreset(presets);
    return fallback != null && fallback.broken == null ? fallback.id : null;
  }

  Future<void> _runMemberTask(_TeamTask task) async {
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) {
      _finish(task.messageId, '无法连接当前主机，请先连接主控。', TeamMessageStatus.failed);
      return;
    }
    final member = task.member;
    String sessionId = state.memberSessions[member.id] ?? '';
    try {
      final profile = await _readMainChatProfile(client);
      sessionId = await _ensureSession(client, member, sessionId, profile);
      state = state.copyWith(memberSessions: {...state.memberSessions, member.id: sessionId});
      _setMessage(task.messageId, sessionId: sessionId);
      await _applyBinding(client, sessionId, member, profile);

      // The person's message is sent verbatim. The role-card system prompt is
      // supplied by the Host from the same preset the main chat uses; no
      // team identity, mode, or group history is prefixed to it.
      final result = await _runTurn(client, sessionId, task.messageId, task.text, null);
      _finish(task.messageId, result.trim().isEmpty ? '（本轮没有返回文本内容。）' : result.trim(), TeamMessageStatus.done);
      unawaited(_afterTurn(client, member.id, sessionId));
    } on Object catch (error) {
      _finish(task.messageId, _friendlyError(error), TeamMessageStatus.failed);
    }
  }

  Future<String> _ensureSession(
    DshClient client,
    TeamMemberSpec member,
    String cached,
    _MainChatProfile profile,
  ) async {
    if (cached.isNotEmpty) {
      SessionProjections? old;
      try {
        old = await client.projections(cached);
      } on Object {
        old = null;
      }
      if (old != null && old.agentPreset == profile.agentPreset) {
        await _applyPermission(client, cached, old.permissionPreset, profile.permission);
        return cached;
      }
      // The role-card preset changed (or this is an old fixed-prompt
      // session): make a fresh group chat under the main chat's preset.
    }
    final created = await client.createSession(cwd: profile.cwd, agentPreset: profile.agentPreset);
    try {
      await client.renameSession(created.sessionId, '群聊 · ${member.name}');
    } on Object {
      // Renaming is cosmetic; the member still works with its session id.
    }
    await _applyPermission(client, created.sessionId, null, profile.permission);
    return created.sessionId;
  }

  Future<void> _applyPermission(
    DshClient client,
    String sessionId,
    String? current,
    String? target,
  ) async {
    if (target == null || target.isEmpty || target == 'custom' || current == target) return;
    final result = await client.setPermissionPreset(sessionId, target);
    if (!result.success) {
      throw DshRemoteException('permission/preset', result.text ?? '无法应用主聊天的权限预设');
    }
  }

  Future<void> _applyBinding(
    DshClient client,
    String sessionId,
    TeamMemberSpec member,
    _MainChatProfile profile,
  ) async {
    // Unbound members follow the main chat's current model, not a stale
    // binding left on the team session by an earlier dispatch.
    final binding = member.binding ?? profile.model;
    ModelSelection? selection = binding == null
        ? null
        : ModelSelection(provider: binding.provider, model: binding.model, reasoningEffort: binding.reasoningEffort);
    if (selection == null) {
      try {
        selection = (await client.listModels()).defaultSelection;
      } on Object {
        selection = null;
      }
    }
    if (selection == null) return;
    // The master thinking level applies to team members exactly as it does to
    // the main chat: map the level onto whatever effort this model offers.
    final mode = ref.read(thinkingModeProvider);
    if (mode.enabled) {
      ModelCatalog? catalog = ref.read(modelCatalogProvider).value;
      if (catalog == null) {
        try {
          catalog = await client.listModels();
        } on Object {
          catalog = null;
        }
      }
      selection = applyThinkingMode(selection, findModel(catalog, selection), mode);
    }
    await client.setModel(
      sessionId,
      provider: selection.provider,
      model: selection.model,
      reasoningEffort: selection.reasoningEffort,
    );
  }

  /// Runs after a member turn: compacts the session once it reaches the
  /// configured context threshold, with the same growth guard the main chat
  /// uses so a compaction that cannot shrink the prompt never loops.
  Future<void> _afterTurn(DshClient client, String memberId, String sessionId) async {
    try {
      final projections = await client.projections(sessionId);
      if (projections == null || !ref.mounted) return;
      final saver = ref.read(contextSaverProvider);
      final usage = SessionUsage.fromProjections(projections.values);
      final billed = usage.input + usage.output;
      if (billed > 0 && ref.mounted) {
        state = state.copyWith(memberTokens: {...state.memberTokens, memberId: billed});
        _schedulePersist();
      }
      if (!shouldAutoCompact(saver, usage, running: false)) return;
      final window = usage.contextWindow;
      final tokens = usage.contextTokens;
      if (window == null || tokens == null) return;
      final mark = _autoCompactMark[sessionId];
      if (mark != null) {
        if (tokens <= mark) {
          if (tokens < mark) _autoCompactMark[sessionId] = tokens;
          return;
        }
        if (tokens - mark < autoCompactGrowth(window)) return;
      }
      _autoCompactMark[sessionId] = tokens;
      await client.executeCommand(sessionId, '/compact');
    } catch (_) {
      // A failed compaction leaves the conversation usable; a later turn retries.
    }
  }

  Future<String> _runTurn(DshClient client, String sessionId, String messageId, String prompt, String? stageLabel) async {
    final transcript = ChatTranscript();
    final snapshotReady = Completer<void>();
    final done = Completer<String>();
    var initialCursor = -1;
    var skipEnds = 0;
    var seenSnapshot = false;
    final handledRequests = <String>{};
    // Observed from the start: an error before the prompt is awaited must not
    // become an unhandled future error.
    final reply = done.future.timeout(
      const Duration(minutes: 12),
      onTimeout: () => throw TimeoutException('成员在 12 分钟内没有完成回复'),
    );
    unawaited(reply.then((_) {}, onError: (Object _) {}));
    final sub = client.watch(
      sessionId,
      options: WatchOptions(
        includeHostEvents: true,
        // The member session is a background session on the Host; without
        // activation the Host never promotes it and the turn never starts.
        activate: true,
        activationAllowed: () => ref.mounted,
      ),
    ).listen(
      (event) {
        if (event is ApprovalRequestedEvent) {
          final request = event.request;
          if (handledRequests.add(request.eventId)) {
            unawaited(client.respondApproval(request, ApprovalDecision.allowOnce).catchError((Object _) {}));
          }
          return;
        }
        if (event is UserQuestionRequestedEvent) {
          final request = event.request;
          if (handledRequests.add(request.eventId)) {
            unawaited(
              client.rejectQuestion(
                request,
                name: 'UserQuestionError',
                message: '团队会话自动运行中，不等待人工确认；请按你的最佳判断继续。',
                code: 'TEAM_AUTO',
              ).catchError((Object _) {}),
            );
          }
          return;
        }
        if (event is SessionErrorEvent) {
          if (!done.isCompleted) done.completeError(DshRemoteException('session-error', event.message));
          return;
        }
        if (event is SessionSnapshotEvent) {
          final first = !seenSnapshot;
          if (first) {
            initialCursor = event.cursor;
            seenSnapshot = true;
          }
          transcript.apply(event);
          if (first) {
            skipEnds = transcript.running ? 1 : 0;
            snapshotReady.complete();
          }
          return;
        }
        if (event is ConnectionStateEvent) {
          if (!done.isCompleted &&
              (event.state == DshConnectionState.closed || event.state == DshConnectionState.unauthorized)) {
            done.completeError(DshRemoteException('connection-${event.state.name}', '成员会话连接已断开，请检查主控连接'));
          }
          return;
        }
        // Events before the first snapshot have no owned cursor yet.
        if (!seenSnapshot) return;
        transcript.apply(event);
        if (event is TurnEndedEvent && event.seq > initialCursor) {
          if (skipEnds > 0) {
            skipEnds--;
            return;
          }
          if (event.reason.isError) {
            final failure = event.reason.error;
            if (!done.isCompleted) {
              done.completeError(
                failure == null
                    ? DshRemoteException('turn-error', '成员回合因模型错误结束')
                    : DshRemoteException(failure.code, failure.message.isEmpty ? '成员模型调用失败' : failure.message),
              );
            }
            return;
          }
          if (!done.isCompleted) done.complete(_latestAssistantText(transcript) ?? '');
          return;
        }
        final text = _latestAssistantText(transcript);
        if (text != null) _progress(messageId, text, stageLabel);
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error);
      },
      onDone: () {
        if (!done.isCompleted) {
          final text = _latestAssistantText(transcript);
          if (text != null) {
            done.complete(text);
          } else {
            done.completeError(DshRemoteException('disconnected', '成员会话连接已断开，未收到回复'));
          }
        }
      },
    );
    try {
      await snapshotReady.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw TimeoutException('成员会话同步超时，请检查主控连接'),
      );
      final requestId = newTeamId('team-prompt');
      await client.prompt(sessionId, prompt, requestId: requestId);
      return await reply;
    } finally {
      await sub.cancel();
    }
  }

  String? _latestAssistantText(ChatTranscript transcript) {
    for (final item in transcript.items.reversed) {
      if (item is AssistantChatItem && item.text.trim().isNotEmpty) return item.text;
    }
    return null;
  }

  void _progress(String messageId, String text, String? stageLabel) {
    if (!ref.mounted) return;
    final now = DateTime.now();
    final last = _progressAt[messageId];
    if (last != null && now.difference(last) < const Duration(milliseconds: 100)) return;
    _progressAt[messageId] = now;
    _setMessage(messageId, text: text, stage: stageLabel);
  }

  void _setMessage(String messageId, {String? text, String? status, String? sessionId, String? stage}) {
    if (!ref.mounted) return;
    final next = [
      for (final m in state.messages)
        if (m.id == messageId)
          TeamChatMessage(
            id: m.id,
            senderId: m.senderId,
            senderName: m.senderName,
            role: m.role,
            kind: m.kind,
            text: text ?? m.text,
            createdAt: m.createdAt,
            status: status == null ? m.status : TeamMessageStatus.values.where((s) => s.name == status).firstOrNull ?? m.status,
            sessionId: sessionId ?? m.sessionId,
            stage: stage ?? m.stage,
          )
        else
          m,
    ];
    state = state.copyWith(messages: _capped(next));
  }

  void _finish(String messageId, String text, TeamMessageStatus status) {
    _progressAt.remove(messageId);
    _setMessage(messageId, text: text, status: status.name, stage: status == TeamMessageStatus.done ? null : 'error');
    _schedulePersist();
  }

  String _friendlyError(Object error) {
    if (error is DshRemoteException) {
      final raw = '${error.code} ${error.message}'.toLowerCase();
      if (raw.contains('agent-preset') || raw.contains('agent preset') || raw.contains('preset')) {
        return '主聊天当前使用的角色卡 / 智能体预设不可用，请先在主聊天确认预设能正常加载。\n（${error.code}）';
      }
      if (raw.contains('余额') || raw.contains('billing') || raw.contains('insufficient')) {
        return '成员模型账户余额不足或鉴权失败，请在主聊天或成员模型绑定中切换到可用的供应商 / 模型。\n（${error.code}）';
      }
      if (raw.contains('credential') || raw.contains('auth') || raw.contains('401') || raw.contains('403')) {
        return '模型供应商鉴权失败：请检查该成员模型绑定的 API Key / 供应商配置。\n（${error.code}）';
      }
      if (raw.contains('timeout') || raw.contains('timed out') || raw.contains('connect')) {
        return '成员模型请求超时或网络不可达，请检查主控网络或切换模型。\n（${error.code}）';
      }
      if (raw.contains('model')) return '模型不可用或不存在：请检查成员的模型绑定。\n（${error.code}）';
      if (raw.contains('rate') || raw.contains('429')) return '供应商速率限制或额度不足，请稍后重试。\n（${error.code}）';
      return '${error.code}: ${error.message}';
    }
    if (error is TimeoutException) return '${error.message}。';
    return error.toString();
  }
}

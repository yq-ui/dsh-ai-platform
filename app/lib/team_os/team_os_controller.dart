import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/connection_state.dart';
import '../state/sessions_state.dart';
import 'brain_modes.dart';
import 'team_models.dart';

final teamOsProvider = NotifierProvider<TeamOsController, TeamOsState>(TeamOsController.new);

class _TeamTask {
  const _TeamTask({required this.member, required this.messageId, required this.text, required this.history});
  final TeamMemberSpec member;
  final String messageId;
  final String text;
  final String history;
}

/// The group chat runtime. Every enabled member owns a stable DSH session;
/// changing its model binding only changes that session's next model call.
/// A group message is routed by explicit `@name` mentions (no mention: the
/// lead). Each member's reply is streamed from its own real session.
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

    final history = _recentHistory(state.messages);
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
      tasks.add(_TeamTask(member: member, messageId: placeholder.id, text: clean, history: history));
    }
    state = state.copyWith(messages: _capped([...state.messages, userMessage, ...placeholders]));
    _schedulePersist();
    for (final task in tasks) {
      _queue.add(task);
    }
    _drainQueue();
  }

  String _recentHistory(List<TeamChatMessage> messages) {
    final rows = messages.where((m) => m.text.trim().isNotEmpty).toList();
    final tail = rows.length > 10 ? rows.sublist(rows.length - 10) : rows;
    final out = StringBuffer();
    for (final m in tail) {
      final flat = m.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final clipped = flat.length > 600 ? '${flat.substring(0, 600)}…' : flat;
      out.writeln('${m.senderName}: $clipped');
    }
    return out.toString().trim();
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

  Future<void> _runMemberTask(_TeamTask task) async {
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) {
      _finish(task.messageId, '无法连接当前主机，请先连接主控。', TeamMessageStatus.failed);
      return;
    }
    final member = task.member;
    final mode = member.mode;
    String sessionId = state.memberSessions[member.id] ?? '';
    try {
      sessionId = await _ensureSession(client, member, sessionId);
      state = state.copyWith(memberSessions: {...state.memberSessions, member.id: sessionId});
      _setMessage(task.messageId, sessionId: sessionId);
      await _applyBinding(client, sessionId, member);

      final stages = mode.stages.isEmpty
          ? const [BrainStage('执行', '')]
          : mode.stages;
      var finalText = '';
      for (var i = 0; i < stages.length; i++) {
        final stage = stages[i];
        final label = stages.length > 1 ? '${i + 1}/${stages.length} ${stage.label}' : null;
        final prompt = i == 0
            ? _initialPrompt(member, mode, task, stage, multi: stages.length > 1)
            : _continuePrompt(member, mode, stage, multi: true);
        final result = await _runTurn(client, sessionId, task.messageId, prompt, label);
        if (result.trim().isNotEmpty) finalText = result.trim();
      }
      _finish(task.messageId, finalText.trim().isEmpty ? '（本轮没有返回文本内容。）' : finalText.trim(), TeamMessageStatus.done);
    } on Object catch (error) {
      _finish(task.messageId, _friendlyError(error), TeamMessageStatus.failed);
    }
  }

  Future<String> _ensureSession(DshClient client, TeamMemberSpec member, String cached) async {
    if (cached.isNotEmpty) {
      try {
        final projections = await client.projections(cached);
        if (projections != null) return cached;
      } on Object {
        // Fall through: a deleted session is recreated under the same member id.
      }
    }
    final sessions = ref.read(sessionsProvider).value ?? const <SessionSummary>[];
    final current = ref.read(currentSessionProvider);
    String? cwd;
    for (final s in sessions) {
      if (s.sessionId == current) {
        cwd = s.cwd;
        break;
      }
    }
    final created = await client.createSession(cwd: cwd);
    try {
      await client.renameSession(created.sessionId, '群聊 · ${member.name}');
    } on Object {
      // Renaming is cosmetic; the member still works with its session id.
    }
    return created.sessionId;
  }

  Future<void> _applyBinding(DshClient client, String sessionId, TeamMemberSpec member) async {
    final binding = member.binding;
    if (binding == null) {
      // “Follow host default” must not silently keep a previously bound
      // vendor model on the member's session.
      final catalog = await client.listModels();
      final fallback = catalog.defaultSelection;
      if (fallback != null) {
        await client.setModel(
          sessionId,
          provider: fallback.provider,
          model: fallback.model,
          reasoningEffort: fallback.reasoningEffort,
        );
      }
      return;
    }
    await client.setModel(
      sessionId,
      provider: binding.provider,
      model: binding.model,
      reasoningEffort: binding.reasoningEffort,
    );
  }

  String _initialPrompt(TeamMemberSpec member, BrainMode mode, _TeamTask task, BrainStage stage, {required bool multi}) {
    final peers = state.enabled.map((m) => m.name).join('、');
    final b = StringBuffer();
    b.writeln('你在 DSH Agent Team 的一个多智能体团队群聊中，以成员身份直接回答群里的用户。');
    b.writeln('成员身份：${member.name}；称号：${member.title}；团队角色：${member.role.label}；部门：${member.department}。');
    b.writeln('重要：成员名称只是团队称号与显示名，不代表任何模型厂商。你的实际模型由宿主会话绑定，请不要声称自己是某个厂商的模型。');
    b.writeln('你的大脑工作模式：${mode.name}（${mode.categoryLabel}）。${mode.summary}');
    b.writeln('模式协议：${mode.protocol}');
    b.writeln('群成员：$peers。');
    if (task.history.isNotEmpty) {
      b.writeln('最近群聊上下文：');
      b.writeln(task.history);
    }
    b.writeln('用户本轮消息：');
    b.writeln(task.text);
    if (multi) {
      b.writeln('本次按多阶段执行，当前阶段：${stage.label}。${stage.instruction}');
    }
    b.writeln('你可以使用当前会话获授权的工具、Linux、Python、Skills、Plugins 和 MCP；只在必要时调用。');
    b.writeln('只输出面向群聊用户的最终交付内容；不要泄露隐藏思维链。若使用了工具或证据，请给简明结果与验证。');
    return b.toString();
  }

  String _continuePrompt(TeamMemberSpec member, BrainMode mode, BrainStage stage, {required bool multi}) =>
      '继续以 ${member.name}（${mode.name}）执行下一阶段「${stage.label}」：${stage.instruction}\n'
      '基于你上一步在同一会话中的结果完成任务，只输出本阶段最终交付。';

  Future<String> _runTurn(DshClient client, String sessionId, String messageId, String prompt, String? stageLabel) async {
    final transcript = ChatTranscript();
    final snapshotReady = Completer<void>();
    final done = Completer<String>();
    var initialCursor = -1;
    var skipEnds = 0;
    var seenSnapshot = false;
    final sub = client.watch(
      sessionId,
      options: const WatchOptions(includeHostEvents: false),
    ).listen(
      (event) {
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
        if (event is ConnectionStateEvent) return;
        // Events before the first snapshot have no owned cursor yet.
        if (!seenSnapshot) return;
        transcript.apply(event);
        if (event is TurnEndedEvent && event.seq > initialCursor) {
          if (skipEnds > 0) {
            skipEnds--;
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
        if (!done.isCompleted) done.complete(_latestAssistantText(transcript) ?? '');
      },
    );
    try {
      await snapshotReady.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw TimeoutException('成员会话同步超时，请检查主控连接'),
      );
      final requestId = newTeamId('team-prompt');
      await client.prompt(sessionId, prompt, requestId: requestId);
      return await done.future.timeout(
        const Duration(minutes: 12),
        onTimeout: () => throw TimeoutException('成员在 12 分钟内没有完成回复'),
      );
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
      if (raw.contains('credential') || raw.contains('auth') || raw.contains('401') || raw.contains('403')) {
        return '模型供应商鉴权失败：请检查该成员模型绑定的 API Key / 供应商配置。\n（${error.code}）';
      }
      if (raw.contains('model')) return '模型不可用或不存在：请检查成员的模型绑定。\n（${error.code}）';
      if (raw.contains('rate') || raw.contains('429')) return '供应商速率限制或额度不足，请稍后重试。\n（${error.code}）';
      return '${error.code}: ${error.message}';
    }
    if (error is TimeoutException) return '${error.message}。';
    return error.toString();
  }
}

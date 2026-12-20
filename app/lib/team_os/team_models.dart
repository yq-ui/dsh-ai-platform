import 'dart:convert';

import 'brain_modes.dart';

enum TeamRole { lead, admin, member }

extension TeamRoleLabel on TeamRole {
  String get label => switch (this) { TeamRole.lead => '群主', TeamRole.admin => '管理员', TeamRole.member => '成员' };
  String get wire => name;
}

/// Actual model for a member. Deliberately independent of [TeamMemberSpec.name]:
/// 'Claude', 'GPT', 'Gemini' and 'Kimi' are display identities, not vendors.
class TeamModelBinding {
  const TeamModelBinding({required this.provider, required this.model, this.reasoningEffort});

  final String provider;
  final String model;
  final String? reasoningEffort;

  Map<String, Object?> toJson() => {
    'provider': provider,
    'model': model,
    if (reasoningEffort != null) 'reasoningEffort': reasoningEffort,
  };

  static TeamModelBinding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final provider = raw['provider'];
    final model = raw['model'];
    if (provider is! String || model is! String || provider.isEmpty || model.isEmpty) return null;
    return TeamModelBinding(provider: provider, model: model, reasoningEffort: raw['reasoningEffort'] as String?);
  }

  String get short => model.split('/').last;
}

class TeamMemberSpec {
  const TeamMemberSpec({
    required this.id,
    required this.name,
    required this.role,
    required this.title,
    required this.department,
    required this.description,
    required this.modeId,
    this.binding,
    this.enabled = true,
    this.builtIn = true,
  });

  final String id;
  final String name;
  final TeamRole role;
  final String title;
  final String department;
  final String description;
  final String modeId;
  final TeamModelBinding? binding;
  final bool enabled;
  final bool builtIn;

  BrainMode get mode => BrainModes.byId(modeId);

  TeamMemberSpec copyWith({
    String? name,
    TeamRole? role,
    String? title,
    String? department,
    String? description,
    String? modeId,
    TeamModelBinding? binding,
    bool clearBinding = false,
    bool? enabled,
  }) => TeamMemberSpec(
    id: id,
    name: name ?? this.name,
    role: role ?? this.role,
    title: title ?? this.title,
    department: department ?? this.department,
    description: description ?? this.description,
    modeId: modeId ?? this.modeId,
    binding: clearBinding ? null : (binding ?? this.binding),
    enabled: enabled ?? this.enabled,
    builtIn: builtIn,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'role': role.wire,
    'title': title,
    'department': department,
    'description': description,
    'modeId': modeId,
    if (binding != null) 'binding': binding!.toJson(),
    'enabled': enabled,
    'builtIn': builtIn,
  };

  static TeamMemberSpec? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || name is! String || id.isEmpty || name.isEmpty) return null;
    final role = TeamRole.values.where((r) => r.name == raw['role']).firstOrNull ?? TeamRole.member;
    return TeamMemberSpec(
      id: id,
      name: name,
      role: role,
      title: raw['title'] as String? ?? role.label,
      department: raw['department'] as String? ?? '未分组',
      description: raw['description'] as String? ?? '',
      modeId: raw['modeId'] as String? ?? BrainModes.fallbackId,
      binding: TeamModelBinding.fromJson(raw['binding']),
      enabled: raw['enabled'] != false,
      builtIn: raw['builtIn'] == true,
    );
  }
}

enum TeamMessageKind { user, assistant, system }

enum TeamMessageStatus { done, running, failed }

class TeamChatMessage {
  const TeamChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.kind,
    required this.text,
    required this.createdAt,
    this.role = TeamRole.member,
    this.status = TeamMessageStatus.done,
    this.sessionId,
    this.stage,
  });

  final String id;
  final String senderId;
  final String senderName;
  final TeamRole role;
  final TeamMessageKind kind;
  final String text;
  final DateTime createdAt;
  final TeamMessageStatus status;
  final String? sessionId;
  final String? stage;

  bool get fromUser => kind == TeamMessageKind.user;
  bool get busy => status == TeamMessageStatus.running;

  TeamChatMessage copyWith({String? text, TeamMessageStatus? status, String? sessionId, String? stage}) => TeamChatMessage(
    id: id,
    senderId: senderId,
    senderName: senderName,
    role: role,
    kind: kind,
    text: text ?? this.text,
    createdAt: createdAt,
    status: status ?? this.status,
    sessionId: sessionId ?? this.sessionId,
    stage: stage ?? this.stage,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'senderId': senderId,
    'senderName': senderName,
    'role': role.wire,
    'kind': kind.name,
    'text': text,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'status': status.name,
    if (sessionId != null) 'sessionId': sessionId,
    if (stage != null) 'stage': stage,
  };

  static TeamChatMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final text = raw['text'];
    if (id is! String || text is! String) return null;
    final role = TeamRole.values.where((r) => r.name == raw['role']).firstOrNull ?? TeamRole.member;
    final kind = TeamMessageKind.values.where((k) => k.name == raw['kind']).firstOrNull ?? TeamMessageKind.user;
    final status = TeamMessageStatus.values.where((s) => s.name == raw['status']).firstOrNull ?? TeamMessageStatus.done;
    return TeamChatMessage(
      id: id,
      senderId: raw['senderId'] as String? ?? 'unknown',
      senderName: raw['senderName'] as String? ?? '未知',
      role: role,
      kind: kind,
      text: text,
      createdAt: DateTime.fromMillisecondsSinceEpoch(raw['createdAt'] as int? ?? 0),
      status: status,
      sessionId: raw['sessionId'] as String?,
      stage: raw['stage'] as String?,
    );
  }
}

class TeamOsState {
  /// Bumped when the member-session contract changes. Schema 2 moves every
  /// member onto a session created with the main chat's own agent preset, so
  /// sessions created by the old fixed-prompt build are not reused.
  static const sessionSchema = 2;

  const TeamOsState({
    required this.members,
    this.messages = const [],
    this.memberSessions = const {},
    this.memberTokens = const {},
    this.loaded = false,
  });

  final List<TeamMemberSpec> members;
  final List<TeamChatMessage> messages;

  /// Stable member id -> DSH session id. A member's brain/model can change
  /// without replacing its identity or existing conversation.
  final Map<String, String> memberSessions;

  /// Member id -> total tokens that member's session has billed (input +
  /// output, as the Host reports them). Shown in the team header.
  final Map<String, int> memberTokens;
  final bool loaded;

  int get totalTokens => memberTokens.values.fold(0, (sum, value) => sum + value);

  TeamMemberSpec? get lead => members.where((m) => m.role == TeamRole.lead).firstOrNull;
  List<TeamMemberSpec> get enabled => [for (final m in members) if (m.enabled) m];

  TeamMemberSpec? byId(String id) => members.where((m) => m.id == id).firstOrNull;
  TeamMemberSpec? byName(String name) => members
      .where((m) => m.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;

  TeamOsState copyWith({
    List<TeamMemberSpec>? members,
    List<TeamChatMessage>? messages,
    Map<String, String>? memberSessions,
    Map<String, int>? memberTokens,
    bool? loaded,
  }) => TeamOsState(
    members: members ?? this.members,
    messages: messages ?? this.messages,
    memberSessions: memberSessions ?? this.memberSessions,
    memberTokens: memberTokens ?? this.memberTokens,
    loaded: loaded ?? this.loaded,
  );

  Map<String, Object?> toJson() => {
    'schema': sessionSchema,
    'members': [for (final m in members) m.toJson()],
    'messages': [for (final m in messages) m.toJson()],
    'sessions': memberSessions,
    'tokens': memberTokens,
  };

  static TeamOsState? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final stored = [for (final e in (raw['members'] as List? ?? const [])) ?TeamMemberSpec.fromJson(e)];
    final members = stored.isNotEmpty ? stored : defaultTeamMembers();
    final messages = [for (final e in (raw['messages'] as List? ?? const [])) ?TeamChatMessage.fromJson(e)];
    final sessions = <String, String>{};
    if (raw['schema'] == sessionSchema && raw['sessions'] is Map) {
      for (final entry in (raw['sessions'] as Map).entries) {
        if (entry.key is String && entry.value is String) sessions[entry.key as String] = entry.value as String;
      }
    }
    final tokens = <String, int>{};
    if (raw['tokens'] is Map) {
      for (final entry in (raw['tokens'] as Map).entries) {
        if (entry.key is String && entry.value is num) tokens[entry.key as String] = (entry.value as num).toInt();
      }
    }
    // A turn that was running when the app died cannot still be streaming.
    final cleaned = [
      for (final m in messages)
        m.status == TeamMessageStatus.running
            ? m.copyWith(text: m.text.isEmpty ? '应用重启，上一轮已中断。' : '${m.text}\n\n（应用重启，上一轮已中断）', status: TeamMessageStatus.failed)
            : m,
    ];
    return TeamOsState(
      members: members,
      messages: cleaned,
      memberSessions: sessions,
      memberTokens: tokens,
      loaded: true,
    );
  }
}

List<TeamMemberSpec> defaultTeamMembers() => const [
  TeamMemberSpec(
    id: 'claude', name: 'Claude', role: TeamRole.lead, title: '群主', department: '指挥中心',
    description: '中央调度器：拆解需求、分派任务、监督、整合与验收。', modeId: 'orchestrator',
  ),
  TeamMemberSpec(
    id: 'gpt', name: 'GPT', role: TeamRole.admin, title: '工程主管', department: '软件工程部',
    description: '负责代码、架构、评审、根因分析与回归。', modeId: 'swe-supervisor',
  ),
  TeamMemberSpec(
    id: 'gemini', name: 'Gemini', role: TeamRole.admin, title: '工作流主管', department: '并行调度部',
    description: '负责依赖图、并行拆分、多路径协作。', modeId: 'workflow-supervisor',
  ),
  TeamMemberSpec(
    id: 'kimi', name: 'Kimi', role: TeamRole.admin, title: '群体协调主管', department: '协作验证部',
    description: '负责成员分工、交接、共享工作区与独立验证。', modeId: 'swarm-supervisor',
  ),
  TeamMemberSpec(id: 'qwen', name: 'Qwen', role: TeamRole.member, title: '编程执行', department: '软件工程部', description: 'CodeAct 编程执行成员。', modeId: 'codeact'),
  TeamMemberSpec(id: 'deepseek', name: 'DeepSeek', role: TeamRole.member, title: '高级推理', department: '推理部', description: '高级推理与工具执行成员。', modeId: 'deep-reasoner'),
  TeamMemberSpec(id: 'react', name: 'ReAct', role: TeamRole.member, title: '自主行动', department: '推理部', description: '观察—推理—行动循环。', modeId: 'react'),
  TeamMemberSpec(id: 'tot', name: 'ToT', role: TeamRole.member, title: '多路径思考', department: '推理部', description: '思维树分支与评估。', modeId: 'tot'),
  TeamMemberSpec(id: 'lats', name: 'LATS', role: TeamRole.member, title: '树搜索', department: '推理部', description: '价值评估与回溯搜索。', modeId: 'lats'),
  TeamMemberSpec(id: 'got', name: 'GoT', role: TeamRole.member, title: '图思考', department: '推理部', description: '图结构聚合与回边检查。', modeId: 'got'),
  TeamMemberSpec(id: 'reflexion', name: 'Reflexion', role: TeamRole.member, title: '反思纠错', department: '质量部', description: '尝试—反思—修正。', modeId: 'reflexion'),
  TeamMemberSpec(id: 'self-consistency', name: 'Self-Consistency', role: TeamRole.member, title: '交叉验证', department: '质量部', description: '多路径投票验证。', modeId: 'self-consistency'),
  TeamMemberSpec(id: 'debate', name: 'Debate', role: TeamRole.member, title: '多智能体辩论', department: '质量部', description: '正反质询与裁判。', modeId: 'debate'),
  TeamMemberSpec(id: 'rewoo', name: 'ReWOO', role: TeamRole.member, title: '计划执行解耦', department: '推理部', description: '先列证据计划再执行。', modeId: 'rewoo'),
  TeamMemberSpec(id: 'llmcompiler', name: 'LLMCompiler', role: TeamRole.member, title: '依赖图并行', department: '并行调度部', description: '把任务编译为依赖图执行。', modeId: 'llmcompiler'),
  TeamMemberSpec(id: 'swe-agent', name: 'SWE-Agent', role: TeamRole.member, title: '软件工程', department: '软件工程部', description: '定位、补丁与回归。', modeId: 'swe-agent'),
  TeamMemberSpec(id: 'agentcoder', name: 'AgentCoder', role: TeamRole.member, title: '代码与测试协作', department: '软件工程部', description: '实现—测试—修复。', modeId: 'agentcoder'),
  TeamMemberSpec(id: 'alpha-codium', name: 'AlphaCodium', role: TeamRole.member, title: '测试驱动生成', department: '软件工程部', description: '规格与验收用例先行。', modeId: 'alpha-codium'),
  TeamMemberSpec(id: 'spec-driven', name: 'Spec-Driven', role: TeamRole.member, title: '规格驱动', department: '软件工程部', description: '规格、契约与实现对齐。', modeId: 'spec-driven'),
  TeamMemberSpec(id: 'architect-coder', name: 'Architect-Coder', role: TeamRole.member, title: '架构协作', department: '软件工程部', description: '架构师与程序员协作。', modeId: 'architect-coder'),
  TeamMemberSpec(id: 'debugger', name: 'Debugger', role: TeamRole.member, title: '根因分析', department: '质量部', description: '复现、定位、最小修复。', modeId: 'debugger'),
  TeamMemberSpec(id: 'code-review', name: 'Code Review', role: TeamRole.member, title: '审查修复', department: '质量部', description: '代码审查与修复。', modeId: 'code-review-repair'),
  TeamMemberSpec(id: 'reverse-analysis', name: 'Reverse Analysis', role: TeamRole.member, title: '逆向分析', department: '安全部', description: '静态与动态逆向分析。', modeId: 'reverse-analysis'),
  TeamMemberSpec(id: 'threat-modeling', name: 'Threat Modeling', role: TeamRole.member, title: '威胁建模', department: '安全部', description: '资产、边界与威胁。', modeId: 'threat-modeling'),
  TeamMemberSpec(id: 'taint-tracking', name: 'Taint Tracking', role: TeamRole.member, title: '污点分析', department: '安全部', description: '数据流与危险汇点。', modeId: 'taint-tracking'),
  TeamMemberSpec(id: 'fuzzing', name: 'Fuzzing', role: TeamRole.member, title: '模糊测试', department: '安全部', description: '语料、覆盖率与崩溃。', modeId: 'fuzzing'),
  TeamMemberSpec(id: 'patch-verify', name: 'Patch Verify', role: TeamRole.member, title: '修复验证', department: '安全部', description: '补丁、回归与验证。', modeId: 'patch-verify'),
];

/// Result of resolving `@成员` and `@所有人` in a group message.
class TeamMentionMatch {
  const TeamMentionMatch({required this.members, required this.all, required this.unknown});
  final List<TeamMemberSpec> members;
  final bool all;
  final List<String> unknown;
}

/// Matches names longest-first so `@Self-Consistency` never resolves as a
/// shorter `@Self`. `@所有人` / `@all` addresses every enabled member.
TeamMentionMatch resolveTeamMentions(String text, List<TeamMemberSpec> members) {
  final enabled = [for (final m in members) if (m.enabled) m];
  final sorted = [...enabled]..sort((a, b) => b.name.length.compareTo(a.name.length));
  final hit = <String, TeamMemberSpec>{};
  final unknown = <String>[];
  var all = false;
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) != 0x40) continue;
    // Chinese often puts @ directly after a character (`帮我@GPT`); only an
    // ASCII name character before it is treated as not starting a mention.
    if (i > 0 && _isNameUnit(text.codeUnitAt(i - 1))) continue;
    final rest = text.substring(i + 1);
    if (rest.startsWith('所有人')) { all = true; continue; }
    if (rest.toLowerCase().startsWith('all') && (rest.length == 3 || _isMentionBoundary(rest.codeUnitAt(3)))) {
      all = true;
      continue;
    }
    var matched = false;
    for (final m in sorted) {
      if (rest.toLowerCase().startsWith(m.name.toLowerCase())) {
        final end = m.name.length;
        if (end < rest.length && !_isMentionBoundary(rest.codeUnitAt(end))) continue;
        hit[m.id] = m;
        matched = true;
        break;
      }
    }
    if (!matched) {
      final token = rest.split(RegExp(r'\s')).first;
      if (token.isNotEmpty && token.length <= 32) unknown.add(token);
    }
  }
  final selected = all ? enabled : [for (final m in enabled) if (hit.containsKey(m.id)) m];
  return TeamMentionMatch(members: selected, all: all, unknown: unknown);
}

bool _isNameUnit(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    unit == 0x5F ||
    unit == 0x2D;

bool _isMentionBoundary(int unit) => !_isNameUnit(unit);

/// Finds the `@query` being typed before [caret]. Returns null outside a
/// mention token. Used by the group composer's picker.
({int start, int end, String query})? activeTeamMentionQuery(String text, int caret) {
  if (caret < 1 || caret > text.length) return null;
  final lineStart = text.lastIndexOf('\n', caret - 1) + 1;
  final at = text.lastIndexOf('@', caret - 1);
  if (at < lineStart) return null;
  if (at > lineStart && _isNameUnit(text.codeUnitAt(at - 1))) return null;
  final query = text.substring(at + 1, caret);
  if (query.contains(RegExp(r'\s'))) return null;
  return (start: at, end: caret, query: query);
}

String insertTeamMention(String text, int start, int end, String name) {
  final needsSpace = end >= text.length || text.codeUnitAt(end) > 0x20;
  return '${text.substring(0, start)}@$name${needsSpace ? ' ' : ''}${text.substring(end)}';
}

String newTeamId(String prefix) => '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}';
int _idSeq = 0;

String encodeTeamOs(TeamOsState state) => jsonEncode(state.toJson());

// Native Agent Team workspace: group chat with explicit @member routing,
// member identities, replaceable brain modes and replaceable model bindings.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/chat_state.dart';
import '../../state/connection_state.dart';
import '../../state/context_saver_state.dart';
import '../../state/format_units.dart';
import '../../state/models_state.dart';
import '../../state/sessions_state.dart';
import '../../state/session_modes.dart';
import '../../state/thinking_mode_state.dart';
import '../../team_os/brain_modes.dart';
import '../../team_os/team_models.dart';
import '../../team_os/team_os_controller.dart';
import '../common/app_sheet.dart';
import '../common/segmented_pill.dart';
import '../common/sheet_title_bar.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../trace_map/trace_map_page.dart';

class TeamSpacePage extends ConsumerStatefulWidget {
  const TeamSpacePage({super.key});

  @override
  ConsumerState<TeamSpacePage> createState() => _TeamSpacePageState();
}

class _TeamSpacePageState extends ConsumerState<TeamSpacePage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  ({int start, int end, String query})? _query;
  bool _showPicker = false;
  String? _importedContext;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInput);
  }

  @override
  void dispose() {
    _input.removeListener(_onInput);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onInput() {
    final value = _input.value;
    final selection = value.selection;
    final next = selection.isValid && selection.isCollapsed
        ? activeTeamMentionQuery(value.text, selection.baseOffset)
        : null;
    if (next?.start == _query?.start && next?.end == _query?.end && next?.query == _query?.query) return;
    if (!mounted) return;
    setState(() => _query = next);
  }

  void _openMentionPicker() {
    setState(() => _showPicker = true);
    _focus.requestFocus();
  }

  void _closeMentionPicker() {
    setState(() {
      _showPicker = false;
      _query = null;
    });
  }

  void _pick(TeamMemberSpec? member) {
    final text = _input.text;
    final selection = _input.selection;
    final q = _query;
    final start = q?.start ?? (selection.isValid ? selection.start : text.length);
    final end = q?.end ?? start;
    final name = member?.name ?? '所有人';
    final result = insertTeamMention(text, start, end, name);
    final at = result.indexOf('@$name', start);
    final caret = at < 0 ? result.length : (at + name.length + 2).clamp(0, result.length);
    _input.value = TextEditingValue(text: result, selection: TextSelection.collapsed(offset: caret));
    setState(() {
      _query = null;
      _showPicker = false;
    });
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final mention = ref.read(teamOsProvider.notifier).resolveMentions(text);
    if (mention.members.isEmpty && mention.unknown.isNotEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('没有找到该 @成员，消息将交给群主处理。')),
      );
    }
    final contextNote = _importedContext;
    _input.clear();
    setState(() {
      _query = null;
      _showPicker = false;
      _importedContext = null;
    });
    await ref.read(teamOsProvider.notifier).sendGroupMessage(text, importedContext: contextNote);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (!position.hasViewportDimension) return;
      _scroll.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _importCurrentConversation() {
    final sessionId = ref.read(currentSessionProvider);
    if (sessionId == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('没有打开的普通对话可带入。')),
      );
      return;
    }
    final chat = ref.read(chatProvider(sessionId));
    final user = chat.items.whereType<UserChatItem>().lastOrNull;
    final assistant = chat.items.whereType<AssistantChatItem>().where((a) => a.text.trim().isNotEmpty).lastOrNull;
    if (user == null && assistant == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('当前普通对话还没有可带入的消息。')),
      );
      return;
    }
    final parts = <String>[];
    if (user != null) parts.add('用户：${user.text.trim()}');
    if (user != null && user.files.isNotEmpty) {
      parts.add('附件：${user.files.map((f) => f.name ?? '未命名附件').join('、')}');
    }
    if (assistant != null) parts.add('助手：${assistant.text.trim()}');
    final contextText = parts.join('\n').trim();
    setState(() => _importedContext = contextText.length > 12000 ? '${contextText.substring(0, 12000)}…' : contextText);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('已带入当前普通会话的最近上下文；发送群消息时会一并交给被 @ 的成员。')),
    );
    _focus.requestFocus();
  }

  Future<void> _sendToNormal(TeamChatMessage message) async {
    final sessionId = ref.read(currentSessionProvider);
    final client = ref.read(activeConnectionProvider).value?.client;
    if (sessionId == null || client == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('没有打开普通聊天会话，无法回传。')),
      );
      return;
    }
    try {
      await client.prompt(sessionId, '【来自 Agent Team 群聊】\n${message.senderName}：${message.text}');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('已回传到当前普通聊天会话。')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('回传失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(teamOsProvider);
    ref.listen<int>(teamOsProvider.select((s) => s.messages.length), (_, _) => _scrollToBottom());
    final query = _showPicker ? (_query?.query ?? '') : _query?.query;
    final pickerOpen = query != null;
    final matching = query == null
        ? const <TeamMemberSpec>[]
        : state.enabled
            .where((m) => m.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
    if (!state.loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      backgroundColor: Colors.transparent,
      // The outer shell does not resize (its chat draws above the keyboard);
      // the composer adds the keyboard inset itself below.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TeamHeader(
              state: state,
              hasCurrentChat: ref.watch(currentSessionProvider) != null,
              onMembers: () => _openMembers(context),
              onImport: _importCurrentConversation,
              onThinking: () => _openThinking(context),
            ),
            Expanded(
              child: state.messages.isEmpty
                  ? _TeamEmpty(onMention: _openMentionPicker, members: state.enabled)
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                      itemCount: state.messages.length,
                      itemBuilder: (context, index) => _TeamMessageBubble(
                        message: state.messages[index],
                        members: state.members,
                        onSendToNormal: _sendToNormal,
                      ),
                    ),
            ),
            if (_importedContext != null) _ImportedContextStrip(onClear: () => setState(() => _importedContext = null)),
            if (pickerOpen)
              _MemberMentionPanel(
                members: matching,
                query: query,
                onPick: _pick,
              ),
            _TeamComposer(
              controller: _input,
              focus: _focus,
              pickerOpen: pickerOpen,
              onMention: pickerOpen ? _closeMentionPicker : _openMentionPicker,
              onSend: _send,
            ),
            SizedBox(height: bottomInset),
          ],
        ),
      ),
    );
  }

  Future<void> _openMembers(BuildContext context) async {
    await showAppSheet<void>(
      context,
      isScrollControlled: true,
      builder: (_) => const _MembersSheet(),
    );
  }

  Future<void> _openThinking(BuildContext context) async {
    await showAppSheet<void>(
      context,
      isScrollControlled: true,
      builder: (_) => const _TeamThinkingSheet(),
    );
  }
}

class _TeamHeader extends ConsumerWidget {
  const _TeamHeader({
    required this.state,
    required this.hasCurrentChat,
    required this.onMembers,
    required this.onImport,
    required this.onThinking,
  });

  final TeamOsState state;
  final bool hasCurrentChat;
  final VoidCallback onMembers;
  final VoidCallback onImport;
  final VoidCallback onThinking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final running = state.messages.where((m) => m.busy).length;
    final mode = ref.watch(thinkingModeProvider);
    final levelText = switch (mode.level) {
      ThinkingLevel.low => '低',
      ThinkingLevel.medium => '中',
      ThinkingLevel.high => '高',
      ThinkingLevel.xhigh => '极高',
      ThinkingLevel.max => '最高',
    };
    final totalText = state.totalTokens > 0 ? ' · 总消耗 ${formatTokens(state.totalTokens)} tokens' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: GlassSurface(
        tier: GlassTier.chrome,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [scheme.primary, scheme.tertiary]),
              ),
              child: Icon(AppIcons.team, size: 20, color: scheme.onPrimary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Agent Team', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    running > 0
                        ? '${state.enabled.length} 位成员 · $running 个任务运行中'
                        : '${state.enabled.length} 位成员 · 思考：${mode.enabled ? levelText : '默认'}$totalText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            _CircleKey(icon: AppIcons.tip, tooltip: '思考模式', onTap: onThinking),
            const SizedBox(width: 4),
            _CircleKey(icon: AppIcons.download, tooltip: '带入普通会话上下文', onTap: hasCurrentChat ? onImport : null),
            const SizedBox(width: 4),
            _CircleKey(icon: AppIcons.team, tooltip: '团队成员', onTap: onMembers),
          ],
        ),
      ),
    );
  }
}

class _CircleKey extends StatelessWidget {
  const _CircleKey({required this.icon, required this.tooltip, this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: GlassSurface(
        tier: GlassTier.chrome,
        circle: true,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 38,
          child: Icon(icon, size: 19, color: enabled ? Theme.of(context).colorScheme.onSurface : DshColors.of(context).textDisabled),
        ),
      ),
    );
  }
}

class _TeamEmpty extends StatelessWidget {
  const _TeamEmpty({required this.onMention, required this.members});
  final VoidCallback onMention;
  final List<TeamMemberSpec> members;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sample = members.take(8).map((m) => '@${m.name}').join('  ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 24),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [scheme.primaryContainer, scheme.tertiaryContainer]),
            ),
            child: Icon(AppIcons.team, size: 38, color: scheme.primary),
          ),
        ),
        const SizedBox(height: 18),
        Text('和你的 AI 团队一起做事', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
          '群主 Claude 负责统筹；用 @ 直接点名成员，消息会发送到该成员自己的真实 DSH 会话。每个会话都用与主聊天相同的角色卡系统提示词；成员名称只是身份，不绑定任何模型厂商。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
        ),
        const SizedBox(height: 18),
        GlassSurface(
          tier: GlassTier.card,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('可以直接这样点名', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(sample, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary, height: 1.6)),
              const SizedBox(height: 8),
              Text('也可以只输入 @所有人；不写 @ 时交给群主。', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: GlassSurface(
            tier: GlassTier.pill,
            onTap: onMention,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.add, size: 17, color: scheme.primary),
                const SizedBox(width: 6),
                Text('@ 群成员', style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TeamMessageBubble extends StatelessWidget {
  const _TeamMessageBubble({required this.message, required this.members, required this.onSendToNormal});

  final TeamChatMessage message;
  final List<TeamMemberSpec> members;
  final Future<void> Function(TeamChatMessage message) onSendToNormal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (message.fromUser) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4, left: 46),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(5),
              ),
            ),
            child: Text(message.text, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onPrimaryContainer, height: 1.45)),
          ),
        ),
      );
    }
    final member = members.where((m) => m.id == message.senderId).firstOrNull;
    final mode = member?.mode;
    final binding = member?.binding;
    final color = _memberColor(message.senderId, scheme);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4, right: 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _MemberAvatar(name: message.senderName, color: color, size: 30),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(message.senderName, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(99)),
                      child: Text(message.role.label, style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600)),
                    ),
                    if (mode != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          mode.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ],
                ),
                if (binding != null || message.busy)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      message.busy ? '${message.stage ?? '思考中'} · ${binding?.short ?? '默认模型'}' : binding!.short,
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                const SizedBox(height: 5),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.72),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(5),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
                  ),
                  child: message.text.isEmpty && message.busy
                      ? Row(
                          children: [
                            SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: color)),
                            const SizedBox(width: 8),
                            Text(message.stage ?? '正在思考并调用工具…', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                          ],
                        )
                      : _TeamMentionText(text: message.text, members: members, style: theme.textTheme.bodyMedium?.copyWith(height: 1.5)),
                ),
                if (!message.busy) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(_clock(message.createdAt), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                      const Spacer(),
                      if (message.status == TeamMessageStatus.failed)
                        Text('失败', style: theme.textTheme.labelSmall?.copyWith(color: scheme.error, fontWeight: FontWeight.w600)),
                      if (message.sessionId != null)
                        TextButton.icon(
                          onPressed: () => Navigator.of(context).push(TraceMapPage.route(message.sessionId!)),
                          icon: Icon(AppIcons.subagents, size: 14),
                          label: const Text('思维图谱'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                            minimumSize: const Size(0, 30),
                            textStyle: theme.textTheme.labelSmall,
                          ),
                        ),
                      if (message.status == TeamMessageStatus.done && message.text.trim().isNotEmpty)
                        TextButton.icon(
                          onPressed: () => onSendToNormal(message),
                          icon: Icon(AppIcons.forward, size: 14),
                          label: const Text('回传普通聊天'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                            minimumSize: const Size(0, 30),
                            textStyle: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamMentionText extends StatelessWidget {
  const _TeamMentionText({required this.text, required this.members, this.style});
  final String text;
  final List<TeamMemberSpec> members;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final names = [for (final m in members) m.name]..sort((a, b) => b.length.compareTo(a.length));
    if (names.isEmpty || !text.contains('@')) return Text(text, style: style);
    final pattern = RegExp('@(${names.map((name) => RegExp.escape(name)).join('|')}|所有人|all)', caseSensitive: false);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > at) spans.add(TextSpan(text: text.substring(at, match.start)));
      spans.add(TextSpan(text: match.group(0), style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700)));
      at = match.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

class _MemberMentionPanel extends StatelessWidget {
  const _MemberMentionPanel({required this.members, required this.query, required this.onPick});
  final List<TeamMemberSpec> members;
  final String query;
  final void Function(TeamMemberSpec? member) onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showAll = query.isEmpty || '所有人'.contains(query) || 'all'.contains(query.toLowerCase());
    final rows = <Widget>[
      if (showAll)
        _MentionRow(
          name: '所有人',
          subtitle: '通知全部已启用的群成员',
          avatar: Icon(AppIcons.team, size: 18, color: scheme.primary),
          onTap: () => onPick(null),
        ),
      for (final m in members)
        _MentionRow(
          name: m.name,
          subtitle: '${m.role.label} · ${m.title} · ${m.mode.name}',
          avatar: _MemberAvatar(name: m.name, color: _memberColor(m.id, scheme), size: 28),
          onTap: () => onPick(m),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: GlassSurface(
        tier: GlassTier.sheet,
        padding: EdgeInsets.zero,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('没有匹配的群成员', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                )
              : ListView(padding: const EdgeInsets.symmetric(vertical: 4), shrinkWrap: true, children: rows),
        ),
      ),
    );
  }
}

class _MentionRow extends StatelessWidget {
  const _MentionRow({required this.name, required this.subtitle, required this.avatar, required this.onTap});
  final String name;
  final String subtitle;
  final Widget avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('@$name', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            Icon(AppIcons.disclosure, size: 15, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _TeamComposer extends StatelessWidget {
  const _TeamComposer({
    required this.controller,
    required this.focus,
    required this.pickerOpen,
    required this.onMention,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final bool pickerOpen;
  final VoidCallback onMention;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: GlassSurface(
        tier: GlassTier.chrome,
        padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            GlassSurface(
              tier: GlassTier.pill,
              circle: true,
              onTap: onMention,
              child: SizedBox.square(
                dimension: 38,
                child: Icon(pickerOpen ? AppIcons.close : AppIcons.add, size: 19, color: pickerOpen ? scheme.primary : scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focus,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: '输入消息，@ 群成员…',
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: onSend,
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
                minimumSize: const Size(42, 42),
                maximumSize: const Size(42, 42),
              ),
              child: const Icon(AppIcons.send, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportedContextStrip extends StatelessWidget {
  const _ImportedContextStrip({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 4, 7),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(AppIcons.download, size: 15, color: scheme.onSecondaryContainer),
            const SizedBox(width: 6),
            Expanded(child: Text('已带入普通会话上下文，随下一条群消息发送', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSecondaryContainer))),
            IconButton(
              onPressed: onClear,
              icon: Icon(AppIcons.close, size: 15, color: scheme.onSecondaryContainer),
              visualDensity: VisualDensity.compact,
              tooltip: '清除带入的上下文',
            ),
          ],
        ),
      ),
    );
  }
}

class _MembersSheet extends ConsumerWidget {
  const _MembersSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(teamOsProvider);
    final theme = Theme.of(context);
    final leaders = state.members.where((m) => m.role != TeamRole.member).toList();
    final members = state.members.where((m) => m.role == TeamRole.member).toList();
    final height = MediaQuery.sizeOf(context).height * 0.88;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          SheetTitleBar(
            '团队成员',
            actions: [
              IconButton(
                onPressed: () => _addMemberDialog(context, ref),
                icon: const Icon(AppIcons.add),
                tooltip: '添加成员',
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                Expanded(child: Text('${state.members.length} 位成员。名称只是身份，模型可逐个替换。', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
                TextButton(
                  onPressed: () => _resetRosterDialog(context, ref),
                  child: const Text('重置名单'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              children: [
                _MemberGroup(title: '指挥层', members: leaders),
                const SizedBox(height: 10),
                _MemberGroup(title: '专业成员', members: members),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberGroup extends ConsumerWidget {
  const _MemberGroup({required this.title, required this.members});
  final String title;
  final List<TeamMemberSpec> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = ref.watch(teamOsProvider).memberTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Text(title, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        ),
        for (final m in members)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: m.id.isEmpty ? null : () => showAppSheet<void>(context, isScrollControlled: true, builder: (_) => _MemberEditorSheet(memberId: m.id)),
                child: GlassSurface(
                  tier: GlassTier.card,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      _MemberAvatar(name: m.name, color: _memberColor(m.id, scheme), size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                                const SizedBox(width: 6),
                                Text(m.role.label, style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
                                if (!m.enabled) ...[
                                  const SizedBox(width: 6),
                                  Text('已停用', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text('${m.title} · ${m.mode.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                            const SizedBox(height: 2),
                            Text(m.binding == null ? '模型：跟随主聊天' : '模型：${m.binding!.provider}/${m.binding!.model}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                            if ((tokens[m.id] ?? 0) > 0) ...[
                              const SizedBox(height: 2),
                              Text('消耗：${formatTokens(tokens[m.id]!)} tokens', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                            ],
                          ],
                        ),
                      ),
                      Icon(AppIcons.disclosure, size: 15, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The team's 思考模式 panel: the same app-wide master switch and five levels
/// as the chat model sheet, so changing it here changes it everywhere.
class _TeamThinkingSheet extends ConsumerWidget {
  const _TeamThinkingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(thinkingModeProvider);
    final saver = ref.watch(contextSaverProvider);
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitleBar('团队思考模式'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SheetTitleBar.inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('总控开关', style: theme.textTheme.titleSmall)),
                      Switch.adaptive(
                        value: mode.enabled,
                        onChanged: (value) => unawaited(ref.read(thinkingModeProvider.notifier).setEnabled(value)),
                      ),
                    ],
                  ),
                  Text(
                    '开启后，聊天与团队成员统一按此档位思考，并按各自模型自动映射可用档位。',
                    style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
                  ),
                  if (mode.enabled) ...[
                    const SizedBox(height: 12),
                    SegmentedPill<ThinkingLevel>(
                      height: 40,
                      segments: const [
                        PillSegment(ThinkingLevel.low, '低'),
                        PillSegment(ThinkingLevel.medium, '中'),
                        PillSegment(ThinkingLevel.high, '高'),
                        PillSegment(ThinkingLevel.xhigh, '极高'),
                        PillSegment(ThinkingLevel.max, '最高'),
                      ],
                      selected: mode.level,
                      onChanged: (level) => unawaited(ref.read(thinkingModeProvider.notifier).setLevel(level)),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text('跟随模型默认', style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
                  ],
                  const SizedBox(height: 16),
                  Text('自动压缩', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    saver.autoCompact
                        ? '已开启：上下文占用达到 ${saver.thresholdPercent}% 时，空闲会话自动压缩（聊天与团队通用）。'
                        : '已关闭：长会话不会自动压缩。',
                    style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '团队总消耗：${formatTokens(ref.watch(teamOsProvider).totalTokens)} tokens',
                    style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _addMemberDialog(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('添加群成员'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: '成员名称，例如 Reviewer'),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text('添加')),
      ],
    ),
  );
  controller.dispose();
  if (name == null || name.trim().isEmpty) return;
  final ok = ref.read(teamOsProvider.notifier).addMember(name: name);
  if (!context.mounted) return;
  if (!ok) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('成员名称已存在。')));
}

Future<void> _resetRosterDialog(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('重置团队名单？'),
      content: const Text('会恢复默认成员名单；现有群聊记录与成员会话不会删除。'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('重置')),
      ],
    ),
  );
  if (ok == true) ref.read(teamOsProvider.notifier).resetRoster();
}

class _MemberEditorSheet extends ConsumerStatefulWidget {
  const _MemberEditorSheet({required this.memberId});
  final String memberId;

  @override
  ConsumerState<_MemberEditorSheet> createState() => _MemberEditorSheetState();
}

class _MemberEditorSheetState extends ConsumerState<_MemberEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _title;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    final m = ref.read(teamOsProvider).byId(widget.memberId);
    _name = TextEditingController(text: m?.name ?? '');
    _title = TextEditingController(text: m?.title ?? '');
    _description = TextEditingController(text: m?.description ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _saveText() {
    final id = widget.memberId;
    final name = _name.text.trim();
    final title = _title.text.trim();
    final desc = _description.text.trim();
    ref.read(teamOsProvider.notifier).updateMember(id, (m) {
      final effectiveName = name.isEmpty ? m.name : name;
      final duplicate = ref.read(teamOsProvider).members.any((x) => x.id != id && x.name.toLowerCase() == effectiveName.toLowerCase());
      return m.copyWith(
        name: duplicate ? m.name : effectiveName,
        title: title.isEmpty ? m.title : title,
        description: desc.isEmpty ? m.description : desc,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(teamOsProvider);
    final member = state.byId(widget.memberId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (member == null) {
      return const SizedBox(height: 220, child: Center(child: Text('该成员已不存在。')));
    }
    final catalog = ref.watch(modelCatalogProvider);
    final currentChat = ref.watch(currentSessionProvider);
    final mainPreset = currentChat == null ? null : ref.watch(sessionModesProvider(currentChat)).agentPreset;
    final height = MediaQuery.sizeOf(context).height * 0.92;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          SheetTitleBar('${member.name} · 成员设置'),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 28 + MediaQuery.viewInsetsOf(context).bottom),
              children: [
                TextField(controller: _name, onSubmitted: (_) => _saveText(), decoration: const InputDecoration(labelText: '显示名称', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: _title, onSubmitted: (_) => _saveText(), decoration: const InputDecoration(labelText: '团队称号', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: _description, onSubmitted: (_) => _saveText(), maxLines: 2, decoration: const InputDecoration(labelText: '身份说明', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(onPressed: _saveText, child: const Text('保存身份信息')),
                ),
                const SizedBox(height: 14),
                Text('系统提示词来源', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  '完全跟随主聊天：Role Card / Agent preset = ${mainPreset ?? '主机默认预设'}。团队不额外注入成员身份、群聊上下文或模式提示词。',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45),
                ),
                const SizedBox(height: 14),
                Text('团队分工标签（不参与提示词）', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  key: ValueKey('team-mode-${member.id}-${member.modeId}'),
                  initialValue: member.modeId,
                  isExpanded: true,
                  decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                  items: [
                    for (final mode in BrainModes.all)
                      DropdownMenuItem(value: mode.id, child: Text('${mode.name} · ${mode.categoryLabel}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (id) {
                    if (id != null) ref.read(teamOsProvider.notifier).setMode(member.id, id);
                  },
                ),
                const SizedBox(height: 6),
                Text(member.mode.summary, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text('只用于团队内部分工与展示，不会修改角色卡提示词。', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 18),
                Text('模型绑定（与名称解耦）', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('名称只是身份；这里选择真正调用的供应商和模型。更换模型不会改变成员 ID、记忆、工作模式或群聊记录。', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45)),
                const SizedBox(height: 8),
                _ModelChoice(
                  title: '跟随主聊天当前模型',
                  subtitle: '未单独绑定时，与主聊天当前会话使用同一模型',
                  selected: member.binding == null,
                  onTap: () => ref.read(teamOsProvider.notifier).setModelBinding(member.id, null),
                ),
                ...catalog.when(
                  data: (value) {
                    if (value == null || value.groups.isEmpty) {
                      return [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text('还没有读取到模型目录。请先在主界面配置模型供应商并连接主机。', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                        ),
                      ];
                    }
                    final rows = <Widget>[];
                    for (final group in value.groups) {
                      rows.add(Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 4),
                        child: Text(group.name.isEmpty ? group.id : group.name, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                      ));
                      for (final model in group.models) {
                        final selected = member.binding?.provider == model.provider && member.binding?.model == model.id;
                        rows.add(_ModelChoice(
                          title: model.name.isEmpty ? model.id : model.name,
                          subtitle: '${model.provider}/${model.id}',
                          selected: selected,
                          onTap: () => ref.read(teamOsProvider.notifier).setModelBinding(
                            member.id,
                            TeamModelBinding(provider: model.provider, model: model.id, reasoningEffort: member.binding?.reasoningEffort),
                          ),
                        ));
                      }
                    }
                    return rows;
                  },
                  loading: () => [const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))],
                  error: (error, _) => [Padding(padding: const EdgeInsets.all(10), child: Text('模型目录读取失败：$error', style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)))],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用该成员'),
                  subtitle: const Text('停用后 @所有人 和 @该成员 都不会把消息交给它。'),
                  value: member.enabled,
                  onChanged: (v) => ref.read(teamOsProvider.notifier).setMemberEnabled(member.id, v),
                ),
                if (member.role != TeamRole.lead && !member.builtIn)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        ref.read(teamOsProvider.notifier).removeMember(member.id);
                        Navigator.of(context).pop();
                      },
                      icon: Icon(AppIcons.delete, size: 17, color: scheme.error),
                      label: Text('删除该成员', style: TextStyle(color: scheme.error)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelChoice extends StatelessWidget {
  const _ModelChoice({required this.title, required this.subtitle, required this.selected, required this.onTap});
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: selected ? scheme.primaryContainer : scheme.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                Icon(selected ? AppIcons.radioOn : AppIcons.radioOff, size: 18, color: selected ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MemberAvatar extends StatelessWidget {
  const _MemberAvatar({required this.name, required this.color, this.size = 30});
  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed.substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle, border: Border.all(color: color.withValues(alpha: 0.38))),
      child: Text(letter, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.42)),
    );
  }
}

Color _memberColor(String id, ColorScheme scheme) {
  const colors = <Color>[
    Color(0xFF2E78E6),
    Color(0xFF7A5AE6),
    Color(0xFF0F9D8A),
    Color(0xFFDC6A2F),
    Color(0xFFC24783),
    Color(0xFF4770B8),
    Color(0xFF1C8C6B),
    Color(0xFF9A6A1E),
  ];
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return colors[hash % colors.length];
}

String _clock(DateTime time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

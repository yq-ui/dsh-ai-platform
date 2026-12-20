import 'package:dsh_app/team_os/brain_modes.dart';
import 'package:dsh_app/team_os/team_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default roster has a lead, three admins and at least ten members', () {
    final members = defaultTeamMembers();
    expect(members.where((m) => m.role == TeamRole.lead), hasLength(1));
    expect(members.where((m) => m.role == TeamRole.admin), hasLength(3));
    expect(members.where((m) => m.role == TeamRole.member).length, greaterThanOrEqualTo(10));
    expect(members.first.name, 'Claude');
    // Names are identities, not model/vendor bindings.
    expect(members.every((m) => m.binding == null), isTrue);
    for (final m in members) {
      expect(BrainModes.all.any((mode) => mode.id == m.modeId), isTrue, reason: '${m.name} mode exists');
    }
  });

  test('@name resolves matching members longest-first and ignores unknown tokens', () {
    final members = defaultTeamMembers();
    final hit = resolveTeamMentions('请 @Self-Consistency 和 @GPT 一起看，顺便 @不存在 也试试', members);
    expect(hit.members.map((m) => m.name), containsAll(<String>['Self-Consistency', 'GPT']));
    expect(hit.members, hasLength(2));
    expect(hit.unknown, contains('不存在'));
    expect(resolveTeamMentions('帮我@GPT看看', members).members.single.name, 'GPT');
  });

  test('@所有人 and @all address only enabled members', () {
    var members = defaultTeamMembers();
    members = [for (final m in members) m.id == 'qwen' ? m.copyWith(enabled: false) : m];
    final all = resolveTeamMentions('@所有人 开始', members);
    expect(all.all, isTrue);
    expect(all.members, hasLength(members.length - 1));
    expect(all.members.any((m) => m.id == 'qwen'), isFalse);
    final alt = resolveTeamMentions('@all 开始', members);
    expect(alt.all, isTrue);
  });

  test('active mention query finds the token under the caret', () {
    const text = '请 @Self-Con';
    final q = activeTeamMentionQuery(text, text.length);
    expect(q, isNotNull);
    expect(q!.query, 'Self-Con');
    expect(q.start, 2);
    final inserted = insertTeamMention(text, q.start, q.end, 'Self-Consistency');
    expect(inserted, '请 @Self-Consistency ');
    expect(activeTeamMentionQuery(inserted, inserted.length), isNull);
  });

  test('state round-trips model bindings, messages and member sessions', () {
    final original = TeamOsState(
      members: defaultTeamMembers(),
      messages: [
        TeamChatMessage(
          id: 'm1',
          senderId: 'user',
          senderName: '我',
          kind: TeamMessageKind.user,
          text: '@GPT 看看',
          createdAt: DateTime(2026, 1, 1, 10),
        ),
        TeamChatMessage(
          id: 'm2',
          senderId: 'gpt',
          senderName: 'GPT',
          kind: TeamMessageKind.assistant,
          text: '正在处理…',
          createdAt: DateTime(2026, 1, 1, 10, 1),
          status: TeamMessageStatus.running,
        ),
      ],
      memberSessions: {'gpt': 'session-1'},
      loaded: true,
    );
    final withBinding = original.copyWith(
      members: [
        for (final m in original.members)
          m.id == 'gpt'
              ? m.copyWith(binding: const TeamModelBinding(provider: 'deepseek', model: 'deepseek-chat'))
              : m,
      ],
    );
    final restored = TeamOsState.fromJson(withBinding.toJson());
    expect(restored, isNotNull);
    expect(restored!.byId('gpt')!.binding!.provider, 'deepseek');
    expect(restored.memberSessions['gpt'], 'session-1');
    // A running placeholder becomes a failed notice after an app restart.
    expect(restored.messages.last.status, TeamMessageStatus.failed);
    expect(restored.messages.last.text, contains('已中断'));
  });

  test('old fixed-prompt member sessions are dropped once on schema upgrade', () {
    final restored = TeamOsState.fromJson({
      'schema': 1,
      'members': [for (final m in defaultTeamMembers()) m.toJson()],
      'messages': const <Object?>[],
      'sessions': {'gpt': 'old-fixed-prompt-session'},
    });
    expect(restored, isNotNull);
    expect(restored!.memberSessions, isEmpty);
  });
}

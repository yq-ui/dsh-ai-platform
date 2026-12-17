import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/trace_map/trace_map_model.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds a live thought/action map from local chat items only', () {
    final t0 = DateTime(2026, 1, 1, 10);
    final state = ChatState(
      loading: false,
      running: true,
      items: [
        UserChatItem(seq: 0, time: t0, text: '帮我修一下登录重复提交', images: const [], files: const []),
        AssistantChatItem(id: 'a1', text: '', reasoning: '先看看错误日志和提交入口。', time: t0.add(const Duration(seconds: 1))),
        ToolChatItem(callId: 'c1', name: 'read_file', arguments: '{"path":"auth.dart"}', status: ToolStatus.succeeded),
        ToolChatItem(callId: 'c2', name: 'run_tests', arguments: '{}', status: ToolStatus.running),
        AssistantChatItem(id: 'a2', text: '正在修复并运行测试', reasoning: '', streaming: true),
      ],
    );

    final model = buildTraceMapModel(state);
    expect(model.nodes.map((n) => n.kind).toList(), [
      TraceNodeKind.input,
      TraceNodeKind.thought,
      TraceNodeKind.tool,
      TraceNodeKind.tool,
      TraceNodeKind.reply,
    ]);
    expect(model.nodes[1].parentId, 'root');
    // Consecutive tool calls branch from the same thought node.
    expect(model.nodes[2].parentId, model.nodes[1].id);
    expect(model.nodes[3].parentId, model.nodes[1].id);
    // The next live reply attaches below the last tool result.
    expect(model.nodes[4].parentId, model.nodes[3].id);
    expect(model.activeId, model.nodes[4].id);
    expect(model.running, isTrue);
    expect(model.steps, 1);
    expect(model.toolCount, 2);
    expect(model.nodes[0].detail, '帮我修一下登录重复提交');

    final layout = layoutTraceMap(model);
    expect(layout.nodes, hasLength(model.nodes.length));
    expect(layout.edges, hasLength(model.nodes.length - 1));
    expect(layout.width, greaterThan(0));
    expect(layout.height, greaterThan(0));
    expect(layout.nodes.first.node.id, 'root');
    expect(layout.nodes[1].depth, 1);
  });

  test('marks waiting approvals and failed tools for the UI', () {
    final state = ChatState(
      loading: false,
      items: [
        UserChatItem(seq: 0, time: DateTime(2026, 1, 1), text: '跑测试', images: const [], files: const []),
        ToolChatItem(callId: 'c1', name: 'mcp__shell__run', arguments: '{"cmd":"flutter test"}', status: ToolStatus.awaitingApproval),
        ToolChatItem(callId: 'c2', name: 'run_tests', arguments: '{}', status: ToolStatus.failed, failure: ToolFailure('run_tests', 'exit_1', '测试失败')),
      ],
    );
    final model = buildTraceMapModel(state);
    final tools = model.nodes.where((n) => n.kind == TraceNodeKind.tool).toList();
    expect(tools[0].state, TraceNodeState.waiting);
    expect(tools[0].meta, 'shell__run');
    expect(tools[1].state, TraceNodeState.failed);
    expect(tools[1].detail, contains('测试失败'));
  });
}

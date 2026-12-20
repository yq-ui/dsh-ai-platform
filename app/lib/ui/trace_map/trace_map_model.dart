import 'package:dsh_client/dsh_client.dart';

import '../../state/chat_state.dart';

enum TraceNodeKind { input, thought, tool, reply, notice }

enum TraceNodeState { done, running, waiting, failed }

/// One card in the live thought/action map. It is derived only from the
/// already-loaded ChatState; building it never contacts the host or a model.
class TraceMapNode {
  const TraceMapNode({
    required this.id,
    required this.parentId,
    required this.kind,
    required this.state,
    required this.title,
    required this.excerpt,
    required this.detail,
    this.meta = '',
    this.time,
    this.duration,
    this.tokens,
  });

  final String id;
  final String? parentId;
  final TraceNodeKind kind;
  final TraceNodeState state;
  final String title;
  final String excerpt;
  final String detail;
  final String meta;
  final DateTime? time;
  final Duration? duration;
  final int? tokens;

  bool get active => state == TraceNodeState.running || state == TraceNodeState.waiting;
}

class TraceMapModel {
  const TraceMapModel({
    required this.nodes,
    required this.rootId,
    required this.running,
    required this.steps,
    required this.toolCount,
    required this.totalTokens,
    required this.duration,
    required this.activeId,
    this.title,
  });

  final List<TraceMapNode> nodes;
  final String rootId;
  final bool running;
  final int steps;
  final int toolCount;
  final int totalTokens;
  final Duration? duration;
  final String activeId;
  final String? title;

  TraceMapNode node(String id) =>
      nodes.firstWhere((node) => node.id == id, orElse: () => nodes.first);
}

TraceMapModel buildTraceMapModel(ChatState state) {
  final turn = state.runningTurn ?? (state.turns.isEmpty ? null : state.turns.last);
  final all = state.items;
  UserChatItem? rootUser;
  for (final item in all.whereType<UserChatItem>()) {
    if (turn == null || item.seq <= turn.startSeq) rootUser = item;
  }
  if (rootUser == null) {
    for (final item in all.whereType<UserChatItem>()) {
      rootUser = item;
    }
  }

  final turnItems = <ChatItem>[];
  final start = rootUser == null ? 0 : all.indexOf(rootUser) + 1;
  for (var i = start; i < all.length; i++) {
    final item = all[i];
    if (item is UserChatItem) continue;
    turnItems.add(item);
  }
  if (rootUser == null && all.isNotEmpty) {
    turnItems
      ..clear()
      ..addAll(all.where((item) => item is! UserChatItem));
  }

  final rootText = rootUser?.text.trim() ?? '';
  final nodes = <TraceMapNode>[
    TraceMapNode(
      id: 'root',
      parentId: null,
      kind: TraceNodeKind.input,
      state: TraceNodeState.done,
      title: rootText.isEmpty ? '当前对话' : '用户输入',
      excerpt: rootText.isEmpty ? (state.title?.trim().isNotEmpty ?? false ? state.title!.trim() : '等待输入') : _clip(rootText, 84, tail: false),
      detail: rootText.isEmpty ? (state.title ?? '等待输入') : rootText,
      time: rootUser?.time,
    ),
  ];

  var lastId = 'root';
  var toolAnchor = 'root';
  var previousWasTool = false;
  var index = 0;
  var toolCount = 0;
  final toolSpans = <String, TraceSpan>{};
  if (turn != null) {
    for (final span in turn.spans) {
      if (span.kind == TraceKind.tool && span.callId != null) toolSpans[span.callId!] = span;
    }
  }

  String nextId() => 'n${++index}';

  for (final item in turnItems) {
    if (item is AssistantChatItem) {
      final reasoning = item.reasoning.trim();
      final text = item.text.trim();
      final span = _modelSpan(turn, item);
      final isDone = !item.streaming;
      if (reasoning.isNotEmpty) {
        final id = nextId();
        nodes.add(
          TraceMapNode(
            id: id,
            parentId: lastId,
            kind: TraceNodeKind.thought,
            state: isDone ? TraceNodeState.done : TraceNodeState.running,
            title: '思考分析',
            excerpt: _clip(reasoning, 78, tail: item.streaming),
            detail: reasoning,
            meta: _modelMeta(item, span),
            time: span?.start ?? item.time,
            duration: span?.duration,
          ),
        );
        lastId = id;
        previousWasTool = false;
      }
      if (text.isNotEmpty) {
        final id = nextId();
        nodes.add(
          TraceMapNode(
            id: id,
            parentId: lastId,
            kind: TraceNodeKind.reply,
            state: isDone ? TraceNodeState.done : TraceNodeState.running,
            title: item.isFinalAnswer ? '综合结论' : '回复内容',
            excerpt: _clip(text, 78, tail: item.streaming),
            detail: text,
            meta: _modelMeta(item, span),
            time: span?.start ?? item.time,
            duration: span?.duration,
            tokens: _usageTotal(span),
          ),
        );
        lastId = id;
        previousWasTool = false;
      }
      if (reasoning.isEmpty && text.isEmpty && item.streaming) {
        final id = nextId();
        nodes.add(
          TraceMapNode(
            id: id,
            parentId: lastId,
            kind: TraceNodeKind.thought,
            state: TraceNodeState.running,
            title: '思考分析',
            excerpt: '正在等待模型的第一步…',
            detail: '模型正在生成，接下来的思考、工具调用和回答会实时出现在这张图上。',
            meta: _modelMeta(item, span),
            time: span?.start,
            duration: span?.duration,
          ),
        );
        lastId = id;
        previousWasTool = false;
      }
      continue;
    }

    if (item is ToolChatItem) {
      final parent = previousWasTool ? toolAnchor : lastId;
      if (!previousWasTool) toolAnchor = lastId;
      final id = nextId();
      final span = toolSpans[item.callId];
      final (nodeState, statusText) = switch (item.status) {
        ToolStatus.streaming || ToolStatus.running => (TraceNodeState.running, '执行中'),
        ToolStatus.awaitingApproval => (TraceNodeState.waiting, '等待确认'),
        ToolStatus.succeeded => (TraceNodeState.done, '已完成'),
        ToolStatus.failed => (TraceNodeState.failed, '执行失败'),
        ToolStatus.denied => (TraceNodeState.failed, '已拒绝'),
        ToolStatus.cancelled => (TraceNodeState.failed, '已结束'),
      };
      final args = item.arguments.trim();
      final result = item.resultText.trim();
      final failure = item.failure?.reason ?? item.failure?.code;
      final detailParts = <String>[];
      if (args.isNotEmpty) detailParts.add('参数\n$args');
      if (result.isNotEmpty) detailParts.add('结果\n$result');
      if (failure != null && failure.isNotEmpty) detailParts.add('错误\n$failure');
      final excerpt = switch (item.status) {
        ToolStatus.awaitingApproval => '等你确认这一步',
        ToolStatus.streaming => '正在准备工具调用参数…',
        ToolStatus.running => result.isEmpty ? '正在执行，等待工具返回…' : _clip(result, 76, tail: true),
        ToolStatus.succeeded => result.isEmpty ? _clip(args, 76, tail: true) : _clip(result, 76, tail: true),
        ToolStatus.failed || ToolStatus.denied || ToolStatus.cancelled => failure ?? statusText,
      };
      nodes.add(
        TraceMapNode(
          id: id,
          parentId: parent,
          kind: TraceNodeKind.tool,
          state: nodeState,
          title: '工具调用',
          excerpt: excerpt.isEmpty ? statusText : excerpt,
          detail: detailParts.isEmpty ? statusText : detailParts.join('\n\n'),
          meta: _shortToolName(item.name),
          time: span?.start,
          duration: span?.duration,
        ),
      );
      lastId = id;
      previousWasTool = true;
      toolCount++;
      continue;
    }

    if (item is NoticeChatItem) {
      final id = nextId();
      final failed = item.kind == 'error' || item.kind == 'aborted' || item.kind == 'blocked';
      nodes.add(
        TraceMapNode(
          id: id,
          parentId: lastId,
          kind: TraceNodeKind.notice,
          state: failed ? TraceNodeState.failed : TraceNodeState.done,
          title: '过程提示',
          excerpt: _clip(item.text, 78, tail: false),
          detail: item.text,
        ),
      );
      lastId = id;
      previousWasTool = false;
    }
  }

  var activeId = nodes.last.id;
  for (final node in nodes.reversed) {
    if (node.active) {
      activeId = node.id;
      break;
    }
  }
  final totalTokens = turn?.usage.total ?? 0;
  return TraceMapModel(
    nodes: List.unmodifiable(nodes),
    rootId: 'root',
    running: state.running || (turn?.running ?? false),
    steps: turn?.steps ?? nodes.where((n) => n.kind == TraceNodeKind.thought).length,
    toolCount: toolCount,
    totalTokens: totalTokens,
    duration: turn?.duration,
    activeId: activeId,
    title: state.title,
  );
}

TraceSpan? _modelSpan(TurnTrace? turn, AssistantChatItem item) {
  if (turn == null) return null;
  for (final span in turn.spans.reversed) {
    if (span.kind != TraceKind.model) continue;
    if (item.seq != null && span.seq == item.seq) return span;
    if (item.seq == null && span.open) return span;
  }
  return null;
}

int? _usageTotal(TraceSpan? span) {
  final usage = span?.usage;
  if (usage == null) return null;
  return usage.totalTokens ?? usage.inputTokens + usage.outputTokens;
}

String _modelMeta(AssistantChatItem item, TraceSpan? span) {
  final model = item.model ?? span?.model;
  if (model != null && model.trim().isNotEmpty) return model.trim();
  return item.streaming ? '生成中' : '';
}

String _shortToolName(String name) {
  var value = name;
  if (value.startsWith('mcp__')) {
    final parts = value.split('__');
    if (parts.length >= 3) value = parts.sublist(2).join('__');
  }
  return value.replaceAll('_', ' ');
}

String _clip(String text, int max, {required bool tail}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= max) return flat;
  return tail ? '…${flat.substring(flat.length - max)}' : '${flat.substring(0, max)}…';
}

// ---------------------------------------------------------------------------
// Deterministic left-to-right tree layout. Cards keep a fixed size so a live
// update only moves a node when the structure really changes.

const double kTraceNodeWidth = 98;
const double kTraceNodeHeight = 68;
const double kTraceHGap = 18;
const double kTraceVGap = 12;
const double kTraceMapPadding = 8;

class TracePositionedNode {
  const TracePositionedNode({required this.node, required this.x, required this.y, required this.depth});
  final TraceMapNode node;
  final double x;
  final double y;
  final int depth;
}

class TraceMapEdge {
  const TraceMapEdge({required this.parentId, required this.childId});
  final String parentId;
  final String childId;
}

class TraceMapLayout {
  const TraceMapLayout({required this.nodes, required this.edges, required this.width, required this.height});
  final List<TracePositionedNode> nodes;
  final List<TraceMapEdge> edges;
  final double width;
  final double height;
}

TraceMapLayout layoutTraceMap(TraceMapModel model) {
  final byId = <String, TraceMapNode>{for (final node in model.nodes) node.id: node};
  final root = byId[model.rootId] ?? model.nodes.first;
  final children = <String, List<String>>{};
  for (final node in model.nodes) {
    if (node.id == root.id) continue;
    final parent = node.parentId != null && byId.containsKey(node.parentId) && node.parentId != node.id
        ? node.parentId!
        : root.id;
    children.putIfAbsent(parent, () => []).add(node.id);
  }
  final rows = <String, double>{};
  final depths = <String, int>{};
  final visited = <String>{};
  var nextRow = 0;
  var maxDepth = 0;

  double place(String id, int depth) {
    if (!visited.add(id)) return rows[id] ?? 0.0;
    depths[id] = depth;
    if (depth > maxDepth) maxDepth = depth;
    final kids = children[id] ?? const <String>[];
    final childRows = <double>[];
    for (final kid in kids) {
      if (byId.containsKey(kid)) childRows.add(place(kid, depth + 1));
    }
    final row = childRows.isNotEmpty ? (childRows.first + childRows.last) / 2 : (nextRow++).toDouble();
    rows[id] = row;
    return row;
  }

  place(root.id, 0);
  // Defensive: nodes whose parent was a cycle or missing are attached to root.
  for (final node in model.nodes) {
    if (!visited.contains(node.id)) place(node.id, 1);
  }
  final positioned = <TracePositionedNode>[];
  for (final node in model.nodes) {
    final depth = depths[node.id] ?? 0;
    positioned.add(
      TracePositionedNode(
        node: node,
        x: kTraceMapPadding + depth * (kTraceNodeWidth + kTraceHGap),
        y: kTraceMapPadding + (rows[node.id] ?? 0.0) * (kTraceNodeHeight + kTraceVGap),
        depth: depth,
      ),
    );
  }
  final edges = <TraceMapEdge>[];
  final placedIds = {for (final p in positioned) p.node.id};
  for (final node in model.nodes) {
    if (node.id == root.id) continue;
    final parent = node.parentId != null && placedIds.contains(node.parentId) ? node.parentId! : root.id;
    edges.add(TraceMapEdge(parentId: parent, childId: node.id));
  }
  final columns = maxDepth + 1;
  return TraceMapLayout(
    nodes: positioned,
    edges: edges,
    width: kTraceMapPadding * 2 + columns * kTraceNodeWidth + (columns - 1) * kTraceHGap,
    height: kTraceMapPadding * 2 + (nextRow < 1 ? 1 : nextRow) * kTraceNodeHeight + (nextRow > 1 ? nextRow - 1 : 0) * kTraceVGap,
  );
}

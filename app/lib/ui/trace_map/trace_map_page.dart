// Live, zero-token mind map of the current conversation turn. It reads the
// already streamed ChatState (reasoning, tool calls, replies) and never asks
// the host or a model for anything new.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/chat_state.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../theme/whale_girl_sprite.dart';
import 'trace_map_model.dart';
import '../fish/fish_mind_map.dart';

String _t(BuildContext context, String zh, String en) =>
    (Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh') == 'zh' ? zh : en;

class TraceMapPage extends ConsumerStatefulWidget {
  const TraceMapPage({super.key, required this.sessionId});

  final String sessionId;

  static Route<void> route(String sessionId) =>
      MaterialPageRoute<void>(builder: (_) => FishMindMapPage(sessionId: sessionId));

  @override
  ConsumerState<TraceMapPage> createState() => _TraceMapPageState();
}

class _TraceMapPageState extends ConsumerState<TraceMapPage> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider(widget.sessionId));
    final model = buildTraceMapModel(chat);
    final layout = layoutTraceMap(model);
    final selectedId = _selectedId != null && model.nodes.any((n) => n.id == _selectedId) ? _selectedId! : model.activeId;
    final selected = model.node(selectedId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppPage(
      title: _t(context, '思维图谱', 'Mind map'),
      subtitle: Text(_t(context, '实时看见每一步思考与工具调用，不增加 Token。', 'Watch each thought and tool call live, with zero extra tokens.')),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          sliver: SliverList.list(
            children: [
              _HeroCard(model: model),
              const SizedBox(height: 12),
              _StatsRow(model: model),
              const SizedBox(height: 12),
              GlassSurface(
                tier: GlassTier.card,
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
                      child: Row(
                        children: [
                          Icon(AppIcons.trajectory, size: 18, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _t(context, 'Agent 图谱', 'Agent map'),
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    _LiveDot(active: model.running),
                                    const SizedBox(width: 5),
                                    Text(
                                      model.running
                                          ? _t(context, '实时思维链追踪', 'Live chain of thought')
                                          : _t(context, '本轮轨迹已结束', 'This turn has finished'),
                                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (selectedId != model.activeId)
                            TextButton(
                              onPressed: () => setState(() => _selectedId = null),
                              child: Text(_t(context, '聚焦当前', 'Follow live')),
                            ),
                        ],
                      ),
                    ),
                    Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.55)),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: SizedBox(
                        width: layout.width,
                        height: layout.height,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _TraceEdgePainter(
                                  layout: layout,
                                  selectedId: selectedId,
                                  line: scheme.outline.withValues(alpha: 0.5),
                                  accent: scheme.primary,
                                ),
                              ),
                            ),
                            for (final placed in layout.nodes)
                              Positioned(
                                left: placed.x,
                                top: placed.y,
                                child: _TraceNodeCard(
                                  node: placed.node,
                                  selected: placed.node.id == selectedId,
                                  onTap: () => setState(() => _selectedId = placed.node.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                      child: Text(
                        _t(context, '左右滑动查看完整链路 · 轻点任意节点查看详细内容', 'Scroll sideways for the full chain · tap a node for details'),
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _DetailCard(node: selected),
              const SizedBox(height: 14),
              Text(
                _t(
                  context,
                  '图谱只读取当前会话里已经产生的思考、工具调用与回复，不追加模型请求，也不额外消耗 Token。模型未公开的内部思考不会显示。',
                  'The map only reads thoughts, tool calls and replies already present in this session. It adds no model request and spends no extra tokens. Reasoning the model did not disclose is not shown.',
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.55),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.model});
  final TraceMapModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassSurface(
      tier: GlassTier.card,
      padding: EdgeInsets.zero,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.primaryContainer.withValues(alpha: 0.82),
              scheme.surface.withValues(alpha: 0.8),
              scheme.secondaryContainer.withValues(alpha: 0.52),
            ],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.generating, size: 12, color: scheme.primary),
                        const SizedBox(width: 5),
                        Text(
                          _t(context, 'AGENT TRACE · 实时思维追踪', 'AGENT TRACE · LIVE'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _t(context, '看见它怎么想，\n跟上它怎么做。', 'See how it thinks.\nFollow what it does.'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    model.running
                        ? _t(context, '正在实时同步本轮会话，新的思考与工具步骤会自动浮现。', 'Syncing this turn live. New thoughts and tool steps appear as they happen.')
                        : _t(context, '这一轮已经完成，可以回看每个节点的思考与执行记录。', 'This turn is complete. Review each thought and action below.'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    children: [
                      _Pill(icon: AppIcons.generating, label: _t(context, '0 额外 Token', '0 extra tokens')),
                      _Pill(icon: AppIcons.done, label: _t(context, '本地只读', 'Local read-only')),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            WhaleGirlSprite(
              pose: model.running ? WhaleGirlPose.thinking : WhaleGirlPose.happy,
              scale: 1.35,
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: scheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.model});
  final TraceMapModel model;

  @override
  Widget build(BuildContext context) {
    final duration = model.duration;
    return Row(
      children: [
        Expanded(child: _StatCard(label: _t(context, '步骤', 'Steps'), value: '${model.steps}')),
        const SizedBox(width: 8),
        Expanded(child: _StatCard(label: _t(context, '工具', 'Tools'), value: '${model.toolCount}')),
        const SizedBox(width: 8),
        Expanded(child: _StatCard(label: 'Tokens', value: _thousands(model.totalTokens))),
        const SizedBox(width: 8),
        Expanded(child: _StatCard(label: _t(context, '耗时', 'Elapsed'), value: duration == null ? (model.running ? '…' : '—') : _span(duration))),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassSurface(
      tier: GlassTier.card,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _TraceNodeCard extends StatelessWidget {
  const _TraceNodeCard({required this.node, required this.selected, required this.onTap});
  final TraceMapNode node;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusColor = switch (node.state) {
      TraceNodeState.running || TraceNodeState.waiting => scheme.primary,
      TraceNodeState.failed => scheme.error,
      TraceNodeState.done => scheme.onSurfaceVariant,
    };
    final icon = switch (node.kind) {
      TraceNodeKind.input => AppIcons.account,
      TraceNodeKind.thought => AppIcons.tip,
      TraceNodeKind.tool => AppIcons.tool,
      TraceNodeKind.reply => AppIcons.chat,
      TraceNodeKind.notice => AppIcons.error,
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '${node.title}: ${node.excerpt}',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: kTraceNodeWidth,
          height: kTraceNodeHeight,
          padding: const EdgeInsets.fromLTRB(8, 7, 7, 7),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer.withValues(alpha: 0.9) : scheme.surface.withValues(alpha: 0.84),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? scheme.primary : (node.active ? scheme.primary.withValues(alpha: 0.45) : scheme.outlineVariant.withValues(alpha: 0.72)),
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: selected ? 0.18 : 0.06),
                blurRadius: selected ? 14 : 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 12, color: selected ? scheme.primary : scheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      node.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                      boxShadow: node.active ? [BoxShadow(color: statusColor.withValues(alpha: 0.55), blurRadius: 5, spreadRadius: 1)] : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  node.excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 9.5,
                    height: 1.32,
                    color: selected ? scheme.onPrimaryContainer.withValues(alpha: 0.9) : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.node});
  final TraceMapNode node;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = switch (node.state) {
      TraceNodeState.done => _t(context, '完成', 'Done'),
      TraceNodeState.running => _t(context, '进行中', 'Running'),
      TraceNodeState.waiting => _t(context, '等待确认', 'Waiting'),
      TraceNodeState.failed => _t(context, '失败', 'Failed'),
    };
    final bits = <String>[];
    if (node.meta.isNotEmpty) bits.add(node.meta);
    if (node.duration != null) bits.add(_span(node.duration!));
    if (node.tokens != null && node.tokens! > 0) bits.add('${_thousands(node.tokens!)} tokens');
    return GlassSurface(
      tier: GlassTier.card,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  node.title,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: node.state == TraceNodeState.failed ? scheme.errorContainer : scheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  status,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: node.state == TraceNodeState.failed ? scheme.onErrorContainer : scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          if (bits.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(bits.join(' · '), style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Text(
                node.detail.isEmpty ? node.excerpt : node.detail,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.6, color: scheme.onSurface),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: active ? scheme.primary : scheme.outline,
        shape: BoxShape.circle,
        boxShadow: active ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.5), blurRadius: 6, spreadRadius: 1)] : null,
      ),
    );
  }
}

class _TraceEdgePainter extends CustomPainter {
  const _TraceEdgePainter({
    required this.layout,
    required this.selectedId,
    required this.line,
    required this.accent,
  });

  final TraceMapLayout layout;
  final String selectedId;
  final Color line;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final byId = {for (final node in layout.nodes) node.node.id: node};
    for (final edge in layout.edges) {
      final parent = byId[edge.parentId];
      final child = byId[edge.childId];
      if (parent == null || child == null) continue;
      final x1 = parent.x + kTraceNodeWidth;
      final y1 = parent.y + kTraceNodeHeight / 2;
      final x2 = child.x;
      final y2 = child.y + kTraceNodeHeight / 2;
      final bend = ((x2 - x1) * 0.5).clamp(12.0, 42.0).toDouble();
      final active = edge.childId == selectedId || edge.parentId == selectedId;
      final path = Path()
        ..moveTo(x1, y1)
        ..cubicTo(x1 + bend, y1, x2 - bend, y2, x2, y2);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = active ? 2.0 : 1.4
          ..color = (active ? accent : line).withValues(alpha: active ? 0.75 : 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TraceEdgePainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.selectedId != selectedId || oldDelegate.line != line || oldDelegate.accent != accent;
}

String _thousands(int n) {
  final raw = n.toString();
  final out = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) out.write(',');
    out.write(raw[i]);
  }
  return out.toString();
}

String _span(Duration d) {
  final ms = d.inMilliseconds;
  if (ms < 1000) return '${ms < 0 ? 0 : ms} ms';
  final sec = ms / 1000;
  if (sec < 60) return '${sec.toStringAsFixed(sec < 10 ? 1 : 0)} s';
  final m = sec ~/ 60;
  final s = (sec % 60).round();
  return '${m}m ${s}s';
}

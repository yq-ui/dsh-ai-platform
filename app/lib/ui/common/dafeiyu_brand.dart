import 'package:flutter/material.dart';

import '../theme/whale_girl_sprite.dart';

/// Brand copy for the Dafeiyu visual identity. Kept here instead of changing
/// [AppInfo.name] so system labels, package identity and tests stay stable.
abstract final class DafeiyuBrand {
  static const name = '大肥鱼';
  static const subtitle = '智能 Agent 平台';
  static const slogan = '与 AI 一起，探索更大的世界';
  static const markSemantics = '大肥鱼智能 Agent 平台';
}

/// Small circular portrait cropped from the bundled whale-girl sheet.
/// The blue-haired, blue-eyed girl with a whale hat, white fluff and scarf is
/// the same licensed character already shipped in assets/pets/whale-girl.
class DafeiyuAvatar extends StatelessWidget {
  const DafeiyuAvatar({super.key, this.size = 40, this.glow = false});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '${DafeiyuBrand.name}头像',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.alphaBlend(scheme.primary.withValues(alpha: 0.08), scheme.surface),
          border: Border.all(color: scheme.outlineVariant, width: 1),
          boxShadow: glow
              ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.14), blurRadius: size * 0.35, spreadRadius: 1)]
              : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.all(size * 0.06),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 59,
              height: 55,
              child: WhaleGirlSprite(pose: WhaleGirlPose.happy, scale: 1, animate: false),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wordmark lockup: avatar + 大肥鱼 + 智能 Agent 平台.
class DafeiyuLockup extends StatelessWidget {
  const DafeiyuLockup({super.key, this.avatarSize = 38, this.compact = false, this.color, this.showAvatar = true});

  final double avatarSize;
  final bool compact;
  final Color? color;
  final bool showAvatar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = color ?? theme.colorScheme.onSurface;
    final titleSize = compact ? 17.0 : 21.0;
    return Semantics(
      label: DafeiyuBrand.markSemantics,
      header: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showAvatar) ...[DafeiyuAvatar(size: avatarSize), SizedBox(width: compact ? 8 : 11)],
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DafeiyuBrand.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: ink,
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  letterSpacing: titleSize * 0.08,
                  height: 1.15,
                ),
              ),
              if (!compact)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    DafeiyuBrand.subtitle,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 10.5,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A profile card pairing the whale-girl portrait with the Dafeiyu name.
class DafeiyuProfileCard extends StatelessWidget {
  const DafeiyuProfileCard({super.key, this.avatarSize = 48, this.subtitle = DafeiyuBrand.subtitle, this.slogan, this.trailing});

  final double avatarSize;
  final String subtitle;
  final String? slogan;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DafeiyuPaperCard(
      child: Row(
        children: [
          DafeiyuAvatar(size: avatarSize, glow: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DafeiyuBrand.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  slogan ?? subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A flat paper card for the Dafeiyu look: hairline border, no heavy shadow.
class DafeiyuPaperCard extends StatelessWidget {
  const DafeiyuPaperCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.radius = 16});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
    return card;
  }
}
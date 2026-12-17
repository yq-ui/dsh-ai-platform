// Whale Island ("鲸屿") entry surfaces: the About page card, the Settings Hub
// banner and the keepsake medallion.
//
// Both entries are plain native rows — cover thumbnail, title, subtitle,
// chevron — built on `GlassSurface` so they sit in the same visual system as
// every other settings row. Resting UI uses the pre-rendered 3D WebP theme
// cover (or the locally cached 3D snapshot once visited) with zero resident
// WebView or WebGL overhead; tapping opens the on-demand 360°
// `WhaleIslandStageSheet`.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/easter_egg_state.dart';
import '../../whale_island/whale_island_dna.dart';
import '../whale_island/whale_island_stage_sheet.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../common/app_sheet.dart' show SheetGroup;
import 'settings_widgets.dart' show SettingsTile;
import 'voxel_badge.dart';

/// Identity hue for the Whale Island row. 2 (藕荷) is the one tint no group on
/// the Settings Hub uses, so the row reads as its own thing without shouting.
const whaleIslandHue = 2;

/// Bundled pre-rendered 3D WebP cover asset for [theme] (zero WebGL overhead).
String whaleIslandCoverAsset(WhaleIslandTheme theme) => 'assets/whale_island/covers/${theme.wireId}.webp';

String formatStargazerDate(int utcMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).toLocal();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y.$m.$d';
}

/// Opens the interactive 360° Whale Island stage sheet.
Future<void> showStargazerSheet(BuildContext context, {bool triggerUnlockCeremony = false}) =>
    showWhaleIslandStageSheet(context, triggerUnlockCeremony: triggerUnlockCeremony);

/// Quiet, understated version + star indicator on the Settings Hub's About row.
class StargazerHubPill extends StatelessWidget {
  const StargazerHubPill({super.key, required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final starColor = dark ? const Color(0xFFEAB308) : const Color(0xFFB45309);
    return Row(
      key: const ValueKey('settings-hub-stargazer-pill'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(AppIcons.favoriteActive, size: 13, color: starColor),
        const SizedBox(width: 5),
        Text(version, style: AppType.tabular(theme.textTheme.bodyMedium!)),
      ],
    );
  }
}

/// Compact 3D Voxel Tag thumbnail for the Keepsake Cabinet row.
class StargazerMedallion extends StatelessWidget {
  const StargazerMedallion({
    super.key,
    this.size = 50,
    required this.lit,
    this.handle = 'STAR',
    this.year = '2026',
  });

  final double size;
  final bool lit;
  final String handle;
  final String year;

  @override
  Widget build(BuildContext context) => VoxelTagView(
    size: size,
    lit: lit,
    yaw: -0.36,
    pitch: 0.14,
    handle: handle,
    year: year,
    showShadow: false,
  );
}

/// Rounded pre-rendered 3D Whale Island cover thumbnail shared by every entry
/// surface (About card, Settings Hub banner, Star Prompt preview card).
class WhaleIslandCoverThumbnail extends StatelessWidget {
  const WhaleIslandCoverThumbnail({
    super.key,
    required this.theme,
    required this.width,
    required this.height,
    this.cachedPreview,
    this.borderRadius = AppShape.radiusSm,
    this.assetKey,
    this.previewKey,
  });

  final WhaleIslandTheme theme;
  final double width;
  final double height;
  final Uint8List? cachedPreview;
  final BorderRadiusGeometry borderRadius;

  /// Optional keys so entry surfaces can be addressed in widget tests.
  final Key? assetKey;
  final Key? previewKey;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = dark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.06);
    return SizedBox(
      width: width,
      height: height,
      child: ClipRSuperellipse(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _WhaleIslandCoverFallback(theme: theme),
            if (cachedPreview != null)
              Image.memory(
                cachedPreview!,
                key: previewKey,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _WhaleIslandCoverAsset(key: assetKey, theme: theme),
              )
            else
              _WhaleIslandCoverAsset(key: assetKey, theme: theme),
            IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: borderRadius,
                    side: BorderSide(color: borderColor, width: 0.75),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of status under the entry title: the island's number once it has
/// one, otherwise what is still missing.
String whaleIslandEntrySubtitle(L10n l10n, StargazerRecord? stargazer) => switch (stargazer) {
  final record? when record.serialNo != null => l10n.whaleIslandSettingsEntryLit(record.serialNo!),
  _ => '',
};

/// The Whale Island row itself: a settings row like any other — tinted icon,
/// title, one line of status, chevron — so both entries read as part of the
/// page instead of an advert pasted on top of it.
class _WhaleIslandEntryTile extends ConsumerWidget {
  const _WhaleIslandEntryTile({required this.tileKey, this.statusOnTheRight = false});

  final Key tileKey;

  /// The Settings Hub keeps every row one line tall, so there the status sits
  /// on the right instead of under the title.
  final bool statusOnTheRight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final stargazer = ref.watch(easterEggProvider.select((s) => s.stargazer));
    final serialNo = stargazer?.serialNo;
    return Builder(
      builder: (rowContext) => SettingsTile(
        key: tileKey,
        icon: AppIcons.whaleIsland,
        tint: whaleIslandHue,
        title: l10n.whaleIslandSettingsEntryTitle,
        subtitle: statusOnTheRight ? null : whaleIslandEntrySubtitle(l10n, stargazer),
        value: statusOnTheRight
            ? Text(
                serialNo != null
                    ? formatWhaleIslandSerial(serialNo)
                    : '',
                style: serialNo != null ? AppType.monoLabel() : null,
              )
            : null,
        titleMaxLines: 1,
        onTap: () {
          Feel.tap();
          CardOrigin.remember(rowContext);
          unawaited(showWhaleIslandStageSheet(rowContext));
        },
      ),
    );
  }
}

/// Whale Island entry row perched under `SettingsOverview` on the Settings Hub.
class WhaleIslandSettingsBanner extends StatelessWidget {
  const WhaleIslandSettingsBanner({super.key});

  @override
  Widget build(BuildContext context) => const SheetGroup(
    margin: EdgeInsets.fromLTRB(16, 0, 16, 24),
    children: [
      _WhaleIslandEntryTile(tileKey: ValueKey('settings-whale-island-banner'), statusOnTheRight: true),
    ],
  );
}

/// 鲸屿 3D 小屋入口卡：直接进入 360° 盒庭（不再需要 Star 领取）。
class StargazerPlaqueCard extends StatelessWidget {
  const StargazerPlaqueCard({super.key});

  @override
  Widget build(BuildContext context) => const SheetGroup(
    margin: EdgeInsets.fromLTRB(16, 4, 16, 20),
    children: [
      _WhaleIslandEntryTile(tileKey: ValueKey('stargazer-plaque-card')),
    ],
  );
}

/// Pre-rendered 3D theme cover asset backed by a theme-toned gradient so there
/// is never a blank frame while the WebP decodes or if decoding fails.
class _WhaleIslandCoverAsset extends StatelessWidget {
  const _WhaleIslandCoverAsset({super.key, required this.theme});

  final WhaleIslandTheme theme;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      _WhaleIslandCoverFallback(theme: theme),
      Image.asset(
        whaleIslandCoverAsset(theme),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ],
  );
}

/// Lightweight theme-toned gradient block shown only if a cover asset fails to decode.
class _WhaleIslandCoverFallback extends StatelessWidget {
  const _WhaleIslandCoverFallback({required this.theme});

  final WhaleIslandTheme theme;

  @override
  Widget build(BuildContext context) {
    final backdrop = Color(theme.backdropArgb);
    final ambient = Color(theme.ambientArgb);
    final metal = Color(theme.metalArgb);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            backdrop,
            Color.lerp(backdrop, ambient, 0.55)!,
            Color.lerp(backdrop, metal, 0.22)!,
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// Poses available from the bundled whale-girl sprite sheets (assets/pets/whale-girl).
enum WhaleGirlPose { idle, happy, thinking, typing }

class _PoseSpec {
  const _PoseSpec(this.sheet, this.frameW, this.frameH, this.cols, this.ms);
  final String sheet;
  final double frameW;
  final double frameH;
  final int cols;
  final int ms;
}

const _specs = {
  WhaleGirlPose.idle: _PoseSpec('idle.png', 52, 49, 13, 3600),
  WhaleGirlPose.happy: _PoseSpec('happy.png', 59, 55, 11, 2100),
  WhaleGirlPose.thinking: _PoseSpec('thinking.png', 55, 60, 16, 3400),
  WhaleGirlPose.typing: _PoseSpec('typing.png', 53, 57, 14, 2600),
};

/// A crisp crop of one frame from the bundled whale-girl sheet. The asset is
/// already licensed for use in the app and stays entirely local (no network).
class WhaleGirlSprite extends StatefulWidget {
  const WhaleGirlSprite({
    super.key,
    this.pose = WhaleGirlPose.happy,
    this.scale = 1.6,
    this.animate = true,
  });

  final WhaleGirlPose pose;
  final double scale;
  final bool animate;

  @override
  State<WhaleGirlSprite> createState() => _WhaleGirlSpriteState();
}

class _WhaleGirlSpriteState extends State<WhaleGirlSprite> with SingleTickerProviderStateMixin {
  late final AnimationController _clock;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: _duration(widget.pose));
    if (widget.animate) _clock.repeat();
  }

  @override
  void didUpdateWidget(WhaleGirlSprite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pose != widget.pose || oldWidget.animate != widget.animate) {
      _clock.duration = _duration(widget.pose);
      if (widget.animate) {
        _clock.repeat();
      } else {
        _clock.stop();
        _clock.value = 0;
      }
    }
  }

  Duration _duration(WhaleGirlPose pose) => Duration(milliseconds: _specs[pose]!.ms);

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = _specs[widget.pose]!;
    final w = spec.frameW * widget.scale;
    final h = spec.frameH * widget.scale;
    return ExcludeSemantics(
      child: SizedBox(
        width: w,
        height: h,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 0,
            maxWidth: double.infinity,
            minHeight: 0,
            maxHeight: double.infinity,
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) {
                final index = (_clock.value * spec.cols).floor().clamp(0, spec.cols - 1);
                return Transform.translate(
                  offset: Offset(-index * spec.frameW * widget.scale, 0),
                  child: Image.asset(
                    'assets/pets/whale-girl/${spec.sheet}',
                    width: spec.frameW * spec.cols * widget.scale,
                    height: h,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.none,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

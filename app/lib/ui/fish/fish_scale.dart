import 'package:flutter/material.dart';

/// 统一的版面标尺：手机上就是原尺寸；平板/折叠屏展开时把内容收到可读宽度内，
/// 同时给系统字号倍率封顶，避免大字号把一行撑爆、把列表挤得只剩一条。
class FishScale extends StatelessWidget {
  const FishScale({super.key,required this.child,this.maxWidth=640});
  final Widget child;
  final double maxWidth;
  @override Widget build(BuildContext context){
    final media=MediaQuery.of(context);
    final narrow=media.size.width<600;
    final scale=media.textScaler.clamp(minScaleFactor:0.85,maxScaleFactor:narrow?1.25:1.1);
    return MediaQuery(
      data:media.copyWith(textScaler:scale),
      child:Center(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:maxWidth),child:child)),
    );
  }
}
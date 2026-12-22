import 'package:flutter/material.dart';
import 'package:flutter/services.dart';


/// The supplied ink-wash artwork, cropped to illustration-only regions.
/// Every label, button and value on this UI is a real Flutter widget.
class FishArt extends StatelessWidget {
  const FishArt(this.name,{super.key,this.width,this.height,this.fit=BoxFit.cover,this.alignment=Alignment.center});
  final String name; final double? width,height; final BoxFit fit; final Alignment alignment;
  static const _assets = <String,String>{
    'splash':'assets/ink/crops/splash.jpg',
    'portrait':'assets/ink/crops/portrait.jpg',
    'home':'assets/ink/crops/home_banner.jpg',
    'mountains':'assets/ink/crops/home_banner.jpg',
    'land':'assets/ink/crops/splash.jpg',
    'profile':'assets/ink/crops/profile_banner.jpg',
    'branch':'assets/ink/crops/branch.jpg',
    'girl':'assets/ink/crops/workspace_girl.jpg',
    'dock':'assets/ink/crops/splash.jpg',
    'team':'assets/ink/crops/team_girl.jpg',
    'friend1':'assets/ink/crops/friend1.jpg',
    'friend2':'assets/ink/crops/friend2.jpg',
    'friend3':'assets/ink/crops/friend3.jpg',
    'friend4':'assets/ink/crops/friend4.jpg',
  };
  @override Widget build(BuildContext context){
    final asset=_assets[name];
    if(asset==null) return SizedBox(width:width,height:height);
    return Image.asset(asset,width:width,height:height,fit:fit,alignment:alignment,filterQuality:FilterQuality.high,gaplessPlayback:true,excludeFromSemantics:true,errorBuilder:(_,_,_)=>SizedBox(width:width,height:height));
  }
}

/// Paper mist behind the app: a soft pink-white field and a low mountain wash.
class FishBackdrop extends StatelessWidget {
  const FishBackdrop({super.key,required this.child,this.drawMountains=true});
  final Widget child; final bool drawMountains;
  @override Widget build(BuildContext context){
    final dark=Theme.of(context).brightness==Brightness.dark;
    return Stack(fit:StackFit.expand,children:[
      ColoredBox(color:dark?const Color(0xff141923):const Color(0xfff2f1f4)),
      if(!dark) const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xfff8f6f8),Color(0xfff0eff3),Color(0xfff7f3f4)]))),
      if(drawMountains&&!dark) Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(widthFactor:1,heightFactor:.42,child:Opacity(opacity:.20,child:FishArt('mountains',fit:BoxFit.cover,alignment:Alignment.topCenter)))),
      child,
    ]);
  }
}

/// The very light water-ink wash used by AppBackdrop.
class FishMist extends StatelessWidget {
  const FishMist({super.key,this.strength=.25,this.name='mountains',this.alignment=Alignment.bottomCenter});
  final double strength; final String name; final Alignment alignment;
  @override Widget build(BuildContext context)=>IgnorePointer(child:Opacity(opacity:strength,child:ShaderMask(blendMode:BlendMode.dstIn,shaderCallback:(b)=>const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Colors.black,Colors.black],stops:[0,.5,1]).createShader(b),child:FishArt(name,alignment:alignment))));
}

/// Translucent white card with the faint white edge seen in the reference.
class FishGlass extends StatelessWidget {
  const FishGlass({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius = 20, this.onTap, this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;
  @override Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    final fill = color ?? (dark ? s.surfaceContainerHigh : Colors.white).withValues(alpha: dark ? .82 : .62);
    final body = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: [BoxShadow(color: s.shadow.withValues(alpha: dark ? .16 : .075), blurRadius: 20, offset: const Offset(0, 6))]),
      child: Material(
        color: fill,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: Colors.white.withValues(alpha: dark ? .12 : .9))),
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

/// Cold launch: supplied first-panel artwork with a fading entrance and a
/// moving hairline at the bottom. Custom launch media still takes precedence.
class FishLaunch extends StatelessWidget {
  const FishLaunch({super.key,required this.motion,required this.reduced});
  final Animation<double> motion; final bool reduced;
  @override Widget build(BuildContext context){
    final opacity=reduced?const AlwaysStoppedAnimation<double>(1):motion.drive(CurveTween(curve:const Interval(0,.16,curve:Curves.easeOut)));
    return AnnotatedRegion<SystemUiOverlayStyle>(value:SystemUiOverlayStyle.dark,child:ColoredBox(color:const Color(0xfff0eef1),child:Stack(fit:StackFit.expand,children:[
      Positioned.fill(child:FadeTransition(opacity:opacity,child:const FishArt('splash',fit:BoxFit.cover))),
      if(!reduced) SafeArea(minimum:const EdgeInsets.only(bottom:22),child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(widthFactor:.46,child:AnimatedBuilder(animation:motion,builder:(context,_)=>LinearProgressIndicator(value:motion.value,minHeight:2.5,borderRadius:BorderRadius.circular(2),color:const Color(0xff364663),backgroundColor:const Color(0x30364663))))))
    ])));
  }
}
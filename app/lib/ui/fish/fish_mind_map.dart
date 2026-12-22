import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/chat_state.dart';
import '../common/fish_paper.dart';
import '../share/share_entry.dart' show shareConversation;
import '../theme/app_icons.dart';
import '../trace_map/trace_map_model.dart';
import 'fish_kit.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

/// Live trace map drawn as the reference's ink-wash orbit. Nodes are derived
/// only from the real ChatState already in memory; no model call is added.
class FishMindMapPage extends ConsumerStatefulWidget {
  const FishMindMapPage({super.key,this.sessionId});
  final String? sessionId;
  @override ConsumerState<FishMindMapPage> createState()=>_FishMindMapPageState();
}

class _FishMindMapPageState extends ConsumerState<FishMindMapPage> {
  String? _selectedId;
  @override Widget build(BuildContext context){
    final id=widget.sessionId;
    final chat=id==null?null:ref.watch(chatProvider(id));
    final model=chat==null?null:buildTraceMapModel(chat);
    final nodes=model?.nodes ?? const <TraceMapNode>[];
    final selectedId=_selectedId!=null && nodes.any((n)=>n.id==_selectedId)?_selectedId:model?.activeId;
    final selected=nodes.where((n)=>n.id==selectedId).firstOrNull;
    return Material(type:MaterialType.transparency,child:FishBackdrop(drawMountains:false,child:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(12,8,12,0),child:Row(children:[
        const FishBackIconButton(),
        const SizedBox(width:8),
        const Expanded(child:Text('思维图谱',style:TextStyle(fontSize:21,fontWeight:FontWeight.w600,color:fishInk))),
        FishCircleButton(icon:AppIcons.share,onTap:()=>id==null?null:shareConversation(context,id),tooltip:_t(context,'分享当前对话','Share conversation')),
      ])),
      Expanded(child:LayoutBuilder(builder:(context,constraints){
        final w=constraints.maxWidth,h=constraints.maxHeight;
        final cx=w/2,cy=h*.44;
        final rx=math.max(78.0,math.min(w*.34,155.0));
        final ry=math.max(78.0,math.min(h*.26,176.0));
        final shown=nodes.take(6).toList();
        final points=<Offset>[for(var i=0;i<shown.length;i++) Offset(cx+rx*math.cos(-math.pi/2+i*2*math.pi/math.max(1,shown.length)),cy+ry*math.sin(-math.pi/2+i*2*math.pi/math.max(1,shown.length)))];
        return Stack(clipBehavior:Clip.none,children:[
          Positioned.fill(child:Opacity(opacity:.46,child:FishArt('home',fit:BoxFit.cover,alignment:Alignment.topCenter))),
          Positioned.fill(child:Opacity(opacity:.32,child:Transform.flip(flipY:true,child:FishArt('home',fit:BoxFit.cover,alignment:Alignment.bottomCenter)))),
          Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0x99f7f5f8),Color(0x44f4f1f4),Color(0xbbf7f3f5)])))),
          Positioned.fill(child:CustomPaint(painter:_OrbitPainter(center:Offset(cx,cy),points:points,selected:shown.indexWhere((n)=>n.id==selectedId),ink:fishNavy))),
          if(shown.isEmpty)
            Positioned(left:28,right:28,top:cy+130,child:FishCenteredHint(icon:AppIcons.trajectory,title:id==null?_t(context,'先打开一个对话','Open a conversation first'):_t(context,'图谱还是空的','The map is empty'),body:_t(context,'发送一条消息后，思考、工具调用和回复会在这里实时展开。','Thoughts, tools and replies will appear here live after a message.')))
          else
            Positioned(left:16,right:16,top:cy+128,child:Text.rich(TextSpan(style:const TextStyle(fontSize:12,color:fishMuted,height:1.5),children:[const TextSpan(text:'图谱只读取当前会话已有的思考、工具调用与回复，不增加 Token。')]))),
          Positioned(left:cx-61,top:cy-61,child:_CenterAvatar(name:'大肥鱼')),
          for(var i=0;i<shown.length;i++)
            Positioned(left:(points[i].dx-48).clamp(4.0,w-100),top:(points[i].dy-19).clamp(10.0,h-120),child:_NodeChip(node:shown[i],selected:shown[i].id==selectedId,onTap:()=>setState(()=>_selectedId=shown[i].id))),
          if(selected!=null&&shown.length>1)
            Positioned(left:16,right:16,bottom:76,child:FishGlass(radius:18,padding:const EdgeInsets.symmetric(horizontal:13,vertical:9),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${selected.title}${selected.meta.isNotEmpty?' · ${selected.meta}':''}',style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:fishInk)),
              const SizedBox(height:2),
              Text(selected.excerpt.isEmpty?selected.detail:selected.excerpt,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,height:1.4,color:fishMuted)),
            ]))),
          Positioned(left:20,right:20,bottom:14,child:FishGlass(radius:30,padding:const EdgeInsets.symmetric(horizontal:18,vertical:13),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
            Icon(model?.running==true?AppIcons.voice:AppIcons.askAi,size:20,color:fishNavy),
            const SizedBox(width:10),
            Flexible(child:Text(model?.running==true?'Agent 正在思考中…':(nodes.isEmpty?'等待新的思考…':'本轮思考已完成'),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w500,color:fishInk))),
          ]))),
        ]);
      })),
    ]))));
  }
}

class _CenterAvatar extends StatelessWidget {
  const _CenterAvatar({required this.name});
  final String name;
  @override Widget build(BuildContext context)=>SizedBox(width:122,height:122,child:Stack(alignment:Alignment.center,children:[
    Container(width:118,height:118,decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.white.withValues(alpha:.55),border:Border.all(color:Colors.white,width:3),boxShadow:[BoxShadow(color:const Color(0xff7086a8).withValues(alpha:.22),blurRadius:28,spreadRadius:5)])),
    const ClipOval(child:SizedBox(width:106,height:106,child:FishArt('portrait'))),
    Positioned(bottom:10,child:DecoratedBox(decoration:BoxDecoration(color:Colors.white.withValues(alpha:.54),borderRadius:BorderRadius.circular(12)),child:const Padding(padding:EdgeInsets.symmetric(horizontal:8,vertical:2),child:Text('Agent',style:TextStyle(fontSize:11,color:fishInk,fontWeight:FontWeight.w600))))),
  ]));
}

class _NodeChip extends StatelessWidget {
  const _NodeChip({required this.node, required this.selected, required this.onTap});
  final TraceMapNode node;
  final bool selected;
  final VoidCallback onTap;
  @override Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: node.title,
    child: Material(
      color: selected ? Colors.white.withValues(alpha: .9) : Colors.white.withValues(alpha: .64),
      shape: StadiumBorder(side: BorderSide(color: selected ? const Color(0xff8aa4ca) : Colors.white.withValues(alpha: .94))),
      elevation: 1.5,
      shadowColor: const Color(0x337a8ca8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 130),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(node.kind == TraceNodeKind.tool ? AppIcons.tool : (node.kind == TraceNodeKind.thought ? AppIcons.askAi : (node.kind == TraceNodeKind.reply ? AppIcons.chat : AppIcons.edit)), size: 13, color: fishNavy),
              const SizedBox(width: 5),
              Flexible(child: Text(node.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: fishInk))),
            ]),
          ),
        ),
      ),
    ),
  );
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter({required this.center,required this.points,required this.selected,required this.ink});
  final Offset center; final List<Offset> points; final int selected; final Color ink;
  @override void paint(Canvas canvas,Size size){
    final line=Paint()..color=ink.withValues(alpha:.23)..style=PaintingStyle.stroke..strokeWidth=1.1;
    final arc=Paint()..color=Colors.white.withValues(alpha:.6)..style=PaintingStyle.stroke..strokeWidth=1.0;
    canvas.drawOval(Rect.fromCenter(center:center,width:math.max(1,size.width*.68),height:math.max(1,size.height*.46)),arc);
    canvas.drawOval(Rect.fromCenter(center:center,width:math.max(1,size.width*.49),height:math.max(1,size.height*.35)),line..color=ink.withValues(alpha:.13));
    for(var i=0;i<points.length;i++){
      final p=points[i]; final dir=p-center; final start=center+dir*.145;
      final curve=Path()..moveTo(start.dx,start.dy)..quadraticBezierTo(start.dx+dir.dx*.55,start.dy+dir.dy*.15,p.dx,p.dy);
      final Paint stroke;
      if(i==selected){stroke=Paint()..color=const Color(0xff718db7).withValues(alpha:.65)..style=PaintingStyle.stroke..strokeWidth=1.5;}else{stroke=Paint()..color=ink.withValues(alpha:.20)..style=PaintingStyle.stroke..strokeWidth=1.0;}
      canvas.drawPath(curve,stroke);
      canvas.drawCircle(p,3.2,Paint()..color=i==selected?const Color(0xff607fa9):Colors.white.withValues(alpha:.9));
    }
  }
  @override bool shouldRepaint(_OrbitPainter old)=>old.center!=center||old.selected!=selected||old.points.length!=points.length;
}
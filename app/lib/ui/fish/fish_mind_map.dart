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

/// 实时思维轨迹：上面是水墨环形图，下面是全部步骤的可滚动清单。
/// 节点只从内存里的 ChatState 推导，不追加任何模型请求。
class FishMindMapPage extends ConsumerStatefulWidget {
  const FishMindMapPage({super.key,this.sessionId});
  final String? sessionId;
  @override ConsumerState<FishMindMapPage> createState()=>_FishMindMapPageState();
}

class _FishMindMapPageState extends ConsumerState<FishMindMapPage> {
  String? _selectedId;

  @override
  Widget build(BuildContext context){
    final id=widget.sessionId;
    final chat=id==null?null:ref.watch(chatProvider(id));
    final model=chat==null?null:buildTraceMapModel(chat);
    final nodes=model?.nodes ?? const <TraceMapNode>[];
    final selectedId=_selectedId!=null && nodes.any((n)=>n.id==_selectedId)?_selectedId:model?.activeId;
    return Material(
      type:MaterialType.transparency,
      child:FishBackdrop(
        drawMountains:false,
        child:SafeArea(
          child:Column(
            children:[
              Padding(
                padding:const EdgeInsets.fromLTRB(12,8,12,0),
                child:Row(children:[
                  const FishBackIconButton(),
                  const SizedBox(width:8),
                  const Expanded(child:Text('思维图谱',style:TextStyle(fontSize:21,fontWeight:FontWeight.w600,color:fishInk))),
                  FishCircleButton(icon:AppIcons.share,onTap:()=>id==null?null:shareConversation(context,id),tooltip:_t(context,'分享当前对话','Share conversation')),
                ]),
              ),
              SizedBox(height:MediaQuery.sizeOf(context).height*0.40,child:_Orbit(nodes:nodes,selectedId:selectedId,onPick:(v)=>setState(()=>_selectedId=v))),
              Padding(
                padding:const EdgeInsets.fromLTRB(16,2,16,4),
                child:Row(children:[
                  Text(_t(context,'全部步骤','All steps'),style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:fishInk)),
                  const SizedBox(width:6),
                  Text('${nodes.length}',style:const TextStyle(fontSize:11,color:fishMuted)),
                  const Spacer(),
                  if(model?.running==true)
                    Row(children:[const Icon(AppIcons.voice,size:14,color:fishNavy),const SizedBox(width:4),Text(_t(context,'正在思考…','Thinking…'),style:const TextStyle(fontSize:11,color:fishMuted))]),
                ]),
              ),
              Expanded(child:_StepList(nodes:nodes,selectedId:selectedId,onPick:(v)=>setState(()=>_selectedId=v),empty:id==null)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Orbit extends StatelessWidget {
  const _Orbit({required this.nodes,required this.selectedId,required this.onPick});
  final List<TraceMapNode> nodes; final String? selectedId; final ValueChanged<String> onPick;
  @override Widget build(BuildContext context){
    return LayoutBuilder(builder:(context,constraints){
      final w=constraints.maxWidth,h=constraints.maxHeight;
      final cx=w/2,cy=h*.46;
      final rx=math.max(58.0,math.min(w*.28,120.0));
      final ry=math.max(52.0,math.min(h*.30,104.0));
      final points=<Offset>[];
      for(var i=0;i<nodes.length;i++){
        final ring=i~/6;
        final slot=i%6;
        final per=math.min(6,nodes.length-ring*6);
        final grow=1+0.62*ring;
        final a=-math.pi/2+slot*2*math.pi/math.max(1,per);
        points.add(Offset(cx+rx*grow*math.cos(a),cy+ry*grow*math.sin(a)));
      }
      return Stack(clipBehavior:Clip.none,children:[
        Positioned.fill(child:Opacity(opacity:.42,child:FishArt('home',fit:BoxFit.cover,alignment:Alignment.topCenter))),
        Positioned.fill(child:DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0x99f7f5f8),Color(0x33f4f1f4),Color(0xccf7f3f5)])))),
        Positioned.fill(child:CustomPaint(painter:_OrbitPainter(center:Offset(cx,cy),points:points,selected:nodes.indexWhere((n)=>n.id==selectedId),ink:fishNavy))),
        Positioned(left:cx-52,top:cy-52,child:const _CenterAvatar()),
        for(var i=0;i<nodes.length;i++)
          Positioned(
            left:(points[i].dx-52).clamp(0.0,math.max(0.0,w-104)),
            top:(points[i].dy-18).clamp(0.0,math.max(0.0,h-40)),
            child:_NodeChip(node:nodes[i],selected:nodes[i].id==selectedId,onTap:()=>onPick(nodes[i].id)),
          ),
      ]);
    });
  }
}

class _StepList extends StatelessWidget {
  const _StepList({required this.nodes,required this.selectedId,required this.onPick,required this.empty});
  final List<TraceMapNode> nodes; final String? selectedId; final ValueChanged<String> onPick; final bool empty;
  @override Widget build(BuildContext context){
    if(nodes.isEmpty){
      return FishCenteredHint(
        icon:AppIcons.trajectory,
        title:empty?_t(context,'先打开一个对话','Open a conversation first'):_t(context,'图谱还是空的','The map is empty'),
        body:_t(context,'发送一条消息后，思考、工具调用和回复会在这里逐条展开。','Thoughts, tools and replies appear here one by one after a message.'),
      );
    }
    return ListView.builder(
      padding:const EdgeInsets.fromLTRB(16,0,16,16),
      itemCount:nodes.length,
      itemBuilder:(context,index){
        final node=nodes[index];
        final on=node.id==selectedId;
        return Padding(
          padding:const EdgeInsets.only(bottom:6),
          child:FishGlass(
            radius:14,
            onTap:()=>onPick(node.id),
            padding:const EdgeInsets.fromLTRB(10,8,10,8),
            child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Icon(node.kind==TraceNodeKind.tool?AppIcons.tool:(node.kind==TraceNodeKind.thought?AppIcons.askAi:(node.kind==TraceNodeKind.reply?AppIcons.chat:AppIcons.edit)),size:15,color:on?fishNavy:fishMuted),
              const SizedBox(width:8),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${index+1}. ${node.title}${node.meta.isEmpty?'':' · ${node.meta}'}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12.5,fontWeight:FontWeight.w600,color:on?fishNavy:fishInk)),
                if(node.excerpt.isNotEmpty) Padding(padding:const EdgeInsets.only(top:2),child:Text(node.excerpt,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,height:1.4,color:fishMuted))),
              ])),
            ]),
          ),
        );
      },
    );
  }
}

class _CenterAvatar extends StatelessWidget {
  const _CenterAvatar();
  @override Widget build(BuildContext context)=>SizedBox(width:104,height:104,child:Stack(alignment:Alignment.center,children:[
    Container(width:100,height:100,decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.white.withValues(alpha:.55),border:Border.all(color:Colors.white,width:3),boxShadow:[BoxShadow(color:const Color(0xff7086a8).withValues(alpha:.22),blurRadius:26,spreadRadius:4)])),
    const ClipOval(child:SizedBox(width:90,height:90,child:FishArt('portrait'))),
  ]));
}

class _NodeChip extends StatelessWidget {
  const _NodeChip({required this.node,required this.selected,required this.onTap});
  final TraceMapNode node; final bool selected; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Semantics(button:true,selected:selected,label:node.title,child:Material(color:selected?Colors.white.withValues(alpha:.9):Colors.white.withValues(alpha:.64),shape:StadiumBorder(side:BorderSide(color:selected?const Color(0xff8aa4ca):Colors.white.withValues(alpha:.94))),elevation:1.5,shadowColor:const Color(0x337a8ca8),clipBehavior:Clip.antiAlias,child:InkWell(onTap:onTap,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:104),child:Padding(padding:const EdgeInsets.symmetric(horizontal:9,vertical:7),child:Row(mainAxisSize:MainAxisSize.min,children:[
    Icon(node.kind==TraceNodeKind.tool?AppIcons.tool:(node.kind==TraceNodeKind.thought?AppIcons.askAi:(node.kind==TraceNodeKind.reply?AppIcons.chat:AppIcons.edit)),size:12,color:fishNavy),
    const SizedBox(width:4),
    Flexible(child:Text(node.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w500,color:fishInk))),
  ]))))));
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter({required this.center,required this.points,required this.selected,required this.ink});
  final Offset center; final List<Offset> points; final int selected; final Color ink;
  @override void paint(Canvas canvas,Size size){
    final arc=Paint()..color=Colors.white.withValues(alpha:.6)..style=PaintingStyle.stroke..strokeWidth=1.0;
    canvas.drawOval(Rect.fromCenter(center:center,width:math.max(1,size.width*.62),height:math.max(1,size.height*.44)),arc);
    for(var i=0;i<points.length;i++){
      final p=points[i]; final dir=p-center; final start=center+dir*.14;
      final curve=Path()..moveTo(start.dx,start.dy)..quadraticBezierTo(start.dx+dir.dx*.55,start.dy+dir.dy*.15,p.dx,p.dy);
      final stroke=i==selected
        ? (Paint()..color=const Color(0xff718db7).withValues(alpha:.65)..style=PaintingStyle.stroke..strokeWidth=1.5)
        : (Paint()..color=ink.withValues(alpha:.20)..style=PaintingStyle.stroke..strokeWidth=1.0);
      canvas.drawPath(curve,stroke);
      canvas.drawCircle(p,3.0,Paint()..color=i==selected?const Color(0xff607fa9):Colors.white.withValues(alpha:.9));
    }
  }
  @override bool shouldRepaint(_OrbitPainter old)=>old.center!=center||old.selected!=selected||old.points.length!=points.length;
}
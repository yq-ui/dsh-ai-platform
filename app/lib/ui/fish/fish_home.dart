import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/sessions_state.dart';
import '../common/dafeiyu_brand.dart';
import '../common/fish_paper.dart';
import '../features/skills_page.dart';
import '../plugins/plugins_screen.dart';
import '../shell/session_search_page.dart' show showSessionSearch;
import '../theme/app_icons.dart';
import 'fish_kit.dart';
import 'fish_mind_map.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

class FishHome extends ConsumerWidget {
  const FishHome({super.key,required this.onOpenDrawer});
  final VoidCallback onOpenDrawer;
  Future<void> _search(BuildContext context,WidgetRef ref) async {
    final id=await showSessionSearch(context);
    if(id==null||!context.mounted)return;
    ref.read(currentSessionProvider.notifier).select(id);
    fishGoTab(context,ref,1);
  }
  void _newChat(BuildContext context,WidgetRef ref){
    ref.read(currentSessionProvider.notifier).select(null);
    fishGoTab(context,ref,1);
  }
  void _push(BuildContext context,Widget page)=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
  @override Widget build(BuildContext context,WidgetRef ref){
    final name=fishName(ref);
    final sessionId=ref.watch(currentSessionProvider);
    final asyncSessions=ref.watch(sessionsProvider);
    final rows=[for(final s in asyncSessions.value ?? const <SessionSummary>[]) if(!s.blank && !s.isSubagent) s]..sort((a,b)=>b.updatedAt.compareTo(a.updatedAt));
    final recent=rows.take(3).toList();
    final nameStyle=const TextStyle(fontSize:20,height:1.12,fontWeight:FontWeight.w700,color:fishInk,letterSpacing:.3);
    return Material(type:MaterialType.transparency,child:FishBackdrop(child:SafeArea(bottom:false,child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.fromLTRB(16,10,16,22),sliver:SliverList.list(children:[
        Row(children:[
          const FishAvatar(size:52),
          const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(name,style:nameStyle),const SizedBox(height:3),Text(DafeiyuBrand.subtitle,style:const TextStyle(fontSize:11.5,color:fishMuted,letterSpacing:.4))])),
          FishCircleButton(icon:AppIcons.search,onTap:()=>_search(context,ref),tooltip:_t(context,'搜索对话','Search conversations')),
          const SizedBox(width:9),
          FishCircleButton(icon:AppIcons.menu,onTap:onOpenDrawer,tooltip:_t(context,'功能菜单','Menu')),
        ]),
        const SizedBox(height:14),
        _HomeBanner(onTap:()=>_newChat(context,ref)),
        const SizedBox(height:12),
        FishGlass(padding:const EdgeInsets.symmetric(horizontal:6,vertical:9),child:Row(children:[
          Expanded(child:_QuickAction(icon:AppIcons.bot,label:_t(context,'创建 Agent','Create Agent'),onTap:()=>_newChat(context,ref))),
          Expanded(child:_QuickAction(icon:AppIcons.skill,label:_t(context,'技能中心','Skills'),onTap:()=>_push(context,SkillsPage(sessionId:sessionId ?? '')))),
          Expanded(child:_QuickAction(icon:AppIcons.trajectory,label:_t(context,'思维图谱','Mind map'),onTap:()=>_push(context,FishMindMapPage(sessionId:sessionId)))),
          Expanded(child:_QuickAction(icon:AppIcons.plugin,label:_t(context,'插件市场','Plugins'),onTap:()=>_push(context,const PluginsScreen()))),
        ])),
        const SizedBox(height:18),
        FishSectionTitle(title:_t(context,'最近对话','Recent chats'),action:_t(context,'更多','More'),onAction:()=>fishGoTab(context,ref,1)),
        const SizedBox(height:6),
        if(asyncSessions.hasError && !asyncSessions.hasValue)
          FishGlass(child:FishCenteredHint(icon:AppIcons.error,title:_t(context,'无法读取对话','Could not load chats'),actionLabel:_t(context,'重试','Retry'),onAction:()=>ref.invalidate(sessionsProvider)))
        else if(asyncSessions.isLoading && !asyncSessions.hasValue)
          const FishGlass(padding:EdgeInsets.symmetric(vertical:26),child:Center(child:SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2))))
        else if(recent.isEmpty)
          FishGlass(child:FishCenteredHint(icon:AppIcons.chat,title:_t(context,'还没有对话','No conversations yet'),body:_t(context,'开始一段新对话，最近记录会出现在这里。','Start a conversation and it will appear here.'),actionLabel:_t(context,'开始新对话','New chat'),onAction:()=>_newChat(context,ref)))
        else
          FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[
            for(var i=0;i<recent.length;i++)...[
              if(i>0) const FishDivider(),
              _RecentRow(index:i,session:recent[i],onTap:(){ref.read(currentSessionProvider.notifier).select(recent[i].sessionId);fishGoTab(context,ref,1);}),
            ],
          ])),
      ])),
    ]))));
  }
}

class _HomeBanner extends StatelessWidget {
  const _HomeBanner({required this.onTap});
  final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Semantics(button:true,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(24),child:SizedBox(height:143,child:ClipRRect(borderRadius:BorderRadius.circular(24),child:Stack(fit:StackFit.expand,children:[
    const FishArt('home',fit:BoxFit.cover,alignment:Alignment.topCenter),
    const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Color(0x55ffffff),Color(0xbbf7f5f7)]))),
    Positioned(left:7,right:7,bottom:8,child:FishGlass(radius:18,padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),child:Row(children:[const Expanded(child:Text('让 AI，成为你的伙伴',style:TextStyle(fontSize:13.5,fontWeight:FontWeight.w500,color:fishInk))),Icon(AppIcons.disclosure,size:17,color:fishInk.withValues(alpha:.7))]))),
  ])))));
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon,required this.label,required this.onTap});
  final IconData icon; final String label; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Semantics(button:true,label:label,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(16),child:Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:44,height:44,decoration:BoxDecoration(color:const Color(0xffe9edf5),shape:BoxShape.circle),child:Icon(icon,size:22,color:fishNavy)),const SizedBox(height:6),Text(label,style:const TextStyle(fontSize:11.5,color:fishInk),maxLines:1,overflow:TextOverflow.ellipsis)]))));
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.index,required this.session,required this.onTap});
  final int index; final SessionSummary session; final VoidCallback onTap;
  @override Widget build(BuildContext context){
    final title=session.projections.title?.trim();
    final preset=session.projections.agentPreset?.trim();
    final name=title!=null&&title.isNotEmpty?title:(preset!=null&&preset.isNotEmpty?preset:(Localizations.maybeLocaleOf(context)?.languageCode=='en'?'New chat':'新对话'));
    final status=session.running?'正在运行':'点击继续对话';
    return InkWell(onTap:onTap,child:Padding(padding:const EdgeInsets.fromLTRB(12,10,10,10),child:Row(children:[
      index==0?const FishAvatar(size:40):FriendAvatar(index:index,size:40),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13.5,fontWeight:FontWeight.w500,color:fishInk)),const SizedBox(height:3),Text(status,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11.5,color:fishMuted))])),
      const SizedBox(width:8),
      Text(fishTime(session.updatedAt),style:const TextStyle(fontSize:10.5,color:fishMuted)),
      const SizedBox(width:3),
      const Icon(AppIcons.disclosure,size:15,color:fishMuted),
    ])));
  }
}
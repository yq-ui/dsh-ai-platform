import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/sessions_state.dart';
import '../../state/workspaces_state.dart';
import '../../team_os/team_os_controller.dart';
import '../common/dafeiyu_brand.dart';
import '../common/fish_paper.dart';
import '../files/files_page.dart';
import '../share_code/profile_share_sheet.dart' show showShareProfileSheet;
import '../theme/app_icons.dart';
import '../workspace/workspace_actions.dart' show startConversationIn;
import 'fish_kit.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

class FishProfile extends ConsumerWidget {
  const FishProfile({super.key,this.embedded=false});
  final bool embedded;
  @override Widget build(BuildContext context,WidgetRef ref){
    final name=fishName(ref);
    final sessions=(ref.watch(sessionsProvider).value ?? const <SessionSummary>[]).where((s)=>!s.blank&&!s.isSubagent).toList();
    final workspaceCount=ref.watch(workspacesProvider).workspaces.length;
    final teamCount=ref.watch(teamOsProvider).enabled.length;
    final sessionId=ref.watch(currentSessionProvider);
    void push(Widget page)=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
    void files(){
      if(sessionId==null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'先打开一个对话，再查看它的工作区文件。','Open a conversation to view its workspace files.'))));fishGoTab(context,ref,1);return;}
      push(WorkspaceFilesPage(sessionId:sessionId));
    }
    final body=FishBackdrop(child:SafeArea(bottom:false,child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.fromLTRB(16,10,16,22),sliver:SliverList.list(children:[
        ClipRRect(borderRadius:BorderRadius.circular(24),child:Stack(children:[
          const AspectRatio(aspectRatio:1.72,child:FishArt('profile',fit:BoxFit.cover,alignment:Alignment.topCenter)),
          const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0x00ffffff),Color(0x00ffffff),Color(0x88f7f4f6),Color(0xfff5f2f4)],stops:[0,.55,.85,1])))),
          Positioned(right:4,top:0,child:Opacity(opacity:.56,child:FishArt('branch',width:126,height:60))),
        ])),
        const SizedBox(height:10),
        Center(child:Text(name,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700,color:fishInk))),
        const SizedBox(height:5),
        const Center(child:Text(DafeiyuBrand.slogan,style:TextStyle(fontSize:11.5,color:fishMuted))),
        const SizedBox(height:14),
        FishGlass(padding:const EdgeInsets.symmetric(vertical:13),child:Row(children:[
          Expanded(child:_Stat(value:'${sessions.length}',label:_t(context,'对话数','Chats'))),
          const _StatDivider(),
          Expanded(child:_Stat(value:'$workspaceCount',label:_t(context,'项目数','Projects'))),
          const _StatDivider(),
          Expanded(child:_Stat(value:'$teamCount',label:_t(context,'团队成员','Members'))),
        ])),
        const SizedBox(height:12),
        FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[
          FishActionTile(icon:AppIcons.favorite,title:_t(context,'我的收藏','Favorites'),onTap:()=>push(const FishCollectionPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.files,title:_t(context,'我的文件','My files'),onTap:files),
          const FishDivider(),
          FishActionTile(icon:AppIcons.history,title:_t(context,'我的动态','Activity'),onTap:()=>push(const FishActivityPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.verified,title:_t(context,'成就徽章','Achievements'),onTap:()=>push(const FishAchievementsPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.share,title:_t(context,'分享应用','Share app'),onTap:()=>showShareProfileSheet(context)),
        ])),
      ])),
    ])));
    return embedded?Material(type:MaterialType.transparency,child:body):Scaffold(backgroundColor:Colors.transparent,resizeToAvoidBottomInset:false,bottomNavigationBar:const FishBottomBar(selected:3),body:body);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value,required this.label});
  final String value; final String label;
  @override Widget build(BuildContext context)=>Column(mainAxisSize:MainAxisSize.min,children:[Text(value,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w600,color:fishInk)),const SizedBox(height:3),Text(label,style:const TextStyle(fontSize:10.5,color:fishMuted))]);
}
class _StatDivider extends StatelessWidget {
  const _StatDivider();
  @override Widget build(BuildContext context)=>Container(width:.6,height:30,color:const Color(0xffdfe4ec));
}

class _SubHeader extends StatelessWidget {
  const _SubHeader({required this.title});
  final String title;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.fromLTRB(12,8,12,0),child:Row(children:[const FishBackIconButton(),const SizedBox(width:8),Expanded(child:Text(title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w600,color:fishInk)))]));
}

class FishCollectionPage extends ConsumerWidget {
  const FishCollectionPage({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final state=ref.watch(workspacesProvider);
    final prefs=ref.watch(workspacePrefsProvider);
    final sessions=ref.watch(sessionsProvider).value ?? const <SessionSummary>[];
    final workspaces=<Workspace>[];
    for(final id in prefs.pinned){final workspace=state.byId(id);if(workspace!=null)workspaces.add(workspace);}
    final pinnedSessions=[for(final id in state.pinnedSessionIds) ...sessions.where((s)=>s.sessionId==id)];
    return Scaffold(backgroundColor:Colors.transparent,body:FishBackdrop(child:SafeArea(child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.only(bottom:24),sliver:SliverList.list(children:[
        const _SubHeader(title:'我的收藏'),
        const SizedBox(height:10),
        if(workspaces.isEmpty&&pinnedSessions.isEmpty) const Padding(padding:EdgeInsets.symmetric(horizontal:16),child:FishGlass(child:FishCenteredHint(icon:AppIcons.favorite,title:'还没有收藏',body:'在对话或工作区中选择「置顶」，收藏会出现在这里。'))),
        if(workspaces.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(16,0,16,10),child:FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<workspaces.length;i++)...[if(i>0)const FishDivider(),FishActionTile(icon:AppIcons.folder,title:workspaceTitle(workspaces[i]),subtitle:workspaces[i].path,onTap:(){startConversationIn(ref,workspaces[i].workspaceId);fishGoTab(context,ref,1);})]]))),
        if(pinnedSessions.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(16,0,16,10),child:FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<pinnedSessions.length;i++)...[if(i>0)const FishDivider(),FishActionTile(icon:AppIcons.chat,title:pinnedSessions[i].projections.title?.trim().isNotEmpty==true?pinnedSessions[i].projections.title!:'新对话',trailing:fishTime(pinnedSessions[i].updatedAt),onTap:(){ref.read(currentSessionProvider.notifier).select(pinnedSessions[i].sessionId);fishGoTab(context,ref,1);})]]))),
      ])),
    ]))));
  }
}

class FishActivityPage extends ConsumerWidget {
  const FishActivityPage({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final rows=[for(final s in ref.watch(sessionsProvider).value ?? const <SessionSummary>[]) if(!s.blank&&!s.isSubagent) s]..sort((a,b)=>b.updatedAt.compareTo(a.updatedAt));
    return Scaffold(backgroundColor:Colors.transparent,body:FishBackdrop(child:SafeArea(child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.only(bottom:24),sliver:SliverList.list(children:[
        const _SubHeader(title:'我的动态'),
        const SizedBox(height:10),
        Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:FishGlass(child:rows.isEmpty?const FishCenteredHint(icon:AppIcons.history,title:'还没有动态',body:'你的对话记录会按时间出现在这里。'):Column(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<rows.length;i++)...[if(i>0)const FishDivider(),FishActionTile(icon:AppIcons.chat,title:rows[i].projections.title?.trim().isNotEmpty==true?rows[i].projections.title!:'新对话',subtitle:rows[i].running?'正在运行':'更新于 ${fishTime(rows[i].updatedAt)}',trailing:fishTime(rows[i].updatedAt),onTap:(){ref.read(currentSessionProvider.notifier).select(rows[i].sessionId);fishGoTab(context,ref,1);})]]))),
      ])),
    ]))));
  }
}

class FishAchievementsPage extends ConsumerWidget {
  const FishAchievementsPage({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final chats=ref.watch(sessionsProvider).value?.where((s)=>!s.blank&&!s.isSubagent).length ?? 0;
    final projects=ref.watch(workspacesProvider).workspaces.length;
    final members=ref.watch(teamOsProvider).enabled.length;
    final badges=<(String,String,bool)>[('第一句话','完成第一段真实对话',chats>0),('项目起步','添加第一个工作区',projects>0),('团队协作','拥有可用的团队成员',members>0),('持续探索','积累五段以上对话',chats>=5)];
    return Scaffold(backgroundColor:Colors.transparent,body:FishBackdrop(child:SafeArea(child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.only(bottom:24),sliver:SliverList.list(children:[
        const _SubHeader(title:'成就徽章'),
        const SizedBox(height:10),
        Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<badges.length;i++)...[if(i>0)const FishDivider(),FishActionTile(icon:badges[i].$3?AppIcons.verified:AppIcons.lock,title:badges[i].$1,subtitle:badges[i].$2,trailing:badges[i].$3?'已达成':'未达成')]]))),
      ])),
    ]))));
  }
}
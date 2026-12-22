import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/connection_state.dart';
import '../../state/sessions_state.dart';
import '../../state/workspaces_state.dart';
import '../common/fish_paper.dart';
import '../features/all_features_page.dart';
import '../features/skills_page.dart';
import '../files/files_page.dart';
import '../plugins/plugins_screen.dart';
import '../terminal/terminal_page.dart';
import '../theme/app_icons.dart';
import '../web/dsh_web_launcher.dart';
import '../workspace/workspace_actions.dart';
import '../workspace/workspaces_page.dart';
import 'fish_kit.dart';
import 'fish_mind_map.dart';
import 'fish_team.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

class FishWorkspace extends ConsumerStatefulWidget {
  const FishWorkspace({super.key,this.onChat});
  final VoidCallback? onChat;
  @override ConsumerState<FishWorkspace> createState()=>_FishWorkspaceState();
}
class _FishWorkspaceState extends ConsumerState<FishWorkspace> {
  final _search=TextEditingController();
  @override void initState(){super.initState();_search.addListener(_changed);}
  @override void dispose(){_search.removeListener(_changed);_search.dispose();super.dispose();}
  void _changed()=>setState((){});
  void _push(Widget page)=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
  void _chat(){widget.onChat?.call();}
  @override Widget build(BuildContext context){
    final state=ref.watch(workspacesProvider);
    final counts=ref.watch(workspaceCountsProvider);
    final local=ref.watch(activeConnectionProvider.select((c)=>c.value?.isLocal ?? true));
    final sessionId=ref.watch(currentSessionProvider);
    final query=_search.text.trim().toLowerCase();
    final projects=[for(final w in state.workspaces) if(query.isEmpty||workspaceTitle(w).toLowerCase().contains(query)||w.path.toLowerCase().contains(query)) w];
    final rows=[...projects]..sort((a,b)=>(b.updatedAt??b.createdAt??DateTime(0)).compareTo(a.updatedAt??a.createdAt??DateTime(0)));
    return Material(type:MaterialType.transparency,child:FishBackdrop(child:SafeArea(bottom:false,child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.fromLTRB(16,10,16,22),sliver:SliverList.list(children:[
        Row(children:[const Expanded(child:Text('工作区',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700,color:fishInk,letterSpacing:.2))),FishCircleButton(icon:AppIcons.newFolder,onTap:()=>addWorkspace(context),tooltip:_t(context,'添加工作区','Add workspace'))]),
        const SizedBox(height:12),
        TextField(controller:_search,textInputAction:TextInputAction.search,style:const TextStyle(fontSize:13.5,color:fishInk),decoration:InputDecoration(hintText:_t(context,'搜索文件、项目、技能…','Search files, projects, skills…'),hintStyle:const TextStyle(fontSize:13,color:fishMuted),prefixIcon:const Icon(AppIcons.search,size:19,color:fishMuted),prefixIconConstraints:const BoxConstraints(minWidth:40),isDense:true,contentPadding:const EdgeInsets.symmetric(vertical:13,horizontal:12),filled:true,fillColor:Colors.white.withValues(alpha:.66),border:OutlineInputBorder(borderRadius:BorderRadius.circular(23),borderSide:BorderSide(color:Colors.white.withValues(alpha:.9))),enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(23),borderSide:BorderSide(color:Colors.white.withValues(alpha:.9))),focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(23),borderSide:const BorderSide(color:Color(0xffb9c8de),width:1.2)),suffixIcon:_search.text.isEmpty?null:IconButton(tooltip:_t(context,'清除搜索','Clear search'),icon:const Icon(AppIcons.close,size:17,color:fishMuted),onPressed:_search.clear))),
        const SizedBox(height:12),
        const _WorkspaceBanner(),
        const SizedBox(height:17),
        FishSectionTitle(title:_t(context,'我的项目','My projects'),action:_t(context,'更多','More'),onAction:()=>_push(const WorkspacesPage())),
        const SizedBox(height:6),
        _projects(state,rows,query,counts,local),
        const SizedBox(height:17),
        FishSectionTitle(title:_t(context,'快捷工具','Quick tools'),action:_t(context,'更多','More'),onAction:()=>_push(const AllFeaturesPage())),
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:_QuickTool(icon:AppIcons.terminal,label:_t(context,'终端','Terminal'),color:const Color(0xff566f9d),onTap:()=>_push(TerminalPage(sessionId:sessionId ?? '')))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.files,label:_t(context,'文件管理','Files'),color:const Color(0xff62908b),onTap:()=>_push(WorkspaceFilesPage(sessionId:sessionId ?? '')))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.browser,label:_t(context,'浏览器','Browser'),color:const Color(0xff647eb4),onTap:()=>openDshWeb(context,ref))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.allFeatures,label:_t(context,'更多','More'),color:const Color(0xff78869d),onTap:()=>_push(const AllFeaturesPage()))),
        ]),
        const SizedBox(height:7),
        Row(children:[
          Expanded(child:_QuickTool(icon:AppIcons.team,label:_t(context,'Agent 团队','Agent team'),color:const Color(0xff7a6aa8),onTap:()=>_push(const FishTeamPage()))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.trajectory,label:_t(context,'思维图谱','Mind map'),color:const Color(0xff4f7f97),onTap:()=>_push(FishMindMapPage(sessionId:sessionId)))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.skill,label:_t(context,'技能中心','Skills'),color:const Color(0xff9a7a5f),onTap:()=>_push(SkillsPage(sessionId:sessionId ?? '')))),
          const SizedBox(width:7),
          Expanded(child:_QuickTool(icon:AppIcons.plugin,label:_t(context,'插件中心','Plugins'),color:const Color(0xff5f8a76),onTap:()=>_push(const PluginsScreen()))),
        ]),
      ])),
    ]))));
  }
  Widget _projects(WorkspacesState state,List<Workspace> rows,String query,Map<String,int> counts,bool local){
    if(state.status==WorkspacesStatus.loading&&state.workspaces.isEmpty) return const FishGlass(padding:EdgeInsets.symmetric(vertical:24),child:Center(child:SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2))));
    if(state.status==WorkspacesStatus.offline&&state.workspaces.isEmpty) return const FishGlass(child:FishCenteredHint(icon:AppIcons.offline,title:'未连接主机',body:'连接本机或远程主机后，这里会显示真实工作区。'));
    if(state.status==WorkspacesStatus.failed&&state.workspaces.isEmpty) return FishGlass(child:FishCenteredHint(icon:AppIcons.error,title:_t(context,'工作区读取失败','Could not load workspaces'),actionLabel:_t(context,'重试','Retry'),onAction:()=>ref.invalidate(workspacesProvider)));
    if(state.workspaces.isEmpty) return FishGlass(child:FishCenteredHint(icon:AppIcons.folder,title:_t(context,'还没有项目','No projects yet'),body:_t(context,'添加一个工作区，让对话围绕同一个目录展开。','Add a workspace to keep conversations in one folder.'),actionLabel:_t(context,'添加工作区','Add workspace'),onAction:()=>addWorkspace(context)));
    if(rows.isEmpty) return FishGlass(child:FishCenteredHint(icon:AppIcons.noResults,title:_t(context,'没有匹配的工作区','No matching workspaces')));
    return FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(var i=0;i<rows.length;i++)...[
        if(i>0) const FishDivider(),
        _ProjectRow(workspace:rows[i],count:counts[rows[i].workspaceId]??0,local:local,onTap:()=>showWorkspaceActions(context,rows[i],onNewConversation:(){startConversationIn(ref,rows[i].workspaceId);_chat();})),
      ],
    ]));
  }
}

class _WorkspaceBanner extends StatelessWidget {
  const _WorkspaceBanner();
  @override Widget build(BuildContext context)=>FishGlass(radius:22,child:SizedBox(height:124,child:ClipRRect(borderRadius:BorderRadius.circular(21),child:Stack(fit:StackFit.expand,children:[
    const Positioned(right:-8,bottom:-2,top:-2,width:168,child:FishArt('girl',fit:BoxFit.cover,alignment:Alignment.topRight)),
    const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,colors:[Color(0xeeffffff),Color(0xb3ffffff),Color(0x00ffffff)],stops:[0,.58,1]))),
    const Positioned(left:16,top:27,right:140,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('AI 赋能未来',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600,color:fishInk)),SizedBox(height:6),Text('与你一起，探索无限可能',style:TextStyle(fontSize:11.5,color:fishMuted))])),
  ]))));
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({required this.workspace,required this.count,required this.local,required this.onTap});
  final Workspace workspace; final int count; final bool local; final VoidCallback onTap;
  @override Widget build(BuildContext context){
    final created=workspace.createdAt??workspace.updatedAt;
    final meta='${created!=null?'创建于 ${fishDate(created)} · ':''}$count 个对话';
    return InkWell(onTap:onTap,child:Padding(padding:const EdgeInsets.fromLTRB(12,10,8,10),child:Row(children:[
      Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xffdfe9f5),borderRadius:BorderRadius.circular(11)),child:const Icon(AppIcons.folder,size:21,color:Color(0xff5e7ca6))),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle(workspace),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13.5,fontWeight:FontWeight.w500,color:fishInk)),const SizedBox(height:3),Text(meta,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,color:fishMuted))])),
      IconButton(onPressed:onTap,tooltip:_t(context,'工作区操作','Workspace actions'),visualDensity:VisualDensity.compact,icon:const Icon(AppIcons.more,size:19,color:fishMuted)),
    ])));
  }
}

class _QuickTool extends StatelessWidget {
  const _QuickTool({required this.icon,required this.label,required this.color,required this.onTap});
  final IconData icon; final String label; final Color color; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>FishGlass(radius:16,onTap:onTap,child:ConstrainedBox(constraints:const BoxConstraints(minHeight:78),child:Padding(padding:const EdgeInsets.symmetric(vertical:10,horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:34,height:34,decoration:BoxDecoration(color:color.withValues(alpha:.14),shape:BoxShape.circle),child:Icon(icon,size:17,color:color)),const SizedBox(height:6),Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,color:fishInk))]))));
}
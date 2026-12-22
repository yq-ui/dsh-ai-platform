import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/account_state.dart';
import '../../state/sessions_state.dart';
import '../account/account_page.dart';
import '../common/fish_paper.dart';
import 'fish_kit.dart';
import 'fish_mind_map.dart';
import 'fish_profile.dart';
import 'fish_team.dart';
import '../plugins/plugins_screen.dart';
import '../settings/about_page.dart';
import '../theme/app_icons.dart';
import '../workspace/workspaces_page.dart';
import '../shell/drawer/drawer_destination.dart';
import '../shell/sessions_drawer.dart' show SessionsDrawer;

class FishDrawerGroupController extends Notifier<bool> {
  @override bool build() => false;
  void toggle() => state = !state;
}
final fishDrawerGroupProvider = NotifierProvider<FishDrawerGroupController,bool>(FishDrawerGroupController.new);

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

/// The functional group that sits above the real conversation list in the
/// drawer: identity, six workspaces areas and the three settings keys.
class FishDrawerGroup extends ConsumerWidget {
  const FishDrawerGroup({super.key,required this.onClose,required this.onOpen});
  final VoidCallback onClose;
  final ValueChanged<DrawerDestination> onOpen;
  static const _edge=SessionsDrawer.contentEdge;
  void _push(BuildContext context,Widget page){onClose();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));}
  Future<void> _signOut(BuildContext context,WidgetRef ref) async {
    final state=ref.read(accountProvider);
    if(!state.signedIn){_push(context,const AccountPage());return;}
    final running=await ref.read(accountProvider.notifier).hasRunningAccountTasks();
    if(!context.mounted)return;
    final ok=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(title:Text(_t(context,'退出登录','Sign out')),content:Text(running==true?_t(context,'仍有账号任务在运行，退出登录可能影响它们。确定继续吗？','Account tasks are still running. Sign out anyway?'):_t(context,'退出当前账号？本机对话与工作区不会被删除。','Sign out of the current account? Local conversations and workspaces stay.')),actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:Text(_t(context,'取消','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:Text(_t(context,'退出登录','Sign out')))]));
    if(ok!=true||!context.mounted)return;
    onClose();
    try{await ref.read(accountProvider.notifier).signOut();}catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'退出登录失败','Could not sign out'))));}
  }
  @override Widget build(BuildContext context,WidgetRef ref){
    final sessionId=ref.watch(currentSessionProvider);
    final expanded=ref.watch(fishDrawerGroupProvider);
    final name=fishName(ref);
    final subtitle=fishSubtitle(ref);
    final tiles=<(IconData,String,VoidCallback)>[
      (AppIcons.workspace,_t(context,'我的工作区','Workspaces'),(){
        ref.read(fishTabProvider.notifier).go(2);
        onClose();
      }),
      (AppIcons.folder,_t(context,'我的项目','Projects'),()=>_push(context,const WorkspacesPage())),
      (AppIcons.favorite,_t(context,'我的收藏','Favorites'),()=>_push(context,const FishCollectionPage())),
      (AppIcons.plugin,_t(context,'插件中心','Plugins'),()=>_push(context,const PluginsScreen())),
      (AppIcons.team,_t(context,'Agent 团队','Agent teams'),()=>_push(context,const FishTeamPage())),
      (AppIcons.trajectory,_t(context,'思维图谱','Mind map'),()=>_push(context,FishMindMapPage(sessionId:sessionId))),
    ];
    final head=InkWell(
      onTap:()=>ref.read(fishDrawerGroupProvider.notifier).toggle(),
      child:Padding(padding:const EdgeInsets.fromLTRB(_edge+4,4,_edge+4,4),child:Row(children:[
        const FishAvatar(size:34),
        const SizedBox(width:9),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700,color:fishInk)),
          Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,color:fishMuted)),
        ])),
        Text(expanded?'收起':'功能',style:const TextStyle(fontSize:11,color:fishMuted)),
        Icon(expanded?AppIcons.collapse:AppIcons.expand,size:16,color:fishMuted),
      ])),
    );
    if(!expanded) return head;
    return Padding(
      padding:const EdgeInsets.fromLTRB(_edge+4,2,_edge+4,6),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        head,
        const SizedBox(height:6),
        FishGlass(radius:18,padding:const EdgeInsets.symmetric(horizontal:4,vertical:6),child:Column(mainAxisSize:MainAxisSize.min,children:[
          for(var row=0;row<2;row++) Padding(
            padding:const EdgeInsets.symmetric(vertical:1),
            child:Row(children:[
              for(var col=0;col<3;col++) Expanded(child:_Tile(icon:tiles[row*3+col].$1,label:tiles[row*3+col].$2,onTap:tiles[row*3+col].$3)),
            ]),
          ),
        ])),
        const SizedBox(height:6),
        FishGlass(radius:16,padding:const EdgeInsets.symmetric(vertical:2),child:Column(mainAxisSize:MainAxisSize.min,children:[
          _Row(icon:AppIcons.settings,label:_t(context,'设置中心','Settings'),onTap:()=>onOpen(DrawerDestination.settings)),
          const FishDivider(),
          _Row(icon:AppIcons.info,label:_t(context,'关于应用','About'),onTap:()=>_push(context,const AboutPage())),
          const FishDivider(),
          _Row(icon:AppIcons.logout,label:_t(context,'退出登录','Sign out'),onTap:()=>unawaited(_signOut(context,ref))),
        ])),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon,required this.label,required this.onTap});
  final IconData icon; final String label; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Semantics(button:true,label:label,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(12),child:Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:20,color:fishNavy),const SizedBox(height:4),Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,color:fishInk))]))));
}
class _Row extends StatelessWidget {
  const _Row({required this.icon,required this.label,required this.onTap});
  final IconData icon; final String label; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>InkWell(onTap:onTap,child:SizedBox(height:40,child:Row(children:[const SizedBox(width:12),Icon(icon,size:18,color:fishInk),const SizedBox(width:10),Expanded(child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,color:fishInk))),const Icon(AppIcons.disclosure,size:14,color:fishMuted),const SizedBox(width:10)])));
}
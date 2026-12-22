import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/account_state.dart';
import '../../state/sessions_state.dart';
import '../account/account_page.dart';
import '../common/fish_paper.dart';
import '../plugins/plugins_screen.dart';
import '../settings/about_page.dart';
import '../theme/app_icons.dart';
import '../workspace/workspaces_page.dart';
import 'fish_kit.dart';
import 'fish_mind_map.dart';
import 'fish_profile.dart';
import 'fish_settings.dart';
import 'fish_team.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

/// Functional paper-and-ink drawer. Every row opens the real page behind it.
class FishDrawer extends ConsumerWidget {
  const FishDrawer({super.key,required this.onClose});
  final VoidCallback onClose;
  void _go(BuildContext context,Widget page){onClose();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));}
  void _tab(BuildContext context,WidgetRef ref,int index){onClose();fishGoTab(context,ref,index);}
  Future<void> _signOut(BuildContext context,WidgetRef ref) async {
    final state=ref.read(accountProvider);
    if(!state.signedIn){_go(context,const AccountPage());return;}
    final running=await ref.read(accountProvider.notifier).hasRunningAccountTasks();
    if(!context.mounted)return;
    final ok=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(title:Text(_t(context,'退出登录','Sign out')),content:Text(running==true?_t(context,'仍有账号任务在运行，退出登录可能影响它们。确定继续吗？','Account tasks are still running. Sign out anyway?'):_t(context,'退出当前账号？本机对话与工作区不会被删除。','Sign out of the current account? Local conversations and workspaces stay.')),actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:Text(_t(context,'取消','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:Text(_t(context,'退出登录','Sign out')))]));
    if(ok!=true||!context.mounted)return;
    onClose();
    try{await ref.read(accountProvider.notifier).signOut();}catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'退出登录失败','Could not sign out'))));}
  }
  @override Widget build(BuildContext context,WidgetRef ref){
    final sessionId=ref.watch(currentSessionProvider);
    final name=fishName(ref);
    final subtitle=fishSubtitle(ref);
    final rows1=<Widget>[
      _DrawerRow(icon:AppIcons.workspace,label:_t(context,'我的工作区','Workspaces'),onTap:()=>_tab(context,ref,2)),
      _DrawerRow(icon:AppIcons.folder,label:_t(context,'我的项目','Projects'),onTap:()=>_go(context,const WorkspacesPage())),
      _DrawerRow(icon:AppIcons.favorite,label:_t(context,'我的收藏','Favorites'),onTap:()=>_go(context,const FishCollectionPage())),
      _DrawerRow(icon:AppIcons.plugin,label:_t(context,'插件中心','Plugins'),onTap:()=>_go(context,const PluginsScreen())),
      _DrawerRow(icon:AppIcons.team,label:_t(context,'Agent 团队','Agent teams'),onTap:()=>_go(context,const FishTeamPage())),
      _DrawerRow(icon:AppIcons.trajectory,label:_t(context,'思维图谱','Mind map'),onTap:()=>_go(context,FishMindMapPage(sessionId:sessionId))),
    ];
    final rows2=<Widget>[
      _DrawerRow(icon:AppIcons.settings,label:_t(context,'设置中心','Settings'),onTap:()=>_go(context,const FishSettingsPage())),
      _DrawerRow(icon:AppIcons.info,label:_t(context,'关于应用','About'),onTap:()=>_go(context,const AboutPage())),
      _DrawerRow(icon:AppIcons.logout,label:_t(context,'退出登录','Sign out'),onTap:()=>unawaited(_signOut(context,ref))),
    ];
    return Material(color:Colors.transparent,child:Container(decoration:const BoxDecoration(color:Color(0xfff5f3f6),borderRadius:BorderRadius.only(topRight:Radius.circular(26),bottomRight:Radius.circular(26))),clipBehavior:Clip.antiAlias,child:Stack(children:[
      Positioned(right:-12,top:-8,child:Opacity(opacity:.8,child:FishArt('branch',width:158,height:80))),
      Positioned(left:0,right:0,bottom:-8,child:Opacity(opacity:.32,child:Align(alignment:Alignment.bottomLeft,child:FishArt('branch',width:160,height:92)))),
      SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,18,12,24),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[const FishAvatar(size:64),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w700,color:fishInk)),const SizedBox(height:4),Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11.5,color:fishMuted))]))]),
        const SizedBox(height:24),
        FishGlass(radius:20,padding:const EdgeInsets.symmetric(vertical:5),child:Column(mainAxisSize:MainAxisSize.min,children:rows1)),
        const SizedBox(height:16),
        FishGlass(radius:20,padding:const EdgeInsets.symmetric(vertical:5),child:Column(mainAxisSize:MainAxisSize.min,children:rows2)),
        const SizedBox(height:90),
      ]))),
    ])));
  }
}

class _DrawerRow extends StatelessWidget {
  const _DrawerRow({required this.icon,required this.label,required this.onTap});
  final IconData icon; final String label; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>InkWell(onTap:onTap,child:SizedBox(height:48,child:Row(children:[const SizedBox(width:13),Icon(icon,size:20,color:fishInk),const SizedBox(width:12),Expanded(child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w500,color:fishInk))),const Icon(AppIcons.disclosure,size:15,color:fishMuted),const SizedBox(width:10)])));
}
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/account_state.dart';
import '../../state/app_info.dart';
import '../../state/appearance_state.dart';
import '../account/account_page.dart';
import '../common/fish_paper.dart';
import '../settings/about_page.dart';
import '../settings/appearance/appearance_page.dart';
import '../settings/notification_settings.dart';
import '../settings/privacy_page.dart';
import '../settings/search/settings_search_page.dart';
import '../settings/settings_screen.dart';
import '../theme/app_icons.dart';
import '../update/update_sheet.dart' show checkForUpdates;
import 'fish_kit.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

class FishSettingsPage extends ConsumerStatefulWidget {
  const FishSettingsPage({super.key});
  @override ConsumerState<FishSettingsPage> createState()=>_FishSettingsPageState();
}
class _FishSettingsPageState extends ConsumerState<FishSettingsPage> {
  int? _cacheBytes;
  @override void initState(){super.initState();_loadCache();}
  Future<void> _loadCache() async { final bytes=await fishTempBytes(); if(mounted)setState(()=>_cacheBytes=bytes); }
  void _push(Widget page)=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>page));
  Future<void> _clearCache() async {
    final ok=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(title:Text(_t(context,'清除缓存','Clear cache')),content:Text(_t(context,'清理图片内存缓存和应用临时目录，不会删除对话、工作区或设置。','Clear image memory cache and temporary app files. Conversations, workspaces and settings are kept.')),actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:Text(_t(context,'取消','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:Text(_t(context,'清除','Clear')))]));
    if(ok!=true||!mounted)return;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await fishClearTemp();
    await _loadCache();
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'缓存已清理','Cache cleared'))));
  }
  Future<void> _signOut() async {
    final state=ref.read(accountProvider);
    if(!state.signedIn){_push(const AccountPage());return;}
    final running=await ref.read(accountProvider.notifier).hasRunningAccountTasks();
    if(!mounted)return;
    final ok=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(title:Text(_t(context,'退出登录','Sign out')),content:Text(running==true?_t(context,'仍有账号任务在运行，退出登录可能影响它们。确定继续吗？','Account tasks are still running. Sign out anyway?'):_t(context,'退出当前账号？本机对话与工作区不会被删除。','Sign out of the current account? Local conversations and workspaces stay.')),actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:Text(_t(context,'取消','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:Text(_t(context,'退出登录','Sign out')))]));
    if(ok!=true||!mounted)return;
    try { await ref.read(accountProvider.notifier).signOut(); } catch(_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'退出登录失败','Could not sign out')))); }
  }
  @override Widget build(BuildContext context){
    final name=fishName(ref);
    final subtitle=fishSubtitle(ref);
    final pack=ref.watch(activeThemePackProvider);
    final themeLabel=pack?.id=='dafeiyu'?_t(context,'水墨风格','Ink wash'):(pack?.name ?? _t(context,'默认','Default'));
    final version=AppInfo.version.split('+').first;
    return Scaffold(backgroundColor:Colors.transparent,resizeToAvoidBottomInset:false,bottomNavigationBar:const FishBottomBar(selected:3),body:FishBackdrop(child:SafeArea(bottom:false,child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.fromLTRB(16,10,16,22),sliver:SliverList.list(children:[
        const Text('设置',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700,color:fishInk)),
        const SizedBox(height:12),
        FishGlass(onTap:()=>_push(const AccountPage()),padding:const EdgeInsets.fromLTRB(12,11,10,11),child:Row(children:[const FishAvatar(size:52),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:15.5,fontWeight:FontWeight.w600,color:fishInk)),const SizedBox(height:3),Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:fishMuted))])),const Icon(AppIcons.disclosure,size:17,color:fishMuted)])),
        const SizedBox(height:12),
        FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[
          FishActionTile(icon:AppIcons.configure,title:_t(context,'通用设置','General'),onTap:()=>_push(const SettingsScreen())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.theme,title:_t(context,'外观主题','Appearance'),trailing:themeLabel,onTap:()=>_push(const AppearancePage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.notifications,title:_t(context,'消息通知','Notifications'),onTap:()=>_push(const NotificationSettingsPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.privacy,title:_t(context,'隐私与安全','Privacy & security'),onTap:()=>_push(const PrivacyPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.configure,title:_t(context,'高级设置','Advanced'),onTap:()=>_push(const SettingsSearchPage())),
        ])),
        const SizedBox(height:12),
        FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[
          FishActionTile(icon:AppIcons.info,title:_t(context,'关于应用','About'),trailing:'v$version',onTap:()=>_push(const AboutPage())),
          const FishDivider(),
          FishActionTile(icon:AppIcons.checkUpdate,title:_t(context,'检查更新','Check for updates'),onTap:()=>unawaited(checkForUpdates(context,ref))),
          const FishDivider(),
          FishActionTile(icon:AppIcons.clearAll,title:_t(context,'清除缓存','Clear cache'),trailing:_cacheBytes==null?'—':fishBytes(_cacheBytes!),onTap:_clearCache),
        ])),
        const SizedBox(height:16),
        FishGlass(radius:27,onTap:_signOut,child:const SizedBox(height:52,child:Center(child:Text('退出登录',style:TextStyle(fontSize:15,fontWeight:FontWeight.w600,color:fishInk))))),
        const SizedBox(height:8),
        Center(child:Text(_t(context,'所有设置只影响当前设备。','These settings apply to this device.'),style:const TextStyle(fontSize:11,color:fishMuted))),
      ])),
    ]))));
  }
}
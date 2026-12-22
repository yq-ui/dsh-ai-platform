import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../team_os/team_models.dart';
import '../../team_os/team_os_controller.dart';
import '../common/fish_paper.dart';
import '../team_os/team_space_page.dart';
import '../theme/app_icons.dart';
import 'fish_kit.dart';

String _t(BuildContext context,String zh,String en)=>(Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh')=='zh'?zh:en;

class FishTeamPage extends ConsumerStatefulWidget {
  const FishTeamPage({super.key});
  @override ConsumerState<FishTeamPage> createState()=>_FishTeamPageState();
}
class _FishTeamPageState extends ConsumerState<FishTeamPage> {
  int _tab=0;
  void _openTeam()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const TeamSpacePage()));
  Future<void> _addMember() async {
    final controller=TextEditingController();
    final name=await showDialog<String>(context:context,builder:(dialog)=>AlertDialog(title:Text(_t(context,'添加团队成员','Add team member')),content:TextField(controller:controller,autofocus:true,decoration:InputDecoration(hintText:_t(context,'成员名称，例如 代码审查','Member name')),onSubmitted:(v)=>Navigator.pop(dialog,v)),actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:Text(_t(context,'取消','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(dialog,controller.text),child:Text(_t(context,'添加','Add')))]));
    if(!mounted||name==null||name.trim().isEmpty)return;
    final ok=ref.read(teamOsProvider.notifier).addMember(name:name.trim());
    if(!mounted)return;
    if(!ok)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t(context,'已有同名成员','A member with that name already exists'))));
  }
  @override Widget build(BuildContext context){
    final state=ref.watch(teamOsProvider);
    final all=state.enabled;
    final List<TeamMemberSpec> rows;
    switch(_tab){
      case 0:
        final leads=[for(final m in all) if(m.role!=TeamRole.member) m];
        rows=leads.isEmpty?all:leads;
      case 1:
        rows=all;
      default:
        rows=[...all]..sort((a,b)=>(state.memberTokens[b.id]??0).compareTo(state.memberTokens[a.id]??0));
    }
    return Scaffold(backgroundColor:Colors.transparent,resizeToAvoidBottomInset:false,bottomNavigationBar:const FishBottomBar(selected:2),body:FishBackdrop(child:SafeArea(bottom:false,child:CustomScrollView(slivers:[
      SliverPadding(padding:const EdgeInsets.fromLTRB(16,10,16,22),sliver:SliverList.list(children:[
        Row(children:[const Expanded(child:Text('Agent 团队',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700,color:fishInk))),FishCircleButton(icon:AppIcons.add,onTap:_addMember,tooltip:_t(context,'添加成员','Add member'))]),
        const SizedBox(height:12),
        _TeamBanner(onTap:_openTeam),
        const SizedBox(height:14),
        Row(children:[
          for(final label in [_t(context,'推荐','Recommended'),_t(context,'我的','Mine'),_t(context,'热门','Popular')]) InkWell(onTap:()=>setState(()=>_tab=[_t(context,'推荐','Recommended'),_t(context,'我的','Mine'),_t(context,'热门','Popular')].indexOf(label)),child:Container(width:62,padding:const EdgeInsets.symmetric(vertical:9),alignment:Alignment.center,decoration:BoxDecoration(border:Border(bottom:BorderSide(color:_tab==[_t(context,'推荐','Recommended'),_t(context,'我的','Mine'),_t(context,'热门','Popular')].indexOf(label)?fishNavy:Colors.transparent,width:2))),child:Text(label,style:TextStyle(fontSize:13,fontWeight:_tab==[_t(context,'推荐','Recommended'),_t(context,'我的','Mine'),_t(context,'热门','Popular')].indexOf(label)?FontWeight.w600:FontWeight.w400,color:_tab==[_t(context,'推荐','Recommended'),_t(context,'我的','Mine'),_t(context,'热门','Popular')].indexOf(label)?fishNavy:fishMuted)))),
        ]),
        const SizedBox(height:8),
        if(rows.isEmpty) FishGlass(child:FishCenteredHint(icon:AppIcons.team,title:_t(context,'还没有团队成员','No team members yet'),actionLabel:_t(context,'添加成员','Add member'),onAction:_addMember))
        else FishGlass(child:Column(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<rows.length;i++)...[if(i>0)const FishDivider(),_MemberRow(member:rows[i],index:i,onTap:_openTeam)]])) ,
      ])),
    ]))));
  }
}

class _TeamBanner extends StatelessWidget {
  const _TeamBanner({required this.onTap});
  final VoidCallback onTap;
  @override Widget build(BuildContext context)=>FishGlass(radius:22,child:SizedBox(height:156,child:ClipRRect(borderRadius:BorderRadius.circular(21),child:Stack(fit:StackFit.expand,children:[
    const Positioned(right:-4,bottom:0,top:0,width:150,child:FishArt('team',fit:BoxFit.cover,alignment:Alignment.topRight)),
    const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,colors:[Color(0xe6ffffff),Color(0xccffffff),Color(0x00ffffff)],stops:[0,.55,1]))),
    Positioned(left:16,top:22,right:140,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_t(context,'创建你的 Agent 团队','Create your Agent team'),style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600,color:fishInk)),const SizedBox(height:6),Text(_t(context,'让多个 AI 协同工作','Let multiple AIs work together'),style:const TextStyle(fontSize:11.5,color:fishMuted)),const SizedBox(height:17),FilledButton(style:FilledButton.styleFrom(backgroundColor:fishNavy,foregroundColor:Colors.white,visualDensity:VisualDensity.compact,shape:const StadiumBorder(),padding:const EdgeInsets.symmetric(horizontal:14,vertical:9)),onPressed:onTap,child:Text(_t(context,'立即创建 →','Create now →'),style:const TextStyle(fontSize:11.5)))])),
  ]))));
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member,required this.index,required this.onTap});
  final TeamMemberSpec member; final int index; final VoidCallback onTap;
  @override Widget build(BuildContext context)=>InkWell(onTap:onTap,child:Padding(padding:const EdgeInsets.fromLTRB(12,11,10,11),child:Row(children:[
    FriendAvatar(index:index,size:44),
    const SizedBox(width:10),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(member.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13.5,fontWeight:FontWeight.w600,color:fishInk)),const SizedBox(height:3),Text(member.description.isEmpty?'${member.title} · ${member.department}':member.description,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:fishMuted))])),
    const SizedBox(width:8),
    Column(mainAxisSize:MainAxisSize.min,children:[Row(mainAxisSize:MainAxisSize.min,children:[Container(width:6,height:6,decoration:const BoxDecoration(shape:BoxShape.circle,color:Color(0xff4f9b77))),const SizedBox(width:4),Text(member.enabled?_t(context,'在线','Online'):_t(context,'离线','Offline'),style:const TextStyle(fontSize:10,color:fishMuted))]),const SizedBox(height:7),Icon(AppIcons.chat,size:18,color:fishMuted)],),
  ])));
}
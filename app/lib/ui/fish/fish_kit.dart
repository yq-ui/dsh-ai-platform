import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../state/account_state.dart';
import '../../state/sessions_state.dart';
import '../common/dafeiyu_brand.dart';
import '../common/fish_paper.dart';
import '../theme/app_icons.dart';

const fishInk = Color(0xff1e2938);
const fishMuted = Color(0xff718092);
const fishNavy = Color(0xff354969);
const fishPaper = Color(0xfff6f4f6);
const fishLine = Color(0xffe6e8ee);

/// Selected bottom destination. HomeShell listens to this so and all pushed
/// Fish pages can return to the same four real destinations.
class FishTabController extends Notifier<int> {
  @override int build() => 0;
  void go(int index) { if (state != index) state = index; }
}
final fishTabProvider = NotifierProvider<FishTabController, int>(FishTabController.new);

void fishGoTab(BuildContext context, WidgetRef ref, int index) {
  ref.read(fishTabProvider.notifier).go(index);
  Navigator.of(context).popUntil((route) => route.isFirst);
}

String fishName(WidgetRef ref) {
  final profile = ref.watch(accountProvider).profile;
  final name = profile?.name?.trim();
  return name != null && name.isNotEmpty ? name : DafeiyuBrand.name;
}

String fishSubtitle(WidgetRef ref) {
  final profile = ref.watch(accountProvider).profile;
  final id = profile?.id?.trim();
  if (id != null && id.isNotEmpty) return 'ID: $id';
  final contact = profile?.contact?.trim();
  return contact != null && contact.isNotEmpty ? contact : DafeiyuBrand.subtitle;
}

class FishAvatar extends StatelessWidget {
  const FishAvatar({super.key, this.size = 48});
  final double size;
  @override Widget build(BuildContext context) => Container(
    width:size, height:size,
    decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:Colors.white.withValues(alpha:.9),width:2),boxShadow:[BoxShadow(color:const Color(0xff6c7c96).withValues(alpha:.15),blurRadius:12,offset:const Offset(0,4))]),
    clipBehavior:Clip.antiAlias,
    child:const FishArt('portrait'),
  );
}

class FriendAvatar extends StatelessWidget {
  const FriendAvatar({super.key,this.index=0,this.size=46});
  final int index; final double size;
  @override Widget build(BuildContext context) => Container(
    width:size,height:size,
    decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:Colors.white.withValues(alpha:.9),width:1.5)),
    clipBehavior:Clip.antiAlias,
    child:FishArt('friend${(index % 4) + 1}'),
  );
}

class FishCircleButton extends StatelessWidget {
  const FishCircleButton({super.key,required this.icon,required this.onTap,this.tooltip,this.radius=22});
  final IconData icon; final VoidCallback onTap; final String? tooltip; final double radius;
  @override Widget build(BuildContext context) {
    final button = Material(color:Colors.white.withValues(alpha:.58),shape:CircleBorder(side:BorderSide(color:Colors.white.withValues(alpha:.9))),clipBehavior:Clip.antiAlias,child:InkWell(onTap:onTap,child:SizedBox.square(dimension:radius*2,child:Icon(icon,size:radius*.95,color:fishInk))));
    return tooltip==null?button:Tooltip(message:tooltip!,child:button);
  }
}

class FishBackIconButton extends StatelessWidget {
  const FishBackIconButton({super.key,this.onTap});
  final VoidCallback? onTap;
  @override Widget build(BuildContext context) => FishCircleButton(icon:AppIcons.back,onTap:onTap ?? () => Navigator.of(context).maybePop(),radius:20);
}

class FishBottomBar extends ConsumerWidget {
  const FishBottomBar({super.key,required this.selected});
  final int selected;
  static const _tabs = [('首页',AppIcons.home),('对话',AppIcons.chat),('工具',AppIcons.allFeatures),('我的',AppIcons.profile)];
  @override Widget build(BuildContext context,WidgetRef ref) => SafeArea(top:false,minimum:const EdgeInsets.fromLTRB(14,4,14,8),child:Container(
    height:62,
    decoration:BoxDecoration(color:Colors.white.withValues(alpha:.74),borderRadius:BorderRadius.circular(23),border:Border.all(color:Colors.white.withValues(alpha:.92)),boxShadow:[BoxShadow(color:const Color(0xff62728c).withValues(alpha:.11),blurRadius:18,offset:const Offset(0,5))]),
    child:Row(children:[for(var i=0;i<_tabs.length;i++) Expanded(child:KeyedSubtree(key:ValueKey('fish-tab-$i'),child:_FishTab(label:_tabs[i].$1,icon:_tabs[i].$2,selected:selected==i,onTap:(){if(selected!=i) fishGoTab(context,ref,i);})))]),
  ));
}
class _FishTab extends StatelessWidget {
  const _FishTab({required this.label,required this.icon,required this.selected,required this.onTap});
  final String label; final IconData icon; final bool selected; final VoidCallback onTap;
  @override Widget build(BuildContext context) => Semantics(button:true,selected:selected,label:label,child:InkResponse(onTap:onTap,radius:22,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(icon,size:22,color:selected?fishNavy:fishMuted),const SizedBox(height:3),Text(label,style:TextStyle(fontSize:11,height:1.1,fontWeight:selected?FontWeight.w600:FontWeight.w400,color:selected?fishNavy:fishMuted))])));
}

class FishSectionTitle extends StatelessWidget {
  const FishSectionTitle({super.key, required this.title, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fishInk, letterSpacing: .2))),
        if (action != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(action!, style: const TextStyle(fontSize: 12, color: fishMuted)),
                  const Icon(AppIcons.disclosure, size: 14, color: fishMuted),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class FishActionTile extends StatelessWidget {
  const FishActionTile({super.key,required this.icon,required this.title,this.subtitle,this.trailing,this.onTap,this.iconColor});
  final IconData icon; final String title; final String? subtitle; final String? trailing; final VoidCallback? onTap; final Color? iconColor;
  @override Widget build(BuildContext context) => InkWell(onTap:onTap,child:ConstrainedBox(constraints:const BoxConstraints(minHeight:50),child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),child:Row(children:[Icon(icon,size:20,color:iconColor ?? fishInk),const SizedBox(width:11),Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w500,color:fishInk)),if(subtitle!=null&&subtitle!.isNotEmpty)...[const SizedBox(height:2),Text(subtitle!,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:fishMuted))]])),if(trailing!=null)...[const SizedBox(width:8),Text(trailing!,style:const TextStyle(fontSize:12,color:fishMuted))],const SizedBox(width:4),const Icon(AppIcons.disclosure,size:16,color:fishMuted)]))));
}

class FishDivider extends StatelessWidget {
  const FishDivider({super.key});
  @override Widget build(BuildContext context) => const Divider(height:1,thickness:.6,indent:14,endIndent:14,color:Color(0xffe9ebf0));
}

class FishCenteredHint extends StatelessWidget {
  const FishCenteredHint({super.key,required this.icon,required this.title,this.body,this.actionLabel,this.onAction});
  final IconData icon; final String title; final String? body; final String? actionLabel; final VoidCallback? onAction;
  @override Widget build(BuildContext context) => Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:28),child:Column(children:[Icon(icon,size:30,color:fishMuted),const SizedBox(height:8),Text(title,textAlign:TextAlign.center,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w500,color:fishInk)),if(body!=null)...[const SizedBox(height:5),Text(body!,textAlign:TextAlign.center,style:const TextStyle(fontSize:12,height:1.5,color:fishMuted))],if(actionLabel!=null&&onAction!=null)...[const SizedBox(height:12),OutlinedButton(onPressed:onAction,child:Text(actionLabel!))]]));
}

/// Formats a conversation time as the reference does: HH:mm today, else MM-dd.
String fishTime(DateTime? time) {
  if(time==null) return '';
  final now=DateTime.now();
  final same=now.year==time.year&&now.month==time.month&&now.day==time.day;
  String two(int v)=>v.toString().padLeft(2,'0');
  return same?'${two(time.hour)}:${two(time.minute)}':'${two(time.month)}-${two(time.day)}';
}

String fishDate(DateTime? time) {
  if(time==null) return '—';
  return '${time.month}-${time.day}';
}

Future<int> fishTempBytes() async {
  try {
    final dir=await getTemporaryDirectory();
    var total=0;
    await for(final e in dir.list(recursive:false,followLinks:false)){if(e is File){try{total+=await e.length();}catch(_){}}}
    return total;
  } catch(_) { return 0; }
}

Future<void> fishClearTemp() async {
  try {
    final dir=await getTemporaryDirectory();
    await for(final e in dir.list(followLinks:false)){
      if(e is File){try{await e.delete();}catch(_){}}
    }
  } catch(_) {}
}

String fishBytes(int bytes) {
  if(bytes<1024) return '$bytes B';
  if(bytes<1024*1024) return '${(bytes/1024).toStringAsFixed(1)} KB';
  return '${(bytes/(1024*1024)).toStringAsFixed(1)} MB';
}

/// Recent, non-empty conversations from the active host, newest first.
List<dynamic> fishRecentSessions(WidgetRef ref) {
  final rows=ref.watch(sessionsProvider).value ?? const [];
  final list=[for(final s in rows) if(!s.blank && !s.isSubagent && (s.projections.agentPreset?.isNotEmpty ?? false || (s.projections.title?.trim().isNotEmpty ?? false))) s];
  list.sort((a,b)=>b.updatedAt.compareTo(a.updatedAt));
  return list;
}
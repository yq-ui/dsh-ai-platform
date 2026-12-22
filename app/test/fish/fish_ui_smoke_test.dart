import 'dart:io';
import 'dart:ui' as ui;

import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/common/fish_paper.dart';
import 'package:dsh_app/ui/fish/fish_drawer_rows.dart';
import 'package:dsh_app/ui/fish/fish_mind_map.dart';
import 'package:dsh_app/ui/fish/fish_profile.dart';
import 'package:dsh_app/ui/fish/fish_settings.dart';
import 'package:dsh_app/ui/fish/fish_team.dart';
import 'package:dsh_app/ui/fish/fish_workspace.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _Workspaces extends WorkspacesController {
  _Workspaces(this.initial);
  final WorkspacesState initial;
  @override WorkspacesState build() => initial;
}

Future<void> _settleImages(WidgetTester tester) async {
  final context = tester.element(find.byKey(const Key('fish-shot')));
  await tester.runAsync(() async {
    for (final name in ['splash','portrait','home_banner','profile_banner','branch','workspace_girl','team_girl','friend1','friend2','friend3','friend4']) {
      await precacheImage(AssetImage('assets/ink/crops/$name.png'), context);
    }
    await Future<void>.delayed(const Duration(milliseconds: 80));
  });
  await tester.pump();
}

Future<void> _shot(WidgetTester tester, String name) async {
  await _settleImages(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('fish-shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('/root/workspace/dfy-shots')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

List<Override> _overrides() => [
  localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
  localRuntimeLogsProvider.overrideWithBuild((ref, notifier) => sampleLogs),
  sessionsProvider.overrideWith(() => FakeSessions(sampleSessions())),
  currentSessionProvider.overrideWith(() => FakeCurrentSession('s2')),
  workspacesProvider.overrideWith(() => _Workspaces(WorkspacesState(
    status: WorkspacesStatus.ready,
    workspaces: [
      Workspace(workspaceId: 'w1', path: '/root/workspace', title: '平台源码', sessionIds: const ['s1','s2'], createdAt: DateTime.now().subtract(const Duration(days: 2))),
      Workspace(workspaceId: 'w2', path: '/sdcard/Download', title: '下载与资料', sessionIds: const ['s3'], createdAt: DateTime.now().subtract(const Duration(days: 5))),
    ],
  ))),
];

Widget _frame(Widget child) => RepaintBoundary(key: const Key('fish-shot'), child: child);

Future<void> _pump(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(goldenApp(home: _frame(home), brightness: Brightness.light, overrides: _overrides()));
  await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('fish home renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, HomeShell(chatBuilder: (_) => const SizedBox.shrink(), initialTab: 0));
    expect(find.text('最近对话'), findsOneWidget);
    await _shot(tester, 'home');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    debugPrint('HOME TEST DONE');
  });
  testWidgets('fish workspace renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishWorkspace());
    expect(find.text('工作区'), findsWidgets);
    await _shot(tester, 'workspace');
  });
  testWidgets('fish profile renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishProfile());
    expect(find.text('我的收藏'), findsOneWidget);
    await _shot(tester, 'profile');
  });
  testWidgets('fish drawer renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, Scaffold(body: SafeArea(child: Row(children:[SizedBox(width:330,child:FishDrawerGroup(onClose:() {}, onOpen:(_) {}))]))));
    expect(find.text('功能'), findsOneWidget);
    await tester.tap(find.text('功能'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('插件中心'), findsOneWidget);
    await _shot(tester, 'drawer');
  });
  testWidgets('fish team renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishTeamPage());
    expect(find.text('Agent 团队'), findsOneWidget);
    await _shot(tester, 'team');
  });
  testWidgets('fish settings renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishSettingsPage());
    expect(find.text('设置'), findsOneWidget);
    await _shot(tester, 'settings');
  });
  testWidgets('fish mind map renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishMindMapPage());
    expect(find.text('思维图谱'), findsOneWidget);
    await _shot(tester, 'mindmap');
  });
  testWidgets('fish shell tabs and drawer navigate', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, HomeShell(chatBuilder: (_) => const SizedBox.shrink(), initialTab: 0));
    expect(find.text('最近对话'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fish-tab-2')));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('工作区'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('fish-tab-3')));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('我的收藏'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fish-tab-0')));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('最近对话'), findsOneWidget);
    await tester.tap(find.byTooltip('功能菜单'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SessionsDrawer), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink()); await tester.pump();
  });

  testWidgets('fish splash renders', (tester) async {
    await tester.runAsync(loadGoldenFonts); usePhoneSurface(tester);
    await _pump(tester, const FishLaunch(motion: AlwaysStoppedAnimation<double>(1), reduced: true));
    await _shot(tester, 'splash');
  });
}
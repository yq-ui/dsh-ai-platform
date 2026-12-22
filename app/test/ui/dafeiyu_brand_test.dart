import 'package:dsh_app/ui/common/dafeiyu_brand.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  theme: buildLightTheme(accent: AppAccent.fromThemePack(ThemePack.dafeiyu), themePack: ThemePack.dafeiyu),
  home: Scaffold(body: Center(child: SizedBox(width: 320, child: child))),
);

void main() {
  testWidgets('Dafeiyu lockup shows the brand name and subtitle', (tester) async {
    await tester.pumpWidget(_app(const DafeiyuLockup()));
    await tester.pump();
    expect(find.text('大肥鱼'), findsOneWidget);
    expect(find.text('智能 Agent 平台'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dafeiyu profile card and banner fit 320dp', (tester) async {
    await tester.pumpWidget(
      _app(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [DafeiyuProfileCard(), SizedBox(height: 12), DafeiyuBanner()],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('AI 赋能未来'), findsOneWidget);
    expect(find.text('大肥鱼'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
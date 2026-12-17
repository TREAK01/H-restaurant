import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hejiali/design/categories.dart';
import 'package:hejiali/design/theme.dart';
import 'package:hejiali/main.dart';

void main() {
  testWidgets('分类支持键盘循环选择和减少动画', (tester) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    var label = '全部';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 90,
            child: StatefulBuilder(
              builder: (ctx, update) => Categories(
                const ['全部', '热门', '收藏'],
                label,
                (v) => update(() => label = v),
              ),
            ),
          ),
        ),
      ),
    );
    expect(motion(tester.element(find.byType(Categories)), 500), Duration.zero);
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.arrowDown);
    expect(label, '热门');
    await key(LogicalKeyboardKey.arrowDown);
    expect(label, '收藏');
    await key(LogicalKeyboardKey.arrowDown);
    expect(label, '全部');
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    expect(label, '热门');
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.space);
    expect(label, '收藏');
  });
  testWidgets('375 宽度切换深色和键盘后恢复导航与提交栏', (tester) async {
    tester.view.physicalSize = const Size(375, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      HejialiApp(clock: () => DateTime.utc(2026, 12, 17, 19)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('点餐'));
    await tester.pumpAndSettle();
    final submit = find.text('提交点餐');
    final pos = tester.getCenter(submit);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(submit)).brightness, Brightness.dark);
    await tester.tap(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.getCenter(submit), pos);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hejiali/main.dart';

void main() {
  testWidgets('调量不点餐，离开可取消、保留、丢弃，页面选择独立', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const HejialiApp());
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('预订明天早餐');
    await tester.tap(find.byTooltip('增加半份'));
    await tester.pumpAndSettle();
    expect(find.text('1.5 份'), findsOneWidget);
    expect(find.textContaining('我点的菜'), findsNothing);
    await tap('加入');
    await tap('厨房');
    await tap('取消');
    expect(find.text('我点的菜 · 1.5 份'), findsOneWidget);
    await tap('厨房');
    await tap('保留草稿');
    expect(find.textContaining('今天晚餐 ·'), findsOneWidget);
    await tap('今天午餐');
    await tap('采购');
    expect(find.textContaining('今天晚餐 ·'), findsOneWidget);
    await tap('点餐');
    expect(find.text('我点的菜 · 1.5 份'), findsOneWidget);
    await tap('今天晚餐');
    await tap('丢弃草稿');
    await tap('明天早餐');
    expect(find.textContaining('我点的菜'), findsNothing);
    await tap('厨房');
    expect(find.textContaining('今天午餐 ·'), findsOneWidget);
  });
  testWidgets('两人点餐、掌勺确认、阿远采购', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const HejialiApp());
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap('预订明天早餐');
    await tap('加入');
    await tester.enterText(find.byType(TextFormField), '米饭软一点');
    await tester.pumpAndSettle();
    await tap('提交点餐');
    await tap('我的');
    await tap('阿远');
    await tap('点餐');
    expect(find.textContaining('我点的菜'), findsNothing);
    await tester.tap(find.byTooltip('增加半份'));
    await tester.pumpAndSettle();
    await tap('加入');
    await tap('提交点餐');
    expect(find.text('2 票 · 共 2.5 份'), findsOneWidget);
    await tap('厨房');
    expect(find.text('确认菜单'), findsNothing);
    await tap('我的');
    await tap('小林');
    await tap('厨房');
    await tap('明天早餐');
    expect(find.text('米饭软一点'), findsOneWidget);
    await tap('确认菜单');
    await tap('我的');
    await tap('阿远');
    await tap('采购');
    await tap('明天早餐');
    expect(find.text('大米  187.5 g'), findsOneWidget);
    await tap('标为已买');
    expect(find.text('阿远 已买'), findsOneWidget);
    await tap('撤销已买');
    expect(find.text('标为已买'), findsOneWidget);
  });
  for (final width in [360, 390, 393, 402, 430]) {
    testWidgets('五页布局 ${width}px', (tester) async {
      tester.view.physicalSize = Size(width.toDouble(), 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (width == 360) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await tester.pumpWidget(const HejialiApp());
      await tester.pumpAndSettle();
      for (final label in ['点餐', '厨房', '采购', '我的', '大厅']) {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is NavigationDestination && w.label == label,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: find.byType(AppBar), matching: find.text(label)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preview_harness.dart';

DateTime evening() => DateTime.utc(2026, 12, 17, 19);
void main() {
  testWidgets('调量不点餐，离开可取消、保留、丢弃，页面选择独立', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('预订明天早餐');
    await tester.tap(find.byKey(const Key('inc-rice')));
    await tester.pumpAndSettle();
    expect(find.text('1.5 份'), findsOneWidget);
    expect(find.text('我点的菜 · 0'), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tap('厨房');
    await tap('取消');
    expect(find.text('我点的菜 · 1'), findsOneWidget);
    await tap('厨房');
    await tap('保留草稿');
    expect(find.textContaining('明天早餐 ·'), findsOneWidget);
    await tap('今天晚餐');
    await tap('采购');
    expect(find.textContaining('明天早餐 ·'), findsOneWidget);
    await tap('点餐');
    expect(find.text('我点的菜 · 1'), findsOneWidget);
    await tap('今天晚餐');
    await tap('丢弃草稿');
    await tap('明天早餐');
    expect(find.text('我点的菜 · 0'), findsOneWidget);
    await tap('厨房');
    expect(find.textContaining('今天晚餐 ·'), findsOneWidget);
  });
  testWidgets('两人点餐、掌勺确认、阿远采购', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap('预订明天早餐');
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tap('我点的菜 · 1');
    await tester.enterText(find.byType(TextFormField), '米饭软一点');
    await tester.pumpAndSettle();
    await tap('完成');
    await tap('提交点餐');
    await tap('我的');
    await tap('阿远');
    await tap('点餐');
    expect(find.text('我点的菜 · 0'), findsOneWidget);
    await tester.tap(find.byKey(const Key('inc-rice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tap('提交点餐');
    await tap('我点的菜 · 1');
    expect(find.text('2 票 · 共 2.5 份'), findsOneWidget);
    await tap('完成');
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
  testWidgets('分类、搜索、推荐和随心菜', (tester) async {
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('点餐');
    await tap('家常菜');
    expect(find.text('白米饭'), findsNothing);
    await tester.enterText(find.byType(TextField), '鸡蛋');
    await tester.pumpAndSettle();
    expect(find.text('番茄炒蛋'), findsOneWidget);
    expect(find.text('香菇青菜'), findsNothing);
    await tester.tap(find.byKey(const Key('add-tomato')));
    await tester.pumpAndSettle();
    await tap('厨师推荐');
    expect(find.text('推荐 · 0 票'), findsOneWidget);
    await tap('随心菜');
    await tester.enterText(find.byType(TextFormField), '今天烤年糕');
    await tap('保存');
    expect(find.textContaining('今天烤年糕'), findsOneWidget);
  });
  testWidgets('新建菜谱、添加食材、检查详情与长按编辑', (tester) async {
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('点餐');
    await tester.tap(find.byTooltip('新建菜谱'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '青豆饭');
    await tap('添加食材 · 每人份');
    await tester.enterText(find.byType(TextFormField).at(1), '青豆');
    await tester.enterText(find.byType(TextFormField).at(2), '30.5');
    await tap('保存');
    await tester.enterText(find.byType(TextField), '青豆');
    await tester.pumpAndSettle();
    await tap('青豆饭');
    expect(find.text('青豆  30.5 g'), findsOneWidget);
    await tap('关闭');
    await tester.longPress(find.text('青豆饭'));
    await tester.pumpAndSettle();
    expect(find.text('编辑菜谱'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '青豆焖饭');
    await tap('保存');
    expect(find.text('青豆焖饭'), findsOneWidget);
  });
  testWidgets('登记二次确认、取消与移除点菜', (tester) async {
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('点餐');
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tap('提交点餐');
    await tap('大厅');
    await tap('待确定');
    expect(find.text('确认移除'), findsOneWidget);
    await tap('取消');
    expect(find.textContaining('白米饭'), findsOneWidget);
    await tap('不在家吃');
    await tap('确认移除');
    expect(find.textContaining('白米饭'), findsNothing);
    expect(find.textContaining('1 人在家吃'), findsOneWidget);
  });
  testWidgets('取消草稿切换不会创建空活动', (tester) async {
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('点餐');
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('日期与预约'));
    await tester.pumpAndSettle();
    await tap('特别活动');
    await tester.enterText(find.byType(TextField).last, '临时宴请');
    await tap('打开餐次');
    await tap('取消');
    expect(find.text('我点的菜 · 1'), findsOneWidget);
    await tap('大厅');
    await tap('保留草稿');
    expect(find.textContaining('临时宴请'), findsNothing);
  });
  testWidgets('创建特别活动与手动结束', (tester) async {
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('点餐');
    await tester.tap(find.byTooltip('日期与预约'));
    await tester.pumpAndSettle();
    await tap('特别活动');
    await tester.enterText(find.byType(TextField).last, '团聚');
    await tap('打开餐次');
    expect(find.textContaining('团聚'), findsWidgets);
    await tap('大厅');
    await tester.ensureVisible(find.text('明天早餐 · 团聚 · 等待确认'));
    await tester.pumpAndSettle();
    await tap('明天早餐 · 团聚 · 等待确认');
    await Scrollable.ensureVisible(
      tester.element(find.text('结束用餐')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tap('结束用餐');
    await tap('继续');
    await tap('我的');
    expect(find.text('历史餐次 · 1'), findsOneWidget);
  });
  testWidgets('临时掌勺和跨餐采购订单、消息已读', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final f = find.text(label).last;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap('我的');
    await tap('阿远');
    await tap('厨房');
    await tap('今天我来做饭');
    await tap('忙碌');
    expect(find.textContaining('阿远 · 今日掌勺 · 忙碌'), findsOneWidget);
    await tap('采购');
    await tap('添加订单');
    await tester.enterText(find.byType(TextField).first, '酱油');
    await tester.enterText(find.byType(TextField).at(1), '500');
    await tap('ml');
    await tap('添加');
    expect(find.text('酱油  500 ml'), findsOneWidget);
    await tap('今天晚餐');
    await tap('缺货');
    expect(find.textContaining('阿远 · 缺货'), findsOneWidget);
    await tap('家里有');
    expect(find.textContaining('阿远 · 家里有'), findsOneWidget);
    await tester.tap(find.byTooltip('消息中心'));
    await tester.pumpAndSettle();
    await tap('新增采购订单');
    await tester.tap(find.byTooltip('消息中心'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drafts_outlined), findsOneWidget);
  });
  testWidgets('大厅发布、完成、重开任务与忌口提醒', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final f = find.text(label).last;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap('发布任务');
    await tester.enterText(find.byType(TextField), '浇花');
    await tap('确定');
    await tap('浇花');
    await tap('已完成 · 1');
    await tap('浇花');
    expect(find.text('已完成 · 1'), findsNothing);
    await tap('我的');
    await tap('编辑资料');
    await tester.enterText(find.byType(TextFormField).first, '林');
    await tester.enterText(find.byType(TextFormField).last, '大米、姜');
    await tap('保存');
    expect(find.textContaining('忌口 · 大米'), findsOneWidget);
    await tap('设置');
    await tap('计量单位');
    await tap('添加计量单位');
    await tester.enterText(find.byType(TextField), '盒');
    await tap('确定');
    expect(find.text('盒'), findsOneWidget);
    await tap('点餐');
    await tester.tap(find.byKey(const Key('add-rice')));
    await tester.pumpAndSettle();
    await tap('提交点餐');
    expect(find.text('家人忌口提醒'), findsOneWidget);
    await tap('取消');
    expect(find.text('我点的菜 · 1'), findsOneWidget);
  });
  testWidgets('收藏筛选、最终菜单和采购联动', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PreviewHarness(clock: evening));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('点餐').last);
    await tap(find.byKey(const Key('fav-rice')));
    await tap(find.text('收藏'));
    expect(find.text('番茄炒蛋'), findsNothing);
    await tap(find.byKey(const Key('add-rice')));
    await tap(find.text('全部'));
    await tap(find.byKey(const Key('add-tomato')));
    await tap(find.text('提交点餐'));
    await tap(find.text('厨房').last);
    await tap(find.byKey(const ValueKey('menu-tomato')));
    await tap(find.text('确认菜单'));
    await tap(find.text('采购').last);
    expect(find.text('大米  75 g'), findsOneWidget);
    expect(find.textContaining('番茄  '), findsNothing);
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
      await tester.pumpWidget(const PreviewHarness(clock: evening));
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

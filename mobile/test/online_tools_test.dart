import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hejiali/app/online_recipe.dart';
import 'package:hejiali/app/online_records.dart';
import 'package:hejiali/data/gateway.dart';

void main() {
  test('每人用量保留三位小数，拒绝非法数值', () {
    expect(scaledAmount('0.125'), 125);
    expect(scaledAmount('10'), 10000);
    expect(scaledAmount('0.0001'), isNull);
    expect(scaledAmount('0'), isNull);
    expect(scaledAmount('NaN'), isNull);
    expect(quantity(1500), '1.5');
  });
  test('跨餐购买仅展示包含本餐的已确认、同单位、无需复核的未购物品', () {
    Data item(String meal) => {
      'meal_id': meal,
      'ingredient_text': '米',
      'unit_id': 'g',
      'amount_scaled': 500,
      'kind': 'auto',
      'stage': 'confirmed',
      'status': 'needed',
    };
    final a = item('a'), b = item('b');
    final rows = [
      a,
      b,
      {...item('c'), 'stage': 'pending'},
      {...item('d'), 'unit_id': 'kg'},
      {...item('e'), 'review_needed': true},
      {...item('f'), 'status': 'bought'},
    ];
    expect(jointPurchases(rows, 'a').values.single, [a, b]);
    expect(jointPurchases(rows, 'c'), isEmpty);
  });
  testWidgets('窄屏菜谱编辑保留两类用料及原版本号', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Data? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                saved = await Navigator.push<Data>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const OnlineRecipe(
                      categories: [
                        {'id': 'a', 'label': '主食'},
                      ],
                      units: [
                        {'id': 'g', 'symbol': 'g'},
                      ],
                      recipe: {
                        'version': 4,
                        'name': '米饭',
                        'category_id': 'a',
                        'portion_mode': 'individual',
                        'parts': [
                          {
                            'ingredient_text': '米',
                            'amount_scaled': 75000,
                            'unit_id': 'g',
                            'purpose': 'ingredient',
                          },
                          {'ingredient_text': '盐', 'purpose': 'seasoning'},
                        ],
                      },
                    ),
                  ),
                );
              },
              child: const Text('编辑'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('米饭'), findsOneWidget);
    await tester.tap(find.text('保存菜谱'));
    await tester.pumpAndSettle();
    expect(saved!['expected_version'], 4);
    expect(saved!['parts'][0]['amount_scaled'], 75000);
    expect(saved!['parts'][1]['purpose'], 'seasoning');
  });
}

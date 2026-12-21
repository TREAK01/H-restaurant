import 'dart:convert';
import 'dart:io';

import 'package:hejiali/data/gateway.dart';

void check(bool ok) {
  if (!ok) throw StateError('家庭联合测试失败');
}

Future<void> main() async {
  final input = jsonDecode(await stdin.transform(utf8.decoder).join()) as Data;
  final a = Gateway(input['pairing']), b = Gateway(input['pairing']);
  try {
    await a.verify();
    await b.verify();
    await a.join(input['a'], '成员甲');
    await b.join(input['b'], '成员乙');
    await a.call(
      'me/roles',
      method: 'PUT',
      body: {
        'expected_version': 1,
        'roles': ['chef'],
      },
    );
    final ws = await b.subscribe();
    try {
      final event = ws.first.timeout(const Duration(seconds: 8));
      final task = await a.call('tasks', body: {'title': '准备餐具'});
      check(jsonDecode(await event)['object_id'] == task['id']);
    } finally {
      await ws.close();
    }
    final hall = await b.call('hall');
    check(hall['tasks'].length == 1);
    final path = 'meals/${hall['default_order_meal_id']}';
    final cats = await a.call('categories');
    final recipe = await a.call(
      'recipes',
      body: {
        'name': '米饭',
        'category_id': cats.first['id'],
        'portion_mode': 'individual',
        'parts': [
          {
            'ingredient_text': '大米',
            'purpose': 'ingredient',
            'unit_id': 'g',
            'amount_scaled': 75000,
          },
        ],
      },
    );
    final dish = {
      'recipe_id': recipe['id'],
      'revision_id': recipe['revision_id'],
    };
    for (final client in [a, b]) {
      await client.call(
        '$path/my-votes',
        method: 'PUT',
        body: {
          'expected_version': 0,
          'votes': [
            {...dish, 'half_units': client == a ? 2 : 3},
          ],
        },
      );
    }
    final meal = await a.call(path);
    check(meal['votes'].length == 2);
    final menu = await a.call(
      '$path/confirmations',
      body: {
        'expected_version': meal['version'],
        'dishes': [dish],
      },
    );
    final item = (await b.call('items')).single;
    check(item['amount_scaled'] == 187500);
    await b.call(
      'items/${item['id']}/purchases',
      body: {
        'action': 'buy',
        'demand_id': item['demand_id'],
        'expected_version': item['version'],
      },
    );
    check((await a.call('items')).single['buyer_name'] == '成员乙');
    await a.call(
      '$path/services',
      body: {'expected_version': menu['version'], 'confirm_impact': true},
    );
    check((await b.call(path))['state'] == 'serving');
    stdout.writeln('HTTPS + WSS two-member kitchen OK');
  } finally {
    a.close();
    b.close();
  }
}

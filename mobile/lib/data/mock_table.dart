import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../domain/table.dart';

typedef Json = Map<String, dynamic>;

/// Only for the bundled 1.1 test service on loopback. No production secrets.
class MockTable implements TableStore {
  MockTable({this.port = 8173});
  final int port;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  final _random = Random.secure();
  String _uuid() => 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replaceAllMapped(
    RegExp('[xy]'),
    (m) => (m[0] == 'x' ? _random.nextInt(16) : 8 + _random.nextInt(4))
        .toRadixString(16),
  );

  Future<dynamic> _send(
    Member user,
    String path, {
    String method = 'GET',
    Json? body,
  }) async {
    final key = body == null ? null : _uuid();
    Future<dynamic> request() async {
      final req = await _client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:$port/api/v1/$path'),
      );
      req.followRedirects = false;
      req.headers.set('Authorization', 'Bearer ${user.name}');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.headers.set('Idempotency-Key', key!);
        req.add(utf8.encode(jsonEncode(body)));
      }
      final response = await req.close();
      final result =
          jsonDecode(await response.transform(utf8.decoder).join()) as Json;
      if (response.statusCode == 409) throw const TableError('记录已变化，请刷新后核对。');
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw TableError('模拟服务返回 ${response.statusCode}，请检查身份和餐次。');
      }
      return result['data'];
    }

    for (var attempt = 0; ; attempt++) {
      try {
        return await request().timeout(const Duration(seconds: 6));
      } on IOException {
        if (attempt > 0) rethrow;
      } on TimeoutException {
        if (attempt > 0) rethrow;
      }
    }
  }

  Map<String, String> labels = {};
  @override
  List<Recipe> recipes = const [];
  @override
  List<String> get categories => labels.values.toList();
  @override
  Future<void> publish(Member user, Recipe r) async {
    await _send(
      user,
      r.id.isEmpty ? 'recipes' : 'recipes/${r.id}/revisions',
      method: 'POST',
      body: {
        if (r.id.isNotEmpty) 'expected_version': r.version,
        'category_id': labels.keys.firstWhere((k) => labels[k] == r.category),
        'name': r.title,
        'portion_mode': r.individual ? 'individual' : 'shared',
        'instructions': r.instructions,
        'notes': r.notes,
        'parts': [
          for (final p in r.parts)
            {
              'ingredient_text': p.name,
              'purpose': p.seasoning ? 'seasoning' : 'ingredient',
              if (p.amount != null) ...{
                'amount_scaled': p.amount,
                'unit_id': p.unit,
              },
            },
        ],
      },
    );
  }

  @override
  Future<Map<Meal, TableState>> load(Member user) async {
    final cats = {
      for (final c in await _send(user, 'categories') as List)
        c['id'] as String: c['label'] as String,
    };
    Recipe parse(Json r) => Recipe(
      r['id'],
      r['revision_id'],
      r['name'],
      cats[r['category_id']] ?? '其他',
      [
        for (final p in r['parts'])
          Part(
            p['ingredient_text'],
            p['amount_scaled'],
            unit: p['unit_id'] ?? 'g',
            seasoning: p['purpose'] == 'seasoning',
          ),
      ],
      individual: r['portion_mode'] == 'individual',
      instructions: r['instructions'] ?? '',
      notes: r['notes'] ?? '',
      version: r['version'],
    );
    final all = (await _send(user, 'recipes') as List)
        .cast<Json>()
        .map(parse)
        .toList();
    final cache = {for (final r in all) r.revision: r};
    Future<Recipe> resolve(Json v) async => cache[v['revision_id']] ??= parse(
      await _send(
        user,
        "recipes/${v['recipe_id']}/revisions/${v['revision_id']}",
      ),
    );
    final items = (await _send(user, 'items') as List).cast<Json>();
    final meals = (await _send(user, 'meals') as List).cast<Json>();
    final result = <Meal, TableState>{};
    for (final meal in Meal.values) {
      final key = meal.name;
      final m = meals.firstWhere((m) => m['id'] == key);
      final own = await _send(user, 'meals/$key/my-votes') as Json;
      final orders = <Member, Basket>{};
      for (final v in m['votes']) {
        final member = Member.values
            .where((x) => x.name == v['member_id'])
            .firstOrNull;
        if (member == null) throw const TableError('请使用双人模拟服务');
        final r = await resolve(v);
        (orders[member] ??= {})[r.id] = Serving(
          r,
          v['half_units'] ?? 2,
          v['note'] ?? '',
        );
      }
      final mine = own['votes'] as List;
      if (mine.length != (orders[user]?.length ?? 0) ||
          mine.any((v) {
            final saved = orders[user]?[v['recipe_id']];
            return saved?.recipe.revision != v['revision_id'] ||
                saved?.halves != (v['half_units'] ?? 2) ||
                saved?.note != (v['note'] ?? '');
          })) {
        throw const TableError('订单刚刚更新，请重新刷新');
      }
      final impact = m['service_impact'];
      result[meal] = TableState(
        phase: Phase.values.byName(m['state']),
        version: m['version'],
        ownVersion: own['version'],
        orders: orders,
        menu: {
          for (final d in m['dishes'] ?? []) d['recipe_id']: await resolve(d),
        },
        idea: m['idea'] ?? '',
        recommended: (m['recommended_recipe_ids'] as List)
            .cast<String>()
            .toSet(),
        enabled: (m['allowed_actions'] as List).cast<String>().toSet(),
        impact:
            impact != null &&
            (impact['previous_meal_id'] != null ||
                impact['other_date'] == true ||
                impact['pending_count'] > 0),
        needs: [
          for (final stage in ['confirmed', 'pending'])
            for (final i in items.where(
              (x) => x['meal_id'] == key && x['stage'] == stage,
            ))
              Need(
                id: i['id'],
                version: i['version'],
                demand: i['demand_id'],
                amount: i['amount_scaled'] ?? 0,
                ingredient: i['ingredient_text'],
                unit: i['unit_id'] ?? '',
                confirmed: stage == 'confirmed',
                unknown: i['has_unknown'],
                buyer: i['buyer_id'],
                name: i['buyer_name'],
                operation: i['operation_id'],
                review: i['review_needed'],
              ),
        ],
      );
    }
    labels = cats;
    recipes = all;
    return result;
  }

  @override
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action, {
    Basket votes = const {},
    Need? item,
    String idea = '',
  }) async {
    Json dish(Recipe r) => {'recipe_id': r.id, 'revision_id': r.revision};
    if (action == TableAction.confirmMenu) {
      seen.checkRevisions(recipes);
    }
    final root = 'meals/${meal.name}';
    final need = item;
    switch (action) {
      case TableAction.submitVotes:
        await _send(
          user,
          '$root/my-votes',
          method: 'PUT',
          body: {
            'expected_version': seen.ownVersion,
            'votes': [
              for (final v in votes.values)
                {
                  ...dish(v.recipe),
                  if (v.recipe.individual) 'half_units': v.halves,
                  'note': v.note,
                },
            ],
          },
        );
      case TableAction.editIdea:
        await _send(
          user,
          '$root/idea',
          method: 'PUT',
          body: {'expected_version': seen.version, 'body': idea},
        );
      case TableAction.recommend:
        await _send(
          user,
          '$root/recommendations',
          method: 'PUT',
          body: {
            'expected_version': seen.version,
            'recipe_ids': votes.keys.toList(),
          },
        );
      case TableAction.buy || TableAction.undo || TableAction.review:
        if (need == null) throw const TableError('找不到该采购需求');
        await _send(
          user,
          'items/${need.id}/purchases',
          method: 'POST',
          body: {
            'expected_version': need.version,
            'demand_id': need.demand,
            'action': action.name,
            if (action == TableAction.undo) 'corrects_id': need.operation,
          },
        );
      default:
        final command = switch (action) {
          TableAction.confirmMenu => 'confirmations',
          TableAction.cancelMenu => 'cancellations',
          TableAction.serve => 'services',
          TableAction.cancelService => 'service-cancellations',
          TableAction.endMeal => 'endings',
          _ => throw StateError('未知操作'),
        };
        await _send(
          user,
          '$root/$command',
          method: 'POST',
          body: {
            'expected_version': seen.version,
            if (action == TableAction.confirmMenu) ...{
              'dishes': seen.dishes.values.map(dish).toList(),
              'include_idea': seen.idea.isNotEmpty,
            },
            if (action == TableAction.serve && seen.impact)
              'confirm_impact': true,
            if (action == TableAction.endMeal) 'confirmed': true,
          },
        );
    }
  }

  @override
  void close() => _client.close(force: true);
}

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

  @override
  Future<Map<Meal, TableState>> load(Member user) async {
    final items = (await _send(user, 'items') as List).cast<Json>();
    final meals = (await _send(user, 'meals') as List).cast<Json>();
    final entries = await Future.wait(
      Meal.values.map((meal) async {
        final key = meal.name;
        final m = meals.firstWhere((m) => m['id'] == key);
        final own = await _send(user, 'meals/$key/my-votes') as Json;
        final votes = <Member, Serving>{};
        for (final v in m['votes'] as List) {
          if (v['recipe_id'] != 'rice' ||
              v['revision_id'] != 'rice1' ||
              !Member.values.any((x) => x.name == v['member_id'])) {
            throw const TableError('此预览仅支持默认两人白米饭样例，请使用独立模拟服务。');
          }
          votes[Member.values.byName(v['member_id'])] = Serving(
            v['half_units'] as int,
            v['note'] ?? '',
          );
        }
        final mine = own['votes'] as List;
        if (mine.length != (votes.containsKey(user) ? 1 : 0) ||
            mine.isNotEmpty &&
                (mine.first['half_units'] != votes[user]!.halves ||
                    (mine.first['note'] ?? '') != votes[user]!.note)) {
          throw const TableError('订单刚刚更新，请重新刷新');
        }
        final i = items
            .where(
              (x) =>
                  x['meal_id'] == key &&
                  x['ingredient_text'] == '大米' &&
                  x['unit_id'] == 'g' &&
                  x['amount_scaled'] != null,
            )
            .firstOrNull;
        final impact = m['service_impact'] as Json?;
        return MapEntry(
          meal,
          TableState(
            phase: Phase.values.byName(m['state']),
            version: m['version'],
            ownVersion: own['version'],
            votes: votes,
            enabled: (m['allowed_actions'] as List).cast<String>().toSet(),
            impact:
                impact != null &&
                (impact['previous_meal_id'] != null ||
                    impact['other_date'] == true ||
                    impact['pending_count'] > 0),
            need: i == null
                ? null
                : Need(
                    id: i['id'],
                    version: i['version'],
                    demand: i['demand_id'],
                    gramsScaled: i['amount_scaled'],
                    buyer: i['buyer_id'],
                    name: i['buyer_name'],
                    operation: i['operation_id'],
                    review: i['review_needed'],
                  ),
          ),
        );
      }),
    );
    return Map.fromEntries(entries);
  }

  @override
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action,
    Serving? vote,
  ) async {
    const rice = {'recipe_id': 'rice', 'revision_id': 'rice1'};
    final root = 'meals/${meal.name}';
    final need = seen.need;
    switch (action) {
      case TableAction.submitVotes:
        await _send(
          user,
          '$root/my-votes',
          method: 'PUT',
          body: {
            'expected_version': seen.ownVersion,
            'votes': [
              if (vote != null)
                {...rice, 'half_units': vote.halves, 'note': vote.note},
            ],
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
            if (action == TableAction.confirmMenu) 'dishes': [rice],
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

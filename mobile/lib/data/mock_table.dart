import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../domain/table.dart';

typedef Json = Map<String, dynamic>;

/// Only for the bundled 1.1 test service on loopback. No production secrets.
class MockTable extends TableStore {
  MockTable({this.port = 8173});
  final int port;
  int _scheduleVersion = 1;
  @override
  Future<void> favorite(Member u, String id, bool on) async {
    await _send(u, 'me/favorites/$id', method: 'PUT', body: {'favorite': on});
  }

  @override
  Future<Impact> preview(Member user, Timing timing) async {
    timing.validate();
    final data = await _send(
      user,
      'schedule/previews',
      method: 'POST',
      body: {...timing.fields, 'expected_version': _scheduleVersion},
    );
    return (
      token: data['preview_id'] as String,
      changes: {
        for (final c in data['affected'])
          c['meal_id'] as String: c['to_state'] == 'ended' ? '结束' : '过期',
      },
    );
  }

  @override
  Future<void> applyTime(Member user, Timing timing, String token) async {
    await _send(
      user,
      'schedule',
      method: 'PUT',
      body: {
        ...timing.fields,
        'expected_version': _scheduleVersion,
        'preview_id': token,
        'confirmed': true,
      },
    );
  }

  @override
  Future<void> archiveOrder(
    Member user,
    Need item, {
    bool restore = false,
  }) async {
    await _send(
      user,
      'custom-orders/${item.id}/archive',
      method: 'PUT',
      body: {
        'expected_version': item.version,
        'action': restore
            ? 'restore'
            : item.ready
            ? 'archive'
            : 'cancel',
      },
    );
  }

  @override
  Future<void> merge(Member user, Map<Meal, Need> items) async {
    final data = await _send(
      user,
      'batches',
      method: 'POST',
      body: {
        'items': [
          for (final n in items.values)
            {
              'item_id': n.id,
              'demand_id': n.demand,
              'expected_version': n.version,
            },
        ],
      },
    );
    batches.insert(0, (
      id: data['batch_id'] as String,
      title: items.values.first.ingredient,
      buyer: user,
      versions: {
        for (final i in data['items']) i['id'] as String: i['version'] as int,
      },
    ));
  }

  @override
  Future<int> reverse(Member user, Batch batch) async {
    final data = await _send(
      user,
      'batches/${batch.id}/reversals',
      method: 'POST',
      body: {'confirmed': true},
    );
    batches.remove(batch);
    return (data['reversed'] as List).length;
  }

  final _prefVersions = <String, int>{};
  final _unitIds = <String, String>{};
  @override
  Future<void> task(Member u, String title, [Task? prior]) async {
    if (prior == null) {
      await _send(u, 'tasks', method: 'POST', body: {'title': title});
    } else {
      await _send(
        u,
        'tasks/${prior.id}',
        method: 'PUT',
        body: {
          'expected_version': prior.version,
          'state': prior.done ? 'open' : 'done',
        },
      );
    }
  }

  @override
  Future<void> saveProfile(
    Member u,
    String nickname,
    List<String> keywords,
  ) async {
    if (nickname != name(u)) {
      final m = await _send(
        u,
        'me',
        method: 'PATCH',
        body: {'expected_version': _versions[u], 'nickname': nickname},
      );
      _versions[u] = m['version'];
    }
    await _send(
      u,
      'me/diets',
      method: 'PUT',
      body: {'expected_version': _versions[u], 'keywords': keywords},
    );
  }

  @override
  Future<void> setMode(Member u, String topic, String mode) async {
    await _send(
      u,
      'me/preferences',
      method: 'PUT',
      body: {
        'expected_version': _prefVersions[topic] ?? 0,
        'topic': topic,
        'mode': mode,
      },
    );
  }

  @override
  Future<void> addOption(Member u, Dictionary kind, String label) async {
    await _send(
      u,
      kind.name,
      method: 'POST',
      body: switch (kind) {
        Dictionary.categories => {
          'label': label,
          'sort_order': categories.length,
        },
        Dictionary.units => {'symbol': label},
        Dictionary.slots => {'label': label, 'kind': 'custom'},
      },
    );
  }

  final _versions = <Member, int>{};
  Meal parseMeal(Json m) => Meal(
    m['id'],
    m['local_date'],
    slots.firstWhere((s) => s.name == m['slot_id']),
    cutoff: m['cutoff_at'] == null
        ? null
        : DateTime.parse(m['cutoff_at']).toUtc().add(const Duration(hours: 8)),
    activity: m['booking_mode'] == 'special'
        ? m['activity_name'] ?? '特别活动'
        : '',
  );
  @override
  Future<Meal> reserve(
    Member user,
    String date,
    Slot slot,
    String activity, {
    DateTime? cutoff,
  }) async => parseMeal(
    await _send(
      user,
      'meals',
      method: 'POST',
      body: {
        'slot_id': slot.name,
        if (cutoff != null && activity.isEmpty)
          'cutoff_at': cutoff
              .subtract(const Duration(hours: 8))
              .toIso8601String(),
        'local_date': date,
        'booking_mode': activity.isEmpty ? 'daily' : 'special',
        if (activity.isNotEmpty) 'activity_name': activity,
      },
    ),
  );
  @override
  Future<void> register(
    Member user,
    Meal m,
    TableState seen,
    Attendance value,
  ) async {
    final serving = seen.phase == Phase.serving;
    await _send(
      user,
      'meals/${m.name}/${serving ? "actual-attendance" : "attendance"}',
      method: 'PUT',
      body: serving
          ? {'expected_version': seen.version, 'actual': value.name}
          : {
              'expected_version': seen.ownVersion,
              'planned': value.name,
              'confirm_removal': seen.mine(user).isNotEmpty,
            },
    );
  }

  @override
  Future<void> setDuty(Member user, String role, bool busy) async {
    await _send(
      user,
      'me/duties/$role',
      method: 'PUT',
      body: {
        'expected_version': duties[(user, role)]?.version ?? 0,
        'local_date': schedule.today,
        'busy': busy,
        'temporary': !roles[user]!.contains(role),
      },
    );
  }

  @override
  Future<void> setRoles(Member user, Set<String> roles) async {
    await _send(
      user,
      'me/roles',
      method: 'PUT',
      body: {'expected_version': _versions[user], 'roles': roles.toList()},
    );
  }

  @override
  Future<void> request(
    Member user,
    Request order, {
    Need? previous,
    bool duplicate = false,
  }) async {
    await _send(
      user,
      previous == null ? 'custom-orders' : 'custom-orders/${previous.id}',
      method: previous == null ? 'POST' : 'PUT',
      body: {
        if (previous != null) 'expected_version': previous.version,
        'allow_duplicate': duplicate,
        'name': order.title,
        'amount_scaled': order.amount,
        'unit_id': _unitIds[order.unit] ?? order.unit,
        'due_date': order.due,
        'note': order.note,
      },
    );
  }

  @override
  Future<void> markRead(Member user, Notice notice) async {
    await _send(
      user,
      'me/messages/${notice.id}/read',
      method: 'PUT',
      body: {'read': true},
    );
  }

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
                'unit_id': _unitIds[p.unit] ?? p.unit,
              },
            },
        ],
      },
    );
  }

  @override
  Future<Map<Meal, TableState>> load(Member user) async {
    final symbols = {
      for (final e in await _send(user, 'units') as List)
        e['id'] as String: e['symbol'] as String,
    };
    final types = await _send(user, 'slots') as List;
    final todos = await _send(user, 'tasks') as List;
    final prefs = await _send(user, 'me/preferences') as List;
    slots
      ..clear()
      ..addAll([
        for (final t in types)
          Slot(
            t['id'],
            t['label'],
            Slot.values.where((v) => v.name == t['kind']).firstOrNull?.index ??
                3,
          ),
      ]);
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
            unit: symbols[p['unit_id']] ?? 'g',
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
    final clock = await _send(user, 'schedule');
    final saved = await _send(user, 'recipes?favorite=true') as List;
    final history = await _send(user, 'custom-orders?archived=true') as List;
    final items = (await _send(user, 'items') as List).cast<Json>();
    final meals = (await _send(user, 'meals') as List).cast<Json>();
    final result = <Meal, TableState>{};
    Need need(Json i) => Need(
      id: i['id'],
      actor: i['operator'],
      status: i['status'],
      due: i['due_date'],
      owner: i['member_id'],
      note: i['note'] ?? '',
      version: i['version'],
      demand: i['demand_id'],
      amount: i['amount_scaled'] ?? 0,
      ingredient: i['ingredient_text'],
      unit: symbols[i['unit_id']] ?? '',
      confirmed: i['stage'] == 'confirmed',
      unknown: i['has_unknown'],
      buyer: i['buyer_id'],
      name: i['buyer_name'],
      operation: i['operation_id'],
      review: i['review_needed'],
    );
    final members = (await _send(user, 'members') as List).cast<Json>();
    final work = (await _send(user, 'duties') as List).cast<Json>();
    final messages = (await _send(user, 'me/messages') as List).cast<Json>();
    for (final m in meals.where(
      (m) => slots.any((slot) => slot.name == m['slot_id']),
    )) {
      final meal = parseMeal(m);
      final key = meal.name;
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
        names: names,
        phase: Phase.values.byName(m['state']),
        served: m['was_served'] == true || m['state'] == 'serving',
        skipped: {
          for (final v in m['votes'])
            if (v['decision'] == 'skipped') v['recipe_id'],
        },
        version: m['version'],
        ownVersion: own['version'],
        orders: orders,
        planned: {
          for (final a in m['attendance'])
            Member.values.byName(a['member_id']): Attendance.values.byName(
              a['planned'],
            ),
        },
        actual: {
          for (final a in m['attendance'])
            if (a['actual'] != null)
              Member.values.byName(a['member_id']): Attendance.values.byName(
                a['actual'],
              ),
        },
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
              need(i),
        ],
      );
    }
    schedule = Schedule(DateTime.utc(2026, 12, 17, 11, 30), Timing.read(clock));
    _scheduleVersion = clock['version'];
    favorites[user] = {for (final r in saved) r['id']};
    archived
      ..clear()
      ..addAll([for (final i in history) need(i)]);
    for (final u in Member.values) {
      final info = members.firstWhere((m) => m['id'] == u.name);
      names[u] = info['nickname'];
      diets[u] = (info['keywords'] as List).cast<String>();
      roles[u] = (info['roles'] as List).cast<String>().toSet();
      _versions[u] = info['version'];
    }
    duties = {
      for (final d in work)
        (Member.values.byName(d['member_id']), d['role_key'] as String): (
          busy: d['busy'] as bool,
          temporary: d['temporary'] as bool,
          version: d['version'] as int,
        ),
    };
    inbox = [
      for (final msg in messages.reversed)
        Notice(
          msg['id'],
          msg['title'],
          msg['body'],
          mealId: msg['target']?['meal_id'],
          read: msg['read_at'] != null,
        ),
    ];
    custom = items.where((i) => i['kind'] == 'custom').map(need).toList();
    tasks
      ..clear()
      ..addAll([
        for (final t in todos.reversed)
          Task(
            t['id'],
            t['title'],
            Member.values.byName(t['member_id']),
            t['version'],
            t['state'] == 'done',
          ),
      ]);
    preferences[user] = {for (final e in prefs) e['topic']: e['mode']};
    _prefVersions
      ..clear()
      ..addAll({for (final e in prefs) e['topic']: e['version']});
    units
      ..clear()
      ..addAll(symbols.values);
    _unitIds
      ..clear()
      ..addAll({for (final e in symbols.entries) e.value: e.key});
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
    Set<String>? menuIds,
    Need? item,
    String idea = '',
  }) async {
    Json dish(Recipe r) => {'recipe_id': r.id, 'revision_id': r.revision};
    if (action == TableAction.confirmMenu) {
      seen.checkRevisions(recipes, menuIds);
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
      case TableAction.missing ||
          TableAction.available ||
          TableAction.buy ||
          TableAction.undo ||
          TableAction.review:
        if (need == null) throw const TableError('找不到该采购需求');
        final correction =
            need.actor != null &&
            need.actor != user.name &&
            action != TableAction.review;
        await _send(
          user,
          'items/${need.id}/purchases',
          method: 'POST',
          body: {
            'expected_version': need.version,
            'demand_id': need.demand,
            'action': correction ? 'correct' : action.name,
            if (correction) ...{
              'corrects_id': need.operation,
              'confirmed': true,
              'next_status': action == TableAction.buy ? 'bought' : action.name,
            },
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
              'dishes': seen.dishes.values
                  .where((r) => menuIds == null || menuIds.contains(r.id))
                  .map(dish)
                  .toList(),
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

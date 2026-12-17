import '../domain/table.dart';
import 'examples.dart';

class _MealData {
  Phase phase = Phase.open;
  int version = 1;
  final orders = <Member, Basket>{};
  final revisions = <Member, int>{};
  final needs = <String, Need>{};
  Map<String, Recipe> menu = {};
  Set<String> recommended = {'rice', 'tomato'};
  Member? author;
  String idea = '';
}

class LocalTable implements TableStore {
  final _rows = {for (final key in Meal.values) key: _MealData()};
  Meal? _previous;
  final _catalog = {for (final r in samples) r.id: r};
  int serial = 0;
  @override
  List<Recipe> get recipes => List.unmodifiable(_catalog.values);
  @override
  List<String> get categories => const ['主食', '家常菜', '汤羹', '饮品'];
  @override
  Future<void> publish(Member user, Recipe recipe) async {
    final key = recipe.id.isEmpty ? 'local-${_catalog.length}' : recipe.id;
    final before = _catalog[key];
    if (before != null && before.version != recipe.version) {
      throw const TableError('菜谱已更新，请重新打开');
    }
    _catalog[key] = recipe.published(key, (before?.version ?? 0) + 1);
  }

  LocalTable() {
    final dinner = _rows[Meal.dinner]!;
    dinner.phase = Phase.serving;
    dinner.orders[Member.guest] = {'rice': Serving(samples.first, 2)};
    dinner.menu = {'rice': samples.first};
  }
  TableState _view(Member user, _MealData row) {
    final editable = [Phase.open, Phase.confirmed].contains(row.phase);
    final chef = user == Member.chef;
    final open = row.phase == Phase.open;
    return TableState(
      phase: row.phase,
      version: row.version,
      ownVersion: row.revisions[user] ?? 0,
      orders: {
        for (final e in row.orders.entries) e.key: Map.unmodifiable(e.value),
      },
      idea: row.idea,
      menu: Map.unmodifiable(row.menu),
      recommended: Set.unmodifiable(row.recommended),
      enabled: {
        if (editable) 'submitVotes',
        if (chef && editable) 'confirmMenu',
        if (open && chef) 'recommend',
        if (open && (chef || row.author == null || user == row.author))
          'editIdea',
        if (chef && row.phase == Phase.confirmed) ...['serve', 'cancelMenu'],
        if (row.phase == Phase.serving) ...[
          'endMeal',
          if (chef) 'cancelService',
        ],
      },
      needs: editable ? List.unmodifiable(row.needs.values) : const [],
      impact:
          row.phase == Phase.confirmed &&
          (_rows.values.any((r) => r.phase == Phase.serving) ||
              row.orders.values.any(
                (o) => o.keys.any((k) => !row.menu.containsKey(k)),
              )),
    );
  }

  @override
  Future<Map<Meal, TableState>> load(Member user) async =>
      _rows.map((m, row) => MapEntry(m, _view(user, row)));

  void _update(_MealData row) {
    final view = _view(Member.chef, row);
    final groups = <(String, String, bool), ({int amount, bool unknown})>{};
    for (final dish in view.dishes.values) {
      final halves = dish.individual
          ? view.total(dish.id)
          : 2 * Member.values.length;
      for (final part in dish.parts.where((p) => !p.seasoning)) {
        final unit = switch (part.unit) {
          'kg' => 'g',
          'l' => 'ml',
          _ => part.unit,
        };
        final key = (part.name, unit, row.menu.containsKey(dish.id));
        final before = groups[key];
        final amount =
            (part.amount ?? 0) * halves * (unit == part.unit ? 1 : 1000);
        groups[key] = (
          amount: (before?.amount ?? 0) + amount,
          unknown:
              (before?.unknown ?? false) || part.amount == null || halves == 0,
        );
      }
    }
    final prior = row.needs.values.toList();
    row.needs.clear();
    for (final confirmed in [true, false]) {
      for (final e in groups.entries.where((e) => e.key.$3 == confirmed)) {
        final (name, unit, _) = e.key;
        final old = prior
            .where(
              (n) =>
                  n.ingredient == name &&
                  n.unit == unit &&
                  n.confirmed == confirmed,
            )
            .firstOrNull;
        final amount = (e.value.amount + 1) ~/ 2;
        final id = old?.id ?? 'item-${++serial}';
        if (old != null &&
            old.amount == amount &&
            old.unknown == e.value.unknown) {
          row.needs[id] = old;
        } else {
          row.needs[id] = Need(
            id: id,
            ingredient: name,
            unit: unit,
            amount: amount,
            unknown: e.value.unknown,
            confirmed: confirmed,
            version: (old?.version ?? 0) + 1,
            demand: 'd${++serial}',
            buyer: old?.buyer,
            name: old?.name,
            review: old?.buyer != null,
          );
        }
      }
    }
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
    final row = _rows[meal]!;
    final current = _view(user, row);
    const stale = TableError('餐次已变化，请刷新后再操作');
    if ([
      TableAction.buy,
      TableAction.undo,
      TableAction.review,
    ].contains(action)) {
      final old = row.needs[item?.id];
      if (old == null ||
          old.version != item?.version ||
          !old.confirmed ||
          row.phase != Phase.confirmed) {
        throw stale;
      }
      if (action == TableAction.buy && old.buyer != null ||
          action == TableAction.undo && old.buyer != user.name ||
          action == TableAction.review && !old.review) {
        throw stale;
      }
      row.needs[old.id] = Need(
        id: old.id,
        version: old.version + 1,
        demand: old.demand,
        amount: old.amount,
        unit: old.unit,
        ingredient: old.ingredient,
        unknown: old.unknown,
        confirmed: true,
        buyer: action == TableAction.undo ? null : old.buyer ?? user.name,
        name: action == TableAction.undo ? null : old.name ?? user.label,
      );
      return;
    }
    if (!current.enabled.contains(action.name)) throw stale;
    if (action != TableAction.submitVotes && row.version != seen.version) {
      throw stale;
    }
    switch (action) {
      case TableAction.submitVotes:
        if (seen.ownVersion != current.ownVersion) throw stale;
        for (final e in votes.entries) {
          final r = row.menu[e.key] ?? _catalog[e.key];
          if (r?.revision != e.value.recipe.revision || e.value.halves < 1) {
            throw const TableError('菜谱已修改，请重新选菜');
          }
        }
        row.orders[user] = Map.of(votes);
        row.revisions[user] = current.ownVersion + 1;
      case TableAction.recommend:
        row.recommended = votes.keys.toSet();
      case TableAction.editIdea:
        if (idea.runes.length > 160) throw const TableError('随心菜最多 160 字');
        row.idea = idea.trim();
        if (row.idea.isEmpty) {
          row.author = null;
        } else {
          row.author ??= user;
        }
      case TableAction.confirmMenu:
        current.checkRevisions(recipes);
        if (current.dishes.isEmpty && row.idea.isEmpty) throw stale;
        row.menu = current.dishes;
        row.phase = Phase.confirmed;
      case TableAction.cancelMenu:
        row.phase = Phase.open;
        row.menu = {};
      case TableAction.serve:
        _previous = null;
        for (final entry in _rows.entries) {
          if (entry.value.phase == Phase.serving) {
            _previous = entry.key;
            entry.value.phase = Phase.ended;
            entry.value.version++;
          }
        }
        row.phase = Phase.serving;
      case TableAction.cancelService:
        row.phase = Phase.confirmed;
        if (_previous != null) {
          _rows[_previous]!.phase = Phase.serving;
          _rows[_previous]!.version++;
        }
        _previous = null;
      case TableAction.endMeal:
        row.phase = Phase.ended;
        _previous = null;
      default:
        throw stale;
    }
    row.version++;
    _update(row);
  }

  @override
  void close() {}
}

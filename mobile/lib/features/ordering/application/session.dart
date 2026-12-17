import 'package:flutter/foundation.dart';

import '../../../data/local_table.dart';
import '../../../data/mock_table.dart';
import '../contract/selection.dart';

typedef _Draft = ({int version, Basket votes});

class PreviewSession extends ChangeNotifier {
  Destination _page = Destination.hall;
  Destination get page => _page;
  Member _user = Member.chef;
  Member get user => _user;
  TableStore _store = LocalTable();
  bool get connected => _store is MockTable;
  bool busy = false;
  String? error;
  bool _disposed = false;
  final _meals = {
    Destination.order: Meal.breakfast,
    Destination.kitchen: Meal.dinner,
    Destination.purchase: Meal.dinner,
  };
  final _amounts = <(Member, Meal, String), int>{};
  final _drafts = <(Member, Meal), _Draft>{};
  Map<Meal, TableState> _rows = {};
  Map<Meal, TableState> get rows => Map.unmodifiable(_rows);
  Meal? get meal => _meals[page];
  String label(Meal m) => m.caption(connected);
  (Member, Meal) get _key => (user, _meals[Destination.order]!);

  List<Recipe> get recipes => _store.recipes;
  List<String> get categories => _store.categories;
  Basket get selected =>
      _drafts[_key]?.votes ?? _rows[_key.$2]?.mine(user) ?? const {};
  int halves(Recipe r) =>
      _amounts[(user, _key.$2, r.id)] ?? selected[r.id]?.halves ?? 2;
  bool get dirty => _drafts.containsKey(_key);
  bool get conflict =>
      dirty && _drafts[_key]!.version != _rows[_key.$2]?.ownVersion;
  bool requiresDecision(RouteIntent to) =>
      page == Destination.order &&
      dirty &&
      (to.page != page || to.meal != null && to.meal != meal);
  void discard() {
    _drafts.remove(_key);
    _amounts.removeWhere((k, _) => k.$1 == user && k.$2 == _key.$2);
    _changed();
  }

  void visit(RouteIntent to, {ExitDecision? decision}) {
    if (busy) return;
    if (requiresDecision(to)) {
      if (decision == null || decision == ExitDecision.cancel) return;
      if (decision == ExitDecision.discard) discard();
    }
    _page = to.page;
    if (to.meal != null && _meals.containsKey(page)) _meals[page] = to.meal!;
    _changed();
  }

  void adjust(Recipe r, int delta) {
    final next = halves(r) + delta;
    if (next > 0 && r.individual) {
      _amounts[(user, _key.$2, r.id)] = next;
      _changed();
    }
  }

  void _edit(Basket value) {
    if (busy || conflict || page != Destination.order) return;
    final row = _rows[meal]!;
    if (!row.enabled.contains('submitVotes')) return;
    if (mapEquals(value, row.mine(user))) {
      _drafts.remove(_key);
    } else {
      _drafts[_key] = (version: row.ownVersion, votes: value);
    }
    _changed();
  }

  void add(Recipe r) => _edit({
    ...selected,
    r.id: Serving(r, r.individual ? halves(r) : 2, selected[r.id]?.note ?? ''),
  });
  void note(String id, String text) {
    final v = selected[id]!;
    _edit({...selected, id: Serving(v.recipe, v.halves, text.trim())});
  }

  void remove(String id) => _edit({...selected}..remove(id));
  Future<bool> publish(Recipe r) => _run(() async {
    await _store.publish(user, r);
    _rows = await _store.load(user);
  });
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<bool> _run(Future<void> Function() task) async {
    if (busy) return false;
    busy = true;
    error = null;
    _changed();
    try {
      await task();
      return true;
    } on TableError catch (e) {
      error = e.message;
    } on Exception {
      error = '未能同步，请核对模拟服务与端口 8173，刷新后再操作。';
    } finally {
      busy = false;
      _changed();
    }
    return false;
  }

  Future<bool> refresh() => _run(() async {
    _rows = await _store.load(user);
  });
  Future<bool> switchUser(Member next) => _run(() async {
    final fresh = await _store.load(next);
    _rows = fresh;
    _user = next;
  });
  Future<bool> switchSource() => _run(() async {
    final TableStore next = connected ? LocalTable() : MockTable();
    try {
      final fresh = await next.load(Member.chef);
      _store.close();
      _store = next;
      _rows = fresh;
      _user = Member.chef;
      _amounts.clear();
      _drafts.clear();
      for (final tab in _meals.keys) {
        _meals[tab] = connected
            ? Meal.lunch
            : tab == Destination.order
            ? Meal.breakfast
            : Meal.dinner;
      }
    } catch (_) {
      next.close();
      rethrow;
    }
  });
  Future<bool> perform(
    Meal target,
    TableAction action, {
    Need? item,
    String idea = "",
  }) => _run(() async {
    if (action == TableAction.submitVotes &&
        (target != meal || !dirty || conflict)) {
      throw const TableError('请核对本餐草稿');
    }
    await _store.write(
      user,
      target,
      _rows[target]!,
      action,
      votes: selected,
      item: item,
      idea: idea,
    );
    if (action == TableAction.submitVotes) {
      _drafts.remove(_key);
      _amounts.removeWhere((k, _) => k.$1 == user && k.$2 == _key.$2);
    }
    _rows = await _store.load(user);
  });
  @override
  void dispose() {
    _disposed = true;
    _store.close();
    super.dispose();
  }
}

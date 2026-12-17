import '../../../data/archive.dart';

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
  PreviewSession({this.clock = chinaNow, this.archive})
    : _store = LocalTable(clock: clock) {
    if (archive != null) {
      try {
        final data = archive!.read();
        if (data != null) {
          final restored = LocalTable(clock: clock)..restore(data);
          _store = restored;
          _user = Member.values.byName(data['user']);
          _restoreDrafts = data['drafts'];
        }
      } catch (_) {
        storageError = '存档读取失败，已暂停写入以保护原文件。';
      }
    }
  }
  final Archive? archive;
  List? _restoreDrafts;
  String? storageError;
  bool get canSave => archive != null && !connected && storageError == null;
  TableStore? _local;
  Member? _localUser;
  Map<(Member, Meal), _Draft>? _localDrafts;
  Future<void> persist() async {
    final table = _store;
    if (!canSave || table is! LocalTable || _restoreDrafts != null) return;
    try {
      table.photos.removeWhere((p) => !clock().isBefore(p.expires));
      final data = table.snapshot()
        ..['user'] = user.name
        ..['drafts'] = [
          for (final d in _drafts.entries)
            {
              'user': d.key.$1.name,
              'meal': d.key.$2.name,
              'v': d.value.version,
              'votes': encodeBasket(d.value.votes),
            },
        ];
      await archive!.save(data);
    } catch (_) {
      storageError = '无法写入本地存档，请检查剩余空间。';
      _changed();
    }
  }

  Future<bool> attach(Uint8List bytes, Meal? meal) => _run(() async {
    if (!canSave) throw const TableError('请使用独立预览保存图片');
    final now = clock();
    if (meal != null) {
      _rows = await _store.load(user);
      if (_rows[meal]!.closed) throw const TableError('本餐已归档，无法添加照片');
    }
    final key = await archive!.store(bytes);
    if (meal == null) {
      house.avatars[user] = key;
    } else {
      final limit = DateTime.utc(now.year + 1, now.month + 1, 0).day;
      final expires = DateTime.utc(
        now.year + 1,
        now.month,
        now.day.clamp(1, limit),
        now.hour,
        now.minute,
        now.second,
        now.millisecond,
        now.microsecond,
      );
      house.photos.add((
        path: key,
        meal: meal.name,
        by: user,
        taken: now,
        expires: expires,
      ));
    }
  });

  final DateTime Function() clock;
  TableStore _store;
  Household get house => _store;
  Schedule get schedule => house.schedule;
  List<Meal> get active => rows.keys.where((m) => !rows[m]!.closed).toList();
  List<Meal> get pair =>
      active.where(schedule.visible).toList()
        ..sort((a, b) => schedule.offset(a).compareTo(schedule.offset(b)));
  Meal? get next => [
    ...pair.reversed,
    ...active.where((m) => m.regular && !schedule.visible(m)),
  ].where((m) => rows[m]!.phase != Phase.serving).firstOrNull;
  Meal? focus;
  void _defaults() {
    final primary =
        pair.where((m) => rows[m]!.phase == Phase.serving).firstOrNull ??
        pair.lastOrNull ??
        active.firstOrNull ??
        rows.keys.last;
    for (final tab in [
      Destination.order,
      Destination.purchase,
      Destination.kitchen,
    ]) {
      final old = _meals[tab];
      if (old == null || !rows.containsKey(old)) {
        _meals[tab] = tab == Destination.order ? next ?? primary : primary;
      }
    }
  }

  final _checks = <(Meal, Member, int), Set<String>>{};
  Set<String> menuFor(Meal m) {
    final r = rows[m]!;
    return _checks[(m, user, r.version)] ??
        (r.phase == Phase.confirmed ? r.menu.keys : r.dishes.keys).toSet();
  }

  void selectDish(Meal m, String id, bool on) {
    final ids = {...menuFor(m)};
    if (on) {
      ids.add(id);
    } else {
      ids.remove(id);
    }
    _checks[(m, user, rows[m]!.version)] = ids;
    _changed();
  }

  bool menuChanged(Meal m) =>
      !setEquals(menuFor(m), rows[m]!.menu.keys.toSet());
  List<Recipe> catalog(String category, String query) {
    final row = rows[meal]!;
    final stats = <String, int>{};
    final recent = <String, String>{};
    for (final e in rows.entries) {
      final v = e.value;
      for (final id in v.dishes.keys) {
        stats[id] = (stats[id] ?? 0) + v.votesFor(id).length;
      }
      if (v.served) {
        for (final id in v.menu.keys) {
          final date = v.started?.toIso8601String() ?? e.key.date;
          if ((recent[id] ?? '').compareTo(date) < 0) recent[id] = date;
        }
      }
    }
    final list = {for (final r in recipes) r.id: r, ...row.menu}.values
        .where(
          (r) =>
              r.matches(query) &&
              switch (category) {
                '全部' || '热门' => true,
                '收藏' => house.favorites[user]!.contains(r.id),
                '最近吃过' => recent.containsKey(r.id),
                _ => r.category == category,
              },
        )
        .toList();
    if (category == '热门') {
      list.sort((a, b) => (stats[b.id] ?? 0).compareTo(stats[a.id] ?? 0));
      return list;
    }
    if (category == '最近吃过') {
      list.sort((a, b) => recent[b.id]!.compareTo(recent[a.id]!));
      return list;
    }
    return [
      for (final hot in [true, false])
        ...list.where((r) => row.recommended.contains(r.id) == hot),
    ];
  }

  Future<bool> reuse(Meal source, Meal target, {bool recommend = false}) =>
      _run(() async {
        final previous = rows[source]!, dest = rows[target]!;
        final latest = {for (final r in recipes) r.id: r, ...dest.menu};
        final chosen = <String, Serving>{};
        for (final id in previous.menu.keys) {
          final r = latest[id];
          if (r != null) {
            chosen[id] = Serving(
              r,
              r.individual ? previous.mine(user)[id]?.halves ?? 2 : 2,
            );
          }
        }
        if (chosen.isEmpty ||
            !dest.enabled.contains(recommend ? 'recommend' : 'submitVotes')) {
          throw const TableError('没有可复用的菜，或目标餐次不可用');
        }
        if (recommend) {
          await _store.write(
            user,
            target,
            dest,
            TableAction.recommend,
            votes: chosen,
          );
          _rows = await _store.load(user);
        } else {
          final draft = _drafts[(user, target)];
          if (draft != null && draft.version != dest.ownVersion) {
            throw const TableError('请先核对目标餐次的草稿');
          }
          final combined = {...chosen, ...?draft?.votes};
          if (draft == null) {
            combined.addAll(dest.mine(user));
          }
          if (!mapEquals(combined, dest.mine(user))) {
            _drafts[(user, target)] = (
              version: dest.ownVersion,
              votes: combined,
            );
          }
        }
        _page = Destination.order;
        _meals[_page] = target;
      });
  Future<bool> reschedule(Timing t, String token) => change((h) async {
    final original = schedule;
    await h.applyTime(user, t, token);
    _meals.removeWhere(
      (tab, m) =>
          original.visible(m) && (tab != Destination.order || !hasDraft(m)),
    );
  });
  Future<bool> change(Future<void> Function(Household h) fn) => _run(() async {
    await fn(house);
    _rows = await _store.load(user);
    _defaults();
  });
  Future<Meal?> book(
    String date,
    Slot slot,
    String activity, {
    DateTime? cutoff,
  }) async {
    Meal? target;
    final ok = await change((h) async {
      target = activity.isEmpty
          ? rows.keys
                .where((m) => !m.special && m.date == date && m.slot == slot)
                .firstOrNull
          : null;
      target ??= await h.reserve(user, date, slot, activity, cutoff: cutoff);
    });
    return ok ? target : null;
  }

  String draftSummary(Meal m) {
    final basket = _drafts[(user, m)]?.votes;
    if (basket == null || basket.isEmpty) return '待撤票';
    return basket.values
        .map(
          (v) =>
              '${v.recipe.title}${v.recipe.individual ? " ${Selection.format(v.halves)}份" : ""} ${v.note}',
        )
        .join('、');
  }

  bool hasDraft(Meal m) => _drafts.containsKey((user, m));
  Future<bool> attend(Meal m, TableState seen, Attendance value) =>
      change((h) async {
        await h.register(user, m, seen, value);
        if (seen.phase != Phase.serving && value != Attendance.home) {
          _drafts.remove((user, m));
          _amounts.removeWhere((k, _) => k.$1 == user && k.$2 == m);
        }
      });

  bool get connected => _store is MockTable;
  bool busy = false;
  String? error;
  bool _disposed = false;
  final _meals = <Destination, Meal>{};
  final _amounts = <(Member, Meal, String), int>{};
  final _drafts = <(Member, Meal), _Draft>{};
  Map<Meal, TableState> _rows = {};
  Map<Meal, TableState> get rows => Map.unmodifiable(_rows);
  Meal? get meal => _meals[page];
  String label(Meal m) => m.caption(schedule.now);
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
    persist();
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
    focus = page == Destination.hall ? to.meal : null;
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
    persist();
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
    _defaults();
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
      await persist();
      return true;
    } on TableError catch (e) {
      error = e.message;
    } on Exception {
      error = connected
          ? '未能同步，请核对模拟服务与端口 8173，刷新后再操作。'
          : '本机操作未完成，请检查存储空间并重试。';
    } finally {
      busy = false;
      _changed();
    }
    return false;
  }

  Future<void> rotate() async {
    if (connected ||
        busy ||
        rows.isEmpty ||
        Schedule(clock(), schedule.timing).current == schedule.current &&
            !active.any(
              (m) =>
                  m.regular &&
                  schedule.timing.auto &&
                  rows[m]!.phase == Phase.serving &&
                  rows[m]!.started != null &&
                  !clock().isBefore(
                    rows[m]!.started!.add(
                      Duration(minutes: schedule.timing.minutes[m.slot.index]),
                    ),
                  ),
            ) &&
            !house.photos.any((p) => !clock().isBefore(p.expires)) &&
            !active.any(
              (m) => m.cutoff != null && !clock().isBefore(m.cutoff!),
            )) {
      return;
    }
    final old = schedule.current;
    final oldPair = pair;
    if (await refresh()) {
      for (final e in _meals.entries.toList()) {
        if (!oldPair.contains(e.value) || hasDraft(e.value)) continue;
        if (rows[e.value]!.closed ||
            e.key == Destination.order &&
                schedule.index(e.value.date, e.value.slot) == old) {
          _meals[e.key] = next ?? pair.lastOrNull ?? e.value;
        }
      }
      _changed();
    }
  }

  Future<bool> refresh() => _run(() async {
    _rows = await _store.load(user);
    if (_restoreDrafts != null) {
      for (final d in _restoreDrafts!) {
        final meal = rows.keys.firstWhere((m) => m.name == d['meal']);
        _drafts[(Member.values.byName(d['user']), meal)] = (
          version: d['v'],
          votes: decodeBasket(d['votes']),
        );
      }
      _restoreDrafts = null;
    }
    if (canSave) {
      house.photos.removeWhere((p) => !clock().isBefore(p.expires));
      archive!.clean({
        ...house.avatars.values,
        ...recipes.map((r) => r.image).whereType<String>(),
        for (final row in rows.values)
          ...row.dishes.values.map((r) => r.image).whereType<String>(),
        for (final draft in _drafts.values)
          ...draft.votes.values.map((v) => v.recipe.image).whereType<String>(),
        ...house.photos.map((p) => p.path),
      });
    }
    _defaults();
  });
  Future<bool> switchUser(Member next) => _run(() async {
    final fresh = await _store.load(next);
    _rows = fresh;
    _user = next;
    _defaults();
  });
  Future<bool> switchSource() => _run(() async {
    final TableStore next = connected ? _local! : MockTable();
    try {
      final who = connected ? _localUser! : Member.chef;
      final fresh = await next.load(who);
      if (!connected) {
        _local = _store;
        _localUser = user;
        _localDrafts = Map.of(_drafts);
      } else {
        _store.close();
      }
      _store = next;
      _rows = fresh;
      _user = who;
      _amounts.clear();
      _drafts.clear();
      if (!connected) _drafts.addAll(_localDrafts!);
      _meals.clear();
      _checks.clear();
      focus = null;
      _defaults();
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
      menuIds: action == TableAction.confirmMenu ? menuFor(target) : null,
      item: item,
      idea: idea,
    );
    if (action == TableAction.submitVotes) {
      _drafts.remove(_key);
      _amounts.removeWhere((k, _) => k.$1 == user && k.$2 == _key.$2);
    }
    _rows = await _store.load(user);
    _defaults();
  });
  @override
  void dispose() {
    _disposed = true;
    _store.close();
    super.dispose();
  }
}

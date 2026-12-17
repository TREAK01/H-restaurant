import '../domain/table.dart';
import 'examples.dart';
part 'snapshot.dart';

class _MealData {
  _MealData(this.meal);
  final Meal meal;
  final planned = {for (final u in Member.values) u: Attendance.home};
  final actual = <Member, Attendance>{};
  bool get closed => phase == Phase.expired || phase == Phase.ended;

  DateTime? started;
  final skipped = <String>{};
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

class LocalTable extends TableStore {
  final _rows = <Meal, _MealData>{};
  final _inboxes = {for (final u in Member.values) u: <Notice>[]};
  final _requests = <String, Need>{};
  final _prior = <String, Need>{};
  final DateTime Function() clock;

  Meal? _previous;
  final _catalog = {for (final r in samples) r.id: r};
  int serial = 0;
  @override
  List<Recipe> get recipes => List.unmodifiable(_catalog.values);
  @override
  final List<String> categories = ['主食', '家常菜', '汤羹', '饮品'];
  @override
  Future<void> publish(Member user, Recipe recipe) async {
    final key = recipe.id.isEmpty ? 'local-${_catalog.length}' : recipe.id;
    final before = _catalog[key];
    if (before != null && before.version != recipe.version) {
      throw const TableError('菜谱已更新，请重新打开');
    }
    _catalog[key] = recipe.published(key, (before?.version ?? 0) + 1);
  }

  LocalTable({this.clock = chinaNow}) {
    schedule = Schedule(clock());
    _tick();
  }
  void _tick() {
    final next = Schedule(clock(), schedule.timing);
    for (final n
        in _requests.values
            .where((i) => !i.ready && i.due!.compareTo(next.today) < 0)
            .toList()) {
      archived.add(_requests.remove(n.id)!);
    }
    if (next.today != schedule.today) duties.clear();
    schedule = next;
    for (final row in _rows.values) {
      if (_expires(row, next)) {
        row.phase = row.phase == Phase.serving ? Phase.ended : Phase.expired;
        row.version++;
      }
    }
    for (final m in schedule.pair) {
      _rows.putIfAbsent(m, () => _MealData(m));
    }
  }

  @override
  Future<void> task(Member u, String title, [Task? prior]) async {
    await super.task(u, title, prior);
    if (prior == null) {
      for (final who in Member.values.where((w) => w != u)) {
        _inboxes[who]!.insert(0, Notice('msg${++serial}', '家庭任务', title));
      }
    }
  }

  void _notify(
    String title, {
    Meal? meal,
    String body = '',
    bool cooks = false,
    bool buyers = false,
    String? also,
  }) {
    for (final u in Member.values) {
      if (!cooks && !buyers ||
          cooks && assigned(u, 'chef', meal?.date) ||
          buyers && assigned(u, 'buyer') ||
          u.name == also) {
        _inboxes[u]!.insert(
          0,
          Notice(
            'msg${++serial}',
            title,
            meal == null
                ? body
                : '${meal.date} ${meal.slot.label} ${meal.activity} $body',
            mealId: meal?.name,
          ),
        );
      }
    }
  }

  @override
  Future<void> markRead(Member user, Notice notice) async {
    final list = _inboxes[user]!;
    final i = list.indexWhere((n) => n.id == notice.id);
    if (i >= 0) list[i] = notice.opened();
  }

  @override
  Future<void> setRoles(Member user, Set<String> next) async {
    roles[user] = {...next};
    duties.removeWhere(
      (key, d) => key.$1 == user && !d.temporary && !next.contains(key.$2),
    );
  }

  @override
  Future<void> setDuty(Member user, String role, bool busy) async {
    final date = schedule.today;
    _tick();
    final temporary = !roles[user]!.contains(role);
    if (date != schedule.today || temporary && role != 'chef') {
      throw const TableError('分工已变化，请刷新');
    }
    duties[(user, role)] = (busy: busy, temporary: temporary, version: 1);
  }

  @override
  Future<Meal> reserve(
    Member user,
    String date,
    Slot slot,
    String activity, {
    DateTime? cutoff,
  }) async {
    _tick();
    final m = activity.isEmpty
        ? Meal('$date-${slot.name}', date, slot, cutoff: cutoff)
        : Meal('event-${++serial}', date, slot, activity: activity);
    if (date.compareTo(schedule.today) < 0 ||
        m.regular && schedule.offset(m) < -1 ||
        !m.special &&
            slot.custom &&
            (cutoff == null ||
                !cutoff.isAfter(schedule.now) ||
                dateOf(cutoff) != date)) {
      throw const TableError('该餐已轮出，请改选日期或餐次');
    }
    _rows.putIfAbsent(m, () => _MealData(m));
    return m;
  }

  @override
  Future<void> register(
    Member user,
    Meal m,
    TableState seen,
    Attendance value,
  ) async {
    _tick();
    final r = _rows[m]!;
    if (r.closed || r.version != seen.version) {
      throw const TableError('餐次已变化，请刷新');
    }
    if (r.phase == Phase.serving) {
      r.actual[user] = value;
    } else {
      r.planned[user] = value;
      if (value != Attendance.home) r.orders.remove(user);
      r.revisions[user] = seen.ownVersion + 1;
      _update(r);
    }
    r.version++;
  }

  @override
  Future<void> request(
    Member user,
    Request order, {
    Need? previous,
    bool duplicate = false,
  }) async {
    _tick();
    if (order.due.compareTo(schedule.today) < 0 ||
        order.amount <= 0 ||
        order.title.trim().isEmpty) {
      throw const TableError('请检查物品、数量和截止日期');
    }
    if (previous != null &&
        (previous.owner != user.name ||
            previous.ready ||
            _requests[previous.id]?.version != previous.version)) {
      throw const TableError('仅申请人可修改有效待买订单');
    }
    if (!duplicate &&
        _requests.values.any(
          (n) =>
              n.id != previous?.id &&
              n.ingredient == order.title &&
              ['needed', 'missing'].contains(n.status),
        )) {
      throw const TableError('同名物品已在待买清单中');
    }
    final id = previous?.id ?? 'custom-${++serial}';
    _requests[id] = Need(
      id: id,
      version: (previous?.version ?? 0) + 1,
      demand: "$id-${++serial}",
      amount: order.amount,
      ingredient: order.title,
      unit: order.unit,
      confirmed: true,
      note: order.note,
      due: order.due,
      owner: user.name,
    );
    _notify(
      previous == null ? '新增采购订单' : '采购订单更新',
      body: order.title,
      buyers: true,
    );
  }

  TableState _view(Member user, _MealData row) {
    final editable = [Phase.open, Phase.confirmed].contains(row.phase);
    final chef = assigned(user, 'chef', row.meal.date);
    final open = row.phase == Phase.open;
    return TableState(
      phase: row.phase,
      started: row.started,
      served: row.started != null,
      skipped: Set.unmodifiable(row.skipped),
      names: Map.of(names),
      planned: Map.unmodifiable(row.planned),
      actual: Map.unmodifiable(row.actual),
      version: row.version,
      ownVersion: row.revisions[user] ?? 0,
      orders: {
        for (final e in row.orders.entries) e.key: Map.unmodifiable(e.value),
      },
      idea: row.idea,
      menu: Map.unmodifiable(row.menu),
      recommended: Set.unmodifiable(row.recommended),
      enabled: {
        if (editable && row.planned[user] == Attendance.home) 'submitVotes',
        if (row.meal.special && editable) 'endMeal',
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
      needs: List.unmodifiable(row.needs.values),
      impact:
          row.phase == Phase.confirmed &&
          (row.meal.date != schedule.today ||
              row.meal.regular &&
                  schedule.timing.link &&
                  _rows.values.any(
                    (r) => r.meal.regular && r.phase == Phase.serving,
                  ) ||
              row.orders.values.any(
                (o) => o.keys.any(
                  (k) => !row.menu.containsKey(k) && !row.skipped.contains(k),
                ),
              )),
    );
  }

  @override
  Future<Map<Meal, TableState>> load(Member user) async {
    _tick();
    custom = List.unmodifiable(_requests.values);
    inbox = List.unmodifiable(_inboxes[user]!);
    return _rows.map((m, row) => MapEntry(m, _view(user, row)));
  }

  void _update(_MealData row) {
    final view = _view(Member.chef, row);
    final groups = <(String, String, bool), ({int amount, bool unknown})>{};
    for (final dish in view.dishes.values) {
      if (row.skipped.contains(dish.id)) continue;
      final halves = dish.individual
          ? view.total(dish.id)
          : 2 * row.planned.values.where((a) => a == Attendance.home).length;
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
          if (old?.actor != null) {
            _notify(
              '用量变化，请复核',
              meal: row.meal,
              body: name,
              buyers: true,
              also: old!.actor,
            );
          }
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
            review: old?.actor != null,
            status: old?.status ?? 'needed',
            actor: old?.actor,
            operation: old?.operation,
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
    Set<String>? menuIds,
    Need? item,
    String idea = '',
  }) async {
    _tick();
    final row = _rows[meal]!;
    final current = _view(user, row);
    const stale = TableError('餐次已变化，请刷新后再操作');

    if (action.purchase) {
      final list = item?.due == null ? row.needs : _requests;
      final old = list[item?.id];
      if (old == null ||
          old.version != item?.version ||
          !old.confirmed ||
          old.due == null && row.phase != Phase.confirmed) {
        throw stale;
      }
      if (action == TableAction.undo &&
              (old.actor != user.name || old.operation == null) ||
          action == TableAction.review && !old.review) {
        throw stale;
      }
      final undo = action == TableAction.undo;
      final review = action == TableAction.review;
      final previous = undo ? _prior[old.operation] : old;
      if (previous == null) throw stale;
      final preserve = undo || review;
      final op = 'p${++serial}';
      if (!preserve) _prior[op] = old;
      list[old.id] = Need(
        id: old.id,
        version: old.version + 1,
        demand: old.demand,
        amount: old.amount,
        unit: old.unit,
        ingredient: old.ingredient,
        unknown: old.unknown,
        confirmed: true,
        owner: old.owner,
        due: old.due,
        note: old.note,
        status: preserve
            ? previous.status
            : action == TableAction.buy
            ? 'bought'
            : action.name,
        actor: preserve ? previous.actor : user.name,
        operation: preserve ? previous.operation : op,
        buyer: preserve
            ? previous.buyer
            : action == TableAction.buy
            ? user.name
            : null,
        name: preserve
            ? previous.name
            : action == TableAction.buy
            ? name(user)
            : null,
      );
      if (action == TableAction.missing) {
        _notify(
          '采购缺货',
          meal: old.due == null ? meal : null,
          body: old.ingredient,
          cooks: true,
          also: old.owner,
        );
      }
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
        final added = votes.keys
            .where((id) => !current.mine(user).containsKey(id))
            .toList();
        final extra = added.any(
          (id) => !row.recommended.contains(id) && !row.menu.containsKey(id),
        );
        if (extra ||
            added.isNotEmpty && current.orders.values.every((o) => o.isEmpty)) {
          _notify(
            extra ? '追加待确认菜品' : '有人点餐',
            meal: meal,
            cooks: true,
            buyers: extra,
          );
        }
        row.skipped.removeAll(added);
        row.orders[user] = Map.of(votes);
        row.revisions[user] = current.ownVersion + 1;
      case TableAction.recommend:
        row.recommended = votes.keys.toSet();
      case TableAction.editIdea:
        if (idea.runes.length > 160) throw const TableError('随心菜最多 160 字');
        if (idea.trim().isNotEmpty && row.idea != idea.trim()) {
          _notify('随心菜', meal: meal, cooks: true);
        }
        row.idea = idea.trim();
        if (row.idea.isEmpty) {
          row.author = null;
        } else {
          row.author ??= user;
        }
      case TableAction.confirmMenu:
        final chosen = menuIds ?? current.dishes.keys.toSet();
        current.checkRevisions(recipes, chosen);
        if (!current.dishes.keys.toSet().containsAll(chosen) ||
            chosen.isEmpty && row.idea.isEmpty) {
          throw stale;
        }
        row.skipped
          ..clear()
          ..addAll(current.dishes.keys.where((k) => !chosen.contains(k)));
        row.menu = {for (final id in chosen) id: current.dishes[id]!};
        row.phase = Phase.confirmed;
      case TableAction.cancelMenu:
        row.phase = Phase.open;
        row.menu = {};
        row.skipped.clear();

      case TableAction.serve:
        row.started = schedule.now;
        if (meal.regular) _previous = null;
        if (meal.regular && schedule.timing.link) {
          for (final e in _rows.entries) {
            if (e.key.regular && e.value.phase == Phase.serving) {
              _previous = e.key;
              e.value.phase = Phase.ended;
              e.value.version++;
            }
          }
        }
        row.phase = Phase.serving;
      case TableAction.cancelService:
        row.phase = Phase.confirmed;
        row.actual.clear();
        row.started = null;
        if (meal.regular) {
          if (_previous != null &&
              schedule.offset(_previous!) >= -1 &&
              !_timedOut(_rows[_previous]!, schedule)) {
            _rows[_previous]!.phase = Phase.serving;
            _rows[_previous]!.version++;
          }
          _previous = null;
        }
      case TableAction.endMeal:
        row.phase = Phase.ended;
        if (meal.regular) _previous = null;
      default:
        throw stale;
    }
    const titles = {
      TableAction.confirmMenu: '菜单已确认',
      TableAction.cancelMenu: '取消确认',
      TableAction.serve: '开饭啦',
      TableAction.cancelService: '取消开饭',
    };
    if (titles.containsKey(action)) _notify(titles[action]!, meal: meal);
    row.version++;
    _update(row);
  }

  bool _timedOut(_MealData row, Schedule at) =>
      row.meal.regular &&
      row.started != null &&
      at.timing.auto &&
      !at.now.isBefore(
        row.started!.add(
          Duration(minutes: at.timing.minutes[row.meal.slot.index]),
        ),
      );
  bool _expires(_MealData row, Schedule at) =>
      !row.closed &&
      !row.meal.special &&
      (row.meal.slot.custom
          ? !at.now.isBefore(row.meal.cutoff!)
          : at.offset(row.meal) < -1 || _timedOut(row, at));
  Impact _impact(Timing t) {
    t.validate();
    final next = Schedule(clock(), t);
    final affected = _rows.values.where((r) => _expires(r, next));
    return (
      token:
          '${schedule.timing.fields}/${schedule.timing.minutes}/${t.fields}/${t.minutes}/${next.current}/${affected.map((r) => "${r.meal.name}:${r.version}").join(",")}',
      changes: {
        for (final r in affected)
          r.meal.name: r.phase == Phase.serving ? '结束' : '过期',
      },
    );
  }

  @override
  Future<Impact> preview(Member user, Timing timing) async => _impact(timing);
  @override
  Future<void> applyTime(Member user, Timing timing, String token) async {
    if (_impact(timing).token != token) throw const TableError('影响已变化，请重新预览');
    schedule = Schedule(schedule.now, timing);
    _tick();
  }

  @override
  Future<void> archiveOrder(
    Member user,
    Need item, {
    bool restore = false,
  }) async {
    _tick();
    if (item.owner != user.name) throw const TableError('仅申请人可操作');
    if (restore) {
      if (!archived.any((n) => n.id == item.id && n.version == item.version) ||
          item.due!.compareTo(schedule.today) < 0 ||
          _requests.values.any(
            (n) => !n.ready && n.ingredient == item.ingredient,
          )) {
        throw const TableError('订单已到期、已变更或存在同名待买项');
      }
      archived.removeWhere((n) => n.id == item.id);
      _requests[item.id] = item.transition(item.version + 1);
    } else {
      if (_requests[item.id]?.version != item.version) {
        throw const TableError('订单已变化');
      }
      archived.insert(
        0,
        _requests.remove(item.id)!.transition(item.version + 1),
      );
    }
  }

  @override
  Future<void> merge(Member user, Map<Meal, Need> items) async {
    _tick();
    final versions = <String, int>{};
    if (items.length < 2) throw const TableError('至少选择两餐');
    final first = items.values.first;
    for (final e in items.entries) {
      final r = _rows[e.key], n = r?.needs[e.value.id];
      if (r == null ||
          r.phase != Phase.confirmed ||
          n == null ||
          !n.mergeable ||
          n.demand != e.value.demand ||
          n.version != e.value.version ||
          n.ingredient != first.ingredient ||
          n.unit != first.unit) {
        throw const TableError('来源餐次或需求已变化，请刷新后重试');
      }
    }
    final batch = 'batch-${++serial}';
    for (final e in items.entries) {
      final n = e.value, op = '$batch-${n.id}';
      _prior[op] = n;
      _rows[e.key]!.needs[n.id] = n.transition(
        n.version + 1,
        op: op,
        by: user,
        nickname: name(user),
      );
      versions[n.id] = n.version + 1;
    }
    batches.insert(0, (
      id: batch,
      title: first.ingredient,
      buyer: user,
      versions: versions,
    ));
  }

  @override
  Future<int> reverse(Member user, Batch batch) async {
    _tick();
    if (user != batch.buyer || !batches.contains(batch)) {
      throw const TableError('批次不可撤销');
    }
    var count = 0;
    for (final r in _rows.values.where((r) => r.phase == Phase.confirmed)) {
      for (final n in r.needs.values.toList()) {
        if (batch.versions[n.id] != n.version ||
            n.operation != '${batch.id}-${n.id}') {
          continue;
        }
        r.needs[n.id] = n.transition(
          n.version + 1,
          before: _prior[n.operation]!,
        );
        count++;
      }
    }
    batches.remove(batch);
    return count;
  }

  @override
  void close() {}
}

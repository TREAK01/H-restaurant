import '../domain/table.dart';
import 'examples.dart';
part 'snapshot.dart';

class _MealData {
  _MealData(this.meal);
  final Meal meal;
  final planned = {for (final u in Member.values) u: Attendance.home};
  final actual = <Member, Attendance>{};
  bool get closed => phase == Phase.expired || phase == Phase.ended;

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
    final next = Schedule(clock());
    if (next.today != schedule.today) duties.clear();
    schedule = next;
    for (final row in _rows.values) {
      if (!row.closed &&
          !row.meal.special &&
          (row.meal.slot.custom
              ? !next.now.isBefore(row.meal.cutoff!)
              : schedule.offset(row.meal) < -1)) {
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
  Future<void> request(Member user, Request order) async {
    _tick();
    if (order.due.compareTo(schedule.today) < 0 ||
        order.amount <= 0 ||
        order.title.trim().isEmpty) {
      throw const TableError('请检查物品、数量和截止日期');
    }
    if (_requests.values.any(
      (n) =>
          n.ingredient == order.title &&
          ['needed', 'missing'].contains(n.status),
    )) {
      throw const TableError('同名物品已在待买清单中');
    }
    final id = 'custom-${++serial}';
    _requests[id] = Need(
      id: id,
      version: 1,
      demand: id,
      amount: order.amount,
      ingredient: order.title,
      unit: order.unit,
      confirmed: true,
      note: order.note,
      due: order.due,
      owner: user.name,
    );
    _notify('新增采购订单', body: order.title, buyers: true);
  }

  TableState _view(Member user, _MealData row) {
    final editable = [Phase.open, Phase.confirmed].contains(row.phase);
    final chef = assigned(user, 'chef', row.meal.date);
    final open = row.phase == Phase.open;
    return TableState(
      phase: row.phase,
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
                  _rows.values.any(
                    (r) => r.meal.regular && r.phase == Phase.serving,
                  ) ||
              row.orders.values.any(
                (o) => o.keys.any((k) => !row.menu.containsKey(k)),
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
        current.checkRevisions(recipes);
        if (current.dishes.isEmpty && row.idea.isEmpty) throw stale;
        row.menu = current.dishes;
        row.phase = Phase.confirmed;
      case TableAction.cancelMenu:
        row.phase = Phase.open;
        row.menu = {};

      case TableAction.serve:
        if (meal.regular) {
          _previous = null;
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
        if (meal.regular) {
          if (_previous != null && schedule.offset(_previous!) >= -1) {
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

  @override
  void close() {}
}

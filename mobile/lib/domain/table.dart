import 'recipe.dart';
export 'recipe.dart';

import 'household.dart';
export 'household.dart';

enum Member {
  chef('小林'),
  guest('阿远');

  const Member(this.label);
  final String label;
}

enum Phase {
  open('等待确认'),
  confirmed('菜单已定'),
  serving('用餐中'),
  ended('已结束'),
  expired('已过期');

  const Phase(this.label);
  final String label;
}

class Need {
  const Need({
    this.status = 'needed',
    this.actor,
    this.due,
    this.note = '',
    this.owner,
    required this.id,
    required this.version,
    required this.demand,
    required this.amount,
    required this.ingredient,
    required this.unit,
    required this.confirmed,
    this.unknown = false,
    this.buyer,
    this.name,
    this.review = false,
    this.operation,
  });
  final String status, note;
  final String? actor, due, owner;
  final String id, demand;
  final int version, amount;
  final String ingredient, unit;
  final bool confirmed, unknown;
  final String? buyer, name, operation;
  final bool review;
  bool get ready => status == 'bought' || status == 'available';
  bool get mergeable => confirmed && due == null && !review && !ready;
  Need transition(
    int v, {
    String? op,
    Member? by,
    String? nickname,
    Need? before,
  }) {
    final old = before ?? this;
    return Need(
      id: id,
      version: v,
      demand: demand,
      amount: amount,
      ingredient: ingredient,
      unit: unit,
      confirmed: confirmed,
      unknown: unknown,
      due: due,
      note: note,
      owner: owner,
      status: by == null ? old.status : 'bought',
      operation: op ?? old.operation,
      actor: by?.name ?? old.actor,
      buyer: by?.name ?? old.buyer,
      name: nickname ?? old.name,
      review: old.review,
    );
  }

  String get quantity =>
      amount == 0 ? '适量' : '${decimal(amount)} $unit${unknown ? " + 适量" : ""}';
}

class TableState {
  const TableState({
    this.started,
    this.served = false,
    this.skipped = const {},
    this.names = const {},
    this.planned = const {},
    this.actual = const {},
    this.phase = Phase.open,
    this.version = 1,
    this.ownVersion = 0,
    this.orders = const {},
    this.needs = const [],
    this.enabled = const {},
    this.impact = false,
    this.idea = '',
    this.recommended = const {},
    this.menu = const {},
  });
  final Map<Member, Attendance> planned, actual;
  bool get closed => phase == Phase.ended || phase == Phase.expired;
  Attendance attendance(Member u) => phase == Phase.serving
      ? actual[u] ?? planned[u] ?? Attendance.home
      : planned[u] ?? Attendance.home;
  final Map<Member, String> names;
  final DateTime? started;
  final bool served;
  final Set<String> skipped;
  final Phase phase;
  final int version, ownVersion;
  final Map<Member, Basket> orders;
  final List<Need> needs;
  final Set<String> enabled, recommended;
  final Map<String, Recipe> menu;
  final String idea;
  final bool impact;
  Basket mine(Member user) => orders[user] ?? const {};
  Map<String, Recipe> get dishes => {
    for (final basket in orders.values)
      for (final v in basket.values) v.recipe.id: v.recipe,
    ...menu,
  };
  Map<Member, Serving> votesFor(String id) => {
    for (final e in orders.entries)
      if (e.value.containsKey(id)) e.key: e.value[id]!,
  };
  int total(String id) => votesFor(id).values.fold(0, (n, v) => n + v.halves);
  void checkRevisions(Iterable<Recipe> catalog, [Set<String>? ids]) {
    final current = {for (final r in catalog) r.id: r, ...menu};
    for (final entry in orders.entries) {
      for (final vote in entry.value.values) {
        final r = vote.recipe;
        if (ids != null && !ids.contains(r.id)) continue;
        if (current[r.id]?.revision != r.revision) {
          throw TableError(
            '${r.title}已修订，请${names[entry.key] ?? entry.key.label}在点餐页更新这道菜并重新提交。',
          );
        }
      }
    }
  }

  bool get hasPending =>
      phase == Phase.confirmed &&
      dishes.keys.any((id) => !menu.containsKey(id) && !skipped.contains(id));
}

enum TableAction {
  submitVotes,
  recommend,
  editIdea,
  confirmMenu,
  cancelMenu,
  serve,
  cancelService,
  endMeal,
  missing,
  available,
  buy,
  undo,
  review,
}

abstract class TableStore extends Household {
  List<Recipe> get recipes;

  Future<void> publish(Member user, Recipe recipe);
  Future<Map<Meal, TableState>> load(Member user);
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action, {
    Basket votes = const {},
    Set<String>? menuIds,
    Need? item,
    String idea = "",
  });
  void close();
}

class TableError implements Exception {
  const TableError(this.message);
  final String message;
}

extension PurchaseAction on TableAction {
  bool get purchase => [
    TableAction.buy,
    TableAction.missing,
    TableAction.available,
    TableAction.undo,
    TableAction.review,
  ].contains(this);
}

import 'recipe.dart';
export 'recipe.dart';

enum Meal {
  lunch('今天午餐'),
  dinner('今天晚餐'),
  breakfast('明天早餐');

  const Meal(this.label);
  final String label;
  String caption(bool connected) =>
      connected && this == breakfast ? '今天早餐' : label;
}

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
  final String id, demand;
  final int version, amount;
  final String ingredient, unit;
  final bool confirmed, unknown;
  final String? buyer, name, operation;
  final bool review;
  String get quantity =>
      amount == 0 ? '适量' : '${decimal(amount)} $unit${unknown ? " + 适量" : ""}';
}

class TableState {
  const TableState({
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
  void checkRevisions(Iterable<Recipe> catalog) {
    final current = {for (final r in catalog) r.id: r, ...menu};
    for (final entry in orders.entries) {
      for (final vote in entry.value.values) {
        final r = vote.recipe;
        if (current[r.id]?.revision != r.revision) {
          throw TableError('${r.title}已修订，请${entry.key.label}在点餐页更新这道菜并重新提交。');
        }
      }
    }
  }

  bool get hasPending =>
      phase == Phase.confirmed &&
      dishes.keys.any((id) => !menu.containsKey(id));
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
  buy,
  undo,
  review,
}

abstract interface class TableStore {
  List<Recipe> get recipes;
  List<String> get categories;
  Future<void> publish(Member user, Recipe recipe);
  Future<Map<Meal, TableState>> load(Member user);
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action, {
    Basket votes = const {},
    Need? item,
    String idea = "",
  });
  void close();
}

class TableError implements Exception {
  const TableError(this.message);
  final String message;
}

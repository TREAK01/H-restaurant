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

class Serving {
  const Serving(this.halves, [this.note = '']);
  final int halves;
  final String note;
  @override
  bool operator ==(Object other) =>
      other is Serving && other.halves == halves && other.note == note;
  @override
  int get hashCode => Object.hash(halves, note);
}

class Need {
  const Need({
    required this.id,
    required this.version,
    required this.demand,
    required this.gramsScaled,
    this.buyer,
    this.name,
    this.review = false,
    this.operation,
  });
  final String id, demand;
  final int version, gramsScaled;
  final String? buyer, name, operation;
  final bool review;
  String get quantity =>
      (gramsScaled / 1000).toString().replaceFirst(RegExp(r'\.0$'), '');
}

class TableState {
  const TableState({
    this.phase = Phase.open,
    this.version = 1,
    this.ownVersion = 0,
    this.votes = const {},
    this.need,
    this.enabled = const {},
    this.impact = false,
  });
  final Phase phase;
  final int version, ownVersion;
  final Map<Member, Serving> votes;
  final Need? need;
  final Set<String> enabled;
  final bool impact;
  int get halves => votes.values.fold(0, (n, v) => n + v.halves);
}

enum TableAction {
  submitVotes,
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
  Future<Map<Meal, TableState>> load(Member user);
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action,
    Serving? vote,
  );
  void close();
}

class TableError implements Exception {
  const TableError(this.message);
  final String message;
}

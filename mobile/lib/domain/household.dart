import 'table.dart';

String dateOf(DateTime t) => t.toIso8601String().substring(0, 10);
DateTime chinaNow() => DateTime.now().toUtc().add(const Duration(hours: 8));

class Slot {
  const Slot(this.name, this.label, [this.index = 3]);
  final String name, label;
  final int index;
  static const breakfast = Slot('breakfast', '早餐', 0),
      lunch = Slot('lunch', '午餐', 1),
      dinner = Slot('dinner', '晚餐', 2);
  static const values = [breakfast, lunch, dinner];
  bool get custom => index == 3;
  @override
  bool operator ==(Object other) => other is Slot && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class Task {
  const Task(this.id, this.title, this.author, this.version, this.done);
  final String id, title;
  final Member author;
  final int version;
  final bool done;
  Task toggled() => Task(id, title, author, version + 1, !done);
}

typedef Photo = ({
  String path,
  String meal,
  Member by,
  DateTime taken,
  DateTime expires,
});
const topics = {'meals': '点餐与开饭', 'purchase': '采购', 'tasks': '家庭任务'};
const modes = {'normal': '正常', 'quiet': '静默', 'inbox': '仅站内'};

enum Dictionary {
  categories('菜品分类'),
  units('计量单位'),
  slots('餐次类型');

  const Dictionary(this.label);
  final String label;
}

enum Attendance {
  home('在家吃'),
  away('不在家吃'),
  pending('待确定');

  const Attendance(this.label);
  final String label;
}

class Meal {
  const Meal(
    this.name,
    this.date,
    this.slot, {
    this.activity = '',
    this.cutoff,
  });
  final String name, date, activity;
  final Slot slot;
  final DateTime? cutoff;
  bool get regular => !special && !slot.custom;
  bool get special => activity.isNotEmpty;
  String caption(DateTime now) {
    final day = date == dateOf(now)
        ? '今天'
        : date == dateOf(now.add(const Duration(days: 1)))
        ? '明天'
        : date;
    return '$day${slot.label}${special ? " · $activity" : ""}';
  }

  @override
  bool operator ==(Object other) => other is Meal && name == other.name;
  @override
  int get hashCode => name.hashCode;
}

class Schedule {
  Schedule(this.now);
  final DateTime now;
  String get today => dateOf(now);
  int index(String date, Slot slot) =>
      DateTime.parse('${date}T00:00:00Z').millisecondsSinceEpoch ~/
          86400000 *
          3 +
      slot.index;
  int get current =>
      index(today, Slot.breakfast) +
      (now.hour < 12
          ? 1
          : now.hour < 18
          ? 2
          : 3);
  int offset(Meal m) => index(m.date, m.slot) - current;
  bool visible(Meal m) => m.regular && offset(m) >= -1 && offset(m) <= 0;
  Meal daily(String date, Slot slot) => Meal('$date-${slot.name}', date, slot);
  List<Meal> get pair => [
    for (final date in [today, dateOf(now.add(const Duration(days: 1)))])
      for (final slot in Slot.values)
        if (visible(daily(date, slot))) daily(date, slot),
  ];
}

class Notice {
  const Notice(
    this.id,
    this.title,
    this.body, {
    this.mealId,
    this.read = false,
  });
  final String id, title, body;
  final String? mealId;
  final bool read;
  Notice opened() => Notice(id, title, body, mealId: mealId, read: true);
}

typedef Duty = ({bool busy, bool temporary, int version});
typedef Request = ({
  String title,
  int amount,
  String unit,
  String due,
  String note,
});

abstract class Household {
  late Schedule schedule;
  final names = {for (final u in Member.values) u: u.label};
  final diets = {for (final u in Member.values) u: <String>[]};
  final avatars = <Member, String>{};
  final photos = <Photo>[];
  final tasks = <Task>[];
  final preferences = {for (final u in Member.values) u: <String, String>{}};
  final slots = [...Slot.values];
  final units = ['g', 'kg', 'ml', 'l'];
  List<String> get categories;
  String name(Member u) => names[u]!;
  List<String> options(Dictionary kind) => switch (kind) {
    Dictionary.categories => categories,
    Dictionary.units => units,
    Dictionary.slots => slots.map((v) => v.label).toList(),
  };
  String warning(Recipe r) => [
    for (final u in Member.values)
      for (final k in diets[u]!)
        if (r.matches(k)) '${name(u)} · $k',
  ].join('、');
  Future<void> saveProfile(
    Member u,
    String nickname,
    List<String> keywords,
  ) async {
    names[u] = nickname;
    diets[u] = keywords;
  }

  Future<void> setMode(Member u, String topic, String mode) async {
    preferences[u]![topic] = mode;
  }

  Future<void> task(Member u, String title, [Task? prior]) async {
    if (prior == null) {
      tasks.insert(0, Task('t${tasks.length}', title, u, 1, false));
    } else {
      final i = tasks.indexWhere(
        (t) => t.id == prior.id && t.version == prior.version,
      );
      if (i < 0) throw const TableError('任务已更新，请刷新');
      tasks[i] = prior.toggled();
    }
  }

  Future<void> addOption(Member u, Dictionary kind, String label) async {
    if (label.isEmpty || options(kind).contains(label)) {
      throw const TableError('名称为空或已存在');
    }
    if (kind == Dictionary.slots) {
      slots.add(Slot('custom-${slots.length}', label));
    } else {
      options(kind).add(label);
    }
  }

  Map<Member, Set<String>> roles = {
    Member.chef: {'chef'},
    Member.guest: {'buyer'},
  };
  Map<(Member, String), Duty> duties = {};
  List<Need> custom = [];
  List<Notice> inbox = [];
  bool assigned(Member u, String role, [String? date]) =>
      roles[u]!.contains(role) ||
      (date == null || date == schedule.today) &&
          duties[(u, role)]?.temporary == true;
  Future<Meal> reserve(
    Member user,
    String date,
    Slot slot,
    String activity, {
    DateTime? cutoff,
  });
  Future<void> register(Member user, Meal m, TableState seen, Attendance value);
  Future<void> setDuty(Member user, String role, bool busy);
  Future<void> setRoles(Member user, Set<String> roles);
  Future<void> request(Member user, Request order);
  Future<void> markRead(Member user, Notice notice);
}

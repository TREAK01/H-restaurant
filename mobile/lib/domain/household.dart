import 'table.dart';

String dateOf(DateTime t) => t.toIso8601String().substring(0, 10);
DateTime chinaNow() => DateTime.now().toUtc().add(const Duration(hours: 8));

enum Slot {
  breakfast('早餐'),
  lunch('午餐'),
  dinner('晚餐');

  const Slot(this.label);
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
  const Meal(this.name, this.date, this.slot, {this.activity = ''});
  final String name, date, activity;
  final Slot slot;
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
  bool visible(Meal m) => !m.special && offset(m) >= -1 && offset(m) <= 0;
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
  Future<Meal> reserve(Member user, String date, Slot slot, String activity);
  Future<void> register(Member user, Meal m, TableState seen, Attendance value);
  Future<void> setDuty(Member user, String role, bool busy);
  Future<void> setRoles(Member user, Set<String> roles);
  Future<void> request(Member user, Request order);
  Future<void> markRead(Member user, Notice notice);
}

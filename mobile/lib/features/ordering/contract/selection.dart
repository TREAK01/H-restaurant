enum Destination {
  hall('大厅'),
  order('点餐'),
  kitchen('厨房'),
  purchase('采购'),
  profile('我的');

  const Destination(this.label);
  final String label;
}

// Local preview IDs only. Server meals will be indexed by meal_id.
enum Meal {
  lunch('今天午餐'),
  dinner('今天晚餐'),
  breakfast('明天早餐');

  const Meal(this.label);
  final String label;
}

enum ExitDecision { keep, discard, cancel }

typedef RouteIntent = ({Destination page, Meal? meal});

class Selection {
  const Selection({required this.halves, this.added});
  final int halves;
  final int? added;
  String get amount => format(halves);
  static String format(int value) =>
      value.isEven ? '${value ~/ 2}' : '${value / 2}';
}

import '../../../domain/table.dart';
export '../../../domain/table.dart';

enum Destination {
  hall('大厅'),
  order('点餐'),
  kitchen('厨房'),
  purchase('采购'),
  profile('我的');

  const Destination(this.label);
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

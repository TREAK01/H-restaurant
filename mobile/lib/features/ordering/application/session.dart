import '../contract/selection.dart';

class PreviewSession {
  Destination _page = Destination.hall;
  Destination get page => _page;
  final _meals = {
    Destination.order: Meal.breakfast,
    Destination.kitchen: Meal.dinner,
    Destination.purchase: Meal.dinner,
  };
  final _amounts = <Meal, int>{};
  final _drafts = <Meal, int>{};

  Meal? get meal => _meals[page];
  Selection get selection =>
      Selection(halves: _amounts[meal] ?? 2, added: _drafts[meal]);
  bool requiresDecision(RouteIntent to) =>
      page == Destination.order &&
      _drafts.containsKey(meal) &&
      (to.page != page || to.meal != null && to.meal != meal);

  void visit(RouteIntent to, {ExitDecision? decision}) {
    if (requiresDecision(to)) {
      if (decision == null || decision == ExitDecision.cancel) return;
      if (decision == ExitDecision.discard) {
        _drafts.remove(meal);
        _amounts.remove(meal);
      }
    }
    _page = to.page;
    if (to.meal != null && _meals.containsKey(page)) _meals[page] = to.meal!;
  }

  void adjust(int delta) {
    if (page != Destination.order) return;
    final next = selection.halves + delta;
    if (next > 0) _amounts[meal!] = next;
  }

  void add() {
    if (page == Destination.order) _drafts[meal!] = selection.halves;
  }

  void remove() => _drafts.remove(meal);
}

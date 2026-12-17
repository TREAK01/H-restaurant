import '../domain/table.dart';

class _MealData {
  Phase phase = Phase.open;
  int version = 1;
  final votes = <Member, Serving>{};
  final revisions = <Member, int>{};
  final purchases = <bool, Need>{};
}

class LocalTable implements TableStore {
  final _rows = {for (final key in Meal.values) key: _MealData()};
  Meal? _previous;
  LocalTable() {
    _rows[Meal.dinner]!
      ..phase = Phase.serving
      ..votes[Member.guest] = const Serving(2);
  }

  @override
  Future<Map<Meal, TableState>> load(Member user) async => _rows.map((
    meal,
    row,
  ) {
    final editable = [Phase.open, Phase.confirmed].contains(row.phase);
    final chef = user == Member.chef;
    final enabled = <String>{
      if (editable) 'submitVotes',
      if (chef && row.phase == Phase.open) 'confirmMenu',
      if (chef && row.phase == Phase.confirmed) ...['serve', 'cancelMenu'],
      if (row.phase == Phase.serving) ...['endMeal', if (chef) 'cancelService'],
    };
    final impact =
        row.phase == Phase.confirmed &&
        _rows.values.any((r) => r.phase == Phase.serving);
    return MapEntry(
      meal,
      TableState(
        phase: row.phase,
        version: row.version,
        ownVersion: row.revisions[user] ?? 0,
        votes: Map.unmodifiable(row.votes),
        enabled: enabled,
        need: editable ? row.purchases[row.phase == Phase.confirmed] : null,
        impact: impact,
      ),
    );
  });

  void _update(Meal meal, _MealData row) {
    final confirmed = row.phase == Phase.confirmed;
    final amount = row.votes.values.fold(0, (n, v) => n + v.halves) * 37500;
    final old = row.purchases[confirmed];
    if (amount == 0) {
      row.purchases.remove(confirmed);
      return;
    }
    if (old?.gramsScaled == amount) return;
    row.purchases[confirmed] = Need(
      id: meal.name,
      version: row.version,
      demand: 'd${row.version}',
      gramsScaled: amount,
      buyer: old?.buyer,
      name: old?.name,
      operation: old?.operation,
      review: old?.buyer != null,
    );
  }

  @override
  Future<void> write(
    Member user,
    Meal meal,
    TableState seen,
    TableAction action,
    Serving? vote,
  ) async {
    final row = _rows[meal]!;
    final current = (await load(user))[meal]!;
    const stale = TableError('餐次已变化，请刷新后再操作');
    if (action == TableAction.buy ||
        action == TableAction.undo ||
        action == TableAction.review) {
      final old = current.need;
      if (old == null ||
          old.version != seen.need?.version ||
          row.phase != Phase.confirmed) {
        throw stale;
      }
      if (action == TableAction.buy && old.buyer != null ||
          action == TableAction.undo && old.buyer != user.name ||
          action == TableAction.review && !old.review) {
        throw stale;
      }
      row.purchases[true] = Need(
        id: old.id,
        version: old.version + 1,
        demand: old.demand,
        gramsScaled: old.gramsScaled,
        buyer: action == TableAction.undo
            ? null
            : action == TableAction.review
            ? old.buyer
            : user.name,
        name: action == TableAction.undo
            ? null
            : action == TableAction.review
            ? old.name
            : user.label,
      );
      return;
    }
    if (!current.enabled.contains(action.name)) throw stale;
    if (action == TableAction.submitVotes) {
      if (seen.ownVersion != current.ownVersion) throw stale;
      if (vote == null) {
        row.votes.remove(user);
      } else {
        row.votes[user] = vote;
      }
      row.revisions[user] = current.ownVersion + 1;
    } else {
      if (row.version != seen.version) throw stale;
      switch (action) {
        case TableAction.confirmMenu:
          if (row.votes.isEmpty) throw const TableError('请先点菜');
          row.phase = Phase.confirmed;
        case TableAction.cancelMenu:
          row.phase = Phase.open;
        case TableAction.serve:
          _previous = null;
          for (final entry in _rows.entries) {
            if (entry.value.phase == Phase.serving) {
              _previous = entry.key;
              entry.value
                ..phase = Phase.ended
                ..version += 1;
            }
          }
          row.phase = Phase.serving;
        case TableAction.cancelService:
          row.phase = Phase.confirmed;
          if (_previous != null) {
            _rows[_previous]!
              ..phase = Phase.serving
              ..version += 1;
          }
          _previous = null;
        case TableAction.endMeal:
          row.phase = Phase.ended;
          _previous = null;
        default:
          throw stale;
      }
    }
    row.version++;
    if (row.phase == Phase.open || row.phase == Phase.confirmed) {
      _update(meal, row);
    }
  }

  @override
  void close() {}
}

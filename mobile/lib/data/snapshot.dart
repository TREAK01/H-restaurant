part of 'local_table.dart';

Map<String, dynamic> _recipe(Recipe r) => {
  'id': r.id,
  'rev': r.revision,
  'image': r.image,
  'title': r.title,
  'cat': r.category,
  'individual': r.individual,
  'steps': r.instructions,
  'notes': r.notes,
  'version': r.version,
  'parts': [
    for (final p in r.parts)
      {
        'name': p.name,
        'amount': p.amount,
        'unit': p.unit,
        'spice': p.seasoning,
      },
  ],
};
Recipe _readRecipe(dynamic r) => Recipe(
  r['id'],
  r['rev'],
  r['title'],
  r['cat'],
  [
    for (final p in r['parts'])
      Part(p['name'], p['amount'], unit: p['unit'], seasoning: p['spice']),
  ],
  individual: r['individual'],
  image: r['image'],
  instructions: r['steps'],
  notes: r['notes'],
  version: r['version'],
);
List encodeBasket(Basket b) => [
  for (final v in b.values)
    {'recipe': _recipe(v.recipe), 'halves': v.halves, 'note': v.note},
];
Basket decodeBasket(dynamic data) => {
  for (final v in data)
    v['recipe']['id']: Serving(
      _readRecipe(v['recipe']),
      v['halves'],
      v['note'],
    ),
};
Map _need(Need n) => {
  'id': n.id,
  'v': n.version,
  'd': n.demand,
  'q': n.amount,
  'ingredient': n.ingredient,
  'unit': n.unit,
  'confirmed': n.confirmed,
  'unknown': n.unknown,
  'buyer': n.buyer,
  'name': n.name,
  'review': n.review,
  'op': n.operation,
  'status': n.status,
  'actor': n.actor,
  'due': n.due,
  'note': n.note,
  'owner': n.owner,
};
Need _readNeed(dynamic n) => Need(
  id: n['id'],
  version: n['v'],
  demand: n['d'],
  amount: n['q'],
  ingredient: n['ingredient'],
  unit: n['unit'],
  confirmed: n['confirmed'],
  unknown: n['unknown'],
  buyer: n['buyer'],
  name: n['name'],
  review: n['review'],
  operation: n['op'],
  status: n['status'],
  actor: n['actor'],
  due: n['due'],
  note: n['note'],
  owner: n['owner'],
);

extension Snapshot on LocalTable {
  Map<String, dynamic> snapshot() => {
    'schema': 1,
    'serial': serial,
    'today': schedule.today,
    'previous': _previous?.name,
    'timing': {...schedule.timing.fields, 'minutes': schedule.timing.minutes},
    'archived': archived.map(_need).toList(),
    'batches': [
      for (final b in batches)
        {
          'id': b.id,
          'title': b.title,
          'buyer': b.buyer.name,
          'versions': b.versions,
        },
    ],
    'categories': categories,
    'units': units,
    'slots': [
      for (final t in slots.where((t) => t.custom))
        {'id': t.name, 'label': t.label},
    ],
    'members': {
      for (final u in Member.values)
        u.name: {
          'nickname': names[u],
          'favorites': favorites[u]!.toList(),
          'keywords': diets[u],
          'avatar': avatars[u],
          'prefs': preferences[u],
          'roles': roles[u]!.toList(),
          'inbox': [
            for (final n in _inboxes[u]!)
              {
                'id': n.id,
                'body': n.body,
                'title': n.title,
                'meal': n.mealId,
                'read': n.read,
              },
          ],
        },
    },
    'photos': [
      for (final p in photos)
        {
          'path': p.path,
          'meal': p.meal,
          'by': p.by.name,
          'taken': p.taken.toIso8601String(),
          'expires': p.expires.toIso8601String(),
        },
    ],
    'work': [
      for (final d in duties.entries)
        {
          'u': d.key.$1.name,
          'role': d.key.$2,
          'busy': d.value.busy,
          'temp': d.value.temporary,
        },
    ],
    'tasks': [
      for (final t in tasks)
        {
          'id': t.id,
          'title': t.title,
          'author': t.author.name,
          'version': t.version,
          'done': t.done,
        },
    ],
    'catalog': _catalog.values.map(_recipe).toList(),
    'requests': _requests.values.map(_need).toList(),
    'prior': _prior.map((k, v) => MapEntry(k, _need(v))),
    'rows': [
      for (final r in _rows.values)
        {
          'id': r.meal.name,
          'date': r.meal.date,
          'slot': r.meal.slot.name,
          'activity': r.meal.activity,
          'cutoff': r.meal.cutoff?.toIso8601String(),
          'phase': r.phase.name,
          'started': r.started?.toIso8601String(),
          'skipped': r.skipped.toList(),
          'version': r.version,
          'idea': r.idea,
          'author': r.author?.name,
          'recommended': r.recommended.toList(),
          'menu': r.menu.values.map(_recipe).toList(),
          'needs': r.needs.values.map(_need).toList(),
          'persons': {
            for (final u in Member.values)
              u.name: {
                'planned': r.planned[u]!.name,
                'actual': r.actual[u]?.name,
                'v': r.revisions[u],
                'votes': r.orders[u] == null
                    ? null
                    : encodeBasket(r.orders[u]!),
              },
          },
        },
    ],
  };

  void restore(Map<String, dynamic> data) {
    if (data['schema'] != 1) throw const FormatException('存档版本不兼容');
    Member member(String id) => Member.values.byName(id);
    serial = data['serial'];
    if (data['timing'] != null) {
      schedule = Schedule(clock(), Timing.read(data['timing']));
    }
    for (final n in data['archived'] ?? []) {
      archived.add(_readNeed(n));
    }
    for (final b in data['batches'] ?? []) {
      batches.add((
        id: b['id'],
        title: b['title'],
        buyer: member(b['buyer']),
        versions: Map<String, int>.from(b['versions']),
      ));
    }
    categories
      ..clear()
      ..addAll(List<String>.from(data['categories']));
    units
      ..clear()
      ..addAll(List<String>.from(data['units']));
    slots
      ..clear()
      ..addAll(Slot.values)
      ..addAll([for (final t in data['slots']) Slot(t['id'], t['label'])]);
    for (final u in Member.values) {
      final m = data['members'][u.name];
      names[u] = m['nickname'];
      favorites[u] = Set<String>.from(m['favorites'] ?? []);
      diets[u] = List<String>.from(m['keywords']);
      preferences[u] = Map<String, String>.from(m['prefs']);
      roles[u] = Set<String>.from(m['roles']);
      if (m['avatar'] != null) avatars[u] = m['avatar'];
      _inboxes[u] = [
        for (final n in m['inbox'])
          Notice(
            n['id'],
            n['title'],
            n['body'],
            mealId: n['meal'],
            read: n['read'],
          ),
      ];
    }
    for (final p in data['photos']) {
      photos.add((
        path: p['path'] as String,
        meal: p['meal'] as String,
        by: member(p['by']),
        taken: DateTime.parse(p['taken']),
        expires: DateTime.parse(p['expires']),
      ));
    }
    if (data['today'] == schedule.today) {
      for (final d in data['work']) {
        duties[(member(d['u']), d['role'])] = (
          busy: d['busy'],
          temporary: d['temp'],
          version: 1,
        );
      }
    }
    for (final t in data['tasks']) {
      tasks.add(
        Task(t['id'], t['title'], member(t['author']), t['version'], t['done']),
      );
    }
    _catalog.clear();
    for (final v in data['catalog']) {
      _catalog[v['id']] = _readRecipe(v);
    }
    for (final n in data['requests']) {
      _requests[n['id']] = _readNeed(n);
    }
    for (final k in data['prior'].keys) {
      _prior[k] = _readNeed(data['prior'][k]);
    }
    _rows.clear();
    for (final r in data['rows']) {
      final m = Meal(
        r['id'],
        r['date'],
        slots.firstWhere((v) => v.name == r['slot']),
        activity: r['activity'],
        cutoff: r['cutoff'] == null ? null : DateTime.parse(r['cutoff']),
      );
      if (m.name == data['previous']) _previous = m;
      final row = _MealData(m)
        ..phase = Phase.values.byName(r['phase'])
        ..version = r['version']
        ..idea = r['idea']
        ..recommended = Set<String>.from(r['recommended']);
      if (r['author'] != null) row.author = member(r['author']);
      for (final v in r['menu']) {
        row.menu[v['id']] = _readRecipe(v);
      }
      for (final n in r['needs']) {
        row.needs[n['id']] = _readNeed(n);
      }
      for (final u in Member.values) {
        final p = r['persons'][u.name];
        row.planned[u] = Attendance.values.byName(p['planned']);
        if (p['actual'] != null) {
          row.actual[u] = Attendance.values.byName(p['actual']);
        }
        if (p['v'] != null) row.revisions[u] = p['v'];
        if (p['votes'] != null) row.orders[u] = decodeBasket(p['votes']);
      }
      row.skipped.addAll(List<String>.from(r['skipped'] ?? []));
      if (r['started'] != null) {
        row.started = DateTime.parse(r['started']);
      } else if (row.phase == Phase.serving) {
        row.started = clock();
      }
      _rows[m] = row;
    }
    _tick();
  }
}

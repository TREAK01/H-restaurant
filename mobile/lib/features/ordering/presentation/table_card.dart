import '../../../app/pictures.dart';

import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';

String tally(Recipe r, TableState row) =>
    '${row.votesFor(r.id).length} 票${r.individual ? " · 共 ${Selection.format(row.total(r.id))} 份" : ""}';
String glyph(Recipe r) =>
    const {
      'rice': '🍚',
      'tomato': '🍳',
      'milk': '🥛',
      'greens': '🥬',
      'porridge': '🥣',
      'noodle': '🍜',
      'chicken': '🍗',
      'soup': '🍲',
    }[r.id] ??
    '🍽️';
List<Widget> comments(TableState row, String id) => [
  for (final e in row.votesFor(id).entries) ...[
    Text(
      '${row.names[e.key] ?? e.key.label}${e.value.recipe.individual ? " · ${Selection.format(e.value.halves)} 份" : ""}',
    ),
    if (e.value.note.isNotEmpty) Text(e.value.note),
  ],
];
void details(BuildContext context, Recipe r, TableState row) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text('${glyph(r)}  ${r.title}'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pictures.show(ctx, r.image, const SizedBox.shrink()),
          Text('${r.category} · ${r.individual ? "按份" : "共享菜"}'),
          for (final seasoning in [false, true])
            if (r.parts.any((p) => p.seasoning == seasoning)) ...[
              const Divider(),
              Text(
                seasoning ? '调味料 · 不计入采购' : '食材 · 每人份',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              for (final p in r.parts.where((p) => p.seasoning == seasoning))
                Text('${p.name}  ${p.label}'),
            ],
          if (r.instructions.isNotEmpty) ...[
            const Divider(),
            Text('做法\n${r.instructions}'),
          ],
          if (r.notes.isNotEmpty) Text('提醒 · ${r.notes}'),
          if (row.votesFor(r.id).isNotEmpty) ...[
            const Divider(),
            Text(tally(r, row)),
            ...comments(row, r.id),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

class TableCard extends StatelessWidget {
  const TableCard({
    super.key,
    required this.label,
    required this.row,
    required this.footer,
  });
  final String label;
  final TableState row;
  final Widget footer;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$label · ${row.phase.label}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (row.idea.isNotEmpty) Text('随心菜 · ${row.idea}'),
          if (row.dishes.isEmpty && row.idea.isEmpty) const Text('还没有人点菜'),
          for (final r in row.dishes.values) ...[
            const Divider(),
            InkWell(
              onTap: () => details(context, r, row),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${glyph(r)}  ${r.title}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(tally(r, row)),
                  if (row.phase != Phase.open && !row.menu.containsKey(r.id))
                    Text(
                      row.phase == Phase.confirmed &&
                              !row.skipped.contains(r.id)
                          ? '待确认'
                          : '未入选',
                    ),
                  ...comments(row, r.id),
                ],
              ),
            ),
          ],
          footer,
        ],
      ),
    ),
  );
}

import '../../../design/plate.dart';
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
    this.embedded = false,
    this.header,
    required this.label,
    required this.row,
    required this.footer,
  });
  final bool embedded;
  final Widget? header;
  final String label;
  final TableState row;
  final Widget footer;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: row.phase == Phase.serving
                ? c.primaryContainer
                : c.secondaryContainer,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Icon(
                row.phase == Phase.serving
                    ? Icons.local_fire_department_outlined
                    : Icons.restaurant_outlined,
                color: row.phase == Phase.serving ? c.primary : c.secondary,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$label · ${row.phase.label}',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
        if (header != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: header),
        if (row.idea.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('随心菜 · ${row.idea}'),
          ),
        if (row.dishes.isEmpty && row.idea.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('还没有人点菜', style: TextStyle(color: c.onSurfaceVariant)),
          ),
        for (final r in row.dishes.values) ...[
          const Divider(),
          InkWell(
            onTap: () => details(context, r, row),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Pictures.show(
                  context,
                  r.image,
                  Plate(r.id, width: 56),
                  size: 52,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        tally(r, row),
                        style: TextStyle(
                          color: c.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (row.phase != Phase.open &&
                          !row.menu.containsKey(r.id))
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
            ),
          ),
        ],
        footer,
      ],
    );
    return embedded
        ? body
        : Card(
            child: Padding(padding: const EdgeInsets.all(14), child: body),
          );
  }
}

import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';

class TableCard extends StatelessWidget {
  const TableCard({
    super.key,
    required this.label,
    required this.row,
    this.footer,
  });
  final String label;
  final TableState row;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$label · ${row.phase.label}',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),
            if (row.votes.isEmpty)
              const Text('还没有家人点菜')
            else ...[
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  CircleAvatar(
                    backgroundColor: theme.colorScheme.secondaryContainer,
                    child: const Icon(Icons.rice_bowl_outlined),
                  ),
                  Text('白米饭', style: theme.textTheme.titleLarge),
                  Text(
                    '${row.votes.length} 票 · 共 ${Selection.format(row.halves)} 份',
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
              for (final e in row.votes.entries) ...[
                const Divider(height: 24),
                Text(
                  '${e.key.label}  ·  ${Selection.format(e.value.halves)} 份',
                  style: theme.textTheme.titleMedium,
                ),
                if (e.value.note.isNotEmpty) Text(e.value.note),
              ],
            ],
            if (footer != null) ...[const SizedBox(height: 12), footer!],
          ],
        ),
      ),
    );
  }
}

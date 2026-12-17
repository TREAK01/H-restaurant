import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.value,
    required this.adjust,
    required this.add,
    required this.remove,
  });
  final Selection value;
  final ValueChanged<int> adjust;
  final VoidCallback add, remove;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  child: const Icon(Icons.rice_bowl_outlined),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('白米饭', style: theme.textTheme.titleLarge)),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                IconButton(
                  tooltip: '减少半份',
                  onPressed: value.halves > 1 ? () => adjust(-1) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('${value.amount} 份', style: theme.textTheme.titleMedium),
                IconButton(
                  tooltip: '增加半份',
                  onPressed: () => adjust(1),
                  icon: const Icon(Icons.add_circle_outline),
                ),
                FilledButton.icon(
                  onPressed: add,
                  icon: const Icon(Icons.add),
                  label: Text(value.added == null ? '加入' : '更新'),
                ),
              ],
            ),
            if (value.added case final amount?) ...[
              const Divider(),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '我点的菜 · ${Selection.format(amount)} 份',
                    style: theme.textTheme.titleMedium,
                  ),
                  TextButton(onPressed: remove, child: const Text('移除')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

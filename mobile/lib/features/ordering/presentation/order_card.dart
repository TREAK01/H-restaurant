import '../../../design/plate.dart';
import '../../../design/theme.dart';
import '../../../app/pictures.dart';

import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';
import '../application/session.dart';
import 'table_card.dart';

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.r,
    required this.row,
    required this.session,
    required this.edit,
  });
  final Recipe r;
  final TableState row;
  final PreviewSession session;
  final VoidCallback edit;
  @override
  Widget build(BuildContext context) {
    final id = r.id;
    final chosen = session.selected[id];
    final added =
        chosen != null &&
        chosen.halves == session.halves(r) &&
        chosen.recipe.revision == r.revision;
    final hot = row.recommended.contains(id);
    final colors = Theme.of(context).colorScheme;
    Widget button(
      String title,
      IconData icon,
      VoidCallback action,
      String key,
    ) => IconButton(
      key: Key('$key-$id'),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 35, height: 40),
      tooltip: title,
      onPressed: action,
      icon: Icon(icon, size: 21),
    );
    return Card(
      margin: EdgeInsets.zero,
      color: chosen != null
          ? colors.secondaryContainer
          : colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => details(context, r, row),
        onLongPress: edit,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SizedBox(
                height: 70,
                width: double.infinity,
                child: Stack(
                  alignment: const Alignment(-.45, 0),
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: hot
                              ? colors.primaryContainer
                              : colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    Pictures.show(
                      context,
                      r.image,
                      Plate(id, width: 74),
                      size: 70,
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Material(
                        color: colors.surface.withValues(alpha: .94),
                        shape: const CircleBorder(),
                        child: button(
                          session.house.favorites[session.user]!.contains(id)
                              ? '取消收藏'
                              : '收藏菜谱',
                          session.house.favorites[session.user]!.contains(id)
                              ? Icons.favorite
                              : Icons.favorite_border,
                          () => session.change(
                            (h) => h.favorite(
                              session.user,
                              id,
                              !h.favorites[session.user]!.contains(id),
                            ),
                          ),
                          'fav',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                r.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '${hot ? "推荐 · " : ""}${row.votesFor(id).length} 票',
                style: TextStyle(color: colors.primary),
              ),
              if (r.individual)
                FittedBox(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      button(
                        '减少半份',
                        Icons.remove,
                        () => session.adjust(r, -1),
                        'dec',
                      ),
                      Text('${Selection.format(session.halves(r))} 份'),
                      button(
                        '增加半份',
                        Icons.add,
                        () => session.adjust(r, 1),
                        'inc',
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(height: 40, child: Center(child: Text('共享菜'))),
              FilledButton(
                key: Key('add-$id'),
                onPressed: () => session.add(r),
                style: FilledButton.styleFrom(
                  backgroundColor: added ? colors.secondary : colors.primary,
                  foregroundColor: added
                      ? colors.onSecondary
                      : colors.onPrimary,
                  minimumSize: const Size(106, 39),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: AnimatedSwitcher(
                  duration: motion(context, 220),
                  child: Text(
                    added
                        ? '✓ 已点'
                        : chosen == null
                        ? '＋ 加入'
                        : '＋ 更新',
                    key: ValueKey(added),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

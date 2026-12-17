import 'package:material_ui/material_ui.dart';

import '../features/ordering/application/session.dart';
import '../features/ordering/contract/selection.dart';

Future<bool> ask(BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认'),
          ),
        ],
      ),
    ) ??
    false;

Widget finalDishes(PreviewSession s, Meal m) {
  final row = s.rows[m]!;
  final ids = s.menuFor(m);
  return Card(
    child: Column(
      children: [
        ListTile(
          title: Text('最终菜单 · 已选 ${ids.length} 道'),
          subtitle: Text(row.idea.isEmpty ? '取消勾选的菜会保留投票，不计入采购。' : '随心菜会一同确认。'),
        ),
        for (final r in row.dishes.values)
          CheckboxListTile(
            key: ValueKey('menu-${r.id}'),
            title: Text(r.title),
            value: ids.contains(r.id),
            onChanged: (v) => s.selectDish(m, r.id, v!),
          ),
      ],
    ),
  );
}

Widget reusePanel(BuildContext context, PreviewSession s, Meal m) {
  final targets = [
    if (s.next != null) s.next!,
    ...s.active.where((t) => t != s.next),
  ];
  Future<void> choose(bool recommend) async {
    final possible = targets.where(
      (t) =>
          s.rows[t]!.enabled.contains(recommend ? 'recommend' : 'submitVotes'),
    );
    final dest = await showDialog<Meal>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(recommend ? '替换目标餐次的厨师推荐' : '合入点餐草稿，不会提交'),
        children: [
          if (possible.isEmpty) const ListTile(title: Text('没有可用的目标餐次')),
          for (final t in possible)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Text(s.label(t)),
            ),
        ],
      ),
    );
    if (dest != null && context.mounted) {
      await s.reuse(m, dest, recommend: recommend);
    }
  }

  return Wrap(
    children: [
      TextButton(onPressed: () => choose(false), child: const Text('再次点菜')),
      if (targets.any((t) => s.rows[t]!.enabled.contains('recommend')))
        TextButton(onPressed: () => choose(true), child: const Text('复制为推荐')),
    ],
  );
}

String minutesLabel(int n) =>
    '${(n ~/ 60).toString().padLeft(2, "0")}:${(n % 60).toString().padLeft(2, "0")}';
Future<void> timingDialog(BuildContext context, PreviewSession s) async {
  final old = s.schedule.timing;
  final cuts = [old.lunch, old.dinner];
  final durations = [...old.minutes];
  bool auto = old.auto, link = old.link, waiting = false;
  String error = '';
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        scrollable: true,
        title: const Text('家庭用餐时间'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('按北京时间切换。关闭自动结束仍会轮换日常两餐。'),
            for (final i in [0, 1])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(i == 0 ? '开始预订晚餐' : '开始预订明早'),
                subtitle: Text(minutesLabel(cuts[i])),
                trailing: const Icon(Icons.schedule),
                onTap: () async {
                  final t = await showTimePicker(
                    context: c,
                    initialTime: TimeOfDay(
                      hour: cuts[i] ~/ 60,
                      minute: cuts[i] % 60,
                    ),
                    helpText: '设置切换时间',
                    cancelText: '取消',
                    confirmText: '确定',
                  );
                  if (t != null && c.mounted) {
                    update(() => cuts[i] = t.hour * 60 + t.minute);
                  }
                },
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('按用餐时长结束'),
              value: auto,
              onChanged: (v) => update(() => auto = v),
            ),
            if (auto && !s.connected)
              for (final slot in Slot.values)
                TextFormField(
                  initialValue: durations[slot.index].toString(),
                  decoration: InputDecoration(labelText: '${slot.label}时长（分钟）'),
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      durations[slot.index] = int.tryParse(v) ?? 0,
                ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('开饭时结束上一餐'),
              value: link,
              onChanged: (v) => update(() => link = v),
            ),
            if (error.isNotEmpty)
              Text(
                error,
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: waiting
                ? null
                : () async {
                    update(() => waiting = true);
                    try {
                      final t = Timing(
                        lunch: cuts.first,
                        dinner: cuts.last,
                        auto: auto,
                        link: link,
                        minutes: auto ? [...durations] : old.minutes,
                      );
                      final impact = await s.house.preview(s.user, t);
                      if (!c.mounted) return;
                      final changes = [
                        for (final e in impact.changes.entries)
                          '${s.rows.keys.where((m) => m.name == e.key).map(s.label).firstOrNull ?? e.key} · ${e.value}',
                      ];
                      final ok = await ask(
                        c,
                        '立即调整全家时间？',
                        '晚餐 ${minutesLabel(t.lunch)}，次日早餐 ${minutesLabel(t.dinner)}\n${changes.isEmpty ? "没有餐次会提前结束或过期。" : changes.join("\n")}\n已归档的餐次不会重新开启。',
                      );
                      if (!ok || !c.mounted) return;
                      final saved = await s.reschedule(t, impact.token);
                      if (!c.mounted) return;
                      if (saved) {
                        Navigator.pop(ctx);
                      } else {
                        error = s.error ?? '请重新预览';
                      }
                    } on TableError catch (e) {
                      error = e.message;
                    } on Exception {
                      error = '无法获取预览，请检查连接';
                    } finally {
                      if (c.mounted) update(() => waiting = false);
                    }
                  },
            child: const Text('预览影响'),
          ),
        ],
      ),
    ),
  );
}

Widget combinedPurchases(BuildContext context, PreviewSession s) {
  final groups = <(String, String), Map<Meal, Need>>{};
  for (final e in s.rows.entries.where(
    (e) => e.value.phase == Phase.confirmed,
  )) {
    for (final n in e.value.needs.where((n) => n.mergeable)) {
      (groups[(n.ingredient, n.unit)] ??= {})[e.key] = n;
    }
  }
  final eligible = groups.values.where((g) => g.length > 1);
  final batches = s.house.batches.where((b) => b.buyer == s.user);
  if (eligible.isEmpty && batches.isEmpty) return const SizedBox.shrink();
  return Card(
    child: ExpansionTile(
      key: const PageStorageKey('merge'),
      title: Text('跨餐采购 · ${eligible.length} 项可合并'),
      children: [
        for (final g in eligible) _mergedRow(context, s, g),
        for (final b in batches)
          ListTile(
            title: Text('${b.title} · ${b.versions.length} 餐 · ${b.id}'),
            subtitle: const Text('仅撤销尚未变更的项目'),
            onTap: () async {
              if (!await ask(context, '撤销合并采购？', '已结束或有后续操作的项目将跳过。') ||
                  !context.mounted) {
                return;
              }
              int count = 0;
              final ok = await s.change((h) async {
                count = await h.reverse(s.user, b);
              });
              if (context.mounted && ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '已撤销 $count 项，跳过 ${b.versions.length - count} 项',
                    ),
                  ),
                );
              }
            },
            trailing: const Icon(Icons.undo),
          ),
      ],
    ),
  );
}

Widget _mergedRow(BuildContext context, PreviewSession s, Map<Meal, Need> g) {
  final sum = g.values.fold<int>(0, (v, n) => v + n.amount);
  final quantity = sum == 0
      ? '适量'
      : '${decimal(sum)} ${g.values.first.unit}${g.values.any((n) => n.unknown) ? " + 适量" : ""}';
  final lines = g.entries
      .map(
        (e) =>
            '${s.label(e.key)} · ${e.value.quantity}${e.value.status == "missing" ? " · 缺货" : ""}',
      )
      .join('\n');
  return ListTile(
    title: Text('${g.values.first.ingredient} · $quantity'),
    subtitle: Text(lines),
    trailing: const Icon(Icons.shopping_bag_outlined),
    onTap: () async {
      if (await ask(
            context,
            '合并标为已买？',
            '$lines\n合计 $quantity，由${s.house.name(s.user)}购买。',
          ) &&
          context.mounted) {
        await s.change((h) => h.merge(s.user, g));
      }
    },
  );
}

Widget orderHistory(BuildContext context, PreviewSession s) => ExpansionTile(
  key: const PageStorageKey('orders'),
  title: Text('采购订单历史 · ${s.house.archived.length}'),
  children: [
    for (final n in s.house.archived)
      ListTile(
        title: Text('${n.ingredient} · ${n.quantity}'),
        subtitle: Text(
          '${n.ready
              ? "已归档"
              : n.due!.compareTo(s.schedule.today) < 0
              ? "已过期"
              : "已取消"} · ${n.due} ${n.note}',
        ),
        trailing:
            n.owner == s.user.name && n.due!.compareTo(s.schedule.today) >= 0
            ? TextButton(
                onPressed: () =>
                    s.change((h) => h.archiveOrder(s.user, n, restore: true)),
                child: const Text('恢复'),
              )
            : null,
      ),
  ],
);

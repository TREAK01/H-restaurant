import '../design/theme.dart';
import '../design/plate.dart';
import '../design/checklist.dart';
import 'planning.dart';
import 'personal.dart';
import 'family_controls.dart';

import 'package:material_ui/material_ui.dart';

import '../features/ordering/contract/selection.dart';
import '../features/ordering/application/session.dart';
import '../features/ordering/presentation/ordering.dart';
import '../features/ordering/presentation/table_card.dart';

typedef Navigate = void Function(
  Destination page, [
  Meal? meal,
  Booking? booking,
]);
typedef Perform = void Function(Meal meal, TableAction action, {Need? item});

class MealPages extends StatelessWidget {
  const MealPages({
    super.key,
    required this.session,
    required this.navigate,
    required this.perform,
    required this.onSource,
  });
  final PreviewSession session;
  final Navigate navigate;
  final Perform perform;
  final VoidCallback onSource;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final page = session.page;
    final meal = session.meal;
    final row = session.rows[meal];
    final chef = session.house.assigned(session.user, 'chef', meal?.date);
    final children = <Widget>[];
    Widget? footer;
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
    Widget link(String label, Destination to, Meal target) =>
        TextButton(onPressed: () => navigate(to, target), child: Text(label));
    Widget act(String label, Meal target, TableAction action, {Need? item}) =>
        FilledButton(
          onPressed: () => perform(target, action, item: item),
          child: Text(label),
        );
    if (page == Destination.hall) {
      final entries = session.rows.entries
          .where(
            (e) =>
                !e.value.closed &&
                (session.schedule.visible(e.key) ||
                    !e.key.regular ||
                    e.value.phase == Phase.serving ||
                    session.focus == e.key),
          )
          .toList();
      int priority(Meal m) => session.focus == m
          ? 0
          : session.rows[m]!.phase == Phase.serving
          ? 1
          : m == session.next
          ? 2
          : m.special
          ? 4
          : 3;
      entries.sort((a, b) {
        final order = priority(a.key).compareTo(priority(b.key));
        if (order != 0) return order;
        return (b.value.started?.millisecondsSinceEpoch ?? 0).compareTo(
          a.value.started?.millisecondsSinceEpoch ?? 0,
        );
      });
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '合家里  /  ${session.connected ? "模拟服务" : "本地预览"}',
                      style: TextStyle(
                        fontSize: 13,
                        color: c.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '你好，${session.house.name(session.user)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontSize: 25),
                    ),
                  ],
                ),
              ),
              const Plate('pot', width: 86),
            ],
          ),
        ),
      );
      children.add(
        Row(
          children: [
            title('家庭餐桌'),
            const Spacer(),
            if (MediaQuery.textScalerOf(context).scale(14) < 20)
              Text(
                '${entries.length} 个餐次',
                style: TextStyle(color: c.onSurfaceVariant, fontSize: 13),
              ),
          ],
        ),
      );

      if (entries.isEmpty) children.add(const Text('还没有人点菜'));
      for (final entry in entries) {
        final m = entry.key;
        final v = entry.value;
        final card = Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TableCard(
                  embedded: true,
                  header: AttendancePanel(session, m),
                  label: session.label(m),
                  row: v,
                  footer: Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      if (v.phase == Phase.serving)
                        link('查看采购', Destination.purchase, m),
                      if (v.enabled.contains('submitVotes'))
                        link('去点餐', Destination.order, m),
                      if (v.phase == Phase.open || v.phase == Phase.confirmed)
                        link('查看厨房', Destination.kitchen, m),
                      if (v.enabled.contains('endMeal'))
                        TextButton(
                          onPressed: () => perform(m, TableAction.endMeal),
                          child: const Text('结束用餐'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        children.add(
          entry == entries.first
              ? card
              : ExpansionTile(
                  key: PageStorageKey(m.name),
                  title: Text('${session.label(m)} · ${v.phase.label}'),
                  children: [card],
                ),
        );
      }
      final next = session.next;
      if (next != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton.icon(
              onPressed: () => navigate(Destination.order, next),
              icon: const Icon(Icons.restaurant_menu),
              label: Text('预订${session.label(next)}'),
            ),
          ),
        );
      }
      children.addAll([
        ...taskPanel(context, session),
        const ListTile(
          leading: Icon(Icons.view_in_ar_outlined),
          title: Text('家庭 3D · 待开放'),
        ),
      ]);
    } else if (page == Destination.profile) {
      children.addAll([
        title('预览身份'),
        for (final member in Member.values)
          Card(
            child: ListTile(
              leading: profileAvatar(session, member),
              title: Text(session.house.name(member)),
              subtitle: Text(
                [
                  if (session.house.diets[member]!.isNotEmpty)
                    '忌口 · ${session.house.diets[member]!.join("、")}',
                  session.house.assigned(member, 'chef')
                      ? '今日掌勺 · 可采购'
                      : '家庭成员 · 可采购',
                ].join('\n'),
              ),
              trailing: member == session.user
                  ? const Icon(Icons.check_circle)
                  : null,
              onTap: () => session.switchUser(member),
            ),
          ),
        profileActions(context, session),
        title('我的分工'),
        rolesPanel(session),
        settingsPanel(context, session),
        historyPanel(context, session),
        title('数据来源'),
        Card(
          child: ListTile(
            title: Text(session.connected ? '本机模拟服务' : '独立预览'),
            subtitle: Text(
              session.connected
                  ? '127.0.0.1:8173 · 手动刷新'
                  : session.canSave
                  ? '自动保存在本机，不与其他设备同步。'
                  : '当前无法写入本地，仅在本次预览中保留。',
            ),
            leading: const Icon(Icons.storage_outlined),
          ),
        ),
        OutlinedButton(
          onPressed: onSource,
          child: Text(session.connected ? '返回独立预览' : '连接本机模拟服务'),
        ),
      ]);
    } else if (meal != null && row != null) {
      final tabs = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '日期与预约',
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () async {
              final request = await chooseMeal(context, session);
              if (request != null && context.mounted) {
                final target = session.rows.keys
                    .where((m) => m.name == request.id)
                    .firstOrNull;
                navigate(page, target, target == null ? request : null);
              }
            },
          ),
          if (page == Destination.order && !row.closed)
            AttendancePanel(session, meal, compact: true),
          for (final m in {
            if (!session.pair.contains(meal)) meal,
            ...session.pair,
          })
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(session.label(m)),
                showCheckmark: false,
                selected: meal == m,
                onSelected: (_) => navigate(page, m),
              ),
            ),
        ],
      );
      children.add(
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: tabs),
      );
      if (page == Destination.order) {
        if (row.enabled.contains('submitVotes')) {
          return Ordering(
            session,
            tabs,
            (action) => perform(meal, action),
            key: ValueKey((session.user, meal)),
          );
        } else {
          children.addAll([
            title(
              row.phase == Phase.serving || row.closed
                  ? '本餐已停止点餐'
                  : '登记为在家吃后可以点餐',
            ),
            if (!row.closed) AttendancePanel(session, meal),
            if (session.hasDraft(meal))
              Text(
                '已保留草稿 · ${session.selected.values.map((v) => v.recipe.title).join("、")}',
              ),
            TableCard(
              label: session.label(meal),
              row: row,
              footer: link('查看厨房', Destination.kitchen, meal),
            ),
          ]);
        }
      } else if (page == Destination.kitchen) {
        children.add(WorkPanel(session, 'chef'));
        if (!chef) {
          children.add(Text('${session.label(meal)} · 暂无本餐掌勺权限'));
        } else {
          children.add(
            TableCard(
              label: session.label(meal),
              row: row,
              footer: link('查看采购', Destination.purchase, meal),
            ),
          );
          if (row.enabled.contains('confirmMenu') && row.dishes.isNotEmpty) {
            children.add(finalDishes(session, meal));
          }
          if (row.enabled.contains('confirmMenu') &&
              row.phase == Phase.open &&
              (session.menuFor(meal).isNotEmpty || row.idea.isNotEmpty)) {
            footer = act('确认菜单', meal, TableAction.confirmMenu);
          }
          if (row.enabled.contains('serve')) {
            footer = Wrap(
              alignment: WrapAlignment.spaceEvenly,
              children: [
                TextButton(
                  onPressed: () => perform(meal, TableAction.cancelMenu),
                  child: const Text('取消确认'),
                ),
                if ((row.hasPending || session.menuChanged(meal)) &&
                    (session.menuFor(meal).isNotEmpty || row.idea.isNotEmpty))
                  act('更新菜单', meal, TableAction.confirmMenu),
                if (!session.menuChanged(meal))
                  act('开饭', meal, TableAction.serve),
              ],
            );
          }
          if (row.enabled.contains('cancelService')) {
            footer = act('取消开饭', meal, TableAction.cancelService);
          }
        }
      } else {
        children.addAll([
          WorkPanel(session, 'buyer'),
          Row(
            children: [
              Expanded(child: title('采购清单')),
              Builder(
                builder: (_) {
                  final items = [
                    ...row.needs.where((n) => n.confirmed),
                    ...session.house.custom,
                  ];
                  return items.isEmpty
                      ? const SizedBox.shrink()
                      : ProgressRing(
                          items.where((n) => n.ready && !n.review).length,
                          items.length,
                        );
                },
              ),
            ],
          ),
          photoStrip(context, session, meal),
          combinedPurchases(context, session),
          Text('${session.label(meal)} · ${row.phase.label}'),
        ]);
        if (row.needs.isEmpty && session.house.custom.isEmpty) {
          children.add(
            const Card(
              child: ListTile(
                leading: Icon(Icons.shopping_basket_outlined),
                title: Text('暂无待买物品'),
              ),
            ),
          );
        }

        footer = FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('添加订单'),
          onPressed: () async {
            await manageOrder(context, session);
          },
        );
        for (final need in [
          ...row.needs.where((n) => n.confirmed),
          ...session.house.custom,
          ...row.needs.where((n) => !n.confirmed),
        ]) {
          final own = need.due != null;
          final confirmed = own || need.confirmed;
          final editable = own || confirmed && row.phase == Phase.confirmed;
          final bought = need.status == 'bought';
          final available = need.status == 'available';
          final done = bought || available;
          final missing = need.status == 'missing';
          final actor = Member.values
              .where((u) => u.name == need.actor)
              .map(session.house.name)
              .firstOrNull;
          children.add(
            Card(
              key: ValueKey(need.id),
              color: done
                  ? c.surfaceContainer
                  : own
                  ? Color(dark ? 0xff423552 : 0xffece5fb)
                  : confirmed
                  ? c.secondaryContainer
                  : Color(dark ? 0xff523a21 : 0xffffead1),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      own
                          ? '自定义订单 · ${session.house.name(Member.values.byName(need.owner!))} · 截止 ${need.due}'
                          : confirmed
                          ? '已确认 · 参考用量'
                          : '待确认 · 暂不购买',
                    ),
                    PurchaseTitle(
                      '${need.ingredient}  ${need.quantity}',
                      done,
                      !editable ||
                              need.review ||
                              done && need.actor != session.user.name
                          ? null
                          : () => perform(
                              meal,
                              done ? TableAction.undo : TableAction.buy,
                              item: need,
                            ),
                    ),
                    if (need.note.isNotEmpty) Text(need.note),
                    if (own && need.owner == session.user.name)
                      Wrap(
                        children: [
                          if (!need.ready)
                            TextButton(
                              onPressed: () =>
                                  manageOrder(context, session, need),
                              child: const Text('修改订单'),
                            ),
                          TextButton(
                            onPressed: () async {
                              if (await ask(
                                    context,
                                    need.ready ? '归档采购订单？' : '取消采购订单？',
                                    '${need.ingredient} · ${need.quantity}',
                                  ) &&
                                  context.mounted) {
                                await session.change(
                                  (h) => h.archiveOrder(session.user, need),
                                );
                              }
                            },
                            child: Text(need.ready ? '归档订单' : '取消订单'),
                          ),
                        ],
                      ),
                    if (bought) Text('${need.name} 已买'),
                    if (available || missing)
                      Text('${actor ?? ""} · ${missing ? "缺货" : "家里有"}'),
                    if (need.review) const Text('用量已变，请核对已买数量'),
                    if (editable && need.review)
                      act('已核对', meal, TableAction.review, item: need)
                    else if (editable)
                      Wrap(
                        spacing: 6,
                        children: [
                          if (!done)
                            act('标为已买', meal, TableAction.buy, item: need),
                          if (!done && !missing)
                            ActionChip(
                              label: const Text('缺货'),
                              onPressed: () => perform(
                                meal,
                                TableAction.missing,
                                item: need,
                              ),
                            ),
                          if (!done)
                            ActionChip(
                              label: const Text('家里有'),
                              onPressed: () => perform(
                                meal,
                                TableAction.available,
                                item: need,
                              ),
                            ),
                          if (need.actor == session.user.name)
                            TextButton(
                              onPressed: () =>
                                  perform(meal, TableAction.undo, item: need),
                              child: Text(bought ? '撤销已买' : '撤销标记'),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        }
        if (session.house.archived.isNotEmpty) {
          children.add(orderHistory(context, session));
        }
      }
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: PageStorageKey((page, meal, session.user)),
            padding: const EdgeInsets.all(14),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: children,
          ),
        ),
        if (footer != null) Dock(footer),
      ],
    );
  }
}

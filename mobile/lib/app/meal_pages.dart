import 'package:material_ui/material_ui.dart';

import '../features/ordering/contract/selection.dart';
import '../features/ordering/application/session.dart';
import '../features/ordering/presentation/order_card.dart';
import '../features/ordering/presentation/table_card.dart';

typedef Navigate = void Function(Destination page, [Meal? meal]);
typedef Perform = void Function(Meal meal, TableAction action);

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
    final page = session.page;
    final meal = session.meal;
    final row = session.rows[meal];
    final chef = session.user == Member.chef;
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
    Widget act(String label, Meal target, TableAction action) => FilledButton(
      onPressed: () => perform(target, action),
      child: Text(label),
    );
    if (page == Destination.hall) {
      final entries =
          session.rows.entries
              .where(
                (e) =>
                    e.value.phase == Phase.serving || e.value.votes.isNotEmpty,
              )
              .toList()
            ..sort(
              (a, b) => (b.value.phase == Phase.serving ? 1 : 0).compareTo(
                a.value.phase == Phase.serving ? 1 : 0,
              ),
            );
      children.add(title('家庭餐桌'));
      if (entries.isEmpty) children.add(const Text('还没有人点菜'));
      for (final entry in entries) {
        final m = entry.key;
        final v = entry.value;
        final card = TableCard(
          label: session.label(m),
          row: v,
          footer: Wrap(
            children: [
              if (v.phase == Phase.serving)
                link('查看采购', Destination.purchase, m),
              if (v.phase == Phase.open || v.phase == Phase.confirmed)
                link('查看厨房', Destination.kitchen, m),
              if (v.enabled.contains('endMeal'))
                TextButton(
                  onPressed: () => perform(m, TableAction.endMeal),
                  child: const Text('结束用餐'),
                ),
            ],
          ),
        );
        children.add(
          entry == entries.first
              ? card
              : ExpansionTile(
                  title: Text('${session.label(m)} · ${v.phase.label}'),
                  children: [card],
                ),
        );
      }
      final next =
          (session.connected
                  ? [Meal.lunch, Meal.dinner]
                  : [Meal.breakfast, Meal.dinner, Meal.lunch])
              .where((m) => session.rows[m]!.enabled.contains('submitVotes'))
              .firstOrNull;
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
        title('任务大厅'),
        const Card(
          child: ListTile(
            leading: Icon(Icons.check_circle_outline),
            title: Text('暂无待办任务'),
          ),
        ),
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
              leading: CircleAvatar(child: Text(member.label[1])),
              title: Text(member.label),
              subtitle: Text(member == Member.chef ? '掌勺 · 可采购' : '家庭成员 · 可采购'),
              trailing: member == session.user
                  ? const Icon(Icons.check_circle)
                  : null,
              onTap: () => session.switchUser(member),
            ),
          ),
        title('数据来源'),
        Card(
          child: ListTile(
            title: Text(session.connected ? '本机模拟服务' : '独立预览'),
            subtitle: Text(
              session.connected
                  ? '127.0.0.1:8173 · 手动刷新'
                  : '关闭应用后重置，数据不会发送给家人。',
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
      children.add(
        Wrap(
          spacing: 5,
          children: [
            for (final m in Meal.values)
              ChoiceChip(
                label: Text(session.label(m)),
                showCheckmark: false,
                selected: meal == m,
                onSelected: (_) => navigate(page, m),
              ),
          ],
        ),
      );
      if (page == Destination.order) {
        if (row.enabled.contains('submitVotes')) {
          children.addAll([
            title('主食'),
            OrderCard(
              value: session.selection,
              adjust: session.adjust,
              add: session.add,
              remove: session.remove,
            ),
          ]);
          if (session.selected != null) {
            children.add(
              TextFormField(
                key: ValueKey((meal, session.user)),
                initialValue: session.selected!.note,
                onChanged: session.note,
                maxLines: 2,
                minLines: 1,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.edit_note),
                  hintText: '给大厨留言',
                  filled: true,
                ),
              ),
            );
          }
          if (session.conflict) {
            children.add(
              TextButton(
                onPressed: session.discard,
                child: const Text('订单已更新，丢弃草稿并读取最新选择'),
              ),
            );
          }
          if (session.dirty && !session.conflict) {
            footer = act(
              session.selected == null ? '提交撤票' : '提交点餐',
              meal,
              TableAction.submitVotes,
            );
          }
        } else {
          children.add(title('本餐已停止点餐'));
        }
        children.addAll([
          title('家人已点'),
          TableCard(
            label: session.label(meal),
            row: row,
            footer: link('查看厨房', Destination.kitchen, meal),
          ),
        ]);
      } else if (page == Destination.kitchen) {
        children.add(title('掌勺看板'));
        if (!chef) {
          children.add(
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Text('林')),
                title: const Text('小林 · 掌勺'),
                subtitle: Text('${session.label(meal)} · ${row.phase.label}'),
              ),
            ),
          );
        } else {
          children.add(
            TableCard(
              label: session.label(meal),
              row: row,
              footer: link('查看采购', Destination.purchase, meal),
            ),
          );
          if (row.enabled.contains('confirmMenu') &&
              row.phase == Phase.open &&
              row.votes.isNotEmpty) {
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
                act('开饭', meal, TableAction.serve),
              ],
            );
          }
          if (row.enabled.contains('cancelService')) {
            footer = act('取消开饭', meal, TableAction.cancelService);
          }
        }
      } else {
        final need = row.need;
        children.addAll([
          title('采购清单'),
          Text('${session.label(meal)} · ${row.phase.label}'),
        ]);
        if (need == null) {
          children.add(
            const Card(
              child: ListTile(
                leading: Icon(Icons.shopping_basket_outlined),
                title: Text('暂无待买物品'),
              ),
            ),
          );
        } else {
          final bought = need.buyer != null;
          final confirmed = row.phase == Phase.confirmed;
          children.add(
            Card(
              color: confirmed
                  ? const Color(0xffedf1df)
                  : const Color(0xffffe9cd),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(confirmed ? '已确认 · 每份 75 g' : '待确认 · 暂不购买'),
                    Text(
                      '大米  ${need.quantity} g',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        decoration: bought ? TextDecoration.lineThrough : null,
                        color: bought ? Colors.grey.shade700 : null,
                      ),
                    ),
                    if (bought) Text('${need.name} 已买'),
                    if (need.review) const Text('用量已变，请核对已买数量'),
                    if (confirmed && need.review)
                      act('已核对', meal, TableAction.review)
                    else if (confirmed && !bought)
                      act('标为已买', meal, TableAction.buy)
                    else if (confirmed && need.buyer == session.user.name)
                      TextButton(
                        onPressed: () => perform(meal, TableAction.undo),
                        child: const Text('撤销已买'),
                      ),
                  ],
                ),
              ),
            ),
          );
        }
      }
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: PageStorageKey((page, meal, session.user)),
            padding: const EdgeInsets.all(14),
            children: children,
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: SizedBox(width: double.infinity, child: footer),
          ),
      ],
    );
  }
}

import 'planning.dart';
import 'personal.dart';

import 'package:material_ui/material_ui.dart';

import '../features/ordering/contract/selection.dart';
import '../features/ordering/application/session.dart';
import '../features/ordering/presentation/table_card.dart';

Future<DateTime?> pickDay(BuildContext c, DateTime today, DateTime selected) =>
    showDatePicker(
      context: c,
      initialDate: selected,
      firstDate: today,
      lastDate: DateTime(today.year + 10, 12, 31),
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
    );

typedef Booking = ({
  String date,
  Slot slot,
  String activity,
  String? id,
  DateTime? cutoff,
});
Future<Booking?> chooseMeal(BuildContext context, PreviewSession s) async {
  final today = DateTime.parse(s.schedule.today);
  var day = DateTime.parse(s.next?.date ?? s.schedule.today),
      slot = s.next?.slot ?? Slot.lunch;
  var special = false;
  TimeOfDay? end;
  String name = '', error = '';
  return showDialog<Booking>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        scrollable: true,
        title: const Text('选择餐次'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in s.active.where((m) => !s.schedule.visible(m)))
              ListTile(
                title: Text(s.label(m)),
                onTap: () => Navigator.pop(c, (
                  date: m.date,
                  slot: m.slot,
                  activity: m.activity,
                  id: m.name,
                  cutoff: m.cutoff,
                )),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_month),
              label: Text(dateOf(day)),
              onPressed: () async {
                final next = await pickDay(c, today, day);
                if (next != null && ctx.mounted) update(() => day = next);
              },
            ),
            Wrap(
              children: [
                for (final t in s.house.slots)
                  ChoiceChip(
                    selected: slot == t,
                    label: Text(t.label),
                    showCheckmark: false,
                    onSelected: (_) => update(() => slot = t),
                  ),
              ],
            ),
            Wrap(
              children: [
                for (final v in [false, true])
                  ChoiceChip(
                    selected: special == v,
                    label: Text(v ? '特别活动' : '日常预约'),
                    onSelected: (_) => update(() => special = v),
                  ),
              ],
            ),
            if (slot.custom && !special)
              TextButton(
                onPressed: () async {
                  final time = await showTimePicker(
                    context: ctx,
                    initialTime: end ?? const TimeOfDay(hour: 21, minute: 0),
                    helpText: '用餐结束时间',
                    cancelText: '取消',
                    confirmText: '确定',
                  );
                  if (time != null && ctx.mounted) update(() => end = time);
                },
                child: Text(
                  end == null ? '设置用餐结束时间' : '结束 ${end!.format(ctx)}',
                ),
              ),
            if (special)
              TextField(
                onChanged: (v) => name = v,
                decoration: const InputDecoration(labelText: '活动名称'),
                maxLength: 32,
              ),
            Text(
              special
                  ? '独立保留，由家人手动结束。'
                  : slot.custom
                  ? '到达用餐结束时间自动撤餐。'
                  : '按日常两餐轮换，已有餐次直接打开。',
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
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              if (special && name.trim().isEmpty) {
                update(() => error = '请填写活动名称');
                return;
              }
              final date = dateOf(day);
              final existing = s.rows.keys
                  .where((m) => !m.special && m.date == date && m.slot == slot)
                  .firstOrNull;
              if (!special &&
                  !slot.custom &&
                  existing == null &&
                  s.schedule.offset(s.schedule.daily(date, slot)) < -1) {
                update(() => error = '此餐已经轮出，请改选餐次');
                return;
              }
              final cutoff = !special && slot.custom && end != null
                  ? DateTime.utc(
                      day.year,
                      day.month,
                      day.day,
                      end!.hour,
                      end!.minute,
                    )
                  : null;
              if (existing == null &&
                  !special &&
                  slot.custom &&
                  (cutoff == null || !cutoff.isAfter(s.schedule.now))) {
                update(() => error = '请选择晚于现在的结束时间');
                return;
              }
              Navigator.pop(c, (
                cutoff: cutoff,
                date: date,
                slot: slot,
                activity: special ? name.trim() : '',
                id: special ? null : existing?.name,
              ));
            },
            child: const Text('打开餐次'),
          ),
        ],
      ),
    ),
  );
}

class AttendancePanel extends StatelessWidget {
  const AttendancePanel(this.s, this.m, {super.key, this.compact = false});
  final PreviewSession s;
  final Meal m;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final row = s.rows[m]!;
    final serving = row.phase == Phase.serving;
    final home = Member.values.where(
      (u) => row.attendance(u) == Attendance.home,
    );
    Future<void> change(Attendance a) async {
      if (a == row.attendance(s.user)) return;
      if (!serving &&
          a != Attendance.home &&
          (row.mine(s.user).isNotEmpty || s.hasDraft(m))) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text('改为${a.label}？'),
            content: Text(
              '将移除你在${s.label(m)}已点的菜、份数、留言和本餐草稿，并更新备餐用量。家人的选择会保留。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认移除'),
              ),
            ],
          ),
        );
        if (yes != true || !context.mounted) return;
      }
      await s.attend(m, row, a);
    }

    if (compact) {
      return PopupMenuButton<Attendance>(
        tooltip: '就餐登记',
        initialValue: row.attendance(s.user),
        onSelected: change,
        itemBuilder: (_) => [
          for (final a in Attendance.values)
            PopupMenuItem(value: a, child: Text(a.label)),
        ],
        icon: const Icon(Icons.person_pin_circle_outlined),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${serving ? "实际出席" : "就餐登记"} · ${home.length} 人在家吃',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (home.isNotEmpty)
          Text(
            home.map(s.house.name).join('、'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        Wrap(
          spacing: 6,
          children: [
            for (final a in Attendance.values)
              ChoiceChip(
                showCheckmark: false,
                label: Text(a.label),
                selected: row.attendance(s.user) == a,
                onSelected: (_) => change(a),
              ),
          ],
        ),
      ],
    );
  }
}

class WorkPanel extends StatelessWidget {
  const WorkPanel(this.s, this.role, {super.key});
  final PreviewSession s;
  final String role;
  @override
  Widget build(BuildContext context) {
    final h = s.house;
    final team = Member.values.where((u) => h.assigned(u, role));
    final chef = role == 'chef';
    final busy = h.duties[(s.user, role)]?.busy ?? false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (team.isEmpty) Text(chef ? '今天没人做饭' : '今天没有指定采购员，全家都可采购'),
            for (final u in team)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  profileAvatar(s, u),
                  Text(
                    '${s.house.name(u)} · 今日${chef ? "掌勺" : "采购"} · ${h.duties[(u, role)]?.busy == true ? "忙碌" : "空闲"}',
                  ),
                ],
              ),
            if (team.contains(s.user))
              Wrap(
                spacing: 6,
                children: [
                  for (final b in [false, true])
                    ChoiceChip(
                      showCheckmark: false,
                      selected: busy == b,
                      label: Text(b ? '忙碌' : '空闲'),
                      onSelected: (_) =>
                          s.change((h) => h.setDuty(s.user, role, b)),
                    ),
                ],
              )
            else if (chef)
              TextButton(
                onPressed: () =>
                    s.change((h) => h.setDuty(s.user, role, false)),
                child: const Text('今天我来做饭'),
              ),
          ],
        ),
      ),
    );
  }
}

Widget rolesPanel(PreviewSession s) => Wrap(
  children: [
    for (final role in ['chef', 'buyer'])
      FilterChip(
        label: Text(role == 'chef' ? '常设掌勺' : '采购员'),
        selected: s.house.roles[s.user]!.contains(role),
        onSelected: (on) {
          final roles = {...s.house.roles[s.user]!};
          if (on) {
            roles.add(role);
          } else {
            roles.remove(role);
          }
          s.change((h) => h.setRoles(s.user, roles));
        },
      ),
  ],
);

Widget historyPanel(BuildContext context, PreviewSession s) {
  final history = s.rows.entries.where((e) => e.value.closed).toList().reversed;
  return ExpansionTile(
    key: const PageStorageKey('history'),
    title: Text('历史餐次 · ${history.length}'),
    children: [
      for (final e in history)
        ExpansionTile(
          key: PageStorageKey(e.key.name),
          title: Text('${s.label(e.key)} · ${e.value.phase.label}'),
          children: [
            TableCard(
              label: e.key.date,
              row: e.value,
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final u in Member.values)
                    Text(
                      '${s.house.name(u)} · 计划${e.value.planned[u]?.label ?? "在家吃"} · 实际${e.value.actual[u]?.label ?? "未登记"}',
                    ),
                  if (e.value.menu.isNotEmpty) reusePanel(context, s, e.key),
                  photoStrip(context, s, e.key, history: true),
                  for (final n in e.value.needs)
                    Text('${n.ingredient} ${n.quantity} · ${n.name ?? "未购买"}'),
                  if (s.hasDraft(e.key))
                    Text('已保留草稿 · ${s.draftSummary(e.key)}'),
                ],
              ),
            ),
          ],
        ),
    ],
  );
}

Future<Notice?> messages(BuildContext context, PreviewSession s) =>
    showModalBottomSheet<Notice>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Text(
            '消息中心 · ${s.house.name(s.user)}',
            style: Theme.of(ctx).textTheme.titleLarge,
          ),
          if (s.house.inbox.isEmpty) const ListTile(title: Text('暂无消息')),
          for (final n in s.house.inbox)
            ListTile(
              leading: Icon(
                n.read ? Icons.drafts_outlined : Icons.mark_email_unread,
              ),
              title: Text(n.title),
              subtitle: Text(n.body),
              onTap: () => Navigator.pop(ctx, n),
            ),
        ],
      ),
    );

Future<void> manageOrder(
  BuildContext context,
  PreviewSession s, [
  Need? old,
]) async {
  final order = await newRequest(context, s, old);
  if (order == null || !context.mounted) return;
  final duplicate = s.house.custom.any(
    (n) => n.id != old?.id && !n.ready && n.ingredient == order.title,
  );
  if (duplicate &&
      !await ask(context, '仍要添加同名物品？', '待买清单已有${order.title}，请核对以免买重。')) {
    return;
  }
  if (context.mounted) {
    await s.change(
      (h) => h.request(s.user, order, previous: old, duplicate: duplicate),
    );
  }
}

Future<Request?> newRequest(BuildContext context, PreviewSession s, Need? old) {
  final today = DateTime.parse(s.schedule.today);
  var due = old == null ? today : DateTime.parse(old.due!);
  String title = old?.ingredient ?? '',
      amount = old == null ? '' : decimal(old.amount),
      unit = old?.unit ?? 'g',
      note = old?.note ?? '',
      error = '';
  return showDialog<Request>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        scrollable: true,
        title: Text(old == null ? '添加采购订单' : '修改采购订单'),
        content: Column(
          children: [
            TextFormField(
              initialValue: title,
              onChanged: (v) => title = v.trim(),
              decoration: const InputDecoration(labelText: '物品名称'),
            ),
            TextFormField(
              initialValue: amount,
              onChanged: (v) => amount = v.trim(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '数量'),
            ),
            Wrap(
              children: [
                for (final u in s.house.units)
                  ChoiceChip(
                    selected: u == unit,
                    label: Text(u),
                    onSelected: (_) => update(() => unit = u),
                  ),
              ],
            ),
            TextButton(
              onPressed: () async {
                final d = await pickDay(c, today, due);
                if (d != null && ctx.mounted) update(() => due = d);
              },
              child: Text('截止 ${dateOf(due)}'),
            ),
            TextFormField(
              initialValue: note,
              onChanged: (v) => note = v.trim(),
              decoration: const InputDecoration(labelText: '备注'),
            ),
            if (error.isNotEmpty) Text(error),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (title.isEmpty ||
                  !RegExp(r'^\d{1,8}(\.\d{1,3})?$').hasMatch(amount) ||
                  double.parse(amount) <= 0) {
                update(() => error = '请填写名称和正数，最多三位小数');
                return;
              }
              Navigator.pop(c, (
                title: title,
                amount: (double.parse(amount) * 1000).round(),
                unit: unit,
                due: dateOf(due),
                note: note,
              ));
            },
            child: Text(old == null ? '添加' : '保存'),
          ),
        ],
      ),
    ),
  );
}

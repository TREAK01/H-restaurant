import 'dart:io';
import 'dart:convert';

import 'package:hejiali/data/local_table.dart';
import 'package:hejiali/data/mock_table.dart';
import 'package:hejiali/domain/table.dart';

void verify(bool result, String message) {
  if (!result) throw StateError(message);
}

Future<void> exercise(TableStore store) async {
  final m = (await store.load(Member.chef)).keys
      .firstWhere((m) => m.slot == Slot.lunch);
  Future<TableState> read(Member who) async => (await store.load(who))[m]!;

  const chef = Member.chef, guest = Member.guest;
  final initial = await read(chef);
  final rice = store.recipes.firstWhere((r) => r.id == 'rice');
  await store.publish(
    guest,
    const Recipe('', '', '测试菜', '主食', [
      Part('测试食材', 100, unit: 'kg'),
      Part('盐', 1000, seasoning: true),
    ], version: 0),
  );
  await read(guest);
  final dish = store.recipes.singleWhere((r) => r.matches('测试食材'));
  final basket = {'rice': Serving(rice, 2, '软一点'), dish.id: Serving(dish, 2)};
  await store.write(chef, m, initial, TableAction.recommend, votes: basket);
  final after = await read(chef);
  verify(after.dishes.isEmpty && after.recommended.length == 2, '推荐意外点菜');
  await store.write(chef, m, after, TableAction.submitVotes, votes: basket);
  try {
    await store.write(chef, m, after, TableAction.submitVotes);
    throw StateError('未拒绝过期订单');
  } on TableError catch (_) {}

  await store.publish(
    chef,
    Recipe(
      dish.id,
      dish.revision,
      '测试菜',
      '主食',
      dish.parts,
      version: dish.version,
    ),
  );
  final updated = await read(chef);
  try {
    await store.write(chef, m, updated, TableAction.confirmMenu);
    throw StateError('过期菜谱不应确认');
  } on TableError catch (e) {
    verify(e.message.contains('已修订'), '缺少修订提示');
  }
  final active = store.recipes.singleWhere((r) => r.id == dish.id);
  await store.write(
    chef,
    m,
    updated,
    TableAction.submitVotes,
    votes: {...basket, dish.id: Serving(active, 2)},
  );
  Future<void> order(int halves) async => store.write(
    guest,
    m,
    await read(guest),
    TableAction.submitVotes,
    votes: {'rice': Serving(rice, halves)},
  );
  await order(3);
  final row = await read(chef);
  verify(
    row.votesFor('rice').length == 2 &&
        row.mine(chef)['rice']!.note == '软一点' &&
        row.needs.length == 2,
    '多人点餐',
  );
  await store.write(chef, m, row, TableAction.confirmMenu);
  final fixed = await read(guest);
  verify(
    fixed.needs.singleWhere((n) => n.ingredient == '测试食材').amount == 200000,
    '共享用量',
  );
  await store.publish(
    chef,
    Recipe(
      dish.id,
      active.revision,
      '新版',
      '主食',
      dish.parts,
      version: active.version,
    ),
  );
  verify((await read(chef)).menu[dish.id]?.title == '测试菜', '确认快照');
  Need need(TableState row) =>
      row.needs.singleWhere((n) => n.ingredient == '大米');
  verify(need(fixed).amount == 187500, '按份合并');
  Future<void> purchase(TableAction a) async {
    final row = await read(guest);
    await store.write(guest, m, row, a, item: need(row));
  }

  await purchase(TableAction.buy);
  await order(4);
  verify(need(await read(chef)).review, '待复核');
  await purchase(TableAction.review);
  await purchase(TableAction.undo);
  verify(need(await read(chef)).buyer == null, '撤销');
  for (final a in [
    TableAction.serve,
    TableAction.cancelService,
    TableAction.serve,
    TableAction.endMeal,
  ]) {
    final user = a == TableAction.endMeal ? guest : chef;
    await store.write(user, m, await read(user), a);
  }
  verify((await read(chef)).phase == Phase.ended, '结束');
  stdout.writeln('${store.runtimeType} 多菜谱、推荐、采购、开饭通过');
}

Future<void> ideaOnly(TableStore store, {Slot slot = Slot.lunch}) async {
  final m = (await store.load(Member.chef)).keys
      .firstWhere((m) => m.slot == slot && !m.special);
  await store.write(
    Member.guest,
    m,
    (await store.load(Member.guest))[m]!,
    TableAction.editIdea,
    idea: '烤年糕',
  );
  await store.write(
    Member.chef,
    m,
    (await store.load(Member.chef))[m]!,
    TableAction.confirmMenu,
  );
  final row = (await store.load(Member.guest))[m]!;
  verify(
    row.phase == Phase.confirmed && row.idea == '烤年糕' && row.needs.isEmpty,
    '随心菜',
  );
}

Future<void> family(TableStore store) async {
  const u = Member.guest, c = Member.chef;
  await store.load(u);
  final today = store.schedule.today;
  final m = await store.reserve(u, today, Slot.lunch, '聚餐');
  Future<TableState> read(Member who) async => (await store.load(who))[m]!;
  final initial = await read(u);
  verify(m.special && initial.planned[u] == Attendance.home, '默认在家');
  await store.setRoles(u, {'buyer'});
  await read(u);
  await store.setDuty(u, 'buyer', true);
  await read(u);
  await store.setDuty(u, 'chef', false);
  verify(
    (await read(u)).enabled.contains('confirmMenu') &&
        store.duties[(u, 'buyer')]!.busy,
    '今日值班',
  );
  final rice = store.recipes.firstWhere((r) => r.id == 'rice');
  await store.write(
    u,
    m,
    await read(u),
    TableAction.submitVotes,
    votes: {'rice': Serving(rice, 2)},
  );
  await store.register(u, m, await read(u), Attendance.pending);
  verify((await read(u)).mine(u).isEmpty, '待确定撤票');
  await store.register(u, m, await read(u), Attendance.home);
  await store.write(
    u,
    m,
    await read(u),
    TableAction.submitVotes,
    votes: {'rice': Serving(rice, 2)},
  );
  await store.write(c, m, await read(c), TableAction.confirmMenu);
  await read(u);
  final notice = store.inbox.firstWhere((n) => n.mealId == m.name);
  await store.markRead(u, notice);
  await read(u);
  verify(store.inbox.any((n) => n.id == notice.id && n.read), '消息已读');
  await store.request(u, (
    title: '酱油',
    amount: 500000,
    unit: 'ml',
    due: today,
    note: '低盐',
  ));
  for (final a in [
    TableAction.missing,
    TableAction.available,
    TableAction.undo,
    TableAction.buy,
  ]) {
    final seen = await read(u);
    await store.write(u, m, seen, a, item: store.custom.single);
  }
  await read(u);
  verify(store.custom.single.buyer == u.name, '自定义采购');
  await store.write(u, m, await read(u), TableAction.serve);
  await store.register(u, m, await read(u), Attendance.away);
  final served = await read(u);
  verify(
    served.total('rice') == 2 &&
        served.actual[u] == Attendance.away &&
        served.planned[u] == Attendance.home,
    '开饭后锁定',
  );
  await store.write(u, m, served, TableAction.endMeal);
  verify((await read(u)).closed, '手动结束');
  stdout.writeln('${store.runtimeType} 分工、登记、活动、消息、自定义采购通过');
}

Future<void> rotation() async {
  var now = DateTime.utc(2026, 12, 17, 11, 59);
  final h = LocalTable(clock: () => now);
  const u = Member.guest;
  final morning = h.schedule.pair.first;
  final event = await h.reserve(u, h.schedule.today, Slot.breakfast, '聚会');
  final future = await h.reserve(u, '2026-12-20', Slot.lunch, '');
  await h.setDuty(u, 'chef', true);
  now = DateTime.utc(2026, 12, 17, 12);
  final rows = await h.load(u);
  verify(
    rows[morning]!.phase == Phase.expired &&
        h.schedule.pair.first.slot == Slot.lunch &&
        h.schedule.pair.last.slot == Slot.dinner,
    '中午轮换',
  );
  now = DateTime.utc(2026, 12, 17, 18);
  await h.load(u);
  verify(h.schedule.pair.last.date == '2026-12-18', '晚上轮换');
  now = DateTime.utc(2026, 12, 18);
  final tomorrow = await h.load(u);
  verify(
    !h.assigned(u, 'chef') &&
        !tomorrow[event]!.closed &&
        !tomorrow[future]!.closed &&
        h.schedule.pair.first.slot == Slot.breakfast,
    '跨日',
  );
}

Future<void> features(TableStore store) async {
  const u = Member.guest;
  await store.load(u);
  await store.saveProfile(u, '新昵称', ['鸡蛋']);
  await store.load(u);
  verify(store.name(u) == '新昵称' && store.diets[u]!.single == '鸡蛋', '资料');
  await store.task(u, '浇花');
  await store.load(Member.chef);
  await store.task(Member.chef, '浇花', store.tasks.first);
  await store.load(u);
  verify(store.tasks.first.done, '任务');
  await store.task(u, '浇花', store.tasks.first);
  await store.setMode(u, 'purchase', 'quiet');
  await store.addOption(u, Dictionary.categories, '甜品');
  await store.addOption(u, Dictionary.slots, '下午茶');
  await store.addOption(u, Dictionary.units, '袋');
  await store.load(u);
  verify(
    !store.tasks.first.done &&
        store.preferences[u]!['purchase'] == 'quiet' &&
        store.units.contains('袋') &&
        store.categories.contains('甜品'),
    '设置',
  );
  await store.publish(
    u,
    const Recipe('', '', '蛋糕', '甜品', [Part('鸡蛋', 1000, unit: '袋')], version: 0),
  );
  await store.load(u);
  final r = store.recipes.firstWhere((r) => r.title == '蛋糕');
  verify(
    store.warning(r).contains('新昵称') && r.parts.first.unit == '袋',
    '忌口和自定义单位',
  );
  final cutoff = DateTime.utc(2026, 12, 18, 16);
  final tea = await store.reserve(
    u,
    '2026-12-18',
    store.slots.last,
    '',
    cutoff: cutoff,
  );
  final seen = (await store.load(u))[tea]!;
  await store.write(
    u,
    tea,
    seen,
    TableAction.submitVotes,
    votes: {r.id: Serving(r, 2)},
  );
  verify((await store.load(u))[tea]!.needs.first.unit == '袋', '自定义单位采购');
  stdout.writeln('${store.runtimeType} 任务、资料、设置、自定义餐通过');
}

Future<void> planning(TableStore store) async {
  const u = Member.chef;
  await store.load(u);
  await store.favorite(u, 'rice', true);
  await store.load(u);
  verify(store.favorites[u]!.contains('rice'), '收藏');
  final rice = store.recipes.firstWhere((r) => r.id == 'rice');
  final other = store.recipes.firstWhere((r) => r.id != 'rice');
  final sources = <Meal, Need>{};
  for (final date in ['2026-12-21', '2026-12-22']) {
    final meal = await store.reserve(u, date, Slot.lunch, '');
    Future<TableState> read() async => (await store.load(u))[meal]!;
    await store.write(
      u,
      meal,
      await read(),
      TableAction.submitVotes,
      votes: {'rice': Serving(rice, 2), other.id: Serving(other, 2)},
    );
    await store.write(
      u,
      meal,
      await read(),
      TableAction.confirmMenu,
      menuIds: {'rice'},
    );
    final row = await read();
    verify(
      row.menu.length == 1 &&
          row.needs.length == 1 &&
          row.skipped.contains(other.id) &&
          row.votesFor(other.id).length == 1,
      '筛选',
    );
    sources[meal] = row.needs.single;
  }
  await store.merge(u, sources);
  final batch = store.batches.first;
  final first = sources.keys.first;
  final row = (await store.load(u))[first]!;
  verify(row.needs.single.buyer == u.name, '跨餐采购');
  await store.write(u, first, row, TableAction.undo, item: row.needs.single);
  verify(await store.reverse(u, batch) == 1, '仅撤销未变化项');
  const order = (
    title: '盐',
    amount: 100000,
    unit: 'g',
    due: '2026-12-20',
    note: '测试',
  );
  await store.request(u, order);
  await store.load(u);
  await store.request(u, (
    title: '食盐',
    amount: 200000,
    unit: 'g',
    due: order.due,
    note: '',
  ), previous: store.custom.firstWhere((n) => n.ingredient == '盐'));
  await store.load(u);
  await store.archiveOrder(
    u,
    store.custom.firstWhere((n) => n.ingredient == '食盐'),
  );
  await store.load(u);
  await store.archiveOrder(
    u,
    store.archived.firstWhere((n) => n.ingredient == '食盐'),
    restore: true,
  );
  await store.load(u);
  verify(
    store.custom.any((n) => n.ingredient == '食盐' && n.amount == 200000),
    '订单恢复',
  );
  const timing = Timing(lunch: 650);
  final impact = await store.preview(u, timing);
  await store.applyTime(u, timing, impact.token);
  await store.load(u);
  verify(store.schedule.timing.lunch == 650, '时间设置');
  stdout.writeln('${store.runtimeType} 收藏、菜单、合并与撤销、订单、时段通过');
}

Future<void> main() async {
  await planning(LocalTable(clock: () => DateTime.utc(2026, 12, 17, 11, 30)));

  await features(LocalTable(clock: () => DateTime.utc(2026, 12, 17, 10)));

  await rotation();
  await family(LocalTable(clock: () => DateTime.utc(2026, 12, 17, 10)));

  await ideaOnly(LocalTable(clock: () => DateTime.utc(2026, 12, 17, 10)));
  await exercise(LocalTable(clock: () => DateTime.utc(2026, 12, 17, 10)));
  final node = await Process.start('node', [
    '--input-type=module',
    '-e',
    """
 import {server} from './api/mock.mjs'
 const app=server()
 app.listen(0,'127.0.0.1',()=>console.log(app.address().port))
 process.stdin.resume()
 process.stdin.on('end',()=>app.close())
 """,
  ], workingDirectory: Directory.current.parent.path);
  node.stderr.transform(utf8.decoder).listen(stderr.write);
  try {
    final port = await node.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 15));
    final client = MockTable(port: int.parse(port));
    try {
      await exercise(client);
      await ideaOnly(client, slot: Slot.dinner);
      await family(client);
      await features(client);
      await planning(client);
    } finally {
      client.close();
    }
  } finally {
    await node.stdin.close();
    await node.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        node.kill();
        return -1;
      },
    );
  }
}

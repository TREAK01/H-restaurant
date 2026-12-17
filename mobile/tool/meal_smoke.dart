import 'dart:io';
import 'dart:convert';

import 'package:hejiali/data/local_table.dart';
import 'package:hejiali/data/mock_table.dart';
import 'package:hejiali/domain/table.dart';

void verify(bool result, String message) {
  if (!result) throw StateError(message);
}

Future<void> exercise(TableStore store) async {
  const m = Meal.lunch;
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

Future<void> ideaOnly(TableStore store, {Meal m = Meal.lunch}) async {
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

Future<void> main() async {
  await ideaOnly(LocalTable());
  await exercise(LocalTable());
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
      await ideaOnly(client, m: Meal.dinner);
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

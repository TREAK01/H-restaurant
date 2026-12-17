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
  final initial = await read(Member.chef);
  final guest = await read(Member.guest);
  await store.write(
    Member.chef,
    m,
    initial,
    TableAction.submitVotes,
    const Serving(2, '少盐'),
  );
  await store.write(
    Member.guest,
    m,
    guest,
    TableAction.submitVotes,
    const Serving(3),
  );
  final row = await read(Member.chef);
  verify(row.halves == 5 && row.votes[Member.chef]?.note == '少盐', '份数或备注错误');
  verify(!(await read(Member.guest)).enabled.contains('confirmMenu'), '越权');
  try {
    await store.write(Member.chef, m, initial, TableAction.confirmMenu, null);
    throw StateError('旧版确认未被拒绝');
  } on TableError {
    /* expected */
  }
  await store.write(Member.chef, m, row, TableAction.confirmMenu, null);
  final confirmed = await read(Member.guest);
  verify(confirmed.need?.gramsScaled == 187500, '应为 187.5 g');
  await store.write(Member.guest, m, confirmed, TableAction.buy, null);
  final bought = await read(Member.chef);
  verify(bought.need?.name == '阿远', '购买人未记录');
  await store.write(
    Member.chef,
    m,
    bought,
    TableAction.submitVotes,
    const Serving(3),
  );
  final changed = await read(Member.guest);
  verify(
    changed.need!.review &&
        changed.need!.buyer == 'guest' &&
        changed.need!.gramsScaled == 225000,
    '采购复核丢失',
  );
  await store.write(Member.guest, m, changed, TableAction.review, null);
  final checked = await read(Member.guest);
  await store.write(Member.guest, m, checked, TableAction.undo, null);
  verify((await read(Member.chef)).need!.buyer == null, '撤销失败');
  await store.write(
    Member.chef,
    m,
    await read(Member.chef),
    TableAction.serve,
    null,
  );
  verify((await read(Member.chef)).phase == Phase.serving, '开饭失败');
  await store.write(
    Member.chef,
    m,
    await read(Member.chef),
    TableAction.cancelService,
    null,
  );
  verify((await read(Member.chef)).phase == Phase.confirmed, '取消开饭失败');
  await store.write(
    Member.chef,
    m,
    await read(Member.chef),
    TableAction.serve,
    null,
  );
  await store.write(
    Member.guest,
    m,
    await read(Member.guest),
    TableAction.endMeal,
    null,
  );
  verify((await read(Member.chef)).phase == Phase.ended, '结束失败');
  stdout.writeln('${store.runtimeType} 2.5 份 → 187.5 g → 复核 → 撤销 → 开饭与结束通过');
}

Future<void> main() async {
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

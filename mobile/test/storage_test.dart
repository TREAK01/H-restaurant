import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hejiali/data/archive.dart';
import 'package:hejiali/features/ordering/application/session.dart';
import 'package:hejiali/features/ordering/contract/selection.dart';

void main() {
  test('存档恢复草稿、菜单、购买人、图片和自定义餐截止', () async {
    final dir = await Directory.systemTemp.createTemp('hejiali-test');
    addTearDown(() => dir.delete(recursive: true));
    final archive = Archive(dir);
    var now = DateTime.utc(2026, 12, 17, 13);
    PreviewSession open() => PreviewSession(clock: () => now, archive: archive);
    final s = open();
    await s.refresh();
    await s.change((h) => h.addOption(s.user, Dictionary.slots, '下午茶'));
    final tea = (await s.book(
      '2026-12-17',
      s.house.slots.last,
      '',
      cutoff: DateTime.utc(2026, 12, 17, 16),
    ))!;
    await s.change((h) => h.task(s.user, '浇花'));
    await s.change((h) => h.saveProfile(s.user, '林', ['盐']));
    await s.change((h) => h.setMode(s.user, 'tasks', 'quiet'));
    s.visit((page: Destination.order, meal: tea));
    s.add(s.recipes.first);
    expect(await s.perform(tea, TableAction.submitVotes), isTrue);
    expect(await s.perform(tea, TableAction.confirmMenu), isTrue);
    expect(
      await s.perform(tea, TableAction.buy, item: s.rows[tea]!.needs.first),
      isTrue,
    );
    expect(await s.attach(Uint8List.fromList([1, 2, 3]), tea), isTrue);
    final key = s.house.photos.single.path;
    expect(await s.perform(tea, TableAction.serve), isTrue);
    final dinner = s.pair.last;
    s.visit((page: Destination.order, meal: dinner));
    s.add(s.recipes.last);
    await s.persist();
    s.dispose();
    now = DateTime.utc(2026, 12, 17, 16);
    final next = open();
    await next.refresh();
    expect(next.storageError, isNull);
    expect(next.rows[tea]!.phase, Phase.ended);
    expect(next.rows[tea]!.needs.first.buyer, 'chef');
    expect(next.house.tasks.first.title, '浇花');
    expect(next.house.name(next.user), '林');
    expect(next.house.preferences[next.user]!['tasks'], 'quiet');
    expect(next.hasDraft(dinner), isTrue);
    expect(archive.image(next.house.photos.single.path).existsSync(), isTrue);
    next.dispose();
    now = DateTime.utc(2027, 12, 17, 13);
    final expired = open();
    await expired.refresh();
    expect(expired.house.photos, isEmpty);
    expect(archive.image(key).existsSync(), isFalse);
    expect(expired.rows[tea]!.needs.first.buyer, 'chef');
    expired.dispose();
  });
  test('损坏存档不覆盖', () async {
    final dir = await Directory.systemTemp.createTemp('hejiali-test');
    addTearDown(() => dir.delete(recursive: true));
    final archive = Archive(dir);
    archive.file.writeAsStringSync('broken');
    final s = PreviewSession(archive: archive);
    await s.refresh();
    expect(s.storageError, isNotNull);
    expect(archive.file.readAsStringSync(), 'broken');
    s.dispose();
  });
}

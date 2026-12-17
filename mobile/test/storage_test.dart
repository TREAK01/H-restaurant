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

  test('菜单复用、时间预览失效与定时结束', () async {
    var now = DateTime.utc(2026, 12, 17, 11, 30);
    final s = PreviewSession(clock: () => now);
    await s.refresh();
    final meal = s.next!;
    s.visit((page: Destination.order, meal: meal));
    s.add(s.recipes.first);
    s.add(s.recipes[1]);
    await s.perform(meal, TableAction.submitVotes);
    s.selectDish(meal, s.recipes[1].id, false);
    await s.perform(meal, TableAction.confirmMenu);
    expect(s.rows[meal]!.needs.length, 1);
    const timing = Timing(lunch: 650, dinner: 670);
    final impact = await s.house.preview(s.user, timing);
    expect(impact.changes[meal.name], '过期');
    await s.perform(meal, TableAction.serve);
    expect(await s.reschedule(timing, impact.token), isFalse);
    now = now.add(const Duration(minutes: 90));
    await s.rotate();
    expect(s.rows[meal]!.phase, Phase.ended);
    expect(s.catalog('最近吃过', '').single.id, 'rice');
    final target = s.next!;
    s.visit((page: Destination.order, meal: target));
    s.add(s.recipes[1]);
    expect(await s.reuse(meal, target), isTrue);
    expect(s.selected.length, 2);
    expect(s.rows[target]!.orders, isEmpty);
    expect(await s.reuse(meal, target, recommend: true), isTrue);
    expect(s.rows[target]!.recommended, {'rice'});
    s.dispose();
  });

  test('0.5旧档升级保留身份，跨日过期与历史图片', () async {
    final dir = await Directory.systemTemp.createTemp('hejiali-old');
    addTearDown(() => dir.delete(recursive: true));
    final a = Archive(dir);
    var now = DateTime.utc(2026, 12, 17, 9);
    PreviewSession open() => PreviewSession(archive: a, clock: () => now);
    final s = open();
    await s.refresh();
    await s.switchUser(Member.guest);
    await s.change(
      (h) => h.request(s.user, (
        title: '面粉',
        unit: 'g',
        amount: 500000,
        due: '2026-12-17',
        note: '测试',
      )),
    );
    final old = a.read()!
      ..remove('timing')
      ..remove('batches')
      ..remove('archived');
    for (final m in old['members'].values) {
      m.remove('favorites');
    }
    for (final row in old['rows']) {
      row.remove('started');
      row.remove('skipped');
    }
    for (final r in old['catalog']) {
      r.remove('image');
    }
    await a.save(old);
    s.dispose();
    now = DateTime.utc(2026, 12, 18, 10);
    final restored = open();
    await restored.refresh();
    expect(restored.user, Member.guest);
    expect(restored.storageError, isNull);
    expect(restored.house.archived.single.ingredient, '面粉');
    expect(restored.house.custom, isEmpty);
    final image = await a.store(Uint8List.fromList([1, 2]));
    await restored.publish(
      Recipe('', '', '水果', '主食', const [], image: image, version: 0),
    );
    final dish = restored.recipes.last;
    await restored.change((h) => h.favorite(restored.user, dish.id, true));
    final m = restored.next!;
    restored.visit((page: Destination.order, meal: m));
    restored.add(dish);
    await restored.perform(m, TableAction.submitVotes);
    await restored.switchUser(Member.chef);
    await restored.perform(m, TableAction.confirmMenu);
    await restored.perform(m, TableAction.serve);
    await restored.perform(m, TableAction.endMeal);
    await restored.publish(
      Recipe(
        dish.id,
        dish.revision,
        '水果新版本',
        '主食',
        const [],
        version: dish.version,
      ),
    );
    restored.dispose();
    final again = open();
    await again.refresh();
    expect(again.rows[m]!.menu[dish.id]!.image, image);
    expect(a.image(image).existsSync(), isTrue);
    expect(again.house.favorites[Member.guest], contains(dish.id));
    again.dispose();
  });
}

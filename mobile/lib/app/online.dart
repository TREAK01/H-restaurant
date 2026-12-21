import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/gateway.dart';
import 'online_recipe.dart';
import 'online_records.dart';

const _vault = MethodChannel('hejiali/local');

class Online extends StatefulWidget {
  const Online({super.key});
  @override
  State<Online> createState() => _OnlineState();
}

class _OnlineState extends State<Online> {
  Gateway? api;
  bool busy = false,
      replace = false,
      refreshAgain = false,
      active = true,
      checking = true;
  String error = '';
  final pairing = TextEditingController(),
      code = TextEditingController(),
      name = TextEditingController();
  final drafts = <String, Map<String, Data>>{};
  final selected = <int, String>{};
  Map<String, Data> get draft => drafts.putIfAbsent(meal!['id'], () => {});
  Future<void> persist() async {
    final g = api;
    if (g == null || !mounted) return;
    await _vault.invokeMethod<void>(
      'writeSession',
      jsonEncode({
        'pairing': g.pairing,
        'token': g.token,
        'epoch': g.epoch,
        'drafts': {
          for (final e in drafts.entries)
            if (e.value.isNotEmpty) e.key: e.value,
        },
        'selected': {
          for (final e in selected.entries) e.key.toString(): e.value,
        },
      }),
    );
  }

  Data? me, hall, meal, own;
  List recipes = [], items = [], categories = [];
  int tab = 0;
  Timer? timer;
  WebSocket? socket;
  bool connecting = false;
  List photos = [];
  void retry(Gateway g) {
    if (!mounted || !active || api != g) return;
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => sync());
  }

  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onResume: () {
        active = true;
        sync();
      },
      onHide: () {
        active = false;
        disconnect();
      },
    );
    unawaited(
      run(() async {
        final saved = await _vault.invokeMethod<String>('readSession');
        checking = false;
        if (saved == null) return;
        final data = jsonDecode(saved);
        for (final entry in (data['drafts'] as Map? ?? {}).entries) {
          drafts[entry.key] = {
            for (final v in (entry.value as Map).entries)
              v.key: v.value as Data,
          };
        }
        for (final entry in (data['selected'] as Map? ?? {}).entries) {
          selected[int.parse(entry.key)] = entry.value;
        }
        final g = Gateway(data['pairing'], token: data['token'])
          ..epoch = data['epoch'];
        api = g;
        await g.verify();
        await load();
      }),
    );
  }

  void disconnect() {
    timer?.cancel();
    final ws = socket;
    socket = null;
    ws?.close();
  }

  @override
  void dispose() {
    active = false;
    lifecycle.dispose();
    disconnect();
    api?.close();
    for (final c in [pairing, code, name]) {
      c.dispose();
    }
    super.dispose();
  }

  void sync() {
    if (!mounted || !active || api == null) return;
    if (busy) {
      refreshAgain = true;
      return;
    }
    unawaited(run(load));
  }

  Future<void> listen(Gateway g) async {
    if (!mounted || !active || api != g || socket != null) return;
    if (connecting) return;
    connecting = true;
    retry(g);
    try {
      final ws = await g.subscribe();
      if (!mounted || !active || api != g || socket != null) {
        await ws.close();
        return;
      }
      socket = ws;
      timer?.cancel();
      void lost() {
        if (socket == ws) {
          socket = null;
          retry(g);
          sync();
        }
      }

      ws.pingInterval = const Duration(seconds: 20);
      ws.listen(
        (_) {
          sync();
        },
        onError: (Object _) => lost(),
        onDone: lost,
        cancelOnError: true,
      );
      sync();
    } on Exception {
      // The foreground timer retries failed subscriptions.
    } finally {
      connecting = false;
    }
  }

  Future<void> forget() async {
    disconnect();
    api?.close();
    api = null;
    me = null;
    hall = null;
    meal = null;
    own = null;
    drafts.clear();
    selected.clear();
    recipes = [];
    items = [];
    categories = [];
    photos = [];
    tab = 0;
    await _vault.invokeMethod<void>('clearSession');
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await work();
    } on FamilyFailure catch (e) {
      if (e.status == 401) {
        await forget();
        replace = true;
      }
      error = switch (e.code) {
        'VERSION_CONFLICT' => '家人刚更新了内容，请刷新核对后再试。',
        'CODE_UNAVAILABLE' => '一次性码已失效或用途不符。',
        'WRONG_FAMILY' => '家庭标识不一致，已停止连接。',
        'BINDING_RESULT_UNAVAILABLE' => '本次绑定已处理，请向管理员申请换机码。',
        'RESTORED' => '服务器已恢复，请重新核对绑定。',
        _ => e.status == 401 ? '登录已失效，请使用换机码。' : '操作未完成 · ${e.code}',
      };
    } on PlatformException {
      error = '无法使用系统安全存储，请检查设备。';
    } on Exception {
      error = '连接或输入异常。请核对证书和地址，刷新后确认操作结果。';
    } finally {
      checking = false;
      if (mounted) {
        setState(() {
          busy = false;
        });
        if (refreshAgain) {
          refreshAgain = false;
          sync();
        }
      }
    }
  }

  Future<void> connect() async {
    final data = jsonDecode(pairing.text.trim()) as Data;
    final fingerprint = sha256.convert(base64Decode(data['ca'])).toString();
    final g = Gateway(data);
    if (!await confirm('请与家庭服务器核对', '${g.origin}\n证书 SHA-256\n$fingerprint')) {
      g.close();
      return;
    }
    try {
      await g.verify();
      await g.join(code.text.trim(), name.text.trim(), replace: replace);
      await _vault.invokeMethod<void>(
        'writeSession',
        jsonEncode({'pairing': data, 'token': g.token, 'epoch': g.epoch}),
      );
      api = g;
      if (mounted) {
        pairing.clear();
        code.clear();
        name.clear();
      }
      await load();
    } finally {
      if (api != g) g.close();
    }
  }

  Future<void> load({int? next, String? desired}) async {
    final g = api!;
    if (me == null) {
      await g.verify();
    }
    final user = await g.call('me') as Data;
    if (DateTime.parse(user['session_expires_at'])
            .difference(DateTime.now())
            .inDays <
        7) {
      await g.call('sessions/current/renewals', body: {});
    }
    final h = await g.call('hall') as Data;
    final destination = next ?? tab;
    final options = (h['meals'] as List).map((m) => m['id']).toSet();
    final wanted = desired ?? selected[destination];
    final key = options.contains(wanted)
        ? wanted
        : destination == 1
        ? h['default_order_meal_id']
        : h['current_meal_id'];
    final result = await Future.wait([
      g.call('meals/$key'),
      g.call('meals/$key/my-votes'),
      g.call('recipes'),
      g.call('items'),
      g.call('categories'),
      g.call('meals/$key/photos'),
    ]);
    if (!mounted || api != g) return;
    tab = destination;
    selected[tab] = key;
    drafts.removeWhere((id, _) => !options.contains(id));
    me = user;
    hall = h;
    meal = result[0];
    own = result[1];
    recipes = result[2];
    items = result[3];
    categories = result[4];
    photos = result[5];
    if (socket == null) {
      unawaited(listen(g));
    }
  }

  Future<void> write(String path, Data data, {String method = 'POST'}) async {
    await api!.call(path, method: method, body: data);
    await load();
  }

  Future<bool> confirm(String title, String body) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: SelectableText(body)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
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
  }

  Future<String?> ask(String label) async {
    String value = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(autofocus: true, onChanged: (v) => value = v.trim()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (value.isNotEmpty) Navigator.pop(ctx, value);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Widget button(String label, Future<void> Function() action) =>
      FilledButton.tonal(
        onPressed: busy ? null : () => run(action),
        child: Text(label),
      );
  Widget form() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const Text(
        '欢迎加入合家里',
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 12),
      const Text('请在家庭电脑运行 start.bat。管理员在启动窗口按 B 键，或登录后台点击“生成绑定码”。'),
      const SizedBox(height: 16),
      TextField(
        controller: pairing,
        maxLines: 3,
        decoration: const InputDecoration(labelText: '家庭连接资料',helperText:'从管理员处复制 pairing.json 的全部内容'),
      ),
      SwitchListTile(
        title: const Text('换机找回原身份'),
        value: replace,
        onChanged: busy ? null : (v) => setState(() => replace = v),
      ),
      if (!replace)
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: '昵称'),
        ),
      const SizedBox(height: 12),
      TextField(
        controller: code,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(labelText: replace ? '换机码' : '绑定码（15 分钟内有效）'),
      ),
      const SizedBox(height: 16),
      button(replace ? '找回身份' : '加入家庭', connect),
    ],
  );
  String title(dynamic v) =>
      recipes.where((r) => r['id'] == v['recipe_id']).firstOrNull?['name'] ??
      '历史菜品';
  String get path => 'meals/${meal!['id']}';
  List get votes => meal!['votes'];
  Future<void> changeMeal(dynamic row) async {
    if (row['id'] == meal!['id']) return;
    if (tab == 1 && draft.isNotEmpty) {
      final keep = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('保留本餐草稿？'),
          content: const Text('保留后可切回本餐继续点菜。草稿不会自动提交。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('丢弃'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保留'),
            ),
          ],
        ),
      );
      if (keep == null) return;
      if (!keep) {
        draft.clear();
      }
    }
    await load(desired: row['id']);
    await persist();
  }

  List<Widget> dashboard() => [
    Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              '${meal!['slot_label']} · ${const {'open': '等待确认', 'confirmed': '菜单已定', 'serving': '用餐中', 'ended': '已结束', 'expired': '已过期'}[meal!['state']]}',
            ),
            subtitle: Text(meal!['idea'] ?? '家庭餐桌'),
          ),
          for (final v in votes)
            ListTile(
              title: Text(title(v)),
              subtitle: Text(
                '${v['display_name']} ${v['half_units'] == null ? '共享菜' : '${v['half_units'] / 2} 份'} ${v['note'] ?? ''}',
              ),
            ),
          if (votes.isEmpty) const ListTile(title: Text('还没有人点菜')),
        ],
      ),
    ),
    ListTile(
      title: const Text('任务大厅'),
      trailing: button('发布任务', () async {
        final t = await ask('任务内容');
        if (t != null) await write('tasks', {'title': t});
      }),
    ),
    for (final task in hall!['tasks'])
      CheckboxListTile(
        title: Text(task['title']),
        value: task['state'] == 'done',
        onChanged: busy
            ? null
            : (v) => run(
                () => write("tasks/${task['id']}", {
                  'expected_version': task['version'],
                  'state': v! ? 'done' : 'open',
                }, method: 'PUT'),
              ),
      ),
  ];
  Future<void> editRecipe(Data? source) async {
    final units = await api!.call('units') as List;
    if (categories.isEmpty ||
        source != null &&
            !categories.any((c) => c['id'] == source['category_id'])) {
      throw const FamilyFailure('CATEGORY_UNAVAILABLE');
    }
    if (!mounted) return;
    final result = await Navigator.push<Data>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            OnlineRecipe(categories: categories, units: units, recipe: source),
      ),
    );
    if (result != null && mounted) {
      await write(
        source == null ? 'recipes' : "recipes/${source['id']}/revisions",
        result,
      );
    }
  }

  Future<void> records(bool history) async {
    final rows = await api!.call(history ? 'meals' : 'me/messages') as List;
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FamilyRecords(
          client: api!,
          history: history,
          rows: history
              ? rows
                    .where((r) => ['ended', 'expired'].contains(r['state']))
                    .toList()
                    .reversed
                    .toList()
              : rows,
        ),
      ),
    );
    if (mounted) {
      await load();
    }
  }

  List<Widget> order() {
    final mine = {for (final x in own!['votes']) x['recipe_id']: x};
    final open = ['open', 'confirmed'].contains(meal!['state']);
    return [
      if (open)
        Wrap(
          spacing: 8,
          children: [
            button('新建菜谱', () => editRecipe(null)),
            button('随心菜', () async {
              final t = await ask('这顿吃什么');
              if (t != null) {
                await write('$path/idea', {
                  'body': t,
                  'expected_version': meal!['version'],
                }, method: 'PUT');
              }
            }),
          ],
        ),
      if(recipes.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(24),child:Text('家庭菜谱还是空的。点击“新建菜谱”添加第一道菜。'))),
      for (final r in recipes)
        Card(
          child: ListTile(
            onLongPress: busy ? null : () => run(() => editRecipe(r)),
            onTap: busy
                ? null
                : () => run(() async {
                    final units = await api!.call('units') as List;
                    if (!mounted) return;
                    final edit = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(r['name']),
                        content: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final p in r['parts'])
                                Text(
                                  "${p['purpose'] == 'ingredient' ? '食材' : '调味料'} · ${p['ingredient_text']} ${quantity(p['amount_scaled'])}${units.where((u) => u['id'] == p['unit_id']).firstOrNull?['symbol'] ?? ''}",
                                ),
                              if (r['instructions'] != '')
                                Text(r['instructions']),
                              if (r['notes'] != '') Text(r['notes']),
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('关闭'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('编辑菜谱'),
                          ),
                        ],
                      ),
                    );
                    if (edit == true && mounted) {
                      await editRecipe(r);
                    }
                  }),
            title: Text(r['name']),
            subtitle: Text(
              '${votes.where((v) => v['recipe_id'] == r['id']).length} 票 · ${mine.containsKey(r['id'])
                  ? '已提交'
                  : r['portion_mode'] == 'individual'
                  ? '按份'
                  : '共享菜'}',
            ),
            trailing: open
                ? IconButton(
                    icon: Icon(
                      draft.containsKey(r['id'])
                          ? Icons.check_circle
                          : Icons.add_circle_outline,
                    ),
                    onPressed: busy
                        ? null
                        : () async {
                            final id = r['id'];
                            if (draft.containsKey(id)) {
                              setState(() => draft.remove(id));
                              await run(persist);
                              return;
                            }
                            int? halves;
                            if (r['portion_mode'] == 'individual') {
                              final n = double.tryParse(
                                await ask('份数（以 0.5 份为单位）') ?? '',
                              );
                              if (n == null ||
                                  !n.isFinite ||
                                  n <= 0 ||
                                  n * 2 != (n * 2).round()) {
                                return;
                              }
                              halves = (n * 2).round();
                            }
                            if (mounted) {
                              setState(
                                () => draft[id] = {
                                  'recipe_id': id,
                                  'revision_id': r['revision_id'],
                                  'half_units': ?halves,
                                },
                              );
                              await run(persist);
                            }
                          },
                  )
                : null,
          ),
        ),
      if (draft.isNotEmpty && open)
        button('提交点餐 · ${draft.length} 道', () async {
          await api!.call(
            '$path/my-votes',
            method: 'PUT',
            body: {
              'votes': {...mine, ...draft}.values.toList(),
              'expected_version': own!['version'],
            },
          );
          draft.clear();
          await persist();
          await load();
        }),
    ];
  }

  List<Widget> kitchen() {
    final chef = (me!['roles'] as List).contains('chef');
    final dishes = {
      for (final v in votes)
        v['recipe_id']: {
          'recipe_id': v['recipe_id'],
          'revision_id': v['revision_id'],
        },
    };
    final version = {'expected_version': meal!['version']};
    return [
      ...dashboard().take(1),
      if (!chef) const Text('可在“我的”选择掌勺身份。'),
      if (chef && meal!['state'] == 'open')
        button('确认菜单', () async {
          if (await confirm('确认菜单', '按家人点菜和随心菜生成本餐菜单。')) {
            await write('$path/confirmations', {
              ...version,
              'dishes': dishes.values.toList(),
              'include_idea': meal!['idea'] != null,
            });
          }
        }),
      if (chef && meal!['state'] == 'confirmed')
        button('开饭', () async {
          if (await confirm('通知家人开饭？', '可能结束上一顿日常用餐，请先核对日期和未确认的菜。')) {
            await write('$path/services', {...version, 'confirm_impact': true});
          }
        }),
      if (chef && meal!['state'] == 'serving')
        Wrap(
          spacing: 8,
          children: [
            button('取消开饭', () => write('$path/service-cancellations', version)),
            button('结束用餐', () async {
              if (await confirm('结束用餐', '本餐将进入历史。')) {
                await write('$path/endings', {...version, 'confirmed': true});
              }
            }),
          ],
        ),
    ];
  }

  List<Widget> shopping() => [
    for (final rows in jointPurchases(items, meal!['id']).values)
      Card(
        child: ListTile(
          title: Text("跨餐采购 · ${rows.first['ingredient_text']}"),
          subtitle: Text(
            "${rows.length} 餐共 ${quantity(rows.fold<num>(0, (a, v) => a + (v['amount_scaled'] as num)))}${rows.first['unit_id'] ?? ''}",
          ),
          trailing: button('合并购买', () async {
            final meals = await api!.call('meals') as List;
            final details = [
              for (final i in rows)
                for (final m in meals)
                  if (m['id'] == i['meal_id'])
                    "${m['local_date']} ${m['slot_label']} · ${quantity(i['amount_scaled'])}${i['unit_id'] ?? ''}",
            ];
            if (await confirm(
              "确认已购买${rows.first['ingredient_text']}？",
              details.join('\n'),
            )) {
              final result = await api!.call(
                'batches',
                body: {
                  'items': [
                    for (final i in rows)
                      {
                        'item_id': i['id'],
                        'demand_id': i['demand_id'],
                        'expected_version': i['version'],
                      },
                  ],
                },
              );
              final id = result['batch_id'];
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('已合并购买'),
                    action: SnackBarAction(
                      label: '撤销',
                      onPressed: () {
                        if (mounted && !busy) {
                          run(
                            () => write('batches/$id/reversals', {
                              'confirmed': true,
                            }),
                          );
                        }
                      },
                    ),
                  ),
                );
              }
              await load();
            }
          }),
        ),
      ),

    if (photos.isNotEmpty)
      Wrap(
        children: [
          for (final photo in photos)
            IconButton(
              tooltip: '查看采购实拍',
              icon: const Icon(Icons.photo),
              onPressed: busy
                  ? null
                  : () => run(() async {
                      final image = await api!.preview(photo['file_id']);
                      if (mounted) {
                        await showDialog<void>(
                          context: context,
                          builder: (ctx) => Dialog(
                            child: InteractiveViewer(
                              child: Image.memory(image),
                            ),
                          ),
                        );
                      }
                    }),
            ),
        ],
      ),
    button('上传采购实拍', () async {
      final data = await _vault.invokeMethod<Uint8List>('gallery');
      if (data == null ||
          !await confirm('上传采购实拍？', '将当前选择的图片发送到家庭服务器，家人都能查看。')) {
        return;
      }
      final f = await api!.call('files', bytes: data);
      await write('$path/photos', {'file_id': f['file_id']});
    }),
    for (final i in items.where(
      (x) => x['meal_id'] == meal!['id'] || x['kind'] == 'custom',
    ))
      Card(
        child: ListTile(
          title: Text(i['ingredient_text']),
          subtitle: Text(
            '${i['stage'] == 'confirmed' ? '已确认' : '待确认'} · ${i['amount_scaled'] == null ? '按需' : i['amount_scaled'] / 1000}${i['unit_id'] ?? ''} ${i['buyer_name'] ?? ''}',
          ),
          trailing: i['status'] == 'bought' && !i['review_needed']
              ? const Icon(Icons.check_circle)
              : button(i['review_needed'] ? '复核' : '买了', () async {
                  if (i['review_needed'] &&
                      !await confirm('复核采购', '确认已核对最新用量？')) {
                    return;
                  }
                  await write("items/${i['id']}/purchases", {
                    'action': i['review_needed'] ? 'review' : 'buy',
                    'expected_version': i['version'],
                    'demand_id': i['demand_id'],
                  });
                }),
        ),
      ),
  ];
  Future<void> settings() async {
    final diets = await api!.call('me/diets');
    final prefs = await api!.call('me/preferences') as List;
    final current = prefs.where((x) => x['topic'] == 'meal').firstOrNull;
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('家庭设置')),
              for (final entry in {
                'diet': '忌口 · ${diets['keywords'].join('、')}',
                'category': '添加菜品分类',
                'unit': '添加计量单位',
                'slot': '添加用餐类型',
                'notify': '本机餐次提醒偏好',
              }.entries)
                ListTile(
                  title: Text(entry.value),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(ctx, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'notify') {
      final mode = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('提醒偏好（系统推送尚未接入）'),
          children: [
            for (final e in {
              'normal': '正常',
              'quiet': '静默',
              'inbox': '仅站内',
            }.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, e.key),
                child: Text(
                  '${e.value}${e.key == current?['mode'] ? ' ✓' : ''}',
                ),
              ),
          ],
        ),
      );
      if (mode != null) {
        await write('me/preferences', {
          'topic': 'meal',
          'mode': mode,
          'expected_version': current?['version'] ?? 0,
        }, method: 'PUT');
      }
      return;
    }
    final value = await ask(
      {
        'diet': '忌口以逗号分隔，输入“无”清空',
        'category': '菜品分类名称',
        'unit': '单位名称',
        'slot': '用餐类型名称',
      }[choice]!,
    );
    if (value == null) return;
    switch (choice) {
      case 'diet':
        await write('me/diets', {
          'keywords': value == '无'
              ? []
              : value
                    .split(RegExp('[,，、]'))
                    .map((x) => x.trim())
                    .where((x) => x.isNotEmpty)
                    .toSet()
                    .toList(),
          'expected_version': diets['version'],
        }, method: 'PUT');
      case 'category':
        await write('categories', {
          'label': value,
          'sort_order': categories.length,
        });
      case 'unit':
        await write('units', {'symbol': value});
      case 'slot':
        await write('slots', {
          'kind': 'custom',
          'label': value,
          'duration_min': 60,
        });
    }
  }

  List<Widget> profile() => [
    ListTile(title: Text(me!['nickname']), subtitle: Text(api!.origin.host)),
    Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: Text("消息中心 · ${hall!['unread_count']} 条未读"),
            onTap: busy ? null : () => run(() => records(false)),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('历史餐次'),
            onTap: busy ? null : () => run(() => records(true)),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('设置'),
            onTap: busy ? null : () => run(settings),
          ),
        ],
      ),
    ),
    for (final role in ['chef', 'buyer'])
      SwitchListTile(
        title: Text(role == 'chef' ? '掌勺' : '采购员'),
        value: me!['roles'].contains(role),
        onChanged: busy
            ? null
            : (v) => run(() async {
                final roles = Set<String>.from(me!['roles']);
                if (v) {
                  roles.add(role);
                } else {
                  roles.remove(role);
                }
                await write('me/roles', {
                  'roles': roles.toList(),
                  'expected_version': me!['version'],
                }, method: 'PUT');
              }),
      ),
    button('退出并解绑本机', () async {
      if (!await confirm('退出并解绑本机？', '本机草稿会清除。再次进入需由管理员签发换机码。')) return;
      await api!.call('bindings/current/revocations', body: {});
      await forget();
    }),
  ];
  @override
  Widget build(BuildContext context) {
    final ready = me != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(ready?const ['大厅','点餐','厨房','采购','我的'][tab]:'合家里'),
        actions: [
          if (api != null)
            IconButton(
              onPressed: busy ? null : sync,
              icon: const Icon(Icons.refresh),
              tooltip: '刷新',
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            if (error.isNotEmpty)
              Padding(padding: const EdgeInsets.all(10), child: Text(error)),
            if (ready && tab != 4)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final m in hall!['meals'])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text("${m['local_date']} ${m['slot_label']}"),
                          selected: m['id'] == meal!['id'],
                          onSelected: busy
                              ? null
                              : (_) => run(() => changeMeal(m)),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: ready
                  ? ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        dashboard,
                        order,
                        kitchen,
                        shopping,
                        profile,
                      ][tab](),
                    )
                  : checking
                  ? const SizedBox()
                  : api == null
                  ? form()
                  : Center(child: button('重新连接', load)),
            ),
          ],
        ),
      ),
      bottomNavigationBar: ready
          ? NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: busy
                  ? null
                  : (i) => run(() async {
                      await load(next: i);
                      await persist();
                    }),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  label: '大厅',
                ),
                NavigationDestination(
                  icon: Icon(Icons.restaurant_menu),
                  label: '点餐',
                ),
                NavigationDestination(
                  icon: Icon(Icons.soup_kitchen),
                  label: '厨房',
                ),
                NavigationDestination(
                  icon: Icon(Icons.shopping_basket_outlined),
                  label: '采购',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  label: '我的',
                ),
              ],
            )
          : null,
    );
  }
}

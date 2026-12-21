import 'package:material_ui/material_ui.dart';

import '../data/gateway.dart';

class FamilyRecords extends StatefulWidget {
  const FamilyRecords({
    super.key,
    required this.rows,
    required this.client,
    required this.history,
  });
  final List rows;
  final Gateway client;
  final bool history;
  @override
  State<FamilyRecords> createState() => _RecordsState();
}

class _RecordsState extends State<FamilyRecords> {
  bool saving = false;
  final names = <String, String>{};
  String error = '';
  Future<void> update(Future<void> Function() task) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      await task();
    } on FamilyFailure catch (e) {
      if (e.status == 401 && mounted) {
        Navigator.pop(context);
        return;
      }
      error = '内容已变化，请重新打开。';
    } on Exception {
      error = '连接失败，请稍后重试。';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> details(Data row) async {
    final menu = row['active_menu_id'] == null
        ? null
        : await widget.client.call(
            "meals/${row['id']}/menus/${row['active_menu_id']}",
          );
    final dishes = menu?['dishes'] ?? row['votes'];
    for (final d in dishes) {
      final revision = d['revision_id'];
      if (!names.containsKey(revision)) {
        names[revision] = (await widget.client.call(
          "recipes/${d['recipe_id']}/revisions/$revision",
        ))['name'];
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${row['local_date']} · ${row['slot_label']}"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (menu == null) const Text('未确认菜单，以下是点餐记录'),
              if ((menu ?? row)['idea'] != null) Text((menu ?? row)['idea']),
              for (final d in dishes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(names[d['revision_id']]!),
                  subtitle: Text(
                    [
                      for (final v in row['votes'])
                        if (v['revision_id'] == d['revision_id'])
                          [
                            v['display_name'],
                            if (v['half_units'] != null)
                              '${v['half_units'] / 2} 份',
                            v['note'],
                          ].whereType<String>().join(' · '),
                    ].join('\n'),
                  ),
                ),
              if (dishes.isEmpty && (menu ?? row)['idea'] == null)
                const Text('本餐没有点菜记录'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.history ? '历史餐次' : '消息中心')),
    body: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (saving) const LinearProgressIndicator(),
        if (error.isNotEmpty) Text(error),
        if (widget.rows.isEmpty)
          Center(child: Text(widget.history ? '还没有历史餐次' : '暂时没有消息')),
        for (final r in widget.rows)
          Card(
            child: widget.history
                ? ListTile(
                    title: Text("${r['local_date']} · ${r['slot_label']}"),
                    subtitle: Text(r['state'] == 'expired' ? '已过期' : '已结束'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: saving ? null : () => update(() => details(r)),
                  )
                : ListTile(
                    title: Text(r['title']),
                    subtitle: Text(r['body']),
                    trailing: IconButton(
                      tooltip: r['read_at'] == null ? '标为已读' : '标为未读',
                      icon: Icon(
                        r['read_at'] == null
                            ? Icons.mark_email_unread_outlined
                            : Icons.drafts_outlined,
                      ),
                      onPressed: saving
                          ? null
                          : () => update(() async {
                              final msg = await widget.client.call(
                                "me/messages/${r['id']}/read",
                                method: 'PUT',
                                body: {'read': r['read_at'] == null},
                              );
                              r['read_at'] = msg['read_at'];
                            }),
                    ),
                  ),
          ),
      ],
    ),
  );
}

Map<String, List> jointPurchases(List items, String meal) {
  final groups = <String, List>{};
  for (final item in items) {
    if (item['kind'] != 'auto' ||
        item['stage'] != 'confirmed' ||
        item['status'] != 'needed' ||
        item['review_needed'] == true ||
        item['has_unknown'] == true ||
        item['amount_scaled'] == null) {
      continue;
    }
    final key = jsonKey(item['ingredient_text'], item['unit_id']);
    (groups[key] ??= []).add(item);
  }
  groups.removeWhere(
    (_, rows) => rows.length < 2 || !rows.any((r) => r['meal_id'] == meal),
  );
  return groups;
}

String jsonKey(String name, String? unit) =>
    '${name.length}:$name${unit ?? ''}';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../features/ordering/contract/selection.dart';
import '../features/ordering/application/session.dart';

Future<String?> _entry(BuildContext context, String label) async {
  String value = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(label),
      content: TextField(
        autofocus: true,
        maxLength: label == '发布任务' ? 120 : 16,
        onChanged: (v) => value = v.trim(),
      ),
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

List<Widget> taskPanel(BuildContext context, PreviewSession s) {
  final tasks = s.house.tasks;
  Widget tile(Task t) => Card(
    child: CheckboxListTile(
      value: t.done,
      onChanged: (_) => s.change((h) => h.task(s.user, t.title, t)),
      title: Text(
        t.title,
        style: TextStyle(
          decoration: t.done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: Text('${s.house.name(t.author)} 发布'),
    ),
  );
  final done = tasks.where((t) => t.done);
  return [
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('任务大厅', style: Theme.of(context).textTheme.titleLarge),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('发布任务'),
          onPressed: () async {
            final text = await _entry(context, '发布任务');
            if (text != null && context.mounted) {
              await s.change((h) => h.task(s.user, text));
            }
          },
        ),
      ],
    ),
    if (tasks.every((t) => t.done)) const ListTile(title: Text('暂无待办任务')),
    for (final t in tasks.where((t) => !t.done)) tile(t),
    if (done.isNotEmpty)
      ExpansionTile(
        key: const PageStorageKey('completed'),
        title: Text('已完成 · ${done.length}'),
        children: done.map(tile).toList(),
      ),
  ];
}

Future<void> _pick(BuildContext context, PreviewSession s, [Meal? meal]) async {
  if (!s.canSave) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('图片仅支持可保存的本地预览，不上传到联调服务。')));
    return;
  }
  final method = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            title: Text('仅保存在本机'),
            subtitle: Text('采购实拍默认保留一年，照片不会自动标记已买。'),
          ),
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: const Text('拍照'),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_outlined),
            title: const Text('从相册选择'),
            onTap: () => Navigator.pop(ctx, 'gallery'),
          ),
        ],
      ),
    ),
  );
  if (method == null || !context.mounted) return;
  try {
    final bytes = await const MethodChannel('hejiali/local')
        .invokeMethod<Uint8List>(method);
    if (bytes != null && context.mounted) await s.attach(bytes, meal);
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法读取图片，请检查相机或相册权限')));
    }
  }
}

Widget profileAvatar(PreviewSession s, Member u) {
  final key = s.house.avatars[u];
  return CircleAvatar(
    child: key == null
        ? Text(s.house.name(u).characters.last)
        : ClipOval(
            child: Image.file(
              s.archive!.image(key),
              width: 42,
              height: 42,
              fit: BoxFit.cover,
              cacheWidth: 140,
              errorBuilder: (_, _, _) => const Icon(Icons.person),
            ),
          ),
  );
}

Widget photoStrip(
  BuildContext context,
  PreviewSession s,
  Meal m, {
  bool history = false,
}) {
  final photos = s.house.photos.where(
    (p) => p.meal == m.name && s.clock().isBefore(p.expires),
  );
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      if (!history && !s.rows[m]!.closed)
        TextButton.icon(
          onPressed: () => _pick(context, s, m),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('采购实拍'),
        ),
      for (final p in photos)
        InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text('${s.house.name(p.by)} · ${s.label(m)}'),
              content: Column(
                children: [
                  InteractiveViewer(
                    child: Image.file(
                      s.archive!.image(p.path),
                      errorBuilder: (_, _, _) => const Text('原图不可用'),
                    ),
                  ),
                  Text(
                    '${p.taken.toIso8601String().substring(0, 16).replaceFirst("T", " ")} · 北京时间',
                  ),
                  Text('保留至 ${dateOf(p.expires)}'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              s.archive!.image(p.path),
              cacheWidth: 200,
              width: 68,
              height: 68,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
    ],
  );
}

Future<void> _edit(BuildContext context, PreviewSession s) async {
  var nickname = s.house.name(s.user), diet = s.house.diets[s.user]!.join('、');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('编辑资料'),
      content: Column(
        children: [
          TextFormField(
            initialValue: nickname,
            maxLength: 16,
            decoration: const InputDecoration(labelText: '昵称'),
            onChanged: (v) => nickname = v.trim(),
          ),
          TextFormField(
            initialValue: diet,
            maxLines: 3,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: '忌口',
              helperText: '用顿号分隔，全家可见',
            ),
            onChanged: (v) => diet = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (nickname.isNotEmpty) Navigator.pop(ctx, true);
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    final keys = diet
        .split(RegExp(r'[、，,；;\n]'))
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    await s.change((h) => h.saveProfile(s.user, nickname, keys));
  }
}

Widget settingsPanel(BuildContext context, PreviewSession s) => Card(
  child: ExpansionTile(
    key: const PageStorageKey('settings'),
    title: const Text('设置'),
    leading: const Icon(Icons.settings_outlined),
    children: [
      for (final kind in Dictionary.values)
        ExpansionTile(
          key: PageStorageKey(kind),
          title: Text(kind.label),
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final v in s.house.options(kind)) Chip(label: Text(v)),
                ActionChip(
                  label: Text('添加${kind.label}'),
                  onPressed: () async {
                    final value = await _entry(context, '添加${kind.label}');
                    if (value != null && context.mounted) {
                      await s.change((h) => h.addOption(s.user, kind, value));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ExpansionTile(
        key: const PageStorageKey('preferences'),
        title: const Text('提醒偏好'),
        children: [
          const Text('站内消息始终保留。系统推送尚未接入。'),
          for (final t in topics.entries)
            DropdownButtonFormField<String>(
              key: ValueKey((
                s.user,
                t.key,
                s.house.preferences[s.user]![t.key],
              )),
              decoration: InputDecoration(labelText: t.value),
              initialValue: s.house.preferences[s.user]![t.key] ?? 'normal',
              items: [
                for (final v in modes.entries)
                  DropdownMenuItem(value: v.key, child: Text(v.value)),
              ],
              onChanged: (v) => s.change((h) => h.setMode(s.user, t.key, v!)),
            ),
        ],
      ),
    ],
  ),
);
Widget profileActions(BuildContext context, PreviewSession s) => Wrap(
  children: [
    TextButton.icon(
      onPressed: () => _edit(context, s),
      icon: const Icon(Icons.edit_outlined),
      label: const Text('编辑资料'),
    ),
    TextButton.icon(
      onPressed: () => _pick(context, s),
      icon: const Icon(Icons.face),
      label: const Text('更换头像'),
    ),
  ],
);

import '../../../app/pictures.dart';

import 'package:flutter/services.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';
import '../application/session.dart';

class _Line {
  _Line(Part p)
    : name = p.name,
      amount = p.amount == null ? '' : decimal(p.amount!),
      unit = p.unit,
      seasoning = p.seasoning;
  String name, amount, unit;
  final bool seasoning;
  Part get part => Part(
    name.trim(),
    amount.isEmpty ? null : (double.parse(amount) * 1000).round(),
    unit: unit,
    seasoning: seasoning,
  );
}

class Editor extends StatefulWidget {
  const Editor(this.session, this.recipe, {super.key});
  final PreviewSession session;
  final Recipe? recipe;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  final form = GlobalKey<FormState>();
  late final source = widget.recipe;
  late String title = source?.title ?? '',
      category = source?.category ?? widget.session.categories.first,
      instructions = source?.instructions ?? '',
      notes = source?.notes ?? '';
  late bool individual = source?.individual ?? false;
  late final parts = (source?.parts ?? <Part>[]).map(_Line.new).toList();
  Uint8List? replacement;
  late String? image = source?.image;
  bool saving = false;
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    if (replacement != null) {
      try {
        image = await widget.session.archive!.store(replacement!);
      } on Exception {
        if (mounted) {
          setState(() => saving = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('图片未保存，请检查存储空间')));
        }
        return;
      }
      if (!mounted) return;
    }
    final ok = await widget.session.publish(
      Recipe(
        source?.id ?? '',
        source?.revision ?? '',
        title.trim(),
        category,
        parts.map((p) => p.part).toList(),
        individual: individual,
        image: image,
        instructions: instructions.trim(),
        notes: notes.trim(),
        version: source?.version ?? 0,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.session.error!)));
    }
  }

  Widget field(
    String label,
    String initial,
    ValueChanged<String> change, {
    bool required = false,
  }) => TextFormField(
    initialValue: initial,
    decoration: InputDecoration(labelText: label),
    onChanged: change,
    maxLines: required ? 1 : null,
    validator: (v) => required && v!.trim().isEmpty ? '请填写$label' : null,
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(source == null ? '新建菜谱' : '编辑菜谱'),
      actions: [
        TextButton(onPressed: saving ? null : save, child: const Text('保存')),
      ],
    ),
    body: SafeArea(
      child: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (replacement != null)
                    Image.memory(
                      replacement!,
                      height: 70,
                      width: 70,
                      fit: BoxFit.cover,
                    )
                  else
                    Pictures.show(
                      context,
                      image,
                      const SizedBox.shrink(),
                      size: 70,
                    ),
                  TextButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final b = await pickPicture(
                              context,
                              widget.session,
                            );
                            if (b != null && mounted) {
                              setState(() => replacement = b);
                            }
                          },
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('菜谱图片'),
                  ),
                  if (image != null || replacement != null)
                    IconButton(
                      tooltip: '移除图片',
                      onPressed: () => setState(() {
                        image = null;
                        replacement = null;
                      }),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              field('菜名', title, (v) => title = v, required: true),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: '分类'),
                items: [
                  for (final c in {...widget.session.categories, category})
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => category = v!,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(individual ? '按份 · 个人选择份量' : '共享菜 · 按就餐人数'),
                value: individual,
                onChanged: (v) => setState(() => individual = v),
              ),
              for (final spice in [false, true]) ...[
                TextButton.icon(
                  onPressed: () => setState(
                    () => parts.add(_Line(Part('', null, seasoning: spice))),
                  ),
                  icon: const Icon(Icons.add_circle_outline),
                  label: Text(spice ? '添加调味料 · 不采购' : '添加食材 · 每人份'),
                ),
                for (final p in parts.where((p) => p.seasoning == spice))
                  Card(
                    key: ObjectKey(p),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: field(
                                  spice ? '调味料' : '食材',
                                  p.name,
                                  (v) => p.name = v,
                                  required: true,
                                ),
                              ),
                              IconButton(
                                onPressed: () =>
                                    setState(() => parts.remove(p)),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  initialValue: p.amount,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: '用量，留空为适量',
                                  ),
                                  onChanged: (v) => p.amount = v.trim(),
                                  validator: (_) =>
                                      p.amount.isEmpty ||
                                          RegExp(r'^\d{1,8}(\.\d{1,3})?$')
                                                  .hasMatch(p.amount) &&
                                              double.parse(p.amount) > 0
                                      ? null
                                      : '正数，最多三位小数',
                                ),
                              ),
                              DropdownButton<String>(
                                value: p.unit,
                                items: [
                                  for (final u in {
                                    ...widget.session.house.units,
                                    p.unit,
                                  })
                                    DropdownMenuItem(value: u, child: Text(u)),
                                ],
                                onChanged: (u) => setState(() => p.unit = u!),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              field('做法', instructions, (v) => instructions = v),
              field('备注与注意事项', notes, (v) => notes = v),
            ],
          ),
        ),
      ),
    ),
  );
}

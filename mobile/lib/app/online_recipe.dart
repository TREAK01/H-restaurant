import 'package:material_ui/material_ui.dart';

import '../data/gateway.dart';

String quantity(num? scaled) => scaled == null
    ? ''
    : (scaled / 1000).toString().replaceFirst(RegExp(r'\.0$'), '');
int? scaledAmount(String input) {
  final value = double.tryParse(input.trim());
  if (value == null ||
      !value.isFinite ||
      value <= 0 ||
      value > 1000000 ||
      !RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(input.trim())) {
    return null;
  }
  return (value * 1000).round();
}

class OnlineRecipe extends StatefulWidget {
  const OnlineRecipe({
    super.key,
    required this.categories,
    required this.units,
    this.recipe,
  });
  final List categories, units;
  final Data? recipe;
  @override
  State<OnlineRecipe> createState() => _RecipeState();
}

class _RecipeState extends State<OnlineRecipe> {
  final form = GlobalKey<FormState>();
  late final r = widget.recipe;
  late String name = r?['name'] ?? '',
      category = r?['category_id'] ?? widget.categories.first['id'],
      mode = r?['portion_mode'] ?? 'shared',
      notes = r?['notes'] ?? '',
      instructions = r?['instructions'] ?? '';
  late final List<Data> parts = [
    for (final p in r?['parts'] ?? [])
      {...Map<String, dynamic>.from(p), 'amount': quantity(p['amount_scaled'])},
  ];
  Widget section(String purpose, String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(purpose == 'ingredient' ? '填写每人用量，可留空' : '仅供烹饪参考，不加入采购'),
        trailing: IconButton(
          tooltip: '添加$title',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () => setState(
            () => parts.add({
              'purpose': purpose,
              'amount': '',
              'ingredient_text': '',
            }),
          ),
        ),
      ),
      for (final part in parts.where((p) => p['purpose'] == purpose))
        Card(
          key: ObjectKey(part),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: part['ingredient_text'],
                        decoration: InputDecoration(labelText: '$title名称'),
                        onChanged: (v) => part['ingredient_text'] = v.trim(),
                        validator: (v) => v!.trim().isEmpty ? '请输入名称' : null,
                      ),
                    ),
                    IconButton(
                      tooltip: '移除',
                      onPressed: () => setState(() => parts.remove(part)),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: part['amount'],
                        decoration: const InputDecoration(labelText: '每人用量'),
                        onChanged: (v) => part['amount'] = v.trim(),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) =>
                            v!.trim().isEmpty || scaledAmount(v) != null
                            ? null
                            : '请填正数，最多三位小数',
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 104,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: part['unit_id'] ?? 'g',
                        items: [
                          for (final u in widget.units)
                            DropdownMenuItem<String>(
                              value: u['id'],
                              child: Text(u['symbol']),
                            ),
                        ],
                        onChanged: (v) => part['unit_id'] = v,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
  void save() {
    if (!form.currentState!.validate()) return;
    Navigator.pop(context, <String, dynamic>{
      'name': name.trim(),
      'category_id': category,
      'portion_mode': mode,
      'notes': notes,
      'instructions': instructions,
      if (r != null) 'expected_version': r!['version'],
      if (r?['file_id'] != null) 'file_id': r!['file_id'],
      'parts': [
        for (final p in parts)
          {
            'purpose': p['purpose'],
            'ingredient_text': p['ingredient_text'],
            if (p['amount'] != '') ...{
              'unit_id': p['unit_id'] ?? 'g',
              'amount_scaled': scaledAmount(p['amount']),
            },
          },
      ],
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(r == null ? '新建菜谱' : '编辑菜谱')),
    body: Form(
      key: form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              initialValue: name,
              decoration: const InputDecoration(labelText: '菜名'),
              maxLength: 100,
              onChanged: (v) => name = v,
              validator: (v) => v!.trim().isEmpty ? '请填写菜名' : null,
            ),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: const InputDecoration(labelText: '菜品分类'),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem<String>(
                    value: c['id'],
                    child: Text(c['label']),
                  ),
              ],
              onChanged: (v) => category = v!,
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'shared', label: Text('共享菜')),
                ButtonSegment(value: 'individual', label: Text('按份')),
              ],
              selected: {mode},
              onSelectionChanged: (s) => setState(() => mode = s.single),
            ),
            section('ingredient', '食材'),
            section('seasoning', '调味料'),
            TextFormField(
              initialValue: instructions,
              decoration: const InputDecoration(labelText: '做法'),
              maxLines: 4,
              onChanged: (v) => instructions = v,
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: notes,
              decoration: const InputDecoration(labelText: '备注和注意事项'),
              maxLines: 3,
              onChanged: (v) => notes = v,
            ),
          ],
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(12),
      child: FilledButton(onPressed: save, child: const Text('保存菜谱')),
    ),
  );
}

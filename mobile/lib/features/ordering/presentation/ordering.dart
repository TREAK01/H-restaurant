import 'package:material_ui/material_ui.dart';

import '../contract/selection.dart';
import '../application/session.dart';
import 'order_card.dart';
import 'table_card.dart';
import 'editor.dart';

class Ordering extends StatefulWidget {
  const Ordering(this.session, this.tabs, this.run, {super.key});
  final PreviewSession session;
  final Widget tabs;
  final ValueChanged<TableAction> run;
  @override
  State<Ordering> createState() => _OrderingState();
}

class _OrderingState extends State<Ordering> {
  PreviewSession get s => widget.session;
  TableState get row => s.rows[s.meal]!;
  String query = '', category = '全部';
  void edit([Recipe? r]) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => Editor(s, r)),
  );
  Future<void> idea() async {
    String text = row.idea;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('随心菜'),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          maxLength: 160,
          maxLines: 4,
          onChanged: (v) => text = v,
          decoration: const InputDecoration(
            hintText: '一句话告诉家人吃什么，不加入菜谱或采购。清空可移除。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result != null && mounted && result != row.idea) {
      await s.perform(s.meal!, TableAction.editIdea, idea: result);
    }
  }

  void cart() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: FractionallySizedBox(
        heightFactor: .8,
        child: ListenableBuilder(
          listenable: s,
          builder: (_, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const Expanded(child: Text('我点的菜')),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('完成'),
                  ),
                ],
              ),
              if (s.selected.isEmpty) const Text('还没选菜，点 ＋ 加入'),
              for (final e in s.selected.entries)
                Card(
                  key: ValueKey(e.key),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${e.value.recipe.title} · ${e.value.recipe.individual ? "${Selection.format(e.value.halves)} 份" : "共享菜"}',
                              ),
                            ),
                            IconButton(
                              tooltip: '移除',
                              onPressed: () => s.remove(e.key),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                          ],
                        ),
                        TextFormField(
                          initialValue: e.value.note,
                          onChanged: (v) => s.note(e.key, v),
                          maxLines: null,
                          decoration: const InputDecoration(hintText: '给大厨留言'),
                        ),
                      ],
                    ),
                  ),
                ),
              TableCard(
                label: '家人已点',
                row: row,
                footer: const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final recipes = {for (final r in s.recipes) r.id: r, ...row.menu}.values
        .where(
          (r) =>
              r.matches(query) && (category == '全部' || category == r.category),
        );
    final list = [
      for (final hot in [true, false])
        ...recipes.where((r) => row.recommended.contains(r.id) == hot),
    ];
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      children: [
        if (!compact)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: widget.tabs,
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (text) => setState(() => query = text),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '菜名或食材',
                    prefixIcon: Icon(Icons.search),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(22)),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => edit(),
                tooltip: '新建菜谱',
                icon: const Icon(Icons.library_add_outlined),
              ),
              if (row.enabled.contains('editIdea'))
                TextButton(onPressed: idea, child: const Text('随心菜')),
            ],
          ),
        ),
        if (!compact && row.idea.isNotEmpty)
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  AlertDialog(scrollable: true, content: Text(row.idea)),
            ),
            child: Text(
              '随心菜 · ${row.idea}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: large ? 100 : 78,
                child: ListView(
                  children: [
                    for (final c in ['全部', ...s.categories])
                      GestureDetector(
                        onTap: () => setState(() => category = c),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          decoration: BoxDecoration(
                            color: c == category
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(c, textAlign: TextAlign.center),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('没有匹配的菜谱'))
                    : GridView.builder(
                        key: ValueKey((category, query)),
                        padding: const EdgeInsets.all(6),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              large || MediaQuery.sizeOf(context).width < 370
                              ? 1
                              : 2,
                          mainAxisExtent: large ? 360 : 240,
                          crossAxisSpacing: 6,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final r = list[i];
                          return OrderCard(
                            r: r,
                            row: row,
                            session: s,
                            edit: () => edit(
                              s.recipes
                                      .where((x) => x.id == r.id)
                                      .firstOrNull ??
                                  r,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        if (!compact)
          if (s.conflict)
            TextButton(onPressed: s.discard, child: const Text('订单已更新，丢弃草稿并刷新'))
          else
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  key: const Key('cart'),
                  onPressed: cart,
                  child: Text('我点的菜 · ${s.selected.length}'),
                ),
                if (row.enabled.contains('recommend'))
                  OutlinedButton(
                    onPressed: s.selected.isEmpty
                        ? null
                        : () => widget.run(TableAction.recommend),
                    child: const Text('厨师推荐'),
                  ),
                FilledButton(
                  onPressed: s.dirty
                      ? () => widget.run(TableAction.submitVotes)
                      : null,
                  child: Text(s.selected.isEmpty && s.dirty ? '提交撤票' : '提交点餐'),
                ),
              ],
            ),
      ],
    );
  }
}

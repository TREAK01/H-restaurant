import 'package:material_ui/material_ui.dart';

import '../features/ordering/application/session.dart';
import '../features/ordering/contract/selection.dart';
import '../features/ordering/presentation/order_card.dart';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final session = PreviewSession();
  bool prompting = false;
  static const icons = [
    Icons.home_outlined,
    Icons.restaurant_menu,
    Icons.soup_kitchen_outlined,
    Icons.shopping_basket_outlined,
    Icons.person_outline,
  ];

  Future<void> navigate(Destination page, [Meal? meal]) async {
    if (prompting) return;
    final to = (page: page, meal: meal);
    ExitDecision? decision;
    if (session.requiresDecision(to)) {
      prompting = true;
      try {
        decision = await showDialog<ExitDecision>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('离开前怎么处理？'),
            content: Text('${session.meal!.label}还有未提交的点菜。保留后可在本次预览中继续编辑。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, ExitDecision.cancel),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, ExitDecision.discard),
                child: const Text('丢弃草稿'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, ExitDecision.keep),
                child: const Text('保留草稿'),
              ),
            ],
          ),
        );
      } finally {
        prompting = false;
      }
      if (!mounted || decision == null || decision == ExitDecision.cancel) {
        return;
      }
    }
    setState(() => session.visit(to, decision: decision));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = session.page;
    final meal = session.meal;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return PopScope(
      canPop: page == Destination.hall,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !prompting) navigate(Destination.hall);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(page.label),
          actions: [
            if (!large)
              Padding(
                padding: const EdgeInsets.only(right: 18),
                child: Text('合家里 · 本地预览', style: theme.textTheme.labelLarge),
              ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          labelBehavior: large
              ? NavigationDestinationLabelBehavior.alwaysHide
              : NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: page.index,
          onDestinationSelected: (index) => navigate(Destination.values[index]),
          destinations: [
            for (final tab in Destination.values)
              NavigationDestination(
                icon: Icon(icons[tab.index]),
                label: tab.label,
                tooltip: tab.label,
              ),
          ],
        ),
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: ListView(
              key: ValueKey(page),
              padding: const EdgeInsets.all(16),
              children: [
                if (large) const Text('合家里 · 本地预览'),
                if (meal != null) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final option in Meal.values)
                        ChoiceChip(
                          label: Text(option.label),
                          selected: meal == option,
                          onSelected: (_) => navigate(page, option),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                switch (page) {
                  Destination.hall => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('家庭餐桌', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.dinner_dining,
                                size: 40,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(height: 12),
                              Text('今天晚餐', style: theme.textTheme.titleLarge),
                              const Text('用餐中 · 白米饭'),
                              const SizedBox(height: 18),
                              FilledButton(
                                onPressed: () =>
                                    navigate(Destination.order, Meal.breakfast),
                                child: const Text('预订明天早餐'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    navigate(Destination.purchase, Meal.dinner),
                                child: const Text('查看晚餐采购'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('任务大厅', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      const Text('暂无待办任务'),
                      const Divider(height: 40),
                      const Text('家庭 3D · 待开放'),
                    ],
                  ),
                  Destination.order => OrderCard(
                    value: session.selection,
                    adjust: (n) => setState(() => session.adjust(n)),
                    add: () => setState(session.add),
                    remove: () => setState(session.remove),
                  ),
                  Destination.kitchen => _Info(
                    title: '掌勺看板',
                    message: '${meal!.label} · 暂无备餐信息',
                  ),
                  Destination.purchase => _Info(
                    title: '采购清单',
                    message: '${meal!.label} · 暂无待买物品',
                  ),
                  Destination.profile => const _Info(
                    title: '家庭连接',
                    message: '尚未绑定家庭服务器',
                  ),
                },
                const SizedBox(height: 24),
                Text(
                  '预览数据仅在本次运行中保留，不会发送给家人。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.title, required this.message});
  final String title, message;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(message),
        ],
      ),
    ),
  );
}

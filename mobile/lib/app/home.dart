import '../design/theme.dart';
import '../data/archive.dart';
import 'family_controls.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../features/ordering/application/session.dart';
import '../features/ordering/contract/selection.dart';
import 'meal_pages.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.clock, this.archive});
  final Archive? archive;
  final DateTime Function() clock;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final session = PreviewSession(
    clock: widget.clock,
    archive: widget.archive,
  );
  Timer? rotation;
  late final AppLifecycleListener lifecycle;
  Timer? timer;
  OverlayEntry? notice;
  void clearNotice() {
    timer?.cancel();
    notice?.remove();
    notice?.dispose();
    notice = null;
  }

  bool prompting = false;
  int lastPage = 0;
  bool forward = true;
  static const icons = [
    Icons.home_outlined,
    Icons.restaurant_menu,
    Icons.soup_kitchen_outlined,
    Icons.shopping_basket_outlined,
    Icons.person_outline,
  ];

  Future<void> navigate(
    Destination page, [
    Meal? meal,
    Booking? booking,
  ]) async {
    if (prompting) return;
    clearNotice();
    final to = (page: page, meal: meal);
    ExitDecision? decision;
    if (session.requiresDecision(to) ||
        booking != null && session.page == Destination.order && session.dirty) {
      prompting = true;
      try {
        decision = await showDialog<ExitDecision>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('离开前怎么处理？'),
            content: Text(
              '${session.label(session.meal!)}还有未提交的点菜。保留后可在本次预览中继续编辑。',
            ),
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
    if (booking != null) {
      final target = await session.book(
        booking.date,
        booking.slot,
        booking.activity,
        cutoff: booking.cutoff,
      );
      if (!mounted || target == null) return;
      session.visit((page: page, meal: target), decision: decision);
    } else {
      session.visit(to, decision: decision);
    }
  }

  @override
  void initState() {
    super.initState();
    session.refresh();
    rotation = Timer.periodic(
      const Duration(seconds: 15),
      (_) => session.rotate(),
    );
    lifecycle = AppLifecycleListener(onResume: session.rotate);
  }

  @override
  void dispose() {
    clearNotice();
    rotation?.cancel();
    lifecycle.dispose();
    session.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String message) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('继续'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> perform(Meal meal, TableAction action, {Need? item}) async {
    final row = session.rows[meal]!;
    if (action == TableAction.submitVotes ||
        action == TableAction.confirmMenu) {
      final dishes = action == TableAction.submitVotes
          ? session.selected.values.map((v) => v.recipe)
          : row.dishes.values.where(
              (r) => session.menuFor(meal).contains(r.id),
            );
      final conflicts = [
        for (final r in dishes)
          if (session.house.warning(r).isNotEmpty)
            '${r.title} · ${session.house.warning(r)}',
      ];
      if (conflicts.isNotEmpty &&
          !await confirm(
            '家人忌口提醒',
            '${conflicts.join("\n")}\n仅依据已填写的名称和配料匹配，请与家人核对。',
          )) {
        return;
      }
      if (!mounted) return;
    }

    if (item?.actor != null &&
        item!.actor != session.user.name &&
        action != TableAction.review &&
        !await confirm('更正家人的采购记录？', '将修改「${item.ingredient}」的状态，原操作会保留记录。')) {
      return;
    }
    if (action == TableAction.serve &&
        row.impact &&
        !await confirm('确认开饭？', '本餐可能跨日期、有待确认菜或将结束上一顿普通餐。只采用已确认菜单。')) {
      return;
    }
    if (action == TableAction.endMeal &&
        !await confirm('结束用餐？', '将结束${session.label(meal)}。')) {
      return;
    }
    if (!mounted) return;
    final success = await session.perform(meal, action, item: item);
    if (!mounted || !success) return;
    clearNotice();
    final message = switch (action) {
      TableAction.submitVotes => '已提交 · ${session.label(meal)}',
      TableAction.confirmMenu => '菜单已确认，采购清单已更新',
      TableAction.recommend => '已将我点的菜设为推荐，点餐需单独提交',
      TableAction.buy => '已记录购买人：${session.house.name(session.user)}',
      _ => '本餐信息已更新',
    };
    notice = OverlayEntry(
      builder: (_) => Positioned(
        left: 16,
        right: 16,
        top: MediaQuery.paddingOf(context).top + 58,
        child: IgnorePointer(
          child: Material(
            color: Theme.of(context).colorScheme.inverseSurface,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(notice!);
    timer = Timer(const Duration(seconds: 2), clearNotice);
  }

  Future<void> source() async {
    if (await confirm(
          '切换预览数据？',
          '本地预览独立保留，离开模拟服务将清除联调草稿。模拟服务需先启动，并将设备端口 8173 转发至电脑。',
        ) &&
        mounted) {
      await session.switchSource();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, child) {
      final page = session.page;
      if (lastPage != page.index) {
        forward = page.index > lastPage;
        lastPage = page.index;
      }
      final now = session.rows.isEmpty ? widget.clock() : session.schedule.now;
      final c = Theme.of(context).colorScheme;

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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceContainer,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Text(
                    '${now.month}月${now.day}日 周${"一二三四五六日"[now.weekday - 1]}',
                    style: TextStyle(fontSize: 13, color: c.onSurfaceVariant),
                  ),
                ),

              if (session.rows.isNotEmpty)
                IconButton(
                  tooltip: '消息中心',
                  onPressed: session.busy
                      ? null
                      : () async {
                          final message = await messages(context, session);
                          if (message == null || !mounted) return;
                          final ok = await session.change(
                            (h) => h.markRead(session.user, message),
                          );
                          if (!mounted || !ok) return;
                          final m = session.rows.keys
                              .where((m) => m.name == message.mealId)
                              .firstOrNull;
                          if (message.title == "家庭任务") {
                            navigate(Destination.hall);
                          } else if (m == null) {
                            navigate(Destination.purchase);
                          } else if (session.rows[m]!.closed) {
                            navigate(Destination.order, m);
                          } else {
                            navigate(Destination.hall, m);
                          }
                        },
                  icon: Badge(
                    isLabelVisible: session.house.inbox.any((m) => !m.read),
                    label: Text(
                      session.house.inbox
                          .where((m) => !m.read)
                          .length
                          .toString(),
                    ),
                    child: const Icon(Icons.notifications_none),
                  ),
                ),

              IconButton(
                onPressed: session.busy ? null : session.refresh,
                icon: Icon(Icons.refresh, size: 21, color: c.onSurfaceVariant),
                tooltip: '刷新',
              ),
              TextButton(
                onPressed: () => navigate(Destination.profile),
                child: SizedBox(
                  width: large ? 36 : 48,
                  child: Text(
                    session.house.name(session.user),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
              ? null
              : NavigationBar(
                  labelBehavior: large
                      ? NavigationDestinationLabelBehavior.alwaysHide
                      : NavigationDestinationLabelBehavior.alwaysShow,
                  selectedIndex: page.index,
                  onDestinationSelected: (index) =>
                      navigate(Destination.values[index]),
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
            child: Column(
              children: [
                if (session.storageError != null) Text(session.storageError!),
                if (session.busy) const LinearProgressIndicator(),
                if (session.error case final msg?)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      msg,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Expanded(
                  child: AbsorbPointer(
                    absorbing: session.busy,
                    child: session.rows.isEmpty
                        ? const Center(child: Text('正在读取餐桌'))
                        : ClipRect(
                            child: PageArrival(
                              key: ValueKey(page),
                              forward: forward,
                              child: MealPages(
                                session: session,
                                navigate: navigate,
                                perform: perform,
                                onSource: source,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

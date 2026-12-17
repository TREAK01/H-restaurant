// <!-- Lucian UX/UI Prompt #039 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#039 -->
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

const _spring = Cubic(.34, 1.45, .64, 1);
const _ease = Cubic(.2, .8, .2, 1);

class Categories extends StatefulWidget {
  const Categories(this.labels, this.current, this.select, {super.key});
  final List<String> labels;
  final String current;
  final ValueChanged<String> select;
  @override
  State<Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<Categories> {
  List<String> get labels => widget.labels;
  String get current => widget.current;
  ValueChanged<String> get select => widget.select;
  final _nodes = <String, FocusNode>{};
  @override
  void didUpdateWidget(Categories oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final label
        in _nodes.keys.where((l) => !labels.contains(l)).toList()) {
      _nodes.remove(label)?.dispose();
    }
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final height = MediaQuery.textScalerOf(context).scale(14) > 18
        ? 92.0
        : 54.0;
    final index = labels.indexOf(current).clamp(0, labels.length - 1);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Stack(
          children: [
            AnimatedPositioned(
              top: height * index + 4,
              left: 4,
              right: 4,
              height: height - 8,
              duration: motion(context, 500),
              curve: _spring,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? colors.surfaceContainer
                      : Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x207f4826),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
              ),
            ),
            Column(
              children: [
                for (final label in labels)
                  Builder(
                    builder: (ctx) => Focus(
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        final k = event.logicalKey;
                        if (![
                          LogicalKeyboardKey.arrowUp,
                          LogicalKeyboardKey.arrowDown,
                          LogicalKeyboardKey.arrowLeft,
                          LogicalKeyboardKey.arrowRight,
                        ].contains(k)) {
                          return KeyEventResult.ignored;
                        }
                        final step =
                            k == LogicalKeyboardKey.arrowDown ||
                                k == LogicalKeyboardKey.arrowRight
                            ? 1
                            : -1;
                        final next =
                            (labels.indexOf(label) + step) % labels.length;
                        select(labels[next]);
                        _nodes[labels[next]]?.requestFocus();
                        return KeyEventResult.handled;
                      },
                      skipTraversal: true,
                      child: Semantics(
                        selected: label == current,
                        button: true,
                        child: InkWell(
                          focusNode: _nodes.putIfAbsent(
                            label,
                            () => FocusNode(debugLabel: label),
                          ),
                          borderRadius: BorderRadius.circular(32),
                          onTap: () => select(label),
                          onFocusChange: (v) {
                            if (v) {
                              Scrollable.ensureVisible(
                                ctx,
                                duration: motion(ctx, 180),
                              );
                            }
                          },
                          child: SizedBox(
                            height: height,
                            width: double.infinity,
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: motion(ctx, 350),
                                curve: _ease,
                                style: Theme.of(ctx).textTheme.labelLarge!
                                    .copyWith(
                                      fontSize: 14,
                                      height: 1.2,
                                      color: label == current
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                      fontWeight: label == current
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DishArrival extends StatelessWidget {
  const DishArrival(this.index, this.direction, this.child, {super.key});
  final int index, direction;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final delay = index.clamp(0, 7) * 45;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, 550 + delay),
      child: child,
      builder: (_, v, w) {
        final elapsed = v * (550 + delay) - delay;
        return Opacity(
          opacity: _ease.transform((elapsed / 350).clamp(0, 1)),
          child: FractionalTranslation(
            translation: Offset(
              direction *
                  .7 *
                  (1 - _spring.transform((elapsed / 550).clamp(0, 1))),
              0,
            ),
            child: w,
          ),
        );
      },
    );
  }
}

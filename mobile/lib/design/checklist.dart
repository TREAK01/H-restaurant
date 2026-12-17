// <!-- Lucian UX/UI Prompt #014 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#014 -->
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const _spring = Cubic(.34, 1.45, .64, 1);
const _ease = Cubic(.2, .8, .2, 1);

class PurchaseTitle extends StatelessWidget {
  const PurchaseTitle(this.text, this.done, this.toggle, {super.key});
  final String text;
  final bool done;
  final VoidCallback? toggle;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      duration: motion(context, 630),
      tween: Tween(end: done ? 1 : 0),
      builder: (_, v, child) {
        final strike = _ease.transform(((v * 630 - 180) / 450).clamp(0, 1));
        return Row(
          children: [
            IconButton(
              onPressed: toggle,
              tooltip: toggle == null
                  ? '采购状态'
                  : done
                  ? '撤销采购标记'
                  : '勾选已买',
              icon: CustomPaint(
                size: const Size.square(26),
                painter: _Tick(v, c.secondary, c.outline),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Stack(
                  children: [
                    Text(
                      text,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: done ? c.onSurfaceVariant : c.onSurface,
                      ),
                    ),
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: strike,
                          child: Container(
                            height: 2,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Tick extends CustomPainter {
  _Tick(this.v, this.fill, this.line);
  final double v;
  final Color fill, line;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const center = Offset(13, 13);
    canvas.drawCircle(center, 12, paint);
    canvas.drawCircle(
      center,
      13 * _spring.transform((v * 630 / 450).clamp(0, 1)),
      paint
        ..color = fill
        ..style = PaintingStyle.fill,
    );
    final path = Path()
      ..moveTo(7, 13)
      ..lineTo(11, 17)
      ..lineTo(19, 9);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(
        0,
        metric.length * _ease.transform(((v * 630 - 120) / 350).clamp(0, 1)),
      ),
      paint
        ..color = Colors.white
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Tick old) =>
      old.v != v || old.fill != fill || old.line != line;
}

class ProgressRing extends StatelessWidget {
  const ProgressRing(this.done, this.total, {super.key});
  final int done, total;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final all = done == total;
    return Semantics(
      label: '已备齐 $done 项，共 $total 项',
      child: SizedBox.square(
        dimension: 46,
        child: Stack(
          alignment: Alignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: done / total),
              duration: motion(context, 700),
              curve: _spring,
              builder: (_, v, _) => CustomPaint(
                size: const Size.square(44),
                painter: _Ring(
                  v,
                  c.outlineVariant,
                  all ? c.secondary : c.primary,
                ),
              ),
            ),
            AnimatedScale(
              scale: all ? 0.5 : 1,
              duration: motion(context, 500),
              curve: _spring,
              child: AnimatedOpacity(
                opacity: all ? 0 : 1,
                duration: motion(context, 300),
                child: Text(
                  '$done/$total',
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            AnimatedScale(
              scale: all ? 1 : 0,
              duration: motion(context, 550),
              curve: _spring,
              child: CircleAvatar(
                radius: 14,
                backgroundColor: c.secondary,
                child: Icon(Icons.check, size: 18, color: c.onSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.v, this.bg, this.fg);
  final double v;
  final Color bg, fg;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = bg
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const rect = Rect.fromLTWH(2, 2, 40, 40);
    canvas.drawOval(rect, p);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * v.clamp(0, 1),
      false,
      p..color = fg,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.v != v || old.bg != bg || old.fg != fg;
}

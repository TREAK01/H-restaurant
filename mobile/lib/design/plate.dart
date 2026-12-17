import 'package:material_ui/material_ui.dart';

import 'dart:math' as math;

class Plate extends StatelessWidget {
  const Plate(this.id, {super.key, this.width = 96});
  final String id;
  final double width;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, width * .76), painter: _Art(id));
}

class _Art extends CustomPainter {
  _Art(this.id);
  final String id;
  @override
  bool shouldRepaint(_Art old) => id != old.id;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 120);
    const ink = Color(0xff4c3524),
        cream = Color(0xfffffae8),
        orange = Color(0xffdf6837),
        gold = Color(0xffffc655),
        leaf = Color(0xff6f934f);
    final p = Paint()..isAntiAlias = true;
    void shape(Path path, Color color, [double edge = 1.7]) {
      c.drawPath(
        path,
        p
          ..color = color
          ..style = PaintingStyle.fill,
      );
      if (edge > 0) {
        c.drawPath(
          path,
          p
            ..style = PaintingStyle.stroke
            ..strokeWidth = edge
            ..strokeJoin = StrokeJoin.round
            ..color = ink,
        );
      }
    }

    void oval(
      double x,
      double y,
      double rx,
      double ry,
      Color color, [
      double edge = 0,
    ]) => shape(
      Path()..addOval(
        Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
      ),
      color,
      edge,
    );
    void line(Path path, Color color, double width) => c.drawPath(
      path,
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color
        ..strokeCap = StrokeCap.round,
    );
    oval(60, 79, 43, 6, const Color(0x264c2810));
    if (id == 'pot') {
      for (final x in [8.0, 92.0]) {
        shape(
          Path()..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 42, 20, 9),
              const Radius.circular(4),
            ),
          ),
          gold,
        );
      }
      shape(
        Path()
          ..moveTo(17, 39)
          ..lineTo(103, 39)
          ..quadraticBezierTo(100, 77, 84, 77)
          ..lineTo(36, 77)
          ..quadraticBezierTo(20, 77, 17, 39),
        orange,
      );
      line(
        Path()
          ..moveTo(27, 48)
          ..lineTo(30, 59),
        const Color(0xffffa170),
        4,
      );
      for (final x in [48.0, 72.0]) {
        oval(x, 57, 2.5, 3, ink);
      }
      for (final x in [40.0, 80.0]) {
        oval(x, 61, 4, 2, const Color(0xffffa588));
      }
      line(
        Path()
          ..moveTo(55, 60)
          ..quadraticBezierTo(60, 66, 65, 60),
        ink,
        2,
      );
      c.save();
      c.translate(2, -4);
      c.rotate(-.07);
      shape(
        Path()
          ..moveTo(15, 39)
          ..quadraticBezierTo(26, 11, 69, 18)
          ..quadraticBezierTo(92, 20, 104, 39)
          ..close(),
        gold,
      );
      oval(58, 15, 10, 5, orange, 1.7);
      shape(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(12, 37, 95, 6),
            const Radius.circular(3),
          ),
        ),
        cream,
      );
      c.restore();
      for (final x in [18.0, 96.0]) {
        line(
          Path()
            ..moveTo(x, 19)
            ..relativeCubicTo(-6, -6, 7, -7, 0, -14),
          const Color(0xffc8874b),
          2.5,
        );
      }
      return;
    }
    shape(
      Path()
        ..moveTo(13, 43)
        ..quadraticBezierTo(19, 80, 60, 78)
        ..quadraticBezierTo(101, 80, 107, 43)
        ..close(),
      const Color(0xffefcf9d),
    );
    oval(60, 42, 47, 26, cream, 1.8);
    oval(60, 42, 39, 20, const Color(0xfff0dcba), 1);
    if (id == 'rice') {
      for (final pos in [
        const Offset(60, 30),
        const Offset(43, 40),
        const Offset(77, 40),
        const Offset(60, 46),
      ]) {
        oval(pos.dx, pos.dy, 19, 14, Colors.white);
      }
      for (var i = 0; i < 19; i++) {
        oval(
          60 + math.sin(i * 4) * ((i % 6) + 1) * 4.5,
          36 + math.cos(i * 4) * ((i % 6) + 1) * 2.8,
          2,
          1,
          const Color(0xffe6d5b3),
        );
      }
    } else if (id == 'milk') {
      shape(
        Path()
          ..moveTo(40, 15)
          ..lineTo(80, 15)
          ..lineTo(76, 58)
          ..quadraticBezierTo(60, 67, 44, 58)
          ..close(),
        const Color(0xffc4ddd7),
      );
      oval(60, 15, 20, 6, cream, 1.5);
      oval(60, 39, 11, 11, cream);
      oval(60, 39, 6, 6, gold);
    } else {
      final soup = ['soup', 'porridge', 'noodle'].contains(id);
      if (soup) oval(60, 42, 39, 20, id == 'soup' ? orange : gold);
      for (var i = 0; i < 14; i++) {
        final a = i * 2.4;
        c.save();
        c.translate(
          60 + math.sin(a) * math.sqrt(i) * 8,
          41 + math.cos(a) * math.sqrt(i) * 4,
        );
        c.rotate(a * .55);
        final color = switch (id) {
          'greens' =>
            i % 4 == 0
                ? const Color(0xffb78354)
                : i.isEven
                ? leaf
                : const Color(0xffa6c86a),
          'chicken' => i.isEven ? gold : const Color(0xffb16a36),
          'tomato' => i.isEven ? gold : const Color(0xffe65934),
          'porridge' => i.isEven ? orange : cream,
          'noodle' => cream,
          'soup' => gold,
          _ => i.isEven ? leaf : orange,
        };
        if (id == 'noodle') {
          line(
            Path()
              ..moveTo(-14, 0)
              ..cubicTo(-6, -6, 6, 6, 14, 0),
            cream,
            2.2,
          );
        } else {
          oval(0, 0, soup ? 4 : 10, soup ? 2 : 6, color, soup ? 0 : .65);
          oval(-2, -2, 3, 1, const Color(0x55ffffff));
        }
        c.restore();
      }
    }
    for (var i = 0; i < 5; i++) {
      oval(37 + i * 11, 29 + math.sin(i * 4) * 7, 3, 1.6, leaf);
    }
  }
}

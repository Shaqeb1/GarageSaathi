import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';

/// A small enamel-style garage illustration. Only the artwork moves, so the
/// amount and actions remain readable throughout the entrance.
class WorkshopCar extends StatelessWidget {
  const WorkshopCar({super.key});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
        child: ClipRect(
            child: RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        duration: ClassicMotion.effective(context, const Duration(milliseconds: 620)),
        curve: ClassicMotion.easePanel,
        tween: Tween(begin: still ? 1 : 0, end: 1),
        builder: (context, value, _) => CustomPaint(
          painter: _Coupe(value),
          size: Size.infinite,
        ),
      ),
    )));
  }
}

class _Coupe extends CustomPainter {
  const _Coupe(this.progress);
  final double progress;

  @override
  void paint(Canvas c, Size size) {
    final scale = math.min(size.width / 250, size.height / 118);
    c.translate(size.width - 250 * scale, (size.height - 118 * scale) / 2);
    c.scale(scale);
    const dark = Color(0xff0d3636);
    const body = Color(0xff94e4c2);
    const chrome = Color(0xffe1ffdf);
    const glass = Color(0xff1c5956);
    const gold = Color(0xffffd087);
    Paint fill(Color color) => Paint()..color = color;
    void line(double x, double y, double endX, double endY, Color color, [double width = 1.4]) {
      c.drawLine(
          Offset(x, y),
          Offset(endX, endY),
          fill(color)
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round);
    }

    c.drawCircle(const Offset(153, 60), 54, fill(const Color(0x2556c08f)));
    for (final x in [32.0, 194.0, 222.0]) {
      final y = x == 194 ? 20.0 : 42.0;
      line(x - 3, y, x + 3, y, chrome);
      line(x, y - 3, x, y + 3, chrome);
    }
    line(4, 82, 242, 82, const Color(0x4daae5ce));
    line(12, 105, 236, 105, const Color(0x77a7dfc3));
    line(54, 111, 162, 111, const Color(0x4da7dfc3));
    c.translate((1 - progress) * 52, 0);
    c.drawOval(const Rect.fromLTWH(30, 93, 190, 12), fill(dark));
    final shell = Path()
      ..moveTo(19, 89)
      ..lineTo(21, 73)
      ..quadraticBezierTo(24, 62, 76, 57)
      ..lineTo(107, 35)
      ..cubicTo(116, 29, 152, 29, 165, 35)
      ..lineTo(199, 56)
      ..lineTo(226, 60)
      ..lineTo(226, 88)
      ..lineTo(213, 94)
      ..lineTo(32, 94)
      ..close();
    c.drawPath(shell, fill(body));
    c.drawPath(
        shell,
        fill(dark)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    c.drawPath(
        Path()
          ..moveTo(87, 57)
          ..lineTo(111, 38)
          ..quadraticBezierTo(115, 36, 135, 36)
          ..lineTo(135, 56)
          ..close(),
        fill(glass));
    c.drawPath(
        Path()
          ..moveTo(141, 36)
          ..quadraticBezierTo(158, 36, 163, 40)
          ..lineTo(187, 55)
          ..lineTo(141, 56)
          ..close(),
        fill(dark));
    line(117, 40, 105, 53, const Color(0x60e3fff5), 4);
    line(124, 40, 112, 53, const Color(0x60e3fff5));
    line(30, 68, 219, 61, chrome, 2);
    line(88, 88, 161, 88, glass, 2);
    line(137, 59, 137, 86, glass, 1);
    line(83, 62, 86, 86, glass, 1);
    line(121, 66, 130, 66, dark, 2.8);
    line(23, 75, 32, 75, gold, 6);
    line(220, 69, 225, 69, const Color(0xffec8755), 7);
    line(16, 87, 37, 87, chrome, 5);
    line(209, 87, 230, 87, chrome, 5);
    for (final x in [61.0, 185.0]) {
      c.save();
      c.translate(x, 86);
      c.rotate((1 - progress) * 52 / 19);
      for (final ring in [(21.0, glass), (19.0, dark), (12.0, chrome), (9.0, glass), (4.0, body)]) {
        c.drawCircle(Offset.zero, ring.$1, fill(ring.$2));
      }
      for (var i = 0; i < 6; i++) {
        c.rotate(math.pi / 3);
        line(0, 3, 0, 9, chrome, 1.5);
      }
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Coupe oldDelegate) => oldDelegate.progress != progress;
}

part of 'attendance_workspace.dart';

// A scalable skyline for the Today card. Draw it independently of the live time.
class _Skyline extends CustomPainter {
  const _Skyline(this.night);
  final bool night;
  @override
  void paint(Canvas canvas, Size size) {
    final sky = Offset.zero & size;
    canvas.drawRect(
        sky,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: night
                      ? const [
                          Color(0xff242051),
                          Color(0xff4942a3),
                          Color(0xff8870dc)
                        ]
                      : const [
                          Color(0xff312282),
                          Color(0xff6252cc),
                          Color(0xffa18af1)
                        ])
              .createShader(sky));
    final scale = math.min(size.height / 228, size.width / 412);
    canvas.save();
    canvas.clipRect(sky);
    canvas.translate(size.width - 400 * scale, size.height - 228 * scale);
    canvas.scale(scale);
    final paint = Paint();
    void rect(num x, num y, num w, num h, int color) => canvas.drawRect(
        Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()),
        paint..color = Color(color));
    void disc(double x, double y, double r, int color) =>
        canvas.drawCircle(Offset(x, y), r, paint..color = Color(color));
    final glow = Rect.fromCircle(center: const Offset(274, 175), radius: 220);
    canvas.drawRect(
        glow,
        Paint()
          ..shader = RadialGradient(colors: [
            night ? const Color(0xffe79bbf) : const Color(0xffffbf92),
            const Color(0x00fdadc9)
          ]).createShader(glow));
    for (var i = 0; i < 42; i++) {
      final x = (i * 137) % 395 + 2.0;
      final y = (i * i * 13) % 124 + 7.0;
      disc(x, y, i % 4 == 0 ? 1.2 : .65, 0x86ffffff);
      if (i % 10 == 1) {
        rect(x - 3, y - .5, 6, 1, 0x9cffffff);
        rect(x - .5, y - 3, 1, 6, 0x9cffffff);
      }
    }
    disc(274, 66, 48, 0x0dfff3de);
    disc(274, 66, 38, 0x19fff3de);
    if (night) {
      final moon = Path.combine(
          PathOperation.difference,
          Path()
            ..addOval(
                Rect.fromCircle(center: const Offset(274, 66), radius: 25)),
          Path()
            ..addOval(
                Rect.fromCircle(center: const Offset(285, 56), radius: 23)));
      canvas.drawPath(moon, paint..color = const Color(0xfffff4dd));
    } else {
      disc(274, 66, 25, 0xffffe7b9);
    }
    for (final cloud in [
      (148.0, 93.0, 1.0),
      (343.0, 53.0, .68),
      (226.0, 118.0, .6)
    ]) {
      canvas.save();
      canvas.translate(cloud.$1, cloud.$2);
      canvas.scale(cloud.$3);
      canvas.drawPath(
          Path()
            ..moveTo(-46, 0)
            ..quadraticBezierTo(-42, -7, -30, -6)
            ..cubicTo(-29, -17, -21, -20, -13, -16)
            ..cubicTo(-8, -36, 19, -31, 21, -11)
            ..quadraticBezierTo(32, -12, 37, -5)
            ..quadraticBezierTo(49, -6, 51, 0)
            ..close(),
          paint..color = const Color(0x33fffaff));
      canvas.restore();
    }
    canvas.drawPath(
        Path()
          ..moveTo(0, 155)
          ..quadraticBezierTo(118, 122, 206, 165)
          ..quadraticBezierTo(370, 100, 408, 130)
          ..lineTo(408, 232)
          ..lineTo(0, 232)
          ..close(),
        paint..color = const Color(0x4d5d4bb6));
    for (var i = 0; i < 26; i++) {
      final x = i * 16;
      final top = 141 + (i * 97) % 52;
      rect(x, top, 18, 228 - top, 0x595d50b7);
      rect(x + 3, top - 4, 10, 6, 0x515d50b7);
    }
    void tower(int x, int y, int w, int side, int color, int shadow) {
      rect(x, y, w, 232 - y, color);
      rect(x + w, y, side, 232 - y, shadow);
      rect(x + 4, y - 5, w - 8, 5, shadow);
      rect(x, y, w, 2, 0x88c1a4fb);
      for (int row = 0; row * 10 + y < 222; row++) {
        for (int j = 0; j * 9 + 10 < w; j++) {
          final seed = (row * 67 + j * 29 + x) % 13;
          rect(
              x + 5 + j * 9,
              y + 6 + row * 10,
              5,
              4,
              seed < 3
                  ? 0xffffd2a0
                  : seed < 7
                      ? 0x7db9aeff
                      : 0x60332973);
        }
      }
    }

    tower(99, 181, 42, 13, 0xff655cbb, 0xff50469d);
    tower(153, 131, 36, 13, 0xff524ca9, 0xff41398b);
    rect(162, 112, 1, 18, 0xff5046a6);
    tower(193, 163, 42, 16, 0xff6557bd, 0xff493fa0);
    tower(281, 126, 42, 15, 0xff6156be, 0xff443995);
    tower(326, 90, 45, 17, 0xff4f47ac, 0xff332c83);
    rect(358, 67, 1.4, 20, 0xff504497);
    disc(358.5, 67, 1.7, 0xffffc193);
    tower(246, 166, 54, 19, 0xff3d378c, 0xff2b2873);
    tower(379, 152, 40, 10, 0xff443b9d, 0xff322d86);
    for (var i = 0; i < 31; i++) {
      final x = 10 + i * 14.0;
      final y = 218 - (i * 13) % 23.0;
      rect(x - 1, y, 2, 230 - y, 0xff302b75);
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(x, y),
              width: 17 + (i % 3) * 3,
              height: 24 + (i % 5) * 4),
          paint..color = Color(i % 2 == 0 ? 0xff393284 : 0xff2d2976));
    }
    canvas.restore();
    canvas.drawRect(
        sky,
        Paint()
          ..shader = const LinearGradient(
              colors: [Color(0xff332b85), Color(0xe63e3495), Color(0x003d3291)],
              stops: [0, .32, .74]).createShader(sky));
  }

  @override
  bool shouldRepaint(_Skyline old) => old.night != night;
}

class _Dial extends CustomPainter {
  final Color tone, track;
  final double progress;
  const _Dial(this.tone, this.track, this.progress);
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 6;
    final ring = Rect.fromCircle(center: center, radius: r);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawCircle(center, r, pen);
    canvas.drawArc(
        ring, -math.pi / 2, progress * math.pi * 2, false, pen..color = tone);
    for (int i = 0; i < 60; i++) {
      final vector = Offset.fromDirection(math.pi * i / 30);
      pen
        ..color = i % 5 == 0
            ? tone.withValues(alpha: .70)
            : tone.withValues(alpha: .25)
        ..strokeWidth = i % 5 == 0 ? 2 : 1;
      canvas.drawLine(center + vector * (r - 14),
          center + vector * (r - (i % 5 == 0 ? 22 : 18)), pen);
    }
    final dot = center + Offset.fromDirection((progress * 2 - .5) * math.pi, r);
    canvas.drawCircle(dot, 7, Paint()..color = tone);
    canvas.drawCircle(dot, 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Dial old) =>
      old.progress != progress || old.tone != tone || old.track != track;
}

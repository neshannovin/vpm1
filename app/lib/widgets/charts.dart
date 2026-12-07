import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/status.dart';
import '../theme/themes.dart';

/// Dual-series smooth area chart (download + upload).
class TrafficSparkline extends StatelessWidget {
  const TrafficSparkline({super.key, required this.theme, required this.down, required this.up, this.height = 120});

  final ShavixTheme theme;
  final List<double> down;
  final List<double> up;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(theme, List.of(down), List.of(up))),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.t, this.down, this.up);
  final ShavixTheme t;
  final List<double> down;
  final List<double> up;

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = math.max(1024.0, [...down, ...up].fold<double>(0, math.max)) * 1.15;
    final grid = Paint()
      ..color = t.onSurface.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    _series(canvas, size, down, maxV, t.accent);
    _series(canvas, size, up, maxV, t.primary);
  }

  void _series(Canvas canvas, Size size, List<double> v, double maxV, Color color) {
    if (v.length < 2) return;
    final dx = size.width / (v.length - 1);
    Offset pt(int i) => Offset(i * dx, size.height - (v[i] / maxV) * size.height);
    final line = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < v.length; i++) {
      final p0 = pt(i - 1);
      final p1 = pt(i);
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      line.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    line.lineTo(pt(v.length - 1).dx, pt(v.length - 1).dy);
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.38), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    final last = pt(v.length - 1);
    canvas.drawCircle(last, 4, Paint()..color = color);
    canvas.drawCircle(last, 9, Paint()..color = color.withValues(alpha: 0.25));
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => true;
}

/// "Resolver constellation": every tunnel path is a star orbiting the core.
/// Brightness = score, size = throughput, flowing particles = live traffic.
class ResolverConstellation extends StatefulWidget {
  const ResolverConstellation({super.key, required this.theme, required this.resolvers, this.height = 230});

  final ShavixTheme theme;
  final List<ResolverInfo> resolvers;
  final double height;

  @override
  State<ResolverConstellation> createState() => _ResolverConstellationState();
}

class _ResolverConstellationState extends State<ResolverConstellation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _ConstellationPainter(widget.theme, widget.resolvers, _c.value),
          ),
        ),
      ),
    );
  }
}

class _ConstellationPainter extends CustomPainter {
  _ConstellationPainter(this.t, this.rs, this.phase);
  final ShavixTheme t;
  final List<ResolverInfo> rs;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = math.min(size.width, size.height) / 2 - 14;
    final a = phase * 2 * math.pi;

    // Orbits.
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(
        c,
        maxR * i / 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = t.onSurface.withValues(alpha: 0.06),
      );
    }

    final maxScore = rs.fold<double>(1, (m, r) => math.max(m, r.score));
    final maxKbps = rs.fold<double>(1, (m, r) => math.max(m, r.kbps));
    const golden = 2.399963229728653; // golden angle (rad)
    for (var i = 0; i < rs.length; i++) {
      final r = rs[i];
      final rank = (i + 1) / (rs.length + 1);
      final dist = maxR * (0.28 + 0.72 * math.sqrt(rank));
      final ang = i * golden + a * (0.15 + 0.05 * (i % 3));
      final p = c + Offset(math.cos(ang) * dist, math.sin(ang) * dist);
      final q = (r.score / maxScore).clamp(0.05, 1.0);
      final twinkle = 0.75 + 0.25 * math.sin(a * 6 + i * 1.7);
      final color = r.active ? Color.lerp(t.secondary, t.accent, q)! : t.onSurface.withValues(alpha: 0.35);

      if (r.active) {
        canvas.drawLine(
          c,
          p,
          Paint()
            ..strokeWidth = 1
            ..color = color.withValues(alpha: 0.18 * q),
        );
        // Particle travelling along the link; faster with more throughput.
        final speed = 0.6 + 2.5 * (r.kbps / maxKbps);
        final f = (phase * 12 * speed + i * 0.37) % 1.0;
        canvas.drawCircle(Offset.lerp(p, c, f)!, 1.8, Paint()..color = color.withValues(alpha: 0.9));
      }
      final starR = 2.2 + 4.0 * (r.kbps / maxKbps) + 1.5 * q;
      canvas.drawCircle(p, starR * 3.2, Paint()..color = color.withValues(alpha: 0.12 * twinkle));
      canvas.drawCircle(p, starR, Paint()..color = color.withValues(alpha: (0.45 + 0.55 * q) * twinkle));
    }

    // Core.
    canvas.drawCircle(
      c,
      16,
      Paint()
        ..shader = RadialGradient(colors: [Colors.white, t.primary, t.primary.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: 16)),
    );
  }

  @override
  bool shouldRepaint(covariant _ConstellationPainter old) => true;
}

/// Smoothly animates numeric changes.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, required this.format, this.style});
  final double value;
  final String Function(double) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

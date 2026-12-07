import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/themes.dart';

/// Frosted glass surface used across the app.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.theme,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.onTap,
    this.glow,
  });

  final ShavixTheme theme;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          if (glow != null)
            BoxShadow(color: glow!.withValues(alpha: 0.28), blurRadius: 28, spreadRadius: -6),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: r,
              child: Container(
                padding: padding,
                decoration: BoxDecoration(
                  borderRadius: r,
                  border: Border.all(color: theme.glassBorder),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      theme.glass,
                      theme.glass.withValues(alpha: theme.glass.a * 0.45),
                    ],
                  ),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen animated backdrop: gradient + drifting glow blobs + motif.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, required this.theme, required this.animate, this.energy = 0});

  final ShavixTheme theme;
  final bool animate;

  /// 0..1, brightens the scene while traffic flows.
  final double energy;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 60));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant AmbientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_c.isAnimating) _c.repeat();
    if (!widget.animate && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _AmbientPainter(widget.theme, _c.value, widget.energy),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.t, this.phase, this.energy);

  final ShavixTheme t;
  final double phase;
  final double energy;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: t.background,
        ).createShader(rect),
    );

    // Drifting glow blobs.
    final a = phase * 2 * math.pi;
    final blobs = <(Offset, double, Color)>[
      (Offset(size.width * (0.2 + 0.1 * math.sin(a)), size.height * (0.18 + 0.06 * math.cos(a * 2))), size.shortestSide * 0.55, t.secondary),
      (Offset(size.width * (0.85 + 0.08 * math.cos(a)), size.height * (0.55 + 0.1 * math.sin(a))), size.shortestSide * 0.6, t.primary),
      (Offset(size.width * (0.4 + 0.15 * math.sin(a * 3)), size.height * (0.95 + 0.04 * math.cos(a))), size.shortestSide * 0.5, t.accent),
    ];
    final intensity = (t.isDark ? 0.20 : 0.16) + 0.12 * energy;
    for (final (center, radius, color) in blobs) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [
            color.withValues(alpha: intensity),
            color.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    switch (t.motif) {
      case Motif.girih:
        _girih(canvas, size);
      case Motif.aurora:
        _aurora(canvas, size, a);
      case Motif.grid:
        _grid(canvas, size);
      case Motif.waves:
        _waves(canvas, size, a);
      case Motif.seeds:
        _seeds(canvas, size, a);
    }
  }

  /// Persian "khatam" 8-point star tiling (two squares rotated by 45°).
  void _girih(Canvas canvas, Size size) {
    const cell = 92.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = t.primary.withValues(alpha: t.isDark ? 0.07 : 0.10);
    final drift = phase * cell;
    for (double y = -cell; y < size.height + cell; y += cell) {
      for (double x = -cell; x < size.width + cell; x += cell) {
        final c = Offset(x + drift, y + drift * 0.5);
        _star(canvas, c, cell * 0.34, paint);
        canvas.drawCircle(c, cell * 0.12, paint);
      }
    }
  }

  void _star(Canvas canvas, Offset c, double r, Paint p) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final ang = i * math.pi / 8;
      final rr = i.isEven ? r : r * 0.62;
      final pt = c + Offset(math.cos(ang) * rr, math.sin(ang) * rr);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, p);
  }

  void _aurora(Canvas canvas, Size size, double a) {
    for (var band = 0; band < 3; band++) {
      final path = Path();
      final baseY = size.height * (0.22 + band * 0.12);
      path.moveTo(0, baseY);
      for (double x = 0; x <= size.width; x += 12) {
        final y = baseY +
            math.sin(x / size.width * 2 * math.pi * (1.2 + band * 0.4) + a * (1 + band)) * 38;
        path.lineTo(x, y);
      }
      path.lineTo(size.width, baseY + 160);
      path.lineTo(0, baseY + 160);
      path.close();
      final color = [t.primary, t.secondary, t.accent][band];
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.10), color.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(0, baseY - 40, size.width, 200)),
      );
    }
  }

  /// Synthwave perspective grid on the lower half.
  void _grid(Canvas canvas, Size size) {
    final horizon = size.height * 0.58;
    final p = Paint()
      ..strokeWidth = 1
      ..color = t.secondary.withValues(alpha: 0.12);
    final cx = size.width / 2;
    for (var i = -14; i <= 14; i++) {
      canvas.drawLine(Offset(cx + i * 18, horizon), Offset(cx + i * size.width * 0.18, size.height), p);
    }
    for (var i = 0; i < 14; i++) {
      final f = ((i + phase * 14) % 14) / 14;
      final y = horizon + (size.height - horizon) * f * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y),
          p..color = t.primary.withValues(alpha: 0.05 + 0.10 * f));
    }
  }

  void _waves(Canvas canvas, Size size, double a) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var i = 0; i < 7; i++) {
      final path = Path();
      final baseY = size.height * (0.3 + i * 0.1);
      for (double x = 0; x <= size.width; x += 8) {
        final y = baseY + math.sin(x / 90 + a * 2 + i) * (10 + i * 2);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, p..color = t.primary.withValues(alpha: 0.05 + i * 0.008));
    }
  }

  /// Pomegranate seeds: soft glossy dots on a hexagonal lattice.
  void _seeds(Canvas canvas, Size size, double a) {
    const step = 46.0;
    var row = 0;
    for (double y = 0; y < size.height + step; y += step * 0.86, row++) {
      for (double x = (row.isOdd ? step / 2 : 0); x < size.width + step; x += step) {
        final pulse = 0.5 + 0.5 * math.sin(a * 2 + x * 0.02 + y * 0.03);
        canvas.drawCircle(
          Offset(x, y),
          3 + pulse * 2,
          Paint()..color = t.primary.withValues(alpha: 0.05 + 0.06 * pulse),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter old) =>
      old.phase != phase || old.t.id != t.id || old.energy != energy;
}

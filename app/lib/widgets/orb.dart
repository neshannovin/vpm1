import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/themes.dart';

/// "Living Orb": a breathing energy core whose rings spin with throughput,
/// whose colour encodes tunnel health and which emits ripples while
/// connecting. Tap to connect / disconnect.
class LivingOrb extends StatefulWidget {
  const LivingOrb({
    super.key,
    required this.theme,
    required this.state,
    required this.health,
    required this.rate,
    required this.label,
    required this.sublabel,
    required this.onTap,
    this.size = 250,
  });

  final ShavixTheme theme;
  final String state;
  final int health;

  /// Bytes/s used to drive ring speed.
  final double rate;
  final String label;
  final String sublabel;
  final VoidCallback onTap;
  final double size;

  @override
  State<LivingOrb> createState() => _LivingOrbState();
}

class _LivingOrbState extends State<LivingOrb> with TickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  late final AnimationController _press = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 160), lowerBound: 0.0, upperBound: 1.0);
  double _angle = 0;
  double _time = 0;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _spin.addListener(_advance);
  }

  void _advance() {
    final now = _spin.lastElapsedDuration ?? Duration.zero;
    var dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt < 0 || dt > 0.2) dt = 0.016;
    // log-scaled speed: idle drift .. fast spin at ~1 MB/s
    final speed = 0.25 + math.min(3.0, math.log(1 + widget.rate / 4096) / math.ln2 * 0.35);
    _angle += dt * speed * (widget.state == 'idle' ? 0.4 : 1.0);
    _time += dt;
  }

  @override
  void dispose() {
    _spin.dispose();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.theme.orbColor(widget.state, widget.health);
    return GestureDetector(
      onTapDown: (_) => _press.forward(),
      onTapCancel: () => _press.reverse(),
      onTapUp: (_) {
        _press.reverse();
        widget.onTap();
      },
      child: Semantics(
        button: true,
        label: widget.label,
        child: AnimatedBuilder(
          animation: Listenable.merge([_spin, _press]),
          builder: (context, _) {
            final scale = 1 - 0.05 * _press.value;
            return Transform.scale(
              scale: scale,
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: Size.square(widget.size),
                      painter: _OrbPainter(
                        theme: widget.theme,
                        color: color,
                        state: widget.state,
                        angle: _angle,
                        time: _time,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 350),
                          child: Icon(
                            widget.state == 'connected'
                                ? Icons.shield_rounded
                                : Icons.power_settings_new_rounded,
                            key: ValueKey(widget.state == 'connected'),
                            size: widget.size * 0.2,
                            color: Colors.white,
                            shadows: [Shadow(color: color, blurRadius: 24)],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.label,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: widget.size * 0.075,
                            shadows: [Shadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8)],
                          ),
                        ),
                        Text(
                          widget.sublabel,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.82),
                            fontSize: widget.size * 0.05,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.theme,
    required this.color,
    required this.state,
    required this.angle,
    required this.time,
  });

  final ShavixTheme theme;
  final Color color;
  final String state;
  final double angle;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final breathing = 0.5 + 0.5 * math.sin(time * 1.6);
    final busy = state == 'connecting' || state == 'reconnecting';

    // Ripples while (re)connecting.
    if (busy) {
      for (var i = 0; i < 3; i++) {
        final f = ((time * 0.55) + i / 3) % 1.0;
        canvas.drawCircle(
          c,
          r * (0.55 + 0.45 * f),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = color.withValues(alpha: (1 - f) * 0.5),
        );
      }
    }

    // Outer halo.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          color.withValues(alpha: 0.38 + 0.18 * breathing),
          color.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Spinning comet rings.
    for (var i = 0; i < 3; i++) {
      final rr = r * (0.62 + i * 0.1);
      final rect = Rect.fromCircle(center: c, radius: rr);
      final dir = i.isEven ? 1 : -1;
      final start = angle * dir * (1 + i * 0.35) * 2 * math.pi;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(start);
      canvas.translate(-c.dx, -c.dy);
      canvas.drawArc(
        rect,
        0,
        math.pi * (1.1 - i * 0.2),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.2 - i * 0.6
          ..shader = SweepGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.9),
              Colors.white.withValues(alpha: 0.95),
            ],
            stops: const [0.0, 0.85, 1.0],
            endAngle: math.pi * (1.1 - i * 0.2),
          ).createShader(rect),
      );
      canvas.restore();
    }

    // Core sphere with glossy highlight.
    final coreR = r * (0.5 + 0.015 * breathing);
    final coreRect = Rect.fromCircle(center: c, radius: coreR);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 1.0,
          colors: [
            Color.lerp(color, Colors.white, 0.55)!,
            color,
            Color.lerp(color, theme.background.last, 0.65)!,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(coreRect),
    );
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.35),
    );
    // Specular highlight.
    canvas.drawOval(
      Rect.fromCenter(center: c + Offset(-coreR * 0.3, -coreR * 0.45), width: coreR * 0.9, height: coreR * 0.42),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.45), Colors.white.withValues(alpha: 0)],
        ).createShader(coreRect),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => true;
}

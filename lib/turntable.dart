import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'deck_controller.dart';

/// The spinning record. Thumb on it stops it, drag to scratch, let go to spin.
class Turntable extends StatefulWidget {
  const Turntable({super.key, required this.deck, required this.glow});

  final DeckController deck;
  final Color glow;

  @override
  State<Turntable> createState() => _TurntableState();
}

class _TurntableState extends State<Turntable>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Stopwatch _clock = Stopwatch()..start();
  double? _lastAngle;
  double _lastT = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => setState(() {}))..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _angle(Offset p, double size) =>
      math.atan2(p.dy - size / 2, p.dx - size / 2);

  double get _now => _clock.elapsedMicroseconds / 1e6;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      // 85% of the space, so the turntables sit a little smaller.
      final size = math.min(c.maxWidth, c.maxHeight) * 0.85;
      return GestureDetector(
        onPanDown: (d) {
          _lastAngle = _angle(d.localPosition, size);
          _lastT = _now;
          widget.deck.scratchStart();
        },
        onPanUpdate: (d) {
          final a = _angle(d.localPosition, size);
          var delta = a - (_lastAngle ?? a);
          if (delta > math.pi) delta -= 2 * math.pi;
          if (delta < -math.pi) delta += 2 * math.pi;
          _lastAngle = a;
          final t = _now;
          widget.deck.scratchMove(delta / (2 * math.pi), t - _lastT);
          _lastT = t;
        },
        onPanEnd: (_) => widget.deck.scratchEnd(),
        onPanCancel: () => widget.deck.scratchEnd(),
        child: CustomPaint(
          size: Size.square(size),
          painter: _PlatterPainter(
            turns: widget.deck.turns,
            glow: widget.glow,
            active: widget.deck.playing || widget.deck.touching,
          ),
        ),
      );
    });
  }
}

class _PlatterPainter extends CustomPainter {
  _PlatterPainter(
      {required this.turns, required this.glow, required this.active});

  final double turns;
  final Color glow;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    // Glow halo around the deck.
    canvas.drawCircle(
      c,
      r * 0.95,
      Paint()
        ..color = glow.withOpacity(active ? 0.6 : 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    // Charcoal platter.
    canvas.drawCircle(c, r * 0.95, Paint()..color = const Color(0xFF1C1C1F));

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(turns * 2 * math.pi);

    // Bright strobe lights around the rim.
    final dot = Paint()..color = glow.withOpacity(active ? 1 : 0.55);
    for (var i = 0; i < 60; i++) {
      final a = i / 60 * 2 * math.pi;
      canvas.drawCircle(
          Offset(math.cos(a), math.sin(a)) * (r * 0.905), r * 0.013, dot);
    }

    // Black vinyl with grooves.
    canvas.drawCircle(Offset.zero, r * 0.86, Paint()..color = const Color(0xFF0A0A0B));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF232327);
    for (var g = r * 0.38; g < r * 0.84; g += r * 0.022) {
      canvas.drawCircle(Offset.zero, g, groove);
    }

    // Glowing center label.
    canvas.drawCircle(Offset.zero, r * 0.30, Paint()..color = glow);
    final tp = TextPainter(
      text: TextSpan(
        text: 'BABY MAC',
        style: TextStyle(
          color: Colors.black,
          fontSize: r * 0.085,
          fontWeight: FontWeight.w900,
          letterSpacing: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -r * 0.17));

    // White cue stripe so you can see it spin.
    canvas.drawLine(
      Offset(r * 0.32, 0),
      Offset(r * 0.84, 0),
      Paint()
        ..color = Colors.white70
        ..strokeWidth = r * 0.015
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset.zero, r * 0.03, Paint()..color = const Color(0xFFDDDDDD));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlatterPainter old) => true;
}

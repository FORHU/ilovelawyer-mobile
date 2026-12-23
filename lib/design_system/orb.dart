import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Talk & Snap orb: a soft gold and rose sphere whose outline slowly
/// morphs while it breathes.
///
/// It stands for "the app is listening or reading". Give [level] (0–1) while
/// someone talks and the orb swells with their voice. When the phone asks for
/// less motion ([MediaQuery.disableAnimationsOf]) it is drawn still.
class Orb extends StatefulWidget {
  const Orb({super.key, this.size = 160, this.level, this.semanticLabel});

  /// Diameter in logical pixels, from 16 (an inline mark) to 240 (the welcome).
  final double size;

  /// The voice level, 0 to 1. Null when nobody is talking.
  final double? level;

  /// Read out by screen readers. Null keeps the orb decorative.
  final String? semanticLabel;

  /// Whether orbs move at all. Widget tests turn it off (test/flutter_test_config.dart) so a
  /// screen with an orb can settle; tests of the orb itself turn it back on.
  static bool moves = true;

  @override
  State<Orb> createState() => _OrbState();
}

class _OrbState extends State<Orb> with SingleTickerProviderStateMixin {
  // One 45 s loop holds whole cycles of the 9 s morph and the 5 s breath.
  static const _loop = Duration(seconds: 45);
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: _loop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (still) {
      _clock.stop();
      _clock.value = 0;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  bool get still =>
      !Orb.moves || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  Widget build(BuildContext context) {
    final size = widget.size.clamp(16, 240).toDouble();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final level = (widget.level ?? 0).clamp(0, 1).toDouble();
    Widget orb = AnimatedBuilder(
      animation: _clock,
      builder: (context, _) {
        final seconds = _clock.value * _loop.inSeconds;
        // Outline morph: 47%/53% and back over 9 s.
        final morph = still
            ? 0.0
            : (1 - math.cos(seconds / 9 * 2 * math.pi)) / 2;
        // Breath: 1 → 1.07 and back over 5 s.
        final breath = still
            ? 1.0
            : 1 + .035 * (1 - math.cos(seconds / 5 * 2 * math.pi));
        final talk = 1 + .12 * level;
        final a = .47 + .06 * morph, c = 1 - a;
        return Transform.scale(
          scale: breath * talk,
          child: CustomPaint(
            size: Size.square(size),
            painter: _OrbPainter(a: a, c: c, dark: dark),
          ),
        );
      },
    );
    orb = SizedBox.square(
      dimension: size,
      child: Center(child: orb),
    );
    final label = widget.semanticLabel;
    return label == null
        ? ExcludeSemantics(child: orb)
        : Semantics(
            label: label,
            image: true,
            child: ExcludeSemantics(child: orb),
          );
  }
}

class _OrbPainter extends CustomPainter {
  const _OrbPainter({required this.a, required this.c, required this.dark});

  /// The two corner proportions of the blob's outline.
  final double a, c;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    // border-radius: a c c a / c a a c, as the prototype's morph draws it.
    final shape = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.elliptical(w * a, h * c),
      topRight: Radius.elliptical(w * c, h * a),
      bottomRight: Radius.elliptical(w * c, h * a),
      bottomLeft: Radius.elliptical(w * a, h * c),
    );
    // Gold glow under the orb.
    canvas.drawRRect(
      shape.shift(Offset(0, h * .08)),
      Paint()
        ..color = const Color(0xffd9a94c).withValues(alpha: dark ? .22 : .32)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .12),
    );
    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawRect(rect, Paint()..color = const Color(0xffe9e5dc));
    void glow(Offset at, double reach, Color color) => canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(at.dx * 2 - 1, at.dy * 2 - 1),
          radius: reach,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(rect),
    );

    glow(const Offset(.62, .70), .58, const Color(0xccd9a94c));
    glow(const Offset(.30, .72), .55, const Color(0xbfe8aab4));
    glow(const Offset(.34, .28), .38, const Color(0xffffffff));
    // Inner shade along the lower edge, the prototype's inset shadow.
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xff8a6200).withValues(alpha: .14),
          ],
          stops: const [.55, 1],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.a != a || old.c != c || old.dark != dark;
}

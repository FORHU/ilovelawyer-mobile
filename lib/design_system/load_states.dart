import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Shared loading, empty and error states (Talk & Snap design screens 48-57).

/// Shimmering placeholder rows with a short line under them, read out by
/// screen readers. Still when the phone asks for less motion.
class LoadingNote extends StatelessWidget {
  const LoadingNote({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          label: message,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ExcludeSemantics(
                  child: Shimmer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBlock(height: 64, radius: 16),
                        SizedBox(height: 10),
                        ShimmerBlock(height: 14, widthFactor: .7),
                        SizedBox(height: 8),
                        ShimmerBlock(height: 14, widthFactor: .45),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                ExcludeSemantics(
                  child: Text(
                    message,
                    key: const Key('loading-note'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: b.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sweeps a soft highlight across the [ShimmerBlock]s inside it.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? b.sunk : const Color(0xffefede6);
    final shine = dark ? b.panel : const Color(0xfff7f6f2);
    return AnimatedBuilder(
      animation: _sweep,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (rect) {
          final x = _sweep.value * 3 - 1.5;
          return LinearGradient(
            begin: Alignment(x - 1, 0),
            end: Alignment(x + 1, 0),
            colors: [base, shine, base],
            transform: const _Slant(),
          ).createShader(rect);
        },
        child: child,
      ),
    );
  }
}

class _Slant extends GradientTransform {
  const _Slant();
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.rotationZ(math.pi / 24);
}

/// One grey placeholder bar or card inside a [Shimmer].
class ShimmerBlock extends StatelessWidget {
  const ShimmerBlock({
    super.key,
    required this.height,
    this.widthFactor = 1,
    this.radius = 8,
  });
  final double height, widthFactor, radius;
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: widthFactor,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: Brand.of(context).sunk,
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

/// Nothing here yet: a dashed card with a serif title, a short line and one
/// way forward.
class EmptyCard extends StatelessWidget {
  const EmptyCard({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.icon,
  });
  final String title, message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return CustomPaint(
      key: const Key('empty-card'),
      painter: _DashedBorder(color: b.inputLine, radius: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 28, color: b.accent),
              const SizedBox(height: 10),
            ],
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: display(20).copyWith(color: b.text),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.45, color: b.muted),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('empty-action'),
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder({required this.color, required this.radius});
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.5, dash = 6.0, gap = 4.0;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(stroke / 2),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}

/// Something didn't load: a red box with what happened, what to check, and a
/// way to try again.
class LoadError extends StatelessWidget {
  const LoadError({
    super.key,
    required this.title,
    required this.hint,
    required this.retryLabel,
    required this.onRetry,
  });
  final String title, hint, retryLabel;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final words = dark ? b.text : const Color(0xff8c1d18);
    return Center(
      child: Padding(
        key: const Key('load-error'),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: b.dangerSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: b.dangerLine),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: 22,
                      color: b.danger,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: words,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hint,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: words,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('load-retry'),
                          onPressed: onRetry,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: dark ? b.panel : surface,
                            foregroundColor: b.danger,
                            side: BorderSide(color: b.danger),
                          ),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: Text(retryLabel),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

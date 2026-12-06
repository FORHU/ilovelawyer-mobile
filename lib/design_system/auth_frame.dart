import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// The "iL" monogram and wordmark.
class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.size = 19});
  final double size;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    // A logo, not body text: it keeps its size when the reader enlarges text.
    return Semantics(
      label: 'ilovelawyer',
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size * 1.6,
              height: size * 1.6,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: b.accent.withValues(alpha: .75)),
              ),
              child: Text(
                'iL',
                style: display(size * .74).copyWith(color: b.accent),
              ),
            ),
            const SizedBox(width: 10),
            Text('ilovelawyer', style: display(size).copyWith(color: b.text)),
          ],
        ),
      ),
    );
  }
}

/// Concentric arcs radiating from the top-right corner of a screen.
/// Brass arcs in a corner of the auth and welcome screens.
class ArcsPainter extends CustomPainter {
  const ArcsPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width - 60, 60);
    const radii = [56.0, 104.0, 154.0, 206.0, 260.0];
    const alpha = [.5, .34, .22, .13, .07];
    for (var i = 0; i < radii.length; i++) {
      canvas.drawCircle(
        centre,
        radii[i],
        Paint()
          ..style = PaintingStyle.stroke
          ..color = color.withValues(alpha: alpha[i]),
      );
    }
    final dot = Paint()..color = color;
    canvas.drawCircle(centre + Offset.fromDirection(math.pi, 128), 3.5, dot);
  }

  @override
  bool shouldRepaint(ArcsPainter old) => old.color != color;
}

/// Shared layout for sign in, sign up and account recovery.
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.leading,
    this.trailing,
    this.progress,
    this.footer,
  });
  final String title;
  final String? eyebrow, subtitle;
  final Widget? leading, trailing, footer;

  /// (step, total) shown as a segmented bar under the header.
  final (int, int)? progress;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 340,
            child: ExcludeSemantics(
              child: CustomPaint(painter: ArcsPainter(b.accent)),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ?leading,
                          if (leading == null) const BrandLockup(),
                          const Spacer(),
                          ?trailing,
                        ],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 14),
                        StepBar(step: progress!.$1, total: progress!.$2),
                      ],
                      SizedBox(height: progress == null ? 72 : 30),
                      if (eyebrow != null) Eyebrow(eyebrow!),
                      const SizedBox(height: 12),
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: display(42).copyWith(color: b.text),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: b.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 26),
                      ...children,
                      if (footer != null) ...[
                        const SizedBox(height: 18),
                        footer!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Segmented progress bar: "Step 1 of 3".
class StepBar extends StatelessWidget {
  const StepBar({super.key, required this.step, required this.total});
  final int step, total;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      label: 'Step $step of $total',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < total; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: i < step ? b.accent : b.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Four-segment strength meter that follows the app's password rule.
class PasswordStrength extends StatelessWidget {
  const PasswordStrength({super.key, required this.value, required this.rule});
  final String value, rule;

  static int score(String pw) {
    if (pw.isEmpty) return 0;
    final met = [
      pw.length >= 10,
      RegExp('[a-z]').hasMatch(pw),
      RegExp('[A-Z]').hasMatch(pw),
      RegExp(r'\d').hasMatch(pw),
      RegExp('[^a-zA-Z0-9]').hasMatch(pw),
    ].where((x) => x).length;
    if (met == 5) return 4;
    return met >= 4 ? 3 : (met == 3 ? 2 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final s = score(value);
    final colours = [b.danger, b.accent, b.accent, b.success];
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      height: 4,
                      decoration: BoxDecoration(
                        color: i < s ? colours[s - 1] : b.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            rule,
            style: TextStyle(fontSize: 12, height: 1.45, color: b.muted),
          ),
        ],
      ),
    );
  }
}

/// Rounded back button used in screen headers.
class RoundBack extends StatelessWidget {
  const RoundBack({super.key, required this.onPressed, this.tooltip});
  final VoidCallback? onPressed;
  final String? tooltip;
  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip: tooltip ?? MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      side: BorderSide(color: Brand.of(context).line),
      minimumSize: const Size(44, 44),
    ),
    icon: const Icon(Icons.arrow_back, size: 18),
  );
}

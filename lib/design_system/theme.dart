import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

// Light ("paper") palette. Kept as constants for the few places that are
// always light, such as printed-paper illustrations. Screens should read
// colours from [Brand.of] so they follow the selected appearance.
const paper = Color(0xffecebe6);
const ink = Color(0xff252525);
const folderInk = Color(0xff242824);
const muted = Color(0xff6b6b6b);
const gold = Color(0xff8a6200);
const sand = Color(0xfff6efdf);
const rule = Color(0xffe8e8e8);
const surface = Colors.white;
const fileName = 'Payment receipt.jpg';

// Talk & Snap light tokens: the white ground and the shades on it.
const card = Color(0xfffafaf8);
const sunk = Color(0xfff2f1ec);
const inputRule = Color(0xffd8d8d8);
const highlight = Color(0xffd9a94c);

// Midnight Chambers (dark) palette, still used by the web landing story.
const night = Color(0xff0b0c0b);
const nightPanel = Color(0xff161814);
const nightRaised = Color(0xff1c1f1a);
const ivory = Color(0xfff3efe6);
const ivoryMuted = Color(0xffb9b4a9);
const ivoryFaint = Color(0xffa9a59b);
const brass = Color(0xffd8b66a);
const brassSoft = Color(0xffe5d2a3);
const ringBrass = Color(0xffa28b57);

/// Colour tokens shared by every screen, resolved for the current brightness.
@immutable
class Brand extends ThemeExtension<Brand> {
  const Brand({
    required this.canvas,
    required this.panel,
    required this.raised,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.onAccent,
    required this.line,
    required this.inverse,
    required this.onInverse,
    required this.success,
    required this.notice,
    required this.danger,
    required this.paper,
    required this.sunk,
    required this.inputLine,
    required this.highlight,
    required this.accentSoft,
    required this.successSoft,
    required this.successInk,
    required this.dangerSoft,
    required this.dangerLine,
    required this.noticeSoft,
  });

  final Color canvas, panel, raised, text, muted, faint, accent, onAccent;
  final Color line, inverse, onInverse, success, notice, danger;

  /// The warm ground of Home and the welcome, where the orb sits.
  final Color paper;

  /// A pressed-in shade for tracks, shimmer and neutral tags.
  final Color sunk;

  /// The border of text fields and outlined buttons, a step darker than [line].
  final Color inputLine;

  /// The bright gold of the orb and of highlights, never used for text.
  final Color highlight;

  /// Soft tints behind gold, green, red and amber content.
  final Color accentSoft, successSoft, dangerSoft, noticeSoft;

  /// Readable green text on [successSoft].
  final Color successInk;

  /// The border of an error box.
  final Color dangerLine;

  /// Text and accents drawn on a [raised] folder, which is dark in both modes.
  Color get onRaised => ivory;
  Color get onRaisedMuted => const Color(0xffc9c4b9);
  Color get onRaisedLabel => brassSoft;

  /// The warm dark palette of the Talk & Snap design.
  static const dark = Brand(
    canvas: Color(0xff15130f),
    panel: Color(0xff1d1a15),
    raised: Color(0xff1f1c17),
    text: Color(0xffece8df),
    muted: Color(0xffa8a296),
    faint: Color(0xff8a8478),
    accent: Color(0xffe0b45a),
    onAccent: Color(0xff15130f),
    line: Color(0xff322e26),
    inverse: Color(0xffece8df),
    onInverse: Color(0xff15130f),
    success: Color(0xff6cc08f),
    notice: Color(0xffe5c27a),
    danger: Color(0xffef7d73),
    paper: Color(0xff15130f),
    sunk: Color(0xff24211b),
    inputLine: Color(0xff433d33),
    highlight: Color(0xffe0b45a),
    accentSoft: Color(0xff2c2416),
    successSoft: Color(0xff15241b),
    successInk: Color(0xff8fd3a9),
    dangerSoft: Color(0xff2a1714),
    dangerLine: Color(0xff5a2a25),
    noticeSoft: Color(0xff2c2416),
  );

  /// The Talk & Snap light palette: white ground, near-white cards.
  static const light = Brand(
    canvas: surface,
    panel: card,
    raised: folderInk,
    text: ink,
    muted: Color(0xff6b6b6b),
    faint: Color(0xff63605a),
    accent: gold,
    onAccent: Colors.white,
    line: rule,
    inverse: folderInk,
    onInverse: Colors.white,
    success: Color(0xff2e8b57),
    notice: Color(0xff6d4d00),
    danger: Color(0xffb3261e),
    paper: Color(0xffecebe6),
    sunk: Color(0xfff2f1ec),
    inputLine: inputRule,
    highlight: Color(0xffd9a94c),
    accentSoft: sand,
    successSoft: Color(0xfff3f8f4),
    successInk: Color(0xff1f6b42),
    dangerSoft: Color(0xfffdf3f2),
    dangerLine: Color(0xffe8b4b0),
    noticeSoft: Color(0xfffbf5e6),
  );

  static Brand of(BuildContext context) =>
      Theme.of(context).extension<Brand>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  Brand copyWith() => this;

  @override
  Brand lerp(Brand? other, double t) => t < .5 ? this : (other ?? this);
}

/// Serif headings. Large sizes use the Display cut, smaller ones the Text cut.
TextStyle display(double size) => TextStyle(
  fontFamily: size >= 26 ? 'LibreCaslonDisplay' : 'LibreCaslonText',
  fontFamilyFallback: const ['LibreCaslonText', 'Pretendard', 'serif'],
  fontSize: size,
  height: size >= 26 ? 1.06 : 1.2,
  letterSpacing: size >= 26 ? -size * .03 : -.3,
  fontWeight: FontWeight.w400,
);
const bodyStyle = TextStyle(color: muted, fontSize: 16, height: 1.5);

/// Small letter-spaced brass label used above sections ("Your notes").
TextStyle eyebrowStyle(BuildContext context) => TextStyle(
  color: Brand.of(context).accent,
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 1.2,
  height: 1.3,
);

ThemeData brandTheme({Brightness brightness = Brightness.light}) {
  final dark = brightness == Brightness.dark;
  final b = dark ? Brand.dark : Brand.light;
  final scheme = ColorScheme.fromSeed(seedColor: gold, brightness: brightness)
      .copyWith(
        primary: b.accent,
        onPrimary: b.onAccent,
        secondary: b.accent,
        onSecondary: b.onAccent,
        surface: b.canvas,
        onSurface: b.text,
        onSurfaceVariant: b.muted,
        surfaceContainerLowest: b.canvas,
        surfaceContainerLow: b.panel,
        surfaceContainer: b.panel,
        surfaceContainerHigh: b.sunk,
        surfaceContainerHighest: dark ? const Color(0xff2a261f) : paper,
        primaryContainer: b.accentSoft,
        onPrimaryContainer: b.text,
        outline: dark ? const Color(0xff5a5346) : const Color(0xff8c8b84),
        outlineVariant: b.line,
        error: b.danger,
      );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Pretendard'],
  );
  TextStyle title(double size) => display(size).copyWith(color: b.text);
  const pill = StadiumBorder();
  final field = BorderRadius.circular(14);
  return base.copyWith(
    extensions: [b],
    scaffoldBackgroundColor: b.canvas,
    canvasColor: b.canvas,
    // Swipe back: the iPhone's left-edge slide, and on Android either the system back
    // gesture's preview or, on phones without that gesture, the same left-edge slide.
    // Named here so a Flutter upgrade can't change them.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: AndroidSwipeBackPageTransitionsBuilder(),
      },
    ),
    dividerColor: b.line,
    textTheme: base.textTheme
        .apply(bodyColor: b.text, displayColor: b.text)
        .copyWith(
          headlineLarge: title(40),
          headlineMedium: title(34),
          headlineSmall: title(28),
          titleLarge: title(22),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            color: b.text,
            fontWeight: FontWeight.w600,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            color: b.text,
            height: 1.45,
          ),
          bodySmall: base.textTheme.bodySmall?.copyWith(
            color: b.muted,
            height: 1.45,
          ),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: b.canvas,
      foregroundColor: b.text,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: title(22),
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    dividerTheme: DividerThemeData(color: b.line, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: b.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: b.line),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: b.accent,
      textColor: b.text,
      minVerticalPadding: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: b.panel,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: dark ? b.inputLine : const Color(0xffd9d9d9),
      dragHandleSize: const Size(38, 5),
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: b.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: title(24),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: pill,
      side: BorderSide(color: b.line),
      backgroundColor: Colors.transparent,
      selectedColor: b.inverse,
      checkmarkColor: b.onInverse,
      labelStyle: TextStyle(color: b.text, fontSize: 13),
      secondaryLabelStyle: TextStyle(color: b.onInverse, fontSize: 13),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: b.accent,
      linearTrackColor: b.line,
      circularTrackColor: b.line,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? b.panel : surface,
      labelStyle: TextStyle(color: b.muted),
      floatingLabelStyle: TextStyle(color: b.accent),
      hintStyle: TextStyle(color: b.faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: field,
        borderSide: BorderSide(color: b.inputLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: field,
        borderSide: BorderSide(color: b.inputLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: field,
        borderSide: BorderSide(color: b.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: field,
        borderSide: BorderSide(color: b.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: field,
        borderSide: BorderSide(color: b.danger, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: b.accent,
        foregroundColor: b.onAccent,
        disabledBackgroundColor: b.sunk,
        disabledForegroundColor: b.faint,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        minimumSize: const Size(48, 48),
        shape: pill,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: b.inverse,
        foregroundColor: b.onInverse,
        elevation: 0,
        minimumSize: const Size(48, 48),
        shape: pill,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: b.text,
        backgroundColor: dark ? Colors.transparent : surface,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        side: BorderSide(color: b.inputLine),
        shape: pill,
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: b.muted,
        minimumSize: const Size(48, 44),
        shape: pill,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: b.text,
        minimumSize: const Size(44, 44),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? b.accent : null,
      ),
      checkColor: WidgetStatePropertyAll(b.onAccent),
      side: BorderSide(color: b.muted, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(b.accent)),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? b.accent
            : (dark ? const Color(0xff3a3c37) : const Color(0xffc9c7c0)),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: b.panel,
        foregroundColor: b.muted,
        selectedBackgroundColor: b.inverse,
        selectedForegroundColor: b.onInverse,
        side: BorderSide(color: b.line),
        minimumSize: const Size(48, 46),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: b.text,
      unselectedLabelColor: b.muted,
      indicatorColor: b.accent,
      dividerColor: b.line,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(fontSize: 14),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: b.inverse,
      contentTextStyle: TextStyle(color: b.onInverse),
      actionTextColor: dark ? gold : highlight,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: b.canvas,
      surfaceTintColor: Colors.transparent,
      // The selected tab is told by its gold icon and label alone, as the design draws it.
      indicatorColor: Colors.transparent,
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? b.accent : b.muted,
          size: 22,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 11.5,
          color: s.contains(WidgetState.selected) ? b.accent : b.muted,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
        ),
      ),
    ),
  );
}

/// Concentric brass rings drawn in a corner of a folder. Purely decorative.
class RingsPainter extends CustomPainter {
  const RingsPainter({this.origin = Alignment.bottomRight});
  final Alignment origin;
  @override
  void paint(Canvas canvas, Size size) {
    final centre = origin.alongSize(size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ringBrass.withValues(alpha: .32);
    for (var r = 40.0; r <= 150; r += 22) {
      canvas.drawCircle(centre, r, paint);
    }
    final dotted = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ringBrass.withValues(alpha: .32);
    const r = 172.0;
    for (var a = 0.0; a < math.pi * 2; a += .05) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: r),
        a,
        .012,
        false,
        dotted,
      );
    }
  }

  @override
  bool shouldRepaint(RingsPainter oldDelegate) => oldDelegate.origin != origin;
}

/// A folder with a tab identifies a page or matter. Its outline is decorative.
class FolderCover extends StatelessWidget {
  const FolderCover(
    this.title, {
    super.key,
    this.contextLabel,
    this.detail,
    this.trailing,
    this.compact = false,
    this.status,
    this.footer,
    this.menu,
  });
  final String title;
  final String? contextLabel, detail;
  final Widget? trailing;

  /// Optional button at the end of the title row, e.g. a case's ⋯ menu.
  final Widget? menu;
  final bool compact;

  /// Optional row under a hairline at the foot of the folder, e.g. a case's next step.
  final Widget? footer;

  /// Optional coloured dot shown before [detail], e.g. an active case.
  final Color? status;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ClipPath(
            clipper: const _FolderTab(),
            child: SizedBox(
              width: compact ? 72 : 96,
              height: compact ? 12 : 16,
              child: ColoredBox(color: b.raised),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: b.raised,
            borderRadius: const BorderRadiusDirectional.only(
              topEnd: Radius.circular(18),
              bottomStart: Radius.circular(18),
              bottomEnd: Radius.circular(18),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: Theme.of(context).brightness == Brightness.dark
                      ? .5
                      : .12,
                ),
                blurRadius: 40,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadiusDirectional.only(
              topEnd: Radius.circular(18),
              bottomStart: Radius.circular(18),
              bottomEnd: Radius.circular(18),
            ),
            child: CustomPaint(
              painter: const RingsPainter(),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 16 : 22,
                  vertical: compact ? 12 : 22,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (contextLabel?.isNotEmpty == true)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    contextLabel!,
                                    style: TextStyle(
                                      color: b.onRaisedLabel,
                                      fontSize: 12,
                                      letterSpacing: .4,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: display(
                                    compact ? 24 : 34,
                                  ).copyWith(color: b.onRaised),
                                ),
                              ),
                              if (detail?.isNotEmpty == true)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Row(
                                    children: [
                                      if (status != null) ...[
                                        ExcludeSemantics(
                                          child: Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: status,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Flexible(
                                        child: Text(
                                          detail!,
                                          style: TextStyle(
                                            color: b.onRaisedMuted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (menu != null)
                          IconTheme(
                            data: IconThemeData(color: b.onRaised),
                            child: menu!,
                          ),
                        if (trailing != null)
                          IconTheme(
                            data: IconThemeData(color: b.onRaised),
                            child: trailing!,
                          ),
                      ],
                    ),
                    if (footer != null) ...[
                      const SizedBox(height: 18),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: b.onRaised.withValues(alpha: .08),
                      ),
                      const SizedBox(height: 14),
                      footer!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FolderTab extends CustomClipper<Path> {
  const _FolderTab();
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, size.height)
    ..lineTo(0, 6)
    ..quadraticBezierTo(0, 0, 6, 0)
    ..lineTo(size.width * .76, 0)
    ..lineTo(size.width, size.height)
    ..close();
  @override
  bool shouldReclip(_FolderTab oldClipper) => false;
}

/// The client's own words, set as a quotation.
class ClientNote extends StatelessWidget {
  const ClientNote(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: -8,
            child: ExcludeSemantics(
              child: Text(
                '“',
                style: display(52).copyWith(color: b.accent, height: 1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 30, top: 4),
            child: SelectableText(
              text,
              style: display(19).copyWith(color: b.text, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

/// Brass label that opens a section.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.padding = EdgeInsets.zero});
  final String text;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Semantics(
      header: true,
      child: Text(text, style: eyebrowStyle(context)),
    ),
  );
}

/// A rounded panel on the canvas: cards, grouped settings, file rows.
class BrandPanel extends StatelessWidget {
  const BrandPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? b.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: b.line),
      ),
      child: child,
    );
  }
}

/// Progress ring with a centred label, e.g. "3/5" preparation steps.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.semanticLabel,
    this.size = 62,
    this.stroke = 5,
    this.label,
    this.color,
    this.track,
  });
  final double value, size, stroke;
  final String semanticLabel;
  final String? label;
  final Color? color, track;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(
              value.clamp(0, 1).toDouble(),
              stroke,
              color ?? b.accent,
              track ?? b.line,
            ),
            child: label == null
                ? null
                : Center(
                    child: Text(
                      label!,
                      style: display(size / 4).copyWith(color: b.text),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.stroke, this.color, this.track);
  final double value, stroke;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 548),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: children,
          ),
        ),
      ),
    ),
  );
}

/// Page transitions for Android that always let people swipe back.
///
/// With gesture navigation, Android owns the left edge: its back gesture shows
/// a preview of the screen underneath ([PredictiveBackPageTransitionsBuilder]).
/// With 3-button navigation Android has no back swipe at all, so the app draws
/// the iPhone's left-edge slide instead ([CupertinoPageTransitionsBuilder]).
/// The phone reports gesture navigation through a left system gesture inset.
class AndroidSwipeBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const AndroidSwipeBackPageTransitionsBuilder();

  static const _systemGesture = PredictiveBackPageTransitionsBuilder();
  static const _edgeSwipe = CupertinoPageTransitionsBuilder();

  /// Whether the phone has its own back gesture on the left edge.
  static bool hasSystemBackGesture(BuildContext context) =>
      (MediaQuery.maybeSystemGestureInsetsOf(context)?.left ?? 0) > 0;

  @override
  Duration get transitionDuration => _systemGesture.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _systemGesture.reverseTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final builder = hasSystemBackGesture(context) ? _systemGesture : _edgeSwipe;
    return builder.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

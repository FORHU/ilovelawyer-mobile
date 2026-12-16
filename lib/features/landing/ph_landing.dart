import '../../design_system/theme.dart';
import 'package:flutter/material.dart';
import 'web_content.dart';
import 'web_story_content.dart';
import 'web_sections.dart';

class PhilippinesLanding extends StatefulWidget {
  const PhilippinesLanding({
    super.key,
    required this.start,
    required this.signIn,
    required this.changeMarket,
    required this.openPage,
    required this.contact,
  });
  final VoidCallback start, signIn, changeMarket, contact;
  final ValueChanged<String> openPage;
  @override
  State<PhilippinesLanding> createState() => _PhilippinesLandingState();
}

class _PhilippinesLandingState extends State<PhilippinesLanding> {
  final guideKey = GlobalKey();
  ThemeMode mode = ThemeMode.system;
  @override
  Widget build(BuildContext context) {
    final dark =
        mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    final b = dark ? Brand.dark : Brand.light;
    final fg = b.text, bg = b.canvas;
    final cta = FilledButton.styleFrom(
      backgroundColor: b.inverse,
      visualDensity: VisualDensity.standard,
      foregroundColor: b.onInverse,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      minimumSize: const Size(0, 50),
    );
    final compactHeader =
        MediaQuery.textScalerOf(context).scale(14) <= 16 &&
        MediaQuery.sizeOf(context).width >= 360;
    final header = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Semantics(
          button: true,
          label: 'Change market',
          child: InkWell(
            onTap: widget.changeMarket,
            child: Text('ilovelawyer', style: display(20).copyWith(color: fg)),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: fg.withValues(alpha: .15)),
            borderRadius: BorderRadius.circular(32),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (m, icon, label) in [
                (ThemeMode.light, Icons.light_mode_outlined, 'Light'),
                (ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
                (ThemeMode.system, Icons.desktop_windows_outlined, 'System'),
              ])
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 27,
                    height: 33,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(icon, color: fg, size: 14),
                  tooltip: label,
                  onPressed: () => setState(() => mode = m),
                ),
            ],
          ),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: fg,
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            side: BorderSide(color: fg.withValues(alpha: .15)),
          ),
          onPressed: widget.signIn,
          child: const Text('Sign in'),
        ),
        FilledButton(
          style: cta.copyWith(
            minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 10),
            ),
          ),
          onPressed: widget.start,
          child: const Text('Start your case', style: TextStyle(fontSize: 13)),
        ),
      ],
    );
    return Theme(
      data: brandTheme(brightness: dark ? Brightness.dark : Brightness.light),
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            children: [
              if (compactHeader)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(fit: BoxFit.scaleDown, child: header),
                )
              else
                header,
              const SizedBox(height: 32),
              const Eyebrow('ILOVELAWYER PHILIPPINES'),
              const SizedBox(height: 16),
              Text(
                'Prepare for your first\nlawyer consultation.',
                style: display(38).copyWith(color: fg, height: 1.08),
              ),
              const SizedBox(height: 24),
              Text(
                "Write down what's happening and keep your documents together, in one place. Lawyers in the Philippines are coming soon.",
                style: TextStyle(
                  color: fg.withValues(alpha: .73),
                  letterSpacing: 0,
                  fontSize: 17,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  key: const Key('web-start'),
                  style: cta,
                  onPressed: widget.start,
                  child: const Text(
                    'Start your case',
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: fg,
                  ),
                  onPressed: () => Scrollable.ensureVisible(
                    guideKey.currentContext!,
                    duration: const Duration(milliseconds: 280),
                  ),
                  child: Text(
                    phGuide.link,
                    style: const TextStyle(
                      decoration: TextDecoration.underline,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 80),
              WebGuideSection(phGuide, key: guideKey, foreground: fg),
              const SizedBox(height: 42),
              for (final item in [
                (
                  'Your case, in order',
                  'Keep the people involved, the dates and your own notes together, one case for each problem.',
                ),
                (
                  'Your documents, kept safe',
                  'Add contracts, letters and photos to your case, and find them again when you need them.',
                ),
                (
                  'Tell your story',
                  'Use English or Filipino to prepare your case brief. You can add details or correct them in chat.',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: b.panel,
                      border: Border.all(color: b.line),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: fg,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            item.$2,
                            style: TextStyle(color: b.muted, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                'ilovelawyer is not a law firm and does not give legal advice.',
                style: TextStyle(color: fg.withValues(alpha: .7)),
              ),
              const SizedBox(height: 10),
              Text(
                operatorNote,
                style: TextStyle(
                  color: fg.withValues(alpha: .7),
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              Wrap(
                children: [
                  for (final s in ['Terms', 'Privacy', 'Refunds'])
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: fg),
                      onPressed: () => widget.openPage('/${s.toLowerCase()}'),
                      child: Text(s),
                    ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: fg),
                    onPressed: widget.contact,
                    child: const Text(supportEmail),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: fg),
                    onPressed: widget.changeMarket,
                    child: const Text('Change market'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

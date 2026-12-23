import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/brand_sheet.dart';
import 'package:ilovelawyer_mobile/design_system/load_states.dart';
import 'package:ilovelawyer_mobile/design_system/orb.dart';
import 'package:ilovelawyer_mobile/design_system/status_tag.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/design_system/toast.dart';

// Phase 1 of the Talk & Snap mobile redesign: tokens, orb, sheet, states, toast and tag.
void main() {
  Widget app(Widget child, {Brightness brightness = Brightness.light}) =>
      MaterialApp(
        theme: brandTheme(brightness: brightness),
        home: Scaffold(body: Center(child: child)),
      );

  group('theme', () {
    test('light: white ground, near-white cards, gold accent', () {
      final theme = brandTheme();
      final b = theme.extension<Brand>()!;
      expect(theme.scaffoldBackgroundColor, const Color(0xffffffff));
      expect(b.panel, const Color(0xfffafaf8));
      expect(b.sunk, const Color(0xfff2f1ec));
      expect(b.inputLine, const Color(0xffd8d8d8));
      expect(b.highlight, const Color(0xffd9a94c));
      expect(b.accentSoft, const Color(0xfff6efdf));
      expect(b.success, const Color(0xff2e8b57));
      expect(b.danger, const Color(0xffb3261e));
      expect(b.accent, const Color(0xff8a6200));
    });

    test('dark: the warm palette', () {
      final theme = brandTheme(brightness: Brightness.dark);
      final b = theme.extension<Brand>()!;
      expect(theme.scaffoldBackgroundColor, const Color(0xff15130f));
      expect(b.panel, const Color(0xff1d1a15));
      expect(b.raised, const Color(0xff1f1c17));
      expect(b.text, const Color(0xffece8df));
      expect(b.muted, const Color(0xffa8a296));
      expect(b.accent, const Color(0xffe0b45a));
      expect(b.onAccent, const Color(0xff15130f));
      expect(b.line, const Color(0xff322e26));
    });

    for (final brightness in Brightness.values) {
      test('text reads on the ground and on cards (${brightness.name})', () {
        final b = brandTheme(brightness: brightness).extension<Brand>()!;
        double contrast(Color a, Color c) {
          final (x, y) = (a.computeLuminance(), c.computeLuminance());
          return (max(x, y) + .05) / (min(x, y) + .05);
        }

        for (final ground in [b.canvas, b.panel]) {
          expect(contrast(b.text, ground), greaterThanOrEqualTo(4.5));
          expect(contrast(b.muted, ground), greaterThanOrEqualTo(4.5));
        }
        expect(contrast(b.onAccent, b.accent), greaterThanOrEqualTo(4.5));
        expect(
          contrast(b.successInk, b.successSoft),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('component shapes follow the design (${brightness.name})', () {
        final theme = brandTheme(brightness: brightness);
        final b = theme.extension<Brand>()!;
        final filled = theme.filledButtonTheme.style!;
        expect(filled.shape!.resolve({}), isA<StadiumBorder>());
        expect(
          filled.minimumSize!.resolve({})!.height,
          greaterThanOrEqualTo(44),
        );
        expect(filled.backgroundColor!.resolve({}), b.accent);
        final outlined = theme.outlinedButtonTheme.style!;
        expect(outlined.side!.resolve({})!.color, b.inputLine);
        expect(
          theme.textButtonTheme.style!.foregroundColor!.resolve({}),
          b.muted,
        );
        final field =
            theme.inputDecorationTheme.enabledBorder as OutlineInputBorder;
        expect(field.borderRadius, BorderRadius.circular(14));
        final card = theme.cardTheme.shape as RoundedRectangleBorder;
        expect(card.borderRadius, BorderRadius.circular(16));
        final sheet = theme.bottomSheetTheme.shape as RoundedRectangleBorder;
        expect(
          sheet.borderRadius,
          const BorderRadius.vertical(top: Radius.circular(24)),
        );
        expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
      });
    }
  });

  group('orb', () {
    // Orbs hold still in other tests (flutter_test_config.dart); here their motion is the point.
    setUp(() => Orb.moves = true);
    tearDown(() => Orb.moves = false);
    testWidgets('breathes, and keeps the size it was given', (t) async {
      await t.pumpWidget(app(const Orb(size: 120)));
      expect(t.getSize(find.byType(Orb)), const Size.square(120));
      expect(t.hasRunningAnimations, isTrue);
      final before = t.widget<Transform>(
        find.descendant(of: find.byType(Orb), matching: find.byType(Transform)),
      );
      await t.pump(const Duration(milliseconds: 1500));
      final after = t.widget<Transform>(
        find.descendant(of: find.byType(Orb), matching: find.byType(Transform)),
      );
      expect(after.transform, isNot(before.transform));
    });

    testWidgets('stands still when the phone asks for less motion', (t) async {
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: app(const Orb(size: 120)),
        ),
      );
      expect(t.hasRunningAnimations, isFalse);
      Matrix4 matrix() => t
          .widget<Transform>(
            find.descendant(
              of: find.byType(Orb),
              matching: find.byType(Transform),
            ),
          )
          .transform;
      final before = matrix();
      await t.pump(const Duration(seconds: 3));
      expect(matrix(), before);
    });

    testWidgets('swells with the voice level', (t) async {
      double scale(WidgetTester t) => t
          .widget<Transform>(
            find.descendant(
              of: find.byType(Orb),
              matching: find.byType(Transform),
            ),
          )
          .transform
          .getMaxScaleOnAxis();
      Widget still(double? level) => MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: app(Orb(size: 120, level: level)),
      );
      await t.pumpWidget(still(null));
      final quiet = scale(t);
      await t.pumpWidget(still(1));
      expect(scale(t), greaterThan(quiet));
    });

    testWidgets('clamps sizes to 16–240 and is labelled only when asked', (
      t,
    ) async {
      await t.pumpWidget(app(const Orb(size: 400, semanticLabel: 'Listening')));
      expect(t.getSize(find.byType(Orb)), const Size.square(240));
      expect(find.bySemanticsLabel('Listening'), findsOneWidget);
      await t.pumpWidget(app(const Orb(size: 4)));
      expect(t.getSize(find.byType(Orb)), const Size.square(16));
    });
  });

  group('sheet', () {
    Widget opener() => Builder(
      builder: (context) => TextButton(
        onPressed: () => showBrandSheet<void>(
          context,
          page: SheetPage(
            title: 'Add proof',
            body: (context) => TextButton(
              key: const Key('next'),
              onPressed: () => BrandSheet.of(context).push(
                SheetPage(
                  title: 'From your gallery',
                  body: (_) => const Text('Gallery grid'),
                  footer: (_) => FilledButton(
                    onPressed: () {},
                    child: const Text('Add 2 photos'),
                  ),
                ),
              ),
              child: const Text('Gallery'),
            ),
          ),
        ),
        child: const Text('Open'),
      ),
    );

    testWidgets('shows a grip, a title and a round close', (t) async {
      await t.pumpWidget(app(opener()));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('brand-sheet-grip')), findsOneWidget);
      expect(find.text('Add proof'), findsOneWidget);
      expect(find.byKey(const Key('brand-sheet-back')), findsNothing);
      expect(
        t.getSize(find.byKey(const Key('brand-sheet-close'))).height,
        greaterThanOrEqualTo(44),
      );
      await t.tap(find.byKey(const Key('brand-sheet-close')));
      await t.pumpAndSettle();
      expect(find.text('Add proof'), findsNothing);
    });

    testWidgets('the back chevron brings the page before back', (t) async {
      await t.pumpWidget(app(opener()));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('next')));
      await t.pumpAndSettle();
      expect(find.text('From your gallery'), findsOneWidget);
      expect(find.text('Gallery grid'), findsOneWidget);
      expect(find.text('Add 2 photos'), findsOneWidget);
      expect(find.byKey(const Key('brand-sheet-back')), findsOneWidget);

      await t.tap(find.byKey(const Key('brand-sheet-back')));
      await t.pumpAndSettle();
      expect(find.text('Add proof'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
      expect(find.text('Gallery grid'), findsNothing);
      expect(find.text('Add 2 photos'), findsNothing);
      expect(find.byKey(const Key('brand-sheet-back')), findsNothing);
    });

    testWidgets('system back steps back a page before it closes', (t) async {
      await t.pumpWidget(app(opener()));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('next')));
      await t.pumpAndSettle();

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Add proof'), findsOneWidget);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Add proof'), findsNothing);
    });

    testWidgets('fits a 360dp phone in dark mode', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(opener(), brightness: Brightness.dark));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('next')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('states', () {
    testWidgets('loading is still when the phone asks for less motion', (
      t,
    ) async {
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: app(const LoadingNote(message: 'Loading…')),
        ),
      );
      expect(t.hasRunningAnimations, isFalse);
      expect(find.text('Loading…'), findsOneWidget);
    });

    testWidgets('the empty card offers one way forward', (t) async {
      var pressed = 0;
      await t.pumpWidget(
        app(
          EmptyCard(
            title: 'No proof yet',
            message: 'Add a photo, a file or an email.',
            actionLabel: 'Add proof',
            onAction: () => pressed++,
          ),
        ),
      );
      expect(find.text('No proof yet'), findsOneWidget);
      await t.tap(find.byKey(const Key('empty-action')));
      expect(pressed, 1);
    });
  });

  testWidgets('a toast replaces the one on screen', (t) async {
    await t.pumpWidget(
      app(
        Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => showToast(context, 'Saved to case'),
                child: const Text('one'),
              ),
              TextButton(
                onPressed: () => showToast(context, 'Removed'),
                child: const Text('two'),
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('one'));
    await t.pump();
    expect(find.text('Saved to case'), findsOneWidget);
    await t.tap(find.text('two'));
    await t.pumpAndSettle();
    expect(find.text('Saved to case'), findsNothing);
    expect(find.text('Removed'), findsOneWidget);
    final bar = t.widget<SnackBar>(find.byKey(const Key('toast')));
    expect(bar.backgroundColor, ink);
  });

  for (final brightness in Brightness.values) {
    testWidgets('status tags use soft tints (${brightness.name})', (t) async {
      await t.pumpWidget(
        app(
          const Wrap(
            children: [
              StatusTag('Matched', tone: TagTone.ok),
              StatusTag('Needs a look', tone: TagTone.warn),
              StatusTag('Draft'),
            ],
          ),
          brightness: brightness,
        ),
      );
      final b = Brand.of(t.element(find.text('Matched')));
      final ok = t.widget<Text>(find.text('Matched'));
      expect(ok.style!.color, b.successInk);
      final plain = t.widget<Text>(find.text('Draft'));
      expect(plain.style!.color, b.muted);
    });
  }
}

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:ilovelawyer_mobile/features/landing/landing.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';

void main() {
  Future<void> action(WidgetTester t, String key) async {
    final target = find.byKey(Key(key));
    if (target.hitTestable().evaluate().isEmpty) {
      await t.scrollUntilVisible(
        target.hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, Landing page, {String lang = 'en'}) async {
    await t.pumpWidget(
      MaterialApp(
        locale: Locale(lang),
        theme: brandTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'first visit: required story, pick multiple originals, edit and save explicit draft',
    (t) async {
      IntakeDraft? saved;
      final a = XFile('message.png'), b = XFile('receipt.jpg');
      await open(
        t,
        Landing(
          openClient: (_) async => true,
          startIntake: true,
          pickFiles: () async => [a, b],
          onSaveDraft: (v) => saved = v,
        ),
      );
      await action(t, 'intake-next');
      expect(find.text('Write a line before continuing.'), findsOneWidget);
      await t.enterText(
        find.byKey(const Key('intake-story')),
        'My deposit is outstanding.',
      );
      await action(t, 'intake-next');
      await action(t, 'intake-add-files');
      expect(find.text('receipt.jpg'), findsOneWidget);
      await action(t, 'intake-review');
      expect(find.text('Your case draft'), findsOneWidget);
      await action(t, 'intake-edit-story');
      await t.enterText(
        find.byKey(const Key('intake-story')),
        'The deposit was due last Friday.',
      );
      await action(t, 'intake-next');
      await t.tap(find.byTooltip('Remove message.png'));
      await t.pumpAndSettle();
      await action(t, 'intake-review');
      expect(find.text('message.png'), findsNothing);
      await action(t, 'intake-save');
      expect(saved!.story, 'The deposit was due last Friday.');
      expect(saved!.files.single, same(b));
    },
  );
  testWidgets(
    'unshared Korean draft resumes on review after sign-in cancelled',
    (t) async {
      await open(
        t,
        Landing(
          openClient: (_) async => true,
          initialDraft: const IntakeDraft(story: '입금 기록이 있습니다.'),
          resumeDraft: true,
        ),
        lang: 'ko',
      );
      expect(find.text('내 사건 초안'), findsOneWidget);
      expect(find.text('입금 기록이 있습니다.'), findsOneWidget);
      expect(find.byKey(const Key('intake-save')), findsNothing);
      await action(t, 'intake-edit-files');
      expect(find.text('첨부한 파일이 없습니다.'), findsOneWidget);
    },
  );
  testWidgets('signed-in intake enters story directly and accepts no proof', (
    t,
  ) async {
    IntakeDraft? saved;
    await open(
      t,
      Landing(
        openClient: (_) async => true,
        startIntake: true,
        onSaveDraft: (v) => saved = v,
      ),
    );
    expect(find.text('What happened?'), findsOneWidget);
    await t.enterText(
      find.byKey(const Key('intake-story')),
      'An agreement was signed.',
    );
    await action(t, 'intake-next');
    await action(t, 'intake-review');
    await action(t, 'intake-save');
    expect(saved!.files, isEmpty);
  });
  for (final width in [320.0, 390.0, 768.0]) {
    testWidgets(
      'first screen and intake fit ${width.toInt()} px with large Korean text',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.7;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(
          tester,
          Landing(startIntake: true, openClient: (_) async => true),
          lang: 'ko',
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const Key('intake-story')),
          '보증금 관련 문자가 있습니다.',
        );
        await action(tester, 'intake-next');
        await action(tester, 'intake-review');
        expect(find.text('보증금 관련 문자가 있습니다.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

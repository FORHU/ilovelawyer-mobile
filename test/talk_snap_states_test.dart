import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/load_states.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

// Phase 9 of the Talk & Snap redesign: loading and error states (design screens 48-57).
void main() {
  Widget app(Brightness brightness, Widget child) => MaterialApp(
    theme: brandTheme(brightness: brightness),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  for (final brightness in Brightness.values) {
    testWidgets('loading shows shimmering rows and a short line '
        '(${brightness.name})', (t) async {
      final never = Completer<String>();
      await t.pumpWidget(
        app(
          brightness,
          CaseLoad<String>(load: () => never.future, render: Text.new),
        ),
      );
      await t.pump();
      expect(find.byType(Shimmer), findsOneWidget);
      expect(find.byType(ShimmerBlock), findsNWidgets(3));
      expect(find.byKey(const Key('loading-note')), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);
    });

    testWidgets('a failed load explains itself and tries again '
        '(${brightness.name})', (t) async {
      var calls = 0;
      Future<String> load() async {
        calls++;
        if (calls == 1) throw 'offline';
        return 'Loaded';
      }

      await t.pumpWidget(
        app(brightness, CaseLoad<String>(load: load, render: Text.new)),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('load-error')), findsOneWidget);
      expect(find.text('Could not load this information.'), findsOneWidget);
      expect(
        find.text(
          'Check your connection, then try again. Nothing you added is lost.',
        ),
        findsOneWidget,
      );
      final icon = t.widget<Icon>(find.byIcon(Icons.cloud_off_outlined));
      final b = Brand.of(t.element(find.byKey(const Key('load-error'))));
      expect(icon.color, b.danger);
      final box = t.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const Key('load-error')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((box.decoration as BoxDecoration).color, b.dangerSoft);

      await t.tap(find.byKey(const Key('load-retry')));
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Loaded'), findsOneWidget);
      expect(find.byKey(const Key('load-error')), findsNothing);
    });
  }
}

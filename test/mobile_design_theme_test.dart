import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/client_shell.dart';

void main() {
  testWidgets(
    'dark settings pairs readable text and navigation with the canvas',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(brightness: Brightness.dark),
          home: ClientSettings(
            tenant: 'UK',
            signOut: () {},
            openClient: (_) async => false,
          ),
        ),
      );
      final settings = find.byType(ClientSettings);
      final scaffold = tester.widget<Scaffold>(
        find.descendant(of: settings, matching: find.byType(Scaffold)),
      );
      final theme = Theme.of(tester.element(settings));
      final canvas = scaffold.backgroundColor ?? theme.scaffoldBackgroundColor;
      final foreground = tester
          .renderObject<RenderParagraph>(
            find.descendant(
              of: find.text('Profile'),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style!
          .color!;
      expect(
        (foreground.computeLuminance() + 0.05) /
            (canvas.computeLuminance() + 0.05),
        greaterThanOrEqualTo(4.5),
      );
      final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(
        nav.backgroundColor ?? theme.navigationBarTheme.backgroundColor,
        canvas,
      );
      expect(
        theme.textTheme.bodyMedium!.fontFamilyFallback,
        contains('Pretendard'),
      );
    },
  );
}

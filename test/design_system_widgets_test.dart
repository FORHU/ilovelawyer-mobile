import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/code_boxes.dart';
import 'package:ilovelawyer_mobile/design_system/google_button.dart';
import 'package:ilovelawyer_mobile/design_system/password_field.dart';
import 'package:ilovelawyer_mobile/design_system/private_pill.dart';
import 'package:ilovelawyer_mobile/design_system/segmented_tabs.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';

Widget host(Brightness brightness, Widget child) => MaterialApp(
  theme: brandTheme(brightness: brightness),
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    group('${brightness.name} theme', () {
      testWidgets('SegmentedTabs switches the selected tab', (tester) async {
        var picked = 0;
        await tester.pumpWidget(
          host(
            brightness,
            StatefulBuilder(
              builder: (context, set) => SegmentedTabs(
                labels: const ['Email', 'Phone'],
                selected: picked,
                onChanged: (i) => set(() => picked = i),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('segment-1')));
        await tester.pump();
        expect(picked, 1);
      });

      testWidgets('PasswordField shows, hides and checks the rule', (
        tester,
      ) async {
        final c = TextEditingController();
        await tester.pumpWidget(
          host(
            brightness,
            PasswordField(controller: c, rules: PasswordRule.standard()),
          ),
        );
        EditableText input() =>
            tester.widget<EditableText>(find.byType(EditableText));
        expect(input().obscureText, isTrue);
        await tester.tap(find.byKey(const ValueKey('password-toggle')));
        await tester.pump();
        expect(input().obscureText, isFalse);
        expect(find.text('Hide'), findsOneWidget);

        await tester.enterText(find.byType(EditableText), 'Abcdef1!gh');
        await tester.pump();
        expect(find.byIcon(Icons.check_circle), findsNWidgets(4));
        await tester.enterText(find.byType(EditableText), 'abc');
        await tester.pump();
        expect(find.byIcon(Icons.check_circle), findsNothing);
      });

      testWidgets('CodeBoxes fills every box from one pasted code', (
        tester,
      ) async {
        final c = TextEditingController();
        String? done;
        await tester.pumpWidget(
          host(
            brightness,
            CodeBoxes(controller: c, onCompleted: (v) => done = v),
          ),
        );
        expect(find.byKey(const ValueKey('code-box')), findsNWidgets(6));
        await tester.enterText(
          find.byKey(const ValueKey('code-input')),
          '123-456',
        );
        await tester.pump();
        expect(c.text, '123456');
        expect(done, '123456');
        for (final d in '123456'.split('')) {
          expect(find.text(d), findsOneWidget);
        }
      });

      testWidgets('GoogleButton and PrivatePill respond to taps', (
        tester,
      ) async {
        var google = 0, learn = 0;
        await tester.pumpWidget(
          host(
            brightness,
            Column(
              children: [
                GoogleButton(onPressed: () => google++),
                PrivatePill(onLearnMore: () => learn++),
              ],
            ),
          ),
        );
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.textContaining('Private until you share'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('google-sign-in')));
        await tester.tap(find.byKey(const ValueKey('private-learn-more')));
        expect((google, learn), (1, 1));
      });
    });
  }

  test('light palette matches the Talk & Snap design', () {
    expect(Brand.light.canvas, const Color(0xffffffff));
    expect(Brand.light.panel, const Color(0xfffafaf8));
    expect(Brand.light.paper, const Color(0xffecebe6));
    expect(Brand.light.text, const Color(0xff252525));
    expect(Brand.light.muted, const Color(0xff6b6b6b));
    expect(Brand.light.line, const Color(0xffe8e8e8));
  });
}

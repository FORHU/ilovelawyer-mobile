import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_consent.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class _ConsentSession extends Fake implements SessionController {
  _ConsentSession(this.notice);
  final Map<String, String>? notice;
  final writes = <Object?>[];
  @override
  String get tenantCode => 'KR';
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/client/kr-ai-transfer-notice') return notice;
    if (method == 'PUT') writes.add(body);
    return [
      for (final purpose in ['SENSITIVE_INFO', 'OVERSEAS_TRANSFER_AI'])
        {'purpose': purpose, 'status': 'not_set', 'outdated': false},
    ];
  }
}

void main() {
  for (final published in [false, true]) {
    testWidgets(
      'KR voice disclosure and explicit consent with published=$published',
      (tester) async {
        final session = _ConsentSession(
          published
              ? {'en': 'Published transfer notice', 'ko': '안내', 'version': 'v1'}
              : null,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () => reviewVoiceConsent(ctx, session),
                  child: const Text('Review'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Review'));
        await tester.pumpAndSettle();
        expect(session.writes, isEmpty);
        final control = find.widgetWithText(
          CheckboxListTile,
          'I agree to overseas processing for AI',
        );
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        if (published) {
          expect(
            find.textContaining('Published transfer notice'),
            findsOneWidget,
          );
          await tester.tap(control);
          await tester.pumpAndSettle();
          expect(session.writes, [
            {'granted': true, 'source': 'case_step', 'noticeVersion': 'v1'},
          ]);
        } else {
          expect(tester.widget<CheckboxListTile>(control).onChanged, isNull);
          expect(session.writes, isEmpty);
        }
      },
    );
  }
}
